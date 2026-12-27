import QtQuick
import "../common/Motion.js" as Motion
import QtQuick.Controls
import IslandBackend

Item {
    id: root

    required property var provider
    readonly property bool motion: visible && !provider?.keyboardNavigating
        && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    property real confirmation: confirming ? 1 : 0
    Behavior on confirmation {
        enabled: root.motion
        NumberAnimation { duration: Motion.toggle; easing.type: Easing.InOutCubic }
    }
    readonly property bool compact: height < 90 || width < 300
    readonly property bool confirming: !!provider && provider.powerConfirmation !== ""
    readonly property bool restarting: confirming && provider.powerConfirmation === "restart"
    readonly property string family: provider ? provider.textFontFamily : ""
    readonly property color actionColor: restarting ? StyleTokens.warning : StyleTokens.danger
    readonly property string actionLabel: restarting ? "再起動" : "電源オフ"

    // ControlCenterLayer owns the keyboard cursor, shortcuts and confirmation.
    // Replace all four targets during confirmation so taps cannot pass through.
    Row {
        id: actions
        visible: opacity > 0
        enabled: !root.confirming
        scale: 1 - 0.075 * root.confirmation
        opacity: 1 - Motion.smooth(root.confirmation * 2)
        anchors.centerIn: parent
        width: Math.min(parent.width, 408)
        spacing: root.compact ? 4 : 8

        Repeater {
            model: [
                { glyph: "\uf023", label: "ロック", key: "L" },
                { glyph: "\uf186", label: "スリープ", key: "S" },
                { glyph: "\uf021", label: "再起動", key: "R" },
                { glyph: "\uf011", label: "電源オフ", key: "P" }
            ]

            delegate: Button {
                id: action

                required property int index
                required property var modelData
                readonly property bool current: !!root.provider && root.provider.powerSelection === index
                readonly property color ink: index === 3 ? StyleTokens.danger
                    : index === 2 ? StyleTokens.warning : StyleTokens.textPrimary
                width: (actions.width - 3 * actions.spacing) / 4
                height: Math.min(root.height, root.compact ? 66 : 98)
                padding: 0
                focusPolicy: Qt.NoFocus
                enabled: !!root.provider && !root.confirming
                hoverEnabled: true
                text: modelData.label
                Accessible.name: text
                Accessible.focused: current && root.visible
                onClicked: root.provider.requestPowerAction(index)

                HoverHandler { cursorShape: Qt.PointingHandCursor }
                background: Rectangle {
                    radius: StyleTokens.radiusModule
                    color: Qt.alpha(StyleTokens.textPrimary, action.down ? 0.24 : action.hovered ? 0.18 : 0)
                    border.color: StyleTokens.accent
                    border.width: action.current ? 2 : 0
                }
                contentItem: Item {
                    Column {
                        anchors.centerIn: parent
                        spacing: root.compact ? 2 : 7

                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: root.compact ? 32 : 50
                            height: width
                            radius: width / 2
                            color: action.index >= 2 ? Qt.alpha(action.ink, action.down ? 0.24 : 0.12)
                                : Qt.alpha(StyleTokens.textPrimary, 0.10)
                            Text {
                                anchors.centerIn: parent
                                text: action.modelData.glyph
                                color: action.ink
                                font.family: root.provider ? root.provider.iconFontFamily : ""
                                font.pixelSize: root.compact ? 15 : 21
                                Accessible.ignored: true
                            }
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: action.text
                            opacity: action.index >= 2 || action.hovered || action.current
                                || !!root.provider?.keyboardHintsVisible ? 1 : 0
                            color: StyleTokens.textPrimary
                            font.family: root.family
                            font.pixelSize: root.compact ? 11 : 13
                            font.weight: Font.DemiBold
                            Accessible.ignored: true
                        }
                    }

                    Rectangle {
                        visible: !!root.provider && root.provider.keyboardHintsVisible
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 3
                        width: 20
                        height: 20
                        radius: 6
                        color: StyleTokens.accent
                        Text {
                            anchors.centerIn: parent
                            text: action.modelData.key
                            color: StyleTokens.onAccent
                            font.family: root.family
                            font.pixelSize: 11
                            font.weight: Font.Bold
                        }
                    }
                }
            }
        }
    }

    Column {
        anchors.centerIn: parent
        visible: opacity > 0
        enabled: root.confirming
        scale: 0.93 + 0.07 * root.confirmation
        opacity: Motion.smooth(2 * root.confirmation - 1)
        spacing: root.compact ? 4 : 12

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.restarting ? "再起動しますか？" : "電源を切りますか？"
            color: StyleTokens.textPrimary
            font.family: root.family
            font.pixelSize: root.compact ? 13 : 16
            font.weight: Font.DemiBold
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8
            Repeater {
                model: 2
                delegate: Button {
                    id: choice
                    required property int index
                    readonly property bool confirm: index === 1
                    width: Math.min(148, (root.width - 8) / 2)
                    height: root.compact ? 32 : 40
                    padding: 0
                    hoverEnabled: true
                    focusPolicy: Qt.NoFocus
                    text: confirm ? root.actionLabel : "キャンセル"
                    Accessible.name: text
                    Accessible.description: confirm ? "Enter" : "Esc"
                    onClicked: {
                        if (!root.confirming) return;
                        if (confirm) root.provider.confirmPowerAction();
                        else root.provider.powerConfirmation = "";
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: StyleTokens.radiusButton
                        color: choice.confirm ? Qt.alpha(root.actionColor, choice.down ? 0.24 : choice.hovered ? 0.18 : 0.12)
                            : Qt.alpha(StyleTokens.textPrimary, choice.down ? 0.24 : choice.hovered ? 0.18 : 0.10)
                        border.color: root.actionColor
                        border.width: choice.confirm ? 1 : 0
                    }
                    contentItem: Text {
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: choice.text + (choice.confirm ? "  Enter" : "  Esc")
                        color: StyleTokens.textPrimary
                        font.family: root.family
                        font.pixelSize: root.compact ? 11 : 12
                        font.weight: Font.DemiBold
                    }
                }
            }
        }
    }
}
