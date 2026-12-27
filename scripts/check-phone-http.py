#!/usr/bin/env python3
"""Exercise the phone HTTP adapter on loopback with a disposable RPC peer."""

import http.client
import json
import os
import secrets
import socket
import sys
import threading
import unittest
from pathlib import Path

PACKAGE = Path(__file__).resolve().parents[1] / "packages/phone-approval"
sys.path.insert(0, str(PACKAGE))
import web


class HttpTests(unittest.TestCase):
    def setUp(self):
        self.requests = []
        self.ticket = secrets.token_urlsafe()
        self.cookie = secrets.token_urlsafe()
        self.listener = socket.create_server(("127.0.0.1", 0))
        self.port = self.listener.getsockname()[1]
        self.host = f"localhost:{self.port}"
        self.origin = "http://" + self.host
        self.auth = {"Authorization": "Bearer " + self.ticket}
        self.post = {**self.auth, "Content-Type": "application/json", "Origin": self.origin}
        self.worker = threading.Thread(
            target=web.serve, args=(self.listener, self.rpc, PACKAGE / "static"), daemon=True
        )
        self.worker.start()

    def tearDown(self):
        self.listener.shutdown(socket.SHUT_RDWR)
        self.listener.close()
        self.worker.join(timeout=2)
        self.assertFalse(self.worker.is_alive())

    def rpc(self, msg):
        self.requests.append(msg)
        if msg["ticket"] not in (self.ticket, self.cookie):
            return {"ok": False}
        if msg["data"].get("offline"):
            raise OSError()
        reply = {"ok": True, "body": {"route": msg["route"]}}
        if msg["route"] == "finish":
            reply["cookie"] = self.cookie
        return reply

    def send(self, method, path, headers=None, body=None, *, expected=200):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=3)
        try:
            conn.request(method, path, body=body, headers={"Host": self.host, **(headers or {})})
            response = conn.getresponse()
            content = response.read()
            self.assertEqual(response.status, expected)
            self.assertEqual(response.getheader("Cache-Control"), "no-store")
            self.assertEqual(response.getheader("Referrer-Policy"), "no-referrer")
            self.assertEqual(response.getheader("X-Frame-Options"), "DENY")
            self.assertIsNone(response.getheader("Access-Control-Allow-Origin"))
            self.assertIn("frame-ancestors 'none'", response.getheader("Content-Security-Policy"))
            self.assertNotIn(self.ticket.encode(), content)
            self.assertNotIn(self.cookie.encode(), content)
            if expected == 403:
                self.assertEqual(content, b"{}")
                self.assertIsNone(response.getheader("Set-Cookie"))
            return response, content
        finally:
            conn.close()

    def test_static_allowlist(self):
        for path in ("/", "/index.html", "/style.css", "/app.js"):
            r, data = self.send("GET", path)
            self.assertTrue(data == (PACKAGE / "static" / (path[1:] or "index.html")).read_bytes())
            self.assertIn("default-src 'none'", r.getheader("Content-Security-Policy"))
        for path in (
            "/missing",
            "/index.html?token=unused",
            "/passkeys.py",
            "//app.js",
            "/api",
            "/api/status?ticket=unused",
        ):
            self.send("GET", path, self.auth, expected=403)
        self.assertFalse(self.requests)

    def test_rpc_cookie_and_bearer(self):
        _, payload = self.send("GET", "/api/status", self.auth)
        self.assertEqual(json.loads(payload), {"route": "status"})
        self.assertTrue(
            self.requests[-1]
            == {"op": "web", "origin": self.origin, "route": "status", "ticket": self.ticket, "data": {}}
        )
        data = {"id": "example"}
        for route in ("options", "deny", "finish"):
            response, payload = self.send("POST", "/api/" + route, self.post, json.dumps(data))
            self.assertEqual(json.loads(payload)["route"], route)
            self.assertTrue(self.requests[-1]["data"] == data)
        cookie = response.getheader("Set-Cookie")
        self.assertTrue(cookie.startswith("__Host-tide=" + self.cookie + ";"))
        self.assertTrue(
            {"Secure", "HttpOnly", "Path=/", "SameSite=Strict", "Max-Age=2592000"}
            <= set(cookie.split("; "))
        )
        session = {"Cookie": "other=x; " + cookie.split(";")[0]}
        self.send("GET", "/api/status", session)
        self.assertTrue(self.requests[-1]["ticket"] == self.cookie)
        self.send("GET", "/api/status", {**self.auth, **session})
        self.assertTrue(self.requests[-1]["ticket"] == self.ticket)
        self.send("GET", "/api/status", {"Authorization": "Bearer revoked"}, expected=403)
        self.send("POST", "/api/options", self.post, '{"offline":true}', expected=403)

    def test_rejected_before_rpc(self):
        for headers in (
            {},
            {"Authorization": "Basic none"},
            {"Cookie": "__Host-tide=x; __Host-tide=y"},
            {**self.auth, "Host": "unrelated.invalid"},
            {**self.auth, "Origin": "null"},
            {**self.auth, "X-Forwarded-Host": self.host},
            {**self.auth, "Sec-Fetch-Site": "same-site"},
        ):
            self.send("GET", "/api/status", headers, expected=403)
        for extra in (
            {"Origin": "https://other.invalid"},
            {"Origin": "null"},
            {"Content-Type": "text/plain"},
            {"Content-Encoding": "gzip"},
            {"Sec-Fetch-Site": "cross-site"},
            {"Content-Length": "999999"},
        ):
            self.send("POST", "/api/finish", {**self.post, **extra}, "{}", expected=403)
        self.send(
            "POST", "/api/finish", {**self.auth, "Content-Type": "application/json"}, "{}", expected=403
        )
        for body in ('{"id":"a","id":"b"}', "[]", "null", "{", '{"test":NaN}'):
            self.send("POST", "/api/finish", self.post, body, expected=403)
        self.send("GET", "/api/finish", self.auth, expected=403)
        self.send("POST", "/api/status", self.post, "{}", expected=403)
        self.send("OPTIONS", "/api/options", self.auth, expected=403)
        self.assertFalse(self.requests)

    def test_notification_preferences_use_session_cookie_only(self):
        r, _ = self.send("GET", "/sw.js")
        self.assertIn("javascript", r.getheader("Content-Type"))
        self.assertIn("worker-src 'self'", r.getheader("Content-Security-Policy"))
        session = {"Cookie": "__Host-tide=" + self.cookie}
        post = {**session, "Content-Type": "application/json", "Origin": self.origin}
        self.send("GET", "/api/push", self.auth, expected=403)
        self.send("POST", "/api/push", self.post, '{"endpoint":null}', expected=403)
        self.send("POST", "/api/push", post, '{}', expected=403)
        self.send("POST", "/api/push", {**post, "Origin": "https://other.invalid"}, '{"endpoint":null}', expected=403)
        self.send("POST", "/api/push", post, '{"endpoint":null,"other":1}', expected=403)
        self.assertFalse(self.requests)
        self.send("GET", "/api/push", session)
        self.assertEqual(self.requests[-1]["data"], {})
        self.send("POST", "/api/push", post, '{"endpoint":null}')
        self.assertEqual(self.requests[-1]["data"], {"endpoint": None})

    def test_socket_origin_and_peer(self):
        # No privileged setup. A normal local process must not be allowed to
        # speak on behalf of Serve even if it can connect to the listener.
        client, worker = socket.socketpair()
        with client, worker:
            client.settimeout(2)
            client.sendall(
                b"GET / HTTP/1.1\r\nHost: localhost\r\n"
                b"X-Forwarded-Host: computer.example.ts.net\r\nX-Forwarded-Proto: https\r\n"
                b"X-Forwarded-For: 100.80.0.12\r\nTailscale-User-Login: test@example.invalid\r\n\r\n"
            )
            def peer(msg):
                self.requests.append(msg)
                return {"ok": True}

            web._handle(worker, None, peer, PACKAGE / "static")
            self.assertEqual(client.recv(128).split()[1], b"200" if os.geteuid() == 0 else b"403")
        self.assertEqual(
            self.requests, [{"op": "peer", "address": "100.80.0.12"}] if os.geteuid() == 0 else []
        )

    def test_serve_device_check_for_static_and_api(self):
        headers = {
            "host": "localhost", "x-forwarded-host": "computer.example.ts.net",
            "x-forwarded-proto": "https", "x-forwarded-for": "FD7A:115C:A1E0:0:0:0:0:12",
            "tailscale-user-login": "test@example.invalid", "cookie": "__Host-tide=" + self.cookie,
        }
        source = "fd7a:115c:a1e0::12"

        def server(msg):
            self.requests.append(msg)
            return {"ok": True, "body": {}}

        def request(path, fields, rpc=server):
            return web._dispatch(("GET", path, fields, b""), None, rpc, PACKAGE / "static")

        for path in ("/", "/sw.js", "/style.css", "/app.js", "/api/status", "/api/remote"):
            for change in (
                {"tailscale-funnel-request": "?1"}, {"tailscale-funnel-request": "?0"},
                {"tailscale-user-login": ""}, {"tailscale-user-login": " "},
                {"x-forwarded-for": "100.80.0.12,100.80.0.13"}, {"x-forwarded-for": "127.0.0.1"},
            ):
                with self.subTest(path=path, change=change), self.assertRaises(ValueError):
                    request(path, {**headers, **change})
            for field in ("x-forwarded-for", "tailscale-user-login"):
                with self.assertRaises(ValueError):
                    request(path, {key: value for key, value in headers.items() if key != field})
            self.assertFalse(self.requests)
            with self.assertRaises(ValueError):
                request(path, headers, lambda msg: {"ok": False})
            request(path, headers)
            message, = self.requests
            self.requests.clear()
            if path.startswith("/api/"):
                self.assertEqual(message["op"], "web")
                self.assertEqual(message["address"], source)
                self.assertNotIn(headers["tailscale-user-login"], str(message))
            else:
                self.assertEqual(message, {"op": "peer", "address": source})

    def test_peer_address_only_comes_from_serve(self):
        headers = {
            "host": "localhost", "x-forwarded-host": "computer.example.ts.net",
            "x-forwarded-proto": "https", "x-forwarded-for": "100.80.0.12",
            "tailscale-user-login": "test@example.invalid", "cookie": "__Host-tide=" + self.cookie,
            "origin": "https://computer.example.ts.net",
        }
        request = ("POST", "/api/options", headers, b'{"id":"example","address":"100.80.0.13"}')
        web._dispatch(request, None, self.rpc, PACKAGE / "static")
        self.assertEqual(self.requests[-1]["address"], "100.80.0.12")

    def test_header_validation(self):
        for fields in (
            (),
            ("Host: " + self.host,) * 2,
            ("Host: " + self.host, "Origin: null", "Origin: " + self.origin),
        ):
            with socket.create_connection(("127.0.0.1", self.port), timeout=3) as client:
                client.sendall("\r\n".join(("GET / HTTP/1.1", *fields, "", "")).encode())
                self.assertEqual(client.recv(128).split()[1], b"403")
        self.assertFalse(self.requests)

    def test_serve_origin(self):
        # The activated Unix socket is root-only. Exercise the proxy headers
        # separately, without elevated privileges or a real Tailscale tunnel.
        host = "computer.example.ts.net"
        headers = {"host": "localhost", "x-forwarded-host": host, "x-forwarded-proto": "https"}
        self.assertEqual(web._origin(headers, None), "https://" + host)
        for override in (
            {"host": "wrong.example.ts.net"},
            {"x-forwarded-proto": "http"},
            {"x-forwarded-host": "untrusted.invalid"},
            {"x-forwarded-host": "localhost"},
            {"x-forwarded-host": "host.example.ts.net:443"},
        ):
            with self.assertRaises(ValueError):
                web._origin({**headers, **override}, None)
        with self.assertRaises(ValueError):
            web._origin({"host": "localhost"}, None)


if __name__ == "__main__":
    unittest.main()
