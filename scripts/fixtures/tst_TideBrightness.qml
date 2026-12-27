// python3 scripts/check-tide-brightness.py /nix/store/...-tide-island-...
import QtQuick
import QtCore
import QtTest
import IslandBackend 1.0

TestCase {
    name: "TideBrightness"
    // A plain qmltestrunner invocation must never send commands to a display.
    readonly property bool isolated: ["brightnessctl", "ddcutil"].every(
        name => StandardPaths.findExecutable(name).toString().endsWith("/mock-brightness/" + name))
    SignalSpy {
        id: snapshots
        target: isolated ? SystemServices : null
        signalName: "brightnessSnapshotReady"
    }
    SignalSpy {
        id: writes
        target: isolated ? SystemServices : null
        signalName: "brightnessSetFinished"
    }
    function initTestCase() {
        if (!isolated) skip("Requires the isolated brightness test driver")
    }
    function readLevel(expected) {
        SystemServices.requestBrightness()
        tryCompare(snapshots, "count", 1, 8000)
        const [value, error] = snapshots.signalArguments[0]
        compare(value, expected)
        compare(error.length > 0, expected < 0)
        snapshots.clear()
    }
    function expectWrite(level) {
        tryVerify(() => writes.signalArguments.some(args =>
            args[0] === level && args[1] && args[2] === ""), 8000)
        tryVerify(() => snapshots.signalArguments.some(args =>
            args[0] === level && args[1] === ""), 8000)
        compare(snapshots.signalArguments[snapshots.count - 1][0], level)
    }
    function test_backlight() {
        readLevel(0.25)
        SystemServices.setBrightness(0.65)
        expectWrite(0.65)
    }
    function test_ddc() {
        readLevel(0.5)
        SystemServices.setBrightness(0.3)
        SystemServices.setBrightness(0.7)
        SystemServices.setBrightness(0.8)
        expectWrite(0.8)
    }
    function test_write_failure() {
        readLevel(0.5)
        SystemServices.setBrightness(0.3)
        SystemServices.setBrightness(0.8)
        tryCompare(writes, "count", 1, 8000)
        compare(writes.signalArguments[0][1], false)
        verify(writes.signalArguments[0][2] !== "")
        tryCompare(snapshots, "count", 1, 8000)
        compare(snapshots.signalArguments[0][0], -1)
        verify(snapshots.signalArguments[0][1] !== "")
    }
    function test_zero() { readLevel(0) }
    function test_unavailable() { readLevel(-1) }
}
