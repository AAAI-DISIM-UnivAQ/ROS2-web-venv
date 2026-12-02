# The complete image (Phase 1)

`image/` builds `ros2jazzy-<version>.erofs`: unkernel's Debian 13 image with
ROS 2 Jazzy, turtlesim and the Python tools already installed, so students
install nothing. Status: first successful build on 2026-12-02 (Apple Silicon Mac: 12 min for unkernel's setup the first time, then about 8 min for the image; 312 MiB).

## One image for every student

unkernel runs an aarch64 Linux guest inside WebAssembly. The browser executes
the same guest code on any host, so one image serves every student:

| Student machine | Image |
|---|---|
| macOS (Apple Silicon or Intel) | `ros2jazzy-<version>.erofs` |
| Windows 11 (amd64 or arm64) | the same file |
| Linux (amd64 or arm64) | the same file |

Several URLs make sense as **mirrors** of that one file, for availability and
speed, not as one image per OS. The page tries them in order
(`web/image-sources.js`).

## Build

Any of these build machines works; the output is identical:

| Build machine | Needs | Notes |
|---|---|---|
| macOS, Apple Silicon | Docker Desktop | native arm64, fastest |
| Windows 11 | WSL2 + Docker Desktop (WSL2 integration on) | run the script **inside WSL2**, from a clone in the WSL2 file system |
| Linux amd64 / arm64 | Docker Engine | on amd64 the ROS 2 install runs through QEMU (slower) |

```bash
image/build.sh --check     # check Docker, arm64 emulation, disk space
image/build.sh             # build; output in image/out/
```

About 20 GB of free disk space. The first run builds unkernel's toolchain and
kernels (setup.sh); they stay in the Docker volume `ros2-web-venv-cache`, so
later runs only rebuild the image. `image/build.sh --shell` opens a shell in
the builder container for debugging.

Output in `image/out/` (git-ignored):

- `ros2jazzy-<version>.erofs`: the image
- `ros2jazzy-<version>.erofs.sha256`
- `image.json`: name, version, file, size, sha256, unkernel commit
- `distros.json`: unkernel's index for the image

## How it works

1. `build.sh` (host): checks the machine, registers QEMU arm64 on amd64,
   builds the builder container (`Dockerfile.builder`: Zig 0.16, Node 26,
   LLVM 21) and runs `inner-build.sh` in it.
2. `inner-build.sh` (container): checks out unkernel at a pinned commit
   (`UNKERNEL_REF`), runs its `./setup.sh`, then unkernel's own Debian distro
   build (`guest/build.sh distro debian`) with one hook added before its
   services step.
3. The hook, `distro/ros2jazzy/ros-install.sh`, installs ROS 2 in a chroot of
   the staged root: rospian key (fingerprint checked), `ros-jazzy-ros-base`,
   `demo-nodes-py`, `turtlesim`, the Qt Wayland plugin that turtlesim needs,
   plus optional packages (rqt, rqt_graph, turtle_tf2_py, rmw_zenoh_cpp,
   colcon, pytest, Mesa tools) when available. It installs
   `/etc/profile.d/ros2-web-venv.sh`, sourced by every bash shell (ROS setup,
   `ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST`, `QT_QPA_PLATFORM=wayland`,
   the student workspace `$ROS2_WS`, `/data/ws` on the data disk).
4. unkernel's build packs the tree as erofs with its boot-file layout; then a
   smoke test boots it in unkernel's Node VM and imports `rclpy`.

Everything unkernel adds to Debian (kw-init, the wland relay for windows,
xwayland-satellite, the `user` account) comes from upstream unchanged; inside
the guest the image still reports itself as `debian`.

## Test locally in the browser

No Node on the host: the page is built in the builder container, then served
with plain Python 3.

```bash
image/build.sh --page        # unkernel's page + the image -> image/out/page/
python3 image/serve.py       # http://localhost:8080/
```

Open http://localhost:8080/ in Chrome, Edge or another Chromium-based browser
(on Firefox the OPFS data disk fails, so `/data` is not saved), set Settings > Session >
Suspend to "After 5 min", then in the terminal:
`ros2 run turtlesim turtlesim_node`.

`python3 -m http.server` is not enough: unkernel reads the image with HTTP
Range requests and refuses a server that sends the whole file instead.
`serve.py` is `http.server` plus Range support, the cross-origin isolation
headers (4 CPUs) and the `.wasm` MIME type; standard library only.

The page is unkernel's own (`web/` of the unkernel checkout), with the image
served under the name `debian`, which turns on its Debian features (guest GL,
Wayland windows). Its changes live in `/data/distros/debian/` on the data
disk of `localhost:8080`, separate from unkernel.dev's.

## Publish on GitHub Pages

`.github/workflows/pages.yml` publishes the page with the image. The image is
built on the instructor's machine and handed over as a GitHub Release:

1. Once: Settings > Pages > Build and deployment > Source: **GitHub Actions**.
2. `image/build.sh`, then create a Release (Releases > Draft a new release,
   tag for example `image-2026.12.02`) with three assets from `image/out/`:
   `ros2jazzy-<version>.erofs`, `ros2jazzy-<version>.erofs.sha256` and
   `distros.json`. Release assets can be up to 2 GB each.
3. Publishing the Release starts the workflow (Actions > Pages; also runnable
   by hand with a tag). It rebuilds unkernel at the same pinned commit in the
   builder container, builds the page with `PAGE_BASE=/<repo>/` and
   `COI_SW=1`, checks the sha256 and deploys page + image.

The site is `https://<org>.github.io/<repo>/`. GitHub Pages cannot send the
COOP/COEP headers, so the workflow adds coi-serviceworker (the page reloads
once on the first visit, then runs cross-origin isolated with up to 4 CPUs).
Pages from a private repository need a paid or education plan for the
organization.

Other mirrors (R2, Hugging Face) stay possible later through
`web/image-sources.js`, for our own page in Phase 2.

Known limits:

- Reproducibility: the ROS 2 step runs `apt-get update` against the live
  Debian and rospian archives, so two builds on different days can differ.
  `image.json` records the unkernel commit; the image records the ROS package
  versions in `/usr/lib/ros2-web-venv-packages`.
- apt's source cache is not in the image: the first `apt` command in the
  guest takes about 12 s longer.
- Size: 312 MiB (2026-12-02). Over the 100 MB git file limit, under the
  ~1 GB GitHub Pages site limit.
