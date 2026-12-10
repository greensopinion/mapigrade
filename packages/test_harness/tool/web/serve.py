"""Serves a web build of the test harness, with COOP/COEP headers when
--isolated is given, and appends the lines that the page posts to /report to
the --report file, each prefixed with the port.

    python3 -I tool/web/serve.py build/web-canvaskit 8080 [--isolated] [--report=<file>]

With the headers the page is cross-origin isolated, and skwasm draws on a Web
Worker. The map's style and tile requests are CORS requests, which COEP
require-corp allows.
"""

import functools
import http.server
import sys


class Handler(http.server.SimpleHTTPRequestHandler):
    isolated = False
    report = None

    def do_POST(self):
        # The page's log and result lines, appended to the --report file.
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        if self.path == "/report" and self.report:
            with open(self.report, "a") as f:
                f.write(f"{self.server.server_port} {body.decode()}\n")
        self.send_response(204)
        self.end_headers()

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        if self.isolated:
            self.send_header("Cross-Origin-Opener-Policy", "same-origin")
            self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        super().end_headers()


Handler.extensions_map[".wasm"] = "application/wasm"
Handler.extensions_map[".mjs"] = "text/javascript"


def main():
    directory, port = sys.argv[1], int(sys.argv[2])
    Handler.isolated = "--isolated" in sys.argv[3:]
    for arg in sys.argv[3:]:
        if arg.startswith("--report="):
            Handler.report = arg.split("=", 1)[1]
    handler = functools.partial(Handler, directory=directory)
    server = http.server.ThreadingHTTPServer(("127.0.0.1", port), handler)
    print(f"serving {directory} on :{port} isolated={Handler.isolated}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
