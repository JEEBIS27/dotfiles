import QtQuick
import QtQuick.Shapes
import IslandBackend
import "../common/Motion.js" as Motion

Item {
    id: root
    property bool active: false
    property bool animateChanges: true
    property string stateKey: ""
    property real fill: active ? 1 : 0
    property bool ready: false
    readonly property bool motion: ready && visible && animateChanges
        && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    width: 24
    height: 24

    // Reversal follows the displayed fill. Changing tracks settles immediately
    // so an incoming track never appears to have just been liked.
    function settle() {
        transition.stop()
        fill = active ? 1 : 0
    }
    onStateKeyChanged: {
        ready = false
        settle()
        Qt.callLater(() => { ready = true })
    }
    Component.onCompleted: { ready = true; settle() }
    onMotionChanged: if (!motion) settle()
    onActiveChanged: {
        if (!motion) { settle(); return }
        transition.stop()
        transition.to = active ? 1 : 0
        transition.duration = Math.abs(transition.to - fill) * Motion.morph
        transition.start()
    }
    NumberAnimation {
        id: transition
        target: root
        property: "fill"
        easing.type: Easing.InOutCubic
    }

    component Heart: Shape {
        id: heart
        required property bool filled
        anchors.centerIn: parent
        width: 24; height: 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: heart.filled ? StyleTokens.accent : "transparent"
            strokeColor: heart.filled ? StyleTokens.accent : StyleTokens.textPrimary
            strokeWidth: 2
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: "M20.84 4.61a5.5 5.5 0 0 0-7.78 0L12 5.67l-1.06-1.06a5.5 5.5 0 0 0-7.78 7.78l1.06 1.06L12 21.23l7.78-7.78 1.06-1.06a5.5 5.5 0 0 0 0-7.78z" }
        }
    }
    Heart {
        filled: false
        scale: 1 - 0.1 * Math.sin(Math.PI * root.fill)
        opacity: 1 - root.fill
    }
    Heart {
        filled: true
        opacity: Motion.clamp(root.fill * 2)
        scale: Motion.mix(0.38, 1, root.fill)
    }
}
