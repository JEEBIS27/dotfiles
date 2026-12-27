import QtQuick
import QtQuick.Controls
import IslandBackend
import "../common"
import "../island"

AbstractButton {
    id: action
    required property string glyph
    required property string label
    property bool selected: false
    property bool toggle: false
    property string symbol: ""
    property bool playing: false
    property bool scanning: false
    property bool wifi: false
    property bool keyboardSelected: false
    property int glyphSize: 18
    readonly property real radius: height / 2
    hoverEnabled: true
    focusPolicy: Qt.NoFocus
    padding: 0
    Accessible.name: label
    Accessible.checkable: toggle
    Accessible.checked: selected
    IslandHint {
        requested: action.hovered || action.keyboardSelected
        immediate: action.keyboardSelected
        text: action.label
    }
    opacity: enabled ? 1 : 0.52
    background: Item {}
    contentItem: ActionDisc {
        button: action
        selected: action.selected
        symbol: action.symbol
        scanning: action.scanning
        glyph: action.symbol === "playback" ? "" : action.glyph
        Loader {
            active: action.symbol === "playback"
            anchors.centerIn: parent
            width: 22; height: 22
            sourceComponent: PlayPauseGlyph {
                playing: action.playing
                ink: StyleTokens.textPrimary
            }
        }
        glyphSize: action.glyphSize
        wifi: action.wifi
        radio: action.toggle
        idleAlpha: action.toggle ? 0.13 : 0
        hoverAlpha: action.toggle ? 0.24 : 0.18
    }
}
