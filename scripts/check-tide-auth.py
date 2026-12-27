"""Exercise display-only sudo status with a private socket and simulated OS results."""
import asyncio
import importlib.util
import json
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

DESKTOP = Path(__file__).resolve().parents[1] / "packages/desktop"
INFO = dict(tty="pts/7", source="codex", operation="switch", revision="abcdef0")


def load(name):
    spec = importlib.util.spec_from_file_location(name, DESKTOP / (name + ".py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


sys.dont_write_bytecode = True
cli = load("tide-auth")
with patch.dict(sys.modules, tide_origin=load("tide-origin")):
    display = load("tide-auth-display")


class TerminalTests(unittest.TestCase):
    def setUp(self):
        runtime = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.object(cli, "RUNTIME", runtime))
        self.run_os = self.enterContext(patch.object(subprocess, "run"))
        self.observer = self.enterContext(patch.object(cli, "start_observer"))
        self.server = self.enterContext(socket.socket(socket.AF_UNIX))
        self.server.settimeout(1)
        self.server.bind(str(runtime / "activity.sock"))
        self.server.listen()

    def messages(self):
        connection, _ = self.server.accept()
        with connection, connection.makefile() as stream:
            return [json.loads(line) for line in stream]

    def test_prompt_belongs_to_sudo(self):
        for result, phase, status in [(0, "success", 0), (1, "failure", 1),
                                      (-2, "cancelled", 130), (None, "cancelled", 130)]:
            with self.subTest(phase=phase):
                self.run_os.reset_mock()
                self.observer.reset_mock()
                self.run_os.side_effect = [
                    subprocess.CompletedProcess([], 1),
                    KeyboardInterrupt() if result is None else subprocess.CompletedProcess([], result, "private"),
                ]
                self.assertEqual(cli.validate(INFO), status)
                probe, prompt = self.run_os.call_args_list
                self.assertEqual(probe.args, ([cli.SUDO, "-Nnv"],))
                self.assertEqual(probe.kwargs["stdin"], subprocess.DEVNULL)
                self.assertEqual(prompt.args, ([cli.SUDO, "-v"],))
                self.assertEqual(prompt.kwargs, {})
                self.assertEqual(self.messages(), [dict(INFO, op="auth", phase="waiting"), {"phase": phase}])
                self.assertEqual(self.observer.call_count, int(status == 0))

    def test_popup_uses_askpass_for_this_invocation_only(self):
        self.run_os.side_effect = [subprocess.CompletedProcess([], code) for code in (1, 1)]
        with patch.dict(cli.os.environ, {"TIDE_ASKPASS": "/test-helper"}):
            self.assertEqual(cli.validate(INFO, popup=True), 1)
        prompt = self.run_os.call_args_list[-1]
        self.assertEqual(prompt.args[0], [cli.SUDO, "-A", "-v"])
        self.assertEqual(set(prompt.kwargs), {"env"})
        self.assertEqual(prompt.kwargs["env"]["SUDO_ASKPASS"], "/test-helper")
        self.assertEqual(prompt.kwargs["env"]["TIDE_AUTH_TTY"], "pts/7")
        self.assertTrue(self.messages()[0]["popup"])
        self.observer.assert_not_called()

    def test_cached_entry_and_monitor_never_refresh_timestamp(self):
        self.run_os.side_effect = [subprocess.CompletedProcess([], code) for code in (0, 0, 0, 1)]
        self.assertEqual(cli.validate(INFO), 0)
        self.observer.assert_called_once_with(INFO)
        with patch.object(cli.os, "tcgetpgrp"), patch.object(cli.time, "sleep"):
            cli.observe(INFO, 42)
        self.assertEqual([c.args[0] for c in self.run_os.call_args_list], [[cli.SUDO, "-Nnv"]] * 4)
        self.assertEqual([m["phase"] for m in self.messages()], ["cached", "cached", "expired"])

    def test_missing_broker_does_not_block_sudo(self):
        self.server.close()
        self.run_os.side_effect = [subprocess.CompletedProcess([], code) for code in (1, 0)]
        self.assertEqual(cli.validate(INFO), 0)
        self.run_os.assert_called_with([cli.SUDO, "-v"])

    def test_probe_timeout_does_not_imply_expiry(self):
        self.run_os.side_effect = [subprocess.CompletedProcess([], 0), subprocess.TimeoutExpired("sudo", 2)]
        with patch.object(cli.os, "tcgetpgrp"), patch.object(cli.time, "sleep"):
            cli.observe(INFO, 42)
        self.assertEqual([m["phase"] for m in self.messages()], ["cached"])


class DisplayTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.events = []
        self.hub = display.AuthDisplay(lambda **data: self.events.append(json.loads(json.dumps(data))))
        self.bus = self.enterContext(patch.object(display, "run", return_value=""))

    async def start(self, **fields):
        reader = asyncio.StreamReader()
        request = {**INFO, "phase": "waiting", **fields}
        task = asyncio.create_task(self.hub.receive(request, reader))
        await asyncio.sleep(0)
        return reader, task

    async def test_concurrent_prompts_have_independent_results(self):
        tasks = []
        for tty, phase in zip(("pts/1", "pts/2", "tty3"), ("success", "failure", None)):
            reader, task = await self.start(tty=tty, title="private", token="private", command="private")
            tasks.append(task)
            if phase:
                reader.feed_data((json.dumps({"phase": phase, "body": "private"}) + "\n").encode())
            reader.feed_eof()
        await asyncio.gather(*tasks)
        self.assertNotIn("private", json.dumps(self.events))
        phases = [{row["tty"]: row["phase"] for row in event["auth"]} for event in self.events]
        self.assertIn({"pts/1": "success", "pts/2": "failure", "tty3": "cancelled"}, phases)
        self.assertEqual(phases[-1], {})

    async def test_finger_presence_alone_never_grants_success(self):
        self.bus.side_effect = ['{"data":[["/device"]]}', '{"data":true}', '{"data":false}', OSError()]
        phases = []
        await asyncio.wait_for(display.fingerprint(phases.append), 3)
        self.assertEqual(phases[:2], ["reading", "waiting"])
        self.assertNotIn("success", phases)
        for call in self.bus.call_args_list:
            self.assertIn("--auto-start=no", call.args)
            self.assertIn(call.args[-1], ("GetDevices", "finger-present"))

    async def test_only_the_current_monitor_can_report_expiry(self):
        old, first = await self.start(phase="cached")
        new, second = await self.start(phase="cached")
        old.feed_data(b'{"phase":"expired"}\n')
        await first
        self.assertTrue(all(event == {"auth": [], "authCache": ["pts/7"]} for event in self.events))
        new.feed_data(b'{"phase":"cached"}\n{"phase":"expired"}\n')
        await second
        self.assertEqual(self.events[-2]["auth"][0]["phase"], "expired")
        self.assertEqual(self.events[-1], {"auth": [], "authCache": []})

    async def test_disconnected_cache_is_removed_silently(self):
        reader, task = await self.start(phase="cached")
        reader.feed_eof()
        await task
        self.assertEqual(self.events, [{"auth": [], "authCache": ["pts/7"]}, {"auth": [], "authCache": []}])

    async def test_local_prompt_uses_the_short_waiting_label(self):
        reader, task = await self.start(channel="pc", operation="verify")
        reader.feed_data(b'{"phase":"success"}\n')
        await task
        row = self.events[0]["auth"][0]
        self.assertEqual(row["source"]["app"], "管理者認証")
        self.assertEqual(row["title"], "認証待ち")
        self.assertEqual(self.events[-2]["auth"][0]["title"], "権限確認済み")

    async def test_switch_names_the_operation_before_and_after_completion(self):
        reader, task = await self.start(channel="pc", operation="switch")
        reader.feed_data(b'{"phase":"processing"}\n{"phase":"success"}\n')
        await task
        rows = [e["auth"][0] for e in self.events if e["auth"]]
        self.assertEqual([r["title"] for r in rows], ["認証待ち", "切り替え中", "切り替え完了"])
        self.assertEqual(len({r["id"] for r in rows}), 1)

    async def test_phone_phase_keeps_identity_and_never_touches_fprintd(self):
        reader, task = await self.start(channel="phone", operation="switch", token="private")
        reader.feed_data(b'{"phase":"processing"}\n{"phase":"failure"}\n')
        await task
        rows = [e["auth"][0] for e in self.events if e["auth"]]
        self.assertEqual([r["phase"] for r in rows], ["waiting", "processing", "failure"])
        self.assertEqual(rows[0]["title"], "スマホで承認待ち")
        self.assertEqual(rows[1]["title"], "切り替え中")
        self.assertEqual(len({r["id"] for r in rows}), 1)
        self.assertNotIn("private", json.dumps(rows))
        self.assertNotIn("tty", rows[-1])
        self.assertIn("処理", rows[-1]["title"])
        self.assertEqual(self.events[-1], {"auth": [], "authCache": []})
        self.bus.assert_not_awaited()

    async def test_nonterminal_status_cannot_set_cache_or_source(self):
        for fields in [dict(channel="phone", phase="cached"), dict(channel="test"),
                       dict(channel="phone", operation="shell"), dict(channel="pc", operation="pair")]:
            with self.subTest(**fields), self.assertRaises((ValueError, KeyError)):
                await self.hub.receive({**INFO, "phase": "waiting", **fields}, asyncio.StreamReader())
        self.assertEqual(self.events, [])

    async def test_invalid_metadata_is_not_displayed(self):
        for fields in [dict(tty="other"), dict(source="other"), dict(operation="other"),
                       dict(revision="private"), dict(phase="success")]:
            with self.subTest(fields=fields), self.assertRaises((ValueError, KeyError)):
                await self.hub.receive({**INFO, "phase": "waiting", **fields}, asyncio.StreamReader())
        self.assertEqual(self.events, [])


if __name__ == "__main__":
    unittest.main()
