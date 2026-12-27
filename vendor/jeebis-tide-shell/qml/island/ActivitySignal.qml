pragma ComponentBehavior: Bound
import QtQuick
import IslandBackend
import "../common/Motion.js" as Motion
import "ActivityMorph.js" as Morph

Item {
    id: mark
    required property var row
    property bool animateCompletion: true
    readonly property bool motion: visible && animateCompletion
        && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    property string identity: ""
    property string stateName: ""
    property var origin: null
    property var targetPose: null
    property real progress: 1
    property real phase: 0
    readonly property bool restingDots: stateName === "dots" && progress >= 1
    readonly property color ink: stateName === "ask" ? StyleTokens.warning
        : ["failed", "recording", "saving"].includes(stateName) ? StyleTokens.error
        : stateName === "check" ? StyleTokens.success : StyleTokens.accent
    implicitWidth: 23
    implicitHeight: 21
    Accessible.ignored: true

    function sample() {
        return Morph.blend(origin, targetPose, Motion.smooth(progress / (stateName === "check" ? 0.64 : 1)))
    }
    function updateMark() {
        const next = Morph.mode(row)
        const id = row?.id || ""
        const same = next === stateName && identity === id
        if (same && next !== "ring") return
        if (same && Number(row.value) === lastValue) return
        const carry = motion && !!id && id === identity && !!stateName && !!next
        const before = carry ? mark.sample() : null
        change.stop()
        origin = before
        targetPose = Morph.pose(next, row?.value)
        stateName = next
        identity = id
        lastValue = Number(row?.value)
        if (carry || (motion && next === "check")) {
            change.duration = same ? Motion.press : next === "check" ? Motion.result : Motion.morph
            change.start()
        } else progress = 1
        drawing.requestPaint()
    }
    property real lastValue: NaN
    // A history row can disappear or change its parent in the same event
    // loop as an update. The queued work must share the delegate's lifetime.
    Timer {
        id: refresh
        interval: 0
        onTriggered: mark.updateMark()
    }
    onRowChanged: refresh.restart()
    Component.onCompleted: {
        refresh.stop()
        mark.updateMark()
    }
    onProgressChanged: drawing.requestPaint()
    onMotionChanged: if (!motion) {
        change.stop()
        progress = 1
    }
    Connections {
        target: StyleTokens
        function onThemeChanged() { drawing.requestPaint() }
    }
    NumberAnimation {
        id: change
        target: mark; property: "progress"
        from: 0; to: 1
    }
    NumberAnimation on phase {
        running: mark.motion && mark.restingDots
        from: 0; to: 2 * Math.PI; duration: 1500
        loops: Animation.Infinite
    }
    // Idle work only changes the opacity of three scene-graph nodes.
    Repeater {
        model: 3
        Rectangle {
            required property int index
            visible: mark.restingDots
            width: mark.width * 4 / 23; height: width
            radius: width / 2
            x: (2.5 + index * 7) * mark.width / 23
            y: (mark.height - height) / 2
            color: StyleTokens.accent
            opacity: mark.motion ? 0.68 + 0.32 * Math.cos(mark.phase - index * 1.6) : 1
        }
    }

    Canvas {
        id: drawing
        anchors.fill: parent
        visible: !mark.restingDots && !!mark.stateName
        antialiasing: true
        onVisibleChanged: if (visible) requestPaint()
        scale: mark.motion && mark.stateName === "failed"
            ? 1 - 0.12 * Math.sin(Math.PI * mark.progress) : 1
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.clearRect(0, 0, width, height)
            if (!mark.targetPose || !mark.stateName) return
            const pose = mark.sample()
            // Use the short edge for the ring even inside a rectangular slot.
            const scale = Math.min(width, height) / 20
            ctx.translate(width / 2, height / 2)
            ctx.scale(Motion.mix(width / 23, scale, pose.track),
                Motion.mix(Math.min(1, height / 18), scale, pose.track))
            ctx.translate(-11.5, -9)
            ctx.lineCap = "round"
            if (pose.track > 0) {
                ctx.lineWidth = Morph.ringWidth
                ctx.strokeStyle = Qt.alpha(StyleTokens.textPrimary, 0.18 * pose.track)
                ctx.beginPath()
                ctx.arc(11.5, 9, Morph.ringRadius, 0, Math.PI * 2)
                ctx.stroke()
            }
            if (pose.record > 0) {
                const size = pose.record * 10, radius = Math.min(size / 2, pose.round)
                ctx.beginPath()
                ctx.fillStyle = StyleTokens.error
                ctx.roundedRect(11.5 - size / 2, 9 - size / 2, size, size, radius, radius)
                ctx.fill()
            }
            if (pose.disc > 0) {
                ctx.fillStyle = mark.stateName === "ask" ? StyleTokens.warning : mark.ink
                circle(ctx, 11.5, 9, pose.disc * 8.8)
            }
            const pigment = Qt.tint(mark.ink, Qt.alpha(StyleTokens.panel, pose.disc))
            if (pose.pen > 0) {
                ctx.lineWidth = pose.pen
                ctx.strokeStyle = pigment
                ctx.fillStyle = pigment
                if (pose.track === 1) {
                    // One continuous path avoids a seam at the half-way point.
                    ctx.beginPath()
                    ctx.moveTo(pose.left[0], pose.left[1])
                    curves(ctx, pose.left)
                    curves(ctx, pose.right)
                    if (pose.fraction === 1) ctx.closePath()
                    ctx.stroke()
                } else {
                    stroke(ctx, pose.left)
                    stroke(ctx, pose.right)
                }
            }
            if (pose.dot > 0) {
                ctx.fillStyle = pigment
                circle(ctx, pose.point[0], pose.point[1], pose.dot)
            }
            if (pose.rays > 0) {
                const wave = mark.stateName === "check" ? Motion.smooth((mark.progress - 0.44) / 0.56) : 1
                const radius = 4 + wave * 4.15
                ctx.lineWidth = 1.5
                ctx.globalAlpha = pose.rays * wave
                for (let i = 0; i < 6; ++i) {
                    const a = (i + 0.5) * Math.PI / 3
                    const x = Math.sin(a) * 1.25, y = Math.cos(a)
                    ctx.strokeStyle = StyleTokens.spectrum[i]
                    ctx.beginPath()
                    ctx.moveTo(11.5 + x * radius, 9 + y * radius)
                    ctx.lineTo(11.5 + x * 8.5, 9 + y * 8.5)
                    ctx.stroke()
                }
            }
        }
        function circle(ctx, x, y, radius) {
            ctx.beginPath()
            ctx.arc(x, y, radius, 0, Math.PI * 2)
            ctx.fill()
        }
        function stroke(ctx, p) {
            if (p[0] === p[12] && p[1] === p[13]) {
                circle(ctx, p[0], p[1], ctx.lineWidth / 2)
                return
            }
            ctx.beginPath()
            ctx.moveTo(p[0], p[1])
            curves(ctx, p)
            ctx.stroke()
        }
        function curves(ctx, p) {
            ctx.bezierCurveTo(p[2], p[3], p[4], p[5], p[6], p[7])
            ctx.bezierCurveTo(p[8], p[9], p[10], p[11], p[12], p[13])
        }
    }
}
