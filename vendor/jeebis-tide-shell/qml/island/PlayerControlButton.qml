import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import IslandBackend
import "../common/Motion.js" as Motion

AbstractButton {
    id: control
    property string kind: "play"
    signal buttonPressed()
    readonly property bool playing: kind === "pause"
    readonly property color ink: playing ? StyleTokens.onAccent : StyleTokens.textPrimary
    readonly property bool reducedMotion: Qt.styleHints.accessibility.motionPreference === Qt.MotionPreference.ReducedMotion
    implicitWidth: 48
    implicitHeight: 38
    hoverEnabled: true
    padding: 0
    opacity: enabled ? 1 : 0.45
    Accessible.name: ({previous: "前の曲", play: "再生", pause: "一時停止", next: "次の曲"})[kind]
    ToolTip.visible: hovered || visualFocus
    ToolTip.delay: visualFocus ? 0 : 350
    ToolTip.text: Accessible.name
    onPressed: buttonPressed()
    Keys.onReturnPressed: click()
    Keys.onEnterPressed: click()
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: Rectangle {
        radius: height / 2
        color: control.playing
            ? control.down ? StyleTokens.accentPressed : control.hovered ? StyleTokens.accentSoft : StyleTokens.accent
            : Qt.alpha(StyleTokens.textPrimary, control.down ? 0.24 : control.hovered ? 0.18 : 0.10)
        Behavior on color {
            enabled: !control.reducedMotion
            ColorAnimation { duration: Motion.hover }
        }
        border.width: control.visualFocus ? 2 : 0
        border.color: control.playing ? StyleTokens.textPrimary : StyleTokens.accent
    }
    contentItem: Item {
        scale: control.down ? 0.91 : 1
        Behavior on scale {
            enabled: !control.reducedMotion
            NumberAnimation { duration: Motion.press; easing.type: Easing.OutCubic }
        }
        PlayPauseGlyph {
            anchors.centerIn: parent
            visible: control.kind === "play" || control.kind === "pause"
            playing: control.playing
            ink: control.ink
        }
        Shape {
            visible: control.kind === "previous" || control.kind === "next"
            anchors.centerIn: parent
            width: 24
            height: 24
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: control.ink
                strokeColor: control.ink
                strokeWidth: 1.4
                joinStyle: ShapePath.RoundJoin
                PathSvg {
                    path: control.kind === "previous"
                        ? "M11 5L2 12L11 19ZM21 5L12 12L21 19Z"
                        : "M3 5L12 12L3 19ZM13 5L22 12L13 19Z"
                }
            }
        }
    }
}
