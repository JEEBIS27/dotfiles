import json
import os
import re
import sys
from pathlib import Path
from tempfile import NamedTemporaryFile

from gi.repository import Gio, GLib


UPOWER = "org.freedesktop.UPower"
UPOWER_PATH = "/org/freedesktop/UPower"
BATTERY_TYPE = 2
DEFAULT_COLOR = "#7FC8FF"


def theme_accent(directory):
    try:
        appearance = json.loads((directory / "current/tide-colors.json").read_text())
        color = appearance.get("accent") if isinstance(appearance, dict) else None
        if isinstance(color, str) and re.fullmatch(r"#[0-9a-fA-F]{6}", color):
            return color
    except (OSError, ValueError):
        pass
    return DEFAULT_COLOR


def focus_ring_color(on_battery, present, device_type, percentage, accent=DEFAULT_COLOR):
    if (
        not on_battery
        or not present
        or device_type != BATTERY_TYPE
        or percentage is None
        or not 0 <= percentage <= 100
    ):
        return accent
    if percentage <= 5:
        return "#FF5D73"
    if percentage <= 15:
        return "#FF9E64"
    if percentage <= 30:
        return "#F5D76E"
    return accent


def write_color(path, color):
    config = f'layout {{ focus-ring {{ active-color "{color}"; }}; }}\n'
    if path.exists() and path.read_text(encoding="utf-8") == config:
        return

    # Niri can reload as soon as the file changes, so publish the whole file at once.
    with NamedTemporaryFile(
        mode="w", encoding="utf-8", dir=path.parent, delete=False
    ) as temporary:
        temporary_path = Path(temporary.name)
        try:
            temporary.write(config)
            temporary.close()
            temporary_path.replace(path)
        finally:
            temporary_path.unlink(missing_ok=True)


def cached_property(proxy, name):
    value = proxy.get_cached_property(name)
    return value.unpack() if value is not None else None


def main(path):
    themes = Path(os.getenv("XDG_STATE_HOME") or Path.home() / ".local/state") / "jeebis-theme"
    themes.mkdir(parents=True, exist_ok=True)
    bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    upower = Gio.DBusProxy.new_sync(
        bus, Gio.DBusProxyFlags.NONE, None, UPOWER, UPOWER_PATH, UPOWER, None
    )
    battery = Gio.DBusProxy.new_sync(
        bus,
        Gio.DBusProxyFlags.NONE,
        None,
        UPOWER,
        f"{UPOWER_PATH}/devices/DisplayDevice",
        f"{UPOWER}.Device",
        None,
    )
    loop = GLib.MainLoop()
    failure = None

    def update(*_args):
        nonlocal failure
        try:
            color = focus_ring_color(
                cached_property(upower, "OnBattery"),
                cached_property(battery, "IsPresent"),
                cached_property(battery, "Type"),
                cached_property(battery, "Percentage"),
                theme_accent(themes),
            )
            write_color(path, color)
        except OSError as error:
            failure = error
            loop.quit()

    # Publication atomically replaces the 'current' symlink, not the JSON in place.
    monitor = Gio.File.new_for_path(str(themes)).monitor_directory(Gio.FileMonitorFlags.WATCH_MOVES, None)
    def changed(_monitor, entry, other, _event):
        if any(file and file.get_basename() == "current" for file in (entry, other)):
            update()
    monitor.connect("changed", changed)
    for proxy in (upower, battery):
        proxy.connect("g-properties-changed", update)
        proxy.connect("notify::g-name-owner", update)
    update()
    if failure is None:
        loop.run()
    if failure is not None:
        raise failure


if __name__ == "__main__":
    main(Path(sys.argv[1]))
