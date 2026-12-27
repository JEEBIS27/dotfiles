import QtQuick
import QtQuick.Controls
import IslandBackend
import "../common/Motion.js" as Motion

Item {
    id: root

    readonly property var userConfig: UserConfig

    property bool showCondition: false
    property string appName: ""
    property string summary: ""
    property string body: ""
    property string iconText: ""
    property bool expanded: false
    property int toggleButton: Qt.LeftButton
    property var configSource: null
    readonly property var activeConfig: configSource || userConfig
    property string iconFontFamily: activeConfig.iconFontFamily
    property string textFontFamily: activeConfig.textFontFamily
    property string heroFontFamily: activeConfig.heroFontFamily

    signal expansionToggleRequested()

    readonly property string contentText: {
        if (summary !== "" && body !== "" && body !== summary) return summary + "  " + body;
        if (summary !== "") return summary;
        if (body !== "") return body;
        return "新しい通知";
    }
    readonly property real minimumWidth: 112
    readonly property real compactMaximumWidth: 400
    readonly property real expandedMaximumWidth: 520
    readonly property real maximumWidth: expanded && hasOverflowContent ? expandedMaximumWidth : compactMaximumWidth
    readonly property bool hasIcon: iconText.trim().length > 0
    readonly property bool hasSource: appName !== "" && appName !== contentText
    readonly property real iconSlotWidth: hasIcon ? 18 : 0
    readonly property real contentSpacing: hasIcon ? 10 : 0
    readonly property real horizontalPadding: 16
    readonly property real compactVerticalPadding: 7
    readonly property real expandedVerticalPadding: 13
    readonly property bool motion: visible && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    property real expansion: expanded && hasOverflowContent ? 1 : 0
    Behavior on expansion {
        enabled: root.motion
        NumberAnimation { duration: root.expanded ? Motion.morph : Motion.exit; easing.type: Easing.OutCubic }
    }
    readonly property real verticalPadding: Motion.mix(compactVerticalPadding, expandedVerticalPadding, expansion)
    readonly property real sourceHeight: hasSource ? sourceLabel.implicitHeight + 2 : 0
    readonly property real expandedMaximumContentHeight: 240 - expandedVerticalPadding * 2 - sourceHeight
    readonly property real textBlockWidthAtMaximum: compactMaximumWidth - horizontalPadding * 2 - iconSlotWidth - contentSpacing
    readonly property real scrollMargin: 8
    readonly property real expandedTextBlockWidthAtMaximum: expandedMaximumWidth - horizontalPadding * 2 - iconSlotWidth - contentSpacing - scrollMargin
    readonly property real naturalContentWidth: Math.ceil(Math.max(compactContentProbe.implicitWidth,
        hasSource ? sourceLabel.implicitWidth : 0)) + iconSlotWidth + contentSpacing
    readonly property bool prefersWrappedContent: compactContentProbe.lineCount > 1 || compactContentProbe.implicitWidth > textBlockWidthAtMaximum
    readonly property bool hasOverflowContent: compactContentProbe.lineCount > 2
        || compactContentProbe.implicitWidth > textBlockWidthAtMaximum * 2
        || (compactContentProbe.implicitWidth > textBlockWidthAtMaximum && compactContentProbe.lineCount <= 1)
    readonly property real compactPreferredWidth: Math.max(minimumWidth, Math.min(compactMaximumWidth,
        naturalContentWidth + horizontalPadding * 2))
    readonly property real compactPreferredHeight: Math.max(56, Math.ceil(sourceHeight + Math.min(compactContentProbe.implicitHeight, contentMetrics.height * 2) + compactVerticalPadding * 2))
    readonly property real expandedPreferredWidth: expandedMaximumWidth
    readonly property real expandedPreferredHeight: Math.max(
        84,
        Math.min(240, Math.min(expandedMaximumContentHeight, expandedContentProbe.implicitHeight) + sourceHeight + expandedVerticalPadding * 2)
    )
    readonly property real preferredWidth: expanded && hasOverflowContent ? expandedPreferredWidth : compactPreferredWidth
    readonly property real preferredHeight: expanded && hasOverflowContent ? expandedPreferredHeight : compactPreferredHeight

    anchors.fill: parent
    anchors.margins: 0
    opacity: showCondition ? 1 : 0

    Behavior on opacity {
        enabled: root.motion
        NumberAnimation {
            duration: root.showCondition ? Motion.enter : Motion.exit
            easing.type: Easing.InOutQuad
        }
    }

    TextMetrics {
        id: contentMetrics
        font.family: textFontFamily
        font.pixelSize: Math.max(13, userConfig.bodyFontSize - 1)
        font.weight: Font.Medium
        text: contentText
    }

    Text {
        id: compactContentProbe
        x: -10000
        y: -10000
        height: 0
        opacity: 0
        width: textBlockWidthAtMaximum
        text: contentText
        font: contentMetrics.font
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
    }

    Text {
        id: expandedContentProbe
        x: -10000
        y: -10000
        height: 0
        opacity: 0
        width: expandedTextBlockWidthAtMaximum
        text: contentText
        font: contentMetrics.font
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        lineHeight: 1.05
    }

    Row {
        anchors.centerIn: parent
        width: Math.min(Math.max(0, parent.width - 2 * root.horizontalPadding),
            root.naturalContentWidth + root.scrollMargin * root.expansion)
        height: Math.max(0, parent.height - 2 * root.verticalPadding)
        spacing: root.contentSpacing

        Text {
            visible: root.hasIcon
            width: root.iconSlotWidth
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: root.expansion * Math.min(0, 10 - parent.height / 2)
            text: iconText
            color: StyleTokens.accent
            font.pixelSize: userConfig.iconFontSize
            font.family: iconFontFamily
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }

        Column {
            width: Math.max(0, parent.width - root.iconSlotWidth - root.contentSpacing)
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Text {
                id: sourceLabel
                visible: root.hasSource
                width: parent.width
                text: root.appName
                textFormat: Text.PlainText
                color: StyleTokens.textSecondary
                font.family: root.textFontFamily
                font.pixelSize: 12
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            // Retain the same text and sender while the capsule changes width.
            Flickable {
                id: expandedFlickable
                readonly property bool open: root.expanded && root.hasOverflowContent
                onOpenChanged: if (!open) contentY = 0
                width: parent.width
                height: Math.max(0, Math.min(contentHeight, root.height - root.verticalPadding * 2 - root.sourceHeight))
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                contentWidth: width
                contentHeight: expandedContentText.implicitHeight
                interactive: open && contentHeight > height
                ScrollBar.vertical: ScrollBar {
                    policy: expandedFlickable.open ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
                    active: expandedFlickable.interactive
                    width: 3
                    padding: 0
                    contentItem: Rectangle {
                        radius: 1.5
                        color: StyleTokens.textSecondary
                    }
                }
                Text {
                    id: expandedContentText
                    width: Math.max(0, expandedFlickable.width - root.scrollMargin * root.expansion)
                    text: root.contentText
                    textFormat: Text.PlainText
                    color: StyleTokens.textPrimary
                    font: contentMetrics.font
                    wrapMode: root.prefersWrappedContent || expandedFlickable.open ? Text.Wrap : Text.NoWrap
                    maximumLineCount: expandedFlickable.open || root.expansion > 0 ? 2147483647 : root.prefersWrappedContent ? 2 : 1
                    elide: expandedFlickable.open ? Text.ElideNone : Text.ElideRight
                    lineHeight: 1.05
                    onTextChanged: if (root.motion && root.showCondition) refresh.restart()
                    NumberAnimation {
                        id: refresh
                        target: expandedContentText
                        property: "opacity"
                        from: 0.5; to: 1; duration: Motion.hover
                    }
                }
            }
        }
    }

    activeFocusOnTab: hasOverflowContent
    Accessible.role: hasOverflowContent ? Accessible.Button : Accessible.StaticText
    Accessible.name: [appName, contentText].filter(Boolean).join("、")
    Accessible.onPressAction: if (hasOverflowContent) expansionToggleRequested()
    Keys.onReturnPressed: if (hasOverflowContent) expansionToggleRequested()
    Keys.onSpacePressed: if (hasOverflowContent) expansionToggleRequested()
    Keys.onDownPressed: event => {
        event.accepted = expandedFlickable.visible && expandedFlickable.interactive
        if (event.accepted)
            expandedFlickable.contentY = Math.min(expandedFlickable.contentHeight - expandedFlickable.height, expandedFlickable.contentY + 36)
    }
    Keys.onUpPressed: event => {
        event.accepted = expandedFlickable.visible && expandedFlickable.interactive
        if (event.accepted)
            expandedFlickable.contentY = Math.max(0, expandedFlickable.contentY - 36)
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: 2
        radius: Motion.mix(height / 2, 14, root.expansion)
        color: "transparent"
        border.width: root.activeFocus ? 2 : 0
        border.color: StyleTokens.accent
    }

    TapHandler {
        enabled: root.hasOverflowContent
        acceptedButtons: root.toggleButton
        onTapped: root.expansionToggleRequested()
    }
}
