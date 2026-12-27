"""Tide activity broker, producer CLI and stdio MCP adapter."""
import argparse
import asyncio
import contextlib
import fcntl
import json
import os
import re
import shutil
import socket
import struct
import sys
import time
import uuid
from pathlib import Path

import tide_notifications as notifications
from tide_origin import ancestors, capture, choose, locate, open_source, outputs, run

LIMIT = 256 * 1024
RANK = {"needs": 0, "notification": 1, "done": 1, "progress": 2, "working": 3}
SOCKET = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")) / "tide-island" / "activity.sock"


def line(obj):
    return (json.dumps(obj, ensure_ascii=False, separators=(",", ":")) + "\n").encode()


def log(msg):
    print(msg, file=sys.stderr, flush=True)


def now():
    return int(time.time() * 1000)


def clean_source(data, pid):
    return {"app": str(data.get("app") or "Tide")[:200], "desktop": str(data.get("desktop") or "")[:244],
            "pid": pid, "window": str(data.get("window") or "")[:100]}


# Remote receives only labeled counts, including while the render channel is private.
_REMOTE_APPS = {
    "codex": "Codex", "codex cli": "Codex", "openai codex": "Codex",
    "claude": "Claude", "claude code": "Claude",
    "gemini": "Gemini", "gemini cli": "Gemini", "google gemini": "Gemini",
    "antigravity": "Antigravity", "antigravity ide": "Antigravity",
    "antigravity cli": "Antigravity", "google antigravity": "Antigravity",
}


def remote_agents(live):
    counts = {}
    priority = ("needs", "error", "working", "idle")
    for key, row in live.items():
        kind = row["kind"]
        if kind not in ("working", "progress", "needs", "done") or row["category"] != "activity":
            continue
        app = re.sub(r"[-_ ]+", " ", row["source"]["app"].strip().lower())
        name = _REMOTE_APPS.get(app)
        if not name:
            if not key.startswith(("job:ai:", "herdr:")):
                continue
            name = "Agent"
        state = {"working": "working", "progress": "working", "needs": "needs",
                 "done": "error" if row["failed"] else "idle"}[kind]
        group = counts.setdefault(name, {"name": name, "state": state, "count": 0})
        group["count"] += 1
        if priority.index(state) < priority.index(group["state"]):
            group["state"] = state
    return sorted(counts.values(), key=lambda r: (priority.index(r["state"]), r["name"]))


class Broker:
    def __init__(self):
        from tide_auth_display import AuthDisplay
        self.auth = AuthDisplay(self.auth_status)
        self.live = {}
        self.history = {}
        self.waiters = {}
        self.tasks = set()
        self.pending_calls = {}
        self.timers = {}
        self.presentation_start = {}
        self.notification_ms = 6000
        self.prefs = notifications.Preferences()
        self.endpoint = notifications.Endpoint(self)
        self.bridges = {}
        self.snoozed = {}
        self.sharing = self.quiet = self.locked = self.game = self.recording = False
        self.last_sound = 0.0

    def spawn(self, coroutine):
        task = asyncio.create_task(coroutine)
        self.tasks.add(task)
        task.add_done_callback(self.tasks.discard)
        def report(t):
            if not t.cancelled() and t.exception():
                log(str(t.exception()))
        task.add_done_callback(report)
        return task

    def emit(self, **data):
        sys.stdout.buffer.write(line(data))
        sys.stdout.flush()

    def auth_status(self, **data):
        if self.recording or self.sharing or self.locked:
            data = dict(auth=[], authCache=[])
        self.emit(**data)

    def set_sharing(self, active):
        if self.sharing != active:
            self.sharing = active
            self.snapshot()
            self.auth.publish()

    def snapshot(self):
        private = self.sharing or self.recording or self.locked
        ordered = sorted(self.live.values(), key=lambda r: (RANK[r["kind"]], -r["updated"]))
        # Never send private text across the render pipe while presenting.
        if private:
            ordered = [r for r in ordered if r["category"] == "privacy"]
        history = [] if private else list(reversed(self.history.values()))
        self.emit(items=ordered, history=history, sharing=self.sharing, game=self.game,
                  rules=self.prefs.apps, snoozes=len(self.snoozed))

    def forget(self, key):
        self.remove(key)
        self.history.pop(key, None)
        snooze = self.snoozed.pop(key, None)
        if snooze:
            snooze[0].cancel()

    def dismiss(self, key, row):
        if row.get("native") and self.endpoint.owned:
            self.endpoint.close(row["native"], 2)
        self.forget(key)

    def wake(self, key):
        pair = self.snoozed.pop(key, None)
        if not pair:
            return
        row = pair[1]
        if row.get("calendarEnd") and row["calendarEnd"] <= now():
            return
        pref = self.prefs.apps.get(row["appKey"], {})
        if pref.get("mode") == "off":
            self.dismiss(key, row)
            return
        row.update(updated=now(), phaseChangedAt=now(), chip=pref.get("mode") == "quiet",
                   kind="notification", mode=pref.get("mode", "standard"))
        self.live[key] = self.history[key] = row
        self.trim_history()
        self.schedule_expiry(key)
        self.snapshot()

    def close_notification(self, ident, reason):
        key = f"notify:{ident}"
        row = self.live.get(key) or self.history.get(key)
        if key in self.snoozed:
            if reason == 1:
                self.snoozed[key][1].update(native=0, actions=[])
            else:
                self.forget(key)
        if row:
            row.update(actions=[], native=0, updated=now())
            self.remove(key)
            if reason != 1 or row.get("transient") or row["kind"] == "progress":
                self.history.pop(key, None)
        self.snapshot()

    def remove(self, key):
        self.presentation_start.pop(key, None)
        self.live.pop(key, None)
        timer = self.timers.pop(key, None)
        if timer:
            timer.cancel()

    def expire(self, key):
        self.remove(key)
        self.snapshot()

    async def pin(self, source):
        with contextlib.suppress(OSError, ValueError, TimeoutError):
            w = await locate(source)
            if w:
                source.update(window=w[0], windowApp=w[1])

    def put(self, key, kind, title, body, source, *, choices=(), token="", value=None, native=0, actions=(), started=None, new_turn=False, failed=False,
            category="activity", persistent=False, chip=False, lifetime=None,
            urgency=1, group="", icon="", transient=False, suppress=False, resident=False,
            calendarStart=0, calendarEnd=0):
        previous = self.live.get(key) or self.history.get(key)
        self.remove(key)
        if previous and not source.get("window") and previous["source"].get("window"):
            source.update({k: previous["source"][k] for k in ("window", "windowApp") if k in previous["source"]})
        if not source.get("window") and not previous and not native and source.get("pid"):
            self.spawn(self.pin(source))
        app = source.get("desktop") or source["app"]
        pref = self.prefs.apps.get(app, {})
        mode = pref.get("mode", "standard")
        # Never silently discard an interactive caller or a privacy indicator.
        if token or category == "privacy":
            mode = "standard"
        if mode == "off":
            self.forget(key)
            self.snapshot()
            return {"mode": "off"}
        continuing = previous and previous["kind"] not in ("done", "notification")
        updated = now()
        same_phase = previous and previous["kind"] == kind and not new_turn
        phase_changed = previous["phaseChangedAt"] if same_phase else updated
        row = {
            "category": category, "urgency": urgency, "group": group, "mode": mode,
            "appKey": app, "icon": icon, "chip": chip or mode == "quiet",
            "resident": resident, "transient": transient, "persistent": persistent,
            "calendarStart": calendarStart, "calendarEnd": calendarEnd, "lifetime": lifetime,
            "id": key, "kind": kind, "title": str(title or source["app"])[:512], "body": str(body or "")[:8192],
            "source": source, "choices": list(choices), "token": token, "value": value,
            "actions": list(actions), "native": native, "failed": failed,
            "started": started or (previous["started"] if continuing and not new_turn else updated),
            "updated": updated, "phaseChangedAt": phase_changed,
        }
        if key in self.snoozed:
            self.snoozed[key] = (self.snoozed[key][0], row)
            return row
        self.live[key] = row
        if (kind in ("done", "notification") or native) and not transient:
            self.history.pop(key, None)
            self.history[key] = row
            self.trim_history()
        if kind in ("done", "notification") and not persistent:
            self.schedule_expiry(key)
        sound = pref.get("sound", "none")
        if (sound != "none" and kind in ("notification", "done") and not same_phase
                and mode in ("priority", "standard") and not suppress and not self.quiet
                and not (self.sharing or self.recording or self.locked or self.game)
                and time.monotonic() - self.last_sound > 1.5):
            self.last_sound = time.monotonic()
            self.spawn(notifications.play(sound))
        self.snapshot()
        return row

    def trim_history(self):
        while len(self.history) > 80:
            key = next(iter(self.history))
            self.history.pop(key)

    def schedule_expiry(self, key):
        timer = self.timers.pop(key, None)
        if timer:
            timer.cancel()
        row = self.live[key]
        remaining = self.presentation_start.get(key, row["updated"]) + (row.get("lifetime") or self.notification_ms) - now()
        self.timers[key] = asyncio.get_running_loop().call_later(max(0, remaining) / 1000, self.collapse, key)

    def collapse(self, key):
        row = self.live.get(key)
        if row and row.get("calendarEnd", 0) and row["calendarEnd"] > now():
            row["chip"] = True
            self.timers.pop(key, None)
            self.snapshot()
        else:
            self.expire(key)

    async def producer(self, reader, writer):
        key = token = None
        try:
            message = json.loads(await asyncio.wait_for(reader.readline(), 8))
            op = message["op"]
            peer = writer.get_extra_info("socket")
            pid, uid, _ = struct.unpack("3i", peer.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12))
            if uid != os.getuid():
                raise ValueError("Different desktop user")
            if op == "remote-summary":
                writer.write(line({"agents": remote_agents(self.live)}))
                await writer.drain()
                return
            if op == "auth":
                await self.auth.receive(message, reader)
                return
            key = "job:" + str(message.get("id") or uuid.uuid4())[:256]
            previous = self.live.get(key) or self.history.get(key) or {}
            origin = previous.get("source", {})
            source = clean_source({field: message.get(field) or origin.get(field) for field in ("app", "desktop", "window")}, pid)
            source["lineage"] = ancestors(pid)
            terminal = message.get("terminal")
            if terminal and isinstance(terminal, str):
                source.update(terminal=terminal, desktop="jeebis-agents")
            if op == "ask":
                if key in self.waiters:
                    raise ValueError("This question is already pending")
                token = uuid.uuid4().hex
                options = message.get("choices", [])
                if not isinstance(options, list) or len(options) > 32 or any(not isinstance(x, str) for x in options):
                    raise ValueError("Invalid choices")
                self.waiters[key] = token, writer
                self.put(key, "needs", message["title"], message.get("body"), source, token=token, choices=options)
                await reader.read(1)  # The requesting process owns the lifetime of the question.
                return
            if key in self.waiters:
                raise ValueError("This activity is awaiting its caller's reply")
            if op == "remove":
                if not (message.get("sessionEnd") and previous.get("kind") == "done"):
                    self.remove(key)
                    self.snapshot()
            elif op in ("working", "progress", "done", "attention"):
                value = message.get("value")
                if value is not None and not 0 <= float(value) <= 100:
                    raise ValueError("Progress must be between 0 and 100")
                if key.startswith("job:browser:") and ":down:" in key:
                    for item in list(self.live):
                        if item.startswith("launcher:") and "helium" in item.lower():
                            self.remove(item)
                if key.startswith("job:ai:") and source.get("terminal"):
                    # A native hook and Herdr may report the very same turn.
                    # Prefer the native session, retaining Herdr's focus target.
                    self.remove("herdr:" + source["terminal"])
                self.put(key, "needs" if op == "attention" else op, message["title"], message.get("body"), source,
                         value=float(value) if value is not None else None, new_turn=bool(message.get("newTurn")),
                         category=message.get("category") if message.get("category") in ("build", "transfer", "files") else "activity",
                         failed=message.get("failed") is True)
            else:
                raise ValueError("Unknown activity operation")
            writer.write(line({"ok": True}))
            await writer.drain()
        except (OSError, KeyError, TypeError, ValueError, TimeoutError) as exc:
            if not writer.is_closing():
                writer.write(line({"error": str(exc)}))
                with contextlib.suppress(OSError):
                    await writer.drain()
        finally:
            if token and self.waiters.get(key, (None,))[0] == token:
                self.waiters.pop(key)
                self.expire(key)
            writer.close()

    async def control(self, msg):
        op, key = msg.get("op"), msg.get("id")
        row = self.live.get(key) or self.history.get(key)
        if op == "duration":
            self.notification_ms = max(100, min(60000, int(msg["ms"])))
            for pending in list(self.timers):
                self.schedule_expiry(pending)
        elif op == "presentation":
            if key in self.timers and row and row["updated"] == msg.get("updated"):
                # Keep the event live through contact, then start its reading time.
                self.presentation_start[key] = now() + (0 if msg.get("finished") else 400)
                self.schedule_expiry(key)
        elif op == "local":
            self.put("local:" + uuid.uuid4().hex, "notification", msg["title"], msg.get("body"), clean_source(msg, 0))
        elif op == "context":
            self.quiet = bool(msg.get("quiet"))
            self.locked = bool(msg.get("locked"))
            self.recording = bool(msg.get("recording"))
            self.snapshot()
            self.auth.publish()
        elif op == "preferences":
            app = msg.get("app")
            mode = msg.get("mode")
            self.prefs.update(app, mode, msg.get("sound", "none"))
            pending = {k: pair[1] for k, pair in self.snoozed.items()}
            for k, item in {**pending, **self.history, **self.live}.items():
                if item["appKey"] != app or item["token"] or item["category"] == "privacy":
                    continue
                if mode == "off":
                    self.dismiss(k, item)
                else:
                    item.update(mode=mode, chip=mode == "quiet" or item.get("persistent", False), updated=now())
            self.snapshot()
        elif op == "clear":
            for k, item in list(self.history.items()):
                if not item["persistent"] and item["kind"] != "progress":
                    self.dismiss(k, item)
            self.snapshot()
        elif op in ("dismiss", "snooze") and row and not row["token"] and not row["persistent"]:
            if op == "snooze":
                delay = msg.get("minutes", 5)
                if delay not in (5, 15, 60) or row["kind"] not in ("notification", "done"):
                    raise ValueError("再通知できない項目です")
                self.forget(key)
                timer = asyncio.get_running_loop().call_later(delay * 60, self.wake, key)
                self.snoozed[key] = (timer, row)
            else:
                self.dismiss(key, row)
            self.snapshot()
        elif op == "outputs":
            self.emit(outputKind=msg["kind"], outputs=await outputs(msg["kind"]))
        elif op == "choose":
            await choose(msg["kind"], msg["value"])
            self.emit(outputKind=msg["kind"], outputs=await outputs(msg["kind"]))
        elif op == "capture":
            await asyncio.sleep(0.4)
            await capture(msg["value"])
        elif op == "media":
            await open_source(clean_source(msg, 0))
        elif op in ("reply", "skip"):
            waiter = self.waiters.get(key)
            if not waiter or waiter[0] != msg.get("token") or not row:
                raise ValueError("This request has ended.")
            response = {"type": "skipped"}
            if op == "reply":
                value = msg["value"]
                if not isinstance(value, str) or not value.strip() or len(value.encode()) > LIMIT // 2:
                    raise ValueError("Enter a reply within 128 KiB.")
                choice = msg.get("choice") is True
                option = value if choice else msg.get("option")
                if option and option not in row["choices"]:
                    raise ValueError("This choice has expired.")
                response = {"answer": value, "type": "choice" if choice else "text"}
                if option and not choice:
                    response.update(type="choice_and_text", option=option)
            _, writer = self.waiters.pop(key)
            self.expire(key)
            try:
                writer.write(line(response))
                await writer.drain()
            finally:
                writer.close()
        elif op in ("open", "action") and row:
            actions = dict(row["actions"])
            action = msg.get("value") if op == "action" else "default"
            prefix = key.partition(":")[0]
            if prefix in self.bridges:
                if op == "open":
                    if prefix in ("calendar", "work"):
                        await self.bridges[prefix].action(key, "open")
                    return
                if action not in actions:
                    raise ValueError("操作の有効期限が切れました")
                await self.bridges[prefix].action(key, action)
                return
            if action in actions and row["native"]:
                if self.endpoint.owned:
                    self.endpoint.invoke(row, action, msg.get("text"))
                    return
                try:
                    await run("makoctl", "invoke", "-n", row["native"], action)
                    return
                except ValueError:
                    if op == "action":
                        raise
            if op == "open":
                await open_source(row["source"])
        else:
            raise ValueError("This activity is no longer available.")

    async def controls(self):
        reader = asyncio.StreamReader(limit=LIMIT)
        await asyncio.get_running_loop().connect_read_pipe(lambda: asyncio.StreamReaderProtocol(reader), sys.stdin)
        async def dispatch(raw):
            try:
                await self.control(json.loads(raw))
            except (ValueError, OSError, KeyError, TypeError, TimeoutError) as exc:
                self.emit(error=str(exc)[:300])
        async for raw in reader:
            self.spawn(dispatch(raw))

    def accept_notification(self, ident, data, sender):
        app, _, icon, title, body, buttons, hints, timeout = data
        key = f"notify:{ident}"
        source = clean_source({"app": app or hints.get("desktop-entry") or "アプリ",
                               "desktop": hints.get("desktop-entry")}, 0)
        value = hints.get("value", hints.get("progress"))
        value = value if type(value) in (float, int) and 0 <= value <= 100 else None
        meta = notifications.classify(hints, app, icon, value)
        finished = meta.pop("complete") or meta["failed"]
        kind = "done" if finished else "notification" if value is None else "progress"
        actions = [(key[:256], label[:120]) for key, label in zip(buttons[:48:2], buttons[1:48:2]) if 0 < len(key) <= 256]
        previous = self.live.get(key) or self.history.get(key)
        if previous and previous.get("sender") == sender:
            source["pid"] = previous["source"].get("pid", 0)
        if meta["transient"]:
            self.history.pop(key, None)
        row = self.put(key, kind, title, body, source, actions=actions, value=value, native=ident,
                       resident=bool(hints.get("resident")), **meta)
        if row.get("mode") != "off":
            row["sender"] = sender
            if not previous or previous.get("sender") != sender:
                self.spawn(self.pin_sender(sender, source))
        return row

    async def pin_sender(self, sender, source):
        with contextlib.suppress(OSError, ValueError, TimeoutError):
            payload = await run("busctl", "--user", "--json=short", "call", "org.freedesktop.DBus",
                                "/org/freedesktop/DBus", "org.freedesktop.DBus", "GetConnectionUnixProcessID", "s", sender)
            source["pid"] = json.loads(payload)["data"][0]
            await self.pin(source)

    async def herdr(self):
        if not shutil.which("hc"):
            return
        seen = {}
        while True:
            try:
                listing = json.loads(await run("hc", "ls", "--json"))["terminals"]
                addresses = {w["address"] for w in listing} | set(seen)
                for address in addresses:
                    key = "herdr:" + address
                    info = json.loads(await run("hc", "get", address, "--json", check=False) or "{}")
                    status = info.get("status") or {}
                    state = status.get("state")
                    if not state and info.get("state") == "finished" and address in seen:
                        state = "done" if not info.get("exit_code") else "error"
                    stamp = (state, info.get("status_ms"), info.get("turn"))
                    if state not in ("working", "blocked", "done", "error"):
                        seen.pop(address, None)
                        if key in self.live:
                            self.expire(key)
                        continue
                    if seen.get(address) == stamp:
                        continue
                    if any(k.startswith("job:ai:") and row["source"].get("terminal") == address
                           for k, row in self.live.items()):
                        seen[address] = stamp
                        continue
                    if state in ("done", "error") and (address not in seen and now() - (info.get("status_ms") or 0) > 10000):
                        continue
                    seen[address] = stamp
                    app = status.get("app") or "Herdr"
                    source = clean_source({"app": app, "desktop": "jeebis-agents"}, 0)
                    source["terminal"] = address
                    value = status.get("progress")
                    kind = {"working": "working", "blocked": "needs", "done": "done", "error": "done"}[state]
                    label = status.get("title") or {"working":"Working", "blocked":"Needs you", "done":"Completed", "error":"Failed"}[state]
                    old = self.live.get(key)
                    self.put(key, kind, label, status.get("msg"), source, value=value,
                             started=(old or {}).get("started") or info.get("status_ms"), failed=state == "error")
                    if info.get("state") == "finished":
                        seen.pop(address, None)
            except (OSError, ValueError, KeyError, TimeoutError) as exc:
                log(f"Herdr: {exc}")
            await asyncio.sleep(4)

    def launcher_progress(self, sender, data):
        if len(data) != 2 or not data[0].startswith("application://"):
            return
        desktop = data[0].removeprefix("application://").removesuffix(".desktop")
        if "helium" in desktop.lower() and any(
                k.startswith("job:browser:") and ":down:" in k for k in self.live):
            return
        key = "launcher:" + sender + ":" + desktop
        attrs = {k:v["data"] for k,v in data[1].items()}
        if attrs.get("progress-visible") is False:
            old = self.live.get(key)
            if old and old.get("value") == 100:
                self.put(key, "done", "転送完了", "", old["source"], category="transfer")
            elif old:
                self.expire(key)
        elif "progress" in attrs and (attrs.get("progress-visible") or key in self.live):
            value = max(0, min(100, round(attrs["progress"] * 100)))
            self.put(key, "progress", desktop, "転送中", clean_source({"app": desktop, "desktop": desktop}, 0), value=value, category="transfer")

    async def monitor(self):
        iface = "org.freedesktop.Notifications"
        filters = [] if self.endpoint.owned else [
            f"--match=type='method_call',interface='{iface}',member='Notify'",
            f"--match=type='method_return',sender='{iface}'", f"--match=type='signal',interface='{iface}'"]
        while True:
            proc = await asyncio.create_subprocess_exec("busctl", "--user", "--json=short", *filters,
                "--match=type='signal',interface='com.canonical.Unity.LauncherEntry',member='Update'",
                "monitor", stdout=-1, stderr=asyncio.subprocess.DEVNULL, limit=LIMIT)
            try:
                async for raw in proc.stdout:
                    e = json.loads(raw)
                    member = e.get("member")
                    data = e.get("payload", {}).get("data", [])
                    if member == "Update" and e.get("interface") == "com.canonical.Unity.LauncherEntry":
                        self.launcher_progress(e["sender"], data)
                    elif member == "Notify" and len(data) == 8:
                        self.pending_calls[e["sender"], e["cookie"]] = data
                        if len(self.pending_calls) > 256:
                            self.pending_calls.pop(next(iter(self.pending_calls)))
                    elif e["type"] == "method_return":
                        sender = e.get("destination")
                        sent = self.pending_calls.pop((sender, e.get("reply_cookie")), None)
                        if sent and data:
                            sent[6] = {k:v.get("data") for k,v in sent[6].items()}
                            self.accept_notification(int(data[0]), sent, sender)
                    elif member == "NotificationClosed" and data:
                        self.close_notification(data[0], data[1])
            except (ValueError, KeyError, TypeError, AttributeError, IndexError, OSError) as exc:
                log(exc)
            finally:
                if proc.returncode is None:
                    with contextlib.suppress(ProcessLookupError):
                        proc.terminate()
                await proc.wait()
            self.pending_calls.clear()
            await asyncio.sleep(2)

    async def serve(self):
        SOCKET.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        with (SOCKET.parent / "activity.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            SOCKET.unlink(missing_ok=True)
            server = await asyncio.start_unix_server(self.producer, SOCKET, limit=LIMIT)
            SOCKET.chmod(0o600)
            async with server:
                if os.environ.get("TIDE_NOTIFICATION_SERVER") == "1":
                    try:
                        self.endpoint.start()
                    except Exception as exc:
                        log(f"Notification endpoint unavailable: {type(exc).__name__}")
                if os.environ.get("TIDE_DESKTOP_SOURCES") == "1":
                    from tide_devices import DeviceBridge
                    from tide_calendar import CalendarBridge
                    from tide_work import WorkBridge
                    self.bridges = {"calendar": CalendarBridge(self), "device": DeviceBridge(self),
                                    "work": WorkBridge(self)}
                    for provider in self.bridges.values():
                        self.spawn(provider.run())
                    self.spawn(notifications.games(self))
                if self.endpoint.owned or self.bridges:
                    self.spawn(notifications.pump())
                self.spawn(self.monitor())
                self.spawn(self.herdr())
                self.snapshot()
                await self.controls()


async def request(msg):
    reader, writer = await asyncio.open_unix_connection(SOCKET, limit=LIMIT)
    try:
        writer.write(line(msg))
        await writer.drain()
        raw = await reader.readline()
        if not raw:
            raise ValueError("Tide closed before answering")
        result = json.loads(raw)
        if "error" in result:
            raise ValueError(result["error"])
        return result
    finally:
        writer.close()
        await writer.wait_closed()


def mcp_result(payload):
    return {"content": [{"type": "text", "text": payload}]}


def answer_text(result):
    if result["type"] in ("skipped", "choice_and_text"):
        return json.dumps(result, ensure_ascii=False)
    return result["answer"]


async def mcp():
    reader = asyncio.StreamReader(limit=LIMIT)
    await asyncio.get_running_loop().connect_read_pipe(lambda: asyncio.StreamReaderProtocol(reader), sys.stdin)
    tasks = {}
    async def handle(msg):
        ident, method, params = msg["id"], msg["method"], msg.get("params", {})
        envelope = {"jsonrpc": "2.0", "id": ident}
        try:
            if method == "initialize":
                result = {"protocolVersion": params.get("protocolVersion", "2024-11-05"),
                          "capabilities": {"tools": {}}, "serverInfo": {"name": "tide-island", "version": "1"}}
            elif method == "ping":
                result = {}
            elif method == "tools/list":
                result = {"tools": [{"name": "ask_user", "description": "Ask the desktop user a question in Tide Island. Wait for their selected choice or free-text reply.",
                          "inputSchema": {"type": "object", "required": ["question"], "properties": {
                              "question": {"type": "string"}, "choices": {"type": "array", "items": {"type": "string"}}}}}]}
            elif method == "tools/call" and params.get("name") == "ask_user":
                args = params["arguments"]
                answer = await request({
                    "op": "ask", "app": os.environ.get("TIDE_SOURCE_APP", "AI"),
                    "terminal": os.environ.get("HC_TERMINAL_ID"), "desktop": os.environ.get("TIDE_SOURCE_DESKTOP", ""),
                    "title": "Needs you", "body": args["question"], "choices": args.get("choices", []),
                })
                result = mcp_result(answer_text(answer))
            else:
                envelope["error"] = {"code": -32601, "message": "Unknown method"}
            if "error" not in envelope:
                envelope["result"] = result
        except (OSError, ValueError, KeyError) as exc:
            envelope["result"] = {**mcp_result(str(exc)), "isError": True}
        sys.stdout.buffer.write(line(envelope))
        sys.stdout.flush()
    async for raw in reader:
        msg = json.loads(raw)
        if msg.get("method") == "notifications/cancelled":
            t = tasks.get(msg["params"]["requestId"])
            if t:
                t.cancel()
        elif "id" in msg:
            t = asyncio.create_task(handle(msg))
            tasks[msg["id"]] = t
            t.add_done_callback(lambda _, i=msg["id"]: tasks.pop(i, None))
    for t in tasks.values():
        t.cancel()


def agent_event(event, provider, app, desktop):
    """Keep hook inputs local. Only lifecycle metadata goes to the shell."""
    if not isinstance(event, dict):
        return None
    name = event.get("hook_event_name") or event.get("hookEventName")
    session = event.get("session_id") or event.get("conversationId")
    if not isinstance(session, str) or not session or not isinstance(name, str):
        return None
    if event.get("rootConversationId") and event["rootConversationId"] != session:
        # An Antigravity subagent cannot finish the parent conversation.
        return None
    if event.get("agent_id") and provider == "claude":
        return None
    call = event.get("toolCall")
    tool = event.get("tool_name") or (call.get("name") if isinstance(call, dict) else None)
    if not isinstance(tool, str) or not re.fullmatch(r"[\w.:-]{1,120}", tool):
        tool = ""
    # Keep the existing Codex key across a running-shell upgrade.
    key = "ai:" + ("" if provider == "codex" else provider + ":") + session
    job = {"id": key, "app": app, "desktop": desktop, "terminal": os.environ.get("HC_TERMINAL_ID")}
    if name in ("BeforeAgent", "UserPromptSubmit", "PreInvocation", "PreToolUse", "PostToolUse",
                "PostToolUseFailure", "BeforeTool", "AfterTool"):
        return dict(job, op="working", title="Working", body=tool, newTurn=name in ("BeforeAgent", "UserPromptSubmit"))
    # PermissionRequest can fire for auto-approved operations. Only actual
    # native notifications signal that the user should return to the client.
    if name == "Notification" and event.get("notification_type") in (
        "permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input", "ToolPermission"
    ):
        return dict(job, op="attention", title="Needs you")
    if name in ("Interrupt", "SessionEnd") or event.get("terminationReason") == "USER_CANCELED":
        return dict(job, op="remove", sessionEnd=name == "SessionEnd")
    if name in ("Stop", "StopFailure", "AfterAgent"):
        failed = name == "StopFailure" or event.get("terminationReason") in (
            "ERROR", "MAX_INVOCATIONS", "MAX_FORCED_INVOCATIONS", "MAX_TOKEN_BUDGET_EXCEEDED"
        )
        if not failed and event.get("fullyIdle") is False:
            return dict(job, op="working", title="Working")
        return dict(job, op="done", title="Failed" if failed else "Completed", failed=failed)
    return None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("op", choices=["serve", "mcp", "hook", "ask", "working", "progress", "done", "remove", "attention"])
    parser.add_argument("--id")
    parser.add_argument("--title", default="Needs you")
    parser.add_argument("--body", default="")
    parser.add_argument("--app", default=os.environ.get("TIDE_SOURCE_APP"))
    parser.add_argument("--desktop", default=os.environ.get("TIDE_SOURCE_DESKTOP", ""))
    parser.add_argument("--category", choices=("transfer", "files", "build"))
    parser.add_argument("--window")
    parser.add_argument("--choice", action="append", dest="choices", default=[])
    parser.add_argument("--value", type=float)
    parser.add_argument("--failed", action="store_true")
    parser.add_argument("--provider", default="codex")
    args = vars(parser.parse_args())
    op = args["op"]
    if op == "serve":
        asyncio.run(Broker().serve())
    elif op == "mcp":
        asyncio.run(mcp())
    elif op == "hook":
        # Hooks never make tool/permission decisions, even when the desktop is offline.
        with contextlib.suppress(OSError, ValueError, TimeoutError, RecursionError):
            payload = agent_event(json.load(sys.stdin), args["provider"], args["app"], args["desktop"])
            if payload:
                asyncio.run(send_hook(payload))
        if args["provider"] != "codex":
            print("{}")
    else:
        result = asyncio.run(request(args))
        if op == "ask":
            print(answer_text(result))


async def send_hook(payload):
    await asyncio.wait_for(request(payload), 1)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError) as exc:
        sys.exit(str(exc))
