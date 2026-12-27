"""Independent, unprivileged evaluation of the exact source approved on Android."""

import base64
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

BIN = "/run/current-system/sw/bin/"
HOST = Path("/etc/nixos")
REPO = Path("/home/jeebis/dotfiles")
SRI = re.compile(r"sha256-[A-Za-z0-9+/]{43}=")

# systemd-run --wait relays the isolated verifier's exit status. No diagnostic
# text, source data or URLs cross this boundary.
EVAL_FAILED, FETCH_FAILED, OUTPUT_MISMATCH, EVAL_TIMEOUT = 30, 31, 32, 33


class EvaluationError(ValueError):
    pass


def transient_fetch(stderr):
    # Ignore warnings from earlier downloads that eventually succeeded. Git's
    # transport error may be followed by a fatal and a Nix process wrapper.
    errors = re.findall(rb"(?m)^\s*(?:error|fatal): (.*)", stderr[-16384:])
    if not errors:
        return False
    last = errors[-1]
    if b"git" in last and b"failed with exit code" in last:
        errors.pop()
    if errors and errors[-1].startswith(
        (b"expected flush after ref listing", b"the remote end hung up unexpectedly")
    ):
        errors.pop()
    if not errors:
        return False
    last = errors[-1]
    return bool(
        re.match(rb"RPC failed; curl (?:6|7|18|28|52|55|56|92) ", last)
        or (
            last.startswith((b"unable to download ", b"unable to access "))
            and re.search(
                rb"HTTP error (?:429|502|503|504)\b|Could not resolve host|"
                rb"Connection reset by peer|Timeout was reached|Connection timed out",
                last,
            )
        )
    )


def evaluate_output(*argv):
    # Retry only the read-only Nix query against the same snapshot. Both
    # attempts share the original budget and the same isolated fetch cache.
    deadline = time.monotonic() + 1140
    for attempt in range(2):
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise EvaluationError(EVAL_TIMEOUT)
        try:
            result = subprocess.run(
                argv, input=b"", capture_output=True, timeout=remaining, check=False
            )
        except subprocess.TimeoutExpired:
            raise EvaluationError(EVAL_TIMEOUT) from None
        if result.returncode == 0:
            return result.stdout.strip().decode("ascii")
        if result.returncode != 1 or not transient_fetch(result.stderr):
            raise EvaluationError(EVAL_FAILED)
        if attempt:
            raise EvaluationError(FETCH_FAILED)
        if time.monotonic() + 1 >= deadline:
            raise EvaluationError(EVAL_TIMEOUT)
        time.sleep(1)


def pin(locked):
    if (
        not isinstance(locked, dict)
        or set(locked)
        != {"url", "type", "ref", "rev", "narHash", "lastModified", "revCount"}
        or locked["type"] != "git"
        or locked["url"] != REPO.as_uri()
        or locked["ref"] != "refs/heads/develop"
        or not re.fullmatch("[0-9a-f]{40}", locked["rev"])
        or not SRI.fullmatch(locked["narHash"])
        or any(
            type(locked[k]) is not int or locked[k] < 0
            for k in ("revCount", "lastModified")
        )
    ):
        raise ValueError("Unexpected dotfiles pin")
    return locked


def output(*argv, data=None, timeout=45):
    return (
        subprocess.run(
            argv,
            input=data if data is not None else b"",
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=timeout,
        )
        .stdout.strip()
        .decode("ascii")
    )


def prepare(lock):
    """Desktop side only. Materialize Git-tracked sources and send the commit locally."""
    locked = pin(json.loads(lock.read_bytes())["nodes"]["dotfiles"]["locked"])
    git = [BIN + "git", "--no-replace-objects", "-C", str(REPO)]
    rev = locked["rev"]
    if output(*git, "rev-parse", "--verify", "refs/heads/develop") != rev:
        raise ValueError("Not the local develop tip")
    raw = subprocess.check_output([*git, "cat-file", "commit", rev], timeout=8)
    if not 1 <= len(raw) <= 32768:
        raise ValueError("Unexpected commit size")
    source = json.loads(
        output(
            BIN + "nix",
            "flake",
            "prefetch",
            "--offline",
            "--json",
            "git+" + locked["url"] + "?ref=refs/heads/develop&rev=" + rev,
        )
    )
    if source["hash"] != locked["narHash"]:
        raise ValueError("Unexpected Git source")
    return base64.b64encode(raw).decode("ascii")


def check_tree(source, evidence, revision, work):
    # Only Git's immutable object format is used. No checkout or project hooks.
    commit = base64.b64decode(evidence, validate=True)
    if not 1 <= len(commit) <= 32768:
        raise ValueError("Unexpected commit size")
    for folder, dirs, files in os.walk(source):
        # Git does not track empty directories or its own administrative data.
        # Keep the accepted layout identical to a clean checkout.
        if (not dirs and not files) or {".git", ".gitattributes"}.intersection(
            dirs + files
        ):
            raise ValueError("Unsupported source layout")
        if any((Path(folder) / name).is_symlink() for name in dirs + files):
            raise ValueError("Symlinks are not used by this configuration")
    git = BIN + "git"
    if output(git, "hash-object", "-t", "commit", "--stdin", data=commit) != revision:
        raise ValueError("Commit mismatch")
    tree = commit.split(b"\n", 1)[0].decode("ascii")
    objects = work / "objects"
    output(git, "init", "-q", "--template=", str(objects))
    args = [git, "--git-dir=" + str(objects / ".git"), "--work-tree=" + str(source)]
    output(*args, "add", "-f", "-A")
    if "tree " + output(*args, "write-tree") != tree:
        raise ValueError("Tree mismatch")


def evaluate(system, lock, evidence, work):
    config = json.loads(lock.read_bytes())
    node = config["nodes"]["dotfiles"]
    locked = pin(node["locked"])
    nix = BIN + "nix"
    digest = output(nix, "hash", "convert", "--to", "nix32", locked["narHash"])
    source = Path(
        output(
            BIN + "nix-store",
            "--print-fixed-path",
            "--recursive",
            "sha256",
            digest,
            "source",
        )
    )
    if (
        not source.is_dir()
        or source.is_symlink()
        or output(nix, "hash", "path", str(source)) != locked["narHash"]
    ):
        raise ValueError("Missing exact source")
    check_tree(source, evidence, locked["rev"], work)
    # The isolated evaluator cannot read the user's home. Substitute only
    # the verified store snapshot and retain every other host input.
    snapshot = work / "host"
    snapshot.mkdir()
    for path in HOST.glob("*.nix"):
        if path.is_symlink() or not path.is_file():
            raise ValueError("Unexpected host file")
        shutil.copyfile(path, snapshot / path.name)
    node["locked"] = {"type": "path", "path": str(source), "narHash": locked["narHash"]}
    (snapshot / "flake.lock").write_text(json.dumps(config))
    actual = evaluate_output(
        nix,
        "eval",
        "--offline",
        "--no-eval-cache",
        "--no-accept-flake-config",
        "--no-write-lock-file",
        "--no-update-lock-file",
        "--option",
        "max-jobs",
        "0",
        "--raw",
        f"path:{snapshot}#nixosConfigurations.jeebis.config.system.build.toplevel.outPath",
    )
    if actual != system:
        raise EvaluationError(OUTPUT_MISMATCH)
    output(BIN + "nix-store", "--check-validity", system, str(lock))


def verify(system, lock, evidence):
    """Run only after approval, outside the web and verifier processes."""
    subprocess.run(
        [
            BIN + "systemd-run",
            "--wait",
            "--pipe",
            "--collect",
            "--quiet",
            "--unit=tide-phone-evaluate",
            "--service-type=exec",
            "-p",
            "DynamicUser=yes",
            "-p",
            "CacheDirectory=tide-phone-evaluate",
            "-p",
            "CacheDirectoryMode=0700",
            "-p",
            "PrivateTmp=yes",
            "-p",
            "ProtectHome=yes",
            "-p",
            "ProtectSystem=strict",
            "-p",
            "NoNewPrivileges=yes",
            "-p",
            "PrivateDevices=yes",
            "-p",
            "CapabilityBoundingSet=",
            "-p",
            "LimitCORE=0",
            "-p",
            "UMask=0077",
            "-p",
            "MemoryMax=35%",
            "-p",
            "TasksMax=128",
            "-p",
            "RuntimeMaxSec=1200",
            sys.executable,
            "-IB",
            str(Path(__file__).resolve()),
            system,
            lock,
        ],
        input=evidence.encode("ascii"),
        timeout=1220,
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


if __name__ == "__main__":
    if not os.geteuid() or len(sys.argv) != 3:
        sys.exit(1)
    with tempfile.TemporaryDirectory() as root:
        os.chdir(root)
        os.environ.update(
            HOME=root,
            XDG_CONFIG_HOME=root,
            GIT_CONFIG_NOSYSTEM="1",
            XDG_CACHE_HOME=os.getenv("CACHE_DIRECTORY", root),
            PATH=BIN,
            GIT_TERMINAL_PROMPT="0",
            NIX_REMOTE="daemon",
        )
        try:
            evaluate(sys.argv[1], Path(sys.argv[2]), sys.stdin.read(45000), Path(root))
        except EvaluationError as error:
            sys.exit(error.args[0])
