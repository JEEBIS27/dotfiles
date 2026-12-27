import QtQuick
import QtQuick.Controls
import IslandBackend
import "../common"
import "../common/Motion.js" as Motion

Item {
    id: shell

    property bool open: false
    readonly property bool mounted: open || revealProgress > 0
    readonly property bool motion: Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    property point origin
    property bool hasOrigin: false
    required property real materialOpacity
    property var provider: null
    property var mainCapsule: null
    property real availableWidth: 0
    property string textFontFamily: ""
    property string heroFontFamily: ""
    property real revealProgress: 0
    readonly property alias surfaceItem: panelBody
    readonly property real panelScale: Motion.mix(hasOrigin ? 0.07 : 0.96, 1, revealProgress)

    readonly property real detailGap: 16
    readonly property real capsuleX: mainCapsule ? mainCapsule.x : 0
    readonly property real capsuleY: mainCapsule ? mainCapsule.y : 0
    readonly property real capsuleWidth: mainCapsule ? mainCapsule.width : 0
    readonly property real capsuleHeight: mainCapsule ? mainCapsule.height : 0
    readonly property bool rightSide: capsuleX + capsuleWidth + detailGap + width <= availableWidth - 16
        || capsuleX - width - detailGap < 16
    readonly property bool narrow: capsuleX - width - detailGap < 16
        && capsuleX + capsuleWidth + detailGap + width > availableWidth - 16
    readonly property bool stack: narrow && Screen.height >= capsuleY + capsuleHeight + detailGap + height + 12
    readonly property real shownX: narrow ? (availableWidth - width) / 2 : rightSide
        ? Math.min(availableWidth - width - 16, capsuleX + capsuleWidth + detailGap)
        : Math.max(16, capsuleX - width - detailGap)
    readonly property real shownY: stack ? capsuleY + capsuleHeight + detailGap : capsuleY + (capsuleHeight - height) / 2
    // Anchor the card at the saved note's dot. Capture the point once so
    // a panel reversal never depends on its own moving scene coordinates.
    function captureOrigin() {
        const date = provider?.selectedItem
        hasOrigin = !!date
        if (date)
            origin = date.mapToItem(shell.parent, date.width + 1.5, 0.5)
    }

    x: Motion.mix(hasOrigin ? origin.x - width / 2 : shownX + (rightSide ? -12 : 12), shownX, revealProgress)
    y: Motion.mix(hasOrigin ? origin.y - height / 2 : shownY + 4, shownY, revealProgress)
    width: Math.min(304, Math.max(0, availableWidth - 32))
    height: 304
    opacity: Motion.clamp(3 * revealProgress)
    enabled: open
    visible: mounted
    z: narrow && !stack && mainCapsule ? mainCapsule.z + 1 : 3

    function syncDraft() {
        const nextText = shell.provider ? shell.provider.noteDraft : "";
        if (noteInput.text !== nextText) {
            noteInput.text = nextText;
            noteScroll.contentY = 0;
        }
    }

    function focusEditor() {
        if (shell.open && shell.provider) {
            agenda.positionViewAtBeginning()
            if (agenda.count) {
                agenda.currentIndex = 0
                agenda.forceActiveFocus(Qt.TabFocusReason)
            } else noteInput.forceActiveFocus()
        }
    }

    function animateOpen(nextOpen) {
        revealAnimation.stop();
        if (nextOpen) {
            if (revealProgress <= 0) captureOrigin()
            syncDraft()
            Qt.callLater(shell.focusEditor)
        } else if (revealProgress === 1) {
            captureOrigin()
        }
        const target = nextOpen ? 1 : 0
        if (!motion || !provider) {
            revealProgress = target
            return
        }
        revealAnimation.to = target
        revealAnimation.duration = Math.abs(target - revealProgress) * (nextOpen ? Motion.enter : Motion.exit)
        revealAnimation.easing.type = nextOpen ? Easing.OutCubic : Easing.InOutQuad
        revealAnimation.start()
    }

    onOpenChanged: animateOpen(open)
    onProviderChanged: syncDraft()

    Component.onCompleted: {
        revealProgress = open ? 1 : 0;
        syncDraft();
        if (open)
            Qt.callLater(shell.focusEditor);
    }

    NumberAnimation {
        id: revealAnimation
        target: shell
        property: "revealProgress"
    }

    Connections {
        target: shell.provider
        ignoreUnknownSignals: true

        function onNoteDraftChanged() {
            shell.syncDraft();
        }
    }

    Item {
        id: panelBody
        anchors.fill: parent
        transform: Scale {
            origin.x: panelBody.width / 2
            origin.y: panelBody.height / 2
            xScale: shell.panelScale
            yScale: shell.panelScale
        }

        GlassSurface {
            materialOpacity: shell.materialOpacity
            anchors.fill: parent
            radius: StyleTokens.radiusPanel
            clip: true

            Text {
                id: noteDateLabel
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.leftMargin: 22
                anchors.topMargin: 20
                text: shell.provider ? shell.provider.selectedDateFullText : ""
                color: StyleTokens.textPrimary
                font.family: shell.heroFontFamily
                font.pixelSize: 15
                font.weight: Font.DemiBold
            }

            Text {
                anchors.left: noteDateLabel.left
                anchors.top: noteDateLabel.bottom
                anchors.topMargin: 3
                text: agenda.count ? "予定 " + agenda.count + "件  ·  メモ" : "メモ"
                color: StyleTokens.textDim
                font.family: shell.textFontFamily
                font.pixelSize: 11
            }

            Rectangle {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.rightMargin: 18
                anchors.topMargin: 19
                width: 26
                height: 26
                radius: 13
                color: closeMouse.containsMouse
                    ? Qt.rgba(1, 1, 1, 0.13)
                    : Qt.rgba(1, 1, 1, 0.06)

                Text {
                    anchors.centerIn: parent
                    text: "×"
                    color: StyleTokens.textSecondary
                    font.family: shell.textFontFamily
                    font.pixelSize: 17
                    font.weight: Font.Light
                }

                MouseArea {
                    id: closeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (shell.provider)
                            shell.provider.closeNote();
                    }
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 22
                anchors.rightMargin: 22
                anchors.topMargin: 72
                height: 1
                color: Qt.rgba(1, 1, 1, 0.09)
            }

            ListView {
                id: agenda
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                anchors.topMargin: 80
                height: Math.min(126, count * 42)
                clip: true
                model: shell.provider?.selectedEvents ?? []
                visible: count > 0
                activeFocusOnTab: visible
                boundsBehavior: Flickable.StopAtBounds
                keyNavigationWraps: false
                snapMode: ListView.SnapToItem
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                Keys.onEscapePressed: shell.provider?.closeNote()
                Keys.onReturnPressed: currentItem?.openEvent()
                Keys.onSpacePressed: currentItem?.openEvent()
                delegate: Item {
                    id: eventRow
                    required property var modelData
                    required property int index
                    width: agenda.width
                    height: 42
                    function openEvent() {
                        const link = modelData.open
                        if (link && /^https:\/\/(calendar|www)\.google\.com\/calendar\//.test(link))
                            Qt.openUrlExternally(link)
                    }
                    ItemDelegate {
                        id: entry
                        anchors.left: parent.left
                        anchors.right: join.left
                        anchors.rightMargin: 5
                        height: parent.height - 2
                        padding: 0
                        activeFocusOnTab: false
                        hoverEnabled: !!eventRow.modelData.open
                        Accessible.name: eventRow.modelData.when + " " + eventRow.modelData.title
                        onClicked: {
                            agenda.currentIndex = eventRow.index
                            eventRow.openEvent()
                        }
                        background: Rectangle {
                            radius: 12
                            color: Qt.alpha(StyleTokens.textPrimary, entry.down ? 0.16 : entry.hovered ? 0.09 : 0)
                            border.width: agenda.activeFocus && !join.activeFocus && agenda.currentIndex === eventRow.index ? 2 : 0
                            border.color: StyleTokens.accent
                            Behavior on color { enabled: shell.motion; ColorAnimation { duration: Motion.hover } }
                        }
                        contentItem: Item {
                            Rectangle {
                                x: 8
                                anchors.verticalCenter: parent.verticalCenter
                                width: 3
                                height: 24
                                radius: 1.5
                                color: shell.provider?.eventTint(eventRow.modelData) ?? StyleTokens.accent
                            }
                            Column {
                                x: 18
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 23
                                Text {
                                    text: eventRow.modelData.when
                                    color: StyleTokens.textSecondary
                                    font.family: shell.textFontFamily
                                    font.pixelSize: 10
                                    textFormat: Text.PlainText
                                    width: parent.width
                                    elide: Text.ElideRight
                                }
                                Text {
                                    text: eventRow.modelData.title
                                    color: StyleTokens.textPrimary
                                    font.family: shell.textFontFamily
                                    font.pixelSize: 12
                                    textFormat: Text.PlainText
                                    width: parent.width
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                    IslandButton {
                        id: join
                        visible: !!eventRow.modelData.meet
                        activeFocusOnTab: visible && agenda.currentIndex === eventRow.index
                        anchors.right: parent.right
                        anchors.rightMargin: 7
                        anchors.verticalCenter: parent.verticalCenter
                        width: visible ? 55 : 0
                        text: "Meet"
                        Accessible.name: eventRow.modelData.title + " の Meet を開く"
                        onClicked: {
                            const link = eventRow.modelData.meet
                            if (/^https:\/\/meet\.google\.com\//.test(link))
                                Qt.openUrlExternally(link)
                        }
                    }
                }
            }

            Flickable {
                id: noteScroll
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.top: parent.top
                anchors.leftMargin: 22
                anchors.rightMargin: 22
                anchors.bottomMargin: 22
                anchors.topMargin: 89 + agenda.height
                clip: true
                contentWidth: width
                contentHeight: Math.max(height, noteInput.paintedHeight + 4)
                boundsBehavior: Flickable.StopAtBounds

                TextEdit {
                    id: noteInput
                    Accessible.name: noteDateLabel.text + " のメモ"
                    width: noteScroll.width
                    height: Math.max(noteScroll.height, paintedHeight + 4)
                    color: StyleTokens.textPrimary
                    font.family: shell.textFontFamily
                    font.pixelSize: 13
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    selectByMouse: true
                    selectedTextColor: "#1b1c20"
                    selectionColor: "#d7e3f1"

                    onTextChanged: {
                        if (shell.provider)
                            shell.provider.setNoteDraft(text);
                    }

                    onCursorRectangleChanged: {
                        const bottom = cursorRectangle.y + cursorRectangle.height;
                        if (bottom > noteScroll.contentY + noteScroll.height)
                            noteScroll.contentY = bottom - noteScroll.height;
                        else if (cursorRectangle.y < noteScroll.contentY)
                            noteScroll.contentY = cursorRectangle.y;
                    }

                    Keys.onTabPressed: function(event) {
                        if (agenda.visible) {
                            agenda.forceActiveFocus(Qt.TabFocusReason)
                            event.accepted = true
                        } else event.accepted = false
                    }

                    Keys.onEscapePressed: function(event) {
                        if (shell.provider)
                            shell.provider.closeNote();
                        event.accepted = true;
                    }
                }

                Text {
                    visible: noteInput.text.length === 0
                    text: "ここにメモを入力"
                    color: StyleTokens.textDim
                    font.family: shell.textFontFamily
                    font.pixelSize: 13
                }
            }
        }
    }
}
