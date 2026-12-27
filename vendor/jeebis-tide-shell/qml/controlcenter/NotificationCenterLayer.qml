import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import IslandBackend
import "../island"

Item {
    id: notificationCenter

    signal clearAllRequested()

    property var notificationModel: null
    property string iconFontFamily: UserConfig.iconFontFamily
    property string textFontFamily: UserConfig.textFontFamily
    property string heroFontFamily: UserConfig.heroFontFamily

    readonly property bool hasNotifications: notificationModel && notificationModel.count > 0
    readonly property real contentHeight: 218
    readonly property real verticalPadding: 10
    readonly property real horizontalPadding: 22

    NotificationHistory {
        id: notificationHistory

        anchors.fill: parent
        anchors.topMargin: notificationCenter.verticalPadding
        anchors.bottomMargin: notificationCenter.verticalPadding
        anchors.leftMargin: notificationCenter.horizontalPadding
        anchors.rightMargin: notificationCenter.horizontalPadding
        notificationModel: notificationCenter.notificationModel
        iconFontFamily: notificationCenter.iconFontFamily
        textFontFamily: notificationCenter.textFontFamily
        heroFontFamily: notificationCenter.heroFontFamily
    }

    // Keep the action inside the first notification card so it does not create
    // a separate black toolbar above the list.
    AbstractButton {
        id: clearButton

        z: 100
        opacity: notificationCenter.hasNotifications ? 1 : 0.5
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: notificationCenter.verticalPadding + 3
        anchors.rightMargin: notificationCenter.horizontalPadding + 2
        width: 24
        height: 24
        enabled: notificationCenter.hasNotifications
        hoverEnabled: true
        Accessible.name: "すべて消去"
        ToolTip.visible: hovered || visualFocus
        ToolTip.delay: visualFocus ? 0 : 350
        ToolTip.text: Accessible.name
        onClicked: notificationCenter.clearAllRequested()
        Keys.onReturnPressed: click()
        background: Rectangle {
            radius: 8
            color: Qt.alpha(StyleTokens.textPrimary, clearButton.hovered ? 0.18 : 0.10)
            border.width: clearButton.visualFocus ? 2 : 0
            border.color: StyleTokens.accent
        }

        Behavior on opacity {
            NumberAnimation {
                duration: 180
                easing.type: Easing.OutCubic
            }
        }

        Item {
            id: trashIcon

            anchors.centerIn: parent
            width: 24
            height: 24
            scale: clearButton.down ? 0.70 : 0.75

            Behavior on scale {
                NumberAnimation {
                    duration: 280
                    easing.type: Easing.OutCubic
                }
            }

            Shape {
                id: trashBody

                x: 0
                y: clearButton.hovered ? 1 : 0
                width: parent.width
                height: parent.height
                preferredRendererType: Shape.CurveRenderer

                Behavior on y {
                    NumberAnimation {
                        duration: 360
                        easing.type: Easing.OutCubic
                    }
                }

                ShapePath {
                    fillColor: StyleTokens.transparent
                    strokeColor: StyleTokens.textDim
                    strokeWidth: 1.8
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin

                    PathSvg {
                        path: "M5 6v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V6 M10 11v6 M14 11v6"
                    }
                }
            }

            Item {
                id: trashLid

                x: 0
                transformOrigin: Item.Right
                y: clearButton.hovered ? -1.5 : 0
                width: parent.width
                height: parent.height
                rotation: clearButton.hovered ? 12 : 0

                Behavior on y {
                    NumberAnimation {
                        duration: 360
                        easing.type: Easing.OutCubic
                    }
                }

                Behavior on rotation {
                    NumberAnimation {
                        duration: 360
                        easing.type: Easing.OutCubic
                    }
                }

                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        fillColor: StyleTokens.transparent
                        strokeColor: StyleTokens.textDim
                        strokeWidth: 1.8
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin

                        PathSvg {
                            path: "M3 6h18 M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2"
                        }
                    }
                }
            }
        }

        HoverHandler { cursorShape: Qt.PointingHandCursor }
    }
}
