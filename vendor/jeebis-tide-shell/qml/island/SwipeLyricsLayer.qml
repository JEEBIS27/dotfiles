import QtQuick
import "../common"
import Qt5Compat.GraphicalEffects
import "../common/Motion.js" as Motion
import IslandBackend

Item {
    id: root

    readonly property var userConfig: UserConfig

    property string lyricText: ""
    property string currentArtUrl: ""
    readonly property alias coverItem: coverFrame
    property bool transferringCover: false
    property var cavaLevels: []
    property string timeText: ""
    property var configSource: null
    readonly property var activeConfig: configSource || userConfig
    property string textFontFamily: activeConfig.textFontFamily
    property string timeFontFamily: activeConfig.timeFontFamily
    property bool showCondition: false
    property bool showSecondaryText: true
    property bool recordingActive: false
    property var cachedTerminals: []
    property real transitionProgress: 0
    property int textPixelSize: userConfig.bodyFontSize
    property real minimumWidth: 220
    property real maximumWidth: minimumWidth
    property real horizontalPadding: 14
    property real coverSize: 24
    property real coverRadius: 7
    property real visualSpacing: 16
    readonly property bool reducedMotion: Qt.styleHints.accessibility.motionPreference === Qt.MotionPreference.ReducedMotion
    property real hiddenLeftPadding: 18
    property real hiddenRightPadding: 16
    property string activeLyricText: lyricText
    property string previousLyricText: ""
    property real lyricChangeProgress: 1

    readonly property real clampedProgress: Math.max(0, Math.min(1, transitionProgress))
    readonly property bool lyricMostlyVisible: clampedProgress > 0.92
    readonly property real textWidth: Math.max(0, width - horizontalPadding * 2)
    readonly property real visualSlotWidth: Math.max(coverSize, cavaBars.implicitWidth)
    readonly property real lyricTextWidth: Math.max(
        0,
        textWidth - (visualSlotWidth + visualSpacing) * 2
    )
    readonly property real centeredX: horizontalPadding
    readonly property real lyricHiddenLeftX: -textWidth - hiddenLeftPadding
    readonly property real timeHiddenRightX: width + hiddenRightPadding
    readonly property real lyricEntryDistance: Math.max(0, centeredX - lyricHiddenLeftX)
    readonly property real timeExitDistance: Math.max(0, timeHiddenRightX - centeredX)
    readonly property real dragDistance: Math.max(lyricEntryDistance, timeExitDistance)
    readonly property real lyricX: centeredX - (1 - clampedProgress) * dragDistance
    readonly property real timeX: centeredX + clampedProgress * dragDistance
    readonly property real lyricBaselineY: lyricBaselineGuide.y + lyricBaselineGuide.baselineOffset
    readonly property real preferredWidth: Math.max(
        minimumWidth,
        Math.min(
            Math.max(minimumWidth, maximumWidth),
            Math.ceil(lyricMetrics.advanceWidth) + (horizontalPadding + visualSlotWidth + visualSpacing) * 2
        )
    )

    onLyricTextChanged: {
        if (lyricText === activeLyricText) return;

        if (activeLyricText === "" || !lyricMostlyVisible || reducedMotion) {
            lyricChangeAnimation.stop();
            previousLyricText = "";
            activeLyricText = lyricText;
            lyricChangeProgress = 1;
            return;
        }

        previousLyricText = activeLyricText;
        activeLyricText = lyricText;
        lyricChangeProgress = 0;
        lyricChangeAnimation.restart();
    }

    onShowConditionChanged: {
        if (showCondition) return;
        lyricChangeAnimation.stop();
        previousLyricText = "";
        activeLyricText = lyricText;
        lyricChangeProgress = 1;
    }

    onTransitionProgressChanged: {
        if (lyricMostlyVisible) return;
        lyricChangeAnimation.stop();
        previousLyricText = "";
        activeLyricText = lyricText;
        lyricChangeProgress = 1;
    }

    anchors.fill: parent
    clip: true
    opacity: showCondition ? 1 : 0

    Behavior on opacity {
        enabled: !root.reducedMotion
        NumberAnimation {
            duration: showCondition ? Motion.toggle : Motion.exit
            easing.type: Easing.InOutQuad
        }
    }

    TextMetrics {
        id: lyricMetrics
        font.family: textFontFamily
        font.pixelSize: textPixelSize
        font.weight: Font.DemiBold
        font.letterSpacing: -0.15
        text: activeLyricText !== "" ? activeLyricText : lyricText
    }

    Text {
        id: lyricBaselineGuide
        anchors.verticalCenter: parent.verticalCenter
        text: "Ag国"
        opacity: 0
        font.pixelSize: textPixelSize
        font.family: textFontFamily
        font.weight: Font.DemiBold
        font.letterSpacing: -0.15
        wrapMode: Text.NoWrap
    }

    SequentialAnimation {
        id: lyricChangeAnimation

        NumberAnimation {
            target: root
            property: "lyricChangeProgress"
            from: 0
            to: 1
            duration: Motion.morph
            easing.type: Easing.OutCubic
        }

        ScriptAction {
            script: root.previousLyricText = ""
        }
    }

    Item {
        id: lyricContent

        x: root.lyricX
        width: root.textWidth
        height: parent.height
        opacity: root.clampedProgress

        Rectangle {
            id: coverFrame
            opacity: root.transferringCover ? 0 : 1

            anchors.left: parent.left
            anchors.leftMargin: (root.visualSlotWidth - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            width: root.coverSize
            height: root.coverSize
            radius: root.coverRadius
            color: Qt.alpha(StyleTokens.textPrimary, 0.10)
            antialiasing: true

            Rectangle {
                visible: !cover.ready
                anchors.centerIn: parent
                width: 16; height: 16; radius: 8
                color: "transparent"
                border.color: StyleTokens.textSecondary
                border.width: 1
                Rectangle {
                    anchors.centerIn: parent
                    width: 5; height: 5; radius: 2.5
                    color: StyleTokens.accent
                }
            }

            Rectangle {
                id: coverMask

                anchors.fill: parent
                radius: root.coverRadius
                antialiasing: true
                visible: false
                layer.enabled: true
            }

            CoverSwap {
                id: cover
                anchors.fill: parent
                art: root.currentArtUrl
                pixelSize: root.coverSize * 2
                animateChanges: root.lyricMostlyVisible && !root.transferringCover
                layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
                layer.effect: OpacityMask {
                    maskSource: coverMask
                }
            }
        }

        Item {
            id: lyricViewport

            anchors.horizontalCenter: parent.horizontalCenter
            width: root.lyricTextWidth
            height: parent.height
            clip: true

            Text {
                visible: root.previousLyricText !== ""
                y: root.lyricBaselineY - baselineOffset - 14 * root.lyricChangeProgress
                width: parent.width
                text: root.previousLyricText
                color: StyleTokens.textPrimary
                textFormat: Text.PlainText
                opacity: 1 - root.lyricChangeProgress
                font.pixelSize: root.textPixelSize
                font.family: root.textFontFamily
                font.weight: Font.DemiBold
                font.letterSpacing: -0.15
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }

            Text {
                visible: root.activeLyricText !== ""
                y: root.lyricBaselineY - baselineOffset
                    + (root.previousLyricText !== "" ? 12 * (1 - root.lyricChangeProgress) : 0)
                width: parent.width
                text: root.activeLyricText
                color: StyleTokens.textPrimary
                textFormat: Text.PlainText
                opacity: root.previousLyricText !== "" ? root.lyricChangeProgress : 1
                font.pixelSize: root.textPixelSize
                font.family: root.textFontFamily
                font.weight: Font.DemiBold
                font.letterSpacing: -0.15
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
            }
        }

        SwipeCavaBars {
            id: cavaBars

            anchors.right: parent.right
            anchors.rightMargin: (root.visualSlotWidth - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            levels: root.cavaLevels
            barCount: 5
            barWidth: 3
            barSpacing: 3
            minimumBarHeight: 4
            barColor: StyleTokens.accent
        }
    }

    SwipeClockRow {
        x: root.timeX
        width: root.textWidth
        height: parent.height
        visible: root.timeText !== "" && root.showSecondaryText && root.clampedProgress < 1
        opacity: 1 - root.clampedProgress
        timeText: root.timeText
        timeFontFamily: root.timeFontFamily
        textPixelSize: root.textPixelSize + 1
        recordingActive: root.recordingActive
        cachedTerminals: root.cachedTerminals
    }
}
