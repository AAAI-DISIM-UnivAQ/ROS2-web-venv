#!/usr/bin/env bash
# image/inner-build.sh: runs inside the builder container (image/build.sh).
#
# 1. unkernel at $UNKERNEL_REF in /cache/unkernel, built with its ./setup.sh
#    (toolchain, kernels, base bundle; resumes where it stopped).
# 2. unkernel's Debian 13 distro build (guest/distro/debian/build.sh) with one
#    hook added: after unkernel's own packages, image/distro/ros2jazzy/
#    ros-install.sh installs ROS 2 Jazzy from rospian into the staged root.
#    Everything unkernel adds to Debian (kw-init, wland relay,
#    xwayland-satellite, the user, prefetch layout) stays as upstream builds it.
# 3. A smoke test of the finished image in unkernel's Node VM (vm-run.ts).
# 4. image/out/: ros2jazzy-$ROS2_IMAGE_VERSION.erofs, its .sha256, and
#    image.json (what web/image-sources.js needs).

set -euo pipefail

: "${UNKERNEL_REF:?}" "${ROS2_IMAGE_VERSION:?}"
src=/cache/unkernel
hook=/work/image/distro/ros2jazzy/ros-install.sh
out=/work/image/out
say() { printf '\033[1;34m==> %s\033[0m\n' "$*"; }

# --- 1. unkernel -----------------------------------------------------------
. /work/image/inner-setup.sh

# --- 2. the distro build with the ROS 2 hook ---------------------------------
say "Patching guest/distro/debian/build.sh with the ROS 2 hook"
python3 -I - guest/distro/debian/build.sh <<'PY'
import sys
f = sys.argv[1]
text = open(f).read()
marker = "# --- services ---"
if text.count(marker) != 1:
    sys.exit(f"{f}: expected '{marker}' once (unkernel changed? check UNKERNEL_REF)")
hook = ('# --- ros2-web-venv: ROS 2 Jazzy (rospian) in the staged root ---\n'
        '# Before the services section: docker\'s policy-rc.d is still there, so\n'
        '# no package starts a service in the chroot.\n'
        '[ -n "${ROS2_HOOK:-}" ] || { echo "ros2: ROS2_HOOK not set" >&2; exit 1; }\n'
        'sudo -E bash "$ROS2_HOOK" "$stage" || { echo "ros2: install in the image failed" >&2; exit 1; }\n\n')
open(f, "w").write(text.replace(marker, hook + marker))
PY

export ROS2_HOOK="$hook"
export KW_DISTRO_OUT=/cache/distro-ros2
# A failed earlier run can leave root-owned files in the stage (the hook runs
# apt as root): start from an empty output directory every time.
sudo rm -rf "$KW_DISTRO_OUT"
export KW_DISTRO_FORMATS=erofs
# The hook runs apt-get update, which makes the pinned source cache stale:
# leave it out (apt builds it at its first command, ~12 s).
export KW_DEBIAN_APT_CACHE=0
# KW_TRACE=1 records which files a boot reads, so they are fetched first.
[ "${KW_TRACE:-0}" = 1 ] && export KW_DISTRO_TRACE=1
say "Building the image (the ROS 2 install is the long step)"
guest/build.sh distro debian
guest/build.sh index

# --- 3. smoke test -----------------------------------------------------------
img="$KW_DISTRO_OUT/debian.erofs"
bundle="$(bash -c '. guest/lib/env.sh; echo "$base_bundle"')"
say "Smoke test: rclpy, turtlesim interfaces, ros2 CLI"
node guest/tools/vm-run.ts "$bundle" "$img" --mem 2048 --timeout 1800 --shell bash \
  '. /opt/ros/jazzy/setup.bash
   python3 -c "import rclpy; from turtlesim.srv import Spawn; from std_msgs.msg import String; print(\"rclpy OK\")"
   ros2 pkg prefix turtlesim
   ros2 pkg prefix demo_nodes_py
   [ -r /etc/profile.d/ros2-web-venv.sh ]
   ls /etc/rc2.d | grep -q ros2-web-venv-ws'

# --- 4. output -----------------------------------------------------------------
name="ros2jazzy-$ROS2_IMAGE_VERSION.erofs"
own="$(stat -c %u:%g /work)"
sudo install -d -o "${own%:*}" -g "${own#*:}" "$out"
sudo install -m 644 -o "${own%:*}" -g "${own#*:}" "$img" "$out/$name"
sha="$(sha256sum "$out/$name" | cut -d' ' -f1)"
size="$(stat -c %s "$out/$name")"
echo "$sha  $name" | sudo tee "$out/$name.sha256" >/dev/null
sudo tee "$out/image.json" >/dev/null <<JSON
{
  "name": "ros2jazzy",
  "version": "$ROS2_IMAGE_VERSION",
  "file": "$name",
  "size": $size,
  "sha256": "$sha",
  "unkernel": "$UNKERNEL_REF",
  "upstreamDistrosJson": "distros.json"
}
JSON
sudo install -m 644 -o "${own%:*}" -g "${own#*:}" "$KW_DISTRO_OUT/distros.json" "$out/distros.json"
sudo chown "$own" "$out"/*
say "Image: $out/$name ($((size / 1024 / 1024)) MiB, sha256 $sha)"
