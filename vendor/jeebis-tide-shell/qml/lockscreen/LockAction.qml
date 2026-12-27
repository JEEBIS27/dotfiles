import QtQuick
import QtQuick.Controls
import "../common"

Button {
    id: root
    property string glyph: "play"
    property bool prominent: false
    property bool selected: false
    property bool transport: false
    // Frosted round button for chrome such as power actions.
    property bool glass: false
    property bool armed: false
    property bool spinning: false
    property bool rejected: false
    readonly property bool submit: glyph === "arrow" || glyph === "check"
    property real glyphSize: transport ? (glyph === "heart" ? 17 : glyph === "play" || glyph === "pause" ? 22 : 19) : glass ? 18 : 16
    property var styleTokens: null
    property color accent: styleTokens ? styleTokens.accent : "#0a84ff"
    readonly property bool motion: Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    readonly property bool filledAction: (prominent && enabled) || checked || selected
    readonly property color onAccent: styleTokens?.onAccent ?? surface
    readonly property color surface: styleTokens ? styleTokens.panel : "#202125"
    property color foreground: styleTokens ? styleTokens.textPrimary : "#f5f5f7"
    property color danger: styleTokens ? styleTokens.error : "#ff7c72"
    implicitWidth: transport ? 36 : 40
    implicitHeight: implicitWidth
    padding: 0
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Accessible.name: text
    opacity: enabled ? 1 : (prominent ? 0.55 : 0.35)
    Behavior on opacity {
        enabled: root.motion
        NumberAnimation {
            duration: 160
        }
    }

    HoverHandler {
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    background: Rectangle {
        radius: width / 2
        antialiasing: true
        color: {
            if (root.armed)
                return Qt.tint(root.surface, Qt.alpha(root.danger, root.down ? 0.36 : 0.2));
            if (root.filledAction)
                return Qt.tint(root.accent, Qt.alpha(root.onAccent, root.down ? 0.16 : root.hovered ? 0.07 : 0));
            if (root.glass)
                return Qt.tint(Qt.alpha(root.surface, 0.62), Qt.alpha(root.foreground, root.down ? 0.24 : root.hovered ? 0.18 : 0.1));
            return Qt.alpha(root.foreground, root.down ? 0.24 : root.hovered ? 0.18 : 0.10);
        }
        border.width: root.armed || root.glass ? 1 : 0
        border.color: root.armed ? root.danger : Qt.alpha(root.foreground, 0.18)
        Behavior on color {
            enabled: root.motion
            ColorAnimation { duration: 120 }
        }

        // A gap keeps keyboard focus legible around the filled submit button.
        Rectangle {
            anchors.fill: parent
            anchors.margins: -3
            visible: root.visualFocus
            radius: width / 2
            color: "transparent"
            border.width: 2
            border.color: root.accent
        }
    }
    contentItem: Item {
        OperationMark {
            id: response
            visible: root.submit
            anchors.centerIn: parent
            width: root.glyphSize; height: width
            stateName: root.glyph === "check" ? "check" : root.spinning ? "busy"
                : root.rejected ? "error" : "arrow"
            ink: root.filledAction ? root.onAccent : root.rejected ? root.danger : root.foreground
            scale: root.down ? 0.86 : 1
            Behavior on scale { enabled: root.motion; NumberAnimation { duration: 105; easing.type: Easing.OutCubic } }
            property real tremor: 1
            transform: Translate { x: Math.sin(response.tremor * Math.PI * 4) * 4 * (1 - response.tremor) }
            onStateNameChanged: if (visible && stateName === "error" && root.motion) shake.restart()
            NumberAnimation {
                id: shake
                target: response; property: "tremor"
                from: 0; to: 1; duration: 260
            }
        }
        LockGlyph {
            id: glyphItem
            visible: !root.submit
            anchors.centerIn: parent
            width: root.glyphSize
            height: width
            name: root.spinning ? "spinner" : root.glyph
            stroke: root.prominent ? 2.1 : 1.8
            ink: root.filledAction ? root.onAccent : root.foreground
            filled: !root.spinning && (root.glyph === "heart" ? root.selected : root.transport)
            scale: root.down ? 0.86 : 1
            Behavior on scale {
                enabled: root.motion
                NumberAnimation {
                    duration: 110
                    easing.type: Easing.OutCubic
                }
            }
            RotationAnimator on rotation {
                running: !root.submit && root.spinning && root.motion
                from: 0
                to: 360
                duration: 900
                loops: Animation.Infinite
            }
            onNameChanged: if (!root.spinning)
                rotation = 0
        }
    }
    ToolTip.visible: (hovered || visualFocus) && text.length > 0 && !armed
    ToolTip.text: text
    ToolTip.delay: 650
}
