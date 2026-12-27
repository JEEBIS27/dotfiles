"""Check the transfer host and MV3 scripts without accessing any browser profile."""
import base64
import hashlib
import importlib.util
import io
import json
import socket
import subprocess
import sys
import tempfile
import threading
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HOST = ROOT / "packages/desktop/tide-browser-host.py"
EXT = ROOT / "packages/desktop/helium-transfer"
spec = importlib.util.spec_from_file_location("bridge", HOST)
bridge = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bridge)


def record(kind="down", state="running", percent=37, **extra):
    return dict(kind=kind, state=state, id=1, percent=percent, **extra)


def encode(msg):
    data = json.dumps(msg).encode()
    return bridge.HEADER.pack(len(data)) + data


class BrowserBridge(unittest.TestCase):
    def test_identity_and_permissions(self):
        manifest = json.loads((EXT / "manifest.json").read_text())
        public = base64.b64decode(manifest["key"], validate=True)
        chromium_id = hashlib.sha256(public).hexdigest()[:32].translate(
            str.maketrans("0123456789abcdef", "abcdefghijklmnop")
        )
        self.assertEqual(bridge.ORIGIN, f"chrome-extension://{chromium_id}/")
        self.assertIn(bridge.ORIGIN, (ROOT / "packages/tide-browser.nix").read_text())
        self.assertEqual(set(manifest["permissions"]),
                         {"nativeMessaging", "downloads", "activeTab", "scripting"})
        self.assertEqual(manifest["incognito"], "not_allowed")
        self.assertFalse(manifest.get("content_scripts") or manifest.get("host_permissions"))
        for sender in [[], ["chrome-extension://another/"], [bridge.ORIGIN + "spoof"]]:
            result = subprocess.run([sys.executable, "-I", HOST, *sender], input=encode(record()),
                                    capture_output=True, check=False)
            self.assertEqual(result.returncode, 1)
            self.assertEqual(result.stdout, b"")

    def test_schema(self):
        for invalid in [
            None, [], {}, record("unknown"), record("down", "waiting"), record(percent=True),
            record(percent=-1), record(percent=101), record(percent=0.25), record(title="secret"),
            record(url="https://private.invalid"), record(filename="secret.txt"),
            record(state=["complete"]), record() | {"id": False}, record() | {"id": "job:auth"},
        ]:
            with self.assertRaises(ValueError):
                bridge.event(invalid, "session")
        for broken in [b"\x01", bridge.HEADER.pack(0), bridge.HEADER.pack(513), encode(record())[:-1]]:
            out = io.BytesIO()
            bridge.serve(io.BytesIO(broken), out, "/nonexistent")
            self.assertEqual(out.getvalue(), b"")

    def test_only_confirmed_results(self):
        for kind in ("up", "down"):
            self.assertEqual(bridge.event(record(kind, percent=None), "s")["op"], "working")
            self.assertEqual(bridge.event(record(kind, percent=100), "s")["value"], 99)
            self.assertEqual(bridge.event(record(kind, "paused"), "s")["op"], "working")
            self.assertTrue(bridge.event(record(kind, "failed"), "s")["failed"])
            self.assertFalse(bridge.event(record(kind, "complete"), "s")["failed"])
            self.assertEqual(bridge.event(record(kind, "remove"), "s")["op"], "remove")
        self.assertEqual(bridge.event(record("up", "waiting"), "s")["op"], "working")

    def test_native_framing_and_disconnect(self):
        with tempfile.TemporaryDirectory() as temp, socket.socket(socket.AF_UNIX) as server:
            path = temp + "/activity.sock"
            server.bind(path)
            server.listen()
            server.settimeout(3)
            events = []

            def consume():
                while len(events) < 5:
                    client, _ = server.accept()
                    with client, client.makefile("rb") as reader:
                        events.append(json.loads(reader.readline()))
                        client.sendall(b'{"ok":true}\n')

            worker = threading.Thread(target=consume, daemon=True)
            worker.start()
            out = io.BytesIO()
            stream = [record(), record("up"), record("up", "waiting"),
                      record("up", "complete"), record(url="no")]
            bridge.serve(io.BytesIO(b"".join(map(encode, stream))), out, path)
            worker.join(4)
            self.assertFalse(worker.is_alive())
            self.assertEqual(out.getvalue(), encode({"ok": True}) * 4 + encode({"ok": False}))
            self.assertEqual([event["op"] for event in events],
                             ["progress", "progress", "working", "done", "remove"])
            self.assertNotEqual(events[0]["id"], events[1]["id"])
            self.assertEqual(events[1]["id"], events[3]["id"])
            self.assertEqual(events[0]["id"], events[4]["id"])
            self.assertTrue(events[0]["id"].startswith("browser:"))
            self.assertEqual(events[0]["category"], "transfer")
            self.assertFalse(bridge.submit(temp + "/missing.sock", record()))

    def test_event_sources(self):
        subprocess.run(["node", Path(__file__).with_suffix(".cjs")], check=True)


if __name__ == "__main__":
    unittest.main()
