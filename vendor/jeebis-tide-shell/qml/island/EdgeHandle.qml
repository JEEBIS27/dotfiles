import QtQuick
import Quickshell
import Quickshell.Wayland
import IslandBackend
import "../common"
import "../common/Motion.js" as Motion

PanelWindow {
    id: handle
    required property bool leftEdge
    required property bool opened
    required property int triggerWidth
    required property int panelWidth
    required property real inset
    required property real tintOpacity
    required property real panelDepth
    required property bool available
    signal beginPull(real depth)
    signal movePull(real depth)
    signal settle(bool commit)

    readonly property bool reduced: Qt.styleHints.accessibility.motionPreference === Qt.MotionPreference.ReducedMotion
    readonly property int lip: 16
    property bool peeking: false
    property bool pulling: false
    property bool bypassing: false
    visible: available && (!opened || pulling)
    onVisibleChanged: if (!visible) {
        peeking = false
        bypassing = false
    }

    anchors.top: true
    anchors.left: leftEdge
    anchors.right: !leftEdge
    implicitWidth: panelWidth + Math.ceil(inset)
    implicitHeight: lip + 2
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: leftEdge ? "tide-notification-handle" : "tide-control-handle"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // A Wayland surface cannot observe clicks outside its input region.
    // Drop even the trigger pixel on timeout. Once input resumes, re-arm
    // only if the pointer has really left, not on a click in place.
    mask: Region {
        x: handle.leftEdge ? 0 : handle.width - width
        width: handle.peeking || pointer.pressed ? handle.width : handle.triggerWidth
        height: handle.peeking || pointer.pressed ? handle.height : handle.bypassing ? 0 : 1
    }
    IdleMonitor {
        enabled: handle.visible && (handle.peeking || handle.bypassing)
        timeout: 0.05
        respectInhibitors: false
        onIsIdleChanged: if (!isIdle && enabled && handle.bypassing) {
            checking.restart()
            handle.bypassing = false
        }
    }
    Timer { id: checking; interval: 90 }
    function dismiss() {
        bypassing = pointer.containsMouse && pointer.mouseY < 1
        peeking = false
    }
    Timer {
        interval: UserConfig.durations.edgeHandleDurationMs
        running: handle.peeking && !pointer.pressed
        onTriggered: handle.dismiss()
    }

    // Only the bottom margin is exposed. Do not instantiate the center,
    // claim keyboard focus or reveal private notification text on hover.
    BackgroundEffect.blurRegion: UserConfig.islandBlurEnabled && tintOpacity < 1 ? lipBlur : null
    readonly property Region lipBlur: InsetBlurRegion {
        surface: edge
        surfaceRadius: edge.radius
        active: edge.visible
    }
    Rectangle {
        id: edge
        x: handle.leftEdge ? handle.inset : 0
        width: handle.panelWidth
        height: 56
        radius: 27
        color: Qt.alpha(StyleTokens.panel, handle.tintOpacity)
        border.color: Qt.alpha(StyleTokens.surfaceBorder, 0.42)
        visible: !handle.opened && depth > 0
        property real depth: handle.peeking ? handle.lip : 0
        y: Math.round(depth) - height
        Behavior on depth {
            NumberAnimation {
                duration: handle.reduced ? 0 : handle.peeking ? Motion.toggle : Motion.exit
                easing.type: handle.peeking ? Easing.OutCubic : Easing.InCubic
            }
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height - 10
            width: pointer.pressed ? 28 : 38
            height: 3
            radius: 1.5
            color: Qt.alpha(StyleTokens.textPrimary, pointer.pressed ? 0.95 : 0.65)
            Behavior on width { NumberAnimation { duration: handle.reduced ? 0 : Motion.press } }
        }
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: pressed ? Qt.ClosedHandCursor : handle.peeking ? Qt.PointingHandCursor : Qt.ArrowCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property real startX: 0
        property real startY: 0

        function hover() {
            if (pressed || handle.opened) return
            if (mouseY >= 1 || handle.bypassing) return
            if (checking.running) {
                checking.stop()
                handle.bypassing = true
                return
            }
            handle.peeking = true
        }
        onEntered: hover()
        onPositionChanged: mouse => {
            if (!pressed) { hover(); return }
            if (!(pressedButtons & Qt.LeftButton) || !handle.peeking) return
            const dy = mouse.y - startY
            const depth = Math.max(0, handle.lip + dy)
            if (handle.pulling) handle.movePull(depth)
            else if (dy >= 5 && dy > Math.abs(mouse.x - startX)) {
                handle.pulling = true
                handle.beginPull(depth)
            }
        }
        onExited: if (!pressed) handle.peeking = false
        onPressed: mouse => {
            startX = mouse.x
            startY = mouse.y
        }
        onReleased: mouse => {
            const dy = mouse.y - startY
            if (handle.pulling) {
                // A compositor may coalesce the final motion into the release.
                handle.movePull(Math.max(0, handle.lip + dy))
                handle.settle(dy >= Math.min(128, handle.panelDepth * 0.32))
                handle.pulling = false
            } else if (handle.peeking && mouse.button === Qt.LeftButton
                       && Math.abs(mouse.x - startX) < 8 && Math.abs(dy) < 8) {
                handle.beginPull(edge.depth)
                handle.settle(true)
            } else handle.dismiss()
            handle.peeking = false
        }
        onCanceled: {
            if (handle.pulling) handle.settle(false)
            handle.pulling = false
            handle.peeking = false
        }
        Accessible.role: Accessible.Button
        Accessible.name: handle.leftEdge ? "Notification Center" : "Control Center"
        Accessible.onPressAction: {
            handle.beginPull(0)
            handle.settle(true)
        }
    }
}
