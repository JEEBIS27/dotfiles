import QtQuick
import "../common/Motion.js" as Motion
import QtQuick.Controls
import IslandBackend
import "../connectivity"

// Visual only. The button keeps a fixed hit area, focus ring and accessible state.
Item {
    id: disc
    required property AbstractButton button
    required property bool selected
    required property string glyph
    property string selectedGlyph: glyph
    property int glyphSize: 18
    property bool wifi: false
    property bool radio: false
    property string symbol: ""
    property bool expanded: false
    property bool scanning: false
    readonly property bool drawn: wifi || ["bluetooth", "night", "silent", "awake", "capture", "record", "timer", "power"].includes(symbol)
    property real stateProgress: selected ? 1 : 0
    Behavior on stateProgress {
        enabled: disc.ready && disc.motion && disc.drawn && (pending.running || disc.symbol === "awake" || reveal.running)
        NumberAnimation { duration: Motion.toggle; easing.type: Easing.InOutCubic }
    }
    property real expansion: expanded || ((symbol === "timer" || symbol === "power") && depressed) ? 1 : 0
    Behavior on expansion {
        enabled: disc.ready && disc.motion
        NumberAnimation { duration: disc.expanded ? Motion.toggle : Motion.hover; easing.type: Easing.OutCubic }
    }
    property bool reduceMotion: Qt.styleHints.accessibility.motionPreference === Qt.MotionPreference.ReducedMotion
    property color fill: StyleTokens.accent
    property color foreground: StyleTokens.onAccent
    property real idleAlpha: 0
    property real hoverAlpha: 0.18
    readonly property real radius: width / 2
    readonly property bool motion: visible && !reduceMotion
    readonly property string face: (selected ? "1" : "0") + (selected ? selectedGlyph : glyph)
    property string shownFace: ""
    readonly property bool showingActive: shownFace.charAt(0) === "1"
    readonly property color ink: (drawn ? extent > 0.34 && hole < 0.28 : showingActive) ? foreground : StyleTokens.textPrimary
    property real extent: 0
    property real hole: 0
    property bool ready: false

    function sync() {
        pending.stop()
        reveal.stop()
        changeIcon.stop()
        extent = selected ? 1 : 0
        hole = 0
        shownFace = face
        mark.scale = 1
    }
    Component.onCompleted: { sync(); ready = true }
    onMotionChanged: if (ready && !motion) {
        tap.stop()
        pressMotion.stop()
        scale = 1
        sync()
    }
    onFaceChanged: {
        if (!ready) return
        // Only animate a committed operation. Initial and passive device updates
        // must not look like a click, even if the adapter reports late.
        if (!motion || (!pending.running && symbol !== "awake")) { sync(); return }
        pending.stop()
        reveal.stop()
        changeIcon.stop()
        expand.to = selected ? 1 : extent
        hollow.to = selected ? 0 : 1
        reveal.start()
        if (drawn) shownFace = face
        else changeIcon.start()
    }

    Connections {
        target: disc.button
        function onPressed() { if (disc.motion) tap.restart() }
        function onReleased() { if (disc.motion) pending.restart() }
        function onCanceled() { tap.stop() }
    }
    // Programmatic clicks and a fast tap can press and release in the same frame.
    Timer { id: tap; interval: 66 }
    Timer { id: pending; interval: 1800 }
    readonly property bool depressed: motion && (button.down || tap.running)
    onDepressedChanged: if (ready && motion) {
        pressMotion.stop()
        pressMotion.to = depressed ? 0.92 : 1
        pressMotion.duration = depressed ? 66 : 142
        pressMotion.start()
    }
    NumberAnimation {
        id: pressMotion
        target: disc
        property: "scale"
        easing.type: Easing.OutCubic
    }
    Rectangle {
        anchors.fill: parent
        radius: disc.radius
        color: Qt.alpha(StyleTokens.textPrimary, disc.button.hovered || disc.button.down
            ? disc.hoverAlpha : disc.idleAlpha)
        border.width: disc.idleAlpha > 0 ? 1 : 0
        border.color: Qt.alpha(StyleTokens.textPrimary, 0.11)
        Behavior on color { enabled: disc.motion; ColorAnimation { duration: Motion.hover } }
    }

    // On release the hole expands from the same center, exposing the live
    // translucent surface underneath. Reversals continue at the current radii.
    Rectangle {
        anchors.centerIn: parent
        anchors.alignWhenCentered: false
        width: disc.width * disc.extent
        height: width
        radius: width / 2
        visible: disc.extent > 0 && disc.hole < 1
        color: disc.hole > 0 ? StyleTokens.transparent : disc.fill
        border.color: disc.fill
        border.pixelAligned: false
        border.width: disc.hole > 0 ? radius * (1 - disc.hole) : 0
    }
    ParallelAnimation {
        id: reveal
        NumberAnimation { id: expand; target: disc; property: "extent"; duration: Motion.toggle; easing.type: Easing.InOutCubic }
        NumberAnimation { id: hollow; target: disc; property: "hole"; duration: Motion.toggle; easing.type: Easing.InOutCubic }
        onFinished: { disc.extent = disc.selected ? 1 : 0; disc.hole = 0 }
    }
    Item {
        id: mark
        anchors.fill: parent
        opacity: Math.min(1, scale * 1.5)
        Accessible.ignored: true
        Text {
            anchors.centerIn: parent
            visible: !disc.drawn
            rotation: disc.symbol === "settings" && disc.depressed ? 45 : 0
            Behavior on rotation { enabled: disc.motion; NumberAnimation { duration: Motion.hover } }
            text: disc.shownFace.slice(1)
            font.family: UserConfig.iconFontFamily
            font.pixelSize: disc.glyphSize
            color: disc.ink
        }
        Loader {
            anchors.centerIn: parent
            active: disc.wifi
            sourceComponent: WifiStrength {
                width: 24; height: 24; strength: -1; ink: disc.ink
                activation: disc.stateProgress
                scanning: disc.scanning
            }
        }
        Loader {
            anchors.centerIn: parent
            active: disc.drawn && !disc.wifi
            width: disc.glyphSize * 1.15; height: width
            sourceComponent: ControlGlyph {
                symbol: disc.symbol
                amount: disc.stateProgress
                expansion: disc.expansion
                ink: disc.ink
            }
        }
        Rectangle {
            visible: disc.radio && width > 0
            anchors.centerIn: parent
            width: 25 * (1 - disc.stateProgress)
            height: 2
            radius: 1
            rotation: 45
            color: disc.ink
        }
    }
    SequentialAnimation {
        id: changeIcon
        NumberAnimation { target: mark; property: "scale"; to: 0.16; duration: 80; easing.type: Easing.InCubic }
        ScriptAction { script: disc.shownFace = disc.face }
        NumberAnimation { target: mark; property: "scale"; to: 1; duration: 172; easing.type: Easing.OutBack; easing.overshoot: 1.05 }
    }
}
