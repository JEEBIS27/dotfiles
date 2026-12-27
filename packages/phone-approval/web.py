"""Unprivileged, single-request HTTP adapter for the Tide approval service."""

import json
import os
import re
import socket
import struct
import threading
import time
from pathlib import Path

import h11
import peers

_FILES = {
    "/": ("index.html", "text/html; charset=utf-8"),
    "/index.html": ("index.html", "text/html; charset=utf-8"),
    "/style.css": ("style.css", "text/css; charset=utf-8"),
    "/sw.js": ("sw.js", "text/javascript; charset=utf-8"),
    "/app.js": ("app.js", "text/javascript; charset=utf-8"),
}
_ROUTES = {"/api/status": "GET", "/api/options": "POST", "/api/deny": "POST", "/api/finish": "POST"}
_HEADERS = [
    ("Connection", "close"),
    ("Cache-Control", "no-store"),
    ("Referrer-Policy", "no-referrer"),
    ("X-Content-Type-Options", "nosniff"),
    ("X-Frame-Options", "DENY"),
    ("Cross-Origin-Resource-Policy", "same-origin"),
    ("Cross-Origin-Opener-Policy", "same-origin"),
    ("Permissions-Policy", "publickey-credentials-create=(self), publickey-credentials-get=(self)"),
    (
        "Content-Security-Policy",
        (
            "default-src 'none'; worker-src 'self'; script-src 'self'; style-src 'self'; connect-src 'self'; "
            "base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
        ),
    ),
]
_JSON = "application/json"
_TOKEN = re.compile(r"[A-Za-z0-9_~+./-]{1,512}={0,2}")
_LABEL = r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"
_HEADER_LIMIT = 16384
_BODY_LIMIT = 49152


def api(rpc, route, ticket, origin, data, address=None):
    """Pass exactly one browser operation to the privileged verifier."""
    if (
        (route not in ("push","remote") and "/api/" + route not in _ROUTES)
        or not isinstance(data, dict)
        or not _TOKEN.fullmatch(ticket)
    ):
        raise ValueError()
    message = {"op": "web", "route": route, "ticket": ticket, "origin": origin, "data": data}
    if address is not None:
        message["address"] = address
    response = rpc(message)
    if response.get("ok") is not True or not isinstance(response.get("body"), dict):
        raise ValueError()
    cookie = response.get("cookie")
    if cookie is not None and not _TOKEN.fullmatch(cookie):
        raise ValueError()
    return response["body"], cookie


def _ticket(headers):
    if "authorization" in headers:
        method, _, value = headers["authorization"].partition(" ")
        if method.lower() != "bearer":
            raise ValueError()
        return value
    cookies = [f.strip().partition("=") for f in headers.get("cookie", "").split(";")]
    (ticket,) = [value for name, _, value in cookies if name == "__Host-tide"]
    return ticket


def _origin(headers, local_port):
    host = headers["host"]
    forwarded = headers.get("x-forwarded-host")
    proto = headers.get("x-forwarded-proto")
    if local_port is not None:
        if host != f"localhost:{local_port}" or forwarded is not None or proto is not None:
            raise ValueError()
        return "http://" + host
    # Serve's Unix backend rewrites Host to localhost and overwrites both
    # forwarded headers. Only a root peer on the activation socket gets here.
    if host == "localhost":
        if not forwarded or proto != "https":
            raise ValueError()
        host = forwarded
    elif forwarded not in (None, host) or proto not in (None, "https"):
        raise ValueError()
    if not re.fullmatch(rf"{_LABEL}\.{_LABEL}\.ts\.net", host):
        raise ValueError()
    return "https://" + host


def _unique(pairs):
    values = dict(pairs)
    if len(values) != len(pairs):
        raise ValueError()
    return values


def _invalid_number(_):
    raise ValueError()


def _read(client, conn):
    deadline = time.monotonic() + 5

    def event():
        while (value := conn.next_event()) is h11.NEED_DATA:
            client.settimeout(max(0.0, deadline - time.monotonic()))
            chunk = client.recv(4096)
            if not chunk:
                raise ValueError()
            conn.receive_data(chunk)
        return value

    request = event()
    if not isinstance(request, h11.Request):
        raise TypeError()
    if len(request.target) > 128 or sum(len(k) + len(v) + 4 for k, v in request.headers) > _HEADER_LIMIT:
        raise ValueError()
    headers = _unique([(k.decode("ascii"), v.decode("latin-1")) for k, v in request.headers])
    if any(name in headers for name in ("transfer-encoding", "content-encoding", "expect", "upgrade")):
        raise ValueError()
    length = int(headers.get("content-length", "0"))
    if request.method == b"POST":
        if not 0 < length <= _BODY_LIMIT or not re.fullmatch(
            r'application/json(?:\s*;\s*charset=(?:utf-8|"utf-8"))?',
            headers["content-type"],
            re.IGNORECASE,
        ):
            raise ValueError()
    elif request.method != b"GET" or length:
        raise ValueError()
    body = bytearray()
    while isinstance(item := event(), h11.Data):
        body.extend(item.data)
        if len(body) > length:
            raise ValueError()
    if not isinstance(item, h11.EndOfMessage) or len(body) != length:
        raise ValueError()
    return request.method.decode(), request.target.decode("ascii"), headers, body


def _dispatch(request, local_port, rpc, static_dir):
    method, path, headers, raw = request
    origin = _origin(headers, local_port)
    if headers.get("origin", origin) != origin:
        raise ValueError()
    address = None
    if local_port is None:
        # Serve overwrites these headers. Only root can reach this Unix socket.
        # Keep the login out of the RPC and derive identity from tailscaled.
        if "tailscale-funnel-request" in headers or not headers.get("tailscale-user-login", "").strip():
            raise ValueError()
        address = peers.address(headers.get("x-forwarded-for"))
    if method == "GET" and path in _FILES:
        if address is not None and rpc({"op": "peer", "address": address}).get("ok") is not True:
            raise ValueError()
        file, mime = _FILES[path]
        return (static_dir / file).read_bytes(), mime, None
    if path in ("/api/push","/api/remote"):
        # Never use enrollment fragments or a one-time approval link to
        # manage the paired browser's notification preferences.
        if method not in ("GET", "POST") or "authorization" in headers:
            raise ValueError()
    elif _ROUTES.get(path) != method:
        raise ValueError()
    if headers.get("sec-fetch-site", "same-origin") != "same-origin":
        raise ValueError()
    if method == "POST" and "origin" not in headers:
        raise ValueError()
    data = (
        json.loads(raw.decode("utf-8"), object_pairs_hook=_unique, parse_constant=_invalid_number)
        if raw
        else {}
    )
    if path == "/api/push" and method == "POST" and (
        not isinstance(data, dict) or set(data) != {"endpoint"}
    ):
        raise ValueError()
    if path == "/api/remote" and method == "POST" and (
        not isinstance(data, dict) or set(data) != {"action","minutes"}
    ):
        raise ValueError()
    result, cookie = api(rpc, path.removeprefix("/api/"), _ticket(headers), origin, data, address)
    return json.dumps(result, ensure_ascii=False, allow_nan=False).encode(), _JSON, cookie


def _response(status, body, mime, cookie=None):
    headers = [*_HEADERS, ("Content-Type", mime), ("Content-Length", str(len(body)))]
    if cookie:
        headers.append(
            (
                "Set-Cookie",
                f"__Host-tide={cookie}; Path=/; Max-Age=2592000; HttpOnly; Secure; SameSite=Strict",
            )
        )
    # A malformed request can leave the parser in an error state. Each response
    # is independently framed and closes the connection.
    writer = h11.Connection(h11.SERVER)
    return (
        writer.send(h11.Response(status_code=status, headers=headers))
        + writer.send(h11.Data(data=body))
        + writer.send(h11.EndOfMessage())
    )


def _handle(client, local_port, rpc, static_dir):
    try:
        if local_port is None:
            _, uid, _ = struct.unpack(
                "3i", client.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, struct.calcsize("3i"))
            )
            if uid != 0:
                raise ValueError()
        request = _read(client, h11.Connection(h11.SERVER, max_incomplete_event_size=_HEADER_LIMIT))
        response = _response(200, *_dispatch(request, local_port, rpc, static_dir))
    except (
        h11.ProtocolError,
        ValueError,
        OSError,
        KeyError,
        TypeError,
        AttributeError,
        RecursionError,
        OverflowError,
    ):
        response = _response(403, b"{}", _JSON)
    client.settimeout(4)
    client.sendall(response)


def serve(listener, rpc, static_dir):
    """Serve an activated Unix socket. Loopback TCP is only for integration tests."""
    local_port = None
    if listener.family != socket.AF_UNIX:
        address, local_port, *_ = listener.getsockname()
        if address not in ("127.0.0.1", "::1") or not local_port:
            raise ValueError("Expected a loopback test listener")
    if not listener.getsockopt(socket.SOL_SOCKET, socket.SO_ACCEPTCONN):
        listener.listen(16)

    def worker():
        while True:
            try:
                client, _ = listener.accept()
            except OSError:
                return
            with client:
                try:
                    _handle(client, local_port, rpc, Path(static_dir))
                except OSError:
                    pass

    # Bound concurrency even if a client starts multiple incomplete requests.
    for _ in range(5):
        threading.Thread(target=worker, daemon=True).start()
    worker()


def main():
    from phone_rpc import call

    if os.environ.get("LISTEN_FDS") != "1" or os.environ.get("LISTEN_PID") != str(os.getpid()):
        raise SystemExit("Missing activation socket")
    with socket.socket(fileno=3) as listener:
        if listener.family != socket.AF_UNIX or listener.type != socket.SOCK_STREAM:
            raise SystemExit("Expected a Unix stream socket")
        serve(listener, call, Path(__file__).with_name("static"))


if __name__ == "__main__":
    main()
