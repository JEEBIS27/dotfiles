import QtQuick
import "Motion.js" as Motion
import "LevelIcon.js" as LevelIcon

Canvas {
    id: root
    property string kind: "volume"
    property real value: 0
    property color ink: "#242428"

    property real silence: kind === "mute" || (kind === "volume" && value <= 0) ? 1 : 0
    Behavior on silence {
        enabled: root.visible && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
        NumberAnimation { duration: Motion.exit; easing.type: Easing.OutCubic }
    }
    onSilenceChanged: requestPaint()
    onKindChanged: requestPaint()
    onValueChanged: requestPaint()
    onInkChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    antialiasing: true
    onPaint: {
        const ctx = getContext("2d")
        ctx.reset()
        ctx.clearRect(0, 0, width, height)
        LevelIcon.draw(ctx, width / 2, height / 2, Math.min(width, height), root.kind, root.value, root.ink, root.silence)
    }
}
