#!/usr/bin/env bash
# image/distro/ros2jazzy/ros-install.sh STAGE
#
# Installs ROS 2 Jazzy (rospian, Debian Trixie arm64) into unkernel's staged
# Debian root STAGE, in a chroot. Called as root by the hook that
# image/inner-build.sh adds to unkernel's guest/distro/debian/build.sh.
# On an arm64 build machine the chroot runs natively; on amd64 through QEMU
# (binfmt, registered by image/build.sh).
#
# The stage belongs to the unprivileged build user, and unkernel's mktree.py
# later gives new files root:root and their mode bits: so after the install
# everything is handed back to that user, with setuid/setgid bits restored.

set -euo pipefail

stage="${1:?usage: ros-install.sh STAGE}"
here="$(cd "$(dirname "$0")" && pwd)"
ROSPIAN_URL="https://rospian.github.io/rospian-repo"
ROSPIAN_KEY_URL="$ROSPIAN_URL/public/rospian-archive-keyring.asc"
ROSPIAN_FPR="1DA77376628C1D73C3850854EFDD7DE4DE411677"
KEYRING=/usr/share/keyrings/rospian-archive-keyring.gpg

# Required, then optional (skipped with a warning if rospian/Debian lacks them)
REQUIRED="ros-jazzy-ros-base ros-jazzy-demo-nodes-py ros-jazzy-turtlesim"
OPTIONAL="ros-jazzy-rqt ros-jazzy-rqt-graph ros-jazzy-turtle-tf2-py ros-jazzy-rmw-zenoh-cpp
  python3-colcon-common-extensions python3-pytest
  mesa-utils libegl-mesa0 libgles2 fonts-dejavu-core"

say() { printf '\033[1;32m[ros2] %s\033[0m\n' "$*"; }
die() { printf '\033[1;31m[ros2] ERROR: %s\033[0m\n' "$*" >&2; exit 1; }

[ "$(id -u)" = 0 ] || die "run as root"
[ "$(cat "$stage/usr/lib/kw-distro" 2>/dev/null)" = debian ] || die "$stage is not unkernel's Debian stage"
[ -e "$stage/usr/sbin/policy-rc.d" ] || die "no policy-rc.d in the stage: services would start in the chroot"
owner="$(stat -c %u:%g "$stage/etc")"

# --- chroot setup -----------------------------------------------------------
mounts=()
cleanup() {
  for (( i=${#mounts[@]}-1; i>=0; i-- )); do umount -l "${mounts[$i]}" 2>/dev/null || true; done
  if [ -e "$stage/etc/resolv.conf.ros2-orig" ] || [ -L "$stage/etc/resolv.conf.ros2-orig" ]; then
    rm -f "$stage/etc/resolv.conf"; mv "$stage/etc/resolv.conf.ros2-orig" "$stage/etc/resolv.conf"
  elif [ -e "$stage/etc/resolv.conf.ros2-none" ]; then
    rm -f "$stage/etc/resolv.conf" "$stage/etc/resolv.conf.ros2-none"
  fi
}
# On failure too: unmount, and give the tree back to the build user, so that
# unkernel's build (unprivileged) can delete it on the next run.
on_exit() {
  rc=$?
  cleanup
  [ "$rc" = 0 ] || chown -hR "$owner" "$stage" 2>/dev/null || true
}
trap on_exit EXIT
for m in proc sys dev dev/pts; do
  mkdir -p "$stage/$m"
  case $m in
    proc) mount -t proc proc "$stage/proc" ;;
    sys)  mount -t sysfs sys "$stage/sys" ;;
    *)    mount --bind "/$m" "$stage/$m" ;;
  esac
  mounts+=("$stage/$m")
done
if [ -e "$stage/etc/resolv.conf" ] || [ -L "$stage/etc/resolv.conf" ]; then
  mv "$stage/etc/resolv.conf" "$stage/etc/resolv.conf.ros2-orig"
else
  touch "$stage/etc/resolv.conf.ros2-none"
fi
cp /etc/resolv.conf "$stage/etc/resolv.conf"
chroot "$stage" /bin/true || die "cannot run the stage's binaries (arm64 emulation missing?)"

# --- rospian key, checked on the build machine ------------------------------
say "rospian key"
tmp="$(mktemp)"
curl -fsSL "$ROSPIAN_KEY_URL" -o "$tmp" || die "cannot download $ROSPIAN_KEY_URL"
fpr="$(gpg --show-keys --with-colons "$tmp" 2>/dev/null | awk -F: '/^fpr:/{print $10; exit}')"
[ "$fpr" = "$ROSPIAN_FPR" ] || die "unexpected rospian key fingerprint '$fpr'"
gpg --dearmor < "$tmp" > "$stage$KEYRING"
chmod 644 "$stage$KEYRING"
rm -f "$tmp"
echo "deb [arch=arm64 signed-by=$KEYRING] $ROSPIAN_URL trixie-jazzy main" > "$stage/etc/apt/sources.list.d/rospian.list"

# --- build-time apt settings ----------------------------------------------------
# unkernel extracts the stage without root and with umask 022, so /tmp and
# /var/tmp are 0755 and owned by the build user, and apt's sandbox user _apt
# cannot write there (or in apt's partial directories). For the build only:
# world-writable temp dirs and apt running as root. unkernel's mktree.py gives
# upstream paths their upstream modes in the final image anyway.
tmpmodes="$(stat -c '%a %n' "$stage/tmp" "$stage/var/tmp")"
chmod 1777 "$stage/tmp" "$stage/var/tmp"
echo 'APT::Sandbox::User "root";' > "$stage/etc/apt/apt.conf.d/00ros2-build-sandbox"

# --- install --------------------------------------------------------------------
say "apt-get update and install (long on amd64 build machines: QEMU)"
chroot "$stage" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root LANG=C.UTF-8 \
  DEBIAN_FRONTEND=noninteractive REQUIRED="$REQUIRED" OPTIONAL="$OPTIONAL" /bin/bash -euo pipefail -c '
  apt-get update -q
  pkgs="$REQUIRED"
  for p in $REQUIRED; do apt-cache show "$p" >/dev/null 2>&1 || { echo "missing required package $p" >&2; exit 1; }; done
  for p in $OPTIONAL; do
    if apt-cache show "$p" >/dev/null 2>&1; then pkgs="$pkgs $p"; else echo "[ros2] WARNING: $p not available, skipped" >&2; fi
  done
  apt-get install -y -q --no-install-recommends $pkgs
  # The Qt Wayland plugin matching the Qt that turtlesim links (windows via wland)
  libs="$(ldd /opt/ros/jazzy/lib/turtlesim/turtlesim_node 2>/dev/null || true)"
  case "$libs" in
    *libQt6Core*) qt=qt6-wayland ;;
    *libQt5Core*) qt=qtwayland5 ;;
    *) echo "cannot detect the Qt of turtlesim" >&2; exit 1 ;;
  esac
  echo "[ros2] turtlesim uses ${qt}: installing it"
  apt-get install -y -q --no-install-recommends "$qt"
  # Services that ROS packages bring in and the classroom does not need: the
  # LTTng tracing daemon (lttng-tools, pulled in by ROS tracing) would start
  # at every boot (unkernel runs runlevel 2).
  for s in lttng-sessiond; do
    if [ -x "/etc/init.d/$s" ]; then update-rc.d "$s" disable >/dev/null && echo "[ros2] service $s disabled"; fi
  done
  dpkg-query -W -f "\${Package} \${Version}\n" "ros-jazzy-*" > /usr/lib/ros2-web-venv-packages
  apt-get clean
  rm -f /var/cache/apt/*.bin
'

rm -f "$stage/etc/apt/apt.conf.d/00ros2-build-sandbox"
while read -r mode path; do chmod "$mode" "$path"; done <<< "$tmpmodes"
rm -rf "${stage:?}/tmp/"* "${stage:?}/var/tmp/"* 2>/dev/null || true

# --- environment ------------------------------------------------------------------
say "shell environment"
install -m 644 "$here/rootfs/etc/profile.d/ros2-web-venv.sh" "$stage/etc/profile.d/ros2-web-venv.sh"
# /data is root's (unkernel's init): a boot service makes /data/ws the user's
install -m 755 "$here/rootfs/etc/init.d/ros2-web-venv-ws" "$stage/etc/init.d/ros2-web-venv-ws"
chroot "$stage" /usr/sbin/update-rc.d ros2-web-venv-ws defaults
# Interactive non-login shells (every terminal window) read only bash.bashrc;
# Debian's /etc/profile sources bash.bashrc for login shells too.
grep -qF ros2-web-venv "$stage/etc/bash.bashrc" || printf '\n%s\n%s\n' \
  '# ros2-web-venv: ROS 2 Jazzy environment' \
  '[ -r /etc/profile.d/ros2-web-venv.sh ] && . /etc/profile.d/ros2-web-venv.sh' >> "$stage/etc/bash.bashrc"

# --- hand the tree back to the build user ---------------------------------------
cleanup; mounts=(); trap - EXIT
say "ownership back to $owner (keeping setuid/setgid bits)"
special="$(mktemp)"
find "$stage" -xdev -type f -perm /6000 -printf '%m\t%p\n' > "$special"
chown -hR "$owner" "$stage"
while IFS=$'\t' read -r mode path; do chmod "$mode" "$path"; done < "$special"
rm -f "$special"
du -sh "$stage" | sed 's/^/[ros2] stage size: /'
