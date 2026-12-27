"""Read-only GitHub and mount status. Never forward file names or API bodies."""

import asyncio
import json
import os
from pathlib import Path

from tide_origin import run

MOUNTS = {"gdrive": "Google Drive", "onedrive": "OneDrive"}
UNAVAILABLE = (OSError, ValueError, TimeoutError, AttributeError, KeyError, TypeError)


async def rc(sock, endpoint):
    return json.loads(
        await run(
            "curl",
            "--disable",
            "--fail",
            "--silent",
            "--max-time",
            "2",
            "--noproxy",
            "*",
            "--unix-socket",
            sock,
            "-X",
            "POST",
            "http://localhost/" + endpoint,
        )
    )


async def api(path):
    return json.loads(await run("gh", "api", "--hostname", "github.com", path))


class WorkBridge:
    def __init__(self, broker):
        self.broker = broker
        self.mounts = {}
        self.links = {}
        self.jobs = {}
        self.login = None

    def mount(self, remote, vfs, stats):
        cache = vfs["diskCache"]
        queued = cache.get("uploadsQueued", 0)
        uploading = cache.get("uploadsInProgress", 0)
        errors = cache.get("erroredFiles", 0)
        completed = stats.get("transfers", 0)
        # Use current transfers only. core/stats bytes and errors are cumulative.
        running = [x for x in stats.get("transferring") or [] if not x.get("checking")]
        size = sum(x.get("size", -1) for x in running)
        value = None
        if size > 0 and all(x.get("size", 0) >= 0 for x in running):
            value = min(
                100, round(100 * sum(x.get("bytes", 0) for x in running) / size)
            )
        state = (queued, uploading, errors, len(running), value, completed)
        prev = self.mounts.get(remote)
        if state == prev:
            return
        self.mounts[remote] = state
        key = "work:mount:" + remote
        if errors:
            title, kind = f"{errors} 件を同期できません", "done"
        elif uploading or running:
            title, kind = "同期中", "progress" if value is not None else "working"
        elif queued:
            title, kind = f"{queued} 件の同期待ち", "working"
        elif prev and completed > prev[-1] and not stats.get("fatalError"):
            title, kind = "転送完了", "done"
        else:
            if prev and (prev[0] or prev[1] or prev[3]):
                self.broker.expire(key)
            return
        self.broker.put(
            key,
            kind,
            title,
            MOUNTS[remote],
            {"app": MOUNTS[remote]},
            category="sync",
            icon="folder-remote",
            failed=bool(errors),
            value=value,
            actions=[("folder", "フォルダーを開く")],
        )

    async def watch_mount(self, remote):
        root = Path(os.environ["XDG_RUNTIME_DIR"]) / ("tide-cloud-" + remote)
        sock = root / "rc.sock"
        while True:
            delay = 5
            try:
                if (
                    not sock.is_socket()
                    or (root.stat().st_mode & 0o077)
                    or root.stat().st_uid != os.getuid()
                ):
                    raise ValueError()
                vfs, stats = await asyncio.gather(
                    rc(sock, "vfs/stats"), rc(sock, "core/stats")
                )
                self.mount(remote, vfs, stats)
                delay = 2 if self.broker.live.get("work:mount:" + remote) else 5
            except UNAVAILABLE:
                if self.mounts.pop(remote, None):
                    self.broker.expire("work:mount:" + remote)
            await asyncio.sleep(delay)

    def github(self, repo, stream, rows):
        previous = self.jobs.get((repo, stream))
        state = {}
        for item in reversed(rows):
            number = item["id"] if stream == "runs" else item["number"]
            if type(number) is not int or number < 1:
                continue
            key = f"work:{repo}:{stream}:{number}"
            old = previous and previous.get(key)
            failed = False
            if stream == "runs":
                active = item["status"] != "completed"
                status = item.get("conclusion") or item["status"]
                state[key] = (status, item.get("run_attempt"))
                if old == state[key] or (previous is None and not active):
                    continue
                failed = status in (
                    "failure",
                    "timed_out",
                    "action_required",
                    "startup_failure",
                )
                result = {
                    "success": "成功",
                    "failure": "失敗",
                    "cancelled": "キャンセル",
                    "skipped": "スキップ",
                    "timed_out": "時間切れ",
                }.get(status, status)
                title = "CI 実行中" if active else f"CI · {result}"
                kind = "working" if active else "done"
                path = f"actions/runs/{number}"
            else:
                merged = bool(item.get("merged_at"))
                review = item.get("state") == "open" and any(
                    r.get("login") == self.login
                    for r in item.get("requested_reviewers", [])
                )
                state[key] = (merged, review)
                if previous is None or old == state[key]:
                    continue
                if merged:
                    title, kind = f"PR #{number} をマージ", "done"
                elif review:
                    title, kind = f"PR #{number} レビュー依頼", "notification"
                else:
                    if old and old[1]:
                        self.broker.forget(key)
                        self.broker.snapshot()
                    continue
                path = f"pull/{number}"
            self.links[key] = f"https://github.com/{repo}/{path}"
            self.broker.put(
                key,
                kind,
                title,
                repo,
                {"app": "GitHub"},
                failed=failed,
                category="github",
                group=repo,
                actions=[("github", "GitHub で開く")],
            )
        # Do not leave a running workflow pinned if it leaves the result window.
        for key in (previous or {}).keys() - state.keys():
            if self.broker.live.get(key, {}).get("kind") == "working":
                self.broker.expire(key)
        self.jobs[repo, stream] = state
        self.links = {
            k: v
            for k, v in self.links.items()
            if k in self.broker.live
            or k in self.broker.history
            or k in self.broker.snoozed
        }

    async def watch_github(self):
        while True:
            repos = self.broker.prefs.repos
            try:
                if repos and self.login is None:
                    self.login = (await api("user"))["login"]
                for repo in repos:
                    for stream, path in (
                        ("runs", "actions/runs?per_page=30"),
                        (
                            "pulls",
                            "pulls?state=all&sort=updated&direction=desc&per_page=40",
                        ),
                    ):
                        try:
                            data = await api(f"repos/{repo}/{path}")
                            self.github(
                                repo,
                                stream,
                                data["workflow_runs"] if stream == "runs" else data,
                            )
                        except UNAVAILABLE:
                            continue
            except UNAVAILABLE:
                await asyncio.sleep(480)
            await asyncio.sleep(120)

    async def action(self, key, value):
        if value in ("open", "github") and key in self.links:
            await run("xdg-open", self.links[key])
        elif value in ("open", "folder") and key.startswith("work:mount:"):
            directory = {"gdrive": "GoogleDrive", "onedrive": "OneDrive"}[
                key.split(":")[-1]
            ]
            await run("xdg-open", Path.home() / directory)

    async def run(self):
        await asyncio.gather(
            self.watch_github(), *(self.watch_mount(r) for r in MOUNTS)
        )
