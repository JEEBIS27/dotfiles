"""One local NixOS activation, using ordinary sudo with a desktop askpass."""

import argparse
import hashlib
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

import operations
import provenance
import telemetry
from auth_signal import AuthSignal

PROGRAM = Path(__file__).resolve().parents[1] / "bin/tide-pc"
READY = b"tide-pc:applying\n"


def snapshot(op):
    """Bind the immutable paths and the pre-approval host to this invocation."""
    fields = [
        op.current,
        op.system,
        op.lock,
        op.original,
        [(name, digest.hex()) for name, digest in op.host],
    ]
    return hashlib.sha256(json.dumps(fields).encode()).hexdigest()


def apply(system, lock, expected):
    # This is a normal sudo target with no setuid bit, rule or service.
    # Never evaluate user-controlled sources in the privileged process.
    if os.geteuid() != 0:
        raise PermissionError()
    evidence = sys.stdin.buffer.readline(45000).decode("ascii").rstrip("\n")
    op = operations.describe("switch", system, lock, evidence)
    if snapshot(op) != expected:
        raise ValueError("Host changed")
    sys.stdout.buffer.write(READY)
    sys.stdout.flush()
    os.dup2(2, 1)
    print(operations.apply_switch(op), flush=True)
    return 0


def require_desktop():
    if not os.environ.get("WAYLAND_DISPLAY") or telemetry.locked() is not False:
        raise ValueError("Unlock the local session")


def verify():
    require_desktop()
    signal = AuthSignal("pc", "verify")
    signal.update("waiting")
    try:
        probe = subprocess.run(
            [operations.SUDO, "-k", "-A", "--", operations.BIN + "id", "-u"],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            env=dict(os.environ, SUDO_ASKPASS=os.environ["TIDE_PC_PROBE"]),
            timeout=300,
            check=False,
        )
        if probe.returncode or probe.stdout.strip() != b"0":
            signal.update("failure")
            return 1
        signal.update("success")
        print("sudo の実行結果は UID 0 でした")
        return 0
    finally:
        signal.close()


def authorize(op, revision):
    require_desktop()
    env = dict(
        os.environ,
        SUDO_ASKPASS=os.environ["TIDE_PC_ASKPASS"],
        TIDE_AUTH_REVISION=revision[:10],
        TIDE_AUTH_SYSTEM=Path(op.system).name[:32],
    )
    command = [
        operations.SUDO,
        "-k",
        "-A",
        "--",
        str(PROGRAM),
        "--apply",
        op.system,
        op.lock,
        snapshot(op),
    ]
    signal = AuthSignal("pc", "switch")
    signal.update("waiting")
    try:
        # stdin carries Git evidence only. sudo calls the immutable askpass
        # itself and reads its separate descriptor. Never request sudo -S.
        with subprocess.Popen(
            command, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE
        ) as process:
            try:
                process.stdin.write(op.evidence.encode("ascii") + b"\n")
                process.stdin.close()
            except BrokenPipeError:
                pass
            started = process.stdout.readline(128) == READY
            if started:
                signal.update("processing")
            result = process.wait()
        if started and result == 0:
            if (
                str(operations.CURRENT.resolve(strict=True)) == op.system
                and operations.read_lock(operations.HOST_LOCK)
                == Path(op.lock).read_bytes()
            ):
                signal.update("success")
                return 0
            signal.update("interrupted")
        else:
            signal.update("failure")
        return 1
    finally:
        signal.close()


def main():
    if len(sys.argv) == 5 and sys.argv[1] == "--apply":
        return apply(*sys.argv[2:])
    parser = argparse.ArgumentParser(prog="tide-pc", description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("verify", help="Run id -u once via the local sudo dialog")
    switch = commands.add_parser("switch")
    switch.add_argument("system", type=Path)
    switch.add_argument("lock", type=Path)
    args = parser.parse_args()
    if os.geteuid() == 0:
        parser.error("通常ユーザーで実行してください。")
    if args.action == "verify":
        return verify()
    system = str(args.system.resolve(strict=True))
    lock = args.lock.resolve(strict=True)
    evidence = provenance.prepare(lock)
    op = operations.describe("switch", system, str(lock), evidence)
    rev = operations.revision(json.loads(lock.read_bytes())["nodes"])
    print("反映前に構成を照合しています。", rev, system, sep="\n", flush=True)
    with tempfile.TemporaryDirectory() as tmp:
        provenance.evaluate(system, lock, evidence, Path(tmp))
    if (
        provenance.prepare(lock) != evidence
        or operations.describe("switch", system, str(lock), evidence) != op
    ):
        raise ValueError("Source or host changed")
    return authorize(op, rev)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except operations.SwitchFailure as error:
        sys.exit(error.message)
    except provenance.EvaluationError as error:
        sys.exit(operations.SwitchFailure(error.args[0]).message)
    except (OSError, KeyError, ValueError, TypeError, subprocess.SubprocessError):
        sys.exit(
            "PCでの照合または認証に失敗しました。反映先と画面ロックを確認してください。"
        )
