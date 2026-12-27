import QtQuick
import "../common"
import IslandBackend

Item {
    id: root

    readonly property var userConfig: UserConfig

    property bool showCondition: false
    property var device: null
    property real volumeLevel: -1
    property bool volumeMuted: false
    property string iconText: ""
    property string iconFontFamily: ""
    property string textFontFamily: ""

    readonly property string deviceName: {
        if (!device) return "Bluetooth device";

        const preferred = String(device.deviceName === undefined || device.deviceName === null ? "" : device.deviceName).trim();
        if (preferred.length > 0) return preferred;

        const alias = String(device.name === undefined || device.name === null ? "" : device.name).trim();
        if (alias.length > 0) return alias;

        const address = String(device.address === undefined || device.address === null ? "" : device.address).trim();
        return address.length > 0 ? address : "Bluetooth device";
    }
    readonly property bool batteryAvailable: !!(device && device.batteryAvailable)
    readonly property real batteryRawValue: batteryAvailable ? Math.max(0, Number(device.battery) || 0) : -1
    readonly property int batteryPercent: batteryAvailable
        ? Math.max(0, Math.min(100, Math.round(batteryRawValue <= 1 ? batteryRawValue * 100 : batteryRawValue)))
        : -1
    readonly property bool volumeAvailable: volumeLevel >= 0
    readonly property int volumePercent: volumeAvailable
        ? Math.max(0, Math.min(100, Math.round(volumeLevel * 100)))
        : -1
    readonly property color batteryColor: {
        if (!batteryAvailable) return StyleTokens.textMuted;
        if (batteryPercent <= 10) return StyleTokens.danger;
        if (batteryPercent <= 20) return StyleTokens.warning;
        return StyleTokens.accent;
    }

    HoverHandler { id: infoHover }
    Accessible.role: Accessible.StaticText
    Accessible.name: deviceName + "、接続済み" + (batteryAvailable ? "、バッテリー " + batteryPercent + "%" : "")
        + (volumeAvailable ? "、音量 " + volumePercent + "%" : "")

    anchors.fill: parent
    anchors.margins: 20
    opacity: showCondition ? 1 : 0

    Behavior on opacity {
        NumberAnimation {
            duration: Qt.styleHints.accessibility.motionPreference === Qt.MotionPreference.ReducedMotion ? 0 : showCondition ? 260 : 100
            easing.type: Easing.InOutQuad
        }
    }

    Column {
        anchors.fill: parent
        spacing: 16

        Item {
            width: parent.width
            height: 66

            Item {
                id: bluetoothIcon
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 44
                height: 58

                Text {
                    anchors.centerIn: parent
                    text: root.iconText
                    color: StyleTokens.accent
                    font.pixelSize: userConfig.iconFontSize + 16
                    font.family: root.iconFontFamily
                }
            }

            Item {
                id: batteryIcon
                visible: root.batteryAvailable
                anchors.right: parent.right
                y: infoBlock.y + Math.round((nameLine.height - height) / 2)
                width: 28
                height: 14

                Rectangle {
                    anchors.fill: parent
                    anchors.rightMargin: 2
                    radius: 4
                    color: "transparent"
                    border.color: StyleTokens.textSecondary
                    border.width: 1

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.margins: 2
                        radius: 2
                        width: root.batteryAvailable ? (parent.width - 4) * (root.batteryPercent / 100.0) : 0
                        color: root.batteryColor

                        Behavior on width {
                            NumberAnimation {
                                duration: 300
                                easing.type: Easing.OutCubic
                            }
                        }

                        Behavior on color {
                            ColorAnimation { duration: 160 }
                        }
                    }
                }

                Rectangle {
                    width: 2
                    height: 6
                    radius: 1
                    color: StyleTokens.textSecondary
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            Item {
                id: infoBlock
                anchors.left: bluetoothIcon.right
                anchors.leftMargin: 12
                anchors.right: batteryIcon.left
                anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                height: 44

                Row {
                    id: nameLine
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 22
                    spacing: 8

                    Text {
                        width: Math.max(0, parent.width - (batteryText.visible ? batteryText.implicitWidth + parent.spacing : 0))
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.deviceName
                        textFormat: Text.PlainText
                        color: StyleTokens.textPrimary
                        font.pixelSize: userConfig.bodyFontSize - 1
                        font.family: root.textFontFamily
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    RollingNumber {
                        id: batteryText
                        visible: root.batteryAvailable && (infoHover.hovered || root.batteryPercent <= 20)
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.batteryAvailable ? root.batteryPercent + "%" : "--"
                        color: root.batteryAvailable ? StyleTokens.textSecondary : StyleTokens.textSecondary
                        font.pixelSize: userConfig.bodyFontSize - 3
                        font.family: root.textFontFamily
                        font.weight: Font.DemiBold
                    }
                }

                Text {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    text: "✓  接続済み"
                    color: StyleTokens.success
                    font.pixelSize: userConfig.bodyFontSize - 4
                    font.family: root.textFontFamily
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }
            }
        }

        Item {
            width: parent.width
            height: 43
            visible: root.volumeAvailable

            LevelStatusIcon {
                id: volumeLabel
                anchors.left: parent.left
                anchors.leftMargin: 12
                anchors.verticalCenter: volumeTrack.verticalCenter
                width: 18; height: 18
                kind: root.volumeMuted ? "mute" : "volume"
                value: volumeTrack.fraction
                ink: StyleTokens.textPrimary
                Accessible.role: Accessible.StaticText
                Accessible.name: (root.volumeMuted ? "ミュート、音量" : "音量") + root.volumePercent + "%"
            }

            RollingNumber {
                id: volumeValue
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: volumeTrack.verticalCenter
                text: infoHover.hovered && root.volumeAvailable ? root.volumePercent + "%" : ""
                color: StyleTokens.textSecondary
                font.pixelSize: 12
                font.family: root.textFontFamily
                font.weight: Font.Medium
            }

            LevelTrack {
                id: volumeTrack
                anchors.left: volumeLabel.right
                anchors.leftMargin: 14
                anchors.right: volumeValue.left
                anchors.rightMargin: 14
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 15
                height: 7
                value: root.volumeLevel
                interpolate: true
            }
        }
    }
}
