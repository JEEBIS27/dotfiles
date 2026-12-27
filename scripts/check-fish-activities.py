"""Check the prompt and the real Tide producer against a private socket. No builds run."""
import asyncio
import json
import os
from pathlib import Path
import shlex
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]


async def check(home):
    messages = []

    async def receive(reader, writer):
        messages.append(json.loads(await reader.readline()))
        writer.write(b'{"ok":true}\n')
        await writer.drain()
        writer.close()

    path = home / "tide-island/activity.sock"
    path.parent.mkdir()
    helper = home / ".local/bin/tide-activity"
    helper.parent.mkdir(parents=True)
    cli = ROOT / "packages/desktop/tide-activity.py"
    (home / "tide_origin.py").symlink_to(cli.with_name("tide-origin.py"))
    helper.write_text(f'#!/bin/sh\nexec {shlex.join([sys.executable, str(cli)])} "$@"\n')
    helper.chmod(0o700)
    repo = home / "project"
    (repo / "nested").mkdir(parents=True)
    (repo / "flake.nix").touch()
    (repo / "justfile").touch()
    (home / "justfile").touch()
    env = dict(os.environ, HOME=str(home), XDG_RUNTIME_DIR=str(home),
               XDG_CONFIG_HOME=str(home / ".config"), XDG_DATA_HOME=str(home / ".local/share"),
               DOTFILES=str(ROOT), TERM="xterm-256color", PYTHONPATH=str(home), PYTHONDONTWRITEBYTECODE="1")
    for key in ("JEEBIS_OUTPUT_TOKEN", "TIDE_SOURCE_APP", "TIDE_SOURCE_DESKTOP"):
        env.pop(key, None)

    async def fish(code):
        init = """source "$DOTFILES/files/fish/functions.fish"
        source "$DOTFILES/files/fish/prompt.fish"
        set -g __done_exclude '^git'
        """
        process = await asyncio.create_subprocess_exec(
            "fish", "--no-config", "-c", init + code, cwd=repo / "nested", env=env,
            stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE)
        out, err = await asyncio.wait_for(process.communicate(), 12)
        assert process.returncode == 0 and not err, (process.returncode, err, out)
        return out.decode()

    async with await asyncio.start_unix_server(receive, path):
        rendered = await fish("""
            for line in 'nix --offline build .#private-name' 'nix flake check' 'sudo nixos-rebuild switch' 'just build' 'just switch'
                __jeebis_preexec "$line"
                test (count $__done_exclude) -eq 2; or exit 1
                string match -qr -- "$__done_exclude[2]" "$line"; or exit 2
                test "$line" != 'nix flake check'
                __jeebis_postexec "$line"
                __jeebis_prompt_refresh
                test (count $__done_exclude) -eq 1; and test "$__done_exclude" = '^git'; or exit 3
                fish_prompt
            end
            for line in 'echo nix build' 'nix build | cat' 'nix build &' 'just build; false' 'nix shell'
                __jeebis_preexec "$line"
                __jeebis_postexec "$line"
            end
            cd "$HOME"
            __jeebis_preexec 'just build'
            __jeebis_postexec 'just build'
            set -g CMD_DURATION 3000
            true
            __jeebis_postexec 'sleep 3'
            fish_prompt
            echo 'HISTORY'
            fish_prompt --final-rendering
        """)
    assert len(messages) == 10, messages
    assert len({row["id"] for row in messages}) == 5
    assert "private-name" not in str(messages) and str(home) not in str(messages)
    for offset in range(0, len(messages), 2):
        start, end = messages[offset:offset + 2]
        assert (start["op"], end["op"]) == ("working", "done")
        assert start["app"] == end["app"] == "Nix" and start["id"] == end["id"]
        assert end["failed"] == (offset == 2), end
        assert start["value"] is None and end["value"] is None
    active, history = rendered.split("HISTORY")
    assert "ﾑｷｰ" in active and "3.0s" in active and "….｡oO" in active
    assert "….｡oO" not in history and "❯" in history and "\x1b[94m" in active
    await fish("""
        __jeebis_preexec 'nix build'
        not set -q __jeebis_nix_id; and test (count $__done_exclude) -eq 1; or exit 4
    """)
    print("PASS: Nix activities, failures, privacy, done fallback and transient fish prompts")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="fish-tide-") as directory:
        asyncio.run(check(Path(directory)))
