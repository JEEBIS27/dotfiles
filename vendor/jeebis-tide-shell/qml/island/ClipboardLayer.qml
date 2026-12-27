import "HorizontalSelection.js" as Navigation
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import IslandBackend
import "../common/Motion.js" as Motion

FocusScope {
    id: root

    signal closeRequested()
    signal copyRequested(string script, string entryId)

    readonly property bool motion: Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion

    component ClipAction: AbstractButton {
        id: action
        property bool destructive: false
        property string hint: ""
        property string glyphPath: destructive
            ? "M2.5 4h13 M6 4V2h6v2 M4 4l.75 11q0 1 1 1h6.5q1 0 1-1L14 4 M7 7v6 M11 7v6"
            : "M6 4V3a1 1 0 0 1 1-1h8a1 1 0 0 1 1 1v8 M3 6h8a1 1 0 0 1 1 1v8a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1z"
        readonly property color tint: destructive ? StyleTokens.error : StyleTokens.accent
        implicitWidth: 30
        implicitHeight: 30
        padding: 0
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        Accessible.name: text
        Accessible.description: hint
        ToolTip.visible: hovered || visualFocus
        ToolTip.text: hint ? text + "  " + hint : text
        ToolTip.delay: 550
        opacity: enabled ? 1 : 0.42
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            color: Qt.alpha(action.destructive && action.hovered ? action.tint : StyleTokens.textPrimary,
                            action.down ? 0.24 : action.hovered ? 0.18 : 0.10)
            radius: width / 2
            border.width: action.visualFocus ? 2 : 0
            border.color: StyleTokens.accent
        }
        contentItem: Item {
            Shape {
                width: 18
                height: 18
                anchors.centerIn: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: action.hovered || action.visualFocus ? action.tint : StyleTokens.textSecondary
                    fillColor: "transparent"
                    strokeWidth: 1.5
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    PathSvg { path: action.glyphPath }
                }
            }
        }
    }

    property bool showCondition: false
    property string iconFontFamily: ""
    property string textFontFamily: ""
    property string searchQuery: ""
    property int selectedIndex: 0
    property string deletingId: ""
    property string collapsingId: ""
    property bool imgFullPreview: false
    property int previewSlideDir: 1
    property real reveal: imgFullPreview ? 1 : 0
    Behavior on reveal {
        enabled: root.motion
        NumberAnimation { duration: root.imgFullPreview ? Motion.morph : Motion.exit; easing.type: Easing.OutCubic }
    }
    property int totalCount: 0
    property var allEntries: []
    property bool cliphistAvailable: true

    readonly property string helperScriptPath: {
        const candidate = Qt.resolvedUrl("../../scripts/cliphist-helper.sh").toString();
        if (candidate.startsWith("file://")) {
            return decodeURIComponent(candidate.substring(7));
        }
        return "/usr/share/tide-island/scripts/cliphist-helper.sh";
    }

    focus: showCondition
    activeFocusOnTab: true
    anchors.fill: parent
    opacity: showCondition ? 1 : 0

    Behavior on opacity {
        enabled: root.motion
        NumberAnimation {
            duration: root.showCondition ? StyleTokens.durationQuick : StyleTokens.durationFast
            easing.type: Easing.InOutQuad
        }
    }

    Keys.onEscapePressed: function(event) {
        if (root.imgFullPreview) {
            root.imgFullPreview = false;
        } else {
            root.closeRequested();
        }
        event.accepted = true;
    }

    ListModel {
        id: listModel
    }

    onShowConditionChanged: {
        if (showCondition) {
            imgFullPreview = false;
            searchQuery = "";
            searchInput.text = "";
            selectedIndex = 0;
            refresh();
            grabKeyboardFocus();
        }
    }

    onSearchQueryChanged: {
        rebuildFilteredModel();
    }

    onImgFullPreviewChanged: {
        if (imgFullPreview) {
            previewArea.forceActiveFocus();
        } else {
            searchInput.forceActiveFocus();
        }
    }

    function grabKeyboardFocus() {
        root.focus = true;
        root.forceActiveFocus();
        if (imgFullPreview) {
            previewArea.forceActiveFocus();
        } else {
            searchInput.forceActiveFocus();
        }
    }

    function refresh() {
        listProc.running = false;
        listProc.running = true;
        countProc.running = false;
        countProc.running = true;
    }

    function rebuildFilteredModel() {
        listModel.clear();
        const q = searchQuery.trim().toLowerCase();
        const list = q.length === 0
            ? allEntries
            : allEntries.filter(e => {
                const labelStr = String(e.label).toLowerCase();
                if (labelStr.includes(q))
                    return true;
                if (e.imagePath && formatImageLabel(e.label).toLowerCase().includes(q))
                    return true;
                return false;
            });

        for (let i = 0; i < list.length; i++) {
            listModel.append(list[i]);
        }

        if (listModel.count === 0) {
            selectedIndex = -1;
        } else {
            selectedIndex = Math.max(0, Math.min(listModel.count - 1, selectedIndex));
        }
    }

    function copySelected() {
        if (listModel.count === 0 || selectedIndex < 0 || selectedIndex >= listModel.count)
            return;
        const entry = listModel.get(selectedIndex);
        copyEntry(entry);
    }

    function copyEntry(entry) {
        if (!entry || !entry.id)
            return;
        // The caller owns the process so closing this view cannot kill it.
        root.copyRequested(root.helperScriptPath, String(entry.id));
    }

    function deleteSelected() {
        if (listModel.count === 0 || selectedIndex < 0 || selectedIndex >= listModel.count)
            return;
        const entry = listModel.get(selectedIndex);
        deleteEntry(entry);
    }

    function deleteEntry(entry) {
        if (!entry || !entry.id)
            return;
        root.deletingId = String(entry.id);
        deleteProc.command = ["bash", root.helperScriptPath, "delete", String(entry.id), "true"];
        deleteProc.running = false;
        deleteProc.running = true;
        holdDeleteTimer.entryId = String(entry.id);
        holdDeleteTimer.restart();
    }

    function toggleImagePreview() {
        if (listModel.count === 0 || selectedIndex < 0 || selectedIndex >= listModel.count)
            return;
        const entry = listModel.get(selectedIndex);
        if (!entry || !entry.imagePath)
            return;
        imgFullPreview = !imgFullPreview;
    }

    function findAdjacentImageIndex(direction) {
        if (listModel.count === 0)
            return -1;
        let idx = root.selectedIndex;
        for (let i = 0; i < listModel.count; i++) {
            idx = (idx + direction + listModel.count) % listModel.count;
            const e = listModel.get(idx);
            if (e && e.imagePath)
                return idx;
        }
        return -1;
    }

    function formatImageLabel(raw) {
        if (!raw)
            return "画像";
        const match = String(raw).match(/\[\[ binary data (.+) \]\]/);
        if (match && match[1]) {
            const parts = match[1].trim().split(/\s+/);
            if (parts.length >= 3) {
                const res = parts[parts.length - 1].replace("x", "×");
                const fmt = parts[parts.length - 2].toUpperCase();
                const size = parts.slice(0, parts.length - 2).join(" ");
                return res + " • " + fmt + " (" + size + ")";
            }
            return match[1];
        }
        return String(raw);
    }

    function getClipType(entry) {
        if (!entry)
            return "text";
        if (entry.imagePath || entry.isImage)
            return "image";
        const str = String(entry.label).trim();
        if (/^#(?:[0-9a-fA-F]{3,4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(str)) {
            return "color";
        }
        if (/^(https?:\/\/|www\.|git@[\w.-]+:)/i.test(str)) {
            return "link";
        }
        if (/^(sudo\s|pacman\s|yay\s|git\s|cd\s|ls\s|rm\s|mkdir\s|curl\s|wget\s|systemctl\s|kill\s|grep\s|find\s|cat\s|echo\s|chmod\s|chown\s|ssh\s|docker\s|podman\s|cargo\s|npm\s|yarn\s|pnpm\s|python|node|bash|sh|zsh|powerprofilesctl)/.test(str)
            || (/^[\w./~-]+(\s+-[a-zA-Z0-9]+|\s+--[a-zA-Z0-9-]+)/.test(str))
            || (/[{};]/.test(str) && (str.includes("const ") || str.includes("let ") || str.includes("var ") || str.includes("function") || str.includes("class ") || str.includes("return ") || str.includes("#include") || str.includes("import ")))) {
            return "code";
        }
        return "text";
    }

    function getClipMeta(entry) {
        if (!entry)
            return "";
        switch (root.getClipType(entry)) {
        case "image": return "画像";
        case "color": return "カラー";
        case "link": return "リンク";
        case "code": return "コード";
        default: return "テキスト";
        }
    }

    Timer {
        id: holdDeleteTimer
        property string entryId: ""
        interval: 160
        repeat: false
        onTriggered: {
            root.collapsingId = entryId;
            removeTimer.entryId = entryId;
            removeTimer.restart();
        }
    }

    Timer {
        id: removeTimer
        property string entryId: ""
        interval: 200
        repeat: false
        onTriggered: {
            const currentIdx = root.selectedIndex;
            const savedContentY = listView.contentY;

            let idx = -1;
            for (let i = 0; i < listModel.count; i++) {
                if (listModel.get(i).id === entryId) {
                    idx = i;
                    break;
                }
            }
            if (idx !== -1)
                listModel.remove(idx);

            root.allEntries = root.allEntries.filter(e => e.id !== entryId);
            root.deletingId = "";
            root.collapsingId = "";

            const newLength = listModel.count;
            if (newLength === 0) {
                root.selectedIndex = -1;
                root.imgFullPreview = false;
            } else if (currentIdx >= newLength) {
                root.selectedIndex = newLength - 1;
            } else {
                root.selectedIndex = currentIdx;
            }

            if (root.imgFullPreview && root.selectedIndex !== -1) {
                const e = listModel.get(root.selectedIndex);
                if (!e || !e.imagePath) {
                    const imgIdx = root.findAdjacentImageIndex(root.previewSlideDir);
                    if (imgIdx !== -1) {
                        root.selectedIndex = imgIdx;
                    } else {
                        root.imgFullPreview = false;
                    }
                }
            }

            Qt.callLater(() => {
                const maxY = Math.max(0, listView.contentHeight - listView.height);
                listView.contentY = Math.min(savedContentY, maxY);
                if (root.selectedIndex >= 0)
                    listView.positionViewAtIndex(root.selectedIndex, ListView.Contain);
            });
        }
    }

    Process {
        id: listProc
        command: ["bash", root.helperScriptPath, "list", "200"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                root.cliphistAvailable = true;
                const lines = this.text.split("\n").filter(l => l.length > 0);
                const parsed = [];
                for (let i = 0; i < lines.length; i++) {
                    const line = lines[i];
                    const tabIdx = line.indexOf("\t");
                    if (tabIdx === -1)
                        continue;
                    const id = line.substring(0, tabIdx);
                    const rest = line.substring(tabIdx + 1);
                    const nullIdx = rest.indexOf("\x00");
                    if (nullIdx !== -1) {
                        const label = rest.substring(0, nullIdx);
                        const iconPart = rest.substring(nullIdx + 1);
                        const splitPart = iconPart.split("\x1f");
                        const imgPath = splitPart.length > 1 ? splitPart[1] : "";
                        parsed.push({ id: id, label: label, imagePath: imgPath, isImage: true });
                    } else {
                        const isImg = rest.indexOf("[[ binary data") !== -1;
                        parsed.push({ id: id, label: rest, imagePath: "", isImage: isImg });
                    }
                }
                root.allEntries = parsed;
                root.rebuildFilteredModel();
            }
        }
        onExited: (code, status) => {
            if (code === 127)
                root.cliphistAvailable = false;
        }
    }

    Process {
        id: countProc
        command: ["bash", root.helperScriptPath, "count"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const count = parseInt(this.text.trim(), 10);
                root.totalCount = isNaN(count) ? root.allEntries.length : count;
            }
        }
    }

    Process {
        id: deleteProc
        running: false
        onRunningChanged: {
            if (!running) {
                countProc.running = false;
                countProc.running = true;
            }
        }
    }

    Process {
        id: wipeProc
        command: ["bash", root.helperScriptPath, "wipe"]
        running: false
        onRunningChanged: {
            if (!running) {
                root.allEntries = [];
                listModel.clear();
                root.totalCount = 0;
                root.selectedIndex = -1;
                root.imgFullPreview = false;
            }
        }
    }

    Column {
        anchors.fill: parent
        anchors.leftMargin: 18
        anchors.rightMargin: 18
        anchors.topMargin: 14
        anchors.bottomMargin: 12
        spacing: 10
        clip: true

        RowLayout {
            width: parent.width
            height: 40 * (1 - root.reveal)
            spacing: 10
            opacity: 1 - root.reveal
            enabled: !root.imgFullPreview
            visible: opacity > 0
            clip: true

            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: StyleTokens.radiusButton
                color: Qt.alpha(StyleTokens.textPrimary, 0.10)
                border.width: searchInput.activeFocus ? 2 : 1
                border.color: searchInput.activeFocus ? StyleTokens.accent : StyleTokens.surfaceBorder

                MouseArea {
                    anchors.fill: parent
                    onClicked: searchInput.forceActiveFocus()
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 10
                    spacing: 9

                    // Magnifying glass icon
                    Item {
                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: 16
                        Layout.preferredHeight: 16

                        Shape {
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer

                            ShapePath {
                                fillColor: StyleTokens.transparent
                                strokeColor: searchInput.activeFocus ? StyleTokens.accent : StyleTokens.textSecondary
                                strokeWidth: 1.4
                                capStyle: ShapePath.RoundCap
                                joinStyle: ShapePath.RoundJoin

                                PathSvg {
                                    path: "M6.5 11.5a5 5 0 1 0 0-10 5 5 0 0 0 0 10z M10 10l3.5 3.5"
                                }
                            }
                        }
                    }

                    TextInput {
                        id: searchInput
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        verticalAlignment: TextInput.AlignVCenter
                        Accessible.name: "クリップボードを検索"
                        Accessible.description: "上下キーで選択、Enterでコピー、Deleteで削除、Tabで画像をプレビュー"
                        color: StyleTokens.textPrimary
                        font.family: root.textFontFamily
                        font.pixelSize: 14
                        clip: true
                        selectByMouse: true
                        selectedTextColor: StyleTokens.onAccent
                        selectionColor: StyleTokens.accent

                        onTextChanged: {
                            root.searchQuery = text;
                        }

                        Text {
                            text: "クリップボードを検索"
                            color: StyleTokens.textSecondary
                            font: searchInput.font
                            visible: searchInput.text.length === 0 && !searchInput.inputMethodComposing
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Keys.onPressed: (event) => {
                            if (event.key === Qt.Key_Down) {
                                if (listModel.count > 0) {
                                    root.selectedIndex = (root.selectedIndex + 1) % listModel.count;
                                    listView.positionViewAtIndex(root.selectedIndex, ListView.Contain);
                                }
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Up) {
                                if (listModel.count > 0) {
                                    root.selectedIndex = root.selectedIndex <= 0
                                        ? listModel.count - 1
                                        : root.selectedIndex - 1;
                                    listView.positionViewAtIndex(root.selectedIndex, ListView.Contain);
                                }
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                root.copySelected();
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Escape) {
                                event.accepted = true;
                                root.closeRequested();
                            } else if (event.key === Qt.Key_Delete) {
                                root.deleteSelected();
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Backtab && clearHistory.enabled) {
                                clearHistory.forceActiveFocus(Qt.BacktabFocusReason);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Tab) {
                                root.toggleImagePreview();
                                event.accepted = true;
                            }
                        }
                    }

                    ClipAction {
                        text: "検索をクリア"
                        glyphPath: "M4 4L14 14M14 4L4 14"
                        visible: searchInput.text.length > 0
                        onClicked: {
                            searchInput.clear();
                            searchInput.forceActiveFocus();
                        }
                    }
                }
            }

            ClipAction {
                id: clearHistory
                Layout.preferredWidth: 36
                Layout.preferredHeight: 36
                text: "履歴をすべて削除"
                hint: Math.max(root.totalCount, root.allEntries.length) + " 件"
                enabled: listModel.count > 0
                destructive: true
                focusPolicy: Qt.TabFocus
                Keys.onTabPressed: searchInput.forceActiveFocus(Qt.TabFocusReason)
                onClicked: {
                    wipeProc.running = false;
                    wipeProc.running = true;
                    searchInput.forceActiveFocus();
                }
            }
        }

        // ══════════════════════════════════════════════
        // MAIN CONTENT AREA: LIST VIEW OR FULL IMAGE PREVIEW
        // ══════════════════════════════════════════════
        Item {
            width: parent.width
            height: Math.max(0, parent.height - y)
            clip: true

            // ──────────────────────────────────────────
            // FULL IMAGE PREVIEW MODE
            // ──────────────────────────────────────────
            FocusScope {
                id: previewArea
                anchors.fill: parent
                z: 2
                enabled: root.imgFullPreview
                visible: root.reveal > 0 || root.imgFullPreview
                opacity: Math.min(1, root.reveal * 3)
                // Grow from the selected thumbnail and follow that row back
                // even after the user has browsed to a different image.
                readonly property real startY: listView.currentItem
                    ? Math.max(0, Math.min(height, listView.currentItem.y + listView.currentItem.height / 2 - listView.contentY))
                    : height / 2
                transform: [
                    Scale {
                        origin.x: 29; origin.y: previewArea.startY
                        xScale: 0.08 + root.reveal * 0.92
                        yScale: xScale
                    },
                    Translate {
                        x: (29 - previewArea.width / 2) * 0.08 * (1 - root.reveal)
                        y: (previewArea.startY - previewArea.height / 2) * 0.08 * (1 - root.reveal)
                    }
                ]
                focus: root.imgFullPreview
                Accessible.role: Accessible.Graphic
                Accessible.name: currentEntry ? root.formatImageLabel(currentEntry.label) : "画像プレビュー"
                Accessible.description: "左右キーで切り替え、Enterでコピー、Deleteで削除、Escで戻る"
                readonly property bool canBrowse: visible && root.findAdjacentImageIndex(1) !== root.selectedIndex

                function browse(direction) {
                    const targetIndex = root.findAdjacentImageIndex(direction);
                    if (targetIndex < 0)
                        return;
                    root.previewSlideDir = direction;
                    root.selectedIndex = targetIndex;
                }

                Keys.onPressed: (event) => {
                    const key = Navigation.key(event);
                    if (key === Qt.Key_Right || key === Qt.Key_Left) {
                        previewArea.browse(key === Qt.Key_Right ? 1 : -1);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.copySelected();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Delete) {
                        root.deleteSelected();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Escape || event.key === Qt.Key_Tab) {
                        root.imgFullPreview = false;
                        event.accepted = true;
                    }
                }

                readonly property var currentEntry: {
                    if (root.selectedIndex >= 0 && root.selectedIndex < listModel.count)
                        return listModel.get(root.selectedIndex);
                    return null;
                }

                readonly property string currentImgPath: currentEntry && currentEntry.imagePath
                    ? currentEntry.imagePath
                    : ""

                Column {
                    anchors.fill: parent
                    spacing: 8

                    // Image container card
                    Rectangle {
                        width: parent.width
                        height: Math.max(0, parent.height - 38)
                        radius: StyleTokens.radiusModule
                        color: Qt.alpha(StyleTokens.textPrimary, 0.10)
                        border.width: 0
                        clip: true

                        ClipboardPreviewImage {
                            id: fullPreviewImg
                            anchors.centerIn: parent
                            width: parent.width - 24
                            height: parent.height - 24
                            imagePath: previewArea.currentImgPath
                            previewActive: root.showCondition && previewArea.visible

                            property real slideY: 0
                            transform: Translate { y: fullPreviewImg.slideY }

                            onSourceChanged: {
                                if (!root.motion) {
                                    slideAnim.stop();
                                    slideY = 0;
                                    return;
                                }
                                slideY = root.previewSlideDir * 12;
                                slideAnim.restart();
                            }

                            NumberAnimation {
                                id: slideAnim
                                target: fullPreviewImg
                                property: "slideY"
                                to: 0
                                duration: 180
                                easing.type: Easing.OutCubic
                            }
                        }

                        HoverHandler { id: imageHover }

                        // Keep deletion feedback legible over any image.
                        Rectangle {
                            anchors.fill: parent
                            radius: 14
                            color: StyleTokens.panel
                            opacity: (previewArea.currentEntry && String(previewArea.currentEntry.id) === root.deletingId) ? 0.94 : 0
                            Behavior on opacity { enabled: root.motion; NumberAnimation { duration: StyleTokens.durationFast } }
                        }

                        // Deletion label
                        Text {
                            anchors.centerIn: parent
                            text: "削除しました"
                            color: StyleTokens.textPrimary
                            font.family: root.textFontFamily
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            opacity: (previewArea.currentEntry && String(previewArea.currentEntry.id) === root.deletingId) ? 1 : 0
                        }
                    }

                    RowLayout {
                        width: parent.width
                        height: 30
                        spacing: 6
                        ClipAction {
                            text: "履歴に戻る"
                            hint: "Esc"
                            glyphPath: "M8 3L2 9l6 6M2 9h14"
                            onClicked: root.imgFullPreview = false
                        }
                        Text {
                            Layout.fillWidth: true
                            opacity: imageHover.hovered ? 1 : 0
                            text: previewArea.Accessible.name
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: StyleTokens.textSecondary
                            font.family: root.textFontFamily
                            font.pixelSize: 12
                        }
                        ClipAction {
                            visible: previewArea.canBrowse
                            text: "前の画像"
                            hint: "←"
                            glyphPath: "M11 4L6 9l5 5"
                            onClicked: previewArea.browse(-1)
                        }
                        ClipAction {
                            visible: previewArea.canBrowse
                            text: "次の画像"
                            hint: "→"
                            glyphPath: "M7 4l5 5-5 5"
                            onClicked: previewArea.browse(1)
                        }
                        ClipAction {
                            text: "コピー"
                            hint: "Enter"
                            onClicked: root.copySelected()
                        }
                        ClipAction {
                            text: "削除"
                            hint: "Delete"
                            destructive: true
                            onClicked: root.deleteSelected()
                        }
                    }
                }
            }

            ListView {
                id: listView
                anchors.fill: parent
                clip: true
                model: listModel
                currentIndex: root.selectedIndex
                highlightFollowsCurrentItem: false
                visible: root.reveal < 1 && listModel.count > 0
                opacity: 1 - root.reveal
                enabled: !root.imgFullPreview
                spacing: 6
                boundsBehavior: Flickable.StopAtBounds

                ScrollBar.vertical: ScrollBar {
                    id: vbar
                    active: listView.moving || listView.dragging
                    width: 3
                    policy: listView.contentHeight > listView.height ? ScrollBar.AlwaysOn : ScrollBar.AsNeeded
                    contentItem: Rectangle {
                        implicitWidth: 3
                        radius: 1.5
                        color: StyleTokens.textSecondary
                        opacity: 0.6
                    }
                }

                delegate: Rectangle {
                    id: rowDelegate
                    required property int index
                    required property var model

                    readonly property string clipType: root.getClipType(rowDelegate.model)
                    readonly property bool isSelected: rowDelegate.index === root.selectedIndex
                    readonly property bool isDeleting: String(rowDelegate.model.id) === root.deletingId
                    readonly property bool isCollapsing: String(rowDelegate.model.id) === root.collapsingId

                    width: listView.width - (vbar.visible ? 7 : 0)
                    // The compact search row leaves space for five full entries.
                    height: isCollapsing ? 0 : Math.max(48, Math.floor((listView.height - 4 * listView.spacing) / 5))
                    radius: StyleTokens.radiusButton
                    clip: true
                    opacity: isCollapsing ? 0 : 1
                    color: isDeleting ? Qt.alpha(StyleTokens.error, 0.16)
                        : isSelected ? StyleTokens.cardFillActive
                        : rowHover.hovered ? Qt.alpha(StyleTokens.textPrimary, 0.18) : "transparent"
                    border.color: isDeleting ? StyleTokens.error : Qt.alpha(StyleTokens.accent, 0.45)
                    border.width: isSelected || isDeleting ? 1 : 0
                    Accessible.role: Accessible.ListItem
                    Accessible.name: root.getClipMeta(model) + "  " + model.label
                    Accessible.selected: isSelected
                    Accessible.onPressAction: root.copyEntry(rowDelegate.model)
                    Behavior on height { enabled: root.motion && rowDelegate.isCollapsing; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    Behavior on opacity { enabled: root.motion; NumberAnimation { duration: StyleTokens.durationFast } }
                    HoverHandler { id: rowHover }

                    // Keep the row target behind the action buttons.
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor

                        onClicked: (mouse) => {
                            root.selectedIndex = rowDelegate.index;
                            if (mouse.button === Qt.RightButton)
                                root.deleteEntry(rowDelegate.model);
                            else
                                root.copyEntry(rowDelegate.model);
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 11
                        anchors.rightMargin: 8
                        spacing: 10

                        // ── TYPE BADGE / THUMBNAIL ──
                        Item {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: rowDelegate.model.imagePath !== "" ? 42 : 28

                            // Image thumbnail preview
                            Rectangle {
                                anchors.fill: parent
                                radius: 8
                                color: Qt.alpha(StyleTokens.textPrimary, 0.10)
                                border.width: 0
                                clip: true
                                visible: rowDelegate.model.imagePath !== ""

                                Image {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    fillMode: Image.PreserveAspectFit
                                    source: rowDelegate.model.imagePath ? ("file://" + rowDelegate.model.imagePath) : ""
                                    asynchronous: true
                                    cache: false
                                    sourceSize: Qt.size(96, 88)
                                }
                            }

                            Rectangle {
                                anchors.centerIn: parent
                                width: 18
                                height: 18
                                radius: 9
                                visible: rowDelegate.clipType === "color"
                                color: visible ? String(rowDelegate.model.label).trim() : "transparent"
                                border.width: 1
                                border.color: StyleTokens.surfaceBorder
                            }

                            Shape {
                                anchors.centerIn: parent
                                width: 18
                                height: 18
                                visible: rowDelegate.model.imagePath === "" && rowDelegate.clipType !== "color"
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    fillColor: "transparent"
                                    strokeColor: rowDelegate.isSelected ? StyleTokens.accent : StyleTokens.textSecondary
                                    strokeWidth: 1.5
                                    capStyle: ShapePath.RoundCap
                                    joinStyle: ShapePath.RoundJoin
                                    PathSvg {
                                        path: {
                                            switch (rowDelegate.clipType) {
                                            case "link": return "M7 11a4 4 0 0 1 0-5.65L9 3a4 4 0 1 1 5.65 5.65l-1 1 M11 7a4 4 0 0 1 0 5.65L9 15a4 4 0 1 1-5.65-5.65l1-1";
                                            case "code": return "M3 5l5 4-5 4 M9 13h6";
                                            case "image": return "M2 3h14v12H2z M2 13l5-5 4 4 2-2 3 3 M12 6h.25";
                                            default: return "M3 2h7l5 5v9H3z M10 2v5h5 M6 10h6 M6 13h4";
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: rowDelegate.model.imagePath !== ""
                                ? root.formatImageLabel(rowDelegate.model.label)
                                : rowDelegate.model.label
                            textFormat: Text.PlainText
                            color: StyleTokens.textPrimary
                            font.family: root.textFontFamily
                            font.pixelSize: 14
                            font.weight: rowDelegate.isSelected ? Font.DemiBold : Font.Normal
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            wrapMode: Text.NoWrap
                        }

                        Row {
                            Layout.alignment: Qt.AlignVCenter
                            visible: rowDelegate.isSelected || rowHover.hovered
                            spacing: 5
                            ClipAction {
                                visible: rowDelegate.model.imagePath !== ""
                                text: "画像をプレビュー"
                                hint: rowDelegate.isSelected ? "Tab" : ""
                                glyphPath: "M2 7V2h5M11 2h5v5M16 11v5h-5M7 16H2v-5"
                                onClicked: {
                                    root.selectedIndex = rowDelegate.index;
                                    root.toggleImagePreview();
                                }
                            }
                            ClipAction {
                                text: "コピー"
                                hint: rowDelegate.isSelected ? "Enter" : ""
                                onClicked: root.copyEntry(rowDelegate.model)
                            }
                            ClipAction {
                                text: "削除"
                                hint: rowDelegate.isSelected ? "Delete" : ""
                                destructive: true
                                onClicked: root.deleteEntry(rowDelegate.model)
                            }
                        }
                    }
                }
            }

            // Smooth bottom fade into curved capsule base
            Rectangle {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                height: 8
                enabled: false
                visible: !root.imgFullPreview && !listView.atYEnd

                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.alpha(StyleTokens.panel, 0) }
                    GradientStop { position: 1.0; color: StyleTokens.panel }
                }
                opacity: 0.8
            }

            // ──────────────────────────────────────────
            // EMPTY OR NOT FOUND STATE
            // ──────────────────────────────────────────
            Item {
                anchors.fill: parent
                visible: !root.imgFullPreview && listModel.count === 0

                Column {
                    anchors.centerIn: parent
                    spacing: 10

                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 32
                        height: 32

                        Shape {
                            anchors.centerIn: parent
                            width: 18
                            height: 18
                            preferredRendererType: Shape.CurveRenderer

                            ShapePath {
                                fillColor: StyleTokens.transparent
                                strokeColor: StyleTokens.textSecondary
                                strokeWidth: 1.4
                                capStyle: ShapePath.RoundCap
                                joinStyle: ShapePath.RoundJoin

                                PathSvg {
                                    path: root.searchQuery !== ""
                                        ? "M7.5 13.5a6 6 0 1 0 0-12 6 6 0 0 0 0 12z M12 12l4 4"
                                        : "M5 3.5H3.5A1.5 1.5 0 0 0 2 5v11a1.5 1.5 0 0 0 1.5 1.5h9a1.5 1.5 0 0 0 1.5-1.5V5a1.5 1.5 0 0 0-1.5-1.5H11 M5 2.5a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v1.5H5V2.5z"
                                }
                            }
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: !root.cliphistAvailable
                            ? "クリップボード履歴を取得できません"
                            : (root.searchQuery !== "" ? "一致する履歴がありません" : "履歴はまだありません")
                        color: StyleTokens.textPrimary
                        font.family: root.textFontFamily
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: !root.cliphistAvailable
                        text: "cliphist と wl-clipboard をインストールしてください"
                        color: StyleTokens.textSecondary
                        font.family: root.textFontFamily
                        font.pixelSize: 11
                    }
                }
            }
        }
    }
}
