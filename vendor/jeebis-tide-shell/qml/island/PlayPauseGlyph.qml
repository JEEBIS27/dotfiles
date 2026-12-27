import QtQuick
import QtQuick.Shapes
import "../common/Motion.js" as Motion

// Split the triangle into two adjacent pieces. Each half keeps its corners
// throughout the turn, even when playback changes again mid-transition.
Item {
    id: mark
    required property bool playing
    required property color ink
    implicitWidth: 24
    implicitHeight: 24
    Accessible.ignored: true

    property real split: playing ? 1 : 0
    Behavior on split {
        enabled: mark.visible && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
        NumberAnimation { duration: Motion.toggle; easing.type: Easing.InOutCubic }
    }

    Shape {
        width: 24
        height: 24
        anchors.centerIn: parent
        scale: Math.min(mark.width, mark.height) / 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: mark.ink
            strokeColor: Qt.alpha(mark.ink, Motion.clamp(4 * mark.split))
            strokeWidth: 1.4
            joinStyle: ShapePath.RoundJoin
            startX: 6; startY: 4 + mark.split
            PathLine { x: 13 - 3 * mark.split; y: 8 - 3 * mark.split }
            PathLine { x: 13 - 3 * mark.split; y: 16 + 3 * mark.split }
            PathLine { x: 6; y: 20 - mark.split }
            PathLine { x: 6; y: 4 + mark.split }
            PathMove { x: 13 + mark.split; y: 8 - 3 * mark.split }
            PathLine { x: 20 - 2 * mark.split; y: 12 - 7 * mark.split }
            PathLine { x: 20 - 2 * mark.split; y: 12 + 7 * mark.split }
            PathLine { x: 13 + mark.split; y: 16 + 3 * mark.split }
            PathLine { x: 13 + mark.split; y: 8 - 3 * mark.split }
        }
    }
}
