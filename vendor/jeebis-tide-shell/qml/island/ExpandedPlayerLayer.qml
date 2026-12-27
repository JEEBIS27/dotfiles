import QtQuick
import QtQuick.Controls
import Qt5Compat.GraphicalEffects
import "../common"
import "../common/Motion.js" as Motion
import IslandBackend
import Quickshell.Services.Mpris
import Quickshell.Widgets
import "../common/SpotifyTrack.js" as SpotifyTrack

Item {
    id: root

    signal controlPressed()
    signal backgroundClicked()
    signal closeRequested()
    signal keyboardFocusRequested()
    signal keyboardFocusReleased()
    signal previousRequested()
    signal timerToggleRequested(int hours, int minutes)
    signal timerResetRequested()
    signal timerDurationRequested(int hours, int minutes)

    readonly property var userConfig: UserConfig

    property bool showCondition: false
    readonly property bool reducedMotion: Qt.styleHints.accessibility.motionPreference === Qt.MotionPreference.ReducedMotion
    readonly property alias coverItem: coverPanel
    readonly property alias timerItem: timerPage.ring
    property bool transferringCover: false
    property real headerReveal: 1
    property string currentArtUrl: ""
    property string currentTrack: ""
    property string currentArtist: ""
    property string timePlayed: "0:00"
    property string timeTotal: "0:00"
    property real trackProgress: 0
    property var activePlayer: null
    property var spotifyFavorites: null
    readonly property bool spotifyPlayer: SpotifyTrack.isSpotifyPlayer(activePlayer)
    readonly property string spotifyTrackUri: SpotifyTrack.currentUri(activePlayer)
    readonly property bool favoriteAvailable: spotifyFavorites && spotifyPlayer
        && spotifyTrackUri !== "" && spotifyFavorites.connected
        && spotifyFavorites.stateKnown && spotifyFavorites.trackUri === spotifyTrackUri
    readonly property bool favoriteLiked: favoriteAvailable && spotifyFavorites.liked
    readonly property bool favoriteBusy: spotifyFavorites && spotifyFavorites.busy
    property string iconFontFamily: userConfig.iconFontFamily
    property string textFontFamily: userConfig.textFontFamily
    property int timerSelectedHours: 0
    property int timerSelectedMinutes: 5
    property int timerTotalSeconds: 300
    property int timerRemainingSeconds: 0
    property bool timerRunning: false
    property bool timerActive: false
    property real visualizerPhase: 0
    property int currentPage: 0
    property int pendingPage: -1
    readonly property int pageCount: 2
    property real pageProgress: 0
    readonly property real clampedPageProgress: Math.max(0, Math.min(1, pageProgress))
    readonly property real pageSlideDistance: Math.max(1, viewport.width + 24)

    readonly property bool isPlaying: activePlayer && activePlayer.playbackState === MprisPlaybackState.Playing

    function visualizerLevel(index) {
        const phase = visualizerPhase + index * 0.78;
        const primary = (Math.sin(phase) + 1) * 0.5;
        const secondary = (Math.sin(phase * 2 + index * 0.95) + 1) * 0.5;
        return 0.22 + primary * 0.42 + secondary * 0.24;
    }

    function pausedVisualizerLevel(index) {
        const levels = [0.34, 0.58, 0.82, 0.58, 0.34];
        return levels[index] || 0.4;
    }

    function togglePlayback() {
        if (!activePlayer || !activePlayer.canControl) return;

        if (activePlayer.canTogglePlaying) {
            activePlayer.togglePlaying();
            return;
        }

        if (activePlayer.playbackState === MprisPlaybackState.Playing) {
            if (activePlayer.canPause) activePlayer.pause();
            return;
        }

        if (activePlayer.canPlay) activePlayer.play();
    }

    function showPage(page) {
        settlePage(page);
    }

    function settlePage(page) {
        const targetPage = Math.max(0, Math.min(pageCount - 1, page));
        pendingPage = -1;
        pageSettleAnimation.stop();
        pageStrip.interactive = false;
        pendingPage = targetPage;
        pageSettleAnimation.startProgress = clampedPageProgress;
        pageSettleAnimation.endProgress = targetPage;

        if (reducedMotion || Math.abs(clampedPageProgress - targetPage) < 0.001) {
            pageProgress = targetPage;
            finishPageSettle();
            return;
        }

        pageSettleAnimation.restart();
    }

    function finishPageSettle() {
        if (pendingPage < 0)
            return;

        currentPage = pendingPage;
        pendingPage = -1;
        pageProgress = currentPage;
        updateKeyboardFocusForPage();
    }

    function updateKeyboardFocusForPage() {
        if (showCondition)
            keyboardFocusRequested();
        else
            keyboardFocusReleased();
    }

    function grabKeyboardFocus() {
        root.focus = true;
        root.forceActiveFocus();
        if (currentPage === 1 && timerPage.grabKeyboardFocus)
            timerPage.grabKeyboardFocus();
    }

    function openTimerPage() {
        showPage(1);
    }

    anchors.fill: parent
    focus: showCondition
    opacity: showCondition ? 1 : 0

    Keys.onEscapePressed: event => {
        root.closeRequested();
        event.accepted = true;
    }

    onShowConditionChanged: {
        if (!showCondition) {
            pendingPage = -1;
            pageSettleAnimation.stop();
            currentPage = 0;
            pageProgress = 0;
        }
        updateKeyboardFocusForPage();
    }

    Behavior on opacity {
        enabled: !root.reducedMotion
        NumberAnimation {
            duration: showCondition ? Motion.enter : Motion.exit
            easing.type: Easing.InOutQuad
        }
    }

    SequentialAnimation {
        id: pageSettleAnimation

        property real startProgress: 0
        property real endProgress: 0

        NumberAnimation {
            target: root
            property: "pageProgress"
            from: pageSettleAnimation.startProgress
            to: pageSettleAnimation.endProgress
            duration: root.reducedMotion ? 0 : Motion.morph
                * Math.abs(pageSettleAnimation.endProgress - pageSettleAnimation.startProgress)
            easing.type: Easing.OutCubic
        }

        ScriptAction {
            script: root.finishPageSettle()
        }
    }

    Timer {
        interval: 64
        repeat: true
        running: showCondition && isPlaying && currentPage === 0
            && !root.reducedMotion
        onTriggered: {
            visualizerPhase += 0.18;
            if (visualizerPhase > Math.PI * 2) visualizerPhase -= Math.PI * 2;
        }
    }

    Item {
        id: viewport

        anchors.fill: parent
        clip: true

        MouseArea {
            id: pageSwipeArea

            anchors.fill: parent
            z: 0
            acceptedButtons: Qt.LeftButton
            preventStealing: false

            property real startX: 0
            property int startPage: 0
            property real startProgress: 0
            property bool moved: false

            onPressed: (mouse) => {
                root.pendingPage = -1;
                pageSettleAnimation.stop();
                startX = mouse.x;
                startPage = root.currentPage;
                startProgress = root.clampedPageProgress;
                moved = false;
                pageStrip.interactive = true;
                root.pageProgress = startProgress;
                mouse.accepted = true;
            }

            onPositionChanged: (mouse) => {
                if (!pressed || viewport.width <= 0)
                    return;

                const deltaX = mouse.x - startX;
                root.pageProgress = Math.max(0, Math.min(1, startProgress + deltaX / root.pageSlideDistance));
                moved = moved || Math.abs(deltaX) > 8;
            }

            onReleased: {
                if (!moved || viewport.width <= 0) {
                    root.settlePage(startPage);
                    return;
                }

                const progress = root.clampedPageProgress;
                let targetPage = startPage;

                if (startPage === 0 && progress > 0.22)
                    targetPage = 1;
                else if (startPage === 1 && progress < 0.78)
                    targetPage = 0;

                root.settlePage(targetPage);
            }

            onCanceled: root.settlePage(startPage)
            onClicked: if (!moved) root.backgroundClicked()
        }

        Item {
            id: pageStrip

            z: 1
            property bool interactive: false

            width: viewport.width
            height: viewport.height
            x: 0

            onWidthChanged: {
                if (!interactive && !pageSettleAnimation.running)
                    root.pageProgress = root.currentPage;
            }

            Item {
                id: musicPage
                HoverHandler { id: musicHover }

                width: viewport.width
                height: viewport.height
                x: root.clampedPageProgress * root.pageSlideDistance
                opacity: 1 - root.clampedPageProgress
                enabled: opacity > 0.001

                // Use the loaded cover itself as a small wash of colour. The
                // texture stays local and the transport controls stay opaque.
                ClippingRectangle {
                    anchors.fill: parent
                    radius: 15
                    color: "transparent"
                    visible: opacity > 0
                    opacity: root.showCondition && albumArt.ready
                        && GraphicsInfo.api !== GraphicsInfo.Software ? 0.13 : 0
                    Behavior on opacity { enabled: !root.reducedMotion; NumberAnimation { duration: StyleTokens.durationStandard } }
                    ShaderEffectSource {
                        anchors.fill: parent
                        sourceItem: visible ? albumArt : null
                        textureSize: Qt.size(4, 3)
                        smooth: true
                    }
                }

                Column {
                    anchors.fill: parent
                    anchors.margins: 20
                    spacing: 10

                    Item {
                        width: parent.width
                        height: 60

                        Row {
                            id: trackHeader
                            anchors.left: parent.left
                            anchors.right: trackVisualizer.left
                            anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 16

                            Rectangle {
                                id: coverPanel
                                visible: root.currentArtUrl !== ""
                                opacity: root.transferringCover ? 0 : 1
                                width: 60
                                height: 60
                                radius: 10
                                color: Qt.alpha(StyleTokens.textPrimary, 0.10)
                                antialiasing: true

                                Rectangle {
                                    id: coverMask
                                    anchors.fill: parent
                                    radius: coverPanel.radius
                                    visible: false
                                    layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
                                }
                                CoverSwap {
                                    id: albumArt
                                    layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
                                    layer.effect: OpacityMask { maskSource: coverMask }
                                    anchors.fill: parent
                                    art: root.currentArtUrl
                                    animateChanges: !root.transferringCover && root.currentPage === 0
                                }
                            }

                            Column {
                                opacity: root.headerReveal
                                width: Math.max(0, trackHeader.width - (coverPanel.visible ? coverPanel.width + trackHeader.spacing : 0))
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 4

                                Text {
                                    text: root.currentTrack || (root.activePlayer?.identity || "再生中の曲はありません")
                                    textFormat: Text.PlainText
                                    maximumLineCount: 1
                                    color: StyleTokens.textPrimary
                                    font.pixelSize: userConfig.bodyFontSize
                                    font.family: textFontFamily
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: -0.15
                                    width: parent.width
                                    elide: Text.ElideRight
                                }

                                Text {
                                    text: root.currentArtist
                                    visible: !!text
                                    textFormat: Text.PlainText
                                    maximumLineCount: 1
                                    color: StyleTokens.textSecondary
                                    font.pixelSize: userConfig.bodyFontSize - 2
                                    font.family: textFontFamily
                                    font.weight: Font.Medium
                                    width: parent.width
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        Item {
                            id: trackVisualizer
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 32
                            height: 22

                            Row {
                                anchors.centerIn: parent
                                height: parent.height
                                spacing: 3

                                Repeater {
                                    model: 5

                                    delegate: Rectangle {
                                        width: 3
                                        height: isPlaying
                                            ? 6 + (parent.height - 6) * visualizerLevel(index)
                                            : 6 + (parent.height - 6) * pausedVisualizerLevel(index)
                                        radius: 2
                                        color: isPlaying ? StyleTokens.accent : StyleTokens.textSecondary
                                        anchors.verticalCenter: parent.verticalCenter

                                        Behavior on height {
                                            enabled: !root.reducedMotion
                                            NumberAnimation {
                                                duration: isPlaying ? 120 : 260
                                                easing.type: Easing.InOutQuad
                                            }
                                        }

                                        Behavior on color {
                                            enabled: !root.reducedMotion
                                            ColorAnimation {
                                                duration: isPlaying ? 140 : 280
                                                easing.type: Easing.InOutQuad
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Item {
                        id: timeline
                        width: parent.width
                        height: 16
                        activeFocusOnTab: root.currentPage === 0 && !!root.activePlayer
                        readonly property bool inspecting: musicHover.hovered || activeFocus || playbackControls.activeFocus
                        Accessible.role: Accessible.StaticText
                        Accessible.name: root.timePlayed + " / " + root.timeTotal
                        property real reveal: inspecting ? 1 : 0
                        Behavior on reveal {
                            enabled: !root.reducedMotion
                            NumberAnimation { duration: StyleTokens.durationFast; easing.type: Easing.OutCubic }
                        }

                        RollingNumber {
                            id: timeL
                            anchors.left: parent.left
                            opacity: timeline.reveal
                            text: root.timePlayed
                            animateChanges: timeline.inspecting && !root.reducedMotion
                            color: StyleTokens.textSecondary
                            font.pixelSize: Math.max(12, userConfig.bodyFontSize - 3)
                            font.family: textFontFamily
                            font.weight: Font.Medium
                        }

                        LevelTrack {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: (timeL.width + 12) * timeline.reveal
                            anchors.rightMargin: (timeR.width + 12) * timeline.reveal
                            height: timeline.activeFocus ? 6 : 4
                            value: root.trackProgress
                            interpolate: root.isPlaying
                        }

                        RollingNumber {
                            id: timeR
                            anchors.right: parent.right
                            opacity: timeline.reveal
                            text: root.timeTotal
                            animateChanges: timeline.inspecting && !root.reducedMotion
                            color: StyleTokens.textSecondary
                            font.pixelSize: Math.max(12, userConfig.bodyFontSize - 3)
                            font.family: textFontFamily
                            font.weight: Font.Medium
                        }
                    }

                    FocusScope {
                        id: playbackControls
                        width: parent.width
                        height: 36

                        Row {
                            anchors.centerIn: parent
                            spacing: 18

                            PlayerControlButton {
                                kind: "previous"
                                enabled: !!root.activePlayer
                                onButtonPressed: root.controlPressed()
                                onClicked: { albumArt.previous(); root.previousRequested() }
                            }
                            PlayerControlButton {
                                kind: root.isPlaying ? "pause" : "play"
                                enabled: !!root.activePlayer?.canControl
                                onButtonPressed: root.controlPressed()
                                onClicked: root.togglePlayback()
                            }
                            PlayerControlButton {
                                kind: "next"
                                enabled: !!root.activePlayer
                                onButtonPressed: root.controlPressed()
                                onClicked: if (root.activePlayer) { albumArt.next(); root.activePlayer.next() }
                            }
                        }

                        AbstractButton {
                            id: favorite
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 38; height: 38
                            visible: root.spotifyPlayer
                            enabled: root.favoriteAvailable && !root.favoriteBusy
                            opacity: enabled ? 1 : 0.45
                            hoverEnabled: true
                            Accessible.name: root.favoriteLiked ? "お気に入りから削除" : "お気に入りに追加"
                            ToolTip.visible: hovered || visualFocus
                            ToolTip.delay: visualFocus ? 0 : 350
                            ToolTip.text: Accessible.name
                            onPressed: root.controlPressed()
                            onClicked: root.spotifyFavorites.setFavorite(root.spotifyTrackUri, !root.favoriteLiked)
                            Keys.onReturnPressed: click()
                            Keys.onEnterPressed: click()
                            background: Rectangle {
                                radius: height / 2
                                color: Qt.alpha(StyleTokens.textPrimary, favorite.hovered || favorite.down ? 0.18 : 0.10)
                                border.color: StyleTokens.accent
                                border.width: favorite.visualFocus ? 2 : 0
                            }
                            FavoriteHeart {
                                anchors.centerIn: parent
                                width: 24; height: 24
                                active: root.favoriteLiked
                                animateChanges: root.favoriteAvailable && !root.reducedMotion
                                stateKey: root.spotifyTrackUri
                            }
                        }
                    }
                }
            }

            TimerPage {
                id: timerPage

                x: -(1 - root.clampedPageProgress) * root.pageSlideDistance
                width: viewport.width
                height: viewport.height
                opacity: root.clampedPageProgress
                enabled: opacity > 0.001
                textFontFamily: root.textFontFamily
                timerSelectedHours: root.timerSelectedHours
                timerSelectedMinutes: root.timerSelectedMinutes
                timerTotalSeconds: root.timerTotalSeconds
                timerRemainingSeconds: root.timerRemainingSeconds
                timerRunning: root.timerRunning
                timerActive: root.timerActive
                onControlPressed: root.controlPressed()
                onKeyboardFocusRequested: root.keyboardFocusRequested()
                onTimerToggleRequested: function(hours, minutes) {
                    root.timerToggleRequested(hours, minutes);
                }
                onTimerResetRequested: root.timerResetRequested()
                onTimerDurationRequested: function(hours, minutes) {
                    root.timerDurationRequested(hours, minutes);
                }
            }
        }
    }

    component TimerPage: Item {
        id: timerRoot

        signal controlPressed()
        signal keyboardFocusRequested()
        signal timerToggleRequested(int hours, int minutes)
        signal timerResetRequested()
        signal timerDurationRequested(int hours, int minutes)

        readonly property var userConfig: UserConfig

        property string textFontFamily: userConfig.textFontFamily
        property int timerSelectedHours: 0
        property int timerSelectedMinutes: 5
        property int timerTotalSeconds: 300
        property int timerRemainingSeconds: 0
        property bool timerRunning: false
        property bool timerActive: false
        readonly property alias ring: progressRing
        property string focusTarget: "hour"

        readonly property int displaySeconds: timerActive ? timerRemainingSeconds : 0
        readonly property real targetProgress: timerActive && timerTotalSeconds > 0 ? timerRemainingSeconds / timerTotalSeconds : 0
        readonly property bool canStart: inputTotalSeconds() > 0 && (!timerActive || timerRemainingSeconds > 0)
        readonly property string timeText: {
            const hours = Math.floor(displaySeconds / 3600);
            const minutes = Math.floor((displaySeconds % 3600) / 60);
            const seconds = displaySeconds % 60;
            const minuteText = minutes < 10 ? "0" + minutes : "" + minutes;
            const secondText = seconds < 10 ? "0" + seconds : "" + seconds;

            if (hours > 0)
                return hours + ":" + minuteText + ":" + secondText;
            return minuteText + ":" + secondText;
        }

        function clampInt(value, minValue, maxValue) {
            const parsed = parseInt(value, 10);
            if (isNaN(parsed)) return minValue;
            return Math.max(minValue, Math.min(maxValue, parsed));
        }

        function inputHours() {
            return clampInt(hourInput.text, 0, 23);
        }

        function inputMinutes() {
            return clampInt(minuteInput.text, 0, 59);
        }

        function inputTotalSeconds() {
            return inputHours() * 3600 + inputMinutes() * 60;
        }

        function syncDurationFromInputs() {
            timerDurationRequested(inputHours(), inputMinutes());
        }

        function normalizeInputs() {
            hourInput.text = "" + timerSelectedHours;
            minuteInput.text = timerSelectedMinutes < 10 ? "0" + timerSelectedMinutes : "" + timerSelectedMinutes;
        }

        function resetTimer() {
            timerResetRequested();
        }

        function toggleTimer() {
            timerToggleRequested(inputHours(), inputMinutes());
        }

        function grabKeyboardFocus() {
            if (focusTarget === "minute")
                minuteInput.grabKeyboardFocus();
            else
                hourInput.grabKeyboardFocus();
        }

        onTimerSelectedHoursChanged: normalizeInputs()
        onTimerSelectedMinutesChanged: normalizeInputs()
        Component.onCompleted: normalizeInputs()

        Row {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: 18

            Item {
                width: 116
                height: parent.height

                TimerArc {
                    id: progressRing
                    anchors.centerIn: parent
                    width: 104
                    height: 104
                    fraction: timerRoot.targetProgress
                    running: timerRoot.timerRunning
                    active: timerRoot.timerActive
                }

                RollingNumber {
                    anchors.centerIn: progressRing
                    text: timerRoot.timeText
                    color: StyleTokens.textPrimary
                    animateChanges: Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
                    font.pixelSize: timerRoot.displaySeconds >= 3600 ? timerRoot.userConfig.bodyFontSize + 2 : timerRoot.userConfig.bodyFontSize + 8
                    font.family: timerRoot.textFontFamily
                    font.weight: Font.DemiBold
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }

            Column {
                width: parent.width - 173
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10

                Row {
                    width: parent.width
                    height: 42
                    spacing: 8

                    TimerInput {
                        id: hourInput

                        width: (parent.width - 8) / 2
                        height: parent.height
                        label: "時間"
                        text: "0"
                        textFontFamily: timerRoot.textFontFamily
                        onKeyboardFocusRequested: {
                            timerRoot.focusTarget = "hour";
                            timerRoot.keyboardFocusRequested();
                        }
                        onEditingFinished: {
                            timerRoot.syncDurationFromInputs();
                            timerRoot.normalizeInputs();
                        }
                    }

                    TimerInput {
                        id: minuteInput

                        width: (parent.width - 8) / 2
                        height: parent.height
                        label: "分"
                        text: "05"
                        textFontFamily: timerRoot.textFontFamily
                        onKeyboardFocusRequested: {
                            timerRoot.focusTarget = "minute";
                            timerRoot.keyboardFocusRequested();
                        }
                        onEditingFinished: {
                            timerRoot.syncDurationFromInputs();
                            timerRoot.normalizeInputs();
                        }
                    }
                }

                Row {
                    width: parent.width
                    height: 34
                    spacing: 8

                    TimerButton {
                        width: (parent.width - 8) / 2
                        height: parent.height
                        label: timerRoot.timerRunning ? "停止" : (timerRoot.timerActive && timerRoot.timerRemainingSeconds < timerRoot.timerTotalSeconds && timerRoot.timerRemainingSeconds > 0 ? "再開" : "開始")
                        enabled: timerRoot.timerRunning || timerRoot.canStart
                        accent: timerRoot.timerRunning
                        textFontFamily: timerRoot.textFontFamily
                        onClicked: timerRoot.toggleTimer()
                        onPressed: timerRoot.controlPressed()
                    }

                    TimerButton {
                        width: (parent.width - 8) / 2
                        height: parent.height
                        label: "リセット"
                        textFontFamily: timerRoot.textFontFamily
                        onClicked: timerRoot.resetTimer()
                        onPressed: timerRoot.controlPressed()
                    }
                }
            }
        }
    }

    component TimerInput: Item {
        id: inputRoot

        signal editingFinished()
        signal keyboardFocusRequested()

        property alias text: input.text
        property string label: ""
        property string textFontFamily: ""
        property int focusAttempts: 0

        function grabKeyboardFocus() {
            inputRoot.keyboardFocusRequested();
            focusAttempts = 4;
            input.forceActiveFocus();
            input.selectAll();
            focusRetryTimer.restart();
        }

        Timer {
            id: focusRetryTimer

            interval: 16
            repeat: true
            onTriggered: {
                input.forceActiveFocus();
                input.selectAll();
                inputRoot.focusAttempts -= 1;
                if (inputRoot.focusAttempts <= 0)
                    stop();
            }
        }

        Item {
            anchors.fill: parent

            Rectangle {
                anchors.fill: parent
                radius: 10
                color: Qt.alpha(StyleTokens.textPrimary, input.activeFocus || inputMouseArea.containsMouse ? 0.18 : 0.10)
            }

            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: 9
                color: StyleTokens.transparent
                border.width: 1
                border.color: input.activeFocus ? StyleTokens.accent : StyleTokens.inputBorder
            }

            MouseArea {
                id: inputMouseArea

                anchors.fill: parent
                z: 2
                acceptedButtons: Qt.LeftButton
                hoverEnabled: true
                preventStealing: true
                onPressed: (mouse) => {
                    inputRoot.grabKeyboardFocus();
                    mouse.accepted = true;
                }
                onClicked: (mouse) => {
                    mouse.accepted = true;
                }
            }

            Row {
                z: 1
                anchors.centerIn: parent
                spacing: 4

                TextInput {
                    id: input

                    width: 42
                    Accessible.name: inputRoot.label
                    property bool sanitizing: false
                    color: StyleTokens.textPrimary
                    selectionColor: StyleTokens.accent
                    selectedTextColor: StyleTokens.onAccent
                    font.pixelSize: UserConfig.bodyFontSize + 2
                    font.family: inputRoot.textFontFamily
                    font.weight: Font.DemiBold
                    horizontalAlignment: TextInput.AlignRight
                    validator: IntValidator {
                        bottom: 0
                        top: 99
                    }
                    inputMethodHints: Qt.ImhDigitsOnly
                    cursorVisible: activeFocus
                    onActiveFocusChanged: if (activeFocus) inputRoot.keyboardFocusRequested()
                    onTextChanged: {
                        if (sanitizing)
                            return;

                        const digits = text.replace(/[^0-9]/g, "").slice(0, 2);
                        if (digits !== text) {
                            sanitizing = true;
                            text = digits;
                            sanitizing = false;
                        }
                    }
                    onEditingFinished: inputRoot.editingFinished()
                    Keys.onReturnPressed: inputRoot.editingFinished()
                    Keys.onEnterPressed: inputRoot.editingFinished()
                }

                Text {
                    text: inputRoot.label
                    color: StyleTokens.textSecondary
                    font.pixelSize: UserConfig.bodyFontSize - 3
                    font.family: inputRoot.textFontFamily
                    font.weight: Font.Medium
                }
            }
        }
    }

    component TimerButton: AbstractButton {
        id: buttonRoot
        property string label: ""
        property bool accent: false
        property string textFontFamily: ""
        opacity: enabled ? 1.0 : 0.45
        hoverEnabled: true
        Accessible.name: label
        Keys.onReturnPressed: click()
        Keys.onEnterPressed: click()
        scale: down ? 0.96 : 1.0
        Behavior on scale {
            enabled: Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
            NumberAnimation { duration: Motion.press; easing.type: Easing.OutCubic }
        }
        background: Rectangle {
            radius: 10
            color: buttonRoot.accent
                ? buttonRoot.down ? StyleTokens.accentPressed : buttonRoot.hovered ? StyleTokens.accentSoft : StyleTokens.accent
                : Qt.alpha(StyleTokens.textPrimary, buttonRoot.hovered || buttonRoot.down ? 0.18 : 0.10)
            Behavior on color {
                enabled: Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
                ColorAnimation { duration: Motion.hover }
            }
            border.width: buttonRoot.visualFocus ? 2 : 0
            border.color: buttonRoot.accent ? StyleTokens.textPrimary : StyleTokens.accent
        }
        contentItem: Text {
            text: buttonRoot.label
            color: buttonRoot.accent ? StyleTokens.onAccent : StyleTokens.textPrimary
            font.pixelSize: UserConfig.bodyFontSize - 2
            font.family: buttonRoot.textFontFamily
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
}
