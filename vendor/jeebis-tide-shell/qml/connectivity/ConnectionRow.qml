import QtQuick
import QtQuick.Controls
import IslandBackend

Button {
    id: root

    property string iconFontFamily: ""
    property string textFontFamily: ""
    property string glyph: ""
    property string subtitle: ""
    property string actionText: ""
    property string actionName: actionText
    property bool current: false
    property bool locked: false
    property bool wifi: false
    property bool saved: false
    property int strength: -1
    property int battery: -1
    property bool persistentSubtitle: false
    property bool canForget: false
    readonly property bool inspecting: hovered || activeFocus || forget.activeFocus
    signal forgetRequested()
    signal revealRequested()

    height: visible ? 58 : 0
    padding: 0
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Accessible.name: [text, subtitle, actionName].filter(Boolean).join("、")
    onActiveFocusChanged: if (activeFocus) revealRequested()
    Keys.onReturnPressed: event => { if (!event.isAutoRepeat) click(); }
    Keys.onEnterPressed: event => { if (!event.isAutoRepeat) click(); }

    HoverHandler { cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }

    background: Rectangle {
        radius: StyleTokens.radiusModule
        color: root.current ? (root.down || root.hovered ? StyleTokens.connectivityCardHover : StyleTokens.connectivityCard)
            : Qt.alpha(StyleTokens.textPrimary, root.down ? 0.24 : root.hovered && root.enabled ? 0.18 : 0)
        border.width: root.activeFocus ? 2 : 0
        border.color: StyleTokens.accent
    }

    contentItem: Item {
        Rectangle {
            id: badge
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            width: 34
            height: width
            radius: width / 2
            color: root.current ? StyleTokens.accent : Qt.alpha(StyleTokens.textPrimary, 0.10)
            WifiStrength {
                anchors.centerIn: parent
                visible: root.wifi
                ink: root.current ? StyleTokens.onAccent : StyleTokens.textPrimary
                strength: root.strength
            }
            Text {
                anchors.centerIn: parent
                visible: !root.wifi
                text: root.glyph
                color: root.current ? StyleTokens.onAccent : StyleTokens.textSecondary
                font.pixelSize: 15
                font.family: root.iconFontFamily
                Accessible.ignored: true
            }
        }

        Column {
            anchors.left: badge.right
            anchors.leftMargin: 10
            anchors.right: trailing.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Text {
                width: parent.width
                text: root.text
                maximumLineCount: root.inspecting && !root.subtitle ? 2 : 1
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                textFormat: Text.PlainText
                color: StyleTokens.textPrimary
                font.pixelSize: 13
                font.family: root.textFontFamily
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: text.length > 0 && (root.inspecting || root.persistentSubtitle)
                text: root.subtitle
                textFormat: Text.PlainText
                color: StyleTokens.textSecondary
                font.pixelSize: 11
                font.family: root.textFontFamily
                elide: Text.ElideRight
            }
        }

        Row {
            id: trailing
            // Keep the unpair target fixed when the action caption appears.
            layoutDirection: Qt.RightToLeft
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Button {
                id: forget
                visible: root.canForget
                anchors.verticalCenter: parent.verticalCenter
                width: 46
                height: 34
                padding: 0
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                text: "解除"
                Accessible.name: root.text + " のペアリングを解除"
                onClicked: root.forgetRequested()
                onActiveFocusChanged: if (activeFocus) root.revealRequested()
                Keys.onReturnPressed: event => { if (!event.isAutoRepeat) click(); }
                Keys.onEnterPressed: event => { if (!event.isAutoRepeat) click(); }
                background: Rectangle {
                    radius: StyleTokens.radiusButton
                    color: Qt.alpha(StyleTokens.danger, forget.down ? 0.24 : forget.hovered ? 0.15 : 0)
                    border.width: forget.activeFocus ? 2 : 0
                    border.color: StyleTokens.accent
                }
                contentItem: Text {
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: forget.text
                    color: StyleTokens.danger
                    font.family: root.textFontFamily
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }
            }
            Item {
                visible: root.battery >= 0 && !root.inspecting
                width: 24
                height: 12
                anchors.verticalCenter: parent.verticalCenter
                Accessible.ignored: true
                Rectangle {
                    width: 21
                    height: 12
                    radius: 3
                    color: StyleTokens.transparent
                    border.color: StyleTokens.textSecondary
                    Rectangle {
                        x: 2
                        y: 2
                        width: (parent.width - 4) * Math.max(0, root.battery) / 100
                        height: 8
                        radius: 1
                        color: root.battery <= 15 ? StyleTokens.warning : StyleTokens.textPrimary
                    }
                }
                Rectangle {
                    x: 22
                    y: 4
                    width: 2
                    height: 4
                    radius: 1
                    color: StyleTokens.textSecondary
                }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.saved && !root.current && !root.inspecting
                text: "\uf02e"
                color: StyleTokens.textSecondary
                font.pixelSize: 11
                font.family: root.iconFontFamily
                Accessible.ignored: true
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: (!root.inspecting || !root.actionText) && (root.current || root.wifi)
                text: root.current ? "\uf00c" : root.locked ? "\uf023" : "\uf13e"
                color: StyleTokens.textSecondary
                font.pixelSize: 11
                font.family: root.iconFontFamily
                Accessible.ignored: true
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: text.length > 0 && root.inspecting
                text: root.actionText
                color: root.enabled ? StyleTokens.textPrimary : StyleTokens.textSecondary
                font.pixelSize: 12
                font.family: root.textFontFamily
                font.weight: Font.DemiBold
            }
        }
    }
}
