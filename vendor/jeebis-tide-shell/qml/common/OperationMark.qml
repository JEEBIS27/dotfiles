import QtQuick
import "Motion.js" as Motion

// Each of the 25 points has a corresponding point on every other mark.
// Preserve the current curve, including the angle of a busy arc, on reversal.
Canvas {
    id: mark
    property string stateName: "arrow"
    property color ink: "white"
    property real weight: 2.2
    property bool ready: false
    readonly property bool motion: visible && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    property real progress: 1
    property real angle: 0
    property var previous: []
    property string destination: "arrow"
    implicitWidth: 22
    implicitHeight: 22
    Accessible.ignored: true

    function point(kind, t) {
        if (kind === "busy") {
            const a = (1.5 * t - 0.5) * Math.PI + (motion ? angle : 0)
            return [12 + 8 * Math.cos(a), 12 + 8 * Math.sin(a)]
        }
        const vertices = kind === "check" ? [[4,12],[7,15],[10,18],[15,12],[20,6]]
            : kind === "error" ? [[6,6],[18,18],[12,12],[18,6],[6,18]]
            : [[4,12],[19,12],[13,6],[19,12],[13,18]]
        const i = Math.min(3, Math.floor(t * 4))
        const a = vertices[i], b = vertices[i + 1]
        return [Motion.mix(a[0], b[0], t * 4 - i), Motion.mix(a[1], b[1], t * 4 - i)]
    }
    function sample(i) {
        const target = point(destination, i / 24)
        const from = previous[i]
        if (!from || progress >= 1) return target
        return [Motion.mix(from[0], target[0], progress), Motion.mix(from[1], target[1], progress)]
    }
    onStateNameChanged: {
        if (!ready) return
        change.stop()
        const path = []
        if (motion) for (let i = 0; i <= 24; ++i) path.push(sample(i))
        previous = path
        destination = stateName
        if (motion) change.restart()
        else { progress = 1; requestPaint() }
    }
    Component.onCompleted: { destination = stateName; ready = true; requestPaint() }
    onMotionChanged: {
        if (!motion) { change.stop(); progress = 1 }
        requestPaint()
    }
    onInkChanged: requestPaint()
    onProgressChanged: requestPaint()
    onAngleChanged: if (destination === "busy") requestPaint()
    NumberAnimation on angle {
        running: mark.motion && mark.destination === "busy"
        from: 0; to: Math.PI * 2
        loops: Animation.Infinite
        duration: 970
    }
    NumberAnimation {
        id: change
        target: mark; property: "progress"
        from: 0; to: 1; duration: Motion.toggle
        easing.type: Easing.InOutCubic
    }
    onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        ctx.clearRect(0, 0, width, height)
        ctx.scale(width / 24, height / 24)
        ctx.strokeStyle = ink
        ctx.lineWidth = weight
        ctx.lineCap = "round"
        ctx.lineJoin = "round"
        ctx.beginPath()
        for (let i = 0; i <= 24; ++i) {
            const p = sample(i)
            if (i === 0) ctx.moveTo(p[0], p[1])
            else ctx.lineTo(p[0], p[1])
        }
        ctx.stroke()
    }
}
