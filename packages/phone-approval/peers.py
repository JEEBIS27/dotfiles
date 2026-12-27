"""Map Serve's source address to a stable, same-owner Android node."""

import ipaddress
import json
import re
import subprocess
import time

_TS = "/run/current-system/sw/bin/tailscale"
_NETWORKS = (
    ipaddress.ip_network("100.64.0.0/10"),
    ipaddress.ip_network("fd7a:115c:a1e0::/48"),
)
_cache = None


def address(value):
    """Accept a single Tailscale IP, never a proxy chain, port or scope ID."""
    if not isinstance(value, str) or "%" in value:
        raise ValueError()
    try:
        ip = ipaddress.ip_address(value)
    except ValueError:
        raise ValueError() from None
    if not any(ip in net for net in _NETWORKS):
        raise ValueError()
    return str(ip)


def _personal(node):
    return (
        not node.get("Tags")
        and not node.get("AltSharerUserID")
        and not node.get("ShareeNode")
        and not node.get("Shared")
        and node.get("Expired", False) is False
    )


def _snapshot():
    state = json.loads(
        subprocess.check_output(
            [_TS, "status", "--json"], stderr=subprocess.DEVNULL, timeout=1.5
        )
    )
    computer = state["Self"]
    owner = computer["UserID"]
    if (
        state["BackendState"] != "Running"
        or computer["Online"] is not True
        or type(owner) is not int
        or owner <= 0
        or not _personal(computer)
    ):
        raise ValueError()

    # Retain only address mappings and a count. Hostnames, login names and
    # other status metadata are unnecessary for a pinned device.
    nodes = {}
    count = 0
    for peer in state["Peer"].values():
        node = None
        if (
            type(peer.get("UserID")) is int
            and peer["UserID"] == owner
            and peer.get("OS") == "android"
        ):
            # An offline second phone still makes automatic migration ambiguous.
            count += 1
            if (
                _personal(peer)
                and peer.get("Online") is True
                and peer.get("InNetworkMap") is True
                and isinstance(peer.get("ID"), str)
                and re.fullmatch(r"[A-Za-z0-9_-]{1,128}", peer["ID"])
                and peer["ID"] != computer["ID"]
            ):
                node = peer["ID"]
        for raw in peer.get("TailscaleIPs") or ():
            ip = address(raw)
            nodes[ip] = None if ip in nodes else node
    return nodes, count


def resolve(source, *, unique=False):
    """Fail closed if status goes stale, the source is ambiguous or ownership changes."""
    global _cache
    ip = address(source)
    now = time.clock_gettime(time.CLOCK_BOOTTIME)
    if _cache is None or now >= _cache[0]:
        try:
            nodes, count = _snapshot()
        except (
            OSError,
            subprocess.SubprocessError,
            ValueError,
            TypeError,
            KeyError,
            AttributeError,
        ):
            raise ValueError("Device unavailable") from None
        _cache = (now + 3, nodes, count)
    expires, nodes, count = _cache
    if (
        time.clock_gettime(time.CLOCK_BOOTTIME) >= expires
        or not nodes.get(ip)
        or (unique and count != 1)
    ):
        raise ValueError("Device unavailable")
    return nodes[ip]
