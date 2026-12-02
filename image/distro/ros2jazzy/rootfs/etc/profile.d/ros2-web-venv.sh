# /etc/profile.d/ros2-web-venv.sh: ROS 2 Jazzy environment (ros2-web-venv image).
# Sourced once per bash shell, from /etc/bash.bashrc and /etc/profile.

[ -n "${BASH_VERSION-}" ] || return 0
[ -z "${_ros2_web_venv-}" ] || return 0
_ros2_web_venv=1

export LANG="${LANG:-C.UTF-8}"
export ROS_DOMAIN_ID="${ROS_DOMAIN_ID:-0}"
# Fast DDS, discovery on this machine only (verified in Phase 0)
export ROS_AUTOMATIC_DISCOVERY_RANGE="${ROS_AUTOMATIC_DISCOVERY_RANGE:-LOCALHOST}"
# Fallback if DDS misbehaves: export RMW_IMPLEMENTATION=rmw_zenoh_cpp
# (then start the router: ros2 run rmw_zenoh_cpp rmw_zenohd)
export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-wayland}"

[ -r /opt/ros/jazzy/setup.bash ] && . /opt/ros/jazzy/setup.bash

# Student workspace: on the persistent data disk when there is one
# (/data/ws is created for the user at boot by /etc/init.d/ros2-web-venv-ws)
if [ -d /data/ws ] && [ -w /data/ws ]; then
  export ROS2_WS="${ROS2_WS:-/data/ws}"
else
  export ROS2_WS="${ROS2_WS:-$HOME/ws}"
fi
[ -r "$ROS2_WS/install/setup.bash" ] && . "$ROS2_WS/install/setup.bash"
true
