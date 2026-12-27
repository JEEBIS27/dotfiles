"""Device transition tests. The D-Bus fixture has its own private socket."""
import asyncio
import getpass
import os
import shutil
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import AsyncMock, patch

from gi.repository import Gio, GLib

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "packages/desktop"))
import tide_device_bus as dbus
from tide_device_graph import CaptureGraph, watch_capture
from tide_devices import DeviceBridge


class Broker:
    def __init__(self):
        self.rows = []
        self.transitions = []

    def put(self, key, kind, title, body, source, **extra):
        self.transitions.append(key)
        self.rows.append(dict(key=key, kind=kind, title=title, body=body, source=source, **extra))

    def set_sharing(self, value):
        self.transitions.append(("private", value))

    def expire(self, key):
        self.transitions.append(("expired", key))


def node(oid, media, **props):
    return {"id": oid, "type": "PipeWire:Interface:Node",
            "info": {"state": "running", "props": {"media.class": media, **props}}}


def link(oid, src, dst):
    return {"id": oid, "type": "PipeWire:Interface:Link",
            "info": {"state": "active", "input-node-id": dst, "output-node-id": src}}


class Devices(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.broker = Broker()
        self.bridge = DeviceBridge(self.broker)
        self.rows = self.broker.rows

    def test_active_links_and_redaction(self):
        graph = CaptureGraph()
        # A monitor, a disconnected webcam and playback aren't captures.
        self.assertFalse(graph.update([
            node(1, "Audio/Source", **{"device.class": "monitor"}),
            node(2, "Stream/Input/Audio"), link(3, 1, 2),
            node(4, "Video/Source", **{"device.api": "v4l2"}),
            node(5, "Stream/Input/Video"),
            node(6, "Audio/Source"), node(7, "Audio/Filter"), link(8, 6, 7), link(9, 7, 6),
            node(10, "Stream/Output/Video", **{"media.name": "niri-screen-cast-src",
                                               "application.name": "secret"})]))
        active = graph.update([link(11, 7, 2), link(12, 4, 5), link(13, 10, 5)])
        self.assertEqual(active, {"microphone", "camera", "screen"})
        self.bridge.capture(active)
        self.bridge.capture(active)
        self.assertEqual(self.broker.transitions, [("private", True), "device:privacy"])
        self.assertTrue(all(self.rows[0][k] for k in ("persistent", "chip", "transient", "suppress")))
        self.assertNotIn("secret", repr(graph.nodes) + repr(self.rows))
        self.bridge.capture(graph.update([{"id": 13, "info": {"state": "paused"}}]))
        self.assertEqual(self.broker.transitions[-2], ("private", False))
        self.assertNotIn("共有", self.rows[-1]["title"])
        self.bridge.capture(graph.update([{"id": 4, "info": None}, {"id": 6, "info": {"state": "idle"}}]))
        self.assertEqual(self.broker.transitions[-1], ("expired", "device:privacy"))

    @unittest.skipUnless(all(shutil.which(name) for name in ("pipewire", "pw-dump", "pw-cli", "pw-link")),
                         "requires PipeWire utilities")
    async def test_isolated_pipewire(self):
        # No session manager or physical hardware. Only connect the ports of
        # two named null adapters on our private PipeWire socket.
        with tempfile.TemporaryDirectory() as runtime, patch.dict(os.environ, {
            "HOME": runtime, "XDG_RUNTIME_DIR": runtime, "PIPEWIRE_RUNTIME_DIR": runtime,
            "XDG_CONFIG_HOME": runtime, "PIPEWIRE_REMOTE": "pipewire-0",
            "DBUS_SESSION_BUS_ADDRESS": "unix:path=" + runtime + "/no-bus",
            "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=" + runtime + "/no-bus",
        }):
            daemon = await asyncio.create_subprocess_exec(
                "pipewire", stdout=asyncio.subprocess.DEVNULL, stderr=asyncio.subprocess.DEVNULL)
            monitor = None
            samples = []

            async def command(*args):
                process = await asyncio.create_subprocess_exec(*args, stdout=asyncio.subprocess.PIPE)
                try:
                    stdout, _ = await asyncio.wait_for(process.communicate(), 4)
                    self.assertEqual(process.returncode, 0)
                    return stdout.decode().splitlines()
                finally:
                    if process.returncode is None:
                        process.kill()
                        await process.wait()

            async def wait_for(condition):
                async with asyncio.timeout(5):
                    while not condition():
                        await asyncio.sleep(.03)

            def changed(sensors):
                if not samples or samples[-1] != sensors:
                    samples.append(sensors)

            try:
                await wait_for(lambda: (Path(runtime) / "pipewire-0").is_socket())
                monitor = asyncio.create_task(watch_capture(changed))
                await wait_for(lambda: samples)
                for name, media, output in (("test-source", "Audio/Source", "true"),
                                            ("test-client", "Stream/Input/Audio", "false")):
                    await command("pw-cli", "create-node", "adapter",
                                  "{ factory.name=support.null-audio-sink object.linger=true "
                                  f"node.name={name} media.class={media} audio.position=[ FL FR ] "
                                  f"adapter.auto-port-config={{ mode=dsp monitor={output} "
                                  "position=preserve } }")
                src = next(port for port in await command("pw-link", "-o") if port.startswith("test-source:"))
                dst = next(port for port in await command("pw-link", "-i") if port.startswith("test-client:"))
                await command("pw-link", src, dst)
                await wait_for(lambda: {"microphone"} in samples)
                await command("pw-link", "-d", src, dst)
                await wait_for(lambda: not samples[-1])
                self.assertEqual(samples, [set(), {"microphone"}, set()])
            finally:
                if monitor:
                    monitor.cancel()
                    await asyncio.gather(monitor, return_exceptions=True)
                if daemon.returncode is None:
                    daemon.terminate()
                await daemon.wait()

    async def test_network(self):
        for event in ((False, 0), (True, 0), (True, 2), (True, 2)):
            self.bridge.update("network", event)
        self.assertEqual(len(self.rows), 2)
        self.assertTrue(self.rows[-1]["persistent"])
        self.bridge.system = object()
        with patch.object(dbus, "call", AsyncMock()) as request:
            await self.bridge.action("device:network", "recheck")
            self.assertEqual(request.await_args.args[4], "CheckConnectivity")
        self.assertTrue(self.bridge.events["network"].is_set())
        for event in ((True, 4), (True, 3), (False, 0)):
            self.bridge.update("network", event)
        self.assertEqual(self.rows[2]["kind"], "done")
        self.assertIn("制限", self.rows[3]["title"])
        self.assertIn("切断", self.rows[4]["title"])

    async def test_primary_route(self):
        props = {"ActiveConnections": ["/wireless"], "Type": "802-11-wireless", "State": 2,
                 "PrimaryConnectionType": "802-3-ethernet", "Connectivity": 2}
        with patch.object(dbus, "get", AsyncMock(side_effect=lambda *args: props[args[-1]])):
            self.assertEqual(await dbus.network(None), (True, 0))
            props["PrimaryConnectionType"] = props["Type"]
            self.assertEqual(await dbus.network(None), (True, 2))

    def test_battery(self):
        level = dict(State=2, Percentage=65, TimeToFull=0, TimeToEmpty=7200, EnergyRate=6)
        for watts in (6, 12):
            self.bridge.update("battery", level | {"EnergyRate": watts})
        self.assertFalse(self.rows)
        self.bridge.update("battery", level | {"EnergyRate": 12})
        self.assertIn("消費電力", self.rows[-1]["title"])
        for percent in (20, 19, 10, 9):
            self.bridge.update("battery", level | {"Percentage": percent})
        self.assertEqual(len(self.rows), 3)
        self.assertEqual(self.rows[-1]["urgency"], 2)
        self.assertIn("残り約2時間", self.rows[-1]["body"])
        for eta in (0, 5400):
            self.bridge.update("battery", level | {"State": 1, "TimeToFull": eta})
        self.assertIn("満充電まで約1時間30分", self.rows[-1]["body"])
        self.bridge.update("battery", level | {"State": 4})
        self.assertIn("満充電", self.rows[-1]["title"])
        self.bridge.update("battery", None)
        self.assertEqual(self.bridge.baseline, 0)

    def test_bt_battery_channels(self):
        objects = {"/secret": {"org.bluez.Device1": {"Connected": True, "Icon": "audio-headphones"}}}
        for label, value in (("left", 20), ("right", 80), ("case", 51)):
            objects["/secret/" + label] = {"org.bluez.Battery1": {"Source": label, "Percentage": value}}
        self.bridge.update("bluetooth", {})
        for value in (20, 19, 15, 14):
            objects["/secret/left"]["org.bluez.Battery1"]["Percentage"] = value
            self.bridge.update("bluetooth", dbus.bluetooth_state(objects))
        self.assertEqual(len(self.rows), 2)
        self.assertIn("左 15% · 右 80% · ケース 51%", self.rows[-1]["body"])
        self.bridge.update("bluetooth", {})
        self.assertIn("切断", self.rows[-1]["title"])
        self.assertNotIn("secret", repr(self.rows))

    async def test_usb_actions(self):
        base = dbus.DISKS
        drive = {base + ".Drive": dict(ConnectionBus="usb", MediaAvailable=True,
                                      TimeDetected=12, CanPowerOff=True)}
        mounts = []
        block = {base + ".Block": {"Drive": "/secret"}, base + ".Filesystem": {"MountPoints": mounts}}
        objects = {"/secret": drive, "/secret/block": block}
        token = ("/secret", 12)
        previous = dbus.usb_state(objects)
        self.bridge.update("usb", {})
        self.bridge.update("usb", previous)
        self.assertEqual(self.rows[-1]["actions"][0][0], "poweroff")
        mounts.append(f"/run/media/{getpass.getuser()}/secret\0".encode())
        current = dbus.usb_state(objects)
        self.bridge.update("usb", current)
        self.assertEqual(self.rows[-1]["actions"][0][0], "unmount")
        with patch.object(dbus, "usb", AsyncMock(return_value=current)), \
                patch.object(dbus, "call", AsyncMock()) as request:
            self.assertFalse(await dbus.drive_action(None, token, previous[token], "poweroff"))
            self.assertFalse(await dbus.drive_action(None, ("/secret", 8), current[token], "unmount"))
            request.assert_not_called()
            self.assertTrue(await dbus.drive_action(None, token, current[token], "unmount"))
            self.assertEqual(request.await_args.args[4], "Unmount")
            self.assertEqual(request.await_args.args[5].unpack(), ({"auth.no_user_interaction": True},))
        with patch.object(dbus, "usb", AsyncMock(return_value=previous)), \
                patch.object(dbus, "call", AsyncMock()) as request:
            self.assertTrue(await dbus.drive_action(None, token, previous[token], "poweroff"))
            self.assertEqual(request.await_args.args[4], "PowerOff")
        for path in (b"/etc", b"/run/media/other/secret"):
            mounts[:] = [path]
            self.assertFalse(dbus.usb_state(objects)[token].unmount)
        mounts.clear()
        block[base + ".Encrypted"] = {}
        self.assertFalse(dbus.usb_state(objects)[token].power_off)
        self.bridge.update("usb", {})
        self.assertFalse(self.bridge.drives)
        self.assertNotIn("secret", repr(self.rows))

    async def test_private_bus(self):
        # Private daemon and connections, no changes to the desktop session.
        with tempfile.TemporaryDirectory() as directory:
            address = "unix:path=" + directory + "/private"
            daemon = subprocess.Popen(["dbus-daemon", "--session", "--nofork", "--print-address=1",
                                       "--address=" + address], stdout=subprocess.PIPE)
            self.addCleanup(daemon.stdout.close)
            self.addCleanup(daemon.wait, 3)
            self.addCleanup(daemon.terminate)
            self.assertTrue(daemon.stdout.readline().decode().startswith(address))
            flags = Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION

            def connect():
                conn = Gio.DBusConnection.new_for_address_sync(address, flags, None, None)
                self.addCleanup(conn.close_sync, None)
                return conn

            server = connect()
            self.bridge.system = connect()
            method = "keyboard-jp"
            connected = False

            def reply(bus, sender, path, interface, member, args, invocation):
                if member == "CurrentInputMethod":
                    value = GLib.Variant("(s)", (method,))
                else:
                    device = {"org.bluez.Device1": {"Connected": GLib.Variant("b", connected)}}
                    value = GLib.Variant("(a{oa{sa{sv}}})", ({"/device": device},))
                invocation.return_value(value)

            for name, path, iface, member, signature in (
                    (dbus.FCITX, "/controller", dbus.CTRL, "CurrentInputMethod", "s"),
                    (dbus.BLUEZ, "/", dbus.OBJECTS, "GetManagedObjects", "a{oa{sa{sv}}}")):
                server.call_sync(dbus.BUS, "/org/freedesktop/DBus", dbus.BUS, "RequestName",
                                 GLib.Variant("(su)", (name, 4)), None, Gio.DBusCallFlags.NONE, 1000, None)
                xml = (f'<node><interface name="{iface}"><method name="{member}">'
                       f'<arg type="{signature}" direction="out"/></method></interface></node>')
                server.register_object(path, Gio.DBusNodeInfo.new_for_xml(xml).interfaces[0], reply)

            async def pump():
                context = GLib.MainContext.default()
                while True:
                    while context.pending():
                        context.iteration(False)
                    await asyncio.sleep(.01)

            async def wait_for(condition):
                async with asyncio.timeout(4):
                    while not condition():
                        await asyncio.sleep(.02)

            tasks = [asyncio.create_task(pump()), asyncio.create_task(self.bridge.watch("bluetooth"))]
            try:
                await wait_for(lambda: "bluetooth" in self.bridge.previous)
                for method in ("keyboard-jp", "mejiroime", "keyboard-us"):
                    self.bridge.update("ime", await dbus.ime(self.bridge.system))
                self.assertEqual([r["title"] for r in self.rows], ["あ", "A"])
                self.assertTrue(all(r["transient"] for r in self.rows))
                connected = True
                props = {"Connected": GLib.Variant("b", True)}
                server.emit_signal(None, "/device", dbus.PROPS, "PropertiesChanged",
                                   GLib.Variant("(sa{sv}as)", ("org.bluez.Device1", props, [])))
                await wait_for(lambda: len(self.rows) == 3)
                self.assertEqual(self.rows[-1]["category"], "bluetooth")
            finally:
                for task in tasks:
                    task.cancel()
                await asyncio.gather(*tasks, return_exceptions=True)


if __name__ == "__main__":
    unittest.main()
