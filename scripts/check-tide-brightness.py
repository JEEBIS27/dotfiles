"""Run the packaged IslandBackend against isolated backlight and DDC commands."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time


INVALID = ("malformed", "out-of-range", "failure", "multiple")
CASES = ("backlight", "ddc", "zero", "write_failure", *INVALID)
DISPLAY = """Display 1
   I2C bus: /dev/i2c-4
   DRM connector: card0-HDMI-A-1
   Monitor: HKC:Panel:example
"""


def fake_command(command, args):
    case = os.environ["TIDE_BRIGHTNESS_CASE"]
    with open("calls", "a") as log:
        print(json.dumps([command, *args]), file=log)
    value = Path("value")
    if command == "brightnessctl":
        if case != "backlight":
            return 1
        if "set" in args:
            value.write_text(str(int(args[-1].removesuffix("%")) * 2))
        raw = int(value.read_text())
        print(f"panel,backlight,{raw},{raw // 2}%,200")
    elif "detect" in args:
        print(DISPLAY)
        if case == "multiple":
            print(DISPLAY.replace("Display 1", "Display 2").replace("i2c-4", "i2c-5")
                  .replace("HDMI-A-1", "HDMI-A-2").replace("example", "other"))
    elif "getvcp" in args:
        if case == "failure":
            return 1
        print("VCP 10 C 100 0" if case == "malformed" else f"VCP 10 C {value.read_text()} 200")
    elif "setvcp" in args:
        # Keep the first request in flight while the next two are queued.
        time.sleep(0.12)
        if case == "write_failure":
            return 1
        value.write_text(args[args.index("setvcp") + 2])
    else:
        return 2
    return 0


def check_calls(case, calls):
    assert calls[0] == ["brightnessctl", "--class=backlight", "-m"], calls
    ddc = [args for command, *args in calls if command == "ddcutil"]
    if case == "backlight":
        assert not ddc, calls
        assert ["brightnessctl", "--class=backlight", "set", "65%"] in calls, calls
        return
    assert ddc and "detect" in ddc[0], calls
    writes = []
    for args in ddc:
        assert "--noconfig" in args and "--terse" in args, calls
        if "detect" in args:
            continue
        assert case != "multiple", calls
        assert args[args.index("--bus") + 1] == "4", calls
        assert args[args.index("--mfg") + 1] == "HKC", calls
        if "setvcp" in args:
            assert "--verify" in args, calls
            index = args.index("setvcp")
            assert args[index + 1] == "10", calls
            writes.append(int(args[index + 2]))
        else:
            assert args[args.index("getvcp") + 1] == "10", calls
    if case != "multiple":
        assert any("getvcp" in args for args in ddc), calls
    if case == "ddc":
        assert writes in ([60, 160], [160]), calls
    elif case == "write_failure":
        assert writes == [60], calls
    else:
        assert not writes, calls


def run_case(out, qt, base, case, home):
    # Keep PATH exclusive to the two fakes, even on a machine with real displays.
    bins = home / "mock-brightness"
    bins.mkdir()
    for name in ("brightnessctl", "ddcutil"):
        path = bins / name
        path.write_text(f"#!{sys.executable} -I\n" + Path(__file__).read_text())
        path.chmod(0o700)
    (home / "value").write_text({"backlight": "50", "zero": "0", "out-of-range": "201"}.get(case, "100"))
    bus = f"unix:path={home}/no-bus"
    env = {
        "HOME": str(home), "XDG_RUNTIME_DIR": str(home), "PATH": str(bins),
        "DBUS_SESSION_BUS_ADDRESS": bus, "DBUS_SYSTEM_BUS_ADDRESS": bus,
        "QT_QPA_PLATFORM": "offscreen", "QT_QUICK_BACKEND": "software",
        "QT_PLUGIN_PATH": str(base / "lib/qt-6/plugins"),
        "QML_IMPORT_PATH": f"{out}/lib/qt6/qml:{qt}/lib/qt-6/qml",
        "TIDE_BRIGHTNESS_CASE": case, "LANG": "C.UTF-8",
    }
    fixture = Path(__file__).resolve().parent / "fixtures/tst_TideBrightness.qml"
    method = "unavailable" if case in INVALID else case
    subprocess.run([qt / "bin/qmltestrunner", "-input", fixture,
                    f"TideBrightness::test_{method}", "-silent"],
                   cwd=home, env=env, check=True, timeout=20)
    check_calls(case, [json.loads(line) for line in (home / "calls").read_text().splitlines()])
    print(f"PASS {case}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path, help="built tide-island store path")
    parser.add_argument("--case", choices=CASES)
    args = parser.parse_args()
    out = args.out.resolve(strict=True)
    refs = subprocess.check_output(["nix-store", "-q", "--references", out], text=True)
    # Match the Qt libraries used by this package, not a different system Qt.
    qt = next(Path(p) for p in refs.splitlines() if (Path(p) / "bin/qmltestrunner").is_file())
    base = next(Path(p) for p in refs.splitlines()
                if (Path(p) / "lib/qt-6/plugins/platforms/libqoffscreen.so").is_file())
    for case in ([args.case] if args.case else CASES):
        with tempfile.TemporaryDirectory(prefix="tide-brightness-") as tmp:
            run_case(out, qt, base, case, Path(tmp))


if __name__ == "__main__":
    name = Path(sys.argv[0]).name
    if name in ("brightnessctl", "ddcutil"):
        sys.exit(fake_command(name, sys.argv[1:]))
    main()
