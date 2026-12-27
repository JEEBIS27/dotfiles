"""Request a specific action, with an optional short-lived local QR display."""

import argparse
import contextlib
import json
import os
import subprocess
import sys
import time
from pathlib import Path

import provenance
from auth_signal import AuthSignal
from phone_rpc import call

BIN = Path(__file__).resolve().parents[1] / "bin"
SUDO = "/run/wrappers/bin/sudo"
TS = "/run/current-system/sw/bin/tailscale"
TARGET = "unix:/run/tide-phone/serve.sock"


def enable_serve():
    # Do not discard, reconfigure or publicly expose another service.
    cfg = json.loads(
        subprocess.check_output([TS, "serve", "status", "--json"], timeout=10)
    )
    if cfg:
        hosts = list((cfg.get("Web") or {}).values())
        if (
            cfg.get("AllowFunnel")
            or len(hosts) != 1
            or hosts[0].get("Handlers", {}).get("/", {}).get("Proxy") != TARGET
        ):
            raise ValueError("既存の Serve 設定を確認してください")
    else:
        subprocess.run(
            [TS, "serve", "--bg", "--https=443", TARGET],
            check=True,
            timeout=20,
            stdout=subprocess.DEVNULL,
        )


def privileged(op):
    if os.geteuid() != 0:
        raise PermissionError()
    if op == "register":
        enable_serve()
    response = call({"op": op})
    print(json.dumps(response))


def admin(op):
    # Only the local setup and removal use the ordinary interactive sudo path.
    return json.loads(
        subprocess.check_output(
            [SUDO, "--", str(BIN / "tide-phone-admin"), op], timeout=300
        )
    )


def follow(reply, qr, operation):
    signal = AuthSignal("phone", operation)
    child = None
    job = reply["id"]
    print(reply["title"], *reply["details"], sep="\n", flush=True)
    try:
        if qr:
            child = subprocess.Popen(
                [str(BIN / "tide-phone-display")],
                stdin=subprocess.PIPE,
                stdout=subprocess.DEVNULL,
                text=True,
            )
            child.stdin.write(reply.pop("url") + "\n")
            child.stdin.flush()
        signal.update("waiting")
        running = False
        while True:
            state = call({"op": "poll", "id": job})
            if not state.get("ok"):
                raise ValueError("依頼が終了しました")
            phase = state["phase"]
            if phase in ("register", "pending"):
                if child and child.poll() is not None:
                    raise ValueError("QR 画面が閉じられました")
            elif phase == "running":
                signal.update("processing")
                if not running:
                    print("承認済み。実行中です。", flush=True)
                    running = True
            else:
                ok = phase == "complete"
                text = state["message"] or {
                    "complete": "スマホを登録しました",
                    "expired": "承認期限切れ",
                    "denied": "承認を中止しました",
                }.get(phase, "承認できませんでした")
                print(text, flush=True)
                signal.update(
                    {
                        "complete": "success",
                        "expired": "expired",
                        "denied": "cancelled",
                    }.get(phase, "failure")
                )
                return 0 if ok else 1
            time.sleep(1)
    except KeyboardInterrupt:
        signal.update("cancelled")
        raise
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        signal.update("interrupted")
        raise
    finally:
        signal.close()
        if child:
            with contextlib.suppress(OSError):
                child.stdin.close()
        with contextlib.suppress(OSError, ValueError):
            call({"op": "cancel", "id": job})


def main():
    parser = argparse.ArgumentParser(prog="tide-phone", description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    for cmd in ("pair", "revoke", "status", "notifications"):
        commands.add_parser(cmd)
    for cmd in ("verify", "switch"):
        sub = commands.add_parser(cmd)
        sub.add_argument("--qr", action="store_true", help="Show a local one-use link")
        if cmd == "switch":
            sub.add_argument("system", type=Path)
            sub.add_argument("lock", type=Path)
    commands.add_parser("lock")
    commands.add_parser("unlock").add_argument(
        "minutes", type=int, choices=(5, 15, 30), nargs="?", default=5
    )
    commands.add_parser("awake").add_argument(
        "minutes", type=int, choices=(0, 30, 60, -1)
    )
    args = parser.parse_args()
    if args.command in ("pair", "revoke"):
        reply = admin("register" if args.command == "pair" else "revoke")
    elif args.command in ("status", "notifications"):
        reply = call({"op": "status"})
    else:
        req = {"op": "request", "kind": args.command}
        if args.command in ("lock", "unlock", "awake"):
            req["minutes"] = getattr(args, "minutes", 0)
        if args.command == "switch":
            req.update(
                system=str(args.system.resolve(strict=True)),
                lock=str(args.lock.resolve(strict=True)),
                evidence=provenance.prepare(args.lock.resolve(strict=True)),
            )
        reply = call(req)
    if not reply.get("ok"):
        print(
            reply.get(
                "error", "Tailscale の接続、HTTPS 設定、依頼内容を確認してください。"
            ),
            file=sys.stderr,
        )
        return 1
    if args.command == "notifications":
        if not reply.get("notifications"):
            print("通知オフ")
        else:
            print("通知オン", reply.get("delivery", "idle"))
        return 0
    if args.command == "status":
        state = "未登録"
        if reply["paired"]:
            state = (
                "登録済み・端末固定済み"
                if reply.get("deviceBound")
                else "登録済み・端末固定待ち"
            )
        print(state, reply["phase"])
        if reply["phase"] == "error" and reply.get("message"):
            print(reply["message"])
        return 0
    if args.command == "revoke":
        print("PC から登録情報を削除しました。")
        return 0
    return follow(
        reply, args.command == "pair" or getattr(args, "qr", False), args.command
    )


if __name__ == "__main__":
    try:
        if sys.argv[1:] in (["--admin", "register"], ["--admin", "revoke"]):
            privileged(sys.argv[2])
        else:
            sys.exit(main())
    except (
        OSError,
        ValueError,
        KeyError,
        subprocess.SubprocessError,
        KeyboardInterrupt,
    ):
        sys.exit("依頼を完了できませんでした。接続と登録状態を確認してください。")
