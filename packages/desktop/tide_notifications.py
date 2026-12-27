"""Freedesktop delivery, per-application preferences and portable fallbacks."""

import asyncio
import contextlib
import json
import os
import re
import tempfile
from pathlib import Path

from tide_origin import run

BUS = "org.freedesktop.Notifications"
PATH = "/org/freedesktop/Notifications"
MODES = ("priority", "standard", "quiet", "silent", "off")
SOUNDS = ("none", "message", "bell", "complete")
CATEGORIES = {
    "call": "call",
    "im": "message",
    "email": "email",
    "transfer": "transfer",
    "device": "device",
    "network": "network",
    "presence": "presence",
    "calendar": "calendar",
    "alarm": "alarm",
    "battery": "battery",
}
ICON = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,179}\Z")


class Preferences:
    def __init__(self):
        base = Path(os.getenv("XDG_CONFIG_HOME", Path.home() / ".config"))
        self.path = base / "tide-island" / "notifications.json"
        self.apps = {}
        self.games = {"steam", "gamescope", "lutris", "com.valvesoftware.steam"}
        self.repos = ["JEEBIS27/dotfiles"]
        self.load()

    def load(self):
        if not self.path.exists():
            return
        try:
            data = json.loads(self.path.read_text())
            apps = data.get("apps", {})
            if not isinstance(apps, dict):
                raise TypeError()
            self.apps = {
                key: {
                    "mode": v.get("mode", "standard"),
                    "sound": v.get("sound", "none"),
                }
                for key, v in apps.items()
                if isinstance(v, dict)
                and v.get("mode", "standard") in MODES
                and v.get("sound", "none") in SOUNDS
            }
            for game in data.get("games", []):
                if isinstance(game, str):
                    self.games.add(game.lower())
            repos = data.get("github", self.repos)
            if isinstance(repos, list):
                self.repos = [
                    repo
                    for repo in repos
                    if isinstance(repo, str)
                    and re.fullmatch(r"[\w-]+/[A-Za-z0-9_.-]+", repo)
                    and not repo.endswith("/..")
                ][:8]
        except (AttributeError, ValueError, OSError, TypeError):
            # Preserve malformed or manually managed files, including unknown keys.
            return

    def update(self, app, mode, sound):
        if (
            not isinstance(app, str)
            or not 0 < len(app) <= 244
            or mode not in MODES
            or sound not in SOUNDS
        ):
            raise ValueError("通知の設定を確認してください")
        if self.path.is_symlink():
            raise ValueError("通知設定は外部で管理されています")
        self.path.parent.mkdir(mode=0o700, exist_ok=True, parents=True)
        data = json.loads(self.path.read_text()) if self.path.exists() else {}
        if not isinstance(data, dict) or not isinstance(data.get("apps", {}), dict):
            raise TypeError("通知設定の形式を確認してください")
        data.setdefault("apps", {})[app] = {"mode": mode, "sound": sound}
        with tempfile.NamedTemporaryFile(
            "w", dir=self.path.parent, delete=False
        ) as tmp:
            json.dump(data, tmp, ensure_ascii=False, indent=2)
            tmp.write("\n")
        os.replace(tmp.name, self.path)
        self.load()


def classify(hints, app, icon, value):
    actual = str(hints.get("category", ""))[:96]
    category = CATEGORIES.get(actual.split(".")[0])
    if not category:
        category = "transfer" if value is not None else "notification"
    urgency = hints.get("urgency", 1)
    thread = (
        hints.get("x-kde-thread-id")
        or hints.get("x-gnome-thread-id")
        or hints.get("x-tide-thread")
    )
    return {
        "category": category,
        "urgency": urgency if urgency in (0, 1, 2) else 1,
        "group": str(thread or "")[:120],
        "icon": icon if ICON.fullmatch(icon) else "",
        "transient": bool(hints.get("transient")),
        "suppress": bool(hints.get("suppress-sound")),
        "failed": actual.endswith(".error"),
        "complete": actual.endswith(".complete"),
    }


class Endpoint:
    """The shell owns only an unclaimed name. Other desktops keep their daemon."""

    def __init__(self, broker):
        self.broker = broker
        self.next_id = 0
        self.owners = {}
        self.deadlines = {}
        self.bus = None
        self.owned = False

    def start(self):
        from gi.repository import Gio, GLib

        self.variant = GLib.Variant
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        self.bus.set_exit_on_close(False)
        info = Gio.DBusNodeInfo.new_for_xml(XML)
        self.info = info
        self.object = self.bus.register_object(
            PATH, info.interfaces[0], self.handle, None, None
        )
        reply = self.bus.call_sync(
            "org.freedesktop.DBus",
            "/org/freedesktop/DBus",
            "org.freedesktop.DBus",
            "RequestName",
            GLib.Variant("(su)", (BUS, 4)),
            GLib.VariantType.new("(u)"),
            Gio.DBusCallFlags.NONE,
            2500,
            None,
        )
        self.owned = reply.unpack()[0] == 1
        if not self.owned:
            self.bus.unregister_object(self.object)
        return self.owned

    def handle(self, conn, sender, path, interface, method, params, invocation):
        try:
            if method == "GetCapabilities":
                reply = self.variant(
                    "(as)", (["actions", "body", "persistence", "inline-reply"],)
                )
            elif method == "GetServerInformation":
                reply = self.variant("(ssss)", ("Tide Island", "Jeebis", "1", "1.3"))
            elif method == "CloseNotification":
                (ident,) = params.unpack()
                if self.owners.get(ident) == sender:
                    self.close(ident, 3)
                reply = None
            elif method == "Notify":
                # Do not expand arbitrary image-data blobs into Python objects.
                values = [params.get_child_value(i) for i in range(8)]
                data = [v.unpack() if i != 6 else {} for i, v in enumerate(values)]
                for name in (
                    "category",
                    "desktop-entry",
                    "urgency",
                    "suppress-sound",
                    "transient",
                    "resident",
                    "value",
                    "progress",
                    "x-kde-thread-id",
                    "x-gnome-thread-id",
                    "x-tide-thread",
                ):
                    v = values[6].lookup_value(name, None)
                    if (
                        v is not None
                        and v.get_size() < 1024
                        and v.get_type_string() in ("s", "b", "d", "u", "y", "i", "n")
                    ):
                        data[6][name] = v.unpack()
                ident = data[1]
                if not ident or self.owners.get(ident) != sender:
                    self.next_id = self.next_id % 0xFFFFFFFF + 1
                    ident = self.next_id
                if ident in self.deadlines:
                    self.deadlines.pop(ident).cancel()
                self.owners[ident] = sender
                row = self.broker.accept_notification(ident, data, sender)
                # An application lifetime is independent from the island's brief presentation.
                delay = data[-1]
                if row.get("mode") == "off":
                    delay = 1
                elif delay < 0 and row.get("kind") == "progress":
                    # A producer that disappears mid-transfer cannot leave a gauge forever.
                    delay = 120_000
                if delay > 0:
                    self.deadlines[ident] = asyncio.get_running_loop().call_later(
                        delay / 1000, self.close, ident, 1
                    )
                while len(self.owners) > 128:
                    self.close(next(iter(self.owners)), 1)
                reply = self.variant("(u)", (ident,))
            else:
                raise ValueError()
            invocation.return_value(reply)
        except (
            ValueError,
            TypeError,
            KeyError,
            IndexError,
            OverflowError,
            RuntimeError,
        ):
            invocation.return_dbus_error(
                "org.freedesktop.DBus.Error.InvalidArgs", "Invalid notification"
            )

    def signal(self, ident, member, sig, value):
        owner = self.owners.get(ident)
        if not owner:
            raise ValueError("通知の有効期限が切れました")
        self.bus.emit_signal(
            owner, PATH, BUS, member, self.variant(sig, (ident, value))
        )

    def close(self, ident, reason):
        if ident not in self.owners:
            return
        if ident in self.deadlines:
            self.deadlines.pop(ident).cancel()
        self.signal(ident, "NotificationClosed", "(uu)", reason)
        self.owners.pop(ident, None)
        self.broker.close_notification(ident, reason)

    def invoke(self, row, action, text=None):
        ident = row["native"]
        if action not in dict(row["actions"]):
            raise ValueError("操作が無効になりました")
        if action == "inline-reply":
            if not isinstance(text, str) or not text.strip() or len(text) > 4096:
                raise ValueError("返信内容を入力してください")
            self.signal(ident, "NotificationReplied", "(us)", text)
        else:
            self.signal(ident, "ActionInvoked", "(us)", action)
        if not row.get("resident"):
            self.close(ident, 2)


XML = """<node><interface name="org.freedesktop.Notifications">
<method name="Notify">
<arg type="s" direction="in"/><arg type="u" direction="in"/><arg type="s" direction="in"/>
<arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="as" direction="in"/>
<arg type="a{sv}" direction="in"/><arg type="i" direction="in"/><arg type="u" direction="out"/>
</method>
<method name="CloseNotification"><arg type="u" direction="in"/></method>
<method name="GetCapabilities"><arg type="as" direction="out"/></method>
<method name="GetServerInformation"><arg type="s" direction="out"/><arg type="s" direction="out"/>
<arg type="s" direction="out"/><arg type="s" direction="out"/></method>
<signal name="ActionInvoked"><arg type="u"/><arg type="s"/></signal>
<signal name="NotificationClosed"><arg type="u"/><arg type="u"/></signal>
<signal name="NotificationReplied"><arg type="u"/><arg type="s"/></signal>
</interface></node>"""


async def pump():
    """Dispatch Gio signals in the asyncio thread; never block the QML control pipe."""
    from gi.repository import GLib

    context = GLib.MainContext.default()
    while True:
        for _ in range(32):
            if not context.pending():
                break
            context.iteration(False)
        await asyncio.sleep(0.04)


async def play(sound):
    if sound not in SOUNDS[1:]:
        return
    path = Path(
        os.getenv(
            "TIDE_SOUND_DIR", "/run/current-system/sw/share/sounds/freedesktop/stereo"
        )
    )
    with contextlib.suppress(OSError, ValueError, TimeoutError):
        await run("pw-play", "--volume=0.42", path / (sound + ".oga"))


async def games(broker):
    if not os.getenv("NIRI_SOCKET") and not os.getenv("HYPRLAND_INSTANCE_SIGNATURE"):
        return
    while True:
        try:
            if os.getenv("NIRI_SOCKET"):
                w = json.loads(await run("niri", "msg", "-j", "focused-window")) or {}
                app = w.get("app_id") or ""
            else:
                w = json.loads(await run("hyprctl", "-j", "activewindow"))
                app = w.get("class") or ""
            quiet = app.lower() in broker.prefs.games or app.lower().startswith(
                "steam_app_"
            )
            if quiet != broker.game:
                broker.game = quiet
                broker.snapshot()
        except (AttributeError, OSError, ValueError, TimeoutError):
            pass
        await asyncio.sleep(3)
