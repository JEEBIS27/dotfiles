"""Exercise concurrent callers, agent registrations, hooks and question routing."""
import asyncio
import importlib.util
import json
import os
import shlex
import sys
import tempfile
import tomllib
from pathlib import Path


async def check(binary, directory, handlers):
    env = {**os.environ, "XDG_RUNTIME_DIR": directory, "PATH": os.defpath,
           "DBUS_SESSION_BUS_ADDRESS": f"unix:path={directory}/bus", "NIRI_SOCKET": f"{directory}/niri.sock"}
    env.pop("HC_TERMINAL_ID", None)
    server = await asyncio.create_subprocess_exec(binary, "serve", stdin=-1, stdout=-1, stderr=-1, env=env)
    sock = Path(directory) / "tide-island/activity.sock"

    async def state(predicate):
        async with asyncio.timeout(5):
            while True:
                raw = await server.stdout.readline()
                assert raw, "broker ended"
                msg = json.loads(raw)
                if predicate(msg):
                    return msg

    async def caller(key, **values):
        read, write = await asyncio.open_unix_connection(sock)
        write.write((json.dumps(dict(id=key, **values)) + "\n").encode())
        await write.drain()
        return read, write

    async def send(**fields):
        server.stdin.write((json.dumps(fields) + "\n").encode())
        await server.stdin.drain()

    async def cli(*args, data=None):
        p = await asyncio.create_subprocess_exec(binary, *args, env=env, stdin=-1, stdout=-1)
        out, _ = await p.communicate(data)
        assert p.returncode == 0, args
        return out

    async def hook(provider, event, **fields):
        payload = {"session_id": "same-id", "hook_event_name": event}
        if provider == "antigravity":
            payload = {"conversationId": "same-id", "hookEventName": event}
        payload.update(fields)
        command = shlex.split(handlers[provider][event]["command"])
        assert command[0] == binary
        output = await cli(*command[1:], data=json.dumps(payload).encode())
        assert json.loads(output) == {}, "hooks must never make decisions"

    async def row_for(provider, kind):
        key = "job:ai:" + provider + ":same-id"
        msg = await state(lambda m: any(r["id"] == key and r["kind"] == kind for r in m.get("items", [])))
        assert "not-for-tide" not in json.dumps(msg)
        return next(r for r in msg["items"] if r["id"] == key), msg["items"]

    def has(key):
        return lambda m: any(r["id"] == "job:" + key for r in m.get("items", []))

    try:
        await state(lambda m: "items" in m)
        assert sock.stat().st_mode & 0o777 == 0o600
        await cli("working", "--id", "build", "--title", "Install", "--app", "Installer")
        await cli("progress", "--id", "build", "--title", "Install", "--value", "32")
        first, first_w = await caller("one", op="ask", title="自由文", choices=["続行"])
        msg = await state(has("one"))
        row = msg["items"][0]
        assert row["id"] == "job:one" and msg["items"][1]["value"] == 32
        assert msg["items"][1]["source"]["app"] == "Installer"
        second, second_w = await caller("two", op="ask", title="二つ目", choices=["はい", "いいえ"])
        msg = await state(has("two"))
        r2 = next(r for r in msg["items"] if r["id"] == "job:two")
        for token, answer in ((r2["token"], "wrong request"), (row["token"], " \n  ")):
            await send(op="reply", id=row["id"], token=token, value=answer)
            await state(lambda m: "error" in m)
        answer = "本文です。\n二行目 $HOME と `text`"
        await send(op="reply", id=row["id"], token=row["token"], value=answer)
        assert json.loads(await first.readline()) == {"answer": answer, "type": "text"}
        first_w.close()
        await send(op="reply", id=row["id"], token=row["token"], value=answer)
        await state(lambda m: "error" in m)
        await send(op="reply", id=r2["id"], token=r2["token"], choice=True, value="はい")
        assert json.loads(await second.readline()) == {"answer": "はい", "type": "choice"}
        second_w.close()
        for op in ("reply", "skip"):
            third, third_w = await caller("optional", op="ask", title="Options", choices=["A"])
            item = next(r for r in (await state(has("optional")))["items"] if r["id"] == "job:optional")
            await send(op=op, id=item["id"], token=item["token"], option="A", value="追記")
            expected = {"type":"skipped"} if op == "skip" else {"type":"choice_and_text","option":"A","answer":"追記"}
            assert json.loads(await third.readline()) == expected
            third_w.close()
        _, abandoned = await caller("old", op="ask", title="Cancelled")
        await state(has("old"))
        abandoned.close()
        await state(lambda m: "items" in m and not has("old")(m))

        mcp = await asyncio.create_subprocess_exec(binary, "mcp", stdin=-1, stdout=-1, env=env)
        mcp.stdin.write(b'{"jsonrpc":"2.0","id":1,"method":"tools/list"}\n')
        assert json.loads(await mcp.stdout.readline())["result"]["tools"][0]["name"] == "ask_user"
        mcp.stdin.write(b'{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"ask_user","arguments":{"question":"Which branch?"}}}\n')
        q = (await state(lambda m: any(r["kind"] == "needs" for r in m.get("items", []))))["items"][0]
        await send(op="reply", id=q["id"], token=q["token"], value=answer)
        assert json.loads(await mcp.stdout.readline())["result"]["content"][0]["text"] == answer
        mcp.stdin.close()
        await mcp.wait()
        await cli("hook", "--app", "Codex", data=b'{"hook_event_name":"UserPromptSubmit","session_id":"sample"}')
        start = await state(has("ai:sample"))
        work_started = next(row for row in start["items"] if row["id"] == "job:ai:sample")
        await cli("hook", "--app", "Codex", data=b'{"hook_event_name":"PermissionRequest","session_id":"sample","tool_name":"Bash"}')
        # Let a subsequent hook delimit the snapshots without relying on a sleep.
        await cli("hook", "--app", "Codex", data=b'{"hook_event_name":"PostToolUse","session_id":"sample","tool_name":"Bash"}')

        def still_working(message):
            for activity in message.get("items", []):
                if activity["id"] == "job:ai:sample":
                    assert activity["kind"] == "working", "PermissionRequest alone does not establish a user wait"
                    assert activity["phaseChangedAt"] == work_started["phaseChangedAt"], "Tool hooks must not restart the brief work notice"
                    return activity["body"] == "Bash"
            return False

        await state(still_working)
        await cli("hook", "--app", "Codex", data=b'{"hook_event_name":"UserPromptSubmit","session_id":"sample"}')
        second_turn = await state(has("ai:sample"))
        restarted = next(row for row in second_turn["items"] if row["id"] == "job:ai:sample")
        assert restarted["phaseChangedAt"] > work_started["phaseChangedAt"]
        assert restarted["started"] > work_started["started"]
        await cli("hook", "--app", "Codex", data=b'{"hook_event_name":"Stop","session_id":"sample"}')
        final = await state(lambda m: any(r["kind"] == "done" for r in m.get("items", [])))
        assert final["history"][0]["source"]["app"] == "Codex"
        await send(op="duration", ms=125)
        expired = await state(lambda m: "items" in m and not any(r["kind"] == "done" for r in m["items"]))
        assert any(row["kind"] == "done" for row in expired["history"])
        print("PASS priority, progress, source identity, free text, choices with notes, skip, isolation, cancellation, MCP, Codex lifecycle")
        await send(op="duration", ms=6000)
        await hook("claude", "UserPromptSubmit", prompt="not-for-tide")
        await hook("gemini", "BeforeAgent", prompt="not-for-tide")
        await hook("antigravity", "PreInvocation", lastUserInput="not-for-tide")
        ag, items = await row_for("antigravity", "working")
        assert {r["source"]["app"] for r in items if r["id"].endswith(":same-id")} == {
            "Antigravity", "Claude Code", "Gemini CLI"
        }
        await hook("antigravity", "PreToolUse", toolCall={"name": "run_command", "args": {"CommandLine": "not-for-tide"}})
        action, _ = await row_for("antigravity", "working")
        assert action["body"] == "run_command" and ag["phaseChangedAt"] == action["phaseChangedAt"]
        await hook("antigravity", "Stop", rootConversationId="other-parent", fullyIdle=True)
        await hook("antigravity", "Stop", fullyIdle=False, terminationReason="NO_TOOL_CALL")
        running, _ = await row_for("antigravity", "working")
        assert ag["phaseChangedAt"] == running["phaseChangedAt"]
        await hook("antigravity", "Stop", fullyIdle=True, terminationReason="ERROR", error="not-for-tide")
        error, _ = await row_for("antigravity", "done")
        assert error["failed"]
        await hook("claude", "Notification", notification_type="permission_prompt", message="not-for-tide")
        attention, _ = await row_for("claude", "needs")
        assert not attention["token"], "a native approval cannot be answered from the island"
        await hook("claude", "PostToolUse", tool_name="Bash", tool_response="not-for-tide")
        resumed, _ = await row_for("claude", "working")
        assert resumed["body"] == "Bash"
        await hook("claude", "StopFailure")
        failure, _ = await row_for("claude", "done")
        assert failure["failed"]
        await hook("gemini", "Notification", notification_type="ToolPermission")
        await row_for("gemini", "needs")
        await hook("gemini", "AfterAgent", prompt_response="not-for-tide")
        done, _ = await row_for("gemini", "done")
        assert not done["failed"]
        await hook("gemini", "SessionEnd")
        await hook("claude", "UserPromptSubmit")
        _, items = await row_for("claude", "working")
        assert any(r["id"] == done["id"] and r["kind"] == "done" for r in items)
        await hook("claude", "Interrupt")
        await state(lambda m: "items" in m and not has("ai:claude:same-id")(m))
        await hook("antigravity", "PreInvocation")
        await row_for("antigravity", "working")
        await hook("antigravity", "Stop", terminationReason="USER_CANCELED")
        await state(lambda m: "items" in m and not has("ai:antigravity:same-id")(m))
        await cli("done", "--id", "nix", "--title", "Build failed", "--failed")
        assert (await state(has("nix")))["history"][0]["failed"]
        print("PASS concurrent providers, hook privacy, real waits, resume, failure, background work, interruption and completion")
    finally:
        server.stdin.close()
        await asyncio.wait_for(server.wait(), 5)
    await hook("gemini", "BeforeAgent")
    print("PASS hook succeeds offline")


async def check_herdr(binary, directory):
    """Simulate two terminals, only one of which has a provider hook."""
    hc = Path(directory) / "hc"
    hc.write_text(f"#!{sys.executable}\n" + """
import json, sys, time
if sys.argv[1] == "ls":
    print(json.dumps({"terminals": [{"address": "t1"}, {"address": "t2"}]}))
else:
    status = {"state": "working" if sys.argv[2] == "t1" else "error"}
    print(json.dumps({"status": status, "status_ms": time.time_ns() // 1000000}))
""")
    hc.chmod(0o700)
    env = {**os.environ, "XDG_RUNTIME_DIR": directory, "PATH": directory + os.pathsep + os.defpath,
           "DBUS_SESSION_BUS_ADDRESS": f"unix:path={directory}/bus", "NIRI_SOCKET": f"{directory}/niri.sock"}
    server = await asyncio.create_subprocess_exec(binary, "serve", stdin=-1, stdout=-1, stderr=-1, env=env)
    try:
        async def rows():
            return {r["id"]: r for r in json.loads(await server.stdout.readline())["items"]}
        while not {"herdr:t1", "herdr:t2"}.issubset(initial := await rows()):
            pass
        assert initial["herdr:t2"]["failed"]
        hook = await asyncio.create_subprocess_exec(binary, "hook", "--provider", "claude", "--app", "Claude Code",
                                                   env={**env, "HC_TERMINAL_ID": "t1"}, stdin=-1, stdout=-1)
        await hook.communicate(b'{"session_id":"one","hook_event_name":"UserPromptSubmit"}')
        # Observe the handover and the following four-second Herdr polling cycle.
        for _ in range(2):
            items = await rows()
            assert "herdr:t1" not in items and "herdr:t2" in items
            assert items["job:ai:claude:one"]["source"]["terminal"] == "t1"
        print("PASS Herdr hook handover, focus identity, deduplication and independent fallback")
    finally:
        server.stdin.close()
        await asyncio.wait_for(server.wait(), 5)


def load_script(name):
    path = Path(__file__).with_name(name + ".py")
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def check_config(directory):
    module = load_script("tide-codex")
    config = directory / "config.toml"
    hooks = directory / "hooks.json"
    config.write_text('# local\n[features]\nhooks = true\n')
    original = {"hooks":[{"type":"command","command":"other"}]}
    old_permission = {"type": "command", "command": "/desktop/tide-activity hook --app Codex --desktop chatgpt", "timeout": 4}
    hooks.write_text(json.dumps({"hooks": {
        "Stop": [original],
        "PermissionRequest": [original, {"matcher": "Bash", "hooks": [old_permission, original["hooks"][0]]}],
    }}))
    for _ in range(2):
        module.configure(directory, Path("/desktop/tide-activity"))
    assert config.read_text().startswith("# local") and tomllib.loads(config.read_text())["features"]["hooks"]
    saved = json.loads(hooks.read_text())["hooks"]
    assert len(saved["Stop"]) == 2 and saved["Stop"][0] == original
    assert saved["PermissionRequest"] == [original, {"matcher": "Bash", **original}]
    print("PASS idempotent configuration merge")


def check_agents(home, command):
    module = load_script("tide-agents")
    claude = home / ".claude/settings.json"
    claude.parent.mkdir()
    claude.write_text('{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"my-stop"}]}]},"theme":"dark"}')
    gemini = home / ".gemini/settings.json"
    gemini.parent.mkdir()
    gemini.write_text('{"mcpServers":{"local":{"command":"local"}},"hooksConfig":{"enabled":false}}')
    ag = home / ".gemini/config/hooks.json"
    ag.parent.mkdir()
    ag.write_text('{"custom":{"enabled":false}}')
    module.configure(home, Path(command))
    files = [claude, gemini, ag, home / ".claude.json", ag.with_name("mcp_config.json")]
    saved = [(p.read_bytes(), p.stat().st_mtime_ns) for p in files]
    module.configure(home, Path(command))
    assert saved == [(p.read_bytes(), p.stat().st_mtime_ns) for p in files]
    c, g, a, cm, am = [json.loads(p.read_text()) for p in files]
    assert c["theme"] == "dark" and c["hooks"]["Stop"][0]["hooks"][0]["command"] == "my-stop"
    assert g["mcpServers"]["local"]["command"] == "local" and not g["hooksConfig"]["enabled"]
    assert not a["custom"]["enabled"]
    for config, app in ((cm, "Claude Code"), (g, "Gemini CLI"), (am, "Antigravity")):
        server = config["mcpServers"]["tide_island"]
        assert server["command"] == command and server["args"] == ["mcp"] and server["env"]["TIDE_SOURCE_APP"] == app
    handlers = {name: {key: groups[-1]["hooks"][0] for key, groups in config["hooks"].items()}
                for name, config in (("claude", c), ("gemini", g))}
    handlers["antigravity"] = {name: entries[0]["hooks"][0] if name == "PreToolUse" else entries[0]
                               for name, entries in a["tide-island"].items()}
    assert all(h["timeout"] == 4000 for h in handlers["gemini"].values())
    assert handlers["claude"]["Stop"]["timeout"] == handlers["antigravity"]["Stop"]["timeout"] == 4
    assert "PermissionRequest" not in handlers["claude"]
    gemini.write_text("{invalid-json")
    target = home / "read-only"
    target.write_text("{}")
    ag.unlink()
    ag.symlink_to(target)
    module.configure(home, Path(command))
    assert gemini.read_text() == "{invalid-json" and ag.is_symlink() and target.read_text() == "{}"
    print("PASS Claude Code, Gemini CLI and Antigravity hooks, MCP registrations, idempotence and local configuration preservation")
    return handlers


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        check_config(Path(directory))
        handlers = check_agents(Path(directory), sys.argv[1])
        asyncio.run(asyncio.wait_for(check(sys.argv[1], directory, handlers), 25))
        asyncio.run(asyncio.wait_for(check_herdr(sys.argv[1], directory), 12))
