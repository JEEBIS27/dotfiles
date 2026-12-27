import QtQuick
import "../common"
import IslandBackend

Item {
    id: root

    readonly property var userConfig: UserConfig

    property string currentTime: "00:00"
    property var configSource: null
    readonly property var activeConfig: configSource || userConfig
    property string heroFontFamily: activeConfig.heroFontFamily
    property bool showCondition: false
    property real contentOffsetX: 0
    property int textPixelSize: userConfig.titleFontSize

    anchors.fill: parent
    opacity: showCondition ? 1 : 0

    Behavior on opacity {
        NumberAnimation {
            duration: showCondition ? 300 : 200
            easing.type: Easing.InOutQuad
        }
    }

    Item {
        width: parent.width
        height: parent.height
        x: contentOffsetX
        clip: true

        RollingNumber {
            anchors.centerIn: parent
            text: currentTime
            color: StyleTokens.textPrimaryBright
            animateChanges: Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
            font.pixelSize: textPixelSize
            font.family: heroFontFamily
            font.weight: Font.Bold
            font.letterSpacing: -0.35
            wrapMode: Text.NoWrap
        }
    }
}
