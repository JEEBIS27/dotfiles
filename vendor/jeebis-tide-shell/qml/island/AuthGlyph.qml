import QtQuick
import IslandBackend
import "../common/Motion.js" as Motion
import "ActivityMorph.js" as Morph

// The same two fingerprint ridges draw the check, cross and padlock shackle.
// A successful validation alone does not imply a cached sudo timestamp.
Item {
    id: glyph
    property string phase: ""
    property string identity: ""
    property bool cacheConfirmed: false
    property bool compactDock: false
    implicitWidth: 26
    implicitHeight: 26
    Accessible.ignored: true

    readonly property bool motion: visible && opacity > 0 && width > 0 && height > 0
        && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    readonly property bool sensing: phase === "waiting" || phase === "reading"
    property bool dockReady: false
    readonly property string targetState: dockReady && phase === "success" && cacheConfirmed ? "cached" : phase
    property real cycle: 0
    property real turn: 0
    property real exitTurn: 0
    property real progress: 1
    property string shownIdentity: ""
    property string shownState: ""
    property var previous: null
    property var goal: pose("")
    readonly property var frame: Morph.blend(previous, goal,
        Motion.smooth(progress / (shownState === "success" ? 0.63 : 1)))
    readonly property real dockAmount: compactDock && phase === "success" ? frame.lock : 0
    scale: 1 - dockAmount * 9 / 26

    function pose(state) {
        return { busy: Number(state === "processing"), check: Number(state === "success"),
            cross: Number(["failure", "cancelled", "interrupted"].includes(state)),
            lock: Number(state === "cached" || state === "expired"), closed: Number(state === "expired") }
    }
    function updatePose() {
        if (shownState === targetState && shownIdentity === identity) return
        const carry = motion && !!shownState && shownIdentity === identity && !!targetState
        const source = carry ? frame : targetState === "expired" && motion ? pose("cached") : null
        if (shownState === "processing") exitTurn = turn > 180 ? turn - 360 : turn
        finish.stop()
        previous = source
        goal = pose(targetState)
        shownIdentity = identity
        shownState = targetState
        if (source && !(sensing && !source.cross && !source.lock && !source.check && !source.busy)) {
            finish.duration = targetState === "success" ? Motion.result
                : targetState === "cached" ? Motion.travel : Motion.morph
            finish.start()
        } else progress = 1
        ink.requestPaint()
    }
    function schedule() {
        dockReady = false
        pause.stop()
        if (phase === "success" && motion) pause.start()
        refresh.restart()
    }
    // A list or side button can vanish before a queued pose update runs.
    Timer {
        id: refresh
        interval: 0
        onTriggered: glyph.updatePose()
    }
    Timer {
        id: pause
        interval: 2 * Motion.result
        onTriggered: glyph.dockReady = true
    }
    Component.onCompleted: schedule()
    onPhaseChanged: schedule()
    onIdentityChanged: schedule()
    onTargetStateChanged: refresh.restart()
    onMotionChanged: {
        if (!motion) {
            pause.stop()
            finish.stop()
            progress = 1
        }
        ink.requestPaint()
    }
    onTurnChanged: ink.requestPaint()
    NumberAnimation on turn {
        running: glyph.motion && glyph.shownState === "processing"
        from: 0; to: 360; duration: 1100
        loops: Animation.Infinite
    }
    onProgressChanged: ink.requestPaint()
    onCycleChanged: if (phase === "reading") ink.requestPaint()
    NumberAnimation on cycle {
        running: glyph.motion && glyph.sensing
        from: 0; to: 1
        duration: glyph.phase === "waiting" ? Motion.breathe : 1450
        loops: Animation.Infinite
    }
    NumberAnimation {
        id: finish
        target: glyph; property: "progress"
        from: 0; to: 1
    }
    Connections {
        target: StyleTokens
        function onThemeChanged() { ink.requestPaint() }
    }

    Canvas {
        id: ink
        anchors.centerIn: parent
        width: Math.min(glyph.width, glyph.height)
        height: width
        antialiasing: true
        opacity: glyph.motion && glyph.phase === "waiting"
            ? 0.84 + 0.16 * Math.cos(glyph.cycle * 2 * Math.PI) : 1
        transform: Translate {
            x: glyph.phase === "failure" && glyph.motion
                ? 0.095 * ink.width * Math.sin(glyph.progress * 4 * Math.PI) * (1 - glyph.progress) : 0
        }
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.clearRect(0, 0, width, height)
            if (!glyph.phase) return
            ctx.scale(width / 28, height / 28)
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            const p = glyph.frame
            const t = Math.min(1, p.check + p.cross + p.lock + p.busy)
            ctx.strokeStyle = Qt.tint(Qt.tint(Qt.tint(StyleTokens.accent, Qt.alpha(StyleTokens.success, p.check)),
                Qt.alpha(["cancelled", "interrupted"].includes(glyph.phase) ? StyleTokens.textSecondary : StyleTokens.error, p.cross)),
                Qt.alpha(StyleTokens.textSecondary, p.closed))
            if (glyph.phase === "reading") {
                const y = glyph.motion ? 14 - 14 * Math.cos(glyph.cycle * 2 * Math.PI) : 14
                const light = ctx.createLinearGradient(0, y - 9, 0, y + 9)
                light.addColorStop(0, Qt.alpha(StyleTokens.accent, 0.6))
                light.addColorStop(0.5, StyleTokens.textPrimary)
                light.addColorStop(1, Qt.alpha(StyleTokens.accent, 0.6))
                ctx.strokeStyle = light
            }
            if (t < 1) fingerprint(ctx, 1 - t)
            // The key identifies the request after the fingerprint has gone.
            // Keep it outside the arc's rotation and dock the result below it.
            const result = p.check + p.cross
            if (p.busy + result > 0) {
                ctx.save()
                ctx.globalAlpha = p.busy + result
                ctx.strokeStyle = StyleTokens.accent
                ctx.lineWidth = 2.4
                ctx.translate(14, 14)
                const size = 1 - 0.37 * p.busy
                ctx.scale(size, size)
                ctx.translate(-14, -14 + 1.5 * p.busy)
                ctx.beginPath()
                ctx.arc(7.5, 15.8, 4.3, 0, 2 * Math.PI)
                ctx.moveTo(10.55, 12.75)
                ctx.lineTo(19.5, 3.8)
                ctx.lineTo(22.6, 6.9)
                ctx.moveTo(16.3, 7)
                ctx.lineTo(18.6, 9.3)
                ctx.stroke()
                ctx.restore()
            }
            ctx.save()
            ctx.translate(14 + 5 * result, 14 + 6.3 * result)
            const scale = 1 + 0.35 * p.busy - 0.38 * result
            ctx.scale(scale, scale)
            ctx.translate(-14, -14)
            // The two central ridges form one rotating arc. Ease the last
            // angle back to zero along the shorter path when the result arrives.
            if (p.busy > 0 && glyph.motion) {
                const angle = glyph.shownState === "processing" ? glyph.turn : glyph.exitTurn * p.busy
                ctx.translate(14, 14)
                ctx.rotate(angle * Math.PI / 180)
                ctx.translate(-14, -14)
            }
            const trace = (ridge, check, cross, lock, arc) =>
                ridge * (1 - t) + check * p.check + cross * p.cross + lock * p.lock + arc * p.busy
            ctx.globalAlpha = 1
            ctx.lineWidth = trace(1.7, 2.85, 2.7, 2.2, 2.45) / scale
            ctx.beginPath()
            ctx.moveTo(trace(9.7, 5.7, 7, 9, 6), trace(25, 14.5, 7, 12, 14))
            ctx.bezierCurveTo(trace(11.8, 7.8, 10, 9, 6), trace(21, 16.6, 10, 6, 7.84),
                trace(11.5, 9.5, 12, 9, 12.67), trace(17.8, 18.3, 12, 2 + p.closed, 4),
                trace(11.5, 11.5, 14, 14, 18), trace(14, 20.3, 14, 2 + p.closed, 7.07))
            if (p.cross > 0) {
                ctx.lineTo(trace(11.5, 11.5, 21, 14, 18), trace(14, 20.3, 21, 2, 7.07))
                ctx.moveTo(trace(11.5, 11.5, 21, 14, 18), trace(14, 20.3, 7, 2, 7.07))
            }
            ctx.bezierCurveTo(trace(11.5, 15, 17, 16.8, 23.33), trace(10.7, 16.7, 11, 2 + p.closed, 10.15),
                trace(16.5, 18.5, 11, 19, 23.33), trace(10.7, 12.7, 17, 4.2 + p.closed, 17.85),
                trace(16.5, 22.3, 7, 19, 18), trace(14, 8.5, 21, 7 + p.closed, 20.93))
            if (p.closed > 0) ctx.lineTo(19, 7 + 5 * p.closed)
            ctx.stroke()
            if (p.lock > 0) {
                ctx.globalAlpha = p.lock
                ctx.beginPath()
                ctx.roundedRect(5.5, 12, 17, 13, 3, 3)
                ctx.moveTo(14, 17); ctx.lineTo(14, 20)
                ctx.stroke()
            }
            ctx.restore()
            if (glyph.shownState === "success" && glyph.progress < 1) rays(ctx, glyph.progress)
        }

        function fingerprint(ctx, opacity) {
            ctx.globalAlpha = opacity
            ctx.lineWidth = 1.7
            ctx.beginPath()
            ctx.moveTo(5.5, 5.5)
            ctx.bezierCurveTo(10, 1, 17.5, 1, 22.5, 5.5)
            ctx.moveTo(3.4, 8.5)
            ctx.quadraticCurveTo(1.7, 11.5, 2, 16)
            ctx.moveTo(24.6, 8.5)
            ctx.quadraticCurveTo(26.2, 11.5, 26, 16.5)
            ctx.moveTo(3.7, 20.5)
            ctx.bezierCurveTo(6, 17, 4, 12, 7, 8.8)
            ctx.bezierCurveTo(12, 2.7, 22.5, 5.6, 22.7, 14)
            ctx.quadraticCurveTo(22.7, 18, 24, 20.5)
            ctx.moveTo(6.6, 23.4)
            ctx.bezierCurveTo(9.5, 18.5, 7.2, 14, 9.4, 11)
            ctx.bezierCurveTo(12.3, 7.2, 19, 8.4, 19.5, 13)
            ctx.moveTo(19.7, 16.5)
            ctx.quadraticCurveTo(20, 21, 22, 23)
            ctx.moveTo(16.5, 14)
            ctx.quadraticCurveTo(16.2, 21, 19.1, 25)
            ctx.moveTo(13, 26)
            ctx.quadraticCurveTo(14, 24, 14, 22.3)
            ctx.stroke()
        }

        function rays(ctx, t) {
            const colors = StyleTokens.spectrum
            const radius = 7 + t * 6
            ctx.globalAlpha = Math.sin(t * Math.PI)
            ctx.lineWidth = 1.8
            for (let i = 0; i < 6; ++i) {
                const angle = (i + 0.5) * Math.PI / 3
                const x = Math.cos(angle), y = Math.sin(angle)
                ctx.strokeStyle = colors[i]
                ctx.beginPath()
                ctx.moveTo(14 + x * radius, 14 + y * radius)
                ctx.lineTo(14 + x * 13, 14 + y * 13)
                ctx.stroke()
            }
        }
    }
}
