"""Live PipeWire capture links. Do not retain client names, titles or media data."""
import asyncio
import json


def source(props):
    media = props.get("media.class", "")
    role = str(props.get("media.role", "")).lower()
    if media == "Audio/Source" and props.get("device.class") != "monitor":
        return "microphone"
    if media not in ("Video/Source", "Stream/Output/Video", "Video/Source/Virtual"):
        return None
    # Niri's raw PipeWire stream sets media.name to niri-screen-cast-src.
    names = " ".join(str(props.get(k, "")) for k in ("node.name", "media.name", "application.name")).lower()
    if role in ("camera", "webcam") or props.get("device.api") in ("v4l2", "libcamera") or \
            props.get("api.v4l2.path") or names.startswith(("v4l2_input.", "libcamera_input.")):
        return "camera"
    if role in ("screen", "screencast") or any(tag in names for tag in (
            "screen-cast", "screencast", "screen_cast", "xdpw", "xdg-desktop-portal", "niri-screen")):
        return "screen"
    return None


class CaptureGraph:
    def __init__(self):
        self.nodes = {}
        self.links = {}

    def update(self, objects):
        for item in objects:
            oid, info = item["id"], item.get("info")
            if info is None:
                self.nodes.pop(oid, None)
                self.links.pop(oid, None)
            elif item.get("type") == "PipeWire:Interface:Node" or oid in self.nodes:
                active, kind, stream = self.nodes.get(oid, (False, None, ""))
                if "props" in info:
                    kind = source(info["props"])
                    stream = info["props"].get("media.class", "")
                if "state" in info:
                    active = info["state"] == "running"
                self.nodes[oid] = active, kind, stream
            elif item.get("type") == "PipeWire:Interface:Link" or oid in self.links:
                active, src, dst = self.links.get(oid, (False, None, None))
                if "state" in info:
                    active = info["state"] == "active"
                self.links[oid] = active, info.get("output-node-id", src), info.get("input-node-id", dst)
        # An idle webcam, an output monitor, or permission to record is not use.
        # Search backwards from capture clients through any active filters.
        incoming = {}
        for active, src, dst in self.links.values():
            if active:
                incoming.setdefault(dst, set()).add(src)
        stack = [i for i, (running, _, media) in self.nodes.items()
                 if running and media in ("Stream/Input/Audio", "Stream/Input/Video")]
        seen, using = set(), set()
        while stack:
            oid = stack.pop()
            if oid in seen or oid not in self.nodes:
                continue
            seen.add(oid)
            running, kind, _ = self.nodes[oid]
            if not running:
                continue
            if kind:
                using.add(kind)
            stack.extend(incoming.get(oid, ()))
        return frozenset(using)


async def watch_capture(report):
    # pw-dump -m emits a snapshot followed by arrays of changes. Only the top
    # level closing bracket is unindented. Rebuild from scratch on reconnect.
    while True:
        proc = None
        try:
            proc = await asyncio.create_subprocess_exec(
                "pw-dump", "-N", "-m", stdout=-1, stderr=asyncio.subprocess.DEVNULL,
                limit=16 * 1024 * 1024)
            graph = CaptureGraph()
            while True:
                frame = await proc.stdout.readuntil(b"\n]\n")
                report(graph.update(json.loads(frame)))
                del frame
        except (OSError, ValueError, KeyError, TypeError, asyncio.IncompleteReadError, asyncio.LimitOverrunError):
            pass
        finally:
            if proc is not None:
                if proc.returncode is None:
                    try:
                        proc.kill()
                    except ProcessLookupError:
                        pass
                await proc.wait()
        await asyncio.sleep(4)
