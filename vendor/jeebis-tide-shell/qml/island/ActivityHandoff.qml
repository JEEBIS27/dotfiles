import QtQuick
import "../common/Motion.js" as Motion

// Keep the old foreground and the traveling chip alive across a change in rank.
QtObject {
    id: handoff
    required property var foreground
    required property var secondary
    required property bool animate
    readonly property bool motionEnabled: animate && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    property var main: null
    property var chip: null
    property var other: null
    property string direction: ""
    property real separation: 0
    readonly property bool moving: direction !== ""
    // Both directions use the same path. An update can reverse a split at
    // any point without teleporting the chip or switching text at full opacity.
    readonly property real travelProgress: {
        const t = Math.min(1, separation / 0.82)
        return t * t * (3 - 2 * t)
    }
    readonly property real contact: 0.32
    readonly property bool docked: separation < contact
    readonly property real mainOpacity: !moving ? 1 : separation < contact
        ? 1 - separation / contact : Math.min(1, (separation - contact) / 0.4)
    signal merging(var row, bool finished)

    function settle() {
        motion.stop()
        main = foreground
        chip = secondary
        direction = ""
        other = null
    }

    function travel(nextDirection) {
        motion.stop()
        direction = nextDirection
        motion.to = direction === "split" ? 1 : 0
        motion.duration = Math.round(Math.abs(motion.to - separation) * Motion.travel)
        if (direction === "merge") merging(foreground, false)
        motion.start()
    }

    function reconcile() {
        if (!motionEnabled) return settle()
        if (moving) {
            const mergingNow = foreground?.id === chip.id
            if (!mergingNow && secondary?.id !== chip.id) return settle()
            const updated = chip.updated
            chip = mergingNow ? foreground : secondary
            if (!mergingNow) other = foreground
            else if (secondary?.id === other?.id) other = secondary
            main = docked ? chip : other
            if (mergingNow !== (direction === "merge")) travel(mergingNow ? "merge" : "split")
            else if (mergingNow && updated !== chip.updated) merging(chip, false)
        } else if (chip && chip.id === foreground?.id && chip.id !== main?.id) {
            separation = 1
            other = main
            chip = foreground
            travel("merge")
        } else if (main && main.id === secondary?.id && main.id !== foreground?.id) {
            separation = 0
            other = foreground
            chip = secondary
            travel("split")
        } else {
            settle()
        }
    }
    onDockedChanged: if (moving) main = docked ? chip : other
    onForegroundChanged: Qt.callLater(reconcile)
    onSecondaryChanged: Qt.callLater(reconcile)
    onMotionEnabledChanged: Qt.callLater(reconcile)
    Component.onCompleted: Qt.callLater(reconcile)
    readonly property NumberAnimation motion: NumberAnimation {
        target: handoff
        property: "separation"
        easing.type: Easing.Linear
        onFinished: {
            if (handoff.direction === "merge" && handoff.chip?.updated === handoff.foreground?.updated && handoff.foreground?.id === handoff.chip?.id)
                handoff.merging(handoff.foreground, true)
            handoff.settle()
        }
    }
}
