#!/usr/bin/env bash
# image/inner-page.sh: runs inside the builder container (image/build.sh --page).
#
# Builds unkernel's own browser page (web/ of the unkernel checkout, with the
# SDK, terminal, Wayland windows and GL) around the newest image in
# image/out/, and copies the static site to image/out/page/. On the host,
# image/serve.py (plain Python 3) serves it with the headers it needs.
#
# The image is served under the name "debian": unkernel's page enables its
# Debian-only features (guest GL, Vulkan, the Wayland desktop) by that name,
# and our image is unkernel's Debian with ROS 2 on top.
#
# Environment (for the GitHub Pages workflow; defaults suit the local test):
#   PAGE_BASE=/ROS2-web-venv/   the path the site is served under (default /)
#   COI_SW=1                    add coi-serviceworker: GitHub Pages cannot send
#                               the COOP/COEP headers that serve.py sends, and
#                               without them unkernel runs on 1 CPU

set -euo pipefail

src=/cache/unkernel
out=/work/image/out
distros=/cache/serve-distros
PAGE_BASE="${PAGE_BASE:-/}"
case "$PAGE_BASE" in /*/|/) ;; *) echo "PAGE_BASE must start and end with / (got $PAGE_BASE)" >&2; exit 2 ;; esac
say() { printf '\033[1;34m==> %s\033[0m\n' "$*"; }

# unkernel's build (already in the cache after image/build.sh; from scratch in CI)
[ -f "$src/vendor/build/bundle/unkernel.wasm" ] || . /work/image/inner-setup.sh
img="$(ls -t "$out"/ros2jazzy-*.erofs 2>/dev/null | head -1)"
[ -n "$img" ] || { echo "no image in image/out/: run image/build.sh first" >&2; exit 1; }
[ -f "$out/distros.json" ] || { echo "no image/out/distros.json: run image/build.sh again" >&2; exit 1; }

say "Image: $(basename "$img") (served as debian.erofs)"
rm -rf "$distros"; mkdir -p "$distros"
cp "$img" "$distros/debian.erofs"
cp "$out/distros.json" "$distros/distros.json"

# pnpm, at the version unkernel pins, through npm (no global install)
export npm_config_cache=/cache/npm
pnpm() { npm exec --yes "pnpm@$(node -p 'require("/cache/unkernel/package.json").packageManager.split("@")[1]')" -- "$@"; }

cd "$src"
say "Installing the page's dependencies"
pnpm install --frozen-lockfile --store-dir /cache/pnpm-store

cd "$src/web"
export KW_KERNEL=../vendor/build/bundle/unkernel.wasm KW_DISTROS="$distros"
say "Building unkernel's page with the ROS 2 image"
build() { pnpm exec vite build --base "$PAGE_BASE"; }
if ! build; then
  echo "Page build failed; retrying without guest GL and Vulkan (KW_GL=0 KW_VK=0)" >&2
  KW_GL=0 KW_VK=0 build
fi

say "Copying the static page to image/out/page/"
pub=.output/public
# The page's HTML is rendered by Nitro's Node server (no index.html in the
# public files): start the built server here once and save what it serves at /.
if [ ! -f "$pub/index.html" ]; then
  PORT=3999 HOST=127.0.0.1 node .output/server/index.mjs > /tmp/page-server.log 2>&1 &
  srv=$!
  for _ in $(seq 1 50); do
    curl -fsS "http://127.0.0.1:3999$PAGE_BASE" -o "$pub/index.html" 2>/dev/null && break
    curl -fsS http://127.0.0.1:3999/ -o "$pub/index.html" 2>/dev/null && break
    sleep 0.2
  done
  kill "$srv" 2>/dev/null || true
  [ -s "$pub/index.html" ] || { echo "could not get / from the built page server:" >&2; cat /tmp/page-server.log >&2; exit 1; }
  grep -qi '<html' "$pub/index.html" || { echo "/ did not return HTML" >&2; head -c 500 "$pub/index.html" >&2; exit 1; }
  echo "    saved index.html ($(wc -c < "$pub/index.html") bytes) from the page server"
fi

# Under a sub-path (GitHub Pages project site): unkernel's page writes some
# URLs from the site root in its code (the images, its service worker, a few
# static files); Vite's --base covers the rest.
if [ "$PAGE_BASE" != / ]; then
  say "Rewriting root URLs for $PAGE_BASE"
  find "$pub" -type f \( -name '*.js' -o -name '*.mjs' -o -name '*.html' -o -name '*.css' -o -name '*.webmanifest' \) -print0 |
    xargs -0 sed -i -E "s#([\"'\`])/(distros/|vm-sw\.js|vm-ws\.js|vm/|licenses\.md|manifest\.webmanifest|icon-|apple-touch-icon|og\.png|reset\.html)#\1${PAGE_BASE}\2#g"
  # Precompressed copies would now be stale: Pages serves its own compression.
  find "$pub" -type f \( -name '*.br' -o -name '*.gz' -o -name '*.zst' \) -delete
  n=$(grep -rlF "${PAGE_BASE}distros/" "$pub" --include='*.js' | wc -l)
  [ "$n" -gt 0 ] || { echo "the image URL was not found in the page's code (unkernel changed?)" >&2; exit 1; }
fi

if [ "${COI_SW:-0}" = 1 ]; then
  say "Adding coi-serviceworker (cross-origin isolation on GitHub Pages)"
  ( cd /tmp && npm pack --silent coi-serviceworker@0.1.7 >/dev/null && tar -xzf coi-serviceworker-0.1.7.tgz )
  coi=/tmp/package/coi-serviceworker.min.js; [ -f "$coi" ] || coi=/tmp/package/coi-serviceworker.js
  cp "$coi" "$pub/coi-serviceworker.min.js"
  grep -q coi-serviceworker "$pub/index.html" ||
    sed -i "0,/<head[^>]*>/s##&<script src=\"${PAGE_BASE}coi-serviceworker.min.js\"></script>#" "$pub/index.html"
  grep -q coi-serviceworker "$pub/index.html" || { echo "could not add coi-serviceworker to index.html" >&2; exit 1; }
fi

own="$(stat -c %u:%g /work)"
sudo rm -rf "$out/page"
sudo cp -a "$pub" "$out/page"
sudo chown -R "$own" "$out/page"
du -sh "$out/page"
if [ "$PAGE_BASE" = / ]; then say "Done. On the Mac: python3 image/serve.py, then open http://localhost:8080/"; else say "Done: image/out/page/ for $PAGE_BASE"; fi
