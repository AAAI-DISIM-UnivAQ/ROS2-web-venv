#!/usr/bin/env bash
# image/build.sh: build the complete ros2jazzy image for unkernel.
#
# One image for every student: unkernel runs the aarch64 guest inside
# WebAssembly, so the same image works in any browser on macOS, Windows 11 or
# Linux, on arm64 or amd64 machines. Only the BUILD machine matters here:
#
#   macOS on Apple Silicon   Docker Desktop; native arm64, fastest
#   Windows 11               WSL2 + Docker Desktop; run this script inside WSL2
#   Linux amd64 or arm64     Docker Engine
#
# On an amd64 build machine the ROS 2 install step runs arm64 binaries through
# QEMU (binfmt); this script registers it. Everything else runs natively.
#
# Usage:
#   image/build.sh                 build image/out/ros2jazzy-<version>.erofs
#   image/build.sh --check         only check the build machine
#   image/build.sh --shell         open a shell in the builder container
#   image/build.sh --page          build unkernel's browser page around image/out/'s
#                                  image into image/out/page/; then serve it with
#                                  python3 image/serve.py (http://localhost:8080/)
#
# Environment:
#   ROS2_IMAGE_VERSION   image version in the file name (default: date, YYYY.MM.DD)
#   UNKERNEL_REF         unkernel commit to build against (default: pinned below)
#   JOBS                 build parallelism (default: all cores)
#   KW_TRACE=1           record the files a boot reads, so they load first
#   PAGE_BASE, COI_SW    --page for GitHub Pages (see image/inner-page.sh)
#
# The unkernel checkout, its toolchain build (about 5 GB, ~12 min the first
# time) and downloads are kept in the Docker volume ros2-web-venv-cache, so
# later builds are much faster.

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"
BUILDER_IMAGE="ros2-web-venv-builder"
CACHE_VOLUME="ros2-web-venv-cache"
# unkernel main on 2026-12-02. Bump deliberately: unkernel changes quickly.
UNKERNEL_REF="${UNKERNEL_REF:-dd108fa943e5bb4c31cb83b2ab378597463beecf}"
ROS2_IMAGE_VERSION="${ROS2_IMAGE_VERSION:-$(date +%Y.%m.%d)}"

mode="build"
case "${1:-}" in
  --check) mode="check" ;;
  --shell) mode="shell" ;;
  --page) mode="page" ;;
  -h|--help) sed -n '2,/^$/p' "$0"; exit 0 ;;
  "") ;;
  *) echo "Unknown option: $1" >&2; exit 2 ;;
esac

say() { printf '\033[1;34m==> %s\033[0m\n' "$*"; }
die() { printf '\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

# --- build machine ----------------------------------------------------------
os="$(uname -s)"
arch="$(uname -m)"
case "$os" in
  Darwin) host="macOS" ;;
  Linux)  if grep -qi microsoft /proc/version 2>/dev/null; then host="Windows (WSL2)"; else host="Linux"; fi ;;
  MINGW*|MSYS*|CYGWIN*) die "run this script inside WSL2, not Git Bash/MSYS (Windows 11: wsl --install, then Docker Desktop with WSL2 integration)" ;;
  *) host="$os" ;;
esac
case "$arch" in
  arm64|aarch64) native_arm64=1 ;;
  x86_64|amd64)  native_arm64=0 ;;
  *) die "unsupported build machine architecture: $arch" ;;
esac
say "Build machine: $host, $arch"

command -v docker >/dev/null || die "Docker not found (Docker Desktop on macOS/Windows, Docker Engine on Linux)"
docker info >/dev/null 2>&1 || die "Docker is installed but not running"

if [ "$native_arm64" = 0 ]; then
  say "amd64 build machine: registering QEMU for arm64 (binfmt)"
  docker run --privileged --rm tonistiigi/binfmt --install arm64 >/dev/null
  docker run --rm --platform linux/arm64 debian:trixie-slim uname -m | grep -q aarch64 \
    || die "arm64 emulation does not work on this machine"
fi

free_gb="$(df -Pk "$repo" | awk 'NR==2{print int($4/1024/1024)}')"
[ "$free_gb" -ge 20 ] || echo "WARNING: only ${free_gb} GB free; the build needs about 20 GB (toolchain + image)"

[ "$mode" = "check" ] && { say "Build machine OK"; exit 0; }

# --- builder image ----------------------------------------------------------
say "Building the builder image ($BUILDER_IMAGE)"
docker build -f "$here/Dockerfile.builder" -t "$BUILDER_IMAGE" "$here"

docker volume create "$CACHE_VOLUME" >/dev/null
# The volume is created root-owned: hand it to the builder user (uid 1000)
docker run --rm -v "$CACHE_VOLUME:/cache" --user root "$BUILDER_IMAGE" chown 1000:1000 /cache

tty_flag=(); [ -t 0 ] && [ -t 1 ] && tty_flag=(-it)
run_args=(--rm ${tty_flag[@]+"${tty_flag[@]}"} --privileged
  -v "$repo:/work"
  -v "$CACHE_VOLUME:/cache"
  -e "UNKERNEL_REF=$UNKERNEL_REF"
  -e "ROS2_IMAGE_VERSION=$ROS2_IMAGE_VERSION"
  -e "JOBS=${JOBS:-}"
  -e "KW_TRACE=${KW_TRACE:-0}"
  -e "PAGE_BASE=${PAGE_BASE:-/}"
  -e "COI_SW=${COI_SW:-0}")

if [ "$mode" = "shell" ]; then
  exec docker run "${run_args[@]}" "$BUILDER_IMAGE" bash
fi
if [ "$mode" = "page" ]; then
  exec docker run "${run_args[@]}" "$BUILDER_IMAGE" bash /work/image/inner-page.sh
fi

say "Building ros2jazzy-$ROS2_IMAGE_VERSION against unkernel $UNKERNEL_REF"
t0=$SECONDS
docker run "${run_args[@]}" "$BUILDER_IMAGE" bash /work/image/inner-build.sh
say "Done in $(( (SECONDS - t0) / 60 )) min. Output in image/out/:"
ls -lh "$here/out"
