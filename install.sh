#!/usr/bin/env bash
# install.sh: Phase 0 setup of ROS 2 Jazzy on https://unkernel.dev (Debian 13 trixie, aarch64)
#
# Run it in the Terminal of a fresh unkernel.dev session (Debian image).
# BEFORE running: in the page's Settings set Session > Suspend to "After 5 min",
# otherwise the system freezes when the browser window loses focus.
#
# Usage:
#   bash install.sh            # ros-base, demo nodes, turtlesim, graphics stack
#   bash install.sh --zenoh    # also install rmw_zenoh_cpp
#   bash install.sh --full     # also install rqt, rqt_graph, turtle_tf2_py
#
# A log with timings is written to ~/ros2-install.log
#
# Start unkernel with URL: https://unkernel.dev/?mem=4096
# then in the shell to have git client installed:
#     git -v 
# then:
#     git clone https://github.com/AAAI-DISIM-UnivAQ/ROS2-web-venv.git
#     cd ROS2-web-venv
#     bash install.sh


set -eo pipefail

WITH_ZENOH=0
WITH_FULL=0
for arg in "$@"; do
  case "$arg" in
    --zenoh) WITH_ZENOH=1 ;;
    --full)  WITH_FULL=1; WITH_ZENOH=1 ;;
    -h|--help) sed -n '2,21p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

LOG="$HOME/ros2-install.log"
export DEBIAN_FRONTEND=noninteractive
ROSPIAN_URL="https://rospian.github.io/rospian-repo"
ROSPIAN_KEY_URL="$ROSPIAN_URL/public/rospian-archive-keyring.asc"
ROSPIAN_FPR="1DA77376628C1D73C3850854EFDD7DE4DE411677"
KEYRING="/usr/share/keyrings/rospian-archive-keyring.gpg"

log()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; printf '[%s] %s\n' "$(date +%T)" "$*" >> "$LOG"; }
warn() { printf '\033[1;33mWARNING: %s\033[0m\n' "$*"; printf '[%s] WARNING: %s\n' "$(date +%T)" "$*" >> "$LOG"; }
die()  { printf '\033[1;31mERROR: %s\033[0m\n' "$*" >&2; printf '[%s] ERROR: %s\n' "$(date +%T)" "$*" >> "$LOG"; exit 1; }

# Runs a step and records how long it took
timed() {
  local label="$1"; shift
  local t0=$SECONDS
  "$@"
  local dt=$((SECONDS - t0))
  printf '[%s] TIME %-40s %4ds\n' "$(date +%T)" "$label" "$dt" >> "$LOG"
  echo "    ($label: ${dt}s)"
}

apt_install() { sudo -E apt-get install -y --no-install-recommends "$@"; }

: > "$LOG"
T_START=$SECONDS

# ---------------------------------------------------------------------------
log "0/7 Checking the environment"
. /etc/os-release
echo "    OS:     $PRETTY_NAME"
echo "    Arch:   $(uname -m)"
echo "    CPUs:   $(nproc)"
echo "    Memory: $(free -m | awk '/^Mem:/{print $2" MiB"}')"
echo "    Disk /: $(df -h / | awk 'NR==2{print $4" free"}')"
{ echo "OS=$PRETTY_NAME"; echo "ARCH=$(uname -m)"; echo "CPUS=$(nproc)"; free -m; df -h /; } >> "$LOG"

[ "$(uname -m)" = "aarch64" ] || die "expected aarch64, got $(uname -m)"
[ "${ID:-}" = "debian" ] && [ "${VERSION_CODENAME:-}" = "trixie" ] \
  || die "expected Debian 13 (trixie), got ${PRETTY_NAME:-unknown}. Pick Debian in the page's Settings."
command -v sudo >/dev/null || die "sudo not found"

echo
echo "    Reminder: Settings > Session > Suspend must be set to \"After 5 min\"."

# ---------------------------------------------------------------------------
log "1/7 Base tools and UTF-8 locale"
timed "apt-get update (debian)" sudo -E apt-get update
timed "base tools" apt_install curl gnupg ca-certificates locales

if ! locale -a 2>/dev/null | grep -qi '^en_US\.utf8$'; then
  sudo sed -i 's/^# *en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen
  sudo locale-gen
fi
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8

# ---------------------------------------------------------------------------
log "2/7 rospian repository (ROS 2 Jazzy for Debian Trixie arm64)"
TMPKEY="$(mktemp)"
curl -fsSL "$ROSPIAN_KEY_URL" -o "$TMPKEY" || die "cannot download $ROSPIAN_KEY_URL"
FPR="$(gpg --show-keys --with-colons "$TMPKEY" 2>/dev/null | awk -F: '/^fpr:/{print $10; exit}')"
[ "$FPR" = "$ROSPIAN_FPR" ] || die "unexpected key fingerprint: '$FPR' (expected $ROSPIAN_FPR)"
echo "    key fingerprint OK: $FPR"
gpg --dearmor < "$TMPKEY" | sudo tee "$KEYRING" >/dev/null
rm -f "$TMPKEY"

echo "deb [arch=arm64 signed-by=$KEYRING] $ROSPIAN_URL trixie-jazzy main" \
  | sudo tee /etc/apt/sources.list.d/rospian.list >/dev/null
timed "apt-get update (rospian)" sudo -E apt-get update

# Check which packages the repository actually provides
PKGS="ros-jazzy-ros-base ros-jazzy-demo-nodes-py ros-jazzy-turtlesim"
[ "$WITH_ZENOH" = 1 ] && PKGS="$PKGS ros-jazzy-rmw-zenoh-cpp"
[ "$WITH_FULL" = 1 ]  && PKGS="$PKGS ros-jazzy-rqt ros-jazzy-rqt-graph ros-jazzy-turtle-tf2-py"
AVAILABLE=""
for p in $PKGS; do
  if apt-cache show "$p" >/dev/null 2>&1; then
    AVAILABLE="$AVAILABLE $p"
  else
    warn "package not found in rospian: $p (skipped)"
  fi
done
case "$AVAILABLE" in *ros-jazzy-ros-base*) ;; *) false ;; esac || die "ros-jazzy-ros-base not available"

# ---------------------------------------------------------------------------
log "3/7 Installing ROS 2 packages:$AVAILABLE"
timed "install ROS 2 packages" apt_install $AVAILABLE
df -h / | tee -a "$LOG"

# ---------------------------------------------------------------------------
log "4/7 Graphics stack (Mesa, Wayland, Qt Wayland plugin)"
timed "install graphics" apt_install mesa-utils libegl-mesa0 libgles2 foot fonts-dejavu-core

QT_PLUGIN=""
TS_BIN="/opt/ros/jazzy/lib/turtlesim/turtlesim_node"
if [ -x "$TS_BIN" ]; then
  TS_LIBS="$(ldd "$TS_BIN" 2>/dev/null || true)"
  case "$TS_LIBS" in
    *libQt6Core*) QT_PLUGIN="qt6-wayland" ;;
    *libQt5Core*) QT_PLUGIN="qtwayland5" ;;
  esac
fi
if [ -n "$QT_PLUGIN" ]; then
  echo "    turtlesim uses ${QT_PLUGIN%%-*}: installing $QT_PLUGIN"
  timed "install $QT_PLUGIN" apt_install "$QT_PLUGIN"
else
  warn "could not detect the Qt version of turtlesim; install qtwayland5 or qt6-wayland by hand"
fi

if command -v eglinfo >/dev/null; then
  RENDERER="$(eglinfo -B -p gbm 2>/dev/null | grep -i -m1 'renderer' || true)"
  echo "    GL: ${RENDERER:-not detected}"
  echo "GL=$RENDERER" >> "$LOG"
fi

# ---------------------------------------------------------------------------
log "5/7 Shell environment (~/.bashrc)"
MARK="# >>> ros2-web-venv >>>"
if ! grep -qF "$MARK" ~/.bashrc 2>/dev/null; then
  cat >> ~/.bashrc <<'EOF'
# >>> ros2-web-venv >>>
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
source /opt/ros/jazzy/setup.bash
export ROS_DOMAIN_ID=0
export ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST
export QT_QPA_PLATFORM=wayland
# Uncomment to use Zenoh (start the router first: ros2 run rmw_zenoh_cpp rmw_zenohd)
# export RMW_IMPLEMENTATION=rmw_zenoh_cpp
# <<< ros2-web-venv <<<
EOF
  echo "    added ROS 2 setup to ~/.bashrc"
else
  echo "    ~/.bashrc already configured"
fi

# ROS setup scripts reference unset variables: keep nounset off while sourcing
# shellcheck disable=SC1091
source /opt/ros/jazzy/setup.bash
export ROS_DOMAIN_ID=0 ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST

# ---------------------------------------------------------------------------
log "6/7 Smoke tests"
T0=$SECONDS
NPKG="$(ros2 pkg list 2>/dev/null | wc -l)"
echo "    ros2 pkg list: $NPKG packages in $((SECONDS - T0))s"
echo "TIME ros2 pkg list: $((SECONDS - T0))s ($NPKG packages)" >> "$LOG"

PUBSUB="FAIL"
if [[ "$AVAILABLE" == *demo-nodes-py* ]]; then
  echo "    starting talker, waiting up to 240s for a /chatter message..."
  echo "    (ros2 CLI startup alone takes about a minute under emulation)"
  T0=$SECONDS
  # setsid: own process group, so the talker child is stopped together with ros2 run
  setsid ros2 run demo_nodes_py talker >/tmp/talker.log 2>&1 &
  TALKER=$!
  if timeout 240 ros2 topic echo --once /chatter >/tmp/echo.log 2>&1; then
    PUBSUB="OK"
    echo "    pub/sub OK, first message after $((SECONDS - T0))s:"
    sed 's/^/      /' /tmp/echo.log | head -3
  else
    warn "no /chatter message within 240s with the default RMW (Fast DDS)."
    warn "ROS 2 CLI startup is slow: run talker and listener by hand (INSTALL.md section 4) before trying Zenoh."
  fi
  echo "PUBSUB=$PUBSUB time=$((SECONDS - T0))s" >> "$LOG"
  kill -- -"$TALKER" 2>/dev/null || kill "$TALKER" 2>/dev/null || true
  wait "$TALKER" 2>/dev/null || true
  pkill -f "demo_nodes_py/talker" 2>/dev/null || true   # make sure no talker is left running
fi

# ---------------------------------------------------------------------------
log "7/7 Done in $((SECONDS - T_START))s"
cat <<EOF

  Summary
  -------
  ROS 2 packages installed:$AVAILABLE
  Pub/sub smoke test:       $PUBSUB
  Log with timings:         $LOG

  Next steps (open new terminals with Ctrl-A n, or Cmd-J n on a Mac):
    source ~/.bashrc
    wland ros2 run turtlesim turtlesim_node      # turtlesim window in the page
    ros2 run turtlesim turtle_teleop_key         # in another terminal
    ros2 topic hz /turtle1/pose                  # in a third terminal

  Record the measurements in the table of INSTALL.md, section 9.
EOF
