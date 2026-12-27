import QtQuick
import "../common/Motion.js" as Motion
import QtQuick.Controls
import IslandBackend
import "../common"
import "../connectivity"

Rectangle {
    id: route
    required property string title
    required property string detail
    property string glyph: ""
    property bool wifi: false
    property bool connected: false
    property bool available: true
    property bool separateToggle: false
    property bool busy: false
    property bool scanning: false
    property bool pairing: false
    property bool failed: false
    property var links: []
    property bool current: false
    property bool showDetail: false
    property Item keyboardTarget: null
    property alias switchItem: icon
    property alias detailItem: details
    signal toggleRequested()
    signal openRequested()
    radius: height / 2
    readonly property bool highlighted: details.hovered || details.down || current
    color: Qt.alpha(StyleTokens.textPrimary, highlighted ? 0.19 : 0.105)
    border.color: Qt.alpha(StyleTokens.textPrimary, 0.09)
    readonly property bool motion: Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    Behavior on color { enabled: route.motion; ColorAnimation { duration: Motion.hover } }

    AbstractButton {
        id: details
        anchors.fill: parent
        anchors.leftMargin: route.separateToggle ? icon.width + 10 : 0
        padding: 0
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        Accessible.name: route.title + " " + route.detail + "、詳細"
        onClicked: route.openRequested()
        background: Item {}
        contentItem: Item {
            scale: route.motion && details.down ? 0.97 : 1
            Behavior on scale { enabled: route.motion; NumberAnimation { duration: Motion.press; easing.type: Easing.OutCubic } }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: route.separateToggle ? 5 : icon.width + 15
                anchors.right: parent.right
                anchors.rightMargin: 12
                spacing: 2
                Text {
                    width: parent.width
                    text: route.title
                    elide: Text.ElideRight
                    color: StyleTokens.textPrimary
                    font.family: UserConfig.textFontFamily
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                }
                Text {
                    id: subtitle
                    width: parent.width
                    visible: route.busy || route.showDetail
                    text: route.busy ? "切り替え中…" : route.detail
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: StyleTokens.textPrimary
                    font.family: UserConfig.textFontFamily
                    font.pixelSize: 12
                }
            }
        }
        IslandHint {
            text: route.detail
            requested: !route.busy && (!subtitle.visible || subtitle.truncated)
                && (details.hovered || immediate)
            immediate: route.keyboardTarget === details
        }
    }

    Loader {
        z: 2
        active: route.separateToggle
        anchors.centerIn: icon
        width: icon.width + 6; height: width
        sourceComponent: RadioFeedback {
            working: route.busy || route.pairing
            searching: !route.wifi && route.current && route.scanning
            failed: route.failed
            links: route.links
        }
    }

    CenterAction {
        id: icon
        x: 8
        width: height
        // Even diameters keep the center of a 24-unit mark on the pixel grid.
        height: 2 * Math.floor((route.height - 16) / 2)
        anchors.verticalCenter: parent.verticalCenter
        selected: route.connected
        toggle: route.separateToggle
        enabled: route.available && !route.busy
        glyph: route.glyph
        symbol: route.separateToggle && !route.wifi ? "bluetooth" : ""
        wifi: route.wifi
        scanning: route.scanning && route.current
        glyphSize: 20
        keyboardSelected: route.keyboardTarget === icon
        label: route.separateToggle ? route.title + (route.connected ? "をオフ" : "をオン") : route.detail
        Accessible.ignored: !route.separateToggle
        onClicked: route.separateToggle ? route.toggleRequested() : route.openRequested()
    }
}
