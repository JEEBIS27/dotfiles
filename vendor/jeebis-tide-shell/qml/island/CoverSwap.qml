pragma ComponentBehavior: Bound
import QtQuick
import "../common/Motion.js" as Motion

// Swap only decoded images. Keep the old frame while loading and coalesce
// fast skips to the latest track without restarting an in-flight slide.
Item {
    id: cover
    required property string art
    property int pixelSize: 120
    property bool animateChanges: true
    readonly property bool ready: front.status === Image.Ready
    readonly property bool motion: animateChanges && visible
        && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    property Item front: a
    readonly property Item back: front === a ? b : a
    property real phase: 1
    property int direction: 1
    property double previousUntil: 0
    clip: true

    function previous() { previousUntil = Date.now() + 1600 }
    function next() { previousUntil = 0 }
    function update() {
        if (!art) {
            slide.stop()
            phase = 1
            a.path = b.path = ""
            return
        }
        if (slide.running || front.path === art) return
        back.path = art
        if (back.status !== Image.Ready && back.status !== Image.Error) return
        const travel = motion && ready && back.status === Image.Ready
        direction = Date.now() < previousUntil ? -1 : 1
        previousUntil = 0
        front = back
        if (travel) {
            phase = 0
            slide.start()
        } else phase = 1
    }
    onArtChanged: Qt.callLater(update)
    Component.onCompleted: update()
    onMotionChanged: if (!motion && slide.running) slide.complete()
    NumberAnimation {
        id: slide
        target: cover
        property: "phase"
        to: 1
        duration: Motion.morph
        easing.type: Easing.OutCubic
        onFinished: cover.update()
    }

    component Frame: Image {
        id: frame
        property string path: ""
        source: path
        asynchronous: true
        sourceSize: Qt.size(cover.pixelSize, cover.pixelSize)
        fillMode: Image.PreserveAspectCrop
        width: cover.width
        height: cover.height
        visible: status === Image.Ready && (cover.front === frame || cover.phase < 1)
        x: cover.direction * width * ((cover.front === frame ? 1 : 0) - cover.phase)
        onStatusChanged: if (status === Image.Ready || status === Image.Error) Qt.callLater(cover.update)
    }
    Frame { id: a }
    Frame { id: b }
}
