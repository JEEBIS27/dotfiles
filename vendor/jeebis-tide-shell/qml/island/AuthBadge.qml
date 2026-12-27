import QtQuick
import "../common"

// A cached terminal never requests space or wakes an auto-hidden Island.
Item {
    id: badge
    required property var terminals
    readonly property string label: "sudo 認証済み · " + terminals.join(" / ")
    implicitWidth: 17
    implicitHeight: 17
    Accessible.role: Accessible.StaticText
    Accessible.name: label
    AuthGlyph { anchors.fill: parent; phase: "cached" }
    HoverHandler { id: hover }
    IslandHint {
        requested: badge.visible && hover.hovered
        text: badge.label
        y: badge.height + 14
    }
}
