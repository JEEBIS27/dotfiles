import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: panel
    readonly property var catalog: JSON.parse(Quickshell.env("JEEBIS_THEME_MENU"))
    property bool saving: false

    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.namespace: "jeebis-theme-menu"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

    FileView {
        id: result
        path: panel.catalog.result
        preload: false
        atomicWrites: true
        onSaved: Qt.quit()
        onSaveFailed: Qt.exit(2)
    }
    ThemeMenu {
        anchors.fill: parent
        focus: true
        catalog: panel.catalog
        onCancelled: if (!panel.saving) Qt.quit()
        onChosen: name => {
            if (panel.saving) return
            panel.saving = true
            result.setText(name)
        }
    }
}
