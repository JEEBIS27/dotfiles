import QtQuick
import "../common"
import IslandBackend

// Both swipe directions carry the same clock, including its status marks.
Item {
    id: clock

    required property string timeText
    required property string timeFontFamily
    required property int textPixelSize
    required property bool recordingActive
    required property var cachedTerminals
    readonly property bool reducedMotion: Qt.styleHints.accessibility.motionPreference === Qt.MotionPreference.ReducedMotion

    Row {
        id: group
        anchors.centerIn: parent
        spacing: 7

        AuthBadge {
            id: badge
            anchors.verticalCenter: parent.verticalCenter
            terminals: clock.cachedTerminals
            visible: terminals.length > 0 && clock.width >= digits.implicitWidth + width + group.spacing
                + (recording.visible ? recording.width + group.spacing : 0)
        }

        RollingNumber {
            id: digits
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(Math.ceil(implicitWidth), Math.max(0, clock.width
                - (badge.visible ? badge.width + group.spacing : 0)
                - (recording.visible ? recording.width + group.spacing : 0)))
            text: clock.timeText
            color: StyleTokens.textPrimaryBright
            animateChanges: visible && !clock.reducedMotion
            font.pixelSize: clock.textPixelSize
            font.family: clock.timeFontFamily
            font.weight: Font.Bold
            font.letterSpacing: -0.25
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
        }

        RecordingIndicator {
            id: recording
            anchors.verticalCenter: parent.verticalCenter
            active: clock.recordingActive && clock.visible
        }
    }
}
