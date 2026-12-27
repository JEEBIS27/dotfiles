"""Run real local copies, moves and archives inside a disposable tree."""
import errno
import importlib.util
import json
import os
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import unittest
import zipfile
from contextlib import contextmanager
from pathlib import Path
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parent.parent / "packages/desktop/tide-files.py"
spec = importlib.util.spec_from_file_location("tidefiles", SCRIPT)
files = importlib.util.module_from_spec(spec)
spec.loader.exec_module(files)


@contextmanager
def collect(root):
    sock = root / "tide-island/activity.sock"
    sock.parent.mkdir(exist_ok=True)
    events = []
    stop = threading.Event()

    def receive():
        while not stop.is_set():
            try:
                client, _ = server.accept()
            except TimeoutError:
                continue
            with client, client.makefile("rb") as stream:
                events.append(json.loads(stream.readline()))
                client.sendall(b'{"ok":true}\n')

    with socket.socket(socket.AF_UNIX) as server:
        server.bind(str(sock))
        server.listen()
        server.settimeout(0.05)
        listener = threading.Thread(target=receive, daemon=True)
        listener.start()
        try:
            yield events
        finally:
            stop.set()
            listener.join(1)
            sock.unlink()


class FileActions(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.out = self.root / "out"
        self.out.mkdir()
        self.source = self.root / "private directory"
        self.source.mkdir()
        (self.source / "empty").mkdir()
        (self.source / "-private.txt").write_bytes(b"abc" * 480000)
        self.env = patch.dict(os.environ, XDG_RUNTIME_DIR=str(self.root))
        self.env.start()
        self.addCleanup(self.env.stop)

    def cli(self, op, *sources, success=True):
        with collect(self.root) as events:
            run = subprocess.run([sys.executable, "-I", SCRIPT, op, "--to", self.out, "--", *sources],
                                 text=True, capture_output=True, timeout=10, check=False)
        self.assertEqual(run.returncode, 0 if success else 1, run.stderr)
        self.assertEqual(events[0]["op"], "working")
        self.assertEqual(events[-1]["op"], "done")
        self.assertEqual(events[-1].get("failed", False), not success)
        self.assertEqual(len({e["id"] for e in events}), 1)
        self.assertTrue(all(e["category"] == "files" for e in events))
        self.assertNotIn("private", json.dumps(events))
        self.assertFalse(list(self.out.glob(".tide-files-*")))
        return events

    def test_real_copy_and_collision(self):
        events = self.cli("copy", self.source)
        values = [e["value"] for e in events if e["op"] == "progress"]
        self.assertEqual(values, sorted(values))
        self.assertEqual((values[0], values[-1]), (0, 99))
        target = self.out / self.source.name
        self.assertTrue((target / "empty").is_dir())
        self.assertEqual((target / "-private.txt").read_bytes(), (self.source / "-private.txt").read_bytes())
        (target / "-private.txt").write_bytes(b"keep")
        self.cli("copy", self.source, success=False)
        self.assertEqual((target / "-private.txt").read_bytes(), b"keep")

    def test_move_atomic_and_cross_device(self):
        self.cli("move", self.source)
        self.assertFalse(self.source.exists())
        target = self.out / self.source.name
        publish = files.publish

        def move(src, dest):
            if src == target:
                raise OSError(errno.EXDEV, "test different filesystems")
            publish(src, dest)

        with patch.object(files, "publish", move):
            files.operate("move", [target], self.root, files.Progress("move"))
        self.assertTrue((self.source / "empty").is_dir())
        self.assertEqual((self.source / "-private.txt").stat().st_size, 1440000)
        self.assertFalse(target.exists())

    def test_conflict_during_publish(self):
        a, b = self.source / "-private.txt", self.out / "existing"
        b.write_text("original")
        with self.assertRaises(FileExistsError):
            files.publish(a, b)
        self.assertEqual(a.stat().st_size, 1440000)
        self.assertEqual(b.read_text(), "original")

    def test_zip_roundtrip(self):
        self.cli("zip", self.source)
        archive = self.out / (self.source.name + ".zip")
        self.cli("unzip", archive)
        self.assertTrue((self.out / self.source.name / "empty").is_dir())
        self.assertEqual((self.out / self.source.name / "-private.txt").stat().st_size, 1440000)

    def test_zip_traversal_links_and_output_limits(self):
        archive = self.root / "private.zip"
        for name in ["../private.txt", "/etc/test", "C:/file", "x\\..\\bad", "a/./b", "badlink"]:
            with self.subTest(name=name):
                with zipfile.ZipFile(archive, "w") as z:
                    z.writestr("normal", b"first")
                    info = zipfile.ZipInfo(name)
                    if name == "badlink":
                        info.external_attr = (stat.S_IFLNK | 0o777) << 16
                    z.writestr(info, b"outside")
                self.cli("unzip", archive, success=False)
                self.assertEqual(list(self.out.iterdir()), [])
        with zipfile.ZipFile(archive, "w") as z:
            z.writestr("member", b"too large")
        with patch.object(files, "MAX_OUTPUT", 2), self.assertRaises(files.SelectionError):
            files.operate("unzip", [archive], self.out, files.Progress("unzip"))
        self.assertEqual(list(self.out.iterdir()), [])

    def test_symlinks_nesting_and_change_detection(self):
        (self.source / "private-link").symlink_to(self.out)
        self.cli("copy", self.source, success=False)
        with self.assertRaises(files.SelectionError):
            files.operate("move", [self.source], self.source / "empty", files.Progress("move"))
        (self.source / "private-link").unlink()
        original = list(files.scan(self.source))
        (self.source / "-private.txt").write_bytes(b"edited")
        with self.assertRaises(files.SelectionError):
            files.remove_copied(original)
        self.assertEqual((self.source / "-private.txt").read_bytes(), b"edited")

    def test_zip_would_not_roundtrip(self):
        extra = self.root / "-private.txt"
        extra.write_text("other")
        self.cli("zip", extra, self.source / extra.name, success=False)
        with patch.object(files, "MAX_ENTRIES", 1), self.assertRaises(files.SelectionError):
            files.operate("zip", [self.source], self.out, files.Progress("zip"))
        self.assertEqual(list(self.out.iterdir()), [])

    def test_no_island(self):
        files.operate("copy", [self.source], self.out, files.Progress("copy"))
        self.assertTrue((self.out / self.source.name / "empty").is_dir())


if __name__ == "__main__":
    unittest.main()
