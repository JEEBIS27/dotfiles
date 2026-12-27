pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import IslandBackend
import "../common/Motion.js" as Motion
import "ActivityOrder.js" as Order

FocusScope {
    id: center
    required property var hub
    // Only the outer capsule animates. Measure the header, optional controls
    // and rows at their natural heights, never from the moving viewport.
    readonly property real heightLimit: Math.max(210, Math.min(448, Screen.height - 80))
    readonly property real contentHeight: Math.min(heightLimit, Math.ceil(privateMode
        ? privacyNotice.implicitHeight + 64 : layout.implicitHeight + 2 * layout.anchors.margins))
    readonly property bool motion: visible && Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    readonly property bool privateMode: !!hub?.privateMode
    property var entries: new Map()
    property string expanded: ""
    property string settings: ""
    property string opened: ""
    property string snooze: ""
    property bool managing: false
    readonly property var rule: hub?.rules?.[settings] || ({mode:"standard", sound:"none"})
    readonly property var history: {
        if (!hub || privateMode) return []
        const rows = new Map()
        const names = new Map()
        for (const r of hub.items || []) {
            if (r.transient || r.token || r.kind === "needs") continue
            if (r.persistent || r.kind === "progress" || r.kind === "working") rows.set(r.id,r)
        }
        for (const r of hub.history) rows.set(r.id,r)
        if (!managing) return Array.from(rows.values())
        for (const r of rows.values()) names.set(r.appKey,r.source.app)
        return [...new Set([...names.keys(),...Object.keys(hub.rules)])].sort().map(k => ({
            id:"app:" + k, appKey:k, source:{app:names.get(k) || k},
            title:modeLabel(hub.rules[k]?.mode), updated:0, kind:"rule"
        }))
    }
    function modeLabel(key) {
        return ({priority:"優先", standard:"標準", quiet:"小さく", silent:"履歴のみ", off:"オフ"})[key] || "標準"
    }
    function setRule(mode,sound) {
        hub.send({op:"preferences", app:settings, mode, sound})
    }
    function configure(k) {
        settings = settings === k ? "" : k
        snooze = ""
    }
    function reset() {
        search.clear()
        settings = ""
        expanded = ""
        opened = ""
        snooze = ""
    }
    onPrivateModeChanged: if (privateMode) { reset(); managing = false }
    function back() {
        if (settings) settings = ""
        else if (snooze) snooze = ""
        else if (search.text) search.clear()
        else if (managing) managing = false
        else if (opened) opened = ""
        else if (expanded) expanded = ""
        else return false
        return true
    }
    Keys.onPressed: event => {
        if (event.matches(StandardKey.Find) && !privateMode) {
            search.forceActiveFocus()
            event.accepted = true
        }
    }
    ListModel { id: order }

    // Reconcile IDs in place so an update cannot steal a reply field's focus.
    function reconcile() {
        const query = search.text.trim().toLocaleLowerCase()
        const groups = new Map()
        for (const r of history) {
            if (query && ![r.source.app,r.title,r.body].join(" ").toLocaleLowerCase().includes(query)) continue
            const group = !query && !r.persistent && !managing && ["notification","done"].includes(r.kind)
                ? JSON.stringify([r.appKey,r.group || r.category]) : r.id
            if (!groups.has(group)) groups.set(group,[])
            groups.get(group).push(r)
        }
        const next = new Map()
        for (const [key, rows] of groups) {
            const count = rows.length
            for (let j = 0; j < count; ++j) {
                if (j && key !== expanded) break
                const row = rows[j]
                const old = entries.get(row.id)
                const size = j === 0 ? count : 1
                next.set(row.id, old && old.updated === row.updated && old.size === size
                    && old.title === row.title && old.mode === row.mode && old.groupKey === key
                    && old.native === row.native && old.actions?.length === row.actions?.length ? old
                    : Object.assign({},row,{size,groupKey:key}))
            }
        }
        // A removed group or card must not consume the next Escape. Searches
        // temporarily flatten the groups, so restore them when the query clears.
        if (!query && expanded && (groups.get(expanded)?.length ?? 0) < 2)
            expanded = ""
        if (opened && !next.has(opened)) opened = ""
        entries = next
        Order.reconcile(order,Array.from(next.keys()))
    }
    onHistoryChanged: Qt.callLater(reconcile)
    onExpandedChanged: Qt.callLater(reconcile)
    onOpenedChanged: if (snooze !== opened) snooze = ""
    Component.onCompleted: reconcile()
    component LabelText: Text {
        font.family: UserConfig.textFontFamily
        font.pixelSize: 12
        color: StyleTokens.textSecondary
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    ColumnLayout {
        id: layout
        anchors.fill: parent
        anchors.margins: 14
        spacing: 9
        visible: !center.privateMode
        RowLayout {
            Layout.fillWidth: true
            spacing: 7
            LabelText {
                text: center.managing ? "通知設定" : "通知"
                font.weight: Font.Bold
                font.pixelSize: 17
                color: StyleTokens.textPrimary
            }
            TextField {
                id: search
                Layout.fillWidth: true
                Layout.minimumWidth: 52
                placeholderText: "検索"
                Accessible.name: "通知を検索"
                font.family: UserConfig.textFontFamily
                font.pixelSize: 13
                color: StyleTokens.textPrimary
                placeholderTextColor: StyleTokens.textSecondary
                leftPadding: 12
                onTextChanged: Qt.callLater(center.reconcile)
                Keys.onDownPressed: list.forceActiveFocus()
                background: Rectangle {
                    color: Qt.alpha(StyleTokens.textPrimary, 0.08)
                    radius: height / 2
                    border.width: search.activeFocus ? 2 : 0
                    border.color: StyleTokens.accent
                }
            }
            IslandButton {
                text: center.managing ? "戻る" : "設定"
                description: center.managing ? "通知一覧に戻る" : "アプリごとの通知設定"
                onClicked: {
                    center.reset()
                    center.managing = !center.managing
                }
            }
            IslandButton {
                visible: !center.managing && center.hub?.history.length > 0
                text: "消去"
                description: "進行中を残して履歴を消去"
                onClicked: center.hub.send({op:"clear"})
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: !!center.settings
            spacing: 5
            RowLayout {
                LabelText {
                    Layout.fillWidth: true
                    text: center.settings
                    color: StyleTokens.textPrimary
                    font.weight: Font.DemiBold
                }
                IslandButton { text: "完了"; onClicked: center.settings = "" }
            }
            Flow {
                Layout.fillWidth: true
                spacing: 4
                Repeater {
                    model: ["priority","standard","quiet","silent","off"]
                    IslandButton {
                        required property string modelData
                        text: center.modeLabel(modelData)
                        marked: center.rule.mode === modelData
                        onClicked: center.setRule(modelData,center.rule.sound)
                    }
                }
            }
            Flow {
                Layout.fillWidth: true
                spacing: 4
                Repeater {
                    model: [["none","無音"],["message","メッセージ"],["bell","ベル"],["complete","完了音"]]
                    IslandButton {
                        required property var modelData
                        text: modelData[1]
                        marked: center.rule.sound === modelData[0]
                        onClicked: center.setRule(center.rule.mode,modelData[0])
                    }
                }
            }
        }
        LabelText {
            visible: !center.managing && (!!center.hub?.snoozes || !!center.hub?.quiet)
            text: [center.hub?.quiet ? "集中モード" : "", center.hub?.snoozes ? "再通知待ち " + center.hub.snoozes : ""].filter(Boolean).join("  ·  ")
        }
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            Layout.preferredHeight: count ? Math.max(1, contentHeight) : emptyRow.implicitHeight + 36
            // Measure one panel ahead so short histories settle before
            // scrolling while long histories still use virtual delegates.
            cacheBuffer: center.heightLimit
            clip: true
            spacing: 5
            focus: true
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationEnabled: true
            model: order
            add: Transition {
                enabled: center.motion
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.exit }
                NumberAnimation { property: "scale"; from: 0.97; to: 1; duration: Motion.toggle; easing.type: Easing.OutCubic }
            }
            remove: Transition {
                enabled: center.motion && !center.privateMode
                NumberAnimation { property: "opacity"; to: 0; duration: Motion.press }
            }
            displaced: Transition {
                enabled: center.motion
                NumberAnimation { property: "y"; duration: Motion.toggle; easing.type: Easing.OutCubic }
            }
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            delegate: ItemDelegate {
                id: card
                required property string activityId
                required property int index
                readonly property var entry: center.entries.get(activityId)
                property var saved: null
                readonly property var dataRow: entry || saved || ({})
                readonly property bool editable: dataRow.kind === "rule"
                readonly property bool removable: !editable && !dataRow.persistent && ["notification","done"].includes(dataRow.kind)
                readonly property bool open: center.opened === activityId
                readonly property bool folded: dataRow.size > 1 && center.expanded !== dataRow.groupKey
                readonly property string name: dataRow.source?.app || ""
                property real offset: swipe.active ? swipe.activeTranslation.x : 0
                transform: Translate { x: card.offset }
                Behavior on offset {
                    enabled: center.motion && !swipe.active
                    NumberAnimation { duration: Motion.toggle; easing.type: Easing.OutCubic }
                }
                enabled: !!entry && !center.privateMode
                onEntryChanged: if (entry) saved = entry
                width: list.width
                padding: 10
                horizontalPadding: 12
                hoverEnabled: true
                focusPolicy: Qt.StrongFocus
                Accessible.name: [name, dataRow.title, dataRow.body,
                    ["working", "progress"].includes(dataRow.kind) && dataRow.value != null
                        ? Math.round(dataRow.value) + "%" : ""].filter(Boolean).join("、")
                onActiveFocusChanged: if (activeFocus) list.currentIndex = index
                function dismiss() { if (removable) center.hub.send({op:"dismiss", id:activityId}) }
                onClicked: {
                    if (editable) center.configure(dataRow.appKey)
                    else if (folded) center.expanded = dataRow.groupKey
                    else center.opened = open ? "" : activityId
                }
                onPressAndHold: center.configure(dataRow.appKey)
                Keys.onReturnPressed: click()
                Keys.onEnterPressed: click()
                Keys.onDeletePressed: dismiss()
                Keys.onMenuPressed: center.configure(dataRow.appKey)
                DragHandler {
                    id: swipe
                    enabled: card.removable
                    target: null
                    yAxis.enabled: false
                    property real distance: 0
                    onActiveTranslationChanged: if (active) distance = activeTranslation.x
                    onActiveChanged: {
                        if (active) distance = 0
                        else if (Math.abs(distance) > card.width * 0.34) card.dismiss()
                    }
                }
                background: Rectangle {
                    radius: StyleTokens.radiusModule
                    color: Qt.alpha(StyleTokens.textPrimary, card.down ? 0.22 : card.hovered ? 0.16 : 0.09)
                    border.width: card.visualFocus ? 2 : 0
                    border.color: StyleTokens.accent
                }
                contentItem: ColumnLayout {
                    spacing: 4
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 7
                        ActivitySignal {
                            visible: ["done","working","progress"].includes(card.dataRow.kind)
                            Layout.preferredWidth: 20; Layout.preferredHeight: 20
                            row: card.dataRow
                            animateCompletion: false
                        }
                        NotificationMark { row: card.dataRow }
                        LabelText {
                            Layout.fillWidth: true
                            text: card.name
                            font.weight: Font.DemiBold
                            color: card.dataRow.mode === "priority" ? StyleTokens.accent : StyleTokens.textSecondary
                        }
                        LabelText {
                            visible: !card.editable && !!card.dataRow.updated
                            text: visible ? Qt.formatTime(new Date(card.dataRow.updated),"HH:mm") : ""
                        }
                        IslandButton {
                            visible: card.dataRow.size > 1
                            text: card.folded ? "+" + (card.dataRow.size - 1) : "閉じる"
                            description: card.folded ? "まとめた通知を展開" : "通知をまとめる"
                            onClicked: center.expanded = card.folded ? card.dataRow.groupKey : ""
                        }
                        IslandButton {
                            visible: card.removable
                            text: "×"
                            description: "この通知を消去"
                            onClicked: card.dismiss()
                        }
                    }
                    LabelText {
                        Layout.fillWidth: true
                        text: card.dataRow.title || ""
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        color: StyleTokens.textPrimary
                        wrapMode: Text.Wrap
                        maximumLineCount: card.open ? 12 : 1
                    }
                    LabelText {
                        Layout.fillWidth: true
                        visible: !!text
                        text: card.dataRow.body || ""
                        wrapMode: Text.Wrap
                        maximumLineCount: card.open ? 36 : 2
                    }
                    Flow {
                        Layout.fillWidth: true
                        visible: card.open && !card.editable
                        spacing: 4
                        IslandButton {
                            visible: !card.dataRow.id?.startsWith("device:") && !card.dataRow.actions?.some(a => a[0] === "default" || a[0] === "open")
                            text: "開く"
                            onClicked: center.hub.send({op:"open",id:card.activityId})
                        }
                        Repeater {
                            model: card.open ? (card.dataRow.actions || []).filter(a => a[0] !== "inline-reply") : []
                            IslandButton {
                                required property var modelData
                                text: modelData[1] || "開く"
                                onClicked: center.hub.send({op:"action",id:card.activityId,value:modelData[0]})
                            }
                        }
                        IslandButton {
                            visible: card.removable && !card.dataRow.calendarEnd
                            text: "あとで"
                            onClicked: center.snooze = center.snooze === card.activityId ? "" : card.activityId
                        }
                        IslandButton { text: "通知設定"; onClicked: center.configure(card.dataRow.appKey) }
                    }
                    Row {
                        visible: card.open && center.snooze === card.activityId
                        spacing: 4
                        Repeater {
                            model: [5,15,60]
                            IslandButton {
                                required property int modelData
                                text: modelData + "分後"
                                onClicked: center.hub.send({op:"snooze",id:card.activityId,minutes:modelData})
                            }
                        }
                    }
                    NotificationReply {
                        Layout.fillWidth: true
                        row: card.open ? card.dataRow : null
                        hub: center.hub
                    }
                }
            }
            Row {
                id: emptyRow
                parent: list
                anchors.centerIn: parent
                spacing: 8
                opacity: !list.count ? 1 : 0
                visible: opacity > 0 && !center.privateMode
                Behavior on opacity {
                    enabled: center.motion && !center.privateMode && !list.count
                    NumberAnimation { duration: Motion.exit; easing.type: Easing.InCubic }
                }
                NotificationMark {
                    anchors.verticalCenter: parent.verticalCenter
                    row: ({category: "notification"})
                }
                LabelText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Math.max(0, list.width - 32))
                    text: search.text ? "一致する通知はありません" : center.managing ? "まだ通知したアプリはありません" : "通知はありません"
                    font.pixelSize: 13
                }
            }
        }
    }
    LabelText {
        id: privacyNotice
        anchors.centerIn: parent
        width: Math.max(0, parent.width - 28)
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        visible: center.privateMode
        text: "共有・録画中は通知を非表示にしています"
    }
}
