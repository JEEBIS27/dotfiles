"""Return only the private HTTPS home page. Never generate an enrollment or request."""

import json
import re
import subprocess
import sys

TS = "/run/current-system/sw/bin/tailscale"
LABEL = r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"


def home(status, serve):
    name = status["Self"]["DNSName"].removesuffix(".").lower()
    host = name + ":443"
    if not (
        status["BackendState"] == "Running"
        and status["Self"]["Online"] is True
        and re.fullmatch(rf"{LABEL}\.{LABEL}\.ts\.net", name)
        and name in status["CertDomains"]
        and not any((serve.get("AllowFunnel") or {}).values())
        and set(serve["TCP"]) == {"443"}
        and set(serve["Web"]) == {host}
        and set(serve["Web"][host]["Handlers"]) == {"/"}
        and serve["TCP"]["443"]["HTTPS"] is True
        and serve["Web"][host]["Handlers"]["/"]["Proxy"]
        == "unix:/run/tide-phone/serve.sock"
    ):
        raise ValueError("No private approval page")
    return "https://" + name + "/"


def query(*args):
    return json.loads(
        subprocess.check_output([TS, *args], timeout=5, stderr=subprocess.DEVNULL)
    )


if __name__ == "__main__":
    try:
        print(
            home(
                query("status", "--json", "--peers=false"),
                query("serve", "status", "--json"),
            )
        )
    except (
        OSError,
        KeyError,
        ValueError,
        TypeError,
        AttributeError,
        subprocess.SubprocessError,
    ):
        sys.exit(
            "Tailscale の接続と、スマホ承認用の非公開 HTTPS 設定を確認してください。"
        )
