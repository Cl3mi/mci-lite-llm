"""Fake uni API for the end-to-end test: echoes what it received so the test can assert on it."""

import json
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer


COUNT = {"chat": 0}
LOCK = threading.Lock()


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("content-length", 0)))
        status = 200
        if "FORCE-403" in self.path:
            status, out = 403, {"message": "forbidden"}
        elif self.path == "/api/v1/count":
            out = dict(COUNT)
        elif self.path == "/api/v1/llm/chat":
            with LOCK:
                COUNT["chat"] += 1
            if b"FORCE-403" in body:
                status, out = 403, {"message": "API request failed", "meta": {"error": {"message": "forbidden"}}}
            elif b"FORCE-500" in body:
                status, out = 500, {"message": "boom"}
            else:
                out = {"data": {"content": "ECHO " + body.decode(), "usage": {}}}
        else:
            out = {
                "method": self.command,
                "path": self.path,
                "client_id": self.headers.get("X-Client-ID"),
                "client_secret": self.headers.get("X-Client-Secret"),
                "content_type": (self.headers.get("content-type") or "").split(";")[0],
                "filename_seen": b'filename="doc.txt"' in body,
                "payload_seen": b"HELLO-DOC" in body,
            }
        payload = json.dumps(out).encode()
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    do_GET = do_PUT = do_DELETE = do_PATCH = do_POST

    def log_message(self, *args):
        pass


HTTPServer(("0.0.0.0", 9000), Handler).serve_forever()
