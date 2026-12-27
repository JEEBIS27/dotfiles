"""Local, single-use authorization broker. Only the desktop can propose an operation."""

import contextlib
import json
import math
import os
import pwd
import secrets
import socket
import struct
import subprocess
import tempfile
import threading
import time
from pathlib import Path

import peers
from operations import Operation, SwitchFailure, describe, execute
from passkeys import Passkeys
from phone_rpc import SOCKET, call, read, write
from push_sender import valid_endpoint
from remote import DesktopAction, Remote

STATE = Path("/var/lib/tide-phone/credential.json")
ACTIVE = {"register", "pending"}
PUSH_SOCKET = "/run/tide-phone/push.sock"


def local_origin():
    output = subprocess.check_output(
        ["/run/current-system/sw/bin/tailscale", "status", "--json", "--peers=false"],
        timeout=5,
        stderr=subprocess.DEVNULL,
    )
    status = json.loads(output)
    if status["BackendState"] != "Running":
        raise ValueError("Tailscale is offline")
    dns = status["Self"]["DNSName"].rstrip(".").lower()
    if not dns or dns not in status.get("CertDomains", []):
        raise ValueError("Tailscale HTTPS is not enabled")
    return "https://" + dns


def stamp():
    # Sleeping the machine must not extend an approval.
    return time.clock_gettime(time.CLOCK_BOOTTIME)


class Gate:
    def __init__(self, path, origin, runner=execute, remote=None):
        self.remote = remote or Remote()
        self.path = path
        self.origin = origin
        self.keys = Passkeys(origin)
        self.runner = runner
        self.lock = threading.Lock()
        self.record = json.loads(path.read_bytes()) if path.exists() else {}
        self.phase = "idle"
        self.ident = self.ticket = self.result = ""
        self.deadline = 0
        self.challenge = None
        self.challenge_node = None
        self.operation = None
        self.delivery = "idle"

    def store(self, record):
        with tempfile.NamedTemporaryFile(
            dir=self.path.parent, mode="w", delete=False
        ) as f:
            json.dump(record, f)
            f.flush()
            os.fsync(f.fileno())
        os.replace(f.name, self.path)
        self.record = record

    def close(self, phase):
        self.phase = phase
        self.challenge = None
        self.ticket = ""

    def expire(self):
        if self.phase in ACTIVE and stamp() >= self.deadline:
            self.close("expired")

    def notifications_enabled(self):
        return (
            self.record.get("until", 0) > time.time()
            and valid_endpoint(self.record.get("endpoint"))
            and self.record.get("credential", {}).get("origin") == self.origin
        )

    def notifications(self, ticket, data):
        # One-time QR tickets may authorize one request, never a subscription.
        if (
            not self.record
            or not secrets.compare_digest(ticket, self.record["cookie"])
            or self.record["until"] <= time.time()
        ):
            raise ValueError()
        if data == {}:
            reply = call({"op": "public"}, path=PUSH_SOCKET, timeout=3)
            if not reply.get("ok"):
                raise ValueError()
            return {
                "enabled": self.notifications_enabled(),
                "publicKey": reply["publicKey"],
            }
        if set(data) != {"endpoint"}:
            raise ValueError()
        endpoint = data["endpoint"]
        record = dict(self.record)
        if endpoint is None:
            record.pop("endpoint", None)
        elif valid_endpoint(endpoint):
            record["endpoint"] = endpoint
        else:
            raise ValueError()
        self.store(record)
        self.delivery = "idle"
        return {"enabled": self.notifications_enabled()}

    def notify(self, ident):
        # State is checked while locked. Network I/O is outside the lock and
        # in a separate unprivileged service with no access to the credential.
        with self.lock:
            self.expire()
            if (
                self.ident != ident
                or self.phase != "pending"
                or not self.notifications_enabled()
            ):
                return
            endpoint = self.record["endpoint"]
            deadline = self.deadline
        status = 0
        try:
            reply = call(
                {"op": "send", "endpoint": endpoint, "deadline": deadline},
                path=PUSH_SOCKET,
                timeout=14,
            )
            if reply.get("ok") and type(reply.get("status")) is int:
                status = reply["status"]
        except (OSError, ValueError, TypeError, AttributeError):
            pass
        with self.lock:
            if self.record.get("endpoint") != endpoint or ident != self.ident:
                return
            if status in (404, 410):
                record = dict(self.record)
                record.pop("endpoint")
                with contextlib.suppress(OSError):
                    self.store(record)
            self.delivery = "accepted" if 200 <= status < 300 else f"failed-{status}"

    def begin(self, op, *, notify=True):
        self.expire()
        if self.phase in ACTIVE or self.phase == "running":
            return {"ok": False, "error": "既に確認中の依頼があります"}
        pairing = op.kind == "register"
        if pairing and self.record:
            return {"ok": False, "error": "再登録には先にペアリングを解除してください"}
        if (
            not pairing
            and self.record.get("credential", {}).get("origin") != self.origin
        ):
            return {"ok": False, "error": "PC で tide-phone pair を実行してください"}
        self.phase = "register" if pairing else "pending"
        self.operation = op
        self.ident, self.ticket = secrets.token_urlsafe(18), secrets.token_urlsafe(32)
        self.deadline = (
            op.expires
            if isinstance(op, DesktopAction)
            else stamp() + (300 if pairing else 180)
        )
        self.result, self.challenge = "", None
        if notify and not pairing and self.notifications_enabled():
            self.delivery = "sending"
            threading.Thread(
                target=self.notify, args=(self.ident,), daemon=True
            ).start()
        return {
            "ok": True,
            "id": self.ident,
            "title": op.title,
            "url": self.origin + "/#" + self.ticket,
            "details": list(op.details),
        }

    def authorized(self, ticket):
        if not isinstance(ticket, str) or not ticket or len(ticket) > 128:
            return False
        if self.ticket and secrets.compare_digest(ticket, self.ticket):
            return True
        return (
            self.phase != "register"
            and self.record.get("until", 0) > time.time()
            and secrets.compare_digest(ticket, self.record.get("cookie", ""))
        )

    def browser_node(self, msg):
        # The old schema has no node pin. Only the sole same-owner Android
        # may migrate it, and only after the existing passkey verifies.
        pinned = self.record.get("node")
        node = peers.resolve(msg.get("address"), unique=bool(self.record) and not pinned)
        if pinned is not None and pinned != node:
            raise ValueError("Device unavailable")
        return node

    def web(self, msg, node):
        if msg["origin"] != self.origin or not self.authorized(msg["ticket"]):
            raise ValueError("unavailable")
        self.expire()
        route, data = msg["route"], msg["data"]
        if route == "push":
            return {"ok": True, "body": self.notifications(msg["ticket"], data)}
        if route == "remote":
            if (
                not self.record
                or not secrets.compare_digest(msg["ticket"], self.record["cookie"])
                or self.record["until"] <= time.time()
                or self.record["credential"]["origin"] != self.origin
            ):
                raise ValueError()
            if not data:
                snapshot = self.remote.dashboard()
                if self.operation and self.operation.kind == "switch":
                    current = snapshot["nix"]
                    if self.phase == "running":
                        snapshot["nix"] = {**current, "state": "switching"}
                    elif (
                        self.phase in ("complete", "error")
                        and current["state"] == "idle"
                    ):
                        snapshot["nix"] = {**current, "state": self.phase}
                        if self.phase == "error":
                            snapshot["nix"]["message"] = self.result
                return {"ok": True, "body": snapshot}
            if set(data) != {"action", "minutes"}:
                raise ValueError()
            requested = self.remote.plan(data["action"], data["minutes"])
            if not self.begin(requested, notify=False)["ok"]:
                raise ValueError("busy")
            route = "status"
        if route == "status":
            if self.phase not in ACTIVE:
                return {"ok": True, "body": {"phase": "idle"}}
            return {
                "ok": True,
                "body": {
                    "phase": self.phase,
                    "id": self.ident,
                    "kind": self.operation.kind,
                    "title": self.operation.title,
                    "details": list(self.operation.details),
                    "seconds": max(0, math.ceil(self.deadline - stamp())),
                },
            }
        if self.phase not in ACTIVE or data.get("id") != self.ident:
            raise ValueError("wrong request")
        if route == "deny":
            self.close("denied")
            return {"ok": True, "body": {"phase": "denied"}}
        if isinstance(self.operation, DesktopAction) and not self.remote.matches(
            self.operation
        ):
            self.close("expired")
            return {"ok": True, "body": {"phase": "expired"}}
        pairing = self.phase == "register"
        if route == "options":
            # A fresh nonce is linked to exactly one immutable Operation.
            self.challenge = secrets.token_bytes(32)
            self.challenge_node = node
            opts = (
                self.keys.register_options(self.challenge)
                if pairing
                else self.keys.options(self.challenge, self.record["credential"])
            )
            return {"ok": True, "body": opts}
        if route != "finish" or not self.challenge or self.challenge_node != node:
            raise ValueError("no challenge")
        challenge, self.challenge = self.challenge, None
        if pairing:
            saved = self.keys.register(challenge, data["credential"])
        else:
            saved = self.keys.verify(
                challenge, self.record["credential"], data["credential"]
            )
        self.expire()
        if self.phase not in ACTIVE:
            raise ValueError("expired")
        response = {"ok": True, "body": {"phase": "complete"}}
        if pairing:
            cookie = secrets.token_urlsafe(32)
            self.store(
                {
                    "credential": saved,
                    "node": node,
                    "cookie": cookie,
                    "until": time.time() + 30 * 86400,
                }
            )
            self.close("complete")
            response["cookie"] = cookie
        else:
            record = {**self.record, "credential": saved, "node": node}
            if secrets.compare_digest(msg["ticket"], self.ticket):
                # A fresh desktop QR plus a valid assertion renews the browser.
                # A replacement browser opts in independently.
                record.pop("endpoint", None)
                response["cookie"] = secrets.token_urlsafe(32)
                record.update(cookie=response["cookie"], until=time.time() + 30 * 86400)
            self.store(record)
            self.close("running")
            threading.Thread(
                target=self.run, args=(self.operation,), daemon=True
            ).start()
        return response

    def run(self, op):
        try:
            message = (
                self.remote.execute(op)
                if isinstance(op, DesktopAction)
                else self.runner(op)
            )
            phase = "complete"
        except SwitchFailure as error:
            message, phase = error.message, "error"
        except (ValueError, OSError, KeyError, TypeError, subprocess.SubprocessError):
            message, phase = (
                "処理が失敗しました。PC でシステムの状態を確認してください",
                "error",
            )
        with self.lock:
            self.phase, self.result = phase, message

    def dispatch(self, role, msg, peer=0):
        with self.lock:
            self.expire()
            op = msg["op"]
            if role == "web" and op in ("peer", "web"):
                node = self.browser_node(msg)
                if op == "peer":
                    return {"ok": True}
                return self.web(msg, node)
            if role == "root" and op == "register":
                return self.begin(
                    Operation(
                        "register",
                        "このブラウザを登録",
                        (
                            "Tide Island の操作承認に使うパスキーを作成します。",
                            "登録だけでは PC の操作は実行されません。",
                            self.origin,
                        ),
                        "",
                    )
                )
            if role == "root" and op == "revoke" and self.phase != "running":
                self.path.unlink(missing_ok=True)
                self.record = {}
                self.close("denied")
                return {"ok": True}
            if role == "session" and op == "screen":
                command = self.remote.observe(peer, msg["data"])
                waiting = (
                    self.phase == "pending"
                    and isinstance(self.operation, DesktopAction)
                    and self.operation.kind == "unlock"
                    and self.remote.matches(self.operation)
                )
                return {"ok": True, "command": command, "waiting": waiting}
            if role == "monitor" and op == "telemetry":
                return {"ok": True, "command": self.remote.report(msg["data"])}
            if role != "desktop":
                raise ValueError("not authorized")
            if op == "status":
                return {
                    "ok": True,
                    "paired": bool(self.record),
                    "deviceBound": bool(self.record.get("node")),
                    "notifications": self.notifications_enabled(),
                    "delivery": self.delivery,
                    "phase": self.phase,
                    "origin": self.origin,
                    **({"message": self.result} if self.phase == "error" else {}),
                }
            if op == "request" and msg["kind"] in ("lock", "unlock", "awake"):
                try:
                    return self.begin(self.remote.plan(msg["kind"], msg["minutes"]))
                except ValueError:
                    return {
                        "ok": False,
                        "error": "この画面では操作できません。ロック状態と Tide の更新を確認してください。",
                    }
            if op == "request":
                return self.begin(
                    describe(
                        msg["kind"], msg.get("system", ""), msg.get("lock", ""),
                        msg.get("evidence", ""),
                    )
                )
            if op in ("poll", "cancel") and msg["id"] == self.ident and self.ident:
                if op == "cancel" and self.phase in ACTIVE:
                    self.close("denied")
                return {"ok": True, "phase": self.phase, "message": self.result}
            raise ValueError("unknown request")


def main():
    if os.geteuid() != 0:
        raise PermissionError()
    roles = {
        0: "root",
        pwd.getpwnam("jeebis").pw_uid: "desktop",
        pwd.getpwnam("tide-phone-web").pw_uid: "web",
    }
    if len(roles) != 3:
        raise ValueError("separate users are required")
    gate = None
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
        Path(SOCKET).unlink(missing_ok=True)
        server.bind(SOCKET)
        # Root owns the socket. A named ACL works immediately for existing
        # logins, without granting membership of a shared group.
        os.chmod(SOCKET, 0o600)
        subprocess.run(
            ["setfacl", "-m", "u:jeebis:rw,u:tide-phone-web:rw,g::---,o::---", SOCKET],
            check=True, timeout=5,
        )
        server.listen(16)
        while True:
            conn, _ = server.accept()
            with conn:
                conn.settimeout(2)
                response = {"ok": False}
                try:
                    pid, uid, _ = struct.unpack(
                        "3i", conn.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12)
                    )
                    role = roles[uid]
                    msg = read(conn)
                    if role == "desktop" and msg["op"] in ("screen", "telemetry"):
                        # Desktop CLI operations cannot act as the session locker.
                        # Bind these channels to the kernel's peer PID and unit.
                        group = Path(f"/proc/{pid}/cgroup").read_text().strip()
                        if msg["op"] == "screen" and group.endswith(
                            "/tide-island.service"
                        ):
                            role = "session"
                        elif msg["op"] == "telemetry" and group.endswith(
                            "/tide-phone-monitor.service"
                        ):
                            role = "monitor"
                        else:
                            raise PermissionError()
                    if role == "root" and msg["op"] == "revoke" and gate is None:
                        STATE.unlink(missing_ok=True)
                        response = {"ok": True}
                    else:
                        if gate is None:
                            gate = Gate(STATE, local_origin())
                        response = gate.dispatch(role, msg, pid)
                except (
                    OSError,
                    KeyError,
                    TypeError,
                    ValueError,
                    OverflowError,
                    RecursionError,
                    AttributeError,
                    subprocess.SubprocessError,
                ):
                    pass
                with contextlib.suppress(OSError):
                    write(conn, response)


if __name__ == "__main__":
    main()
