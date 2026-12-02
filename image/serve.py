#!/usr/bin/env python3
"""image/serve.py: serve image/out/page/ (built by `image/build.sh --page`)
at http://localhost:8080/ for a local browser test. Python 3 standard library
only.

Why not plain `python3 -m http.server`: unkernel reads the 312 MiB image
lazily with HTTP Range requests and refuses a server that answers them with
the whole file (http.server ignores Range). This is http.server plus:
  - Range requests (206 Partial Content), one range per request;
  - Cross-Origin-Opener-Policy / Cross-Origin-Embedder-Policy, so the page is
    cross-origin isolated and unkernel can use up to 4 CPUs;
  - MIME types for .wasm, .mjs and .erofs.

Usage:  python3 image/serve.py [PORT]      (default 8080, localhost only)
"""
import http.server
import os
import re
import sys
from functools import partial

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "out", "page")
RANGE = re.compile(r"bytes=(\d*)-(\d*)$")


class Handler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        ".wasm": "application/wasm",
        ".mjs": "text/javascript",
        ".js": "text/javascript",
        ".erofs": "application/octet-stream",
        ".ext4": "application/octet-stream",
        ".json": "application/json",
    }

    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.send_header("Accept-Ranges", "bytes")
        if self.path.endswith("-sw.js") or self.path.endswith("sw.js"):
            self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def send_head(self):
        path = self.translate_path(self.path)
        rng = self.headers.get("Range")
        if not rng or not os.path.isfile(path):
            if not os.path.exists(path) and "." not in os.path.basename(self.path.split("?")[0]):
                self.path = "/index.html"  # client-side routes
            return super().send_head()
        m = RANGE.match(rng.strip())
        size = os.path.getsize(path)
        if not m or (m.group(1) == "" and m.group(2) == ""):
            self.send_error(416, "Unsupported Range")
            return None
        if m.group(1) == "":  # suffix: last N bytes
            start, end = max(0, size - int(m.group(2))), size - 1
        else:
            start = int(m.group(1))
            end = min(int(m.group(2)), size - 1) if m.group(2) else size - 1
        if start >= size or start > end:
            self.send_response(416)
            self.send_header("Content-Range", f"bytes */{size}")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return None
        f = open(path, "rb")
        st = os.fstat(f.fileno())
        self.send_response(206)
        self.send_header("Content-Type", self.guess_type(path))
        self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.send_header("Content-Length", str(end - start + 1))
        self.send_header("Last-Modified", self.date_time_string(st.st_mtime))
        self.send_header("ETag", f'"{st.st_size:x}-{int(st.st_mtime):x}"')
        self.end_headers()
        f.seek(start)
        self._remaining = end - start + 1
        return f

    def copyfile(self, source, outputfile):
        remaining = getattr(self, "_remaining", None)
        if remaining is None:
            return super().copyfile(source, outputfile)
        self._remaining = None
        while remaining > 0:
            buf = source.read(min(1 << 20, remaining))
            if not buf:
                break
            outputfile.write(buf)
            remaining -= len(buf)

    def log_message(self, fmt, *args):
        if "Range" not in self.headers:  # range reads are many; keep the log readable
            super().log_message(fmt, *args)


def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8080
    if not os.path.isfile(os.path.join(ROOT, "index.html")):
        sys.exit(f"no {ROOT}/index.html: run image/build.sh --page first")
    server = http.server.ThreadingHTTPServer(("127.0.0.1", port), partial(Handler, directory=ROOT))
    print(f"Serving {ROOT}\nOpen http://localhost:{port}/ in Chrome or Edge (Ctrl-C stops)")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
