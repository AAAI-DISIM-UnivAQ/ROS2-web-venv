# ROS2-web-venv

A teaching environment for learning **ROS 2** directly in the browser, with nothing to install and no server.
It is designed for the *Intelligent Systems and Robotics Laboratory* course (DISIM, University of L'Aquila).

> **Status:** feasibility phase (Phase 0). Not yet ready for classroom use.

## Idea

Each student opens a web page and gets a real Linux system with ROS 2 ready to use: a terminal, an editor and graphical windows (turtlesim, rqt), all inside a browser tab.

The environment is built on [unkernel](https://github.com/pithings/unkernel), a Linux kernel compiled to WebAssembly that runs unmodified **aarch64 (arm64)** Linux binaries on a JIT-backed emulator. This means the regular arm64 ROS 2 packages can be used as they are: no recompilation and no port of ROS 2 to WebAssembly.

```
GitHub Pages (static files)
  └─ web app; one complete arm64 Linux image with ROS 2 Jazzy preinstalled,
     served from a list of mirrors
        │
Student's browser
  ├─ terminal, editor, Wayland windows (turtlesim, rqt)
  └─ unkernel: Linux in WASM, up to 4 CPUs, persistent disk in the browser
        └─ Debian 13 arm64 + ROS 2 Jazzy: Python nodes (rclpy), ros2 CLI, colcon
```

Main choices:

| Layer | Choice |
| --- | --- |
| Kernel | unkernel (Linux 7.x in WebAssembly, aarch64 user space) |
| Distribution | Debian 13 arm64 (unkernel's distro), one image for macOS, Windows and Linux students |
| ROS 2 | Jazzy Jalisco, arm64 packages from [rospian](https://rospian.github.io/rospian-repo) |
| Exercise language | Python (rclpy) |
| Middleware | Fast DDS over loopback; local Zenoh as the alternative |
| Simulation | turtlesim first, then Gazebo or a 2D simulator |
| Hosting | GitHub Pages, no backend |

## Learning path

The exercises follow the official ROS 2 turtlesim tutorials:

1. Environment and CLI: nodes, topics, `ros2 topic echo/pub`
2. Publisher in Python
3. Subscriber in Python
4. Services: spawn, teleport, set_pen
5. Parameters and rqt
6. Launch files
7. Actions: rotate_absolute
8. tf2: one turtle follows another
9. An `ament_python` package built with colcon
10. Mobile robot: `/cmd_vel`, `/odom`, `/scan` (later phase)

Each exercise will ship with instructions, starter code and an automated test.

## Roadmap

| Phase | Scope |
| --- | --- |
| 0. Feasibility | ROS 2 Jazzy, rclpy and turtlesim on unkernel; performance measurements |
| 1. Image and hosting | Complete Debian 13 arm64 image with ROS 2 Jazzy and all exercise dependencies, hosted statically on mirrors (in progress: [image/](image/README.md)) |
| 2. Workbench | Terminal, editor, windows, loading and checking exercises |
| 3. Exercises and testing | Exercises 1-9, pilot with students |
| 4. Simulation | Gazebo in the VM or a 2D simulator in JavaScript |

## Try it now

Open https://unkernel.dev/?mem=4096 in a fresh browser window, boot Debian, set **Settings > Session > Suspend** to **"After 5 min"**, then in the Terminal:

```bash
git -v                      # installs the git client on first use
git clone https://github.com/AAAI-DISIM-UnivAQ/ROS2-web-venv.git
cd ROS2-web-venv
bash install.sh
```

Step-by-step instructions, the measurements to record and the go/no-go criteria are in [INSTALL.md](INSTALL.md).

Browser requirements: Chrome or Edge 137+ (recommended), Firefox 153+, Safari 27+ (desktop). On Firefox the persistent disk does not work yet: the workspace is kept in memory and lost on reload.

## Planned repository layout

```
web/         web app (terminal, editor, windows)
bridge/      rclpy node linking the VM to the page over vsock
image/       build of the complete Debian 13 arm64 + ROS 2 Jazzy image (erofs)
exercises/   exercises with instructions, starter code and tests
sim/         simulation (phase 4)
```

## Contributing

Students of the course can contribute through pull requests, mainly to `exercises/` and `web/`. Every PR must pass the automated tests. Changes to `image/` are reserved to the instructors.

## Credits

- [unkernel](https://github.com/pithings/unkernel) by Pooya Parsa
- [ROS 2](https://docs.ros.org/en/jazzy/) by Open Robotics
- [rospian](https://github.com/rospian/rospian-repo), ROS 2 Jazzy packages for Debian Trixie arm64, used in the Phase 0 tests

## License

This project is licensed under the [GNU General Public License v3.0 or later](LICENSE) (SPDX: `GPL-3.0-or-later`).

Third-party components keep their own licenses: unkernel (kernel and emulator GPL-2.0, JavaScript SDK MIT), ROS 2 (mostly Apache-2.0), and the distribution packages installed in the guest.
