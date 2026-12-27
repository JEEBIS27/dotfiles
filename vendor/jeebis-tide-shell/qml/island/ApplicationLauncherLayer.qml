pragma ComponentBehavior: Bound

import QtCore
import QtQuick
import "../common/Motion.js" as Motion
import QtQuick.Shapes
import IslandBackend
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import "../common/ApplicationSearch.js" as ApplicationSearch

FocusScope {
    id: root

    signal closeRequested

    property bool showCondition: false
    property string iconFontFamily: ""
    property string textFontFamily: ""
    property string query: ""
    property string searchMode: "apps"
    property var searchEntries: []
    readonly property bool appMode: searchMode === "apps"
    readonly property bool motion: Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    readonly property string searchLabel: appMode ? "アプリを検索" : searchMode === "keys" ? "キーバインドを検索" : "ウィンドウを検索"
    onSearchModeChanged: {
        searchInput.text = "";
        rebuildApplications();
    }
    onSearchEntriesChanged: {
        if (!appMode)
            rebuildApplications();
    }
    property var filteredApplications: []
    // Duplicate application icons need a persistent name even before navigation.
    readonly property var sharedIcons: {
        const seen = new Set()
        const shared = new Set()
        if (appMode) {
            for (const entry of filteredApplications) {
                if (!entry.icon) continue
                if (seen.has(entry.icon)) shared.add(entry.icon)
                seen.add(entry.icon)
            }
        }
        return shared
    }
    property var favoriteIds: []
    property var sortFavoriteIds: []
    property bool favoritesHydrated: false
    property int selectedIndex: -1
    property bool favoriteDragActive: false
    property string favoriteDragSourceId: ""
    property int favoriteDragSourceIndex: -1
    property int favoriteDragTargetIndex: -1
    property real favoriteDragStartContentX: 0
    property real favoriteDragTranslationX: 0
    property real favoriteDragPointerX: 0
    property string suppressedLaunchId: ""

    readonly property int visibleApplicationCount: filteredApplications.length

    focus: showCondition
    activeFocusOnTab: true
    anchors.fill: parent
    opacity: showCondition ? 1 : 0

    Behavior on opacity {
        enabled: root.motion
        NumberAnimation {
            duration: root.showCondition ? Motion.enter : Motion.exit
            easing.type: Easing.OutCubic
        }
    }

    function isFavorite(entry) {
        return root.appMode && !!entry && root.favoriteIds.indexOf(String(entry.id)) >= 0;
    }

    function isSortFavorite(entry) {
        return root.appMode && !!entry && root.sortFavoriteIds.indexOf(String(entry.id)) >= 0;
    }

    function favoriteSortIndex(entry) {
        if (!entry)
            return -1;
        return root.sortFavoriteIds.indexOf(String(entry.id));
    }

    function visibleSortableFavoriteIds() {
        const visibleIds = [];
        for (let index = 0; index < root.filteredApplications.length; ++index) {
            const entry = root.filteredApplications[index];
            if (root.isFavorite(entry) && root.isSortFavorite(entry))
                visibleIds.push(String(entry.id));
        }
        return visibleIds;
    }

    function canDragFavorite(entry, index) {
        if (root.query !== "" || !root.isFavorite(entry) || !root.isSortFavorite(entry))
            return false;

        const visibleIds = root.visibleSortableFavoriteIds();
        return index >= 0 && index < visibleIds.length
            && visibleIds[index] === String(entry.id);
    }

    function beginFavoriteDrag(entry, index) {
        if (!root.canDragFavorite(entry, index))
            return;

        root.favoriteDragActive = true;
        root.favoriteDragSourceId = String(entry.id);
        root.favoriteDragSourceIndex = index;
        root.favoriteDragTargetIndex = index;
        root.favoriteDragStartContentX = appGrid.contentX;
        root.favoriteDragTranslationX = 0;
        root.favoriteDragPointerX = 0;
        root.suppressedLaunchId = root.favoriteDragSourceId;
    }

    function updateFavoriteDrag(translationX, pointerX) {
        if (!root.favoriteDragActive)
            return;

        root.favoriteDragTranslationX = translationX;
        root.favoriteDragPointerX = pointerX;
        root.refreshFavoriteDragTarget();
    }

    function refreshFavoriteDragTarget() {
        if (!root.favoriteDragActive)
            return;

        const favoriteCount = root.visibleSortableFavoriteIds().length;
        if (favoriteCount <= 0)
            return;

        const contentDelta = appGrid.contentX - root.favoriteDragStartContentX;
        const columnDelta = Math.round(
            (root.favoriteDragTranslationX + contentDelta) / appGrid.cellWidth);
        root.favoriteDragTargetIndex = Math.max(0, Math.min(
            favoriteCount - 1, root.favoriteDragSourceIndex + columnDelta));
    }

    function favoriteShiftForIndex(index) {
        if (!root.favoriteDragActive || index === root.favoriteDragSourceIndex)
            return 0;

        if (root.favoriteDragSourceIndex < root.favoriteDragTargetIndex
                && index > root.favoriteDragSourceIndex
                && index <= root.favoriteDragTargetIndex)
            return -appGrid.cellWidth;

        if (root.favoriteDragSourceIndex > root.favoriteDragTargetIndex
                && index >= root.favoriteDragTargetIndex
                && index < root.favoriteDragSourceIndex)
            return appGrid.cellWidth;

        return 0;
    }

    function favoriteDragVisualOffset() {
        if (!root.favoriteDragActive)
            return 0;
        return root.favoriteDragTranslationX
            + appGrid.contentX - root.favoriteDragStartContentX;
    }

    function finishFavoriteDrag() {
        if (!root.favoriteDragActive)
            return;

        const positions = visiblePositions()
        const sourceId = root.favoriteDragSourceId;
        const sourceIndex = root.favoriteDragSourceIndex;
        const targetIndex = root.favoriteDragTargetIndex;
        const targetEntry = targetIndex >= 0 && targetIndex < root.filteredApplications.length
            ? root.filteredApplications[targetIndex] : null;
        const targetId = targetEntry ? String(targetEntry.id) : "";

        root.favoriteDragActive = false;
        root.favoriteDragSourceId = "";
        root.favoriteDragSourceIndex = -1;
        root.favoriteDragTargetIndex = -1;

        if (sourceId !== "" && targetId !== "" && sourceIndex !== targetIndex) {
            const nextFavorites = root.favoriteIds.slice();
            const storedSourceIndex = nextFavorites.indexOf(sourceId);
            if (storedSourceIndex >= 0)
                nextFavorites.splice(storedSourceIndex, 1);

            let storedTargetIndex = nextFavorites.indexOf(targetId);
            if (storedSourceIndex >= 0 && storedTargetIndex >= 0) {
                if (targetIndex > sourceIndex)
                    ++storedTargetIndex;
                nextFavorites.splice(storedTargetIndex, 0, sourceId);

                root.favoriteIds = nextFavorites;
                root.sortFavoriteIds = nextFavorites.slice();
                favoriteStore.favoriteIds = nextFavorites;
                favoritesFile.writeAdapter();
                root.rebuildApplications(sourceId, positions);
            }
        }

        suppressLaunchReset.restart();
    }

    function favoriteShortcutNumber(entry) {
        if (!entry)
            return 0;

        const entryId = String(entry.id);
        let shortcutNumber = 0;
        for (let index = 0; index < root.filteredApplications.length; ++index) {
            const candidate = root.filteredApplications[index];
            if (!root.isFavorite(candidate))
                continue;

            ++shortcutNumber;
            if (String(candidate.id) === entryId)
                return shortcutNumber;
        }
        return 0;
    }

    function shortcutNumberForKeyEvent(event) {
        const blockedModifiers = Qt.ControlModifier | Qt.AltModifier
            | Qt.MetaModifier | Qt.ShiftModifier;
        if (event.isAutoRepeat || (event.modifiers & blockedModifiers) !== 0)
            return 0;
        if (event.key < Qt.Key_1 || event.key > Qt.Key_9)
            return 0;
        return event.key - Qt.Key_0;
    }

    function launchFavoriteShortcut(event) {
        if (root.query !== "")
            return false;

        const requestedNumber = root.shortcutNumberForKeyEvent(event);
        if (requestedNumber === 0)
            return false;

        let shortcutNumber = 0;
        for (let index = 0; index < root.filteredApplications.length; ++index) {
            const entry = root.filteredApplications[index];
            if (!root.isFavorite(entry))
                continue;

            ++shortcutNumber;
            if (shortcutNumber === requestedNumber) {
                root.launchApplication(entry);
                return true;
            }
        }
        return false;
    }

    function applyFavorites(stored, adoptSortOrder) {
        const nextFavorites = [];
        const seen = ({});

        if (Array.isArray(stored)) {
            for (let index = 0; index < stored.length; ++index) {
                const entryId = String(stored[index] || "").trim();
                if (entryId === "" || seen[entryId])
                    continue;
                seen[entryId] = true;
                nextFavorites.push(entryId);
            }
        }

        // The file watcher also echoes our own writes. Do not replace
        // delegates or reset selection during a running move.
        if (root.favoritesHydrated && nextFavorites.length === root.favoriteIds.length
            && nextFavorites.every((id, index) => id === root.favoriteIds[index])) return
        root.favoriteIds = nextFavorites;
        if (adoptSortOrder && !root.favoritesHydrated)
            root.sortFavoriteIds = nextFavorites.slice();
        root.favoritesHydrated = true;
        root.rebuildApplications();
    }

    function loadFavoritesFromDisk(adoptSortOrder) {
        let stored = [];
        try {
            const contents = favoritesFile.text();
            if (contents.trim() !== "") {
                const parsed = JSON.parse(contents);
                stored = parsed && Array.isArray(parsed.favoriteIds) ? parsed.favoriteIds : [];
            }
        } catch (error) {
            stored = [];
        }
        root.applyFavorites(stored, adoptSortOrder);
    }

    function toggleFavorite(entry) {
        if (!root.appMode || !entry)
            return;

        if (!root.favoritesHydrated) {
            favoritesFile.waitForJob();
            root.loadFavoritesFromDisk(true);
        }

        const entryId = String(entry.id);
        const nextFavorites = root.favoriteIds.slice();
        const existingIndex = nextFavorites.indexOf(entryId);
        if (existingIndex >= 0)
            nextFavorites.splice(existingIndex, 1);
        else
            nextFavorites.push(entryId);

        const positions = visiblePositions()
        root.favoriteIds = nextFavorites;
        root.sortFavoriteIds = nextFavorites.slice()
        favoriteStore.favoriteIds = nextFavorites;
        favoritesFile.writeAdapter();
        if (!root.query) root.rebuildApplications(entryId, positions)
    }

    // The sorted JS model is replaced as a unit. Preserve positions by
    // desktop ID, including a partially settled card or a dragged favorite.
    function visiblePositions() {
        const positions = new Map()
        if (!motion || !appGrid || !appGrid.visible) return positions
        const first = Math.max(0, Math.floor(appGrid.contentX / appGrid.cellWidth))
        const end = Math.min(appGrid.count, first + Math.ceil(appGrid.width / appGrid.cellWidth) + 1)
        for (let i = first; i < end; ++i) {
            const item = appGrid.itemAtIndex(i)
            if (item) positions.set(String(item.entry.id), item.centerX())
        }
        return positions
    }

    function rebuildApplications(followId, positions) {
        const hasQuery = ApplicationSearch.normalize(root.query) !== "";
        const available = root.appMode ? DesktopEntries.applications.values : root.searchEntries;
        const rankedApplications = [];

        for (let index = 0; index < available.length; ++index) {
            const entry = available[index];
            if (!entry || entry.noDisplay || String(entry.name).trim() === "")
                continue;

            const score = hasQuery ? ApplicationSearch.applicationScore(entry, root.query) : 0;
            if (score < 0)
                continue;
            rankedApplications.push({
                entry: entry,
                score: score + (hasQuery && root.isFavorite(entry) ? 45 : 0)
            });
        }

        rankedApplications.sort((left, right) => {
            if (hasQuery && left.score !== right.score)
                return right.score - left.score;

            const leftFavorite = root.isSortFavorite(left.entry);
            const rightFavorite = root.isSortFavorite(right.entry);
            if (!hasQuery && leftFavorite !== rightFavorite)
                return leftFavorite ? -1 : 1;
            if (!hasQuery && leftFavorite && rightFavorite) {
                const favoriteOrder = root.favoriteSortIndex(left.entry)
                    - root.favoriteSortIndex(right.entry);
                if (favoriteOrder !== 0)
                    return favoriteOrder;
            }

            const nameOrder = String(left.entry.name).localeCompare(String(right.entry.name));
            if (nameOrder !== 0)
                return nameOrder;
            return String(left.entry.id).localeCompare(String(right.entry.id));
        });
        const nextApplications = rankedApplications.map(candidate => candidate.entry);
        if (followId && motion) settlingFavorites.restart()
        root.filteredApplications = nextApplications;
        const nextIndex = followId ? nextApplications.findIndex(entry => String(entry.id) === followId) : 0
        root.selectedIndex = nextApplications.length > 0 ? Math.max(0, nextIndex) : -1;
        if (!appGrid) return
        appGrid.currentIndex = root.selectedIndex
        if (root.selectedIndex < 0) return
        appGrid.positionViewAtIndex(root.selectedIndex, followId ? GridView.Contain : GridView.Beginning)
        // Search, keyboard navigation and first display stay synchronous.
        if (!motion || !positions?.size) return
        appGrid.forceLayout()
        for (const [id, x] of positions) {
            const index = nextApplications.findIndex(entry => String(entry.id) === id)
            if (index >= 0) appGrid.itemAtIndex(index)?.settleFrom(x)
        }
    }

    function grabKeyboardFocus() {
        root.forceActiveFocus();
        searchInput.forceActiveFocus();
    }

    function moveSelection(offset) {
        const count = root.visibleApplicationCount;
        if (count <= 0)
            return;

        root.selectedIndex = (root.selectedIndex + offset + count) % count;
        appGrid.currentIndex = root.selectedIndex;
        appGrid.positionViewAtIndex(root.selectedIndex, GridView.Contain);
    }

    function launchApplication(entry) {
        if (!entry)
            return;

        if (!root.appMode) {
            if (root.searchMode === "windows" && /^[0-9]+$/.test(entry.id)) {
                root.closeRequested();
                Quickshell.execDetached(["niri", "msg", "action", "focus-window", "--id", entry.id]);
            }
            return;
        }

        const desktopCommand = [];
        for (let index = 0; index < entry.command.length; ++index)
            desktopCommand.push(String(entry.command[index]));

        if (desktopCommand.length === 0) {
            entry.execute();
        } else {
            const scopedCommand = [
                "systemd-run",
                "--user",
                "--scope",
                "--quiet",
                "--collect",
                "--slice=app.slice",
                "--expand-environment=no"
            ];
            const workingDirectory = String(entry.workingDirectory || "");
            if (workingDirectory !== "")
                scopedCommand.push("--working-directory=" + workingDirectory);
            scopedCommand.push("--");
            for (let index = 0; index < desktopCommand.length; ++index)
                scopedCommand.push(desktopCommand[index]);

            // Keep launched applications outside tide-island.service so a
            // service restart cannot kill their child process trees.
            Quickshell.execDetached(scopedCommand);
        }
        root.closeRequested();
    }

    function launchSelected() {
        if (root.selectedIndex < 0 || root.selectedIndex >= root.visibleApplicationCount)
            return;
        root.launchApplication(root.filteredApplications[root.selectedIndex]);
    }

    onShowConditionChanged: {
        if (showCondition) {
            sortFavoriteIds = favoriteIds.slice();
            searchInput.text = "";
            query = "";
            rebuildApplications();
            focusTimer.restart();
        }
    }

    Component.onCompleted: rebuildApplications()

    Connections {
        target: DesktopEntries

        function onApplicationsChanged() {
            root.rebuildApplications();
        }
    }

    FileView {
        id: favoritesFile
        path: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation)
            + "/tide-island/application-launcher.json"
        preload: true
        watchChanges: true
        atomicWrites: true
        printErrors: false

        JsonAdapter {
            id: favoriteStore
            property var favoriteIds: []
        }

        onLoaded: root.loadFavoritesFromDisk(true)
    }

    Timer {
        id: focusTimer
        interval: 0
        repeat: false
        onTriggered: root.grabKeyboardFocus()
    }

    // Crossing a stationary pointer during a sort is not a selection.
    Timer { id: settlingFavorites; interval: Motion.morph + 20 }

    Timer {
        id: suppressLaunchReset
        interval: 0
        repeat: false
        onTriggered: root.suppressedLaunchId = ""
    }

    Timer {
        interval: 16
        repeat: true
        running: root.favoriteDragActive

        onTriggered: {
            const edgeSize = 48;
            const minimumContentX = appGrid.originX;
            const maximumContentX = minimumContentX
                + Math.max(0, appGrid.contentWidth - appGrid.width);
            let nextContentX = appGrid.contentX;

            if (root.favoriteDragPointerX < edgeSize)
                nextContentX = Math.max(minimumContentX, nextContentX - 10);
            else if (root.favoriteDragPointerX > appGrid.width - edgeSize)
                nextContentX = Math.min(maximumContentX, nextContentX + 10);

            if (nextContentX !== appGrid.contentX) {
                appGrid.contentX = nextContentX;
                root.refreshFavoriteDragTarget();
            }
        }
    }

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            root.closeRequested();
            event.accepted = true;
        } else if (root.launchFavoriteShortcut(event)) {
            event.accepted = true;
        }
    }

    Column {
        anchors.fill: parent
        anchors.topMargin: 15
        anchors.bottomMargin: 12
        anchors.leftMargin: 22
        anchors.rightMargin: 22
        spacing: 10

        Item {
            width: parent.width
            height: 46

            Rectangle {
                id: searchField
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.max(0, Math.min(650, parent.width))
                height: parent.height
                radius: StyleTokens.radiusButton
                color: Qt.alpha(StyleTokens.textPrimary, 0.10)
                border.width: searchInput.activeFocus ? 2 : 1
                border.color: searchInput.activeFocus ? StyleTokens.accent : StyleTokens.surfaceBorder

                Shape {
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    width: 18; height: 18
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: searchInput.activeFocus ? StyleTokens.accent : StyleTokens.textSecondary
                        strokeWidth: 1.7
                        capStyle: ShapePath.RoundCap
                        PathSvg { path: "M7.5 13.5a6 6 0 1 0 0-12 6 6 0 0 0 0 12z M12 12l4 4" }
                    }
                }

                Text {
                    anchors.left: searchInput.left
                    anchors.verticalCenter: searchInput.verticalCenter
                    width: searchInput.width
                    visible: searchInput.text === "" && !searchInput.inputMethodComposing
                    text: root.searchLabel
                    elide: Text.ElideRight
                    color: StyleTokens.textSecondary
                    font.family: root.textFontFamily
                    font.pixelSize: 15
                }

                TextInput {
                    id: searchInput
                    anchors.left: parent.left
                    anchors.leftMargin: 45
                    anchors.right: parent.right
                    anchors.rightMargin: root.query === "" ? 16 : 42
                    anchors.verticalCenter: parent.verticalCenter
                    Accessible.name: root.searchLabel
                    Accessible.description: root.appMode ? "上下キーで選択、Enterで起動、Ctrl+Dでお気に入りを切り替え" : ""
                    color: StyleTokens.textPrimary
                    selectionColor: StyleTokens.accent
                    selectedTextColor: StyleTokens.onAccent
                    font.family: root.textFontFamily
                    font.pixelSize: 15
                    clip: true
                    selectByMouse: true
                    text: ""

                    onTextChanged: {
                        if (root.query !== text)
                            root.query = text;
                        root.rebuildApplications();
                    }

                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Escape) {
                            root.closeRequested();
                            event.accepted = true;
                        } else if (root.launchFavoriteShortcut(event)) {
                            event.accepted = true;
                        } else if (root.appMode && event.key === Qt.Key_D && event.modifiers === Qt.ControlModifier
                                   && root.selectedIndex >= 0 && !event.isAutoRepeat) {
                            root.toggleFavorite(root.filteredApplications[root.selectedIndex]);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Right && text === "") {
                            root.moveSelection(1);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
                            root.moveSelection(1);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Left && text === "") {
                            root.moveSelection(-1);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
                            root.moveSelection(-1);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            root.launchSelected();
                            event.accepted = true;
                        }
                    }
                }

                Rectangle {
                    anchors.right: parent.right
                    anchors.rightMargin: 11
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.query !== ""
                    width: 28
                    height: 28
                    radius: width / 2
                    color: clearSearchArea.containsMouse ? Qt.alpha(StyleTokens.textPrimary, 0.18) : "transparent"
                    Accessible.role: Accessible.Button
                    Accessible.name: "検索をクリア"
                    Accessible.onPressAction: { searchInput.clear(); searchInput.forceActiveFocus(); }

                    Repeater {
                        model: [-45, 45]
                        Rectangle {
                            required property real modelData
                            anchors.centerIn: parent
                            width: 14; height: 1.6; radius: 1
                            rotation: modelData
                            color: clearSearchArea.containsMouse ? StyleTokens.textPrimary : StyleTokens.textSecondary
                        }
                    }

                    MouseArea {
                        id: clearSearchArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            searchInput.text = "";
                            searchInput.forceActiveFocus();
                        }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    z: -1
                    onClicked: searchInput.forceActiveFocus()
                }
            }

        }

        GridView {
            id: appGrid
            width: parent.width
            height: parent.height - y
            model: root.filteredApplications
            cellWidth: Math.max(1, width / Math.max(1, Math.floor(width / (root.appMode ? 124 : 205))))
            cellHeight: height
            flow: GridView.FlowTopToBottom
            clip: true
            interactive: !root.favoriteDragActive
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 1800
            keyNavigationEnabled: false

            delegate: Item {
                id: appDelegate
                required property var modelData
                required property int index

                readonly property var entry: modelData
                function centerX() {
                    return appCard.mapToItem(appGrid, appCard.width / 2, 0).x
                }
                function settleFrom(origin) {
                    slide.stop()
                    carry.x += origin - centerX()
                    if (Math.abs(carry.x) > 0.5) slide.start()
                    else carry.x = 0
                }
                // Translate the entire delegate so its hit target travels
                // with the visible card, including during rapid reordering.
                transform: Translate { id: carry }
                NumberAnimation {
                    id: slide
                    target: carry; property: "x"; to: 0
                    duration: Motion.morph; easing.type: Easing.OutCubic
                }
                Connections {
                    target: root
                    function onMotionChanged() {
                        if (!root.motion) { slide.stop(); carry.x = 0 }
                    }
                }
                readonly property bool selected: index === root.selectedIndex
                readonly property bool highlighted: selected || delegateHover.hovered
                readonly property bool favorite: root.isFavorite(entry)
                readonly property int favoriteNumber: root.favoriteShortcutNumber(entry)
                readonly property bool favoriteDraggable: root.canDragFavorite(entry, index)

                width: appGrid.cellWidth
                height: appGrid.cellHeight
                Accessible.role: Accessible.ListItem
                Accessible.name: entry.name || ""
                Accessible.description: !root.appMode ? entry.comment || "" : !favorite ? ""
                    : root.query === "" && favoriteNumber > 0 && favoriteNumber <= 9
                        ? "お気に入り、ショートカット " + favoriteNumber : "お気に入り"
                Accessible.selected: selected
                Accessible.onPressAction: root.launchApplication(entry)
                z: root.favoriteDragActive
                    && root.favoriteDragSourceId === String(entry.id) ? 10 : selected ? 2 : 0

                Rectangle {
                    id: appCard

                    z: 2
                    anchors.centerIn: parent
                    width: parent.width - 10
                    height: Math.min(148, Math.max(0, parent.height - 8))
                    radius: StyleTokens.radiusModule
                    color: appDelegate.selected || favoriteDrag.active ? StyleTokens.cardFillActive
                        : delegateHover.hovered ? Qt.alpha(StyleTokens.textPrimary, 0.18) : "transparent"
                    border.width: favoriteDrag.active ? 2 : appDelegate.selected ? 1 : 0
                    border.color: favoriteDrag.active ? StyleTokens.accent : Qt.alpha(StyleTokens.accent, 0.45)
                    scale: favoriteDrag.active ? 1.035 : appArea.pressed ? 0.97 : 1

                    Behavior on scale {
                        enabled: root.motion
                        NumberAnimation { duration: Motion.press; easing.type: Easing.OutCubic }
                    }

                    transform: [
                        Translate {
                            x: root.favoriteDragActive
                                && root.favoriteDragSourceId === String(appDelegate.entry.id)
                                ? root.favoriteDragVisualOffset() : 0
                        },
                        Translate {
                            x: root.favoriteShiftForIndex(appDelegate.index)

                            Behavior on x {
                                enabled: root.motion
                                NumberAnimation {
                                    duration: Motion.exit
                                    easing.type: Easing.OutCubic
                                }
                            }
                        }
                    ]

                    Item {
                        id: iconArea
                        anchors.top: parent.top
                        anchors.topMargin: root.appMode ? 19 : 10
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 76
                        height: 76

                        IconImage {
                            id: appIcon
                            anchors.centerIn: parent
                            width: 64
                            height: 64
                            source: appDelegate.entry.icon ? Quickshell.iconPath(appDelegate.entry.icon, true) : ""
                            asynchronous: true
                            mipmap: true
                        }

                        Text {
                            anchors.centerIn: parent
                            z: 100
                            visible: appIcon.source.toString() === ""
                            text: String(appDelegate.entry.name).charAt(0).toLocaleUpperCase()
                            color: StyleTokens.textPrimary
                            font.family: root.textFontFamily
                            font.pixelSize: 24
                            font.weight: Font.DemiBold
                        }

                        Text {
                            anchors.top: parent.top
                            anchors.topMargin: -2
                            anchors.left: parent.left
                            anchors.leftMargin: -10
                            visible: appDelegate.highlighted && root.query === "" && appDelegate.favoriteNumber > 0 && appDelegate.favoriteNumber <= 9
                            text: appDelegate.favoriteNumber
                            color: appDelegate.selected ? StyleTokens.textPrimary : StyleTokens.textSecondary
                            font.features: ({ "tnum": 1 })
                            font.family: root.textFontFamily
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                    }

                    Text {
                        anchors.top: iconArea.bottom
                        anchors.topMargin: 10
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width - 12
                        // The name disambiguates a search match or an unavailable app icon.
                        visible: !root.appMode || appDelegate.highlighted || root.query !== ""
                            || appIcon.source.toString() === "" || root.sharedIcons.has(appDelegate.entry.icon)
                        text: appDelegate.entry.name || ""
                        textFormat: Text.PlainText
                        color: StyleTokens.textPrimary
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        font.family: root.textFontFamily
                        font.pixelSize: 13
                        font.weight: appDelegate.selected ? Font.DemiBold : Font.Normal
                    }

                    Text {
                        anchors.top: iconArea.bottom
                        anchors.topMargin: 31
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width - 8
                        visible: !root.appMode
                        text: appDelegate.entry.comment || ""
                        textFormat: Text.PlainText
                        color: appDelegate.selected ? StyleTokens.textPrimary : StyleTokens.textSecondary
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        font.family: root.textFontFamily
                        font.pixelSize: 12
                    }

                    FavoriteStar {
                        visible: root.appMode
                        anchors.top: iconArea.top
                        anchors.topMargin: -12
                        anchors.right: iconArea.right
                        anchors.rightMargin: -16
                        active: appDelegate.favorite
                        revealed: appDelegate.highlighted
                        onToggleRequested: root.toggleFavorite(appDelegate.entry)
                    }
                }

                MouseArea {
                    id: appArea
                    z: 1
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    hoverEnabled: true
                    cursorShape: favoriteDrag.active ? Qt.ClosedHandCursor
                        : appDelegate.favoriteDraggable ? Qt.OpenHandCursor
                        : Qt.PointingHandCursor
                    onEntered: {
                        if (settlingFavorites.running || root.favoriteDragActive) return
                        root.selectedIndex = appDelegate.index;
                        appGrid.currentIndex = appDelegate.index;
                    }
                    onClicked: mouse => {
                        if (root.suppressedLaunchId === String(appDelegate.entry.id))
                            return;
                        if (mouse.button === Qt.RightButton)
                            root.toggleFavorite(appDelegate.entry);
                        else
                            root.launchApplication(appDelegate.entry);
                    }
                }

                HoverHandler {
                    id: delegateHover
                }

                DragHandler {
                    id: favoriteDrag

                    enabled: appDelegate.favoriteDraggable
                    target: null
                    acceptedButtons: Qt.LeftButton
                    xAxis.enabled: true
                    yAxis.enabled: false

                    onActiveChanged: {
                        if (active) {
                            root.beginFavoriteDrag(appDelegate.entry, appDelegate.index);
                            const point = appDelegate.mapToItem(
                                appGrid, centroid.position.x, centroid.position.y);
                            root.updateFavoriteDrag(activeTranslation.x, point.x);
                        } else if (root.favoriteDragSourceId === String(appDelegate.entry.id)) {
                            root.finishFavoriteDrag();
                        }
                    }
                    onActiveTranslationChanged: {
                        if (!active)
                            return;
                        const point = appDelegate.mapToItem(
                            appGrid, centroid.position.x, centroid.position.y);
                        root.updateFavoriteDrag(activeTranslation.x, point.x);
                    }
                }
            }

            Text {
                anchors.centerIn: parent
                visible: root.visibleApplicationCount === 0
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                elide: Text.ElideRight
                text: root.appMode
                    ? (root.query === "" ? "起動できるアプリがありません" : "「" + root.query + "」に一致するアプリがありません")
                    : "一致する候補がありません"
                color: StyleTokens.textSecondary
                font.family: root.textFontFamily
                font.pixelSize: 13
            }
        }
    }
}
