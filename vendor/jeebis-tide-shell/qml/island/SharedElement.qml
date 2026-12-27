import QtQuick
import Qt5Compat.GraphicalEffects
import IslandBackend
import "../common/Motion.js" as Motion

// Lives outside the clipped capsule. Copy only the public symbol, never a
// texture containing another panel, clipboard data or a password field.
Item {
    id: bridge
    required property bool allowed
    required property string page
    required property var destination
    required property string artwork
    required property var weather
    required property string iconFont
    property string kind: ""
    property string targetPage: ""
    property rect origin
    property real phase: 1
    property bool returning: false
    property string dateText: ""
    readonly property bool traveling: allowed && kind !== "" && page === targetPage
    visible: traveling
    Accessible.ignored: true
    function cancel() {
        flight.stop()
        kind = ""
        phase = 1
    }
    function capture(element, source, nextPage, back = false) {
        if (!allowed || !source || !source.visible || !source.width || !source.height
                || (element === "art" && !artwork)) {
            cancel()
            return
        }
        const interrupted = traveling && kind === element
        const item = interrupted ? symbol : source
        const point = item.mapToItem(bridge, item.width / 2, item.height / 2)
        flight.stop()
        origin = Qt.rect(point.x, point.y, item.width, item.height)
        targetPage = nextPage
        returning = back
        dateText = String(new Date().getDate())
        kind = element
        phase = 0
        flight.start()
    }
    onPageChanged: if (page !== targetPage) cancel()
    onAllowedChanged: if (!allowed) cancel()
    onArtworkChanged: if (kind === "art") cancel()
    NumberAnimation {
        id: flight
        target: bridge; property: "phase"
        from: 0; to: 1
        duration: bridge.returning ? Motion.morph : Motion.travel
        easing.type: Easing.InOutCubic
        onFinished: bridge.kind = ""
    }

    Item {
        id: symbol
        // Re-sample during travel: the destination is inside a resizing surface.
        readonly property rect frame: {
            const t = bridge.phase, a = bridge.origin, item = bridge.destination
            if (!bridge.traveling || !item || !item.width) return a
            const p = item.mapToItem(bridge, item.width / 2, item.height / 2)
            return Qt.rect(Motion.mix(a.x, p.x, t), Motion.mix(a.y, p.y, t),
                           Motion.mix(a.width, item.width, t), Motion.mix(a.height, item.height, t))
        }
        width: frame.width; height: frame.height
        x: frame.x - width / 2; y: frame.y - height / 2
        visible: !!bridge.destination
        Rectangle {
            id: artMask
            anchors.fill: parent
            visible: false
            radius: 10 * (bridge.returning ? 1 - bridge.phase : bridge.phase)
            layer.enabled: bridge.kind === "art" && GraphicsInfo.api !== GraphicsInfo.Software
        }
        Image {
            anchors.fill: parent
            layer.enabled: artMask.layer.enabled
            layer.effect: OpacityMask { maskSource: artMask }
            source: bridge.kind === "art" ? bridge.artwork : ""
            fillMode: Image.PreserveAspectCrop
            visible: bridge.kind === "art"
            mipmap: true
        }
        Loader {
            anchors.centerIn: parent
            active: bridge.kind === "weather"
            sourceComponent: WeatherIcon {
                weatherType: bridge.weather?.weatherType || "sunny"
                glyph: bridge.weather?.iconGlyph || ""
                animateColor: false
                foreground: StyleTokens.textPrimary
                animateSky: false
                iconColor: Qt.tint(StyleTokens.textPrimary,
                    Qt.alpha(bridge.weather?.iconColor || StyleTokens.textPrimary, bridge.phase))
                iconFontFamily: bridge.iconFont
                iconSize: Math.min(symbol.width, symbol.height)
            }
        }
        Rectangle {
            anchors.centerIn: parent
            visible: bridge.kind === "date"
            width: Math.min(parent.width, parent.height); height: width; radius: width / 2
            color: Qt.alpha(StyleTokens.accent, bridge.phase)
            Text {
                anchors.centerIn: parent
                text: bridge.dateText
                font.family: UserConfig.textFontFamily
                font.pixelSize: 13; font.weight: Font.DemiBold
                color: bridge.phase > 0.52 ? StyleTokens.onAccent : StyleTokens.textPrimary
            }
        }
    }
}
