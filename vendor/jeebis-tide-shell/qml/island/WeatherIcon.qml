pragma ComponentBehavior: Bound
import QtQuick
import "../common/Motion.js" as Motion

// A small foreground cloud distinguishes clear skies from the brightness sun.
// Paint the two layers at a stable resolution while the shared element travels.
Item {
    id: root
    property string weatherType: "sunny"
    property string glyph: ""
    property color iconColor: "#f4c542"
    property color foreground: iconColor
    property string iconFontFamily: ""
    property real iconSize: 28
    property bool animateColor: true
    property bool animateSky: true
    implicitWidth: iconSize
    implicitHeight: iconSize
    Accessible.ignored: true

    readonly property bool motion: visible && opacity > 0 && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    readonly property bool clearSky: weatherType === "sunny" || weatherType === "clear"
    readonly property bool partly: weatherType === "partly_cloudy" || weatherType === "partly-cloudy"
    property real sun: clearSky || partly ? 1 : 0
    property real moon: glyph === "☾" ? 1 : 0
    property real clearAmount: clearSky ? 1 : 0
    property real rain: ["rain", "drizzle", "heavy_rain", "heavy-rain"].includes(weatherType) ? 1 : 0
    property real storm: ["thunder", "storm", "thunderstorm"].includes(weatherType) ? 1 : 0
    property real snow: ["snow", "sleet", "blizzard"].includes(weatherType) ? 1 : 0
    property real mist: ["fog", "mist", "haze"].includes(weatherType) ? 1 : 0
    readonly property real wet: Math.max(rain, snow, mist, storm)
    property color ink: iconColor

    component Turn: Behavior {
        enabled: root.motion
        NumberAnimation { duration: Motion.morph; easing.type: Easing.InOutCubic }
    }
    Turn on sun {}
    Turn on moon {}
    Turn on clearAmount {}
    Turn on rain {}
    Turn on storm {}
    Turn on snow {}
    Turn on mist {}
    Behavior on ink { enabled: root.motion && root.animateColor; ColorAnimation { duration: Motion.morph } }

    // Preserve the header's foreground contrast as its tint changes in flight.
    readonly property real light: Motion.clamp((foreground.r + foreground.g + foreground.b - 0.9) / 0.9)
    function tint(bright, dark) { return Qt.tint(dark, Qt.alpha(bright, light)) }
    readonly property color line: tint("#f4faff", "#273852")
    readonly property color gold: tint(Qt.tint("#ffce6a", Qt.alpha(ink, 0.18)), "#a7500d")
    readonly property color blue: tint(Qt.tint("#89cfff", Qt.alpha(ink, 0.3)), "#126092")
    readonly property bool drifting: motion && animateSky
    property real phase: 0
    NumberAnimation on phase {
        running: root.drifting
        loops: Animation.Infinite
        from: 0; to: 1
        duration: Motion.breathe * 3
    }

    Item {
        width: 64; height: 64
        anchors.centerIn: parent
        scale: Math.min(root.width, root.height) / width

        Canvas {
            id: sky
            anchors.fill: parent
            opacity: root.sun
            smooth: true
            readonly property real moon: root.moon
            readonly property color gold: root.gold
            readonly property color line: root.line
            onMoonChanged: requestPaint()
            onGoldChanged: requestPaint()
            onLineChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.clearRect(0, 0, width, height)
                ctx.scale(2, 2)
                ctx.translate(12, 12)
                ctx.fillStyle = Qt.tint(gold, Qt.alpha(line, moon))
                ctx.beginPath()
                ctx.arc(0, 0, 6.8 + 3.2 * moon, 0, 2 * Math.PI)
                ctx.fill()
                if (moon > 0) {
                    ctx.globalCompositeOperation = "destination-out"
                    ctx.beginPath()
                    ctx.arc(4.5, -4.5, 9 * moon, 0, 2 * Math.PI)
                    ctx.fill()
                }
                ctx.globalCompositeOperation = "source-over"
                ctx.globalAlpha = 1 - moon
                ctx.strokeStyle = gold
                ctx.lineWidth = 2.3
                ctx.lineCap = "round"
                ctx.beginPath()
                for (let i = 0; i < 8; ++i) {
                    const a = i * Math.PI / 4
                    ctx.moveTo(9.6 * Math.cos(a), 9.6 * Math.sin(a))
                    ctx.lineTo(11 * Math.cos(a), 11 * Math.sin(a))
                }
                ctx.stroke()
            }
        }

        Item {
            // Move textures, never repaint a Canvas for an idle animation.
            anchors.fill: parent
            transform: Translate {
                x: root.drifting ? 2.2 * Math.sin(root.phase * Math.PI * 2) : 0
            }

            Canvas {
                id: cloud
                width: 64; height: 64
                x: 4 * root.sun + 6 * root.clearAmount
                y: 7 * root.sun + 5 * root.clearAmount - 8 * root.wet
                scale: 1 - 0.17 * root.sun - 0.22 * root.clearAmount
                smooth: true
                readonly property color cloudTop: root.line
                readonly property color base: root.tint("#a6bfdc", "#465f80")
                onCloudTopChanged: requestPaint()
                onBaseChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    ctx.clearRect(0, 0, width, height)
                    ctx.scale(2, 2)
                    const fill = ctx.createLinearGradient(0, 7, 0, 25)
                    fill.addColorStop(0, cloudTop)
                    fill.addColorStop(1, base)
                    ctx.fillStyle = fill
                    ctx.strokeStyle = cloudTop
                    ctx.lineWidth = 1.2
                    ctx.beginPath()
                    ctx.moveTo(8, 25)
                    ctx.bezierCurveTo(0.4, 25, 0.4, 14, 7.2, 13.5)
                    ctx.bezierCurveTo(9, 3, 23, 3.5, 24, 13.8)
                    ctx.bezierCurveTo(31.5, 14, 31.5, 25, 24, 25)
                    ctx.closePath()
                    ctx.fill()
                    ctx.stroke()
                }
            }

            Repeater {
                model: root.rain + root.snow > 0 ? 3 : 0
                Rectangle {
                    required property int index
                    readonly property real fall: root.drifting ? (root.phase * 4 + index / 3) % 1 : 0.5
                    width: 5 + 1.5 * root.snow
                    height: width + 6 * root.rain
                    radius: width / 2
                    color: Qt.tint(root.blue, Qt.alpha(root.line, root.snow))
                    x: 15 + index * 14 - (fall - 0.5) * 4 * root.rain
                    y: 44 + (index === 1 ? 3 : 0) + fall * 6
                    rotation: 22 * root.rain
                    opacity: Math.max(root.rain, root.snow) * Math.min(1, fall * 6, (1 - fall) * 6)
                }
            }
            Repeater {
                model: root.mist > 0 ? 2 : 0
                Rectangle {
                    required property int index
                    x: 10 + 7 * index
                    y: 47 + 10 * index
                    width: 36; height: 4; radius: 2
                    color: root.line
                    opacity: root.mist
                }
            }
            Canvas {
                id: lightning
                anchors.fill: parent
                visible: root.storm > 0
                opacity: root.storm
                readonly property color gold: root.gold
                onGoldChanged: requestPaint()
                onVisibleChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    ctx.clearRect(0, 0, width, height)
                    ctx.fillStyle = gold
                    ctx.beginPath()
                    ctx.moveTo(33, 35); ctx.lineTo(22, 51)
                    ctx.lineTo(32, 51); ctx.lineTo(28, 63)
                    ctx.lineTo(43, 45); ctx.lineTo(33, 45)
                    ctx.lineTo(40, 35); ctx.closePath()
                    ctx.fill()
                }
            }
        }
    }
}
