# HANDOFF: ROS 2 in the browser with unkernel

Plan and current status of the project, as of 2026-12-01.
Source plan document: https://claude.ai/artifact/QVJ6uHPycSyBbKERFk9Bjv

## Summary

Run the official ROS 2 Jazzy arm64 packages (Ubuntu 24.04, Tier 1) inside [unkernel](https://github.com/pithings/unkernel), which runs unmodified aarch64 Linux binaries in the browser. Everything is served as static files from GitHub Pages, with one VM per student. ROS 2 is not compiled. A complete read-only image (Ubuntu 24.04 arm64, ROS 2 Jazzy and everything the exercises need) is built once with `apt` and served as is, so no student installs anything. The first teaching milestone is the original turtlesim, opened as a window in the page, with Python exercises.

### Constraints agreed with the instructor

- **Purpose:** teaching, as soon as possible.
- **Student language:** Python only (rclpy).
- **Simulation:** turtlesim first, then Gazebo if the environment can handle it. CoppeliaSim (ZMQ Remote API) may be considered.
- **Hosting:** GitHub Pages only, so no server.
- **Development:** the instructor builds it; students use it and contribute through pull requests. The repository becomes public after testing.
- **Documentation language:** English for everything in the repository.
- **License:** GPL-3.0-or-later.

### Direct consequences

- Without a server there is no Wisp proxy, so the VM has no Internet access. It needs none: ROS 2, turtlesim, rqt, colcon and the exercise dependencies are already in the read-only image. The only writes are the student's, on the OPFS data disk.
- With Python only, nobody compiles C++ in the browser, which lowers the performance risk considerably.
- unkernel opens Wayland and X11 apps as page windows, with OpenGL on WebGL2, so the original turtlesim (Qt) should run as is. To be verified in Phase 0. Fallback: a canvas viewer fed through a bridge.
- Gazebo becomes worth trying (virtual GPU, up to 4 CPUs), but floating point always runs on the interpreter, so it will be slow. Phase 4 tests it; if it cannot keep up, a 2D JavaScript simulator connected through topics replaces it.
- CoppeliaSim with the ZMQ Remote API needs an instance reachable over TCP. Without a server, the only option is running it inside the VM (x86-64 through box64), which is unverified and probably slow.

## Verified facts about unkernel

unkernel runs a Linux 7.x kernel compiled to WebAssembly and unmodified **aarch64 (arm64)** user programs on a JIT-backed emulator. Confirmed by booting unkernel.dev: Debian 13 trixie, `uname` aarch64, 4 CPUs. The project started with a riscv64 user space and moved to aarch64 in mid-November 2026.

| Topic | Verified state (README, 2026-12-01) | Effect on the plan |
| --- | --- | --- |
| Guest architecture | aarch64 ARMv8.0-A with FP, AdvSIMD, LSE atomics; JIT to WASM | Distribution arm64 packages usable as they are |
| ROS 2 binaries | Jazzy has official arm64 packages for Ubuntu 24.04 (Tier 1); a community repository (rospian) exists for Debian 13 | No compilation: packages installed with `apt` when the image is built |
| Distribution | Alpine 3.24 and Debian 13 ready; systemd also boots Ubuntu 26.10; new distributions are added as erofs images | Complete Ubuntu 24.04 arm64 image built by us |
| Disk images | erofs distro image read lazily with Range requests; changes on a persistent data disk in OPFS or IndexedDB | Complete image read on demand, only the blocks used; persistent workspace |
| Network | Outbound TCP only (host sockets or Wisp); UDP only for DHCP and DNS; no IPv6, no inbound connections; `fetchRoutes` redirects HTTP URLs; tailnet option | No network needed at runtime; RMW over loopback; tailnet to reach robots later |
| CPU | Up to 4 CPUs on the page, only when the page is cross-origin isolated; otherwise 1 | On Pages, `coi-serviceworker` is needed to get COOP/COEP |
| Graphics | Wayland and X11 windows in the page; Mesa on WebGL2, Vulkan on WebGPU | turtlesim, rqt and maybe RViz2 as native apps |
| JS-guest bridge | vsock, pty through `spawn()`, `exec()`, shm, host commands, 9p mounts | Terminal, data bridge, exercise loading |
| Snapshots | Save and resume a running VM, only with unchanged disks and the same CPU count | Fast start worth evaluating, not guaranteed |
| Performance | Syscalls and fork close to native; heavy computation much slower; floating point always interpreted | Few nodes at low rates; Gazebo at risk |
| Maturity | Very fast development: architecture changed in November, kernel built on 2026-11-30 | Pin a version in the repository and keep a fork |

Browser requirements: JSPI, so Chrome or Edge 137+, Firefox 153+, Safari 27+. GitHub Pages cannot set COOP/COEP headers, but the `coi-serviceworker` service worker adds them client side; without it the VM still works on a single CPU.

## Architecture (GitHub Pages only)

Each student runs an unkernel VM in their own browser tab. GitHub Pages only serves static files, and all ROS traffic stays inside the VM.

```
GitHub Pages
  web app + complete erofs image: Ubuntu 24.04 arm64, ROS 2 Jazzy,
  turtlesim, rqt, colcon, exercise dependencies (hosting: see below)
        |  Range reads: only the blocks actually used are downloaded
        v
Student's browser (cross-origin isolated with coi-serviceworker)
  Terminal (xterm.js, ros2)  Editor (CodeMirror, .py)  App windows (Wayland: turtlesim, rqt)  Exercises
        |
  unkernel JS SDK: createKernel, vsock, spawn on pty, persistent data disk in OPFS
        |  vsock, pty, Wayland
        v
  unkernel VM: Linux kernel in WASM, aarch64 user space, up to 4 CPUs
    Ubuntu 24.04 arm64, official ROS 2 Jazzy, no Internet access
    ros_web_bridge (rclpy, JSON over vsock) | turtlesim (Qt on Wayland, GL) | student nodes (rclpy) | ros2 CLI, colcon
    RMW over loopback: Fast DDS LOCALHOST only (verified in Phase 0)
```

The page loads one complete erofs image with everything preinstalled. unkernel mounts it read-only and reads it lazily with Range requests, so a student downloads only the blocks that are actually used, and the browser cache keeps them. Nobody runs `apt` and nothing has to be installed on first start.

The student's workspace lives in `/data/ws` on the OPFS data disk, outside the image's overlay, so it survives a new image version.

The terminal uses `spawn()` on a pty, so it is a real bash with `ros2`. turtlesim and rqt open as Wayland windows of the page. The bridge is a small rclpy node that forwards over vsock the data the page shows outside the windows, such as exercise status. A button exports and imports the workspace as a zip.

## Complete image: build and hosting

**Content.** Ubuntu 24.04 arm64 with `ros-jazzy-ros-base`, `ros-jazzy-demo-nodes-py`, `ros-jazzy-turtlesim`, `ros-jazzy-rqt`, `ros-jazzy-rqt-graph`, `ros-jazzy-turtle-tf2-py`, `ros-jazzy-rmw-zenoh-cpp`, `python3-colcon-common-extensions`, `python3-pytest`, Mesa and the Qt Wayland plugin. Docs, man pages and apt caches are removed to save space.

**Build.** On an Apple Silicon Mac, natively in arm64:

1. `docker build --platform linux/arm64` from `ubuntu:24.04`, with the official ROS 2 apt repository and the packages above.
2. `docker export` of the container to a rootfs.
3. `mkfs.erofs` with compression (lz4hc or zstd), following unkernel's `guest/README.md` on how to add a distro.
4. Boot test with `npx unkernel` before publishing.

Each image gets a version in its name (for example `ros2-jazzy-2026.1.erofs`). A new version gets a fresh overlay, while `/data/ws` stays as it is.

**Hosting.** The compressed image will likely be several hundred MB; the real size is measured in Phase 1. That is above the 100 MB per-file limit for files committed to git. Options, in order of preference:

1. **Pages deployed from GitHub Actions** (`upload-pages-artifact`): the image is a build artifact, not committed to git, so the 100 MB git limit does not apply, but the site limit of about 1 GB does. To verify: any per-file limit of the Pages deployment, and Range support on large files.
2. **Chunks under 100 MB** read through a small custom block device in the page (the SDK accepts any `BlockDevice`). To verify: that the root image can be given as a `BlockDevice` and not only as a URL.
3. **Static object storage with CORS and Range** (for example Cloudflare R2 or Hugging Face): still no server to run, but outside GitHub Pages.

Git LFS is not an option: GitHub Pages does not serve LFS files.

**Exporting the disk from unkernel.dev is not a substitute.** Settings can export the data disk, but it only holds the overlay changes on top of unkernel.dev's own Debian image, which changes often, and importing it elsewhere is not documented. It is fine as a backup of a Phase 0 session, not for distribution.

## Phases, timing and go/no-go

About 5-7 weeks of work to reach the classroom with turtlesim and exercises 1-9. Phase 0 can start today on unkernel.dev, which already has Debian 13 and Internet access: a few hours are enough to know whether ROS 2 and turtlesim run.

| Phase | Duration (estimate) | Content | Gate at the end |
| --- | --- | --- | --- |
| 0. Feasibility | 1-2 weeks | On unkernel.dev (Debian 13): apt install of ROS 2 Jazzy, turtlesim in a window, measurements. Minimal Ubuntu 24.04 arm64 erofs image booted locally with `npx unkernel`. rclpy talker and listener; boot time, RAM, CPUs with and without isolation. No ROS 2 compilation. | **Go/no-go:** rclpy and turtlesim run in the browser. If not, plan B. |
| 1. Complete image and hosting | 1-2 weeks | Complete Ubuntu 24.04 arm64 erofs image with ROS 2 Jazzy and all exercise dependencies, built on the Mac. Measure its size, choose the hosting option, verify Range reads. `coi-serviceworker`. GitHub Actions workflow to deploy the page. | Image boots from the hosted URL; turtlesim starts with no install |
| 2. Workbench | 1-2 weeks | Terminal, editor, Wayland windows, exercise loading. `ros_web_bridge` over vsock to check exercises. | Exercises 1-4 completed on a lab PC |
| 3. Exercises and testing | 2 weeks | Exercises 1-9 with pytest tests and a Check button. Pilot with 3-5 students on Chrome and Firefox. PR template and CI for student contributions. | Release to the course; the repository becomes public |
| 4. Simulation | after release | Gazebo in the VM; if too slow, a 2D JavaScript simulator. Exercise 10: `/cmd_vel`, `/odom`, `/scan` on a mobile robot. | |

Durations are estimates, not measurements. The quick test on unkernel.dev uses Debian 13 with the rospian community repository, because that image is already available. The final product uses Ubuntu 24.04 with the official packages, the Tier 1 platform for Jazzy.

**Required setting on unkernel.dev:** in Settings > Session > Suspend choose "After 5 min". With the default setting the system freezes as soon as the browser window loses focus, which stops running nodes and installs. Our own page (Phase 2) must handle suspension the same way and tell students about it.

## Plan B (static)

Plan B is ROS2WASM: ROS 2 compiled to WebAssembly, already published for teaching and also hostable on GitHub Pages ([arXiv 2409.09941](https://arxiv.org/abs/2409.09941), [ROSCon 2023 talk](https://roscon.ros.org/2023/talks/ROS_2_On_the_Browser_with_WebAssembly_for_Teaching_Robotics.pdf), [rmw_wasm](https://github.com/ros2wasm/rmw_wasm)).

- **Pros:** no emulation and no disk image of hundreds of MB. Uses RoboStack/emscripten-forge packages and integrates with JupyterLite.
- **Cons:** based on Humble, with its own middleware (`rmw_wasm`) and a subset of packages. Not a real Linux: no full `ros2` terminal, no `colcon`.
- **Intended use:** only if Phase 0 fails. With the official arm64 packages usable as they are, the chance of needing it is low. The exercises can be reused almost unchanged.

To check: maintenance status of the project and package versions as of December 2026.

## Exercise path

The exercises follow the official ROS 2 turtlesim tutorials, and turtlesim runs here in its original version, so the existing documentation applies without changes. All exercises are in Python and run inside the same VM.

| # | Topic | Exercise | Technical prerequisite |
| --- | --- | --- | --- |
| 1 | Environment and CLI | `ros2 node list`, `ros2 topic echo /turtle1/pose`, `ros2 topic pub` on `cmd_vel` | turtlesim window, terminal |
| 2 | Publisher | rclpy node that makes the turtle draw a square | Editor, persistence |
| 3 | Subscriber | Node that reads the pose and stops at the border | Same |
| 4 | Services | `/spawn`, `/kill`, `/teleport_absolute`, `/set_pen`; Python client | Original turtlesim |
| 5 | Parameters | Background colour as a parameter, `ros2 param`, rqt | rqt window |
| 6 | Launch | Python launch file with two turtles | `ros2 launch` |
| 7 | Actions | `rotate_absolute` with a Python action client | Original turtlesim |
| 8 | tf2 | One turtle follows another (tf2 turtlesim tutorial) | `turtle_tf2_py` |
| 9 | Package | `ament_python` package created with `ros2 pkg create` and built with `colcon` | colcon in the image |
| 10 | Mobile robot | `/cmd_vel`, `/odom`, `/scan`: obstacle avoidance | Phase 4 (Gazebo or 2D simulator) |

Each exercise is a folder with instructions, starter files and an automated test (pytest with rclpy). The page offers "Load exercise" and "Check".

## Repository layout and student contributions

A single repository, `ROS2-web-venv`: GitHub Actions publishes the page to Pages; the ROS image is built in a separate pipeline.

```
ROS2-web-venv/
  web/            # Vite + TypeScript app: terminal, CodeMirror editor, Wayland windows
  bridge/         # ros_web_bridge (Python, guest): rclpy <-> JSON over vsock
  image/          # arm64 Dockerfile: complete Ubuntu 24.04 + ROS 2 Jazzy rootfs -> erofs (erofs-utils)
  exercises/      # 01-cli ... 10-mobile: instructions, starter code, pytest tests
  sim/            # phase 4: Gazebo launch or 2D JavaScript simulator
  vendor/unkernel # pinned version (locked npm package and fork)
  .github/        # workflows: web build + Pages deploy with the image as an artifact
```

Rules for student pull requests:

- Contributions mostly target `exercises/` and `web/`. PR template with a checklist: green pytest run and a screenshot.
- CI on every PR: lint, bridge tests in Node with headless unkernel, a VM smoke boot with one exercise.
- `image/` is reserved to the instructor: every change produces a new image version. Students' workspaces in `/data/ws` are not affected.
- Licenses: the project is GPL-3.0-or-later; unkernel's kernel and emulator are GPL-2.0 and its JS SDK is MIT; ROS 2 is mostly Apache-2.0.

## Risks

With aarch64 the biggest risk, compiling ROS 2, is gone. Three risks remain to be measured: speed of Python and rclpy under emulation, size and hosting of the complete image, and turtlesim behaviour on Wayland.

| Risk | Impact | Mitigation |
| --- | --- | --- |
| Slow Python and rclpy: interpreted startup, floating point always interpreted | High | Measure in Phase 0; 4 CPUs with coi-serviceworker; low rates (10-30 Hz); snapshot of a booted VM if the disks allow it |
| Complete image too large for Pages (about 1 GB per site, 100 MB per git file) | Medium | Only the packages the exercises need, docs stripped, compressed erofs; Pages artifact deploy, then chunks, then R2 or Hugging Face |
| Slow first start while blocks are downloaded | Medium | Range reads fetch only what is used; browser cache for later starts; measure in Phase 1 |
| DDS discovery over loopback | Resolved | Verified in Phase 0: Fast DDS with `ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST` works inside the VM |
| turtlesim or rqt do not open on Wayland or X11 | Medium | XWayland or Qt variables (`QT_QPA_PLATFORM`); fallback: canvas viewer through the bridge |
| unkernel changes quickly | Medium | Pinned version and fork in the AAAI-DISIM-UnivAQ organization |
| Students' machines with little RAM or old browsers | Medium | Check page using `checkSupport()` and tests on lab PCs |
| The page freezes when the window loses focus | Medium | Suspend set to "After 5 min" on unkernel.dev; equivalent handling in our page |

## Open points

- [ ] Start date of the lab sessions (sets the Phase 0 go/no-go deadline)
- [ ] Number of students and type of machines (personal laptops or lab PCs, RAM)
- [ ] An Apple Silicon Mac or an arm64 Linux machine to build the complete image natively (x86 needs QEMU, slower)
- [x] License: GPL-3.0-or-later
- [ ] CoppeliaSim with the ZMQ Remote API needs an instance reachable over TCP: without a server, the only option is running it in the VM (x86-64 through box64, unverified and probably slow)

## Current status (2026-12-01)

Files in the repository (committed and pushed to `origin/main`):

| File | Content |
| --- | --- |
| `README.md` | Project introduction, architecture, learning path, roadmap, layout, contributing, credits |
| `INSTALL.md` | Step-by-step Phase 0 guide on unkernel.dev, measurement table, go/no-go criteria |
| `install.sh` | Script that automates the Phase 0 setup on a fresh unkernel.dev Debian session (`--zenoh`, `--full`); syntax checked, not yet run on unkernel |
| `LICENSE` | GNU GPL v3 |
| `HANDOFF.md` | This file |

Phase 0 results (2026-12-02, unkernel.dev, Debian 13, rospian, `install.sh`):

| Measurement | Value |
| --- | --- |
| Full `install.sh` run (ros-base, demo nodes, turtlesim, graphics) | 7094 s (about 2 h) |
| ROS 2 packages visible to `ros2 pkg list` | 195 |
| `ros2 pkg list` startup | 63 s |
| `install.sh` pub/sub smoke test | FAIL: no message within the 90 s timeout |
| Talker and listener started by hand (INSTALL.md section 4) | Working with the default RMW, Fast DDS (`RMW_IMPLEMENTATION` empty); `ros2 topic hz /chatter` about 2.0 Hz, period 0.31-0.68 s |
| turtlesim | Not tested yet |

Reading of the results:

- The 2-hour install confirms the decision to ship a complete prebuilt image.
- ROS 2 CLI commands take about a minute to start under emulation, so the 90 s smoke-test timeout was too short. `install.sh` now waits 240 s.
- The demo talker publishes at 1 Hz, so 2.0 Hz with periods alternating around 0.3 and 0.7 s points to two talkers publishing: most likely the background talker of the smoke test was still alive (killing `ros2 run` did not stop its child). `install.sh` now starts it in its own process group and stops it fully. To confirm with `ros2 node list` (two `/talker` entries).
- **Fast DDS works inside the VM** with `ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST`: Zenoh is not needed for communication between nodes in the same VM. It stays an option only for reaching external robots later.

Findings so far:

- unkernel.dev boots Debian 13 trixie on aarch64 with 4 CPUs, 2 GiB of memory by default and a 1.5 GiB data disk in OPFS.
- The rospian README gives a signing key URL that returns 404. The correct key is at `https://rospian.github.io/rospian-repo/public/rospian-archive-keyring.asc`, fingerprint `1DA7 7376 628C 1D73 C385 0854 EFDD 7DE4 DE41 1677`. `INSTALL.md` and `install.sh` already use it.
- The manual install on unkernel.dev is slow, which is why the final product ships a complete prebuilt image instead of installing on first start.
- Exporting the unkernel.dev data disk is not a way to share the install: see "Complete image: build and hosting".

Next steps:

1. On a fresh unkernel.dev window (`?mem=4096`, Suspend set to "After 5 min"): `git -v`, `git clone https://github.com/AAAI-DISIM-UnivAQ/ROS2-web-venv.git`, `cd ROS2-web-venv`, `bash install.sh`.
2. Fill in the measurement table in `INSTALL.md` section 9, with 4 CPUs and with `?cpus=1`.
3. Decide go/no-go for Phase 0.
4. If go: build the complete Ubuntu 24.04 arm64 erofs image, measure its size and choose the hosting (Phase 1).

## Sources

- [unkernel README](https://github.com/pithings/unkernel)
- [unkernel.dev](https://unkernel.dev)
- [REP-2000, ROS 2 target platforms](https://reps.openrobotics.org/rep-2000/)
- [rospian APT repository](https://github.com/rospian/rospian-repo)
- [ROS 2 Jazzy packages for Debian Trixie arm64 (rospian), ROS Discourse](https://discourse.openrobotics.org/t/native-ros-2-jazzy-debian-packages-for-raspberry-pi-os-debian-trixie-arm64/51965)
- [ROS2WASM, arXiv 2409.09941](https://arxiv.org/abs/2409.09941)
- [ROS 2 on the Browser with WebAssembly for Teaching Robotics, ROSCon 2023](https://roscon.ros.org/2023/talks/ROS_2_On_the_Browser_with_WebAssembly_for_Teaching_Robotics.pdf)
