#!/usr/bin/env python3
"""Serve the macOS clipboard image over localhost so a remote box can fetch it.

Runs on the Mac. Paired with an SSH RemoteForward, the dev VM can then fetch
the image you just copied at http://127.0.0.1:18765/clip.png -- see README.md.

Only binds to 127.0.0.1, and only ever serves images (never clipboard text).
"""

import errno
import os
import shutil
import subprocess
import tempfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HOST = "127.0.0.1"
PORT = int(os.environ.get("CLIP_BRIDGE_PORT", "18765"))

PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
FILE_TYPES = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg",
              ".gif": "image/gif", ".webp": "image/webp"}

# Screenshots (cmd-ctrl-shift-4) and most copied images land on the clipboard
# as PNGf, which AppleScript can write straight to disk.
WRITE_PNG = """
on run argv
    set outPath to item 1 of argv
    try
        set imgData to (the clipboard as «class PNGf»)
    on error
        return "NOIMAGE"
    end try
    set fh to open for access (POSIX file outPath) with write permission
    set eof fh to 0
    write imgData to fh
    close access fh
    return "OK"
end run
"""

# Fallback: an image file copied in Finder is on the clipboard as a file URL.
READ_FILE_URL = """
try
    return POSIX path of (the clipboard as «class furl»)
on error
    return ""
end try
"""


def _from_pngpaste():
    if not shutil.which("pngpaste"):
        return None
    result = subprocess.run(["pngpaste", "-"], capture_output=True)
    if result.returncode == 0 and result.stdout.startswith(PNG_MAGIC):
        return result.stdout, "image/png"
    return None


def _from_applescript():
    if not shutil.which("osascript"):
        return None
    handle, path = tempfile.mkstemp(suffix=".png")
    os.close(handle)
    try:
        result = subprocess.run(["osascript", "-e", WRITE_PNG, path],
                                capture_output=True, text=True)
        if result.stdout.strip() == "OK" and os.path.getsize(path) > 0:
            with open(path, "rb") as image:
                return image.read(), "image/png"
    finally:
        os.unlink(path)
    return None


def _from_finder_file():
    if not shutil.which("osascript"):
        return None
    result = subprocess.run(["osascript", "-e", READ_FILE_URL],
                            capture_output=True, text=True)
    path = result.stdout.strip()
    content_type = FILE_TYPES.get(os.path.splitext(path)[1].lower())
    if not content_type or not os.path.isfile(path):
        return None
    with open(path, "rb") as image:
        return image.read(), content_type


def grab_clipboard_image():
    """Return (bytes, content_type) for the clipboard image, or None."""
    for source in (_from_pngpaste, _from_applescript, _from_finder_file):
        found = source()
        if found:
            return found
    return None


class ClipboardHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/health":
            return self._respond(200, b"ok", "text/plain")
        if path not in ("/", "/clip", "/clip.png"):
            return self._respond(404, b"not found", "text/plain")

        image = grab_clipboard_image()
        if not image:
            return self._respond(404, b"no image on clipboard", "text/plain")
        body, content_type = image
        self._respond(200, body, content_type)

    def _respond(self, status, body, content_type):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        print("clip-bridge: " + fmt % args, flush=True)


if __name__ == "__main__":
    try:
        server = ThreadingHTTPServer((HOST, PORT), ClipboardHandler)
    except OSError as error:
        if error.errno != errno.EADDRINUSE:
            raise
        raise SystemExit(
            f"clip-bridge: port {PORT} is already taken by something else.\n"
            f"  See what: lsof -nP -iTCP:{PORT} -sTCP:LISTEN\n"
            f"  Or pick another port: set CLIP_BRIDGE_PORT here and CLIPIMG_PORT on the VM."
        )
    print(f"clip-bridge: serving clipboard images on http://{HOST}:{PORT}/clip.png",
          flush=True)
    server.serve_forever()
