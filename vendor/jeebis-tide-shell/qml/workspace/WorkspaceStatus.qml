import QtQuick
import QtQuick.Shapes
import Quickshell
import IslandBackend
import "../common/Motion.js" as Motion

Item {
    id: status
    required property string outputName

    readonly property var workspaces: {
        CompositorBackend.revision;
        return Array.from(CompositorBackend.workspaceIndicators(outputName))
            .filter(workspace => workspace.active || workspace.occupied);
    }
    readonly property int activeWidth: 18
    readonly property int dotSlotWidth: 11
    readonly property int dotSpacing: 5
    readonly property real naturalWidth: workspaces.reduce((width, ws) => width + (ws.active ? activeWidth : dotSlotWidth), 0)
        + Math.max(0, workspaces.length - 1) * dotSpacing

    readonly property bool motion: visible && opacity > 0
        && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    readonly property int current: workspaces.findIndex(ws => ws.active)
    readonly property real scaleToFit: Math.min(1, width / Math.max(1, naturalWidth))
    readonly property real pitch: dotSlotWidth + dotSpacing
    // Independent front and rear edges stretch toward the destination.
    // Retarget their *current* positions, even across a multi-column jump.
    property real leftEdge: 0
    property real rightEdge: 0
    property bool initialized: false
    function place() {
        const goal = current * pitch
        const forward = goal >= (leftEdge + rightEdge - activeWidth) / 2
        head.stop()
        tail.stop()
        if (current < 0 || !initialized || !motion) {
            leftEdge = goal
            rightEdge = goal + activeWidth
        } else {
            head.to = goal
            tail.to = goal + activeWidth
            head.duration = forward ? Motion.morph : Motion.hover
            tail.duration = forward ? Motion.hover : Motion.morph
            head.start()
            tail.start()
        }
        initialized = current >= 0
    }
    NumberAnimation { id: head; target: status; property: "leftEdge"; easing.type: Easing.OutCubic }
    NumberAnimation { id: tail; target: status; property: "rightEdge"; easing.type: Easing.OutCubic }
    Component.onCompleted: place()
    onCurrentChanged: if (initialized || visible) place()
    onMotionChanged: if (!motion) place()

    Rectangle {
        visible: status.current >= 0
        x: (status.width - status.naturalWidth * status.scaleToFit) / 2 + status.leftEdge * status.scaleToFit
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(7, status.rightEdge - status.leftEdge) * status.scaleToFit
        height: status.workspaces[status.current]?.busy ? 14 : 7
        Behavior on height { enabled: status.motion; NumberAnimation { duration: Motion.hover } }
        radius: height / 2
        color: StyleTokens.accent
    }

    Row {
        id: dots
        anchors.centerIn: parent
        height: parent.height
        readonly property real scaleToFit: status.scaleToFit
        spacing: status.dotSpacing * scaleToFit
        Repeater {
            model: ScriptModel { values: status.workspaces.map(ws => ws.id) }
            delegate: Item {
                id: indicator
                required property string modelData
                readonly property var workspace: status.workspaces.find(ws => ws.id === modelData) || {}
                width: (workspace.active ? status.activeWidth : status.dotSlotWidth) * dots.scaleToFit
                height: dots.height
                Behavior on width { enabled: status.motion; NumberAnimation { duration: Motion.toggle; easing.type: Easing.OutCubic } }

                Rectangle {
                    anchors.centerIn: parent
                    visible: !indicator.workspace.busy
                    width: 7 * dots.scaleToFit
                    height: 7
                    radius: height / 2
                    color: StyleTokens.textSecondary
                    opacity: indicator.workspace.active ? 0 : 1
                    Behavior on opacity { enabled: status.motion; NumberAnimation { duration: Motion.hover } }
                }
                Shape {
                    id: spinner
                    anchors.centerIn: parent
                    width: 11
                    height: width
                    scale: dots.scaleToFit
                    visible: !!indicator.workspace.busy
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: indicator.workspace.active ? StyleTokens.panel : StyleTokens.accent
                        strokeWidth: 1.5
                        capStyle: ShapePath.RoundCap
                        PathAngleArc {
                            centerX: 5.5; centerY: 5.5
                            radiusX: 4; radiusY: 4
                            startAngle: 0; sweepAngle: 270
                        }
                    }
                    RotationAnimator on rotation {
                        running: spinner.visible && status.motion
                        from: 0; to: 360
                        duration: 650
                        loops: Animation.Infinite
                    }
                }
            }
        }
    }
}
