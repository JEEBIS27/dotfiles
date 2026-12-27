import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import "../common/Motion.js" as Motion
import IslandBackend

AbstractButton {
    id: root

    signal toggleRequested
    property bool active: false
    property bool revealed: false
    property real fill: active ? 1 : 0
    Behavior on fill {
        enabled: root.visible && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
        NumberAnimation { duration: Motion.toggle; easing.type: Easing.OutCubic }
    }

    width: 28
    height: 28
    padding: 0
    hoverEnabled: true
    focusPolicy: Qt.NoFocus
    opacity: active || hovered || down ? 1 : revealed ? 0.8 : 0
    Accessible.role: Accessible.CheckBox
    Accessible.checked: active
    Accessible.name: "お気に入り"
    ToolTip.visible: hovered
    ToolTip.delay: 550
    ToolTip.text: active ? "お気に入りから外す  Ctrl+D" : "お気に入りに追加  Ctrl+D"
    onClicked: toggleRequested()
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    background: Rectangle {
        radius: width / 2
        color: root.down || root.hovered ? Qt.alpha(StyleTokens.textPrimary, root.down ? 0.24 : 0.18) : "transparent"
    }
    contentItem: Item {
        Shape {
            width: 24
            height: 24
            anchors.centerIn: parent
            preferredRendererType: Shape.CurveRenderer
            rotation: -10 * Math.sin(Math.PI * root.fill)
            scale: root.down ? 0.68 : 0.8
            Behavior on scale {
                enabled: Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
                NumberAnimation { duration: StyleTokens.durationFast; easing.type: Easing.OutCubic }
            }
            ShapePath {
                fillColor: Qt.alpha(StyleTokens.accent, root.fill)
                strokeColor: root.active || root.hovered ? StyleTokens.accent : StyleTokens.textSecondary
                strokeWidth: 1.8
                joinStyle: ShapePath.RoundJoin
                PathSvg { path: "M12 2L15.09 8.26 22 9.27 17 14.14 18.18 21.02 12 17.77 5.82 21.02 7 14.14 2 9.27 8.91 8.26Z" }
            }
        }
    }
}
