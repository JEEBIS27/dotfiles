"""Display-only authentication events on the per-user Tide socket."""
import asyncio
import itertools
import json
import re

from tide_origin import run

APPS = {"terminal": "端末", "codex": "Codex", "claude": "Claude Code",
        "gemini": "Gemini CLI", "antigravity": "Antigravity"}
ACTIONS = {"validate": "管理者認証", "build": "NixOS ビルド", "switch": "システムの切り替え",
           "setup": "NixOS 初期設定", "sync": "システムの同期"}
# Expanded description, running label, confirmed result.
REQUESTS = {
    "switch": ("システムの切り替え", "切り替え中", "切り替え完了"),
    "verify": ("管理者権限の確認", "権限を確認中", "権限確認済み"),
    "pair": ("スマホの登録", "スマホを登録中", "スマホ登録済み"),
    "lock": ("画面ロック", "ロック中", "ロック完了"),
    "unlock": ("一時解除", "一時解除中", "一時解除完了"),
    "awake": ("点灯維持", "点灯維持の設定中", "点灯維持を設定"),
}
CHANNELS = {"phone": ("Jeebis Remote", "スマホで承認待ち"), "pc": ("管理者認証", "認証待ち")}
RESULTS = {"interrupted": "結果不明", "waiting": "認証待ち", "reading": "指紋を確認中", "success": "認証済み",
           "failure": "認証できませんでした", "cancelled": "認証を中止", "expired": "認証期限切れ"}


async def fingerprint(changed):
    # Only observe the device's public presence flag during a pending prompt.
    # Do not start fprintd, claim a device, or treat a scan as authorization.
    service = "net.reactivated.Fprint"
    bus = ("busctl", "--system", "--auto-start=no", "--timeout=500ms", "--json=short")
    try:
        for _ in range(4):
            await asyncio.sleep(0.35)
            raw = await run(*bus, "call", service, "/net/reactivated/Fprint/Manager",
                            service + ".Manager", "GetDevices", check=False)
            if raw:
                break
        if not raw:
            return
        devices = json.loads(raw)["data"][0]
        while devices:
            present = False
            for device in devices:
                raw = await run(*bus, "get-property", service, device, service + ".Device", "finger-present")
                present |= json.loads(raw)["data"] is True
            changed("reading" if present else "waiting")
            await asyncio.sleep(0.25)
    except (OSError, ValueError, TimeoutError, KeyError, IndexError, TypeError):
        changed("waiting")


class AuthDisplay:
    def __init__(self, emit):
        self.emit = emit
        self.sequence = itertools.count()
        self.prompts = {}
        self.caches = {}

    def publish(self):
        self.emit(auth=list(self.prompts.values()), authCache=list(self.caches))

    async def receive(self, msg, reader):
        # No free-form titles, commands, arguments, tokens or actions.
        if "channel" in msg:
            await self.watch_request(msg, reader)
            return
        tty = msg.get("tty")
        if not isinstance(tty, str) or not re.fullmatch(r"(?:pts/|tty)\d{1,7}", tty):
            raise ValueError("Invalid terminal")
        if msg["phase"] == "cached":
            await self.watch_cache(tty, reader)
            return
        app = APPS[msg["source"]]
        action = ACTIONS[msg["operation"]]
        rev = msg.get("revision", "")
        if msg["phase"] != "waiting" or not isinstance(rev, str) or not re.fullmatch(r"(?:[0-9a-f]{7,10})?", rev):
            raise ValueError("Invalid authentication status")
        row = dict(id="auth:" + tty, kind="auth", source={"app": app}, tty=tty,
                   action=action, revision=rev, popup=msg.get("popup") is True)
        # A new prompt supersedes any previous observation for this terminal.
        self.caches.pop(tty, None)
        self.prompts[tty] = row

        def change(phase):
            if self.prompts.get(tty) is row and row.get("phase") != phase:
                row.update(phase=phase, title=RESULTS[phase])
                self.publish()

        change("waiting")
        scan = asyncio.create_task(fingerprint(change))
        try:
            raw = await asyncio.wait_for(reader.readline(), 360)
            scan.cancel()
            phase = json.loads(raw)["phase"] if raw else "cancelled"
            if phase in ("success", "failure", "cancelled"):
                change(phase)
                await asyncio.sleep(1.6 if phase == "success" else 2.4)
        finally:
            scan.cancel()
            if self.prompts.get(tty) is row:
                self.prompts.pop(tty)
                self.publish()

    async def watch_request(self, msg, reader):
        channel, operation = msg["channel"], msg["operation"]
        app, waiting = CHANNELS[channel]
        if msg["phase"] != "waiting" or (channel == "pc" and operation not in ("switch", "verify")):
            raise ValueError("Invalid request")
        # This ID belongs only to the animation. It cannot identify a gate job.
        identity = f"{channel}-{next(self.sequence)}"
        action, processing, success = REQUESTS[operation]
        row = dict(id="auth:" + identity, kind="auth", source={"app": app}, channel=channel,
                   action=action, phase="waiting", title=waiting)
        self.prompts[identity] = row

        def change(phase):
            if phase == "failure":
                title = "処理に失敗" if row["phase"] == "processing" else "認証に失敗"
            elif phase == "processing":
                title = processing
            elif phase == "success":
                title = success
            else:
                title = RESULTS[phase]
            row.update(phase=phase, title=title)
            self.publish()

        self.publish()

        # Only a local PAM prompt can be accompanied by a physical scan.
        def contact(phase):
            if row["phase"] in ("waiting", "reading") and phase != row["phase"]:
                row.update(phase=phase, title=waiting if phase == "waiting" else RESULTS[phase])
                self.publish()

        scan = asyncio.create_task(fingerprint(contact)) if channel == "pc" else None
        try:
            while True:
                raw = await asyncio.wait_for(reader.readline(), 2700 if row["phase"] == "processing" else 360)
                if scan:
                    scan.cancel()
                    scan = None
                phase = json.loads(raw)["phase"] if raw else "interrupted"
                if phase == "processing" and row["phase"] != "processing":
                    change(phase)
                    continue
                if phase not in ("success", "failure", "cancelled", "expired", "interrupted"):
                    raise ValueError("Invalid request phase")
                change(phase)
                await asyncio.sleep(1.6 if phase == "success" else 2.4)
                return
        finally:
            if scan:
                scan.cancel()
            self.prompts.pop(identity, None)
            self.publish()

    async def watch_cache(self, tty, reader):
        self.caches[tty] = reader
        self.publish()
        expired = False
        try:
            while raw := await asyncio.wait_for(reader.readline(), 45):
                phase = json.loads(raw)["phase"]
                if phase != "cached":
                    expired = phase == "expired" and self.caches.get(tty) is reader
                    break
                # A new validation may have hidden the previous timestamp.
                # Its observer keeps the tty lock and can confirm it again.
                if tty not in self.caches:
                    self.caches[tty] = reader
                    self.publish()
        finally:
            if self.caches.get(tty) is reader:
                self.caches.pop(tty)
                self.publish()
        if expired and tty not in self.prompts:
            row = dict(id="auth:" + tty, kind="auth", source={"app": "sudo"}, tty=tty,
                       phase="expired", title=RESULTS["expired"], action=ACTIONS["validate"], revision="")
            self.prompts[tty] = row
            self.publish()
            await asyncio.sleep(1.6)
            if self.prompts.get(tty) is row:
                self.prompts.pop(tty)
                self.publish()
