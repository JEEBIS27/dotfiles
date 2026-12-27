import QtQuick
import QtQuick.Effects
import QtQuick.Controls
import IslandBackend
import "AgentIdentity.js" as Agent
import "../common"
import "../common/Motion.js" as Motion
import "../design"

Button {
    id: button
    property real surfaceOpacity: 1
    property real labelOpacity: 1
    property real labelBlur: 0
    property color outlineColor: StyleTokens.surfaceBorder
    property color surfaceColor: outsideFrame ? Qt.alpha(StyleTokens.panel, 0.76) : Qt.alpha(StyleTokens.textPrimary, 0.10)
    readonly property real surfaceRadius: Math.min(outsideFrame ? height / 2 : 15, width / 2, height / 2)
    property bool outsideFrame: false
    property real capsuleFrameWidth: 4
    property real pixelRatio: Screen.devicePixelRatio
    property bool marked: false
    property var activity: null
    property bool hideSignal: false
    readonly property bool hasSignal: !!activity && ["working", "progress", "needs", "done", "auth", "timer", "record", "notification"].includes(activity.kind)
    readonly property string agent: activity?.kind === "auth"
        ? Agent.iconFor(activity.source?.app) : Agent.provider(activity)
    property string description: text
    implicitHeight: 28
    implicitWidth: Math.max(28, Math.min(hasSignal ? 144 : 200, label.implicitWidth + 20 + marks.width + (hasSignal && text ? 6 : 0)))
    padding: 4
    opacity: enabled ? 1 : 0.45
    hoverEnabled: true
    Accessible.name: description
    IslandHint {
        requested: (button.hovered || button.visualFocus) && button.description !== button.text
        immediate: button.visualFocus
        text: button.description
        y: button.height + 5
    }
    background: IslandSurface {
        opacity: button.surfaceOpacity
        radius: button.surfaceRadius
        // A detached chip sits over the wallpaper. Retain its material under
        // the hover tint so the label keeps the same contrast at the edge.
        color: button.marked ? StyleTokens.accent : button.down || button.hovered
            ? Qt.tint(button.surfaceColor, Qt.alpha(StyleTokens.textPrimary, button.down ? 0.16 : 0.09))
            : button.surfaceColor
        outsideFrame: button.outsideFrame
        pixelRatio: button.pixelRatio
        frameWidth: button.visualFocus ? 2 : button.outsideFrame ? button.capsuleFrameWidth : 0
        frameColor: button.visualFocus ? StyleTokens.accent : button.outlineColor
    }
    contentItem: Item {
        opacity: button.labelOpacity
        scale: button.pressed && !button.visualFocus ? 0.95 : 1
        Behavior on scale {
            enabled: Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
            NumberAnimation { duration: Motion.press; easing.type: Easing.OutCubic }
        }
        layer.enabled: button.labelBlur > 0.01
        layer.effect: MultiEffect { blurEnabled: true; blurMax: 8; blur: button.labelBlur }
        Row {
            anchors.verticalCenter: parent.verticalCenter
            // Use the same leading inset for short chips and full-width list rows.
            x: button.hasSignal && button.text ? Math.min(8, (parent.width - width) / 2) : (parent.width - width) / 2
            spacing: 6
            Loader {
                id: marks
                active: button.hasSignal
                anchors.verticalCenter: parent.verticalCenter
                sourceComponent: Row {
                    spacing: 6
                    AuthGlyph {
                        visible: button.activity?.kind === "auth"
                        phase: visible ? button.activity?.phase || "" : ""
                        identity: button.activity?.id || ""
                        width: 20; height: 20
                    }
                    TimerArc {
                        visible: button.activity?.kind === "timer"
                        running: !!button.activity?.running
                        active: visible
                        fraction: button.activity?.fraction ?? 0
                        lineWidth: 2
                        width: 20; height: 20
                    }
                    NotificationMark {
                        row: button.activity
                        visible: button.activity?.kind === "notification"
                    }
                    ActivitySignal {
                        row: button.activity
                        visible: !button.hideSignal && !["auth", "timer", "notification"].includes(button.activity?.kind)
                        width: 20; height: 20
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    AgentIcon { agent: button.agent }
                }
            }
            Text {
                id: label
                visible: !!text
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Math.max(0, button.availableWidth - marks.width - (button.hasSignal ? 6 : 0)))
                text: button.text
                color: button.marked ? StyleTokens.onAccent : StyleTokens.textPrimary
                font.family: UserConfig.textFontFamily
                font.pixelSize: 12
                font.weight: Font.DemiBold
                textFormat: Text.PlainText
                elide: Text.ElideRight
            }
        }
    }
}
