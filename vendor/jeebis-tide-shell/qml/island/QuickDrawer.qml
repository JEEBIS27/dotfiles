pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import IslandBackend
import "../common"

// Sleep prevention and capture share the same detail surface as the routes.
// Their launchers stay in the grid so they can also dismiss the panel.
Item {
    id: drawer
    required property var control
    required property var hub
    required property int columns
    required property real gap
    readonly property var tiles: [
        ["silent", "通知オフ", "\uf0f3", "S", "\uf1f6"],
        ["night", "夜間モード", "\uf185", "N", "\uf186"],
        ["awake", "点灯維持", "\uf0f4", "A"],
        ["timer", "タイマー", "\uf252", "T"],
        ["capture", "画面撮影", "\uf125", "G"],
        ["record", "録画", "\uf03d", "R", "\uf04d"]
    ]
    function itemAt(index) { return buttons.itemAt(index) }
    function active(key) {
        return (key === "silent" && control.focusEnabled) || (key === "night" && control.nightLightEnabled)
            || (key === "awake" && !!hub?.awake) || (key === "record" && !!(hub?.recording || hub?.startingRecording))
    }
    function activate(key) {
        if (key === "silent") control.toggleFocus()
        else if (key === "night") control.toggleNightLight()
        else if (key === "timer") control.timerRequested()
        else if (key === "record") { hub.toggleRecording(); control.dismissRequested() }
        else control.toggleDetail(key)
    }
    Grid {
        id: grid
        anchors.fill: parent
        columns: drawer.columns
        rowSpacing: drawer.gap
        columnSpacing: drawer.gap
        Repeater {
            id: buttons
            model: drawer.tiles
            delegate: AbstractButton {
                id: tile
                required property var modelData
                readonly property string key: modelData[0]
                readonly property bool selected: drawer.active(key)
                readonly property bool isToggle: key === "night" || key === "silent" || key === "awake" || key === "record"
                readonly property real radius: circle.radius
                width: (grid.width - (grid.columns - 1) * grid.columnSpacing) / grid.columns
                height: (grid.height + grid.rowSpacing) / (6 / grid.columns) - grid.rowSpacing
                padding: 0
                focusPolicy: Qt.NoFocus
                readonly property string label: key === "record" && selected ? "録画停止" : modelData[1]
                Accessible.name: label
                Accessible.checkable: isToggle
                Accessible.checked: selected
                hoverEnabled: true
                onClicked: drawer.activate(key)
                IslandHint {
                    requested: (tile.hovered && !drawer.control.keyboardHintsVisible && !drawer.control.keyboardNavigating) || immediate
                    immediate: drawer.control.keyboardTarget === tile
                    text: tile.label + (tile.selected && tile.key !== "record" ? "・オン" : "")
                }
                background: Item {}
                contentItem: Item {
                    ActionDisc {
                        id: circle
                        anchors.centerIn: parent
                        width: Math.min(parent.width, parent.height)
                        height: width
                        button: tile
                        symbol: tile.key
                        expanded: drawer.control.detailKind === tile.key
                        selected: tile.selected
                        glyph: tile.modelData[2]
                        selectedGlyph: tile.modelData[4] || glyph
                        glyphSize: Math.max(18, Math.min(26, width * 0.36))
                        idleAlpha: drawer.control.detailKind === tile.key ? 0.22 : 0.115
                        hoverAlpha: 0.22
                        fill: tile.key === "record" ? StyleTokens.danger : StyleTokens.accent
                        foreground: tile.key === "record" ? StyleTokens.panel : StyleTokens.onAccent
                        reduceMotion: drawer.control.reduceMotion
                    }
                }
            }
        }
    }
}
