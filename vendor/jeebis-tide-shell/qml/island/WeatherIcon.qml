pragma ComponentBehavior: Bound
import QtQuick
import "../common/Motion.js" as Motion

// The sun moves behind the same cloud that carries rain, snow and lightning.
// Only the changing strokes repaint, with no animation while the sky is still.
Canvas {
    id: root
    property string weatherType: "sunny"
    property string glyph: ""
    property color iconColor: "#f4c542"
    property string iconFontFamily: ""
    property real iconSize: 28
    implicitWidth: iconSize
    implicitHeight: iconSize
    Accessible.ignored: true

    readonly property bool motion: visible && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    readonly property bool clearSky: weatherType === "sunny" || weatherType === "clear"
    readonly property bool partly: weatherType === "partly_cloudy" || weatherType === "partly-cloudy"
    property real sun: clearSky || partly ? 1 : 0
    property real moon: glyph === "☾" ? 1 : 0
    property real cloud: clearSky ? 0 : 1
    property real rain: ["rain", "drizzle", "heavy_rain", "heavy-rain"].includes(weatherType) ? 1 : 0
    property real storm: ["thunder", "storm", "thunderstorm"].includes(weatherType) ? 1 : 0
    property real snow: ["snow", "sleet", "blizzard"].includes(weatherType) ? 1 : 0
    property real mist: ["fog", "mist", "haze"].includes(weatherType) ? 1 : 0
    property bool animateColor: true
    property color ink: iconColor

    component Turn: Behavior {
        enabled: root.motion
        NumberAnimation { duration: Motion.morph; easing.type: Easing.InOutCubic }
    }
    Turn on sun {}
    Turn on moon {}
    Turn on cloud {}
    Turn on rain {}
    Turn on storm {}
    Turn on snow {}
    Turn on mist {}
    Behavior on ink { enabled: root.motion && root.animateColor; ColorAnimation { duration: Motion.morph } }
    onSunChanged: requestPaint()
    onMoonChanged: requestPaint()
    onCloudChanged: requestPaint()
    onRainChanged: requestPaint()
    onStormChanged: requestPaint()
    onSnowChanged: requestPaint()
    onMistChanged: requestPaint()
    onInkChanged: requestPaint()
    onVisibleChanged: requestPaint()
    onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        ctx.clearRect(0, 0, width, height)
        const unit = Math.min(width, height) / 32
        if (unit <= 0) return
        ctx.translate(width / 2 - 16 * unit, height / 2 - 16 * unit)
        ctx.scale(unit, unit)
        ctx.fillStyle = ctx.strokeStyle = ink
        ctx.lineCap = ctx.lineJoin = "round"
        ctx.lineWidth = Math.max(2, 1.25 / unit)

        if (sun > 0) {
            ctx.save()
            ctx.translate(16 - cloud * 5, 16 - cloud * 5)
            const size = (1 - 0.29 * cloud) * (0.68 + 0.32 * sun)
            ctx.scale(size, size)
            ctx.globalAlpha = sun
            const r = 6.6 + 4.4 * moon
            ctx.beginPath()
            ctx.arc(0, 0, r, 0, 2 * Math.PI)
            ctx.fill()
            if (moon > 0) {
                ctx.globalCompositeOperation = "destination-out"
                ctx.globalAlpha = 1
                ctx.beginPath()
                ctx.arc(4.7, -4.7, 9.8 * moon, 0, 2 * Math.PI)
                ctx.fill()
            }
            ctx.globalCompositeOperation = "source-over"
            ctx.globalAlpha = (1 - moon) * sun
            ctx.beginPath()
            for (let i = 0; i < 8; ++i) {
                const a = i * Math.PI / 4
                const x = Math.cos(a), y = Math.sin(a)
                ctx.moveTo(10 * x, 10 * y)
                ctx.lineTo((14 - 4 * moon) * x, (14 - 4 * moon) * y)
            }
            ctx.stroke()
            ctx.restore()
        }
        if (cloud <= 0) return
        const wet = Math.max(rain, snow, mist, storm)
        ctx.translate(8 * (1 - cloud) + 3 * sun, 3 * sun - 4 * wet)
        const k = 1 - 0.13 * sun
        ctx.scale(k, k)
        ctx.beginPath()
        ctx.moveTo(8, 24)
        ctx.bezierCurveTo(0.6, 24, 0.4, 13, 8, 13)
        ctx.bezierCurveTo(10, 3, 23, 4, 24, 14)
        ctx.bezierCurveTo(31.7, 14, 31.7, 24, 24, 24)
        ctx.closePath()
        ctx.globalAlpha = cloud
        ctx.globalCompositeOperation = "destination-out"
        ctx.fill()
        ctx.globalCompositeOperation = "source-over"
        ctx.stroke()

        if (rain > 0 || snow > 0) {
            ctx.globalAlpha = Math.max(rain, snow)
            ctx.beginPath()
            for (let i = 0; i < 3; ++i) {
                const x = 10 + 6 * i, y = 27 + (i === 1 ? 1.5 : 0)
                ctx.moveTo(x, y)
                ctx.lineTo(x - 1.6 * rain, y + 3.8 * rain + 0.15 * snow)
            }
            ctx.stroke()
        }
        if (mist > 0) {
            ctx.globalAlpha = mist
            ctx.beginPath()
            ctx.moveTo(6, 27.5); ctx.lineTo(6 + mist * 18, 27.5)
            ctx.moveTo(26, 31); ctx.lineTo(26 - mist * 18, 31)
            ctx.stroke()
        }
        if (storm > 0) {
            ctx.globalAlpha = storm
            ctx.beginPath()
            ctx.moveTo(17.5, 23); ctx.lineTo(13, 28); ctx.lineTo(18, 28)
            ctx.lineTo(14.5, 28 + storm * 5)
            ctx.stroke()
        }
    }
}
