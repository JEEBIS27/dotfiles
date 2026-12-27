"""Tide's device feeds. Only status transitions leave this module."""
import asyncio
import itertools
import time

from gi.repository import Gio

import tide_device_bus as dbus
from tide_device_graph import watch_capture


SOURCES = {"ime": "Mejiro", "privacy": "プライバシー", "battery": "バッテリー",
           "network": "Wi-Fi", "bluetooth": "Bluetooth", "usb": "USB"}
ICONS = {"ime": "input-keyboard", "privacy": "microphone-sensitivity-high",
         "battery": "battery", "network": "network-wireless", "bluetooth": "bluetooth",
         "usb": "drive-removable-media"}


def duration(seconds):
    hours, mins = divmod(max(1, round(seconds / 60)), 60)
    return (f"{hours}時間" if hours else "") + (f"{mins}分" if mins else "")


class DeviceBridge:
    def __init__(self, broker):
        self.broker = broker
        self.previous = {}
        self.events = {key: asyncio.Event() for key in dbus.SERVICES}
        self.system = None
        self.drives = {}
        self.serial = itertools.count()
        self.ids = {"usb": {}, "bluetooth": {}}
        self.busy = set()
        self.last_warning = float("-inf")
        self.baseline = 0
        self.spike = False
        self.sensors = frozenset()

    def publish(self, category, title, body="", *, key=None, kind="notification", **extra):
        self.broker.put(key or "device:" + category, kind, title, body, {"app": SOURCES[category]},
                        category=category, icon=ICONS[category], **extra)

    def capture(self, sensors):
        if sensors == self.sensors:
            return
        self.sensors = sensors
        # Redact *before* a new privacy chip causes the next snapshot.
        self.broker.set_sharing("screen" in sensors)
        if not sensors:
            self.broker.expire("device:privacy")
            return
        kinds = {"microphone": "マイク", "camera": "カメラ", "screen": "画面共有"}
        labels = [label for key, label in kinds.items() if key in sensors]
        self.publish("privacy", "・".join(labels) + " 使用中", chip=True, persistent=True,
                     transient=True, suppress=True)

    def update_ime(self, old, current):
        if old is None or not current:
            return
        text = "あ" if current == "mejiroime" else "A" if current.startswith("keyboard-") else ""
        if text:
            self.publish("ime", text, lifetime=1050, transient=True, suppress=True)

    def update_network(self, old, current):
        connected, level = current
        prior = old[1] if old else 0
        if connected and level == 2:
            self.publish("network", "Wi-Fi のログインが必要です", "接続先で認証を済ませてください。",
                         actions=[("recheck", "接続を再確認")], persistent=True)
        elif not old:
            return
        elif not connected:
            self.publish("network", "Wi-Fi が切断されました")
        elif level in (1, 3):
            self.publish("network", "Wi-Fi の接続が制限されています")
        elif level == 4 and prior in (1, 2, 3):
            self.publish("network", "インターネット接続が復旧しました", kind="done")
        elif not old[0]:
            self.publish("network", "Wi-Fi に接続しました")
        elif prior == 2:
            self.broker.forget("device:network")
            self.broker.snapshot()

    def update_battery(self, old, current):
        if not current:
            self.baseline = 0
            self.spike = False
            return
        state = current["State"]
        charge = round(current["Percentage"])
        rate = abs(current["EnergyRate"])
        title = ""
        hint = f"{charge}%"
        if state == 2 and rate > 0:
            # Smooth the baseline. A single short sample isn't a sustained rise.
            high = self.baseline and rate >= max(12, self.baseline * 2)
            if high and self.spike and time.monotonic() - self.last_warning >= 300:
                title = "消費電力が上がりました"
                self.last_warning = time.monotonic()
            # Keep the old baseline for the confirmation sample. Otherwise an
            # exact doubling raises its own threshold before it is confirmed.
            if not high or self.spike:
                self.baseline = rate if high or not self.baseline else self.baseline * .85 + rate * .15
            self.spike = bool(high and not self.spike)
            hint += f" · {rate:.1f} W"
        else:
            self.spike = False
            self.baseline = 0
        previous = old.get("State") if old else 0
        if state == 1 and current["TimeToFull"] > 0:
            hint += " · 満充電まで約" + duration(current["TimeToFull"])
        elif state == 2 and current["TimeToEmpty"] > 0:
            hint += " · 残り約" + duration(current["TimeToEmpty"])
        if state in (2, 3) and charge <= 20 and (previous not in (2, 3) or
                any(charge <= threshold < round(old["Percentage"]) for threshold in (10, 20))):
            title = "バッテリー残量が少なくなりました"
        elif old and state != previous:
            title = {1: "充電を開始しました", 2: "バッテリー駆動", 4: "満充電になりました"}.get(state, "")
        elif old and state == 1 and old["TimeToFull"] <= 0 < current["TimeToFull"]:
            title = "充電中"
        if title:
            self.publish("battery", title, hint, urgency=2 if charge <= 10 and state in (2, 3) else 1)

    def changed(self, category, old, current):
        """Only ephemeral opaque numbers identify peripherals in Tide."""
        ids = self.ids[category]
        for token in set(old or {}) - current.keys():
            yield ids.pop(token), token, None
        for token, info in current.items():
            if token not in ids:
                ids[token] = f"device:{category}:{next(self.serial)}"
            if old is not None and old.get(token) != info:
                yield ids[token], token, info

    def update_bluetooth(self, old, current):
        for key, token, info in self.changed("bluetooth", old, current):
            if not info:
                self.publish("bluetooth", old[token][0] + " を切断しました", key=key)
                continue
            name, levels = info
            previous = old.get(token, ("", {}))[1]
            low = any(level <= 15 < previous.get(label, 100) for label, level in levels.items())
            if token in old and not low and not levels.keys() - previous.keys():
                continue
            body = " · ".join(f"{label} {levels[label]}%" for label in ("左", "右", "ケース", "残量")
                              if label in levels)
            title = name + (" の残量が少なくなりました" if low else " を接続しました" if token not in old else " の残量")
            self.publish("bluetooth", title, body, key=key)

    def update_usb(self, old, current):
        for key, token, drive in self.changed("usb", old, current):
            if not drive:
                self.drives.pop(key, None)
                self.publish("usb", "USB ドライブが取り外されました", key=key)
                continue
            actions = []
            title = "USB ドライブを接続しました"
            if drive.mounted:
                title = "USB ドライブをマウントしました"
            elif token in old:
                title = "USB ドライブのマウントを解除しました"
            if token[1] and drive.unmount:
                actions = [("unmount", "マウント解除")]
            elif token[1] and drive.power_off:
                actions = [("poweroff", "安全に取り外す")]
            self.drives[key] = token, drive
            self.publish("usb", title, key=key, actions=actions)

    def update(self, category, current):
        if (category in self.previous and self.previous[category] == current
                and not (category == "battery" and self.spike)):
            return
        getattr(self, "update_" + category)(self.previous.get(category), current)
        self.previous[category] = current

    async def action(self, key, value):
        if not self.system or key in self.busy:
            return
        self.busy.add(key)
        try:
            if key == "device:network" and value == "recheck":
                await dbus.call(self.system, dbus.NM, dbus.NM_ROOT, dbus.NM, "CheckConnectivity", timeout=20000)
                self.events["network"].set()
            elif key in self.drives and value in ("unmount", "poweroff"):
                if not await dbus.drive_action(self.system, *self.drives[key], value):
                    self.events["usb"].set()
                    raise ValueError
                self.events["usb"].set()
        except dbus.ERRORS:
            if key == "device:network":
                raise ValueError("ネットワークの接続状態を確認できませんでした") from None
            raise ValueError("ドライブを変更できません。使用中のファイルや接続を確認してください。") from None
        finally:
            self.busy.discard(key)

    async def input_method(self):
        # Fcitx 5's controller has no active-method change signal. Query only
        # the current identifier on a persistent connection, never key events.
        while True:
            try:
                bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
                bus.set_exit_on_close(False)
                while not bus.is_closed():
                    result = await dbus.ime(bus)
                    if result:
                        self.update("ime", result)
                    await asyncio.sleep(.36)
            except dbus.ERRORS:
                self.previous.pop("ime", None)
            await asyncio.sleep(8)

    async def watch(self, category):
        service, read = dbus.SERVICES[category]
        event = self.events[category]
        handles = dbus.subscribe(self.system, service, event)
        try:
            while not self.system.is_closed():
                event.clear()
                try:
                    self.update(category, await read(self.system))
                    delay = 90
                except dbus.ERRORS:
                    delay = 15
                try:
                    await asyncio.wait_for(event.wait(), delay)
                    await asyncio.sleep(.23)  # Coalesce related object/property changes.
                except TimeoutError:
                    pass
        finally:
            for handle in handles:
                self.system.signal_unsubscribe(handle)

    async def system_devices(self):
        while True:
            try:
                self.system = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
                self.system.set_exit_on_close(False)
                async with asyncio.TaskGroup() as tasks:
                    for category in dbus.SERVICES:
                        tasks.create_task(self.watch(category))
            except dbus.ERRORS:
                pass
            self.system = None
            await asyncio.sleep(10)

    async def run(self):
        async with asyncio.TaskGroup() as tasks:
            tasks.create_task(self.system_devices())
            tasks.create_task(self.input_method())
            tasks.create_task(watch_capture(self.capture))
