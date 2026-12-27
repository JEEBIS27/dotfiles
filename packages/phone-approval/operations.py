"""Immutable operations offered for phone approval. No shells or caller-supplied command lines."""

import hashlib
import json
import os
import re
import subprocess
from dataclasses import dataclass, field
from pathlib import Path
from typing import ClassVar

import provenance

CURRENT = Path("/run/current-system")
HOST_LOCK = Path("/etc/nixos/flake.lock")
STORE = "/nix/store/[0-9a-df-np-sv-z]{32}-"
SYSTEM = re.compile(STORE + r"nixos-system-[a-zA-Z0-9._+-]{1,150}")
LOCK = re.compile(STORE + r"flake[.]lock")
SUDO = "/run/wrappers/bin/sudo"
BIN = "/run/current-system/sw/bin/"


class SwitchFailure(ValueError):
    # These are the only switch diagnostics shared with the desktop and phone.
    messages: ClassVar = {
        provenance.EVAL_FAILED: "Nix の再評価に失敗しました。切り替えは開始していません。",
        provenance.FETCH_FAILED: "依存元との通信が再試行後も失敗しました。切り替えは開始していません。",
        provenance.OUTPUT_MISMATCH: "再評価した構成が承認した反映先と一致しないため、切り替えを中止しました。",
        provenance.EVAL_TIMEOUT: "再評価が時間内に終わらず、切り替えを中止しました。",
        "check": "承認した構成を照合できず、切り替えを中止しました。",
        "switch": "NixOS の切り替えに失敗しました。PC で稼働中の構成を確認してください。",
        "sync": "切り替え後の固定先を同期できませんでした。PC で構成を確認してください。",
    }

    def __init__(self, reason):
        self.message = self.messages.get(reason, self.messages["check"])
        super().__init__(self.message)


def read_lock(path):
    if path.is_symlink() or not path.is_file() or path.stat().st_size > 2**20:
        raise ValueError("invalid lock file")
    return path.read_bytes()


def revision(nodes):
    rev = nodes["dotfiles"]["locked"]["rev"]
    if not re.fullmatch("[a-f0-9]{40}", rev):
        raise ValueError("invalid revision")
    return rev


@dataclass(frozen=True)
class Operation:
    kind: str
    title: str
    details: tuple
    current: str
    system: str = ""
    lock: str = ""
    original: str = ""
    evidence: str = field(default="", repr=False)
    host: tuple = ()


def host_fingerprint():
    return tuple(
        (p.name, hashlib.sha256(read_lock(p)).digest())
        for p in sorted(HOST_LOCK.parent.glob("*.nix"))
    )


def describe(kind, system="", lock="", evidence=""):
    current = str(CURRENT.resolve(strict=True))
    if kind == "verify" and not system and not lock and not evidence:
        return Operation(
            "verify",
            "管理者権限の動作確認",
            (
                "sudo で id -u を1回だけ実行します。",
                "結果が 0 なら成功です。設定は変更しません。",
            ),
            current,
        )
    if kind != "switch" or not SYSTEM.fullmatch(system) or not LOCK.fullmatch(lock):
        raise ValueError("unknown operation")
    if not isinstance(evidence, str) or not re.fullmatch(
        r"[a-zA-Z0-9+/]{1,43692}={0,2}", evidence
    ):
        raise ValueError("Missing source evidence")
    dest = Path(system)
    if (
        current == system
        or dest.is_symlink()
        or not (dest / "bin/switch-to-configuration").is_file()
    ):
        raise ValueError("invalid system")
    if not (dest / "etc/os-release").is_file() or not (dest / "system").is_file():
        raise ValueError("not a NixOS closure")
    # Only allow a change of the pinned local dotfiles revision. Display the
    # exact immutable closure as well: a lock file alone does not prove its origin.
    old, new = read_lock(HOST_LOCK), read_lock(Path(lock))
    baseline, candidate = json.loads(old), json.loads(new)
    before, after = revision(baseline["nodes"]), revision(candidate["nodes"])
    del baseline["nodes"]["dotfiles"]["locked"]
    pinned = provenance.pin(candidate["nodes"]["dotfiles"].pop("locked"))
    if baseline != candidate or pinned["rev"] != after:
        raise ValueError("unrelated inputs changed")
    details = (
        "この構成のコードを管理者権限で実行し、起動先を変更します。",
        "承認後にコミットと反映先を再計算し、一致した場合だけ切り替えます。",
        "現在  " + current,
        "反映先  " + system,
        "同期する dotfiles  " + before[:10] + " → " + after,
        "/etc/nixos/flake.lock  ←  " + lock,
    )
    return Operation(
        kind,
        "NixOS の切り替えと固定先の同期",
        details,
        current,
        system,
        lock,
        hashlib.sha256(old).hexdigest(),
        evidence,
        host_fingerprint(),
    )


def execute(op):
    # Invoked only by the already privileged verifier, never by the web worker.
    # The desktop's own sudo timestamp is neither consulted nor refreshed.
    if os.geteuid() != 0:
        raise ValueError("stale approval")
    if op.kind == "verify":
        if describe(op.kind, op.system, op.lock, op.evidence) != op:
            raise ValueError("stale approval")
        out = subprocess.run(
            [SUDO, "-n", "--", BIN + "id", "-u"],
            check=True,
            capture_output=True,
            timeout=8,
        )
        if out.stdout.strip() != b"0":
            raise ValueError("uid mismatch")
        return "sudo の実行結果は UID 0 でした"
    check_switch(op)
    try:
        provenance.verify(op.system, op.lock, op.evidence)
    except subprocess.CalledProcessError as error:
        raise SwitchFailure(error.returncode) from None
    except subprocess.TimeoutExpired:
        raise SwitchFailure(provenance.EVAL_TIMEOUT) from None
    except OSError:
        raise SwitchFailure("check") from None
    return apply_switch(op)


def check_switch(op):
    if os.geteuid() != 0 or op.kind != "switch":
        raise SwitchFailure("check")
    try:
        if describe(op.kind, op.system, op.lock, op.evidence) != op:
            raise ValueError("stale approval")
    except (OSError, ValueError, KeyError, TypeError):
        raise SwitchFailure("check") from None


def apply_switch(op):
    """Apply the already verified target exactly once, under the approved host."""
    check_switch(op)
    stage = "switch"
    try:
        subprocess.run(
            [
                SUDO,
                "-n",
                "--",
                BIN + "nixos-rebuild",
                "switch",
                "--store-path",
                op.system,
                "--no-reexec",
            ],
            check=True,
        )
        if str(CURRENT.resolve(strict=True)) != op.system:
            raise ValueError("unexpected system")
        stage = "sync"
        if (
            host_fingerprint() != op.host
            or hashlib.sha256(read_lock(HOST_LOCK)).hexdigest() != op.original
        ):
            raise ValueError("host changed")
        subprocess.run(
            [SUDO, "-n", "--", BIN + "install", "-m", "644", op.lock, str(HOST_LOCK)],
            check=True,
            timeout=15,
        )
        if read_lock(HOST_LOCK) != read_lock(Path(op.lock)):
            raise ValueError("lock sync failed")
    except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError):
        raise SwitchFailure(stage) from None
    return "切り替えと同期が完了しました"
