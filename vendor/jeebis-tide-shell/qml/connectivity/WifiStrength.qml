import QtQuick
import "../common/Motion.js" as Motion

// A bounded image also clips reliably inside a Flickable on the software renderer.
Canvas {
    id: root
    required property color ink
    required property int strength
    property real activation: 1
    property bool scanning: false
    property real scan: 0
    readonly property bool moving: scanning && visible && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    onActivationChanged: requestPaint()
    onMovingChanged: requestPaint()
    onScanChanged: requestPaint()
    NumberAnimation on scan {
        running: root.moving
        from: 0; to: 1; duration: Motion.breathe * 0.67
        loops: Animation.Infinite
    }
    width: 20
    height: 20
    Accessible.ignored: true
    onCanvasSizeChanged: requestPaint()
    onInkChanged: requestPaint()
    onStrengthChanged: requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        ctx.clearRect(0, 0, width, height);
        // Center the same geometry in the detail row and the larger radio switch.
        ctx.translate(width / 2, height / 2);
        const unit = Math.min(width, height) / 20;
        ctx.scale(unit, unit);
        ctx.strokeStyle = ink;
        ctx.fillStyle = ink;
        ctx.lineWidth = 1.8;
        ctx.lineCap = "round";
        const waves = strength < 0 ? 3 : Math.ceil(Math.min(strength, 100) * 3 / 100);
        for (let i = 0; i < 3; ++i) {
            const wave = Motion.smooth(activation * 1.55 - 0.275 * i)
            const light = moving ? 0.68 + 0.32 * Math.cos(Math.PI * 2 * (scan - i / 3)) : 1
            ctx.globalAlpha = (i < waves ? 1 : 0.24) * light
            ctx.beginPath();
            const sweep = Math.PI * (0.16 + 0.09 * wave)
            ctx.arc(0, 6, 4.3 + i * 4.05, -Math.PI / 2 - sweep, -Math.PI / 2 + sweep)
            ctx.stroke();
        }
        ctx.globalAlpha = 1;
        ctx.beginPath();
        ctx.arc(0, 6, 1.5, 0, 2 * Math.PI);
        ctx.fill();
    }
}
