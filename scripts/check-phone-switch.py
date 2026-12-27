"""Check activation conditions using temporary sources and simulated privileged calls."""

import base64
import json
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "packages/phone-approval"))
import operations as o


class SwitchContract(unittest.TestCase):
    def setUp(self):
        tmp = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.current = tmp / "current"
        self.old = tmp / "old"
        self.old.mkdir()
        self.current.symlink_to(self.old)
        self.new = tmp / ("b" * 32 + "-nixos-system-test")
        (self.new / "bin").mkdir(parents=True)
        (self.new / "etc").mkdir()
        for p in ["bin/switch-to-configuration", "system", "etc/os-release"]:
            (self.new / p).write_text("fixture")
        self.host = tmp / "host.lock"
        self.next = tmp / ("c" * 32 + "-flake.lock")
        self.host.write_text(self.doc("1"))
        self.next.write_text(self.doc("2"))

        def tmp_pattern(old):
            return re.compile(
                old.pattern.replace("/nix/store/", re.escape(str(tmp) + "/"))
            )

        self.enterContext(
            patch.multiple(
                o,
                CURRENT=self.current,
                HOST_LOCK=self.host,
                SYSTEM=tmp_pattern(o.SYSTEM),
                LOCK=tmp_pattern(o.LOCK),
            )
        )
        self.enterContext(patch.object(o.os, "geteuid", return_value=0))
        self.sub = self.enterContext(
            patch.object(o.subprocess, "run", side_effect=self.sim)
        )
        self.verifier = self.enterContext(patch.object(o.provenance, "verify"))
        self.op = o.describe("switch", str(self.new), str(self.next), "Zml4dHVyZQ==")

    def doc(self, n, extra=False):
        return json.dumps(
            {
                "nodes": {
                    "dotfiles": {
                        "locked": {
                            "type": "git",
                            "url": "file:///home/jeebis/dotfiles",
                            "ref": "refs/heads/develop",
                            "rev": n * 40,
                            "lastModified": 1,
                            "revCount": 3,
                            "narHash": "sha256-" + "A" * 43 + "=",
                        }
                    },
                    "baseline": {"changed": extra},
                }
            }
        )

    def sim(self, cmd, **kw):
        self.assertTrue(kw["check"])
        if cmd == [
            o.SUDO,
            "-n",
            "--",
            o.BIN + "nixos-rebuild",
            "switch",
            "--store-path",
            str(self.new),
            "--no-reexec",
        ]:
            self.current.unlink()
            self.current.symlink_to(self.new)
        elif cmd == [
            o.SUDO,
            "-n",
            "--",
            o.BIN + "install",
            "-m",
            "644",
            str(self.next),
            str(self.host),
        ]:
            self.host.write_bytes(self.next.read_bytes())
        else:
            self.fail("unexpected subprocess")

    def test_switch_then_sync(self):
        o.execute(self.op)
        self.verifier.assert_called_once_with(
            str(self.new), str(self.next), self.op.evidence
        )
        self.assertEqual(self.sub.call_count, 2)
        self.assertEqual(self.next.read_bytes(), self.host.read_bytes())

    def test_approved_host_changes(self):
        self.host.write_text(self.doc("3"))
        with self.assertRaises(ValueError):
            o.execute(self.op)
        self.sub.assert_not_called()

    def test_unrelated_inputs_change(self):
        self.next.write_text(self.doc("2", True))
        with self.assertRaises(ValueError):
            o.describe("switch", str(self.new), str(self.next), "Zml4dHVyZQ==")
        self.sub.assert_not_called()

    def test_unsuccessful_switch_preserves_lock(self):
        self.sub.side_effect = lambda *a, **kw: None
        with self.assertRaisesRegex(o.SwitchFailure, "切り替えに失敗"):
            o.execute(self.op)
        self.sub.assert_called_once()
        self.assertEqual(self.host.read_text(), self.doc("1"))

    def test_concurrent_host_change_stops_sync(self):
        def changed(*a, **kw):
            self.sim(*a, **kw)
            self.host.write_text(self.doc("3"))

        self.sub.side_effect = changed
        with self.assertRaises(ValueError):
            o.execute(self.op)
        self.sub.assert_called_once()
        self.assertEqual(self.host.read_text(), self.doc("3"))

    def test_sync_must_match(self):
        def noop_install(*a, **kw):
            if self.sub.call_count == 1:
                self.sim(*a, **kw)

        self.sub.side_effect = noop_install
        with self.assertRaisesRegex(o.SwitchFailure, "同期できません"):
            o.execute(self.op)
        self.assertEqual(self.sub.call_count, 2)

    def test_independent_check_required(self):
        for code, label in (
            (1, "照合"),
            (o.provenance.FETCH_FAILED, "通信"),
            (o.provenance.EVAL_FAILED, "再評価"),
            (o.provenance.OUTPUT_MISMATCH, "一致"),
            (o.provenance.EVAL_TIMEOUT, "時間内"),
        ):
            with self.subTest(code=code):
                self.verifier.side_effect = subprocess.CalledProcessError(
                    code, ["private"], stderr=b"private"
                )
                with self.assertRaisesRegex(o.SwitchFailure, label) as error:
                    o.execute(self.op)
                self.assertNotIn("private", error.exception.message)
        self.sub.assert_not_called()

    def test_apply_rechecks_privileges_kind_and_host(self):
        with (
            patch.object(o.os, "geteuid", return_value=1000),
            self.assertRaises(o.SwitchFailure),
        ):
            o.apply_switch(self.op)
        with self.assertRaises(o.SwitchFailure):
            o.apply_switch(o.describe("verify"))
        self.host.write_text(self.doc("3"))
        with self.assertRaises(o.SwitchFailure):
            o.apply_switch(self.op)
        self.sub.assert_not_called()

    def test_failed_activation_never_retried(self):
        self.sub.side_effect = subprocess.CalledProcessError(
            1, ["private"], stderr=b"error: RPC failed; curl 92 HTTP/2 stream reset"
        )
        with self.assertRaisesRegex(o.SwitchFailure, "切り替えに失敗") as error:
            o.execute(self.op)
        self.assertNotIn("private", error.exception.message)
        self.verifier.assert_called_once()
        self.sub.assert_called_once()
        self.assertEqual(self.host.read_text(), self.doc("1"))

    def test_host_change_during_evaluation(self):
        self.verifier.side_effect = lambda *_: (
            self.host.parent / "machine.nix"
        ).write_text("{}")
        with self.assertRaises(ValueError):
            o.execute(self.op)
        self.sub.assert_not_called()

    def test_missing_evidence(self):
        with self.assertRaises(ValueError):
            o.describe("switch", str(self.new), str(self.next))
        self.sub.assert_not_called()


class EvaluationContract(unittest.TestCase):
    reset = (
        b"error: RPC failed; curl 92 HTTP/2 stream 5 reset by server\n"
        b"fatal: expected flush after ref listing\n"
        b"error: program 'git' failed with exit code 128\n"
    )

    def setUp(self):
        self.run = self.enterContext(patch.object(subprocess, "run"))
        self.backoff = self.enterContext(patch.object(o.provenance.time, "sleep"))

    def test_transient_failure_retries_same_query_under_original_deadline(self):
        self.run.side_effect = [
            subprocess.CompletedProcess([], 1, b"", self.reset),
            subprocess.CompletedProcess([], 0, b"verified\n", b""),
        ]
        with patch.object(o.provenance.time, "monotonic", side_effect=[0, 0, 40, 41]):
            result = o.provenance.evaluate_output(
                "nix", "eval", "--offline", "snapshot"
            )
        self.assertEqual(result, "verified")
        first, second = self.run.call_args_list
        self.assertEqual(first.args, second.args)
        self.assertEqual(first.kwargs["timeout"], 1140)
        self.assertEqual(second.kwargs["timeout"], 1099)
        self.backoff.assert_called_once()

    def test_only_one_retry_and_no_raw_error(self):
        self.run.return_value = subprocess.CompletedProcess(
            [], 1, b"", b"error: unable to download 'private': HTTP error 503"
        )
        with self.assertRaises(o.provenance.EvaluationError) as error:
            o.provenance.evaluate_output("nix", "eval")
        self.assertEqual(error.exception.args, (o.provenance.FETCH_FAILED,))
        self.assertEqual(self.run.call_count, 2)

    def test_permanent_or_unrelated_failure_is_final(self):
        for stderr in (
            b"error: unable to download 'private': HTTP error 403",
            b"error: syntax error",
            self.reset + b"error: hash mismatch\n",
            b"error: certificate verification failed",
        ):
            with self.subTest(stderr=stderr):
                self.run.reset_mock()
                self.run.return_value = subprocess.CompletedProcess([], 1, b"", stderr)
                with self.assertRaises(o.provenance.EvaluationError) as error:
                    o.provenance.evaluate_output("nix", "eval")
                self.assertEqual(error.exception.args, (o.provenance.EVAL_FAILED,))
                self.run.assert_called_once()
        self.backoff.assert_not_called()

    def test_no_retry_after_timeout(self):
        self.run.return_value = subprocess.CompletedProcess([], 1, b"", self.reset)
        with (
            patch.object(o.provenance.time, "monotonic", side_effect=[0, 0, 1140]),
            self.assertRaises(o.provenance.EvaluationError) as error,
        ):
            o.provenance.evaluate_output("nix", "eval")
        self.assertEqual(error.exception.args, (o.provenance.EVAL_TIMEOUT,))
        self.run.assert_called_once()
        self.backoff.assert_not_called()


class SourceContract(unittest.TestCase):
    def test_immutable_source_matches_commit(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        src = root / "source"
        src.mkdir()
        (src / "example").write_text("approved data")
        repo = root / "repo"
        self.enterContext(patch.object(o.provenance, "BIN", ""))
        run = o.provenance.output
        run("git", "init", "-q", "--template=", str(repo))
        git = ["git", "--git-dir=" + str(repo / ".git"), "--work-tree=" + str(src)]
        run(*git, "add", "-f", "-A")
        tree = run(*git, "write-tree")
        raw = f"tree {tree}\nauthor Fixture <fixture@example.invalid> 1000000000 +0000\ncommitter Fixture <fixture@example.invalid> 1000000000 +0000\n\nSample\n".encode()
        rev = run("git", "hash-object", "-t", "commit", "--stdin", data=raw)
        proof = base64.b64encode(raw).decode()
        o.provenance.check_tree(src, proof, rev, root / "ok")
        with self.assertRaises(ValueError):
            o.provenance.check_tree(src, proof, "0" * 40, root / "wrong-rev")
        (src / "example").write_text("different data")
        with self.assertRaises(ValueError):
            o.provenance.check_tree(src, proof, rev, root / "wrong-source")


if __name__ == "__main__":
    unittest.main()
