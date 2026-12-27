"""Isolated broker and status probes; no live desktop, socket or profile is accessed."""

import asyncio
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1] / "packages"


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


telemetry = load("telemetry", ROOT / "phone-approval/telemetry.py")
with patch.dict(sys.modules):
    for module, source in (
        ("tide_origin", "tide-origin"),
        ("tide_notifications", "tide_notifications"),
    ):
        sys.modules[module] = load(module, ROOT / f"desktop/{source}.py")
    tide = load("activity", ROOT / "desktop/tide-activity.py")


def activity(app, kind="working", category="activity", failed=False):
    return {
        "kind": kind,
        "category": category,
        "failed": failed,
        "source": {
            "app": app,
            "window": "private",
            "terminal": "private",
            "pid": 10000,
        },
        "title": "private",
        "body": "private",
        "choices": ["private"],
        "token": "private",
    }


class TelemetryTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.dict(os.environ, {"XDG_RUNTIME_DIR": str(self.root)}))
        self.enterContext(
            patch.multiple(
                telemetry,
                PROC=self.root,
                PROFILE=self.root / "profile",
                HOST_LOCK=self.root / "flake.lock",
            )
        )
        self.run_mock = self.enterContext(patch.object(telemetry.subprocess, "run"))
        self.run_mock.return_value.stdout = b"true\n"
        (self.root / "tide-island").mkdir()
        self.sock = self.root / "tide-island/activity.sock"
        self.root.joinpath("profile").symlink_to("system-43-link")
        self.pin("a" * 40)

    def pin(self, revision):
        telemetry.HOST_LOCK.write_text(
            json.dumps(
                {"nodes": {"dotfiles": {"locked": {"rev": revision, "url": "private"}}}}
            )
        )

    def process(self, index, name):
        directory = self.root / str(index)
        directory.mkdir()
        (directory / "comm").write_text(name + "\n")
        (directory / "cmdline").write_text("private codex --token private")

    async def test_locked_counts_and_redaction(self):
        broker = tide.Broker.__new__(tide.Broker)
        broker.locked = True
        broker.live = {
            "job:ai:private-1": activity("OpenAI Codex"),
            "job:ai:private-2": activity("codex-cli", "needs"),
            "job:ai:claude:private": activity("Claude Code", "done", failed=True),
            "herdr:private": activity("private"),
            "job:ai:antigravity:private": activity("Google Antigravity", "progress"),
            "job:ai:gemini:private": activity("Gemini CLI", "done"),
            "notify:private": activity("Codex", "notification"),
            "job:private": activity("private"),
            "job:files": activity("Codex", "progress", category="files"),
        }
        self.process(1, "codex")
        self.process(2, "nix-store")
        async with await asyncio.start_unix_server(broker.producer, self.sock):
            result = await asyncio.to_thread(telemetry.snapshot)
            self.assertTrue(result["locked"])
            self.assertEqual(
                result["agents"],
                [
                    {"name": "Codex", "state": "needs", "count": 2},
                    {"name": "Claude", "state": "error", "count": 1},
                    {"name": "Agent", "state": "working", "count": 1},
                    {"name": "Antigravity", "state": "working", "count": 1},
                    {"name": "Gemini", "state": "idle", "count": 1},
                ],
            )
            self.assertEqual(
                result["nix"],
                {"generation": 43, "revision": "aaaaaaa", "state": "building"},
            )
            self.assertNotIn("private", json.dumps(result))
            broker.live = {}
            summary = await asyncio.to_thread(telemetry.snapshot, include_lock=False)
            self.assertEqual(summary["agents"], [])
            self.assertNotIn("locked", summary)
            self.run_mock.assert_called_once()

    async def test_legacy_fallback_and_priority(self):
        self.process(100, "codex")
        self.process(101, "codex")
        self.process(102, "bash")
        self.process(103, "switch-to-confi")
        self.process(104, "nix-store")
        self.run_mock.return_value.stdout = b"false\n"
        self.pin("private")
        self.assertEqual(
            telemetry.snapshot(),
            {
                "nix": {"generation": 43, "revision": "", "state": "switching"},
                "locked": False,
                "agents": [{"name": "Codex", "state": "idle", "count": 2}],
            },
        )

    async def test_no_free_text_from_socket(self):
        async def reply(reader, writer):
            await reader.readline()
            writer.write(
                json.dumps(
                    {
                        "agents": [
                            {"name": "private", "state": "working", "count": 1},
                            {"name": "Claude", "state": "private", "count": 1},
                            {"name": "Codex", "state": "working", "count": True},
                            {
                                "name": "Gemini",
                                "state": "working",
                                "count": 1,
                                "url": "private",
                            },
                        ]
                    }
                ).encode()
                + b"\n"
            )
            await writer.drain()
            writer.close()

        async with await asyncio.start_unix_server(reply, self.sock):
            self.assertEqual(
                await asyncio.to_thread(telemetry.broker_agents),
                [{"name": "Gemini", "state": "working", "count": 1}],
            )

    async def test_no_false_unlocked_or_fabricated_generation(self):
        self.run_mock.return_value.stdout = b"not connected"
        self.assertIsNone(telemetry.locked())
        self.run_mock.side_effect = subprocess.TimeoutExpired("test", 1)
        telemetry.PROFILE.unlink()
        telemetry.HOST_LOCK.unlink()
        self.assertEqual(
            telemetry.snapshot(),
            {
                "agents": [],
                "locked": None,
                "nix": {"generation": 0, "revision": "", "state": "idle"},
            },
        )


if __name__ == "__main__":
    unittest.main()
