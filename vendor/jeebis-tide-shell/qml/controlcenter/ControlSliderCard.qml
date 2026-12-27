import QtQuick
import "../common/Motion.js" as Motion
import IslandBackend
import "../common"
import "../common/LevelIcon.js" as LevelIcon

// The moving cap and its ink share the same curved clip, even at low levels.
Item {
    id: root
    signal interactionStarted()
    signal valueMoved(real value)
    signal commitRequested()
    signal cancelRequested()
    required property string title
    required property string kind
    required property real value
    property bool muted: false
    property bool available: true
    enabled: available
    readonly property bool warm: kind === "brightness"
    property bool keyboardSelected: false
    readonly property real radius: Math.min(width, height) / 2
    readonly property bool pressed: touch.pressed
    readonly property real level: available ? Math.max(0, Math.min(1, value)) : 0
    readonly property int percent: Math.round(level * 100)
    readonly property bool reduced: Qt.styleHints.accessibility.motionPreference === Qt.MotionPreference.ReducedMotion
    readonly property real boundary: (1 - level) * height
    readonly property color fill: muted ? StyleTokens.buttonFill : warm ? StyleTokens.warning : StyleTokens.accent
    readonly property color fillInk: muted ? StyleTokens.onButtonFill : warm ? StyleTokens.panel : StyleTokens.onAccent
    // Both clipped halves share one phase. The fill itself always tracks
    // the exact value immediately, even during repeated key presses.
    property real slash: !available || muted || (!warm && level <= 0) ? 1 : 0
    Behavior on slash {
        enabled: root.visible && !root.reduced && !root.pressed
        NumberAnimation { duration: Motion.exit; easing.type: Easing.OutCubic }
    }
    property real grip: pressed ? 1 : 0
    Behavior on grip {
        enabled: !root.reduced
        NumberAnimation {
            duration: root.pressed ? Motion.press : Motion.exit
            easing.type: Easing.OutCubic
        }
    }
    Accessible.role: Accessible.Slider
    Accessible.name: available ? title + (muted ? "・ミュート" : "") + " " + percent + "%" : title + "・調整できません"
    Accessible.onIncreaseAction: step(0.05)
    Accessible.onDecreaseAction: step(-0.05)
    function step(delta) {
        if (!enabled) return
        interactionStarted()
        valueMoved(Math.max(0, Math.min(1, level + delta)))
        commitRequested()
    }

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        // During preview the desktop can be any color behind the sun.
        color: root.warm && root.pressed ? Qt.alpha(StyleTokens.panel, 0.56)
            : Qt.alpha(StyleTokens.textPrimary, !root.available ? 0.16 : touch.containsMouse ? 0.38 : 0.26)
        border.color: Qt.alpha(StyleTokens.textPrimary, 0.12)
        Behavior on color {
            enabled: !root.reduced
            ColorAnimation { duration: Motion.hover }
        }
    }
    Canvas {
        id: meter
        anchors.fill: parent
        antialiasing: true
        readonly property color ink: root.available ? StyleTokens.textPrimary : StyleTokens.textSecondary
        readonly property string iconKind: root.muted ? "mute" : root.kind
        onInkChanged: requestPaint()
        onIconKindChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Connections {
            target: root
            function onBoundaryChanged() { meter.requestPaint() }
            function onSlashChanged() { meter.requestPaint() }
            function onGripChanged() { meter.requestPaint() }
            function onFillChanged() { meter.requestPaint() }
            function onFillInkChanged() { meter.requestPaint() }
        }
        onPaint: {
            const ctx = getContext("2d")
            const radius = root.radius
            if (radius <= 0) return
            ctx.reset()
            ctx.clearRect(0, 0, width, height)
            const iconY = height - Math.max(28, radius)
            const size = Math.min(28, width * 0.54)
            LevelIcon.draw(ctx, width / 2, iconY, size, iconKind, root.level, ink, root.slash)
            if (root.level <= 0) return

            // Intersect two full capsules. A short fill is the lens between
            // the upper and lower arcs, never a flat bar or a squashed oval.
            ctx.beginPath()
            ctx.roundedRect(0, 0, width, height, radius, radius)
            ctx.clip()
            ctx.beginPath()
            ctx.roundedRect(0, root.boundary, width, height, radius, radius)
            ctx.clip()
            ctx.fillStyle = root.fill
            ctx.fillRect(0, 0, width, height)
            // The cap tracks the pointer directly. Only its highlight eases.
            if (root.grip > 0) {
                ctx.beginPath()
                ctx.arc(width / 2, root.boundary + radius, radius * (0.84 + 0.16 * root.grip), 0, Math.PI * 2)
                ctx.fillStyle = Qt.rgba(1, 1, 1, root.grip * (root.fill.hslLightness > 0.5 ? 0.42 : 0.20))
                ctx.fill()
            }
            LevelIcon.draw(ctx, width / 2, iconY, size, iconKind, root.level, root.fillInk, root.slash)
        }
    }
    Rectangle {
        // The moving cap takes the place of the hover readout during a drag.
        visible: root.available && (root.keyboardSelected || touch.containsMouse)
        opacity: 1 - root.grip
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(root.width - 6, Math.max(52, reading.implicitWidth + 18))
        height: 30
        radius: 15
        color: Qt.alpha(StyleTokens.panel, 0.95)
        border.color: Qt.alpha(StyleTokens.textPrimary, 0.20)
        y: Math.round(Math.max(12, Math.min(root.height - 85, root.boundary - height / 2)))
        RollingNumber {
            id: reading
            anchors.centerIn: parent
            text: root.percent + "%"
            font.family: UserConfig.heroFontFamily
            font.pixelSize: root.width < 64 ? 12 : 15
            font.weight: Font.DemiBold
            color: StyleTokens.textPrimary
            animateChanges: visible && !root.pressed && !root.reduced
        }
    }
    MouseArea {
        id: touch
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.SizeVerCursor
        function update(y) {
            root.valueMoved(Math.max(0, Math.min(1, 1 - y / height)))
        }
        onPressed: mouse => { root.interactionStarted(); update(mouse.y) }
        onPositionChanged: mouse => { if (pressed) update(mouse.y) }
        onReleased: root.commitRequested()
        onCanceled: root.cancelRequested()
        onWheel: event => {
            if (event.angleDelta.y)
                root.step((event.modifiers & Qt.ShiftModifier ? 0.01 : 0.05) * event.angleDelta.y / 120)
            event.accepted = true
        }
    }
}
