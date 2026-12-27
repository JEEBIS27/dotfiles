"""Read-only Google Calendar adapter. Tokens stay outside the Nix store."""

import argparse
import asyncio
import base64
import hashlib
import json
import os
import secrets
import subprocess
import sys
import tempfile
import time
from datetime import UTC, datetime, timedelta
from http.client import HTTPException
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import parse_qs, quote, urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

AUTH = "https://accounts.google.com/o/oauth2/v2/auth"
TOKEN = "https://oauth2.googleapis.com/token"
API = "https://www.googleapis.com/calendar/v3/calendars"
SCOPE = "https://www.googleapis.com/auth/calendar.events.readonly"
FIELDS = (
    "nextPageToken,timeZone,defaultReminders,items(id,status,summary,start,end,htmlLink,"
    "hangoutLink,attendees(self,responseStatus),reminders,visibility,colorId)"
)
DAY = 86400
MAX_AGE = DAY
SYNC = 180
ERRORS = (OSError, HTTPException, ValueError, KeyError, TypeError, AttributeError, OverflowError)


def state_dir():
    return Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "tide-island/calendar"


def runtime_dir():
    return Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}") / "tide-island"


def read(path):
    try:
        value = json.loads(path.read_text())
        return value if isinstance(value, dict) else {}
    except (FileNotFoundError, ValueError):
        return {}


def write(path, value):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile("w", dir=path.parent, delete=False) as fp:
        try:
            json.dump(value, fp, ensure_ascii=False, separators=(",", ":"))
            fp.close()
            os.replace(fp.name, path)
        finally:
            Path(fp.name).unlink(missing_ok=True)


# Never forward authorization headers, refresh tokens or PKCE codes to redirects.
class FixedEndpoint(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def request(url, *, form=None, token=None):
    data = urlencode(form).encode() if form else None
    headers = {"Authorization": "Bearer " + token} if token else {}
    try:
        with build_opener(FixedEndpoint()).open(Request(url, data, headers), timeout=15) as response:
            result = json.load(response)
    except HTTPError as exc:
        exc.close()
        raise
    if not isinstance(result, dict) or "error" in result:
        raise ValueError("Invalid response")
    return result


def open_url(url):
    subprocess.Popen(
        ["xdg-open", url],
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


def login(path, calendars):
    client = read(path)["installed"]
    identity = {key: client[key] for key in ("client_id", "client_secret")}
    nonce = secrets.token_urlsafe(32)
    verifier = secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=")
    result = {}

    class Callback(BaseHTTPRequestHandler):
        def setup(self):
            self.request.settimeout(3)
            super().setup()

        def log_message(self, *args):
            pass

        def do_GET(self):
            parsed = urlsplit(self.path)
            query = parse_qs(parsed.query)
            if (
                self.headers.get("Host") != f"127.0.0.1:{self.server.server_port}"
                or parsed.path != "/"
                or query.get("state") != [nonce]
            ):
                self.send_error(400)
                return
            result.update(query)
            self.send_response(200)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Referrer-Policy", "no-referrer")
            self.end_headers()
            self.wfile.write("このタブを閉じて端末で結果を確認してください。".encode())

    with HTTPServer(("127.0.0.1", 0), Callback) as server:
        redirect = f"http://127.0.0.1:{server.server_port}/"
        server.timeout = 1
        open_url(
            AUTH
            + "?"
            + urlencode(
                {
                    "client_id": identity["client_id"],
                    "redirect_uri": redirect,
                    "response_type": "code",
                    "access_type": "offline",
                    "prompt": "consent",
                    "scope": SCOPE,
                    "state": nonce,
                    "code_challenge_method": "S256",
                    "code_challenge": challenge,
                }
            )
        )
        deadline = time.monotonic() + 240
        while not result and time.monotonic() < deadline:
            server.handle_request()
    if "code" not in result:
        raise ValueError("Authorization cancelled")
    reply = request(
        TOKEN,
        form=dict(
            identity,
            grant_type="authorization_code",
            code=result["code"][0],
            redirect_uri=redirect,
            code_verifier=verifier,
        ),
    )
    if SCOPE not in reply.get("scope", SCOPE).split() or not reply.get("refresh_token"):
        raise ValueError("Calendar consent missing")
    write(
        state_dir() / "account.json",
        dict(
            identity, calendars=calendars, refresh_token=reply["refresh_token"], session=secrets.token_hex(16)
        ),
    )


def valid_url(value, meeting=False):
    if not isinstance(value, str) or not value.isascii() or any(c.isspace() for c in value):
        return ""
    try:
        uri = urlsplit(value)
    except ValueError:
        return ""
    if uri.scheme != "https":
        return ""
    if meeting:
        return value if uri.netloc == "meet.google.com" and uri.path.strip("/") else ""
    if uri.netloc in ("calendar.google.com", "www.google.com") and uri.path.startswith("/calendar/"):
        return value
    return ""


def instant(when, default_zone):
    if "date" in when:
        # An all-day event belongs to the named local date even when travelling.
        return int(datetime.fromisoformat(when["date"]).timestamp())
    value = datetime.fromisoformat(when["dateTime"])
    if value.tzinfo is None:
        value = value.replace(tzinfo=ZoneInfo(when.get("timeZone") or default_zone))
    return int(value.timestamp())


def normalize(item, calendar, defaults, zone):
    if item.get("status") == "cancelled" or any(
        a.get("self") and a.get("responseStatus") == "declined" for a in item.get("attendees", [])
    ):
        return None
    start, end = (instant(item[field], zone) for field in ("start", "end"))
    if end <= start:
        return None
    key = hashlib.sha256((calendar + "\0" + item["id"]).encode()).hexdigest()[:32]
    reminders = item.get("reminders", {})
    rules = (
        defaults
        if reminders.get("useDefault", "overrides" not in reminders)
        else reminders.get("overrides", [])
    )
    offsets = {
        r["minutes"]
        for r in rules
        if r.get("method") == "popup" and type(r.get("minutes")) is int and 0 <= r["minutes"] <= 40320
    }
    title = " ".join((item.get("summary") or "").split())[:160]
    if item.get("visibility") in {"private", "confidential"}:
        title = "非公開の予定"
    return {
        "key": "calendar:" + key,
        "start": start,
        "end": end,
        "allDay": "date" in item["start"],
        "title": title or "予定",
        "color": str(item.get("colorId", "")),
        "open": valid_url(item.get("htmlLink")),
        "meet": valid_url(item.get("hangoutLink"), True),
        "alarms": sorted(start - x * 60 for x in offsets),
    }


def fetch_events(token, calendars, now):
    def iso(offset):
        return datetime.fromtimestamp(now + offset * DAY, UTC).isoformat()

    events = {}
    for calendar in calendars:
        endpoint = API + "/" + quote(calendar, safe="") + "/events?"
        params = {
            "timeMin": iso(-42),
            "timeMax": iso(76),
            "singleEvents": "true",
            "showDeleted": "false",
            "maxResults": 500,
            "fields": FIELDS,
        }
        while True:
            page = request(endpoint + urlencode(params), token=token)
            for raw in page.get("items", []):
                try:
                    event = normalize(
                        raw, calendar, page.get("defaultReminders", []), page.get("timeZone", "UTC")
                    )
                    if event:
                        events[event["key"]] = event
                except (ValueError, KeyError, TypeError, AttributeError, OverflowError, ZoneInfoNotFoundError):
                    continue
            cursor = page.get("nextPageToken")
            if not cursor:
                break
            params["pageToken"] = cursor
    return events


def time_label(event):
    start, end = (datetime.fromtimestamp(event[key]) for key in ("start", "end"))
    if event["allDay"]:
        return "終日"
    return (
        start.strftime("%H:%M") + " – " + end.strftime("%H:%M" if start.date() == end.date() else "%m/%d %H:%M")
    )


def agenda(events, now):
    days = {}
    today = datetime.fromtimestamp(now).date()
    for event in sorted(events.values(), key=lambda e: (not e["allDay"], e["start"])):
        day = max(datetime.fromtimestamp(event["start"]).date(), today - timedelta(days=42))
        last = min(datetime.fromtimestamp(event["end"] - 1).date(), today + timedelta(days=76))
        row = {k: event[k] for k in ("title", "open", "meet", "color")}
        row["when"] = time_label(event)
        while day <= last:
            days.setdefault(day.isoformat(), []).append(row)
            day += timedelta(days=1)
    return days


class CalendarBridge:
    def __init__(self, broker):
        self.broker = broker
        self.account_file = state_dir() / "account.json"
        self.reminders = state_dir() / "reminders.json"
        self.cache = runtime_dir() / "calendar-cache.json"
        self.display = runtime_dir() / "calendar.json"
        self.session = None
        self.events = {}
        self.delivery = {}
        self.offline = False
        self.token = ""
        self.token_until = self.fetched = self.next_sync = 0
        self.retry = 30

    def forget(self, key):
        if key in self.broker.live or key in self.broker.history or key in self.broker.snoozed:
            self.broker.forget(key)
            self.broker.snapshot()

    def reset(self, session, now):
        for key in self.events:
            self.forget(key)
        self.session = session
        self.token = ""
        self.token_until = self.fetched = self.next_sync = 0
        self.retry = 30
        self.events, self.delivery = {}, {}
        self.offline = False
        if not session:
            self.display.unlink(missing_ok=True)
            self.cache.unlink(missing_ok=True)
            return
        cached = read(self.cache)
        saved = read(self.reminders)
        if saved.get("session") == session:
            self.delivery = saved.get("delivery", {})
        if cached.get("session") == session and 0 <= now - cached["fetched"] <= MAX_AGE:
            self.fetched = cached["fetched"]
            self.events = cached["events"]
        else:
            self.cache.unlink(missing_ok=True)
        self.show(now)

    def show(self, now):
        display = {"days": agenda(self.events, now), "offline": self.offline}
        # Replacing an identical QML model would also reset keyboard focus.
        if read(self.display) != display:
            write(self.display, display)

    def save(self):
        write(self.reminders, {"session": self.session, "delivery": self.delivery})

    def update(self, events, now):
        for key, event in self.events.items():
            replacement = events.get(key)
            if not replacement or replacement["start"] != event["start"]:
                self.forget(key)
            elif replacement != event and replacement["end"] > now:
                # Refresh any open chip or pending snooze without replaying a notification.
                row = self.broker.live.get(key) or self.broker.history.get(key)
                if key in self.broker.snoozed:
                    row = self.broker.snoozed[key][1]
                if row:
                    row.update(self.details(replacement, now))
                    self.broker.snapshot()
        self.events, self.offline, self.fetched = events, False, now
        self.next_sync, self.retry = now + SYNC, 30
        self.delivery = {
            k: v
            for k, v in self.delivery.items()
            if k in events and events[k]["start"] == v["start"] and events[k]["end"] > now
        }
        write(self.cache, {"session": self.session, "fetched": now, "events": events})
        self.save()
        self.show(now)

    @staticmethod
    def details(event, now):
        actions = []
        if event["open"]:
            actions.append(("open", "予定を開く"))
        if event["meet"]:
            actions.append(("meet", "Meet を開く"))
        if event["end"] - now > 300:
            actions.append(("snooze", "5分後に再通知"))
        actions.append(("dismiss", "閉じる"))
        label = datetime.fromtimestamp(event["start"]).strftime("%m/%d ") + time_label(event)
        return {
            "title": event["title"],
            "body": label,
            "calendarStart": event["start"] * 1000,
            "calendarEnd": event["end"] * 1000,
            "actions": actions,
        }

    def tick(self, now):
        for key, event in self.events.items():
            if now >= event["end"]:
                self.forget(key)
                continue
            state = self.delivery.get(key, {"start": event["start"], "last": 0})
            snooze = state.get("snooze")
            alarms = [snooze] if snooze and now < snooze + 300 else event["alarms"]
            if not any(state["last"] < alarm <= now < alarm + 300 for alarm in alarms):
                continue
            self.broker.put(
                key,
                "notification",
                source={"app": "Google カレンダー", "desktop": "", "pid": 0, "window": ""},
                category="calendar",
                **self.details(event, now),
            )
            self.delivery[key] = {"start": event["start"], "last": now}
            self.save()

    async def action(self, key, value):
        event = self.events.get(key)
        now = int(time.time())
        if not event or event["end"] <= now or read(self.account_file).get("session") != self.session:
            self.forget(key)
            return
        if value in ("open", "meet"):
            url = valid_url(event[value], value == "meet")
            if url:
                open_url(url)
        elif value == "snooze" and now + 300 < event["end"]:
            self.delivery[key] = {"start": event["start"], "last": now, "snooze": now + 300}
            self.save()
            self.forget(key)
        elif value == "dismiss":
            self.forget(key)

    async def sync(self, account, now):
        if now >= self.token_until:
            reply = await asyncio.to_thread(
                request,
                TOKEN,
                form={
                    **{k: account[k] for k in ("client_id", "client_secret", "refresh_token")},
                    "grant_type": "refresh_token",
                },
            )
            self.token = reply["access_token"]
            self.token_until = now + max(0, int(reply.get("expires_in", 3600)) - 60)
        events = await asyncio.to_thread(fetch_events, self.token, account["calendars"], now)
        # Logout or a different account may have superseded a running request.
        if read(self.account_file).get("session") == self.session:
            self.update(events, now)

    async def poll(self, now):
        account = read(self.account_file)
        session = account.get("session", "")
        if self.session != session:
            self.reset(session, now)
        if not session:
            return
        if now >= self.next_sync:
            try:
                await self.sync(account, now)
            except ERRORS:
                if read(self.account_file).get("session") != session:
                    return
                self.token_until = 0
                self.next_sync = now + self.retry
                self.retry = min(self.retry * 2, 900)
                self.offline = True
                self.show(now)
        if self.events and now - self.fetched > MAX_AGE:
            for key in self.events:
                self.forget(key)
            self.events = {}
            self.cache.unlink(missing_ok=True)
            self.show(now)
        if read(self.account_file).get("session") == session:
            self.tick(int(time.time()))

    async def run(self):
        while True:
            try:
                await self.poll(int(time.time()))
            except ERRORS:
                # Never forward OAuth errors, calendar IDs or URLs to the UI.
                print("Tide calendar: check local credentials or cache permissions", file=sys.stderr)
            await asyncio.sleep(10 if self.session else 20)


def main():
    parser = argparse.ArgumentParser(description="Read-only Google Calendar reminders for Tide Island.")
    commands = parser.add_subparsers(dest="command", required=True)
    connect = commands.add_parser("login", help="Connect one Google account in your browser")
    connect.add_argument("--client", required=True, type=Path, help="Google Desktop OAuth client JSON")
    connect.add_argument("--calendar", action="append", help="Calendar ID to include. Repeat for several.")
    commands.add_parser("logout", help="Remove local credentials, cache and reminders")
    commands.add_parser("status", help="Report connection and cache freshness without event contents")
    args = parser.parse_args()
    account = state_dir() / "account.json"
    if args.command == "login":
        login(args.client, list(dict.fromkeys(args.calendar or ["primary"])))
        print("Calendar authorization saved. Tide Island will refresh automatically.")
    elif args.command == "logout":
        for path in [
            account,
            state_dir() / "reminders.json",
            runtime_dir() / "calendar-cache.json",
            runtime_dir() / "calendar.json",
        ]:
            path.unlink(missing_ok=True)
        print("Calendar disconnected locally.")
    else:
        session = read(account).get("session")
        cache = read(runtime_dir() / "calendar-cache.json")
        if not session:
            print("Not connected")
        elif cache.get("session") != session:
            print("Connected. Waiting for first sync.")
        else:
            print("Last successful sync:", datetime.fromtimestamp(cache["fetched"]).astimezone().isoformat())
        if session and read(runtime_dir() / "calendar.json").get("offline"):
            print("Offline or permission denied. Check network, calendar IDs and Google consent.")


if __name__ == "__main__":
    try:
        main()
    except ERRORS:
        sys.exit("Calendar unavailable. Check the Desktop client file, Google consent and network.")
