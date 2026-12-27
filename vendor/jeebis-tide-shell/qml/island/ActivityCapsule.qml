import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import IslandBackend
import "AgentIdentity.js" as Agent
import "ActivityLayout.js" as LayoutPolicy
import "../common"

Item {
    id: view
    required property var hub
    required property var player
    required property string track
    required property string artist
    required property string art
    required property bool timerActive
    required property int timerSeconds
    property int timerTotalSeconds: 0
    property bool timerRunning: false
    readonly property alias coverItem: cover
    property bool transferringCover: false
    signal openPlayer()
    signal openTimer()
    signal editingRequested()
    property var presented: current
    property bool locked: false
    readonly property var cachedTerminals: locked ? [] : (hub?.authCache || [])
    readonly property bool showingAuth: !locked && presented?.kind === "auth"
    readonly property bool showCache: cachedTerminals.length > 0 && presented?.kind !== "auth"
    property string selected: ""
    property string activatedSourceId: ""
    property bool listing: false
    property double songChanged: 0
    property string lastSong: ""
    readonly property bool playing: !!player && player.isPlaying && !!track
    readonly property string song: playing ? String(player.dbusName) + "|" + artist + "|" + track : ""
    onSongChanged: {
        if (song && lastSong && song !== lastSong && !UserConfig.disableAutoExpandOnTrackChange)
            songChanged = Date.now()
        else if (!song) songChanged = 0
        lastSong = song
    }
    function duration(ms) {
        const s = Math.max(0, Math.floor(ms / 1000))
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0")
    }
    property double lastDeadline: 0
    readonly property double displayClock: Math.max(hub ? hub.clock : 0, lastDeadline)
    readonly property double nextDeadline: {
        const deadlines = (hub ? hub.items : []).filter(row => row.kind === "working")
            .map(row => row.phaseChangedAt + UserConfig.durations.workingForegroundDurationMs)
        if (songChanged) deadlines.push(songChanged + UserConfig.durations.trackChangeDurationMs)
        return Math.min(...deadlines.filter(time => time > displayClock))
    }
    onNextDeadlineChanged: {
        if (Number.isFinite(nextDeadline)) {
            deadlineTimer.interval = Math.max(1, nextDeadline - Date.now())
            deadlineTimer.restart()
        } else {
            deadlineTimer.stop()
        }
    }
    Timer { id: deadlineTimer; onTriggered: view.lastDeadline = Math.max(view.nextDeadline, Date.now()) }
    function isBackgroundWork(row, clock) {
        if (row.chip || row.mode === "quiet") return true
        return row.kind === "working" && clock - row.phaseChangedAt >= UserConfig.durations.workingForegroundDurationMs
    }
    readonly property var rows: {
        if (!hub) return []
        const live = hub.items.filter(r => {
            if (r.category === "privacy") return true
            if (hub.privateMode || r.mode === "silent" || r.mode === "off") return false
            if (r.token || r.kind === "needs") return true
            if (hub.quiet && r.mode !== "priority") return false
            return r.persistent || r.chip || !["notification", "done"].includes(r.kind) || r.updated >= hub.lastUnsilenced
        })
        if (!locked && hub.auth) live.push(...hub.auth)
        const music = {id:"media", kind:"music", title:track, body:artist, source:{app:player ? player.identity : ""}, updated:songChanged}
        const changed = playing && songChanged && displayClock - songChanged < UserConfig.durations.trackChangeDurationMs
        if (changed && !hub.quiet) live.push(music)
        if (hub.recordPhase) {
            const labels = {starting:"録画を準備中", recording:"録画中", saving:"録画を保存中", saved:"録画を保存しました", error:"録画エラー"}
            live.push({id:"record", kind:"record", title:labels[hub.recordPhase], phase:hub.recordPhase,
                started:hub.recordingStarted, source:{app:"Tide Island"}})
        }
        if (timerActive) live.push({id:"timer", kind:"timer", title:timerRunning ? "タイマー" : "一時停止中",
            running:timerRunning, fraction:timerTotalSeconds > 0 ? timerSeconds / timerTotalSeconds : 0,
            source:{app:"Tide Island"}})
        if (playing && !live.includes(music)) live.push(music)
        const ranks = {auth:-1, needs:0, notification:1, done:1, progress:2, working:1, record:3, timer:3, music:changed && !hub.quiet ? 1 : 9}
        const clock = displayClock
        function rank(row) {
            if (row.kind === "record" && row.phase !== "recording") return 1
            if (row.kind === "auth" && ["waiting", "reading"].includes(row.phase)) return -2
            if (view.isBackgroundWork(row, clock)) return 10
            if (row.mode === "priority" || row.urgency === 2 || row.category === "call") return 0.5
            return ranks[row.kind]
        }
        function since(row) { return (row.kind === "working" ? row.phaseChangedAt : row.updated) || 0 }
        return live.sort((a,b) => rank(a) - rank(b) || since(b) - since(a))
    }
    readonly property var current: {
        if (selected) {
            const item = rows.find(r => r.id === selected) || (hub ? hub.history.find(r => r.id === selected) : null)
            if (item) return item
        }
        const front = rows.find(row => !isBackgroundWork(row, displayClock)) || null
        return LayoutPolicy.foreground(rows, front, Agent.provider)
    }
    readonly property bool detailed: listing || (!!selected && !!current && current.id === selected)
    readonly property var secondary: rows.filter(r => !current || r.id !== current.id)
    readonly property var chip: LayoutPolicy.lead(secondary, Agent.provider)
    readonly property bool wanted: !!current || listing || !!(hub && hub.errorText)
    readonly property int detailHeight: listing ? Math.min(310, 60 + rows.length * 42)
        : Math.min(330, Math.max(110, form.implicitHeight + 28))
    onRowsChanged: if (selected && !rows.some(r => r.id === selected) && !hub.history.some(r => r.id === selected)) closeDetails()
    function closeDetails() {
        activatedSourceId = ""
        selected = ""
        listing = false
    }
    function expand(row, activateSource = false) {
        if (!row) return
        activatedSourceId = activateSource && row.kind !== "timer" && row.kind !== "record" ? row.id : ""
        listing = false
        if (row.id === "media") {
            selected = ""
            openPlayer()
        } else if (row.id === "timer") {
            selected = ""
            openTimer()
        } else {
            selected = row.id
        }
    }
    function opensDetailsOnly(row) {
        return ["auth", "timer", "record"].includes(row?.kind)
            || (row?.kind === "notification" && (row.actions?.length > 0 || row.id?.startsWith("device:")))
    }
    function activate(row) {
        if (!row || listing) return
        if (opensDetailsOnly(row)) {
            expand(row)
            return
        }
        // Only a broker question with a reply token can be answered in Tide.
        if (row.kind === "needs" && !row.token) {
            closeDetails()
            hub.send({op:"open", id:row.id})
            return
        }
        expand(row, true)
        if (row.kind === "music") {
            activatePlayerSource()
        } else {
            hub.send({op:"open", id:row.id})
        }
    }
    function activatePlayerSource() {
        if (!player) return
        activatedSourceId = "media"
        if (player.canRaise) player.raise()
        else hub.send({op:"media", app:player.identity, desktop:player.desktopEntry})
    }
    function glyph(kind) {
        return ({needs:"?", done:"✓", progress:"↓", working:"✦", music:"♫", notification:"●", record:"●", timer:"◷"})[kind] || "·"
    }
    // Measure the very same row that is drawn. Only the title may elide.
    readonly property int compactInset: expandButton.visible ? 10 : 14
    readonly property real compactWidth: Math.min(246 + (showCache ? 24 : 0),
        Math.ceil(compactRow.implicitWidth) + 2 * compactInset)
    function activityTitle(row, compact = false) {
        if (!row) return ""
        const name = row.source?.app || ""
        if (row.kind === "auth") {
            if (row.channel) return compact ? row.title : [name, row.action, row.title].join(" · ")
            if (compact) return row.phase === "waiting" ? row.action : row.title
            return [name, "sudo", row.action, row.title, row.tty].join(" · ")
        }
        const known = Agent.provider(row)
        const title = known ? Agent.compactTitle(row)
            : row.title === "Needs you" && row.body ? row.body : (row.title || name)
        if (compact && known) return title
        if (!["working", "needs", "progress", "done"].includes(row.kind) || !name
                || title.toLowerCase().startsWith(name.toLowerCase())) return title
        if (compact && ((row.kind === "needs" && title === "Needs you")
                || (row.kind === "working" && title === "Working"))) return name
        return name + " · " + title
    }
    function activityDescription(row) {
        return [activityTitle(row), row?.value != null ? suffix(row) : ""].filter(Boolean).join(" · ")
    }
    function suffix(row) {
        if (!row) return ""
        if (row.calendarStart) {
            const mins = Math.ceil((row.calendarStart - hub.clock) / 60000)
            return mins > 0 ? "あと" + mins + "分" : "開催中"
        }
        if (row.kind === "needs") return "確認待ち"
        if (row.kind === "progress" && row.value != null) return Math.round(row.value) + "%"
        if (row.kind === "working" && row.value != null)
            return Math.round(row.value) + "% · " + duration(hub.clock - row.started)
        if (row.kind === "working" || (row.kind === "record" && row.phase === "recording"))
            return duration(hub.clock - row.started)
        if (row.kind === "timer") return duration(timerSeconds * 1000)
        return ""
    }
    readonly property bool signalVisible: !!presented && ["working", "needs", "progress", "done", "record"].includes(presented.kind)
        && !hub?.errorText
    readonly property string agent: showingAuth ? Agent.iconFor(presented?.source?.app)
        : signalVisible ? Agent.provider(presented) : ""
    readonly property bool inspecting: capsuleHover.hovered || compactAction.visualFocus || expandButton.visualFocus
    HoverHandler { id: capsuleHover }
    clip: true
    AbstractButton {
        id: compactAction
        anchors.fill: parent
        visible: !view.detailed
        enabled: !!view.presented
        Accessible.name: view.activityTitle(view.presented) + " " + view.suffix(view.presented)
        hoverEnabled: true
        IslandHint {
            requested: (view.showingAuth || !!view.agent) && (compactAction.hovered || compactAction.visualFocus)
            immediate: compactAction.visualFocus
            text: view.presented?.kind === "auth" && !view.locked
                ? view.presented.channel ? view.activityTitle(view.presented) : view.presented.title + " · " + view.presented.tty : view.presented?.source?.app || ""
            y: compactAction.height + 5
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            color: "transparent"; radius: height / 2
            border.width: compactAction.visualFocus ? 2 : 0
            border.color: StyleTokens.accent
        }
        onClicked: view.activate(view.presented)
    }
    RowLayout {
        id: compactRow
        anchors.fill: parent
        anchors.leftMargin: view.compactInset
        anchors.rightMargin: view.compactInset
        spacing: 7
        visible: !view.detailed
        Image {
            id: cover
            opacity: view.transferringCover ? 0 : 1
            retainWhileLoading: true
            source: view.presented?.kind === "music" ? view.art : ""
            visible: status === Image.Ready
            Layout.preferredHeight: 23; Layout.preferredWidth: 23
            sourceSize: Qt.size(48, 48)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }
        ActivitySignal {
            row: view.presented
            visible: view.signalVisible
        }
        AuthBadge { visible: view.showCache; terminals: view.cachedTerminals }
        AuthGlyph {
            visible: view.showingAuth
            phase: view.showingAuth ? view.presented?.phase || "" : ""
            identity: view.presented?.id || ""
            cacheConfirmed: view.showingAuth && view.cachedTerminals.includes(view.presented?.tty)
            compactDock: true
        }
        AgentIcon { agent: view.agent }
        NotificationMark {
            row: view.presented
            visible: view.presented?.kind === "notification" && !view.hub?.errorText
        }
        TimerArc {
            id: timerArc
            visible: view.presented?.kind === "timer" && !view.hub?.errorText
            Layout.preferredWidth: 21; Layout.preferredHeight: 21
            active: visible
            lineWidth: 2
            running: !!view.presented?.running
            fraction: view.presented?.fraction ?? 0
        }
        Text {
            visible: view.presented?.kind !== "notification" && !view.showingAuth && !view.signalVisible && !cover.visible && !timerArc.visible
            text: view.presented && !view.hub?.errorText ? view.glyph(view.presented.kind) : "!"
            color: view.hub?.errorText ? StyleTokens.error : StyleTokens.accent
            font.bold: true
        }
        Text {
            id: titleLabel
            visible: !!text && !suffixLabel.replacesTitle
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: !view.showingAuth && view.hub?.errorText || view.activityTitle(view.presented, true)
            textFormat: Text.PlainText; elide: Text.ElideRight
            font.family: UserConfig.textFontFamily; font.pixelSize: 13; font.weight: Font.Medium
            color: StyleTokens.textPrimary
        }
        RollingNumber {
            id: suffixLabel
            // A shorter elapsed time must not pull the hover target out from under the pointer.
            readonly property bool replacesTitle: visible && Agent.brief(view.presented)
            Layout.preferredWidth: replacesTitle ? Math.max(implicitWidth, titleLabel.implicitWidth) : implicitWidth
            horizontalAlignment: Text.AlignHCenter
            text: view.presented?.kind === "needs" && (view.presented.body
                || (view.agent && view.presented.title === "Needs you")) ? "" : view.suffix(view.presented)
            visible: !!text && !view.hub?.errorText && (view.inspecting
                || !["working", "progress"].includes(view.presented?.kind))
            animateChanges: visible && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
            color: view.presented?.kind === "needs" ? StyleTokens.warning : StyleTokens.accent
            font.family: UserConfig.textFontFamily; font.pixelSize: 12; font.weight: Font.DemiBold
        }
        IslandButton {
            id: expandButton
            visible: !!view.presented && !view.opensDetailsOnly(view.presented)
            text: "⌄"; description: "詳細を開く"
            implicitWidth: 26; implicitHeight: 23
            onClicked: view.expand(view.presented)
        }
    }
    ScrollView {
        id: scroll
        visible: view.detailed
        anchors.fill: parent; anchors.margins: 14
        contentWidth: availableWidth
        clip: true
        ColumnLayout {
            id: form
            width: scroll.availableWidth
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
                ActivitySignal {
                    visible: !view.listing && ["working", "needs", "progress", "done", "record"].includes(view.current?.kind)
                    row: view.current
                }
                AuthGlyph {
                    visible: !view.listing && view.current?.kind === "auth"
                    phase: visible ? view.current?.phase || "" : ""
                    identity: view.current?.id || ""
                    cacheConfirmed: view.cachedTerminals.includes(view.current?.tty)
                }
                AgentIcon { agent: view.listing ? "" : view.current?.kind === "auth"
                    ? Agent.iconFor(view.current.source.app) : Agent.provider(view.current) }
                Text {
                    Layout.fillWidth: true
                    text: view.listing ? "アクティビティ" : view.current ? view.current.source.app + (view.suffix(view.current) ? "  ·  " + view.suffix(view.current) : "") : ""
                    color: StyleTokens.textSecondary; elide: Text.ElideRight; textFormat: Text.PlainText
                    TapHandler { onTapped: view.activate(view.current) }
                }
                IslandButton { text: "×"; description: "閉じる"; onClicked: view.closeDetails() }
            }
            Repeater {
                model: view.listing ? view.rows : []
                IslandButton {
                    required property var modelData
                    Layout.fillWidth: true
                    activity: modelData
                    text: modelData.kind === "auth" ? modelData.title + " · " + (modelData.tty || modelData.action) : agent ? Agent.compactTitle(modelData) : hasSignal ? view.activityTitle(modelData)
                        : view.glyph(modelData.kind) + "   " + view.activityTitle(modelData)
                    description: view.activityDescription(modelData)
                    onClicked: view.expand(modelData)
                }
            }
            ColumnLayout {
                visible: !view.listing && !!view.current
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: !view.current ? "" : Agent.provider(view.current) ? Agent.compactTitle(view.current)
                        : (view.current.title === "Needs you" && view.current.body || view.current.title)
                    textFormat: Text.PlainText; color: StyleTokens.textPrimary
                    font.bold: true; font.pixelSize: 16; font.family: UserConfig.textFontFamily
                    TapHandler { onTapped: view.activate(view.current) }
                }
                Text {
                    Layout.fillWidth: true; visible: !!text; wrapMode: Text.Wrap
                    text: view.current?.kind === "auth"
                        ? view.current.channel
                            ? view.current.action + "\n" + (view.current.channel === "phone"
                                ? "スマホで承認した操作1件だけが対象です。"
                                : "今回の操作にのみ有効です。")
                            : view.current.action + (view.current.revision ? " · " + view.current.revision : "")
                            + "\nsudo · /dev/" + view.current.tty
                            + (["waiting", "reading"].includes(view.current.phase)
                                ? view.current.popup ? "\n認証画面で対象の端末を確認してください。"
                                    : "\n端末で操作内容を確認して認証してください。" : "")
                            + "\n認証の範囲はこの端末の sudo です。"
                        : view.current && view.current.title !== "Needs you" ? view.current.body || "" : ""
                    textFormat: Text.PlainText; color: StyleTokens.textSecondary
                    TapHandler { onTapped: view.activate(view.current) }
                }
                ProgressBar {
                    id: detailProgress
                    Layout.fillWidth: true; visible: !!view.current && ["progress", "working"].includes(view.current.kind)
                        && view.current.value != null
                    value: view.current ? (view.current.value || 0) / 100 : 0
                    Accessible.name: view.current?.title || ""
                    background: null
                    contentItem: LevelTrack { value: detailProgress.position }
                }
                Flow {
                    Layout.fillWidth: true; spacing: 5
                    visible: actionButtons.count > 0
                    Repeater {
                        id: actionButtons
                        model: view.current ? (view.current.actions || []).filter(a => a[0] !== "inline-reply") : []
                        IslandButton {
                            required property var modelData
                            text: modelData[1] || "開く"
                            onClicked: view.hub.send({op:"action", id:view.current.id, value:modelData[0]})
                        }
                    }
                }
                NotificationReply {
                    Layout.fillWidth: true
                    row: view.detailed && !view.listing ? view.current : null
                    hub: view.hub
                    onEditingRequested: view.editingRequested()
                }
                QuestionReply {
                    Layout.fillWidth: true
                    request: view.detailed && !view.listing ? view.current : null
                    hub: view.hub
                    visible: !!token
                    onEditingRequested: view.editingRequested()
                }
                IslandButton {
                    visible: view.current?.kind === "record" && view.current.phase === "recording"
                    text: "録画を停止"
                    onClicked: if (view.hub?.recordPhase === "recording") view.hub.toggleRecording()
                }
                Text {
                    visible: !!text; Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: view.hub ? view.hub.errorText : ""; textFormat: Text.PlainText; color: StyleTokens.textSecondary
                }
            }
        }
    }
}
