"""A stand-in for Entire's sign-in server, for setup_test.sh.

Usage: stand_in_server.py DIR

Serves HTTPS with DIR/server.pem on a free port, which it writes to DIR/port.
Each request is a line in DIR/requests. DIR/mode chooses how sign-in answers.
The replies copy the shapes in Entire's documentation and CLI source.
"""

import base64
import json
import pathlib
import socketserver
import ssl
import sys
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

DIR = pathlib.Path(sys.argv[1])
ACCOUNT = "svc_01ARZ3NDEKTSV4RRFFQ69G5FAV"


def encode(value):
    return base64.urlsafe_b64encode(json.dumps(value).encode()).decode().rstrip("=")


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, status, body):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def record(self, line):
        with open(DIR / "requests", "a") as f:
            f.write(line + "\n")

    def do_POST(self):
        # Devin's own endpoint, for the real devin-oidc.
        text = self.rfile.read(int(self.headers["Content-Length"])).decode()
        form = dict(urllib.parse.parse_qsl(text))
        origin = f"https://{self.headers['Host']}"
        if self.path == "/api/oidc/token":
            self.record(f"devin {form.get('subject_keys')}")
            return self.reply(200, {"access_token": f"devin-identity+/= for {form['audience']}", "expires_in": 60})
        number = len((DIR / "issued").read_text()) if (DIR / "issued").exists() else 0
        mode = (DIR / "mode").read_text().strip()
        expected = {
            "grant_type": "urn:ietf:params:oauth:grant-type:token-exchange",
            "subject_token_type": "urn:ietf:params:oauth:token-type:jwt",
            "subject_token": f"devin-identity+/= for {origin}/api/authz/sts",
            "audience": origin,
            "resource": ACCOUNT,
        }
        basic = "Basic " + base64.b64encode(b"entire-cli:").decode()
        if self.path != "/oauth/token" or form != expected or self.headers["Authorization"] != basic:
            self.record(f"BAD {self.path} {form}")
            return self.reply(400, {"error": "invalid_request", "error_description": "the test sent a wrong request"})
        self.record(f"exchange {mode}")
        if mode == "refuse":
            return self.reply(400, {
                "error": "invalid_grant",
                "error_description": "subject_token claims do not satisfy the binding's attribute filter",
            })
        if mode == "garbage":
            return self.reply(200, b"<html>a proxy sign-in page</html>")
        if mode == "injection":
            return self.reply(200, {"access_token": "a;b $(touch pwned)", "expires_in": 2700})
        with open(DIR / "issued", "a") as f:
            f.write("x")
        claims = {"aud": origin, "iss": origin, "sub": ACCOUNT, "exp": 4102444800, "number": number + 1}
        token = f"{encode({'alg': 'RS256', 'typ': 'JWT'})}.{encode(claims)}.c2lnbmF0dXJl"
        return self.reply(200, {
            "access_token": token,
            "issued_token_type": "urn:ietf:params:oauth:token-type:jwt",
            "token_type": "Bearer",
            "expires_in": 2 if mode == "short" else 2700,
        })

    def do_GET(self):
        token = self.headers.get("Authorization", "").removeprefix("Bearer ")
        try:
            part = token.split(".")[1]
            number = json.loads(base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)))["number"]
        except (IndexError, ValueError, KeyError):
            number = "none"
        self.record(f"GET {self.path} token {number}")
        if self.path.endswith("/me"):
            return self.reply(200, {
                "auth": {"provider": "entire", "providerUserId": ACCOUNT},
                "global": {
                    "kind": "service_account", "accountId": "01ARZ3NDEKTSV4RRFFQ69G5FAV",
                    "createdAt": "2026-01-01T00:00:00Z", "handles": [], "sso_managed": False,
                    "service_account": {"id": ACCOUNT, "name": "devin"},
                },
            })
        return self.reply(404, {"error": "not found"})


class Server(ThreadingHTTPServer):
    def server_bind(self):
        # HTTPServer looks up the machine's name here, which can take longer
        # than the tests wait, for example on a Mac.
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address


server = Server(("127.0.0.1", 0), Handler)
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(DIR / "server.pem")
server.socket = context.wrap_socket(server.socket, server_side=True)
(DIR / "port.new").write_text(str(server.server_port))
(DIR / "port.new").rename(DIR / "port")
server.serve_forever()
