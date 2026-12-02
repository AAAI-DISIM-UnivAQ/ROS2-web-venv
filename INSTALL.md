# INSTALL: ROS 2 Jazzy on unkernel.dev (Phase 0)

Goal: check within a few hours whether ROS 2 Jazzy, rclpy and turtlesim work inside unkernel in the browser, and collect the measurements for the go/no-go decision.

This test uses the **Debian 13 (trixie) arm64** image that unkernel.dev already provides, plus the community **rospian** repository (ROS 2 Jazzy for Debian Trixie arm64, hosted on GitHub Pages). The final product uses the same base (Debian 13 + rospian), shipped as a complete prebuilt image built by `image/build.sh`: students will not run this install. Here the only question is whether the environment holds up.

References:
- unkernel: https://github.com/pithings/unkernel
- rospian: https://github.com/rospian/rospian-repo

---

## Quick path: install.sh

`install.sh` runs sections 1-3 and 5-6 below in one go, checks the rospian key fingerprint, records timings in `~/ros2-install.log` and ends with a pub/sub smoke test.

1. Open a fresh window on https://unkernel.dev/?mem=4096 and boot Debian.
2. In Settings set **Session > Suspend** to **"After 5 min"**.
3. Get the repository into the VM. `git -v` makes the page install the git client on first use, then clone:

   ```bash
   git -v
   git clone https://github.com/AAAI-DISIM-UnivAQ/ROS2-web-venv.git
   cd ROS2-web-venv
   ```

   If the clone fails (for example while the repository is private), paste the script instead: `cat > install.sh`, paste, then Ctrl-D.

4. Run it:

   ```bash
   bash install.sh            # ros-base, demo nodes, turtlesim, graphics
   bash install.sh --zenoh    # also rmw_zenoh_cpp
   bash install.sh --full     # also rqt, rqt_graph, turtle_tf2_py
   ```

The sections below describe the same steps by hand.

---

## 0. Prerequisites

- Desktop browser: Chrome or Edge 137+ (recommended), Firefox 153+, Safari 27+.
- Open the page with more guest memory:

  ```
  https://unkernel.dev/?mem=4096
  ```

- Check the environment in the page's Terminal:

  ```bash
  cat /etc/os-release | head -3   # expected: Debian GNU/Linux 13 (trixie)
  uname -m                        # expected: aarch64
  nproc                           # available CPUs (up to 4)
  free -m                         # guest memory
  df -h / /data 2>/dev/null       # space on the persistent data disk (OPFS)
  ```

  If Alpine boots instead of Debian, pick Debian in the page's Settings.

- **Required:** in the page's Settings, set **Session > Suspend** to **"After 5 min"**. With the default setting the system freezes as soon as the browser window loses focus, which stops running nodes and long `apt` installs.
  Changes stay in the browser across reloads. Settings can export and reset the disk.

User: `user`, with passwordless `sudo`. More terminals: Ctrl-A n (⌘J n on a Mac) or `+` on the Terminal's tabs.

---

## 1. Base tools and UTF-8 locale

```bash
sudo apt-get update
sudo apt-get install -y curl gnupg ca-certificates locales

# ROS 2 needs a UTF-8 locale
sudo sed -i 's/^# *en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen
sudo locale-gen
echo 'export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8' >> ~/.bashrc
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
```

---

## 2. rospian repository

```bash
# Note: the key URL given in the rospian README returns 404.
# The correct key is under /public/ (fingerprint 1DA7 7376 628C 1D73 C385 0854 EFDD 7DE4 DE41 1677).
curl -fsSL https://rospian.github.io/rospian-repo/public/rospian-archive-keyring.asc \
  | gpg --dearmor | sudo tee /usr/share/keyrings/rospian-archive-keyring.gpg >/dev/null

# Check the fingerprint
gpg --show-keys --with-fingerprint /usr/share/keyrings/rospian-archive-keyring.gpg

echo "deb [arch=arm64 signed-by=/usr/share/keyrings/rospian-archive-keyring.gpg] https://rospian.github.io/rospian-repo trixie-jazzy main" \
  | sudo tee /etc/apt/sources.list.d/rospian.list

sudo apt-get update
```

Check that the required packages are available:

```bash
apt-cache policy ros-jazzy-ros-base
apt-cache search --names-only '^ros-jazzy-(turtlesim|demo-nodes-py|rqt|turtle-tf2-py|rmw-zenoh-cpp)$'
```

---

## 3. ROS 2 Base

Measure the install time (it is one of the go/no-go measurements):

```bash
time sudo apt-get install -y ros-jazzy-ros-base ros-jazzy-demo-nodes-py
df -h /                          # space used after the install
```

Set up the environment:

```bash
cat >> ~/.bashrc <<'EOF'
source /opt/ros/jazzy/setup.bash
export ROS_DOMAIN_ID=0
export ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST
EOF
source ~/.bashrc
```

Quick check:

```bash
time ros2 pkg list | wc -l
```

---

## 4. Test 1: Python talker and listener

Terminal A:

```bash
time ros2 run demo_nodes_py talker
```

Terminal B (Ctrl-A n):

```bash
ros2 run demo_nodes_py listener
```

Terminal C, actual rate and graph:

```bash
ros2 topic hz /chatter
ros2 node list
ros2 topic list
```

Expected: the listener prints `I heard: [Hello World: N]` about once per second.

### If the listener receives nothing: try Zenoh

In Phase 0 Fast DDS worked over loopback (2026-12-02), so this is only a fallback. If DDS discovery fails, use a Zenoh router in the same VM:

```bash
sudo apt-get install -y ros-jazzy-rmw-zenoh-cpp
echo 'export RMW_IMPLEMENTATION=rmw_zenoh_cpp' >> ~/.bashrc
source ~/.bashrc

ros2 run rmw_zenoh_cpp rmw_zenohd       # dedicated terminal, keep it running
```

Then repeat talker and listener in two other terminals.

---

## 5. Test 2: graphics (GL and Wayland)

First check that the virtual GPU works:

```bash
sudo apt-get install -y mesa-utils libegl-mesa0 libgles2 foot fonts-dejavu-core
eglinfo -B -p gbm | grep -i renderer    # expected: virgl (<host GPU>)
wland foot                              # a terminal window should open in the page
```

---

## 6. Test 3: turtlesim

```bash
sudo apt-get install -y ros-jazzy-turtlesim

# Which Qt does turtlesim use? Needed to pick the Wayland plugin
ldd /opt/ros/jazzy/lib/turtlesim/turtlesim_node | grep -i -o 'libQt[0-9]Core' | sort -u
```

- If `libQt5Core` shows up: `sudo apt-get install -y qtwayland5`
- If `libQt6Core` shows up: `sudo apt-get install -y qt6-wayland`

Start it:

```bash
QT_QPA_PLATFORM=wayland wland ros2 run turtlesim turtlesim_node
```

In another terminal:

```bash
ros2 run turtlesim turtle_teleop_key        # arrow keys move the turtle
```

In a third terminal, the services and actions used in the exercises:

```bash
ros2 service call /spawn turtlesim/srv/Spawn "{x: 2.0, y: 2.0, theta: 0.0, name: 'turtle2'}"
ros2 service call /turtle1/set_pen turtlesim/srv/SetPen "{r: 255, g: 0, b: 0, width: 3, 'off': 0}"
ros2 action send_goal /turtle1/rotate_absolute turtlesim/action/RotateAbsolute "{theta: 1.57}"
ros2 topic hz /turtle1/pose
```

If the window does not open with `QT_QPA_PLATFORM=wayland`, note the error and try without the variable.

---

## 7. Test 4 (optional): rqt and tf2

```bash
sudo apt-get install -y ros-jazzy-rqt ros-jazzy-rqt-graph ros-jazzy-turtle-tf2-py
QT_QPA_PLATFORM=wayland wland rqt_graph
ros2 launch turtle_tf2_py turtle_tf2_demo.launch.py
```

---

## 8. Comparison with a single CPU

Reload with `https://unkernel.dev/?mem=4096&cpus=1` and repeat Test 1 and Test 3. On GitHub Pages, without the `coi-serviceworker` service worker, we would get a single CPU: this measurement shows how much that matters.

---

## 9. Measurements to record

| Measurement | Command | 4 CPUs | 1 CPU |
| --- | --- | --- | --- |
| `apt-get install` time for ros-base | `time sudo apt-get install ...` | | |
| Space used after ros-base + turtlesim | `df -h /` | | |
| `ros2 pkg list` startup | `time ros2 pkg list` | | |
| Time to the talker's first message | by eye or `time` | | |
| `/chatter` rate | `ros2 topic hz /chatter` | | |
| `/turtle1/pose` rate (expected ~62 Hz) | `ros2 topic hz /turtle1/pose` | | |
| turtlesim smoothness with teleop | qualitative | | |
| Working RMW | Fast DDS or Zenoh | | |
| Memory used | `free -m` | | |
| Browser and computer used | | | |

---

## 10. Go/no-go criteria

- **Go:** talker and listener communicate (with Fast DDS or Zenoh), turtlesim opens and responds to teleop, services and actions work.
- **No-go:** ROS 2 does not start, nodes cannot communicate with any RMW, or turtlesim cannot be opened at all. In that case we evaluate a canvas-based viewer or plan B (ROS2WASM).

Record the errors you hit and the measurements at the end of this file.
