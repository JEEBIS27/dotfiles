"""Exercise codex-build with real flock, a private Tide socket and fake cgroups."""
import fcntl
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
import unittest


SCRIPT = Path(__file__).with_name("codex-build.sh")


class Build(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        helper = self.root / ".local/bin"
        helper.mkdir(parents=True)
        self.log = self.root / "log"
        self.log.touch()
        self.events = self.root / "session/codex.slice/codex-build.slice/memory.events"
        self.events.parent.mkdir(parents=True)
        self.events.write_text("high 193\noom_kill 4\n")
        self.script = self.root / "codex-build.sh"
        self.script.write_text(SCRIPT.read_text().replace("/sys/fs/cgroup", str(self.root)))
        self.sock = socket.socket(socket.AF_UNIX)
        self.addCleanup(self.sock.close)
        self.address = self.root / "tide-island/activity.sock"
        self.address.parent.mkdir()
        self.sock.bind(str(self.address))
        self.env = dict(os.environ, XDG_RUNTIME_DIR=temp.name, HOME=temp.name,
                        PATH=f"{helper}:{os.environ['PATH']}", TEST_LOG=str(self.log),
                        TEST_COUNTERS=str(self.events))
        self.env.pop("CARGO_BUILD_JOBS", None)

        def stub(name, code):
            file = helper / name
            file.write_text(f"#!{sys.executable}\nimport os, sys, json\n" + code)
            file.chmod(0o700)

        stub("tide-activity", """
assert sys.stdin.read() == ""
with open(os.environ["TEST_LOG"], "a") as log:
    print(json.dumps(sys.argv[1:]), file=log)
print("not build output", file=sys.stderr)
sys.exit(17 if os.environ.get("TEST_OFFLINE") else 0)
""")
        stub("systemctl", 'print("/session")\n')
        stub("systemd-run", """
from pathlib import Path
assert sys.argv[1:9] == [
    "--user", "--scope", "--quiet", "--slice=codex-build.slice",
    "--property=MemoryHigh=6G", "--property=MemoryMax=8G", "--property=CPUWeight=30", "--"]
# The child must not hold flock's lock open.
for fd in Path("/proc/self/fd").iterdir():
    try:
        assert not os.readlink(fd).endswith("/codex-build.lock")
    except FileNotFoundError:
        pass
os.execvp(sys.argv[9], sys.argv[9:])
""")

    def events_log(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()]

    def run_job(self, *args, code=0, env=None):
        result = subprocess.run(["bash", self.script, *args], input=b"input\n", capture_output=True,
                                timeout=10, env=self.env | (env or {}))
        self.assertEqual(result.returncode, code, result.stderr)
        return result

    def test_arguments_status_and_pressure(self):
        job = """import sys, os, time
from pathlib import Path
assert sys.argv[1:] == ["private/path", "a b", "*", "--", "$(exit 87)", ""]
assert os.environ["CARGO_BUILD_JOBS"] == "2"
print(sys.stdin.read().strip())
print("err", file=sys.stderr)
events = Path(os.environ["TEST_COUNTERS"])
events.write_text("high 194\\noom_kill 4\\n")
deadline = time.monotonic() + 4
while len(Path(os.environ["TEST_LOG"]).read_text().splitlines()) < 3:
    assert time.monotonic() < deadline
    time.sleep(.04)
events.write_text("high 195\\noom_kill 5\\n")
sys.exit(23)
"""
        output = self.run_job(sys.executable, "-c", job, "private/path", "a b", "*", "--",
                              "$(exit 87)", "", code=23)
        self.assertEqual((output.stdout, output.stderr), (b"input\n", b"err\n"))
        log = self.events_log()
        self.assertEqual([row[0] for row in log], ["working"] * 4 + ["done"])
        self.assertEqual(len({row[row.index("--id") + 1] for row in log}), 1)
        self.assertTrue(all(row[row.index("--category") + 1] == "build" for row in log))
        self.assertIn("メモリ負荷", str(log[2]))
        self.assertIn("メモリ不足", str(log[3]))
        self.assertIn("--failed", log[-1])
        self.assertNotIn("private", str(log))
        self.assertNotIn(str(self.root), str(log))

    def test_wait_for_lock_and_override(self):
        with (self.root / "codex-build.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            process = subprocess.Popen(["bash", self.script, "bash", "-c", 'echo "$CARGO_BUILD_JOBS"'],
                                       env=self.env | {"CARGO_BUILD_JOBS": "3"}, stdout=subprocess.PIPE)
            self.addCleanup(process.kill)
            try:
                deadline = time.monotonic() + 4
                while not self.events_log() and time.monotonic() < deadline:
                    time.sleep(.02)
                time.sleep(.15)
                self.assertEqual(len(self.events_log()), 1)
                self.assertIn("順番待ち", str(self.events_log()[0]))
                self.assertIsNone(process.poll())
            finally:
                fcntl.flock(lock, fcntl.LOCK_UN)
            self.assertEqual(process.communicate(timeout=5)[0], b"3\n")
            self.assertEqual(process.returncode, 0)
        log = self.events_log()
        self.assertEqual([row[0] for row in log], ["working", "working", "done"])
        self.assertNotIn("--failed", log[-1])

    def test_cancel_does_not_launch_queued_command(self):
        with (self.root / "codex-build.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            marker = self.root / "ran"
            process = subprocess.Popen(["bash", self.script, "touch", marker], env=self.env)
            self.addCleanup(process.kill)
            deadline = time.monotonic() + 4
            while not self.events_log() and time.monotonic() < deadline:
                time.sleep(.02)
            self.assertTrue(self.events_log())
            time.sleep(.15)
            self.assertIsNone(process.poll())
            process.terminate()
            process.wait(timeout=3)
            time.sleep(.1)
        time.sleep(.6)
        self.assertFalse(marker.exists())

    def test_optional_services(self):
        self.events.unlink()
        result = self.run_job("bash", "-c", "cat; exit 19", code=19, env={"TEST_OFFLINE": "1"})
        self.assertEqual((result.stdout, result.stderr), (b"input\n", b""))
        self.assertIn("--failed", self.events_log()[-1])
        self.log.write_text("")
        self.address.unlink()
        result = self.run_job("bash", "-c", "cat; exit 32", code=32)
        self.assertEqual((result.stdout, result.stderr), (b"input\n", b""))
        self.assertFalse(self.events_log())
        self.assertIn(b"Usage:", self.run_job(code=2).stderr)


if __name__ == "__main__":
    unittest.main()
