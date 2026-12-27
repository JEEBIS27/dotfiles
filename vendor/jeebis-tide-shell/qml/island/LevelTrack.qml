import QtQuick
import IslandBackend

// Keep the track still as the measured value changes. Playback may interpolate
// the fraction between updates, never the geometry during a capsule resize.
Rectangle {
    id: track
    required property real value
    property bool interpolate: false
    property real fraction: Math.max(0, Math.min(1, value))
    implicitHeight: 4
    radius: height / 2
    color: Qt.alpha(StyleTokens.accent, 0.2)

    Behavior on fraction {
        enabled: track.interpolate && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
        NumberAnimation { duration: StyleTokens.durationStandard; easing.type: Easing.OutCubic }
    }
    Rectangle {
        width: track.width * track.fraction
        height: track.height
        radius: Math.min(width, height) / 2
        color: StyleTokens.accent
    }
}
