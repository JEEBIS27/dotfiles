import QtQuick
import QtQuick.Effects
import "../common/Motion.js" as Motion

Item {
    id: transition
    default property alias content: foreground.data
    required property string presentation
    required property string edgePanel
    required property real edgeExit
    required property bool animate
    readonly property bool accelerated: GraphicsInfo.api !== GraphicsInfo.Software
    readonly property bool motionEnabled: animate && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    property bool ready: false
    property bool firstLive: true
    property string renderedPresentation: ""
    property string renderedEdge: ""
    property real blend: 1
    property bool crossfade: false
    readonly property real incoming: Motion.smooth(blend)
    readonly property real defocus: Math.max(edgeExit, 1 - incoming)

    Component.onCompleted: {
        renderedPresentation = presentation
        renderedEdge = edgePanel
        ready = true
    }
    // A single state change updates the page, placement and activity bindings
    // in different orders. Pick the outgoing texture once they agree.
    onPresentationChanged: if (ready) Qt.callLater(transition.present)
    onEdgePanelChanged: if (ready) Qt.callLater(transition.present)
    onMotionEnabledChanged: if (ready && !motionEnabled) {
        fade.stop()
        settle.stop()
        rise = 0
        blend = 1
    }
    function present() {
        const samePlacement = edgePanel === renderedEdge
        if (samePlacement && renderedPresentation === presentation) return
        const privateView = renderedPresentation.startsWith("clipboard|") || presentation.startsWith("clipboard|")
        renderedPresentation = presentation
        renderedEdge = edgePanel
        fade.stop()
        settle.stop()
        rise = 0
        if (!motionEnabled) {
            blend = 1
            return
        }
        // Blend only within one placement. Never carry clipboard text or
        // a snapshot from one edge onto another surface. On interruption
        // keep the dominant image, preserving its current visibility.
        const reuseOld = crossfade && blend < 0.5
        crossfade = accelerated && samePlacement && !privateView
        if (crossfade && !reuseOld) firstLive = !firstLive
        blend = crossfade ? Math.min(blend, 1 - blend) : 0
        // Bring controls down through the already visible material. Keep
        // the fixed frame and pointer coordinates in the same surface.
        const enteringCenter = !samePlacement && edgePanel !== ""
        if (enteringCenter) {
            // A short empty history needs less travel than the controls.
            settle.from = edgePanel === "notification_center" ? -Math.min(18, height * 0.10) : -30
            settle.restart()
        }
        fade.duration = enteringCenter ? Motion.morph : Math.round(Motion.toggle * (1 - blend))
        fade.start()
    }

    property real rise: 0
    transform: Translate { y: transition.rise }
    NumberAnimation {
        id: settle
        target: transition
        property: "rise"
        to: 0; duration: Motion.travel
        easing.type: Easing.OutBack
        easing.overshoot: 1.1
    }

    NumberAnimation {
        id: fade
        target: transition
        property: "blend"
        to: 1
    }

    Item {
        id: foreground
        anchors.fill: parent
        opacity: transition.accelerated ? 1 : 1 - transition.defocus
    }

    ShaderEffectSource {
        id: first
        width: viewport.width
        height: viewport.height
        property rect viewport
        Binding on viewport {
            when: first.live
            value: Qt.rect(0, 0, foreground.width, foreground.height)
            restoreMode: Binding.RestoreNone
        }
        sourceRect: viewport
        visible: false
        sourceItem: transition.accelerated ? foreground : null
        hideSource: transition.accelerated
        live: transition.firstLive
    }
    ShaderEffectSource {
        id: second
        width: viewport.width
        height: viewport.height
        property rect viewport
        Binding on viewport {
            when: second.live
            value: Qt.rect(0, 0, foreground.width, foreground.height)
            restoreMode: Binding.RestoreNone
        }
        sourceRect: viewport
        visible: false
        sourceItem: transition.accelerated ? foreground : null
        hideSource: transition.accelerated
        live: !transition.firstLive
    }

    MultiEffect {
        visible: transition.accelerated && transition.crossfade && transition.blend < 1
        source: transition.firstLive ? second : first
        width: source.width
        height: source.height
        anchors.horizontalCenter: parent.horizontalCenter
        opacity: (1 - transition.incoming) * (1 - transition.edgeExit)
        blurEnabled: true
        blurMax: 8
        blur: transition.incoming
    }
    MultiEffect {
        visible: transition.accelerated
        source: transition.firstLive ? first : second
        width: source.width
        height: source.height
        anchors.horizontalCenter: parent.horizontalCenter
        opacity: 1 - transition.defocus
        blurEnabled: true
        blurMax: 8
        blur: transition.defocus
    }
}
