import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import IslandBackend

RowLayout {
    id: reply
    required property var row
    required property var hub
    signal editingRequested()
    readonly property string key: row?.id || ""
    visible: !!row?.native && !!row?.actions?.some(pair => pair[0] === "inline-reply") && !hub?.privateMode
    onKeyChanged: editor.clear()
    onVisibleChanged: if (!visible) editor.clear()
    function submit() {
        if (!visible || editor.inputMethodComposing || !editor.text.trim()) return
        hub.send({op:"action", id:key, value:"inline-reply", text:editor.text})
        editor.clear()
    }
    TextField {
        id: editor
        Layout.fillWidth: true
        Layout.minimumWidth: 32
        maximumLength: 4096
        placeholderText: "返信"
        Accessible.name: placeholderText
        color: StyleTokens.textPrimary
        placeholderTextColor: StyleTokens.textSecondary
        font.family: UserConfig.textFontFamily
        font.pixelSize: 13
        onPressed: reply.editingRequested()
        onAccepted: reply.submit()
        background: Rectangle {
            color: Qt.alpha(StyleTokens.textPrimary, 0.09)
            radius: 12
            border.width: editor.activeFocus ? 2 : 0
            border.color: StyleTokens.accent
        }
    }
    IslandButton {
        text: "送信"
        marked: true
        enabled: !!editor.text.trim()
        onClicked: reply.submit()
    }
}
