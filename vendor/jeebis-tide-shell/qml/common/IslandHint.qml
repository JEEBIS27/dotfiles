import QtQuick
import QtQuick.Controls
import IslandBackend

// Screen readers keep the full name even when the visual label is tucked away.
ToolTip {
    id: tip
    required property bool requested
    property bool immediate: false
    visible: requested && text.length > 0 && parent && parent.visible
    delay: immediate ? 0 : 340
    x: Math.round((parent.width - width) / 2)
    y: parent.height - 4
    margins: 6
    padding: 6
    horizontalPadding: 12
    width: Math.min(252, implicitWidth)
    background: Rectangle {
        color: Qt.alpha(StyleTokens.panel, 0.96)
        radius: height / 2
        border.color: Qt.alpha(StyleTokens.textPrimary, 0.22)
    }
    contentItem: Text {
        text: tip.text
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: StyleTokens.textPrimary
        font.family: UserConfig.textFontFamily
        font.pixelSize: 13
        font.weight: Font.DemiBold
    }
}
