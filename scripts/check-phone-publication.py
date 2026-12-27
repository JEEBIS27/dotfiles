"""Check staged files and Git history, or only the objects selected for push."""

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

PRIVATE_PATH = re.compile(
    rb"^(?:secrets|local)/|(?:^|/)(?:\.codex-attachments/|var/lib/(?:tide-phone(?:-push)?|tailscale)/"
    rb"|\.env(?:$|\.(?!(?:example|sample|template)$))|\.netrc$|[^/]+\.bundle$"
    rb"|(?:credential\.json|vapid\.der|tailscaled\.state)(?:[.~]|$))",
    re.IGNORECASE,
)
RULES = {
    # The test suite uses desktop.example.ts.net and short dummy subscriptions.
    "Tailscale hostname": rb"\b[a-z0-9-]{1,63}\.(?!example\.ts\.net\b)[a-z0-9-]{1,63}\.ts\.net\b",
    "Tailscale key": rb"\btskey-[a-z]+-[a-z0-9_-]{12,}",
    "approval link": rb"/#[a-z0-9_-]{40,}",
    "push subscription": rb"fcm\.googleapis\.com/(?:wp|fcm/send)/[a-z0-9_:-]{20,}",
    "browser credential": rb"""(?:__Host-tide=|["'](?:cookie|credential_id)["']\s*:\s*["'])[a-z0-9_-]{22,}""",
    "private key": rb"-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----",
}
PATTERNS = {name: re.compile(rule, re.IGNORECASE) for name, rule in RULES.items()}


# Publication uses the real object graph, independent of local history views.
GIT_ENV = {
    **os.environ,
    "GIT_NO_REPLACE_OBJECTS": "1",
    "GIT_GRAFT_FILE": os.devnull,
    "GIT_NO_LAZY_FETCH": "1",
}
NOREPLY = re.compile(
    rb"(?:[^<>\s@]+@users\.noreply\.github\.com|noreply@github\.com)", re.IGNORECASE
)
EMAIL = re.compile(rb"""[^\s<>()@,;:]+@[a-z0-9_-]+(?:\.[a-z0-9_-]+)*""", re.IGNORECASE)


def direct_address(data):
    # Restrict this policy to Git identities and messages, not sample addresses
    # in the source tree. Handle trailers with and without angle brackets.
    header, _, message = data.partition(b"\n\n")
    identities = [
        line
        for line in header.splitlines()
        if line.startswith((b"author ", b"committer ", b"tagger "))
    ]
    for line in [*identities, *message.splitlines()]:
        for address in EMAIL.findall(line):
            if NOREPLY.fullmatch(address):
                continue
            # Do not mistake ordinary package@version prose for contact data.
            if (
                line in identities
                or b"<" in line
                or re.search(rb"\.[a-z][a-z0-9-]*$", address, re.IGNORECASE)
            ):
                return True
    return False


def git(*args, data=b""):
    return subprocess.check_output(
        ["git", *args], stderr=subprocess.DEVNULL, env=GIT_ENV, input=data
    ).strip(b"\n")


def outgoing(lines):
    """Use object IDs from Git, never the checkout or the advertised remote base."""
    length = {b"sha1": 40, b"sha256": 64}[git("rev-parse", "--show-object-format")]
    zeros = b"0" * length

    def valid(oid):
        return len(oid) == length and re.fullmatch(rb"[0-9a-f]+", oid)

    commits, tags = set(), set()
    for line in lines:
        local, oid, remote, old = line.removesuffix(b"\n").split(b" ")
        if not local or not valid(oid) or not valid(old):
            raise ValueError("Invalid ref update")
        if not remote.startswith(b"refs/"):
            raise ValueError("Invalid ref update")
        git("check-ref-format", remote)
        if local == b"(delete)" and oid == zeros:
            continue
        if local == b"(delete)" or oid == zeros:
            raise ValueError("Invalid deletion")
        if EMAIL.search(remote) or any(p.search(remote) for p in PATTERNS.values()):
            raise ValueError("Private ref name")
        # Tag objects have their own messages and tagger identities. A tag may
        # itself refer to another tag, so peeling straight to a commit loses data.
        while oid not in commits and oid not in tags:
            kind = git("cat-file", "-t", oid)
            if kind == b"commit":
                commits.add(oid)
            elif kind == b"tag":
                tags.add(oid)
                oid = (
                    git("cat-file", "tag", oid)
                    .split(b"\n", 1)[0]
                    .removeprefix(b"object ")
                )
                if not valid(oid):
                    raise ValueError("Invalid tag")
            else:
                raise ValueError("Expected a commit or tag")
    return commits, tags


def snapshots(all_history, updates):
    if updates is not None:
        commits, tags = updates
        if not commits:
            return
        for oid in tags:
            yield oid, None
        revisions = b"\n".join(commits)
    else:
        # A repo without an upstream may be published for the first time.
        revisions = b"HEAD"
        if not all_history:
            try:
                revisions = git("rev-parse", "--verify", "@{u}") + b"..HEAD"
            except subprocess.CalledProcessError:
                pass
        yield b"index", git("ls-files", "--stage", "--full-name", "-z", "--", ":/")
    if git("rev-parse", "--is-shallow-repository") != b"false":
        raise ValueError("Full history unavailable")
    for commit in git("rev-list", "--stdin", data=revisions + b"\n").splitlines():
        yield commit, git("ls-tree", "--full-tree", "-rz", commit)


def reviewed_findings(tips):
    # Gitleaks mistakes the EC curve type for a key. Pin the exact file,
    # path, mode, rule and line, and only ignore it in an initial import.
    path = b"packages/phone-approval/push_sender.py"
    entry = b"100644 blob 5f91ef827adb0b9cb9552f764a05346ae3e887fc\t" + path
    roots = git("rev-list", "--max-parents=0", "--stdin", data=b"\n".join(tips) + b"\n")
    for root in roots.splitlines():
        if git("ls-tree", "--full-tree", root, "--", path) == entry:
            yield root + b":" + path + b":generic-api-key:61\n"


def scan_secrets(tips, metadata):
    """Scan the outgoing history even if the checkout supplies its own exclusions."""
    if not tips:
        return 0
    with tempfile.TemporaryDirectory() as directory:
        config = Path(directory) / "defaults.toml"
        config.write_text("[extend]\nuseDefault = true\n")
        ignore = Path(directory) / ".gitleaksignore"
        ignore.write_bytes(b"".join(reviewed_findings(tips)))
        flags = [
            "--config",
            config,
            "--gitleaks-ignore-path",
            ignore,
            "--ignore-gitleaks-allow",
            "--no-color",
            "--no-banner",
            "--log-level=error",
            "--redact=100",
            "--max-decode-depth=5",
            "--max-archive-depth=3",
            "--exit-code=11",
            "--report-format=json",
            "--report-path=-",
        ]

        def scan(mode, *args, data=b""):
            result = subprocess.run(
                ["gitleaks", mode, *flags, *args],
                check=False,
                input=data,
                capture_output=True,
                # An existing graft file (even /dev/null) makes Git emit a
                # warning that can interrupt the scanner's Git subprocess.
                env={**GIT_ENV, "GIT_GRAFT_FILE": str(Path(directory) / "no-grafts")},
            )
            # Gitleaks may return success on a Git subprocess error.
            if result.stderr or result.returncode not in (0, 11):
                raise ValueError("Secret scan incomplete")
            report = json.loads(result.stdout)
            if not isinstance(report, list) or bool(report) != (
                result.returncode == 11
            ):
                raise ValueError("Invalid secret scan report")
            return report

        # Git diff scanning does not cover commit and annotated tag messages.
        messages = scan("stdin", data=b"\n".join(metadata))
        if messages:
            print(
                f"Gitleaks: {len(messages)} warnings in commit or tag metadata",
                file=sys.stderr,
            )
            return 1
        revisions = " ".join(oid.decode("ascii") for oid in sorted(tips))
        report = scan(
            "git",
            f"--log-opts=--no-ext-diff --no-textconv --full-history -m {revisions} --",
        )
    print(f"Gitleaks: {len(report)} warnings")
    for item in report:
        oid, rule = item["Commit"], item["RuleID"]
        if not re.fullmatch(r"[0-9a-f]{40,64}", oid) or not re.fullmatch(
            r"[\w.-]+", rule
        ):
            raise ValueError("Unexpected finding")
        print(f"{oid[:12]} ({rule})", file=sys.stderr)
    return int(bool(report))


def check(all_history, lines=None, gitleaks=False):
    findings = set()
    objects = {}
    private = {}
    metadata = []
    commits = 0
    updates = outgoing(lines) if lines is not None else None
    for ref, entries in snapshots(all_history, updates):
        if entries is None:
            objects[ref] = (ref, b"<annotated tag>")
            continue
        if ref != b"index":
            objects[ref] = (ref, b"<commit message>")
            commits += 1
        for entry in entries.split(b"\0"):
            if not entry:
                continue
            fields, path = entry.split(b"\t", 1)
            mode, middle, last = fields.split()
            if ref == b"index" and last != b"0":
                raise ValueError("Unmerged index")
            if path not in private:
                private[path] = bool(PRIVATE_PATH.search(path)) or any(
                    pattern.search(path) for pattern in PATTERNS.values()
                )
                if private[path]:
                    findings.add((ref, b"<private path>", "private path"))
            if mode != b"160000" and not private[path]:
                oid = middle if ref == b"index" else last
                objects.setdefault(oid, (ref, b"<file " + oid[:12] + b">"))

    # Reading immutable Git objects also sees a file deleted in a later commit.
    with subprocess.Popen(
        ["git", "cat-file", "--batch"],
        env=GIT_ENV,
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    ) as batch:
        for oid, (ref, path) in objects.items():
            batch.stdin.write(oid + b"\n")
            batch.stdin.flush()
            found, kind, size = batch.stdout.readline().split()
            if found != oid or kind not in (b"blob", b"commit", b"tag"):
                raise ValueError("Unexpected Git object")
            data = batch.stdout.read(int(size))
            if len(data) != int(size) or batch.stdout.read(1) != b"\n":
                raise ValueError("Incomplete Git object")
            if kind in (b"commit", b"tag"):
                if direct_address(data):
                    findings.add((ref, path, "direct email address"))
                if gitleaks:
                    metadata.append(data)
            for name, pattern in PATTERNS.items():
                if pattern.search(data):
                    findings.add((ref, path, name))
        batch.stdin.close()
        if batch.wait():
            raise ValueError("Incomplete Git history")

    scope = "index + " if lines is None else "pre-push "
    print(
        f"Jeebis Remote: {scope}{commits} commits, {len(objects)} unique objects, {len(findings)} warnings"
    )
    for ref, path, reason in sorted(findings):
        print(f"{ref[:12].decode()} {path!r} ({reason})", file=sys.stderr)
    if findings:
        return 1
    return scan_secrets(updates[0], metadata) if gitleaks else 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--gitleaks", action="store_true", help="also scan push diffs with Gitleaks"
    )
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument(
        "--pre-push", action="store_true", help="read Git pre-push updates from stdin"
    )
    mode.add_argument(
        "--all-history",
        action="store_true",
        help="check all commits reachable from HEAD",
    )
    try:
        args = parser.parse_args()
        if args.gitleaks and not args.pre_push:
            parser.error("--gitleaks requires --pre-push")
        sys.exit(
            check(
                args.all_history,
                sys.stdin.buffer if args.pre_push else None,
                args.gitleaks,
            )
        )
    except (KeyError, TypeError, ValueError, OSError, subprocess.CalledProcessError):
        sys.exit(
            "Unable to check all Git objects. Check the refs, complete history and scanner installation."
        )
