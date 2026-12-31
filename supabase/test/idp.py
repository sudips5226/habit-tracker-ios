"""A stand-in for Google's sign-in in tests: whoever is in the login_hint is signed in at once."""
import json
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlencode, urlparse


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlparse(self.path)
        q = {k: v[0] for k, v in parse_qs(url.query).items()}
        if url.path.endswith("/auth"):
            self.send_response(302)
            self.send_header("Location", q["redirect_uri"] + "?" + urlencode({"code": q.get("login_hint", "someone@example.com"), "state": q["state"]}))
            self.end_headers()
        else:  # userinfo: the token is the address
            who = self.headers["Authorization"].split()[1]
            self.answer({"sub": "id-" + who, "email": who, "email_verified": True, "name": "Test"})

    def do_POST(self):
        form = parse_qs(self.rfile.read(int(self.headers["Content-Length"])).decode())
        self.answer({"access_token": form["code"][0], "token_type": "bearer", "expires_in": 3600})

    def answer(self, data):
        body = json.dumps(data).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


HTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
