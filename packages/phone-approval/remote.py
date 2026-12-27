"""Phone actions and fresh, non-sensitive observations. No command line from the web."""

import re
import threading
import time
from dataclasses import dataclass

DURATIONS = {"unlock": (5, 15, 30), "lock": (0,), "awake": (0, 30, 60, -1)}
AGENTS = {"Codex", "Claude", "Gemini", "Antigravity", "Agent"}


def now():
    return time.clock_gettime(time.CLOCK_BOOTTIME)


@dataclass(frozen=True)
class DesktopAction:
    kind: str
    minutes: int
    title: str
    details: tuple
    target: tuple
    expires: float


def bounded(value, high):
    if type(value) is not int or not 0 <= value <= high:
        raise ValueError()
    return value


class Remote:
    def __init__(self):
        self.changed = threading.Condition()
        self.target = None
        self.expires = self.telemetry_expires = 0
        self.state = {}
        self.telemetry = {}
        self.command = None
        self.sent = False

    def dashboard(self):
        with self.changed:
            fresh = now() < self.telemetry_expires
            ready = now() < self.expires and self.target is not None
            data = self.telemetry if fresh else {}
            return {
                "ready": ready,
                "locked": data.get("locked"),
                "awake": 0,
                "awakeSeconds": 0,
                "remaining": 0,
                "agents": data.get("agents", []),
                "nix": data.get(
                    "nix", {"state": "idle", "generation": 0, "revision": ""}
                ),
                **(self.state if ready else {}),
            }

    def report(self, data):
        # This unprivileged source can request a lock, never attest to an
        # authenticated screen unlock. Do not forward arbitrary strings.
        locked, nix, agents = data["locked"], data["nix"], data["agents"]
        if locked is not None and type(locked) is not bool:
            raise ValueError()
        if (
            not isinstance(agents, list)
            or len(agents) > 20
            or nix["state"]
            not in ("idle", "building", "switching", "complete", "error")
            or not re.fullmatch("[0-9a-f]{0,40}", nix["revision"])
        ):
            raise ValueError()
        rows = []
        for row in agents:
            if row["name"] not in AGENTS or row["state"] not in (
                "working",
                "needs",
                "idle",
                "error",
            ):
                raise ValueError()
            rows.append(
                {
                    "name": row["name"],
                    "state": row["state"],
                    "count": bounded(row["count"], 10000),
                }
            )
        with self.changed:
            self.telemetry = {
                "locked": locked,
                "agents": rows,
                "nix": {
                    "state": nix["state"],
                    "revision": nix["revision"][:10],
                    "generation": bounded(nix["generation"], 1000000000),
                },
            }
            self.telemetry_expires = now() + 15
            self.changed.notify_all()
            if (
                self.command
                and self.command.kind == "lock"
                and self.command.target == ()
                and not self.sent
                and locked is False
                and now() < self.command.expires
            ):
                self.sent = True
                return {"action": "lock"}
            return {}

    def observe(self, pid, data):
        epoch, locked, awake = data["epoch"], data["locked"], data["awake"]
        if (
            not re.fullmatch("[0-9a-f]{32}", epoch)
            or type(locked) is not bool
            or type(awake) is not int
            or awake not in DURATIONS["awake"]
        ):
            raise ValueError()
        state = {
            "locked": locked,
            "awake": awake,
            "awakeSeconds": bounded(data["awakeSeconds"], 86400),
            "remaining": bounded(data["remaining"], 1800),
        }
        with self.changed:
            self.target, self.state = (pid, epoch), state
            self.expires = now() + 5
            self.changed.notify_all()
            op = self.command
            if not op or op.target != self.target or self.sent or now() >= op.expires:
                return {}
            if (op.kind == "unlock" and not locked) or (op.kind == "lock" and locked):
                return {}
            self.sent = True
            return {
                "action": op.kind,
                "epoch": epoch,
                "minutes": op.minutes,
                "expires": op.expires,
            }

    def plan(self, kind, minutes):
        if type(minutes) is not int or minutes not in DURATIONS[kind]:
            raise ValueError()
        with self.changed:
            state = self.dashboard()
            target = self.target if state["ready"] else ()
            if kind == "lock" and state["locked"] is False:
                title = "PC を今すぐロック"
                details = ("PC の画面をロックします。作業中のアプリは終了しません。",)
            elif kind == "unlock" and target and state["locked"] is True:
                title = f"PC のロックを {minutes} 分間解除"
                details = (
                    "その場にいる人が画面を見たり PC を操作したりできます。",
                    f"操作中でも {minutes} 分後に再ロックします。",
                )
            elif kind == "awake" and target:
                label = {0: "オフ", 30: "30 分", 60: "1 時間", -1: "解除するまで"}[
                    minutes
                ]
                title = "点灯維持 · " + label
                details = (
                    "無操作によるロックの設定を変更します。今のロックや一時解除の期限には影響しません。",
                )
            else:
                raise ValueError("Screen not ready")
            return DesktopAction(kind, minutes, title, details, target, now() + 30)

    def matches(self, op):
        try:
            return (
                now() < op.expires
                and self.plan(op.kind, op.minutes).target == op.target
            )
        except ValueError:
            return False

    def execute(self, op):
        with self.changed:
            if self.command is not None or not self.matches(op):
                raise ValueError("Stale screen")
            self.command, self.sent = op, False
            deadline = min(now() + 12, op.expires + 3)
            try:
                while now() < deadline:
                    state = self.dashboard()
                    if self.sent:
                        if op.kind == "lock" and state["locked"] is True:
                            return "PC をロックしました"
                        if (
                            op.kind == "unlock"
                            and state["locked"] is False
                            and state["remaining"] > 0
                        ):
                            return "PC を一時的に解除しました"
                        if (
                            op.kind == "awake"
                            and state["ready"]
                            and state["awake"] == op.minutes
                        ):
                            return "点灯維持を変更しました"
                    elif not self.matches(op):
                        break
                    self.changed.wait(timeout=0.5)
            finally:
                self.command = None
            raise ValueError("No acknowledgement from desktop")
