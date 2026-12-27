import QtQuick
import IslandBackend
import "../common"

Item {
    id: root

    readonly property var userConfig: UserConfig

    property string iconText: ""
    property string levelKind: ""
    property real progress: -1
    property string customText: ""
    property var configSource: null
    readonly property var activeConfig: configSource || userConfig
    property string iconFontFamily: activeConfig.iconFontFamily
    property string textFontFamily: activeConfig.textFontFamily
    property string heroFontFamily: activeConfig.heroFontFamily
    property string slideDirection: "none"
    property real transitionProgress: 0
    readonly property bool showProgress: progress >= 0
    readonly property bool showText: progress < 0 && customText !== ""
    readonly property real horizontalPadding: 16
    readonly property bool hasTextIcon: iconText.trim().length > 0
    readonly property real textPrefixWidth: hasTextIcon ? textIcon.implicitWidth + textRow.spacing : 0
    readonly property real naturalTextWidth: Math.ceil(textPrefixWidth + labelMetrics.advanceWidth) + 2 * horizontalPadding
    property bool showCondition: false
    property real hiddenLeftPadding: 16
    property real hiddenRightPadding: 16
    readonly property real clampedProgress: slideDirection === "right"
        ? Math.max(0, Math.min(1, transitionProgress))
        : (slideDirection === "left"
            ? Math.max(0, Math.min(1, -transitionProgress))
            : 0)
    readonly property real revealProgress: slideDirection === "none" ? 1 : (1 - clampedProgress)
    readonly property real contentX: slideDirection === "right"
        ? (width + hiddenRightPadding) * clampedProgress
        : (slideDirection === "left"
            ? -(width + hiddenLeftPadding) * clampedProgress
            : 0)

    anchors.fill: parent
    clip: true
    opacity: showCondition ? revealProgress : 0

    readonly property bool reducedMotion: Qt.styleHints.accessibility.motionPreference === Qt.MotionPreference.ReducedMotion
    Behavior on opacity {
        enabled: root.slideDirection === "none" && !root.reducedMotion
        NumberAnimation { duration: StyleTokens.durationQuick; easing.type: Easing.OutCubic }
    }

    TextMetrics {
        id: labelMetrics
        text: textLabel.text
        font: textLabel.font
    }

    Item {
        id: levelRow
        // Reserve equal space on both ends, even when the percentage rolls over.
        readonly property real sideWidth: Math.max(levelIcon.width, Math.ceil(fullLevel.advanceWidth))
        x: root.contentX
        width: parent.width
        height: parent.height
        visible: root.showProgress
        Accessible.role: Accessible.StaticText
        Accessible.name: ({"volume":"音量", "brightness":"明るさ", "mute":"消音"})[root.levelKind] || root.customText
        Accessible.description: levelLabel.text

        TextMetrics {
            id: fullLevel
            font: levelLabel.font
            text: "100%"
        }
        Item {
            id: levelIcon
            width: 20
            height: 20
            anchors.left: parent.left
            anchors.leftMargin: root.horizontalPadding + (levelRow.sideWidth - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            LevelStatusIcon {
                visible: root.levelKind !== ""
                anchors.fill: parent
                kind: root.levelKind
                value: root.progress
                ink: StyleTokens.textPrimary
            }
            Text {
                visible: root.levelKind === ""
                anchors.centerIn: parent
                text: root.iconText
                textFormat: Text.PlainText
                font.family: root.iconFontFamily
                font.pixelSize: root.userConfig.iconFontSize
                color: StyleTokens.textPrimary
            }
        }
        RollingNumber {
            id: levelLabel
            anchors.right: parent.right
            anchors.rightMargin: root.horizontalPadding
            anchors.verticalCenter: parent.verticalCenter
            width: levelRow.sideWidth
            horizontalAlignment: Text.AlignHCenter
            text: Math.round(root.progress * 100) + "%"
            animateChanges: visible && !root.reducedMotion
            color: StyleTokens.textPrimary
            font.family: root.textFontFamily
            font.pixelSize: 13
            font.weight: Font.DemiBold
        }
        LevelTrack {
            anchors.centerIn: parent
            width: Math.max(0, parent.width - 2 * (root.horizontalPadding + levelRow.sideWidth + 10))
            value: root.progress
        }
    }

    Item {
        x: root.contentX
        width: parent.width
        height: parent.height
        visible: root.showText
        Row {
            id: textRow
            anchors.centerIn: parent
            spacing: 10
            Text {
                id: textIcon
                visible: root.hasTextIcon
                text: root.iconText
                textFormat: Text.PlainText
                color: StyleTokens.accent
                font.pixelSize: root.userConfig.iconFontSize
                font.family: root.iconFontFamily
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                id: textLabel
                text: root.customText
                textFormat: Text.PlainText
                width: Math.min(implicitWidth, Math.max(0, root.width - root.textPrefixWidth - 2 * root.horizontalPadding))
                maximumLineCount: 1
                elide: Text.ElideRight
                color: StyleTokens.textPrimary
                font.pixelSize: root.userConfig.bodyFontSize
                font.family: root.textFontFamily
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
