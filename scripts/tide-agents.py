"""Merge native agent hooks and Tide's local question tool on desktop activation."""
import argparse
import json
import os
import shlex
import sys
import tempfile
from pathlib import Path


def unique_object(pairs):
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError("duplicate JSON keys")
    return result


def merge(path, edit):
    """Never replace a linked, unsupported or concurrently edited user file."""
    if path.is_symlink():
        raise ValueError("managed link")
    before = path.read_bytes() if path.exists() else None
    data = json.loads(before, object_pairs_hook=unique_object) if before is not None else {}
    if not isinstance(data, dict):
        raise TypeError("expected an object")
    original = json.dumps(data)
    edit(data)
    if original == json.dumps(data):
        return
    path.parent.mkdir(parents=True, mode=0o700, exist_ok=True)
    fd, name = tempfile.mkstemp(dir=path.parent, prefix=".tide-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as out:
            json.dump(data, out, indent=2, ensure_ascii=False, allow_nan=False)
            out.write("\n")
        if path.is_symlink() or (path.read_bytes() if path.exists() else None) != before:
            raise ValueError("concurrent edit")
        os.replace(name, path)
    finally:
        Path(name).unlink(missing_ok=True)


def add_groups(data, events, handler):
    hooks = data.setdefault("hooks", {})
    for event in events:
        groups = hooks.setdefault(event, [])
        if not any(h.get("command") == handler["command"] for group in groups for h in group.get("hooks", [])):
            groups.append({"hooks": [handler]})


def configure(home, command):
    def handler(provider, app, desktop):
        invocation = shlex.join([str(command), "hook", "--provider", provider, "--app", app, "--desktop", desktop])
        # Gemini CLI uses milliseconds. Claude Code and Antigravity use seconds.
        return {"type": "command", "command": invocation, "timeout": 4000 if provider == "gemini" else 4}

    def mcp(data, app, desktop):
        data.setdefault("mcpServers", {}).setdefault("tide_island", {
            "command": str(command), "args": ["mcp"],
            "env": {"TIDE_SOURCE_APP": app, "TIDE_SOURCE_DESKTOP": desktop},
        })

    terminal = "com.mitchellh.ghostty"

    def claude(data):
        add_groups(data, ("UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure",
                          "Notification", "Stop", "StopFailure", "Interrupt", "SessionEnd"),
                   handler("claude", "Claude Code", terminal))

    def gemini(data):
        add_groups(data, ("BeforeAgent", "BeforeTool", "AfterTool", "Notification", "AfterAgent", "SessionEnd"),
                   handler("gemini", "Gemini CLI", terminal))
        mcp(data, "Gemini CLI", terminal)

    def antigravity(data):
        # Native Antigravity hooks are named. Non-tool events take flat
        # handler arrays, whereas tool events are grouped by regex matcher.
        bridge = handler("antigravity", "Antigravity", "antigravity-ide")
        data.setdefault("tide-island", {
            "PreInvocation": [bridge],
            "PreToolUse": [{"matcher": ".*", "hooks": [bridge]}],
            "Stop": [bridge],
        })

    files = {
        ".claude/settings.json": claude,
        ".claude.json": lambda data: mcp(data, "Claude Code", terminal),
        ".gemini/settings.json": gemini,
        ".gemini/config/hooks.json": antigravity,
        ".gemini/config/mcp_config.json": lambda data: mcp(data, "Antigravity", "antigravity-ide"),
    }
    for relative, edit in files.items():
        try:
            merge(home / relative, edit)
        except (OSError, ValueError, AttributeError, TypeError, RecursionError) as exc:
            # Keep one client's configuration problem from breaking the others
            # or exposing the contents of its file in Home Manager logs.
            print(f"Tide: left {relative} untouched ({type(exc).__name__})", file=sys.stderr)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("home", type=Path)
    parser.add_argument("command", type=Path)
    args = parser.parse_args()
    configure(args.home, args.command)
