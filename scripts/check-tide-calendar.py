#!/usr/bin/env python3
"""Exercise the real OAuth, HTTP and reminder code with a private loopback fixture."""

import asyncio
import base64
import hashlib
import json
import os
import sys
import tempfile
import threading
import time
import unittest
from datetime import UTC, datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.parse import parse_qs, urlencode, urlsplit
from urllib.request import urlopen

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "packages/desktop"))
import tide_calendar as cal


def stamp(sec):
    return {"dateTime": datetime.fromtimestamp(sec, UTC).isoformat()}


class Broker:
    def __init__(self):
        self.live, self.history, self.snoozed = {}, {}, {}
        self.count = 0

    def put(self, key, kind, **row):
        self.live[key] = self.history[key] = dict(row, kind=kind)
        self.count += 1

    def forget(self, key):
        for rows in (self.live, self.history, self.snoozed):
            rows.pop(key, None)

    def snapshot(self):
        pass


class Google(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def send(self, data):
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps(data).encode())

    def do_POST(self):
        form = parse_qs(self.rfile.read(int(self.headers["Content-Length"])).decode())
        self.server.forms.append(form)
        if self.path != "/token" or form["client_id"] != ["desktop"]:
            self.send_error(400)
            return
        self.send({"access_token": "access", "refresh_token": "secret", "expires_in": 3600, "scope": cal.SCOPE})

    def do_GET(self):
        url = urlsplit(self.path)
        self.server.paths.append(url.path)
        if url.path == "/redirect":
            self.send_response(302)
            self.send_header("Location", "/forbidden")
            self.end_headers()
            return
        if self.headers.get("Authorization") != "Bearer access":
            self.send_error(403)
            return
        params = parse_qs(url.query)
        self.server.pages.append(params)
        if "pageToken" in params:
            if self.server.fail:
                self.send_error(503)
                return
            self.send({"items": [{"status": "cancelled"}, self.server.event]})
        else:
            self.send(
                {
                    "nextPageToken": "a+b=",
                    "items": [
                        {
                            "id": "holiday",
                            "summary": "祝日",
                            "start": {"date": "2026-12-25"},
                            "end": {"date": "2026-12-27"},
                        }
                    ],
                }
            )


class CalendarTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name)
        env = patch.dict(
            os.environ,
            HOME=temp.name,
            XDG_STATE_HOME=temp.name + "/state",
            XDG_RUNTIME_DIR=temp.name + "/run",
            TZ="Asia/Tokyo",
            NO_PROXY="127.0.0.1",
            no_proxy="127.0.0.1",
        )
        self.addCleanup(time.tzset)
        env.start()
        self.addCleanup(env.stop)
        time.tzset()
        self.now = int(datetime(2026, 12, 26, 10).timestamp())
        self.api = ThreadingHTTPServer(("127.0.0.1", 0), Google)
        self.addCleanup(self.api.server_close)
        self.api.forms, self.api.pages, self.api.paths, self.api.fail = [], [], [], False
        self.api.event = {
            "id": "meeting",
            "summary": "試験打ち合わせ",
            "start": stamp(self.now + 600),
            "end": stamp(self.now + 2400),
            "hangoutLink": "https://meet.google.com/abc-defg-hij",
            "htmlLink": "https://calendar.google.com/calendar/event?id=123",
            "reminders": {
                "useDefault": False,
                "overrides": [{"method": "popup", "minutes": 10}, {"method": "popup", "minutes": 0}],
            },
        }
        threading.Thread(target=self.api.serve_forever, args=(0.01,), daemon=True).start()
        self.addCleanup(self.api.shutdown)
        self.host = f"http://127.0.0.1:{self.api.server_port}"
        self.enterContext(patch.object(cal, "TOKEN", self.host + "/token"))
        self.enterContext(patch.object(cal, "API", self.host + "/calendars"))
        self.enterContext(patch.object(cal.time, "time", return_value=self.now))
        self.broker = Broker()
        self.bridge = cal.CalendarBridge(self.broker)

    def browser(self, auth):
        args = parse_qs(urlsplit(auth).query)
        self.assertEqual(args["scope"], [cal.SCOPE])
        self.assertEqual(args["code_challenge_method"], ["S256"])
        self.challenge = args["code_challenge"][0]
        callback = args["redirect_uri"][0]
        self.assertEqual(urlsplit(callback).hostname, "127.0.0.1")

        def navigate():
            try:
                urlopen(callback + "?code=bad&state=wrong", timeout=3).close()
            except HTTPError as exc:
                self.invalid = exc.code
                exc.close()
            with urlopen(
                callback + "?" + urlencode({"code": "correct", "state": args["state"][0]}), timeout=3
            ) as result:
                self.valid = result.status

        self.tab = threading.Thread(target=navigate)
        self.tab.start()

    async def authenticate(self):
        path = self.base / "client.json"
        cal.write(
            path,
            {
                "installed": {
                    "client_id": "desktop",
                    "client_secret": "fixture",
                    "token_uri": self.host + "/forbidden",
                }
            },
        )
        with patch.object(cal, "open_url", self.browser):
            await asyncio.wait_for(asyncio.to_thread(cal.login, path, ["primary"]), timeout=8)
        self.tab.join(3)
        self.assertEqual((self.invalid, self.valid), (400, 200))
        form = self.api.forms[0]
        self.assertEqual(form["code"], ["correct"])
        self.assertEqual(
            base64.urlsafe_b64encode(hashlib.sha256(form["code_verifier"][0].encode()).digest())
            .decode()
            .rstrip("="),
            self.challenge,
        )
        await self.bridge.poll(self.now)

    async def test_delivery(self):
        await self.authenticate()
        bridge, broker, now = self.bridge, self.broker, self.now
        self.assertEqual(self.api.forms[1]["refresh_token"], ["secret"])
        self.assertEqual(self.api.pages[0]["singleEvents"], ["true"])
        self.assertEqual(self.api.pages[1]["pageToken"], ["a+b="])
        self.assertEqual(self.api.paths, ["/calendars/primary/events"] * 2)
        for path in (bridge.display, bridge.account_file, bridge.cache, bridge.reminders):
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        self.assertEqual(bridge.account_file.parent.stat().st_mode & 0o777, 0o700)
        self.assertNotIn("打ち合わせ", bridge.reminders.read_text())
        self.assertNotIn("secret", bridge.display.read_text())
        days = cal.read(bridge.display)["days"]
        self.assertEqual(days["2026-12-26"][1]["when"], "10:10 – 10:40")
        self.assertEqual(days["2026-12-25"][0]["when"], "終日")
        self.assertNotIn("2026-12-27", days)
        (key,) = broker.live
        self.assertEqual(broker.live[key]["calendarStart"], (now + 600) * 1000)
        self.assertEqual(broker.live[key]["category"], "calendar")
        with patch.object(cal, "open_url") as launch:
            await bridge.action(key, "meet")
            launch.assert_called_once_with(self.api.event["hangoutLink"])
        await bridge.action(key, "snooze")
        self.assertFalse(broker.live)
        resumed = cal.CalendarBridge(broker)
        resumed.reset(bridge.session, now)
        resumed.tick(now + 299)
        self.assertEqual(broker.count, 1)
        resumed.tick(now + 300)
        resumed.tick(now + 310)
        self.assertEqual(broker.count, 2)
        resumed.tick(now + 600)
        self.assertEqual(broker.count, 3)
        resumed.tick(now + 2400)
        self.assertFalse(broker.history)

    async def test_dormant_and_overdue(self):
        await self.bridge.poll(self.now)
        self.assertFalse(self.api.paths or self.api.forms)
        self.assertFalse(self.bridge.display.exists())
        await self.authenticate()
        (key,) = self.broker.live
        await self.bridge.action(key, "snooze")
        # The system slept through the snooze. Its old deadline must not
        # prevent the next configured reminder at the meeting's start.
        self.bridge.tick(self.now + 610)
        self.assertEqual(self.broker.count, 2)
        await self.bridge.action(key, "dismiss")
        self.assertFalse(self.broker.live or self.broker.history)

    async def test_changes_offline_and_logout(self):
        await self.authenticate()
        bridge, broker, now = self.bridge, self.broker, self.now
        (key,) = broker.live
        self.api.event["summary"] = "変更後"
        await bridge.poll(now + 180)
        self.assertEqual(broker.live[key]["title"], "変更後")
        self.assertEqual(broker.count, 1)
        self.api.fail = True
        await bridge.poll(now + 360)
        self.assertTrue(cal.read(bridge.display)["offline"])
        self.assertIn(key, bridge.events)
        self.api.fail = False
        self.api.event["start"] = stamp(now + 1200)
        await bridge.poll(now + 390)
        self.assertFalse(broker.live)
        bridge.tick(now + 600)
        self.assertEqual(broker.count, 2)
        broker.snoozed[key] = (None, broker.live[key])
        self.api.event["status"] = "cancelled"
        await bridge.poll(now + 610)
        self.assertNotIn(key, bridge.events)
        self.assertFalse(broker.snoozed)
        self.api.fail = True
        await bridge.poll(now + cal.MAX_AGE + 700)
        self.assertFalse(cal.read(bridge.display)["days"])
        self.assertFalse(bridge.cache.exists())
        with patch.object(sys, "argv", ["tide-calendar", "logout"]):
            cal.main()
        await bridge.poll(now + cal.MAX_AGE + 720)
        self.assertFalse(
            any(p.exists() for p in (bridge.cache, bridge.display, bridge.reminders, bridge.account_file))
        )

    def test_rule_scope_and_timezone(self):
        event = dict(
            self.api.event,
            visibility="private",
            start={"dateTime": "2026-12-25T20:10:00", "timeZone": "America/New_York"},
            reminders={"useDefault": True},
        )
        rules = [{"method": "popup", "minutes": 10}, {"method": "email", "minutes": 30}]
        row = cal.normalize(event, "primary", rules, "UTC")
        self.assertEqual(row["alarms"], [self.now])
        self.assertEqual(row["title"], "非公開の予定")
        event["attendees"] = [{"self": True, "responseStatus": "declined"}]
        self.assertIsNone(cal.normalize(event, "primary", rules, "UTC"))
        self.assertFalse(cal.valid_url("https://meet.google.com@example.org/call", True))
        self.assertFalse(cal.valid_url("file:///x"))
        self.assertFalse(cal.valid_url("https://www.google.com/url?next=example.org"))
        with self.assertRaises(HTTPError):
            cal.request(self.host + "/redirect", token="access")
        self.assertNotIn("/forbidden", self.api.paths)
        cal.fetch_events("access", ["a/b+c@example.org"], self.now)
        self.assertIn("/calendars/a%2Fb%2Bc%40example.org/events", self.api.paths)


if __name__ == "__main__":
    unittest.main()
