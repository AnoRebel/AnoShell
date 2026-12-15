#!/usr/bin/env python3
# A stand-in for icanhazdadjoke.com for rig tests: GET anything -> "Fake joke N" (text/plain), N the
# number of requests so far, each logged ("N <Accept> <User-Agent>") to <log>. Writes its port to <portfile>.
# Run: python3 -I fake-quote.py <portfile> <log>
import http.server, sys

portfile, log = sys.argv[1:3]
n = 0


class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        global n
        n += 1
        with open(log, "a") as f:
            f.write(f"{n} {self.headers.get('Accept')} {self.headers.get('User-Agent')}\n")
        body = f"Fake joke {n}\n".encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


s = http.server.HTTPServer(("127.0.0.1", 0), H)
open(portfile, "w").write(str(s.server_port))
s.serve_forever()
