"""Exercise the release check in a disposable repository with synthetic values."""

import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class PublicationCheck(unittest.TestCase):
    def setUp(self):
        self.repo = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.env = {
            "PATH": os.environ["PATH"],
            "HOME": str(self.repo),
            "GIT_CONFIG_NOSYSTEM": "1",
        }
        self.git("init", "-q", "-b", "work")
        self.git("config", "user.name", "Test")
        self.git("config", "user.email", "100+test@users.noreply.github.com")
        (self.repo / ".gitignore").write_bytes((ROOT / ".gitignore").read_bytes())
        self.file = self.repo / "notes"
        self.file.write_text("desktop.example.ts.net")
        self.git("add", ".")
        self.git("commit", "-qm", "base")
        self.git("branch", "baseline")
        self.git("branch", "--set-upstream-to=baseline")

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.repo, env=self.env)

    def check(self, *args, ok=True, stdin="", unavailable=False):
        result = subprocess.run(
            [sys.executable, ROOT / "scripts/check-phone-publication.py", *args],
            cwd=self.repo,
            env=self.env,
            check=False,
            capture_output=True,
            input=stdin,
            text=True,
        )
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode, 0 if ok else 1, output)
        self.assertIn("Unable to check" if unavailable else "warnings", output)
        return output

    def test_ignored_and_force_added(self):
        paths = [
            ".codex-attachments/test/image.jpg",
            "copy/credential.json",
            "vapid.der",
            "tailscaled.state.bak",
            "backup/var/lib/tide-phone/tmpfile",
            "backup/.env.production",
            "private.bundle",
            "secrets/notes",
        ]
        self.assertEqual(self.git("check-ignore", *paths).decode().splitlines(), paths)
        hidden = self.repo / paths[0]
        hidden.parent.mkdir(parents=True)
        hidden.write_bytes(b"")
        self.git("add", "-f", paths[0])
        self.assertIn("private path", self.check(ok=False))

    def test_force_added_local_material_and_templates(self):
        for name in [".env", ".env.dev", ".netrc", "repository.bundle", "local/file"]:
            path = self.repo / name
            path.parent.mkdir(exist_ok=True)
            path.write_text("synthetic")
            self.git("add", "-f", name)
            self.assertIn("private path", self.check(ok=False))
            self.git("restore", "--staged", ".")
        (self.repo / ".env.example").write_text("template")
        self.git("add", ".env.example")
        self.check()

    def test_index_only_and_masked_output(self):
        token = "synthetic" * 6
        self.file.write_text(
            "\n".join(
                [
                    "https://desktop." + "private.ts.net/#" + token,
                    "https://fcm.googleapis.com/wp/" + token,
                    "__Host-tide=" + token,
                    "tskey-auth-" + token,
                    "-----BEGIN " + "PRIVATE KEY-----",
                ]
            )
        )
        self.check()
        self.git("add", self.file.name)
        self.file.write_text("harmless")
        output = self.check(ok=False)
        self.assertIn("6 warnings", output)
        self.assertNotIn(token, output)
        self.assertNotIn("private.ts.net", output)

    def test_deleted_data_in_outgoing_commit(self):
        self.file.write_text('{"credential_id":"' + "x" * 35 + '"}')
        self.git("commit", "-qam", "add fixture")
        self.git("rm", "-q", self.file.name)
        self.git("commit", "-qm", "remove")
        self.assertIn("browser credential", self.check(ok=False))
        self.git("branch", "-f", "baseline", "HEAD")
        self.check()
        self.check("--all-history", ok=False)
        self.git("branch", "--unset-upstream")
        self.check(ok=False)

    def test_message_only_and_masked_output(self):
        host = "node." + "private.ts.net"
        self.git("commit", "--allow-empty", "-qm", host)
        output = self.check(ok=False)
        self.assertIn("commit message", output)
        self.assertNotIn(host, output)

    def update(self, ref="HEAD", *, remote="refs/heads/work", old=None):
        tip = self.git("rev-parse", ref).decode().strip()
        old_oid = self.git("rev-parse", old).decode().strip() if old else "0" * len(tip)
        return f"{ref} {tip} {remote} {old_oid}\n"

    def test_pre_push_only_selected_objects(self):
        self.file.write_text("__Host-tide=" + "s" * 43)
        self.git("add", self.file.name)
        clean = self.update("baseline")
        self.check("--pre-push", stdin=clean)
        self.git("commit", "-qm", "stored")
        self.git("tag", "lightweight")
        self.file.write_text("clean again")
        self.git("commit", "-qam", "removed")
        # Even if the receiving ref has the private ancestor, inspect it.
        tip = self.update(old="HEAD^")
        tag = self.update("refs/tags/lightweight", remote="refs/tags/lightweight")
        for line in (tip, tag):
            output = self.check("--pre-push", stdin=clean + line, ok=False)
            self.assertIn("browser credential", output)
            self.assertNotIn("s" * 43, output)
        self.check("--pre-push", stdin=clean)

    def test_deletion_and_no_updates_skip_history(self):
        self.git("config", "user.email", "private@example.invalid")
        self.git("commit", "--allow-empty", "-qm", "fixture")
        oid = self.git("rev-parse", "HEAD").decode().strip()
        deletion = f"(delete) {'0' * len(oid)} refs/heads/work {oid}\n"
        self.check("--pre-push", stdin=deletion)
        self.check("--pre-push", stdin="")
        self.assertIn("direct email", self.check(ok=False))

    def test_direct_author_committer_and_trailer_redaction(self):
        private = "private@example.invalid"
        self.git(
            "commit",
            "--allow-empty",
            "--author",
            f"Person <{private}>",
            "-qm",
            "author",
        )
        self.git(
            "-c",
            f"user.email={private}",
            "commit",
            "--allow-empty",
            "--author",
            "Bot <noreply@github.com>",
            "-qm",
            "committer",
        )
        self.git(
            "commit",
            "--allow-empty",
            "-qm",
            f"fixture\n\nCo-authored-by: Person <{private}>",
        )
        self.git("commit", "--allow-empty", "-qm", f"fixture\n\nCc: {private}")
        for output in (
            self.check("--all-history", ok=False),
            self.check("--pre-push", stdin=self.update(), ok=False),
        ):
            self.assertEqual(output.count("direct email"), 4)
            self.assertNotIn(private, output)
            self.assertNotIn("Person", output)

    def test_noreply_and_package_versions(self):
        self.git(
            "-c",
            "user.email=noreply@github.com",
            "commit",
            "--allow-empty",
            "--author",
            "Bot <100+bot[bot]@users.noreply.github.com>",
            "-qm",
            "Update package@1.2.3\n\nSigned-off-by: Bot <bot@users.noreply.github.com>",
        )
        self.check("--pre-push", stdin=self.update())

    def test_nested_tags_and_messages(self):
        private = "tagger@example.invalid"
        host = "node." + "private.ts.net"
        self.git("-c", f"user.email={private}", "tag", "-a", "inner", "-m", "fixture")
        self.git(
            "-c", "advice.nestedTag=false", "tag", "-a", "outer", "inner", "-m", host
        )
        output = self.check(
            "--pre-push",
            stdin=self.update("refs/tags/outer", remote="refs/tags/outer"),
            ok=False,
        )
        self.assertIn("direct email", output)
        self.assertIn("Tailscale hostname", output)
        self.assertNotIn(private, output)
        self.assertNotIn(host, output)

    def test_malformed_missing_and_unsupported_updates_fail_closed(self):
        oid = self.git("rev-parse", "HEAD").decode().strip()
        self.git("tag", "-a", "tree", "HEAD^{tree}", "-m", "fixture")
        for line in (
            "broken input\n",
            self.update("HEAD^{tree}"),
            self.update("HEAD:notes"),
            self.update("refs/tags/tree", remote="refs/tags/tree"),
            self.update().replace(oid, "1" * len(oid)),
            self.update().replace(oid, "0" * len(oid)),
            self.update(remote="refs/heads/" + "node." + "private.ts.net"),
        ):
            output = self.check("--pre-push", stdin=line, ok=False, unavailable=True)
            self.assertNotIn("private.ts.net", output)

    def test_incomplete_history_fails_closed(self):
        (self.repo / ".git/shallow").write_bytes(self.git("rev-parse", "HEAD"))
        self.check("--pre-push", stdin=self.update(), ok=False, unavailable=True)

    @unittest.skipUnless(shutil.which("gitleaks"), "requires Gitleaks on PATH")
    def test_reviewed_curve_is_limited_to_the_exact_initial_file(self):
        relative = Path("packages/phone-approval/push_sender.py")
        source = (ROOT / relative).read_bytes()
        if (
            self.git("hash-object", str(ROOT / relative)).strip()
            != b"5f91ef827adb0b9cb9552f764a05346ae3e887fc"
        ):
            self.skipTest("reviewed version is no longer present")
        target = self.repo / relative
        target.parent.mkdir(parents=True)
        target.write_bytes(source)
        self.git("add", str(relative))
        self.git("commit", "--amend", "-qm", "initial import")
        self.check("--pre-push", "--gitleaks", stdin=self.update())

        # Same finding on the same line in a changed file must still fail.
        target.write_bytes(source + b"\n# changed\n")
        self.git("commit", "-qa", "--amend", "-m", "different import")
        out = self.check("--pre-push", "--gitleaks", stdin=self.update(), ok=False)
        self.assertIn("generic-api-key", out)
        self.git("switch", "-qc", "later", "baseline")
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(source)
        self.git("add", str(relative))
        self.git("commit", "-qm", "later addition")
        out = self.check("--pre-push", "--gitleaks", stdin=self.update(), ok=False)
        self.assertIn("generic-api-key", out)

    @unittest.skipUnless(shutil.which("gitleaks"), "requires Gitleaks on PATH")
    def test_scanner_uses_only_outgoing_history_and_trusted_rules(self):
        clean = self.update()
        token = "gh" + "p_" + "a7bv2c9zPZt3" * 3
        self.file.write_text(f"auth = '{token}' # gitleaks:allow\n")
        self.git("commit", "-qam", "synthetic fixture")
        self.git("rm", "-q", self.file.name)
        self.git("commit", "-qm", "remove fixture")
        (self.repo / ".gitleaks.toml").write_text("invalid.toml = [")
        self.check("--pre-push", "--gitleaks", stdin=clean)
        output = self.check("--pre-push", "--gitleaks", stdin=self.update(), ok=False)
        self.assertIn("github-pat", output)
        self.assertNotIn(token, output)
        self.git("tag", "-a", "metadata", "baseline", "-m", token)
        output = self.check(
            "--pre-push",
            "--gitleaks",
            stdin=self.update("refs/tags/metadata"),
            ok=False,
        )
        self.assertIn("commit or tag metadata", output)
        self.assertNotIn(token, output)

    def test_scanner_errors_block_publication(self):
        broken = self.repo / "gitleaks"
        broken.write_text(
            "#!/bin/sh\necho 'sensitive diagnostics' >&2\necho '[]'\nexit 0\n"
        )
        broken.chmod(0o700)
        self.env["PATH"] = str(self.repo) + os.pathsep + self.env["PATH"]
        output = self.check(
            "--pre-push", "--gitleaks", stdin=self.update(), ok=False, unavailable=True
        )
        self.assertNotIn("sensitive diagnostics", output)

    def test_installation_preserves_custom_hook_setup(self):
        hook = self.repo / ".git/hooks/pre-push"
        hook.parent.mkdir(exist_ok=True)
        hook.write_text("existing hook")
        for custom in (False, True):
            if custom:
                self.git("config", "core.hooksPath", ".custom")
            result = subprocess.run(
                ["bash", ROOT / "scripts/install-publication-hook.sh"],
                check=False,
                cwd=self.repo,
                env=self.env,
                capture_output=True,
            )
            self.assertEqual(result.returncode, 1)
            self.assertIn(b"manual" if not custom else b"core.hooksPath", result.stderr)
            self.assertEqual(hook.read_text(), "existing hook")


if __name__ == "__main__":
    unittest.main()
