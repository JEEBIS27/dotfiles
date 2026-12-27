import QtQuick
import IslandBackend
import "../common/Motion.js" as Motion

// The timer page and its compact indicator share the same noon origin.
// Pause keeps the arc at the measured value and splits its tip into two bars.
Canvas {
    id: ring
    required property real fraction
    required property bool running
    required property bool active
    property real lineWidth: 5
    property bool completed: false
    property real flash: 0
    readonly property color accent: StyleTokens.accent
    readonly property color pauseInk: StyleTokens.onAccent
    readonly property color trackColor: Qt.alpha(StyleTokens.textPrimary, 0.15)
    readonly property bool reduced: Qt.styleHints.accessibility.motionPreference === Qt.MotionPreference.ReducedMotion
    property real amount: Motion.clamp(fraction)
    property real pause: active && !running && !completed ? 1 : 0
    Accessible.ignored: true
    Behavior on amount {
        enabled: ring.visible && ring.running && !ring.reduced
        NumberAnimation { duration: Motion.morph; easing.type: Easing.OutCubic }
    }
    Behavior on pause {
        enabled: ring.visible && !ring.reduced
        NumberAnimation { duration: Motion.toggle; easing.type: Easing.OutCubic }
    }
    onVisibleChanged: requestPaint()
    onAccentChanged: requestPaint()
    onPauseInkChanged: requestPaint()
    onTrackColorChanged: requestPaint()
    onAmountChanged: requestPaint()
    onPauseChanged: requestPaint()
    onCompletedChanged: requestPaint()
    onFlashChanged: requestPaint()
    onLineWidthChanged: requestPaint()
    onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        ctx.clearRect(0, 0, width, height)
        const thick = lineWidth + (completed && !reduced ? flash : 0)
        const r = (Math.min(width, height) - thick) / 2
        if (r <= 0) return
        const start = -Math.PI / 2
        const end = start - amount * 2 * Math.PI
        ctx.translate(width / 2, height / 2)
        ctx.lineCap = "round"
        ctx.lineWidth = thick
        ctx.strokeStyle = trackColor
        ctx.beginPath()
        ctx.arc(0, 0, r, 0, 2 * Math.PI)
        ctx.stroke()
        ctx.strokeStyle = accent
        if (completed) {
            ctx.beginPath()
            ctx.arc(0, 0, r, 0, 2 * Math.PI)
            ctx.stroke()
            if (flash > 0 && !reduced) {
                ctx.globalAlpha = flash * 0.65
                ctx.lineWidth = Math.max(1, lineWidth / 2)
                ctx.beginPath()
                ctx.arc(0, -r, (1 - flash) * r * 1.6, 0, 2 * Math.PI)
                ctx.stroke()
            }
        } else if (amount > 0) {
            ctx.beginPath()
            ctx.arc(0, 0, r, start, end, true)
            ctx.stroke()
            if (pause > 0) {
                const size = thick * pause
                const inside = Math.max(0, r - size * 1.1)
                ctx.translate(inside * Math.cos(end), inside * Math.sin(end))
                ctx.fillStyle = accent
                ctx.beginPath()
                ctx.arc(0, 0, 1.48 * size, 0, 2 * Math.PI)
                ctx.fill()
                ctx.strokeStyle = pauseInk
                ctx.lineWidth = Math.max(1, size * 0.53)
                ctx.beginPath()
                for (const x of [-size * 0.48, size * 0.48]) {
                    ctx.moveTo(x, -size * 0.65)
                    ctx.lineTo(x, size * 0.65)
                }
                ctx.stroke()
            }
        }
    }
}
