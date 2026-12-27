"""Record a Wayland output and publish only a complete MP4."""

from datetime import datetime
import json
from pathlib import Path
import signal
import subprocess
import sys
from tempfile import TemporaryDirectory


def main():
    child = None
    stopping = False

    def stop(_signal, _frame):
        nonlocal stopping
        if not stopping:
            stopping = True
            if child is not None:
                child.send_signal(signal.SIGINT)

    signal.signal(signal.SIGINT, stop)
    signal.signal(signal.SIGTERM, stop)

    output = sys.argv[1] if len(sys.argv) > 1 else ""
    if not output:
        child = subprocess.Popen(["slurp", "-o", "-f", "%o"], stdout=subprocess.PIPE, text=True)
        output = child.communicate()[0].strip()
        child = None
    if not output or stopping:
        return 0

    home = Path.home()
    documents = Path(subprocess.check_output(["xdg-user-dir", "DOCUMENTS"], text=True).strip())
    if documents == home:
        documents = home / "Documents"
    documents.mkdir(parents=True, exist_ok=True)
    name = datetime.now().strftime("screen-recording-%Y-%m-%d_%H-%M-%S-%f.mp4")
    with TemporaryDirectory(dir=documents, prefix=".tide-recording-") as directory:
        temporary = Path(directory) / name
        child = subprocess.Popen([
            "wf-recorder", "-o", output, "--no-dmabuf", "-r", "30",
            "-c", "libx264", "-x", "yuv420p", "-f", str(temporary),
        ], stdout=sys.stderr)
        if stopping:
            child.send_signal(signal.SIGINT)
        else:
            print(json.dumps({"recording": True}), flush=True)
        result = child.wait()
        child = None
        if result != 0:
            raise RuntimeError("Could not record the selected display.")
        stream = subprocess.check_output([
            "ffprobe", "-v", "error", "-select_streams", "v:0",
            "-show_entries", "stream=codec_name", "-of", "csv=p=0", str(temporary),
        ], text=True)
        if not stream.strip():
            raise RuntimeError("No video was recorded.")
        destination = documents / name
        temporary.rename(destination)
        print(json.dumps({"saved": str(destination)}), flush=True)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, RuntimeError, subprocess.CalledProcessError) as error:
        print(json.dumps({"error": str(error)}), flush=True)
        sys.exit(1)
