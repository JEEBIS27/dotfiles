"""A best-effort display channel. Never send an operation ID or a credential."""

import json
import os
import socket
from pathlib import Path


class AuthSignal:
    def __init__(self, channel, operation):
        self.channel = channel
        self.operation = operation
        self.connection = None
        self.phase = ""

    def update(self, phase):
        if self.phase == phase and self.connection:
            return
        try:
            if not self.connection:
                runtime = Path(
                    os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
                )
                self.connection = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                self.connection.settimeout(0.15)
                self.connection.connect(str(runtime / "tide-island/activity.sock"))
                self.send(
                    op="auth",
                    channel=self.channel,
                    operation=self.operation,
                    phase="waiting",
                )
                self.phase = "waiting"
            if phase != self.phase:
                self.send(phase=phase)
                self.phase = phase
        except OSError:
            self.close()

    def send(self, **data):
        self.connection.sendall((json.dumps(data) + "\n").encode())

    def close(self):
        if self.connection:
            self.connection.close()
            self.connection = None
