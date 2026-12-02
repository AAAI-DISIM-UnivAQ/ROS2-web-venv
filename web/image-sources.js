// web/image-sources.js: where the page loads the ros2jazzy image from.
//
// There is ONE image for every student: unkernel runs the aarch64 guest in
// WebAssembly, so the same file works in any browser on macOS, Windows 11 or
// Linux, on arm64 or amd64 machines. The URLs below are MIRRORS of that one
// file (same name, same bytes), tried in order; the first that answers a
// Range request wins. Put the fastest or most reliable host first.
//
// Each mirror must serve the file with:
//   - HTTP Range requests (206 Partial Content): unkernel reads the image
//     lazily, a few MiB to boot, never the whole file up front;
//   - CORS for this page's origin when cross-origin: Access-Control-Allow-Origin,
//     Range allowed, Content-Range / Content-Length / ETag exposed;
//   - Cross-Origin-Resource-Policy: cross-origin (or CORS), because the page
//     is cross-origin isolated for 4 CPUs (COEP require-corp).
// A path relative to the page ("./images/") means the GitHub Pages site itself.
//
// After a new build, copy "version", "file" and "sha256" from
// image/out/image.json, upload the file to every mirror, then commit this file.

export const IMAGE = {
  name: "ros2jazzy",
  version: "0000.00.00",          // from image/out/image.json
  file: "ros2jazzy-0000.00.00.erofs",
  sha256: "",                     // from image/out/image.json (for checks and docs)
};

export const MIRRORS = [
  // Examples, replace with the real hosts:
  // "https://<account>.r2.dev/ros2-web-venv/",
  // "https://huggingface.co/datasets/<org>/ros2-web-venv/resolve/main/",
  "./images/",
];

// The first mirror that serves IMAGE.file with Range support, as an absolute
// URL. Each probe asks for one byte; a mirror that does not answer within
// timeoutMs is skipped.
export async function resolveImageUrl({ mirrors = MIRRORS, image = IMAGE, timeoutMs = 8000, log = console.log } = {}) {
  const errors = [];
  for (const base of mirrors) {
    const url = new URL(image.file, new URL(base, location.href)).href;
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), timeoutMs);
    try {
      const res = await fetch(url, { headers: { Range: "bytes=0-0" }, signal: ctrl.signal, cache: "no-store" });
      await res.body?.cancel();
      if (res.status === 206) {
        log(`image: ${url}`);
        return url;
      }
      errors.push(`${url}: HTTP ${res.status}${res.status === 200 ? " (no Range support)" : ""}`);
    } catch (e) {
      errors.push(`${url}: ${e.name === "AbortError" ? "timeout" : e.message}`);
    } finally {
      clearTimeout(timer);
    }
  }
  throw new Error(`no mirror serves ${image.file}:\n  ${errors.join("\n  ")}`);
}

// Usage in the page (Phase 1, with the unkernel browser SDK):
//
//   import { createKernel } from "unkernel";
//   import { resolveImageUrl } from "./image-sources.js";
//   const vm = await createKernel({ distro: await resolveImageUrl() /* + net, gl, ... */ });
