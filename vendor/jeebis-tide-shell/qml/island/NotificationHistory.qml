import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import IslandBackend
import "../common/Motion.js" as Motion
import "../controlcenter"

Item {
    id: root

    readonly property var userConfig: UserConfig
    readonly property bool motion: visible && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion

    property var notificationModel: null
    property string iconFontFamily: userConfig.iconFontFamily
    property string textFontFamily: userConfig.textFontFamily
    property string heroFontFamily: userConfig.heroFontFamily

    readonly property real headerHeight: 28
    readonly property real listTopGap: 9
    readonly property real cardHeight: 49
    readonly property real cardRadius: 16
    readonly property real cardGap: 7
    readonly property int maxVisibleItems: 3
    readonly property int itemCount: notificationModel ? notificationModel.count : 0
    readonly property bool hasNotifications: itemCount > 0
    readonly property real rawListContentHeight: hasNotifications
        ? itemCount * cardHeight + (itemCount - 1) * cardGap
        : 0
    readonly property real listContentHeight: Math.min(
        rawListContentHeight,
        maxVisibleItems * cardHeight + (maxVisibleItems - 1) * cardGap
    )

    Item {
        id: header

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: root.headerHeight

        Row {
            anchors.left: parent.left
            anchors.leftMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: 1
            spacing: 8

            Item {
                width: 18
                height: 18

                Shape {
                    width: 24
                    height: 24
                    scale: 0.75
                    transformOrigin: Item.TopLeft
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        fillColor: StyleTokens.transparent
                        strokeColor: StyleTokens.accent
                        strokeWidth: 1.8
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin

                        PathSvg {
                            path: "M3.7 8.2V3.9 M3.7 3.9H8 M3.7 3.9l3 3 M4 12a8.3 8.3 0 1 0 2.7-6.1"
                        }
                    }

                    ShapePath {
                        fillColor: StyleTokens.transparent
                        strokeColor: StyleTokens.accent
                        strokeWidth: 1.8
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin

                        PathSvg {
                            path: "M12 7.5V12l3 1.8"
                        }
                    }
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "通知"
                textFormat: Text.PlainText
                color: StyleTokens.textPrimary
                font.pixelSize: 15
                font.family: root.textFontFamily
                font.weight: Font.Bold
                font.letterSpacing: 0.1
            }
        }
    }

    Item {
        id: listViewport

        anchors.top: header.bottom
        anchors.topMargin: root.listTopGap
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        clip: true

        Text {
            visible: !root.hasNotifications
            anchors.centerIn: parent
            text: "通知はありません"
            textFormat: Text.PlainText
            color: StyleTokens.textSecondary
            font.pixelSize: 14
            font.family: root.textFontFamily
            font.weight: Font.Medium
        }

        ListView {
            id: listView

            anchors.fill: parent
            visible: root.hasNotifications
            clip: true
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            model: root.notificationModel
            currentIndex: -1
            spacing: root.cardGap

            add: Transition {
                enabled: root.motion
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.exit }
                NumberAnimation { property: "scale"; from: 0.97; to: 1; duration: Motion.toggle; easing.type: Easing.OutCubic }
            }
            remove: Transition {
                enabled: root.motion
                ParallelAnimation {
                    NumberAnimation {
                        property: "opacity"
                        to: 0
                        duration: Motion.press
                        easing.type: Easing.InOutCubic
                    }

                    NumberAnimation {
                        property: "scale"
                        to: 0.94
                        duration: Motion.exit
                        easing.type: Easing.InOutCubic
                    }
                }
            }

            displaced: Transition {
                enabled: root.motion
                NumberAnimation {
                    properties: "x,y"
                    duration: Motion.morph
                    easing.type: Easing.OutCubic
                }
            }

            ScrollBar.vertical: ScrollBar {
                active: listView.moving || listView.dragging
                policy: ScrollBar.AsNeeded
                width: 3

                contentItem: Rectangle {
                    radius: 1.5
                    color: StyleTokens.textSecondary
                }

                background: Rectangle {
                    color: StyleTokens.transparent
                }
            }

            delegate: AbstractButton {
                id: delegateItem

                width: listView.width
                height: root.cardHeight
                hoverEnabled: true
                focusPolicy: Qt.StrongFocus
                Accessible.name: "通知を消去、" + titleText
                Keys.onReturnPressed: click()
                onClicked: {
                    if (root.notificationModel && index >= 0 && index < root.notificationModel.count)
                        root.notificationModel.remove(index)
                }

                readonly property string titleText: model.summary !== ""
                    ? model.summary
                    : "通知"
                readonly property string bodyText: model.body !== "" && model.body !== model.summary
                    ? model.body
                    : ""

                background: Rectangle {
                    radius: root.cardRadius
                    color: Qt.alpha(StyleTokens.textPrimary, delegateItem.down ? 0.24 : delegateItem.hovered ? 0.18 : 0.10)
                    border.width: delegateItem.visualFocus ? 2 : 0
                    border.color: StyleTokens.accent
                }

                Item {
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.top: parent.top
                    anchors.topMargin: 3
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 6

                    Text {
                        anchors.top: parent.top
                        width: parent.width
                        height: 18
                        text: delegateItem.titleText
                        textFormat: Text.PlainText
                        color: StyleTokens.textPrimary
                        font.pixelSize: 15
                        font.family: root.textFontFamily
                        font.weight: Font.Bold
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                    }

                    Text {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 16
                        text: delegateItem.bodyText
                        textFormat: Text.PlainText
                        color: StyleTokens.textSecondary
                        font.pixelSize: 13
                        font.family: root.textFontFamily
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                    }
                }

                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }
        }
    }
}
