import QtQuick
import IslandBackend
import "../common/Motion.js" as Motion

// The switch indicates radio power. The separate perimeter follows the
// adapter job, and only an observed new connection can turn it into a check.
Canvas {
    id: ring
    required property bool working
    required property bool searching
    required property bool failed
    required property var links
    readonly property bool reduced: Qt.styleHints.accessibility.motionPreference === Qt.MotionPreference.ReducedMotion
    readonly property bool active: working || searching
    property bool ready: false
    property var previous: []
    property real phase: 0
    property real finish: 0
    property int outcome: 0
    Accessible.ignored: true
    antialiasing: true

    function result(value) {
        if (!ready || !visible) return
        resolve.stop()
        outcome = value
        finish = reduced ? 1 : 0
        if (!reduced) resolve.start()
        dismiss.restart()
        requestPaint()
    }
    Component.onCompleted: { previous = links; ready = true }
    onLinksChanged: {
        if (links.some(item => item && !previous.includes(item))) result(1)
        previous = links
    }
    onFailedChanged: if (failed) result(-1)
    function reset() {
        dismiss.stop()
        resolve.stop()
        finish = 0
        outcome = 0
        requestPaint()
    }
    onVisibleChanged: if (!visible) reset()
    onReducedChanged: if (reduced && outcome) { resolve.stop(); finish = 1 }
    onWorkingChanged: if (working) reset()
    onActiveChanged: requestPaint()
    onPhaseChanged: requestPaint()
    onFinishChanged: requestPaint()
    onCanvasSizeChanged: requestPaint()
    Connections {
        target: StyleTokens
        function onThemeChanged() { ring.requestPaint() }
    }
    NumberAnimation on phase {
        running: ring.active && !ring.outcome && !ring.reduced && ring.visible
        loops: Animation.Infinite
        from: 0; to: 1
        duration: Motion.breathe * 0.68
    }
    NumberAnimation {
        id: resolve
        target: ring; property: "finish"
        from: 0; to: 1; duration: Motion.morph
        easing.type: Easing.InOutCubic
    }
    Timer { id: dismiss; interval: 980; onTriggered: ring.reset() }
    onPaint: {
        const c = getContext("2d")
        c.reset()
        c.clearRect(0, 0, width, height)
        if (!active && !outcome) return
        const r = width / 2 - 1.5
        const x = width / 2, y = height / 2
        const cx = x + r * 0.7, cy = y + r * 0.7
        const t = outcome ? finish : 0
        if (t > 0) {
            c.beginPath()
            c.fillStyle = StyleTokens.panel
            c.arc(cx, cy, t * 8.4, 0, Math.PI * 2)
            c.fill()
        }
        c.lineWidth = 2.1
        c.strokeStyle = outcome < 0 ? StyleTokens.error : outcome > 0 ? StyleTokens.success : StyleTokens.accent
        c.lineCap = c.lineJoin = "round"
        c.beginPath()
        for (let i = 0; i <= 24; ++i) {
            const u = i / 24
            const a = 2 * Math.PI * phase + 4.3 * u
            const endX = outcome < 0 ? cx : cx + 9 * u - 4.5
            const endY = outcome < 0 ? cy - 4 + 5 * u : cy + (u < 1/3 ? 9 * u : 6 - 9 * u)
            const px = Motion.mix(x + r * Math.cos(a), endX, t)
            const py = Motion.mix(y + r * Math.sin(a), endY, t)
            if (i === 0) c.moveTo(px, py)
            else c.lineTo(px, py)
        }
        c.stroke()
        if (outcome < 0 && t > 0) {
            c.beginPath()
            c.fillStyle = StyleTokens.error
            c.arc(cx, cy + 4, t * 1.2, 0, 2 * Math.PI)
            c.fill()
        }
    }
}
