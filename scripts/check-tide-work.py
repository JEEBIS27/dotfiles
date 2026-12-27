"""Exercise real rclone VFS telemetry and GitHub transitions without writing to either account."""

import asyncio
import importlib.util
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import AsyncMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "packages/desktop"))
spec = importlib.util.spec_from_file_location(
    "tide_origin", Path(sys.path[0]) / "tide-origin.py"
)
tide_origin = importlib.util.module_from_spec(spec)
sys.modules["tide_origin"] = tide_origin
spec.loader.exec_module(tide_origin)
import tide_work as work


class Broker:
    def __init__(self):
        self.live = {}
        self.history = {}
        self.snoozed = {}
        self.changes = []

    def put(self, key, kind, title, body, source, **fields):
        row = dict(key=key, kind=kind, title=title, body=body, source=source, **fields)
        self.live[key] = row
        self.changes.append(row)

    def expire(self, key):
        self.live.pop(key, None)

    forget = expire

    def snapshot(self):
        pass


class WorkTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.b = Broker()
        self.feed = work.WorkBridge(self.b)
        self.feed.login = "desk"

    async def test_github(self):
        watch = self.feed.github
        repo = "owner/project"
        done = {"id": 5, "status": "completed", "conclusion": "success"}
        watch(repo, "runs", [done])
        self.assertFalse(self.b.live)
        active = {
            "id": 6,
            "status": "in_progress",
            "html_url": "https://example.net/evil",
        }
        watch(repo, "runs", [active, done])
        watch(repo, "runs", [active, done])
        self.assertEqual([r["kind"] for r in self.b.changes], ["working"])
        watch(
            repo, "runs", [dict(active, status="completed", conclusion="failure"), done]
        )
        self.assertTrue(self.b.changes[-1]["failed"])
        self.assertEqual(len(self.b.live), 1)
        watch(repo, "pulls", [])
        pr = {"number": 8, "state": "open", "requested_reviewers": [{"login": "desk"}]}
        watch(repo, "pulls", [pr])
        self.assertEqual(self.b.changes[-1]["kind"], "notification")
        watch(repo, "pulls", [dict(pr, state="closed", merged_at="now")])
        self.assertEqual(self.b.changes[-1]["kind"], "done")
        with patch.object(work, "run", new_callable=AsyncMock) as opened:
            await self.feed.action(self.b.changes[-1]["key"], "github")
            opened.assert_awaited_once_with(
                "xdg-open", "https://github.com/owner/project/pull/8"
            )

    def test_cloud_error_and_cancel(self):
        feed = self.feed
        feed.mount("onedrive", {"diskCache": {"uploadsQueued": 1}}, {"transfers": 4})
        feed.mount("onedrive", {"diskCache": {}}, {"transfers": 4})
        self.assertFalse(self.b.live)
        self.assertFalse(any(row["kind"] == "done" for row in self.b.changes))
        feed.mount("onedrive", {"diskCache": {"erroredFiles": 2}}, {"transfers": 5})
        self.assertTrue(self.b.changes[-1]["failed"])

    async def test_private_vfs(self):
        with tempfile.TemporaryDirectory(prefix="tide-vfs-") as tmp:
            root = Path(tmp)
            remote = root / "remote"
            remote.mkdir()
            sock, web = root / "rc.sock", root / "data.sock"
            data = root / "private-test-name"
            data.write_bytes(b"\0" * 6291456)
            proc = await asyncio.create_subprocess_exec(
                "rclone",
                "serve",
                "webdav",
                remote,
                "--config=/dev/null",
                "--cache-dir",
                root / "cache",
                "--addr=unix://" + str(web),
                "--vfs-cache-mode",
                "writes",
                "--vfs-write-back=1s",
                "--bwlimit=2M",
                "--rc",
                "--rc-addr=unix://" + str(sock),
                stdout=asyncio.subprocess.DEVNULL,
                stderr=asyncio.subprocess.DEVNULL,
            )
            try:
                async with asyncio.timeout(26):
                    while not (sock.is_socket() and web.is_socket()):
                        self.assertIsNone(proc.returncode)
                        await asyncio.sleep(0.1)

                    async def sample():
                        self.feed.mount(
                            "gdrive",
                            await work.rc(sock, "vfs/stats"),
                            await work.rc(sock, "core/stats"),
                        )

                    await sample()
                    await tide_origin.run(
                        "curl",
                        "--disable",
                        "--fail",
                        "-sT",
                        data,
                        "--noproxy",
                        "*",
                        "--unix-socket",
                        web,
                        "http://localhost/private-test-name",
                    )
                    while not self.b.changes or self.b.changes[-1]["kind"] != "done":
                        await sample()
                        await asyncio.sleep(0.14)
                    self.assertEqual(
                        (remote / data.name).read_bytes(), data.read_bytes()
                    )
                    self.assertIn("working", [r["kind"] for r in self.b.changes])
                    self.assertIn("progress", [r["kind"] for r in self.b.changes])
                    self.assertNotIn(data.name, json.dumps(self.b.changes))
            finally:
                proc.terminate()
                await asyncio.wait_for(proc.wait(), 5)


if __name__ == "__main__":
    unittest.main()
