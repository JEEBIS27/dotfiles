import QtQuick
import "../common/Motion.js" as Motion

Item {
    id: shell

    required property string requestedKind
    readonly property bool open: requestedKind !== ""
    readonly property bool mounted: open || revealProgress > 0
    // Retain the outgoing content during dismissal. Switching directly to
    // another menu replaces the contents without stacking two fading panels.
    property string panelKind: ""
    property point originPoint: Qt.point(0, 0)
    readonly property bool reduced: Qt.styleHints.accessibility.motionPreference === Qt.MotionPreference.ReducedMotion
    readonly property real hingeX: stacked ? Math.max(24, Math.min(width - 24, originPoint.x)) : width
    readonly property real hingeY: stacked ? 0 : Math.max(24, Math.min(height - 24, originPoint.y))
    property point shift: Qt.point(0, 0)
    onReducedChanged: if (reduced) {
        revealAnimation.stop()
        revealProgress = open ? 1 : 0
        moveContent.stop()
        shift = Qt.point(0, 0)
    }
    required property real materialOpacity
    property var provider: null
    property var mainCapsule: null
    required property bool stacked
    required property real availableHeight
    required property real inset
    readonly property real minimumWidth: 250
    property real detailGap: 16
    property string iconFontFamily: ""
    property string textFontFamily: ""
    property string heroFontFamily: ""

    property real revealProgress: 0
    readonly property alias surfaceItem: panelBody

    readonly property real capsuleX: mainCapsule ? mainCapsule.x : 0
    readonly property real capsuleY: mainCapsule ? mainCapsule.y : 0
    readonly property real capsuleHeight: mainCapsule ? mainCapsule.height : 0
    readonly property real shownX: stacked ? capsuleX : Math.max(inset, capsuleX - width - detailGap)
    readonly property real shownY: stacked ? capsuleY + capsuleHeight + detailGap : capsuleY
    readonly property real panelScale: 0.96 + revealProgress * 0.04

    function startPanelAnimation(nextOpen) {
        revealAnimation.stop();
        if (reduced) {
            revealProgress = nextOpen ? 1 : 0;
            return;
        }

        if (nextOpen) {
            revealAnimation.to = 1;
            revealAnimation.duration = Math.max(1, Motion.enter * (1 - revealProgress));
            revealAnimation.easing.type = Easing.OutCubic;
            revealAnimation.start();
        } else {
            revealAnimation.to = 0;
            revealAnimation.duration = Math.max(1, Motion.exit * revealProgress);
            revealAnimation.easing.type = Easing.OutCubic;
            revealAnimation.start();
        }
    }

    x: shownX + (stacked ? 0 : 12) * (1 - revealProgress)
    y: shownY + (stacked ? -12 : 4) * (1 - revealProgress)
    width: stacked ? (mainCapsule?.width ?? 0) : Math.min(318, Math.max(minimumWidth, capsuleX - detailGap - inset))
    height: Math.min(404, Math.max(0, availableHeight - shownY - inset))
    enabled: open && !provider?.previewBrightness
    opacity: revealProgress * (provider?.neighborsOpacity ?? 1)
    visible: mounted
    z: 3

    onRequestedKindChanged: {
        if (requestedKind) {
            const origin = provider?.detailOrigin?.(requestedKind) ?? Qt.point(width / 2, height / 2)
            const dx = origin.x - originPoint.x, dy = origin.y - originPoint.y
            const distance = Math.max(1, Math.hypot(dx, dy))
            const moving = panelKind && panelKind !== requestedKind && revealProgress > 0
            // A switch replaces content immediately, including any sensitive
            // prompts. Only the new page travels from the trigger direction.
            moveContent.stop()
            if (moving && !reduced && !provider?.keyboardNavigating) {
                shift = Qt.point(Math.max(-18, Math.min(18, shift.x + 14 * dx / distance)),
                                 Math.max(-18, Math.min(18, shift.y + 14 * dy / distance)))
                moveContent.start()
            } else shift = Qt.point(0, 0)
            originPoint = origin
            panelKind = requestedKind
            focusTimer.restart()
        } else {
            focusTimer.stop()
        }
    }
    onOpenChanged: startPanelAnimation(open)

    Timer {
        id: focusTimer
        interval: 0
        onTriggered: if (shell.open && panelLoader.item) panelLoader.item.enterPanel()
    }

    PropertyAnimation {
        id: moveContent
        target: shell; property: "shift"; to: Qt.point(0, 0)
        duration: Motion.toggle
        easing.type: Easing.OutCubic
    }

    NumberAnimation {
        id: revealAnimation

        target: shell
        property: "revealProgress"
    }

    Component.onCompleted: revealProgress = open ? 1 : 0

    Item {
        id: panelBody

        anchors.fill: parent
        transform: Scale {
            origin.x: shell.hingeX
            origin.y: shell.hingeY
            xScale: shell.panelScale
            yScale: shell.panelScale
        }

        Loader {
            id: panelLoader
            anchors.fill: parent
            active: shell.mounted
            asynchronous: false
            visible: active
            onLoaded: if (shell.open) focusTimer.restart()

            sourceComponent: Component {
                ConnectivityDetailPanel {
                    materialOpacity: shell.materialOpacity
                    frameWidth: shell.mainCapsule.centerFrameWidth
                    provider: shell.provider
                    panelKind: shell.panelKind
                    iconFontFamily: shell.iconFontFamily
                    textFontFamily: shell.textFontFamily
                    heroFontFamily: shell.heroFontFamily
                    presentationProgress: shell.revealProgress
                    shift: shell.shift
                }
            }
        }
    }
}
