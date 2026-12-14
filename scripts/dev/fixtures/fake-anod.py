#!/usr/bin/env python3
# A stand-in anod for rig tests: answers anod's NDJSON protocol (services/Anod.qml) on <socket>,
# game.profile from <profile.json>, every other method with null; logs each method to <log>.
# Run: python3 -I fake-anod.py <socket> <profile.json> <log>
import json, os, socketserver, sys

sock, profile_path, log_path = sys.argv[1:4]


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        for line in self.rfile:
            try:
                msg = json.loads(line)
            except ValueError:
                continue
            method = msg.get("method", "")
            with open(log_path, "a") as log:
                log.write(method + "\n")
            result = None
            if method == "subscribe":
                result = {}
            elif method == "version":
                result = {"version": "fake"}
            elif method == "game.profile":
                with open(profile_path) as f:
                    result = json.load(f)
            self.wfile.write((json.dumps({"id": msg.get("id"), "result": result}) + "\n").encode())
            self.wfile.flush()


if os.path.exists(sock):
    os.unlink(sock)
with socketserver.ThreadingUnixStreamServer(sock, Handler) as server:
    server.daemon_threads = True
    server.serve_forever()
