#!/usr/bin/env python3
"""End-to-end test of the packaged notification service on a disposable bus."""

import json
import os
import queue
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

BUS = "org.freedesktop.Notifications"
PATH = "/org/freedesktop/Notifications"


def isolate(binary):
    # Use the same PyGObject interpreter as the packaged service, even if the
    # developer's python3 does not have Gio installed.
    wrapper = binary.read_text()
    match = re.search(r'^exec "?(/nix/store/[^" ]+/bin/python3)"? ', wrapper, re.MULTILINE)
    python = match[1] if match else sys.executable
    with tempfile.TemporaryDirectory(prefix="tide-notices-") as home:
        # Limit discovery to the test clients. In particular, don't cause a
        # user's optional terminal monitor to start a second background core.
        tools = Path(home) / "bin"
        tools.mkdir()
        for name in ("dbus-run-session", "dbus-daemon", "notify-send", "busctl", "bash"):
            exe = shutil.which(name)
            if not exe:
                raise SystemExit(f"missing test dependency: {name}")
            (tools / name).symlink_to(exe)
        env = {
            "PATH": str(tools),
            "HOME": home,
            "LANG": "C.UTF-8",
            "XDG_RUNTIME_DIR": home,
            "XDG_CONFIG_HOME": home + "/config",
            "XDG_DATA_HOME": home + "/data",
            "XDG_STATE_HOME": home + "/state",
            "XDG_CACHE_HOME": home + "/cache",
            "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=" + home + "/no-system-bus",
            "TIDE_NOTIFICATION_SERVER": "1",
            "TIDE_DESKTOP_SOURCES": "0",
            "TIDE_TEST_PRIVATE_HOME": home,
            "GSETTINGS_BACKEND": "memory",
        }
        if os.getenv("TIDE_CHECK_LONG"):
            env["TIDE_CHECK_LONG"] = "1"
        result = subprocess.run(
            ["dbus-run-session", "--", python, "-B", Path(__file__).resolve(), "--private", binary],
            env=env,
            cwd=home,
            check=False,
        )
        return result.returncode


def check(proc):
    from gi.repository import Gio, GLib

    frames = queue.Queue()

    def read():
        for raw in proc.stdout:
            frames.put(json.loads(raw))
        frames.put(None)

    threading.Thread(target=read, daemon=True).start()
    context = GLib.MainContext.default()
    signals = []

    def wait(test=lambda frame: True, timeout=5):
        deadline = time.monotonic() + timeout
        last = {}
        while time.monotonic() < deadline:
            while context.pending():
                context.iteration(False)
            try:
                event = frames.get(timeout=0.02)
            except queue.Empty:
                continue
            assert event is not None, "broker exited before sending its snapshot"
            if "error" in event:
                raise AssertionError(event["error"])
            if "items" in event:
                last = event
                if test(event):
                    return event
        raise AssertionError(f"missing broker snapshot (last frame {str(last)[:350]})")

    def control(op, **data):
        proc.stdin.write(json.dumps({"op": op, **data}) + "\n")
        proc.stdin.flush()

    def row(frame, ident, section="items"):
        return next((r for r in frame[section] if r["id"] == f"notify:{ident}"), {})

    def shown(ident, title):
        frame = wait(lambda event: row(event, ident).get("title") == title)
        return row(frame, ident)

    def removed(ident):
        return wait(lambda event: not row(event, ident) and not row(event, ident, "history"))

    wait()
    sock = Path(os.environ["XDG_RUNTIME_DIR"]) / "tide-island/activity.sock"
    assert sock.stat().st_mode & 0o777 == 0o600
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)

    def call(method, args=None, conn=bus):
        return conn.call_sync(
            BUS, PATH, BUS, method, args, None, Gio.DBusCallFlags.NO_AUTO_START, 3500, None
        ).unpack()

    assert call("GetServerInformation")[0] == "Tide Island"
    assert {"actions", "body", "inline-reply"} <= set(call("GetCapabilities")[0])
    bus.signal_subscribe(
        None,
        BUS,
        None,
        PATH,
        None,
        Gio.DBusSignalFlags.NONE,
        lambda _, sender, path, iface, name, args: signals.append((name, *args.unpack())),
    )

    def signal(name, ident, value):
        deadline = time.monotonic() + 4
        while time.monotonic() < deadline:
            while context.pending():
                context.iteration(False)
            if (name, ident, value) in signals:
                return
            time.sleep(0.01)
        raise AssertionError(f"missing {name} {ident} {value!r}, got {signals}")

    V = GLib.Variant

    def notify(title, *, replace=0, actions=(), hints=None, timeout=0, conn=bus):
        args = (
            "Iris Field Notes",
            replace,
            "folder-documents",
            title,
            "line 1\n次の行",
            list(actions),
            hints or {},
            timeout,
        )
        return call("Notify", V("(susssasa{sv}i)", args), conn)[0]

    def close(ident):
        call("CloseNotification", V("(u)", (ident,)))
        signal("NotificationClosed", ident, 3)
        removed(ident)

    # The real libnotify client, an unregistered application and an unknown category.
    ident = int(
        subprocess.check_output(
            [
                "notify-send",
                "-p",
                "-t",
                "0",
                "-a",
                "Survey Plotter",
                "-c",
                "plot.ready",
                "Rendered",
                "図を保存しました",
            ],
            text=True,
            timeout=5,
        )
    )
    system = shown(ident, "Rendered")
    assert system["category"] == "notification" and system["source"]["app"] == "Survey Plotter"
    assert system["body"] == "図を保存しました"
    control("dismiss", id=system["id"])
    removed(ident)

    # Exercise GNotification, including GLib's own replacement-ID mapping.
    GLib.set_application_name("Observatory Almanac")
    app = Gio.Application(
        application_id="org.example.ObservatoryAlmanac", flags=Gio.ApplicationFlags.NON_UNIQUE
    )
    app.register(None)
    notice = Gio.Notification.new("Transit complete")
    notice.set_body("from Gio.Application")
    app.send_notification("transit", notice)
    frame = wait(lambda frame: any(r["title"] == "Transit complete" for r in frame["items"]))
    original = next(r for r in frame["items"] if r["title"] == "Transit complete")
    assert original["body"] == "from Gio.Application"

    def wait_for_gio_id():
        # A frame is emitted before the Notify method returns. Order a second
        # call on the same connection and let GLib store the replacement ID.
        call("GetCapabilities")
        while context.pending():
            context.iteration(False)

    wait_for_gio_id()
    notice.set_title("Transit saved")
    app.send_notification("transit", notice)
    shown(original["native"], "Transit saved")
    wait_for_gio_id()
    app.withdraw_notification("transit")
    removed(original["native"])

    hints = {
        "category": V("s", "im.received"),
        "urgency": V("y", 2),
        "x-kde-thread-id": V("s", "thread-37"),
        "resident": V("b", True),
    }
    buttons = ("inspect", "Inspect", "inline-reply", "Reply")
    first = notify("Inbound", actions=buttons, hints=hints)
    item = shown(first, "Inbound")
    assert item["group"] == "thread-37" and item["urgency"] == 2 and item["category"] == "message"
    assert notify("Updated", replace=first, actions=buttons, hints=hints) == first
    frame = wait(lambda f: row(f, first).get("title") == "Updated")
    assert len([r for r in frame["history"] if r["native"] == first]) == 1
    control("action", id=item["id"], value="inspect")
    signal("ActionInvoked", first, "inspect")
    control("action", id=item["id"], value="inline-reply", text="了解です")
    signal("NotificationReplied", first, "了解です")
    other = Gio.DBusConnection.new_for_address_sync(
        os.environ["DBUS_SESSION_BUS_ADDRESS"],
        Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION,
        None,
        None,
    )
    foreign = notify("Independent", replace=first, conn=other)
    assert foreign != first
    shown(foreign, "Independent")
    call("CloseNotification", V("(u)", (first,)), other)
    call("CloseNotification", V("(u)", (foreign,)), other)
    assert row(removed(foreign), first)["title"] == "Updated"
    other.close_sync(None)
    close(first)
    once = notify("One shot", actions=("default", "Open"))
    shown(once, "One shot")
    control("open", id=f"notify:{once}")
    signal("ActionInvoked", once, "default")
    signal("NotificationClosed", once, 2)
    removed(once)

    transfer = notify("Reading", hints={"value": V("i", 42)})
    progress = shown(transfer, "Reading")
    assert progress["kind"] == "progress" and progress["value"] == 42
    assert notify("Stored", replace=transfer, hints={"category": V("s", "transfer.complete")}) == transfer
    assert shown(transfer, "Stored")["kind"] == "done"
    close(transfer)
    transient = notify("Temporary", hints={"transient": V("b", True)}, timeout=230)
    shown(transient, "Temporary")
    signal("NotificationClosed", transient, 1)
    removed(transient)
    expiring = notify("Remember", actions=("old", "Old"), timeout=240)
    shown(expiring, "Remember")
    signal("NotificationClosed", expiring, 1)
    frame = wait(lambda f: not row(f, expiring) and bool(row(f, expiring, "history")))
    assert row(frame, expiring, "history")["actions"] == []
    control("clear")
    removed(expiring)

    for flag in ("recording", "locked"):
        control("context", **{flag: True})
        wait(lambda f: not f["items"] and not f["history"])
        private = notify("Sensitive")
        hidden = wait()
        assert not hidden["items"] and not hidden["history"] and "Sensitive" not in json.dumps(hidden)
        control("context")
        shown(private, "Sensitive")
        close(private)

    name = "Iris Field Notes"
    for mode in ("priority", "quiet", "silent", "off", "standard"):
        control("preferences", app=name, mode=mode, sound="none")
        wait(lambda f, target=mode: f["rules"].get(name, {}).get("mode") == target)
        test = notify("Filtered " + mode)
        if mode == "off":
            signal("NotificationClosed", test, 1)
            removed(test)
        else:
            notice = shown(test, "Filtered " + mode)
            assert notice["mode"] == mode and notice["chip"] == (mode == "quiet")
            close(test)
    pref = Path(os.environ["XDG_CONFIG_HOME"]) / "tide-island/notifications.json"
    assert json.loads(pref.read_text())["apps"][name]["mode"] == "standard"
    assert pref.stat().st_mode & 0o777 == 0o600

    suspended = notify("Snooze")
    shown(suspended, "Snooze")
    control("snooze", id=f"notify:{suspended}", minutes=5)
    frame = wait(lambda f: f["snoozes"] == 1)
    assert not row(frame, suspended) and not row(frame, suspended, "history")
    assert notify("Updated while snoozed", replace=suspended) == suspended
    if os.getenv("TIDE_CHECK_LONG"):
        frame = wait(
            lambda f: f["snoozes"] == 0 and row(f, suspended).get("title") == "Updated while snoozed",
            timeout=310,
        )
        print("Five-minute snooze delivered the revised notice.", flush=True)
    close(suspended)
    control("context")
    final = wait(lambda f: f["snoozes"] == 0)
    assert not final["items"] and not final["history"]
    print(
        "Tide notifications passed on a private session bus (Gio, libnotify, actions, replacement, privacy, preferences, expiry, snooze)."
    )


def main():
    if len(sys.argv) == 2:
        return isolate(Path(sys.argv[1]).resolve(strict=True))
    if (
        len(sys.argv) != 3
        or sys.argv[1] != "--private"
        or os.getenv("TIDE_TEST_PRIVATE_HOME") != os.environ["HOME"]
    ):
        raise SystemExit("usage: check-tide-notifications.py /path/to/bin/tide-activity")
    with subprocess.Popen(
        [sys.argv[2], "serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
    ) as proc:
        try:
            check(proc)
        finally:
            proc.terminate()
            proc.wait(timeout=5)
    return 0


if __name__ == "__main__":
    sys.exit(main())
