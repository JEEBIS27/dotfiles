"""Read typed desktop state over D-Bus; never subscribe to input or message contents."""
import asyncio
import getpass
import re
from dataclasses import dataclass

from gi.repository import Gio, GLib

FCITX = "org.fcitx.Fcitx5"
CTRL = "org.fcitx.Fcitx.Controller1"
NM = "org.freedesktop.NetworkManager"
NM_ROOT = "/org/freedesktop/NetworkManager"
BLUEZ = "org.bluez"
DISKS = "org.freedesktop.UDisks2"
POWER = "org.freedesktop.UPower"
DISPLAY = "/org/freedesktop/UPower/devices/DisplayDevice"
PROPS = "org.freedesktop.DBus.Properties"
OBJECTS = "org.freedesktop.DBus.ObjectManager"
BUS = "org.freedesktop.DBus"
ERRORS = (GLib.Error, OSError, ValueError, TimeoutError)


async def call(bus, service, path, iface, method, params=None, timeout=2500):
    """Gio dispatches the completion on the broker's default main context."""
    future = asyncio.get_running_loop().create_future()
    cancel = Gio.Cancellable()

    def finish(connection, result):
        if future.done():
            return
        try:
            response = connection.call_finish(result).unpack()
            future.set_result(response[0] if response else None)
        except GLib.Error as exc:
            future.set_exception(exc)

    bus.call(service, path, iface, method, params, None, Gio.DBusCallFlags.NO_AUTO_START,
             timeout, cancel, finish)
    try:
        return await future
    except asyncio.CancelledError:
        cancel.cancel()
        raise


def get(bus, service, path, interface, prop):
    return call(bus, service, path, PROPS, "Get", GLib.Variant("(ss)", (interface, prop)))


async def ime(bus):
    return await call(bus, FCITX, "/controller", CTRL, "CurrentInputMethod")


async def network(bus):
    def manager(prop):
        return get(bus, NM, NM_ROOT, NM, prop)

    for path in await manager("ActiveConnections"):
        iface = NM + ".Connection.Active"
        if await get(bus, NM, path, iface, "Type") != "802-11-wireless":
            continue
        if await get(bus, NM, path, iface, "State") == 2:
            # Connectivity reflects the *default* route. A wired network or
            # a VPN taking precedence must not cause an unrelated Wi-Fi alert.
            if await manager("PrimaryConnectionType") == "802-11-wireless":
                return True, await manager("Connectivity")
            return True, 0
    return False, 0


async def battery(bus):
    props = await call(bus, POWER, DISPLAY, PROPS, "GetAll", GLib.Variant("(s)", (POWER + ".Device",)))
    if props.get("IsPresent") and props.get("Type") in (2, 3):
        return {k: props.get(k, 0) for k in ("State", "Percentage", "TimeToFull", "TimeToEmpty", "EnergyRate")}
    return None


def battery_channel(source):
    # Use role labels supplied by the provider. Never guess a side by order.
    for name, pattern in (("左", r"\bleft\b|左"), ("右", r"\bright\b|右"), ("ケース", r"\bcase\b|ケース")):
        if re.search(pattern, source, re.IGNORECASE):
            return name
    return "残量"


def bluetooth_state(objects):
    devices = {}
    kinds = {"audio-headset": "ヘッドセット", "audio-headphones": "ヘッドホン",
             "audio-card": "オーディオ機器", "input-keyboard": "キーボード",
             "input-mouse": "マウス", "input-gaming": "コントローラー"}
    for path, fields in objects.items():
        device = fields.get(BLUEZ + ".Device1", {})
        if not device.get("Connected"):
            continue
        levels = {}
        for key, props in objects.items():
            if key != path and not key.startswith(path + "/"):
                continue
            info = props.get(BLUEZ + ".Battery1", {})
            value = info.get("Percentage")
            if isinstance(value, int) and 0 <= value <= 100:
                levels[battery_channel(info.get("Source", ""))] = value
        devices[path] = kinds.get(device.get("Icon"), "Bluetooth 機器"), levels
    return devices


async def bluetooth(bus):
    return bluetooth_state(await call(bus, BLUEZ, "/", OBJECTS, "GetManagedObjects"))


@dataclass(frozen=True)
class Drive:
    mounted: bool
    unmount: str = ""
    power_off: bool = False


def usb_state(objects):
    drives = {}
    user = getpass.getuser()
    prefixes = (f"/run/media/{user}/".encode(), f"/media/{user}/".encode())
    for path, fields in objects.items():
        drive = fields.get(DISKS + ".Drive", {})
        if drive.get("ConnectionBus") != "usb" or not drive.get("MediaAvailable", True):
            continue
        mounted, protected, has_blocks = [], False, False
        for key, props in objects.items():
            block = props.get(DISKS + ".Block", {})
            if block.get("Drive") != path:
                continue
            has_blocks = True
            if (block.get("HintSystem") or block.get("HintIgnore") or DISKS + ".Encrypted" in props
                    or props.get(DISKS + ".Swapspace", {}).get("Active")):
                protected = True
            for mount in props.get(DISKS + ".Filesystem", {}).get("MountPoints", []):
                mounted.append(key)
                if not bytes(mount).startswith(prefixes):
                    protected = True
        can_power_off = drive.get("CanPowerOff", False) and not drive.get("SiblingId")
        token = path, drive.get("TimeDetected")
        drives[token] = Drive(bool(mounted), mounted[0] if len(mounted) == 1 and not protected else "",
                              bool(has_blocks and can_power_off and not protected and not mounted))
    return drives


async def usb(bus):
    return usb_state(await call(bus, DISKS, "/org/freedesktop/UDisks2", OBJECTS, "GetManagedObjects"))


async def drive_action(bus, token, prior, value):
    # A replacement device can reuse a path. Verify time of detection and
    # mount state immediately before honoring an explicit user action.
    current = (await usb(bus)).get(token)
    if not token[1] or not current or current != prior:
        return False
    opts = GLib.Variant("(a{sv})", ({"auth.no_user_interaction": GLib.Variant("b", True)},))
    if value == "unmount" and current.unmount:
        await call(bus, DISKS, current.unmount, DISKS + ".Filesystem", "Unmount", opts, 30000)
    elif value == "poweroff" and current.power_off:
        await call(bus, DISKS, token[0], DISKS + ".Drive", "PowerOff", opts, 30000)
    else:
        return False
    return True


SERVICES = {"network": (NM, network), "usb": (DISKS, usb),
            "bluetooth": (BLUEZ, bluetooth), "battery": (POWER, battery)}


def subscribe(bus, service, event):
    def change(connection, sender, path, interface, member, params):
        if interface == PROPS:
            target = params.get_child_value(0).get_string()
            if service == NM:
                if target not in (NM, NM + ".Connection.Active"):
                    return
                if not {"State", "ActiveConnections", "PrimaryConnectionType", "Connectivity"}.intersection(
                        params.get_child_value(1).unpack()):
                    return
            if service == POWER and path != DISPLAY:
                return
            if service == BLUEZ:
                if target not in (BLUEZ + ".Device1", BLUEZ + ".Battery1"):
                    return
                if not {"Connected", "Percentage", "Source"}.intersection(params.get_child_value(1).unpack()):
                    return
        event.set()

    def watch(sender, interface, member=None, arg=None):
        return bus.signal_subscribe(sender, interface, member, None, arg, Gio.DBusSignalFlags.NONE, change)

    ids = [watch(BUS, BUS, "NameOwnerChanged", service), watch(service, PROPS, "PropertiesChanged")]
    if service in (BLUEZ, DISKS):
        ids.append(watch(service, OBJECTS))
    return ids
