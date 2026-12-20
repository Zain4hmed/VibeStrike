"""Serve the exported co-op build only on a specified private Wi-Fi interface."""
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from ipaddress import IPv4Interface, ip_address
from pathlib import Path
from urllib.parse import urlsplit
import sys

ROOT = Path(__file__).resolve().parents[1] / ".godot" / "coop-web"
FILES = {"/" + name for name in (
    "index.html", "index.js", "index.wasm", "index.pck", "index.png",
    "index.apple-touch-icon.png", "index.icon.png",
    "index.audio.position.worklet.js", "index.audio.worklet.js",
)}


class ExportHandler(SimpleHTTPRequestHandler):
    def send_head(self):
        path = urlsplit(self.path).path
        self.path = "/index.html" if path == "/" else path
        if self.path not in FILES or (ROOT / self.path[1:]).resolve().parent != ROOT:
            self.send_error(404)
            return None
        return super().send_head()


if __name__ == "__main__":
    interface = IPv4Interface(sys.argv[1])
    if not interface.is_private or interface.network.prefixlen < 24:
        raise SystemExit("Supply the private Wi-Fi IPv4 address and a /24 subnet.")
    if not (ROOT / "index.pck").is_file():
        raise SystemExit("Export Web to .godot/coop-web/index.html first.")

    class LanOnly(ThreadingHTTPServer):
        def verify_request(self, request, address):
            return ip_address(address[0]) in interface.network

    with LanOnly((str(interface.ip), 8081),
                 lambda *args: ExportHandler(*args, directory=ROOT)) as server:
        print(f"http://{interface.ip}:8081/?mode=coop", flush=True)
        server.serve_forever()
