pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects

FocusScope {
    id: root
    focus: true
    required property var catalog
    signal chosen(string name)
    signal cancelled()

    readonly property var items: catalog.items
    readonly property var filtered: {
        const query = search.text.trim().toLowerCase().replace(/\s/g, "")
        return query ? items.filter(i => (i.name + " " + i.title).toLowerCase().replace(/\s/g, "").includes(query)) : items
    }
    property string selected: items.some(i => i.name === catalog.current) ? catalog.current : items[0].name
    readonly property var preview: items.find(i => i.name === selected) || items[0]
    readonly property int index: filtered.findIndex(i => i.name === selected)
    readonly property bool canChoose: index >= 0
    readonly property bool motion: Qt.styleHints.accessibility.motionPreference !== Qt.MotionPreference.ReducedMotion
    readonly property string typeface: "Adwaita Sans"
    readonly property color ink: preview.foreground
    readonly property color paper: preview.background
    readonly property color accent: preview.accent
    readonly property color secondary: Qt.tint(paper, Qt.alpha(ink, 0.77))
    readonly property bool narrow: width < 790
    readonly property int columns: narrow ? (width < 465 ? 3 : 4) : 8
    readonly property int gutter: narrow ? 16 : 24
    property date now: new Date()
    property real previewOrigin: 0.5
    property bool fromThumbnail: false
    function previewTile(tile, name) {
        const pos = tile.mapToItem(hero, tile.width / 2, tile.height / 2)
        previewOrigin = Math.max(0, Math.min(1, pos.x / Math.max(1, hero.width)))
        fromThumbnail = true
        selected = name
    }

    function accept() {
        if (canChoose) chosen(selected)
    }
    function moveBy(delta) {
        fromThumbnail = false
        const count = filtered.length
        if (count) selected = filtered[((index + delta) % count + count) % count].name
    }
    onFilteredChanged: {
        if (filtered.length && !filtered.some(i => i.name === selected))
            selected = filtered[0].name
    }
    onIndexChanged: if (index >= 0 && strip) strip.positionViewAtIndex(index, GridView.Contain)
    Timer { running: true; repeat: true; interval: 10000; onTriggered: root.now = new Date() }

    Keys.onPressed: event => {
        if (search.inputMethodComposing) return
        switch (event.key) {
        case Qt.Key_Escape: root.cancelled(); break
        case Qt.Key_Enter: case Qt.Key_Return: root.accept(); break
        case Qt.Key_Up: case Qt.Key_Left: root.moveBy(-1); break
        case Qt.Key_Down: case Qt.Key_Right: root.moveBy(1); break
        case Qt.Key_Home: if (filtered.length) selected = filtered[0].name; break
        case Qt.Key_End: if (filtered.length) selected = filtered[filtered.length - 1].name; break
        default:
            if (event.modifiers & (Qt.AltModifier | Qt.ControlModifier | Qt.MetaModifier)) return
            if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9 && !search.activeFocus) {
                const item = filtered[event.key - Qt.Key_1]
                if (item) selected = item.name
            } else if (event.text.length && event.text.charCodeAt(0) >= 32 && !search.activeFocus) {
                search.forceActiveFocus()
                search.text = event.text
                search.cursorPosition = search.text.length
            } else return
        }
        event.accepted = true
    }

    Rectangle {
        anchors.fill: parent
        color: "#8c040811"
        MouseArea { anchors.fill: parent; onClicked: root.cancelled() }
    }

    component MenuButton: AbstractButton {
        id: button
        property bool thumbnail: false
        hoverEnabled: true
        focusPolicy: Qt.StrongFocus
        scale: down && root.motion ? 0.96 : 1
        Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        Keys.onReturnPressed: thumbnail ? root.accept() : click()
        Keys.onEnterPressed: thumbnail ? root.accept() : click()
    }

    Rectangle {
        id: sheet
        objectName: "themeSheet"
        anchors.centerIn: parent
        width: Math.min(956, root.width - (root.narrow ? 24 : 64))
        height: hero.height + tools.height + strip.height + root.gutter
        radius: 22
        color: root.paper
        border.width: 1
        border.color: Qt.alpha(root.ink, 0.18)
        Behavior on color { enabled: root.motion; ColorAnimation { duration: 120 } }
        MouseArea { anchors.fill: parent }
        WheelHandler {
            onWheel: event => {
                const delta = event.angleDelta.y || event.angleDelta.x
                if (delta) root.moveBy(delta > 0 ? -1 : 1)
            }
        }

        Item {
            id: hero
            width: parent.width
            height: Math.max(100, Math.min(width * 0.52, root.height - tools.height - strip.height - root.gutter - 40))
            clip: true

            // Hold the last complete frame until the next wallpaper has decoded.
            Image {
                id: previous
                anchors.fill: parent
                sourceSize.width: Math.round(width * Screen.devicePixelRatio)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
            }
            Image {
                id: artwork
                // A mouse selection opens from the thumbnail's horizontal position.
                // Fast keyboard browsing stays still and always shows the last decoded image.
                property real zoom: 1
                transform: Scale {
                    origin.x: hero.width * root.previewOrigin
                    origin.y: hero.height
                    xScale: artwork.zoom; yScale: artwork.zoom
                }
                NumberAnimation {
                    id: settleArt; target: artwork; property: "zoom"
                    from: 1.065; to: 1; duration: 250; easing.type: Easing.OutCubic
                }
                objectName: "themeArtwork"
                anchors.fill: parent
                sourceSize.width: Math.round(width * Screen.devicePixelRatio)
                fillMode: Image.PreserveAspectCrop
                source: root.preview.image
                asynchronous: true
                cache: true
                onStatusChanged: {
                    if (status === Image.Ready) {
                        if (root.motion && root.fromThumbnail && previous.source.toString()) {
                            settleArt.restart()
                            dissolve.restart()
                        } else {
                            dissolve.stop()
                            settleArt.stop()
                            zoom = 1
                            opacity = 1
                            previous.source = source
                        }
                        root.fromThumbnail = false
                    }
                }
                NumberAnimation {
                    id: dissolve
                    target: artwork; property: "opacity"
                    from: 0; to: 1; duration: 155; easing.type: Easing.OutCubic
                    onFinished: if (artwork.status === Image.Ready) previous.source = artwork.source
                }
            }
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.alpha(root.paper, 0.55) }
                    GradientStop { position: 0.55; color: "transparent" }
                    GradientStop { position: 1; color: Qt.alpha(root.paper, 0.12) }
                }
            }
            Column {
                x: Math.round(parent.width * 0.063)
                y: Math.round(parent.height * 0.076)
                Text {
                    text: Qt.formatTime(root.now, "HH:mm")
                    color: root.ink
                    font.family: root.typeface
                    font.weight: Font.Light
                    font.pixelSize: Math.round(Math.min(hero.width * 0.103, hero.height * 0.23))
                    font.features: ({ "tnum": 1 })
                }
                Text {
                    x: 4
                    visible: hero.height >= 180
                    text: Qt.locale("ja_JP").toString(root.now, "M月d日 dddd")
                    color: root.ink
                    font.pixelSize: Math.max(12, Math.round(hero.width * 0.016))
                    font.weight: Font.DemiBold
                }
            }
            MenuButton {
                id: close
                objectName: "closeMenu"
                width: 36; height: 36
                anchors { top: parent.top; right: parent.right; margins: 16 }
                text: "閉じる"
                onClicked: root.cancelled()
                background: Rectangle {
                    radius: width / 2
                    color: Qt.alpha(root.paper, close.hovered ? 0.98 : 0.72)
                    border.color: close.visualFocus ? root.ink : Qt.alpha(root.ink, 0.19)
                    border.width: close.visualFocus ? 2 : 1
                    Repeater {
                        model: [-45, 45]
                        Rectangle {
                            required property int modelData
                            anchors.centerIn: parent
                            width: 15; height: 1.6; radius: 1
                            color: root.ink
                            rotation: modelData
                        }
                    }
                }
            }
            layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: mask
            }
        }
        Rectangle {
            id: mask
            width: hero.width; height: hero.height
            visible: false
            topLeftRadius: sheet.radius; topRightRadius: sheet.radius
            layer.enabled: true
        }

        Item {
            id: tools
            x: root.gutter; y: hero.height
            width: sheet.width - 2 * root.gutter
            height: root.narrow ? 116 : 88
            Row {
                anchors.left: parent.left
                y: root.narrow ? 12 : (parent.height - height) / 2
                spacing: 12
                Text {
                    objectName: "previewTitle"
                    text: root.preview.title
                    color: root.ink
                    font.family: root.typeface
                    font.pixelSize: root.narrow ? 22 : 26
                    font.weight: Font.DemiBold
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    width: Math.min(implicitWidth, root.narrow ? tools.width - 123 : tools.width - 540)
                }
                Text {
                    visible: !root.narrow && /[^\x00-\x7F]/.test(root.preview.title)
                    text: root.preview.name[0].toUpperCase() + root.preview.name.slice(1)
                    anchors.verticalCenter: parent.verticalCenter
                    color: root.secondary
                    font.family: root.typeface
                    font.pixelSize: 15
                }
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: root.narrow ? 0 : 9
                    spacing: 4
                    Repeater {
                        model: root.preview.colors.length
                        Rectangle {
                            required property int index
                            color: root.preview.colors[index]
                            Behavior on color { enabled: root.motion; ColorAnimation { duration: 155 } }
                            width: root.narrow ? 13 : 16; height: width; radius: width / 2
                            border.width: 1; border.color: Qt.alpha(root.ink, 0.14)
                        }
                    }
                }
            }
            TextField {
                id: search
                objectName: "themeSearch"
                Accessible.name: "テーマを検索"
                placeholderText: "テーマを検索"
                color: root.ink
                placeholderTextColor: root.secondary
                selectionColor: root.accent
                selectedTextColor: root.paper
                font.pixelSize: 14
                x: apply.x - width - 12
                y: apply.y
                height: 40
                width: root.narrow ? apply.x - 12 : Math.min(208, parent.width * 0.25)
                leftPadding: 37; rightPadding: clear.visible ? 36 : 12
                background: Rectangle {
                    radius: 12
                    color: Qt.alpha(root.ink, 0.065)
                    border.color: search.activeFocus ? root.accent : Qt.alpha(root.ink, search.hovered ? 0.38 : 0.15)
                    border.width: search.activeFocus ? 2 : 1
                    Rectangle {
                        x: 14; y: 13
                        width: 12; height: 12; radius: 6
                        color: "transparent"; border.width: 1.6; border.color: root.secondary
                        Rectangle { x: 9; y: 10; width: 6; height: 1.5; rotation: 45; color: root.secondary }
                    }
                }
                MenuButton {
                    id: clear
                    visible: search.text.length > 0
                    width: 34; height: 34
                    anchors { right: parent.right; rightMargin: 3; verticalCenter: parent.verticalCenter }
                    text: "検索をクリア"
                    contentItem: Text { text: "×"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; color: root.ink; font.pixelSize: 19 }
                    background: Rectangle { radius: 10; color: clear.hovered || clear.visualFocus ? Qt.alpha(root.ink, 0.14) : "transparent" }
                    onClicked: { search.clear(); search.forceActiveFocus() }
                }
                Keys.onUpPressed: root.moveBy(-1)
                Keys.onDownPressed: root.moveBy(1)
            }
            MenuButton {
                id: apply
                objectName: "applyTheme"
                anchors.right: parent.right
                y: root.narrow ? 60 : (parent.height - height) / 2
                width: 105; height: 40
                text: root.catalog.pick ? "選択" : "適用"
                enabled: root.canChoose
                opacity: enabled ? 1 : 0.46
                onClicked: root.accept()
                background: Rectangle {
                    radius: 12
                    color: apply.hovered ? Qt.tint(root.accent, Qt.alpha(root.ink, 0.26)) : root.accent
                    Rectangle {
                        anchors.fill: parent; anchors.margins: -4; radius: 16
                        visible: apply.visualFocus; color: "transparent"; border.width: 2; border.color: root.accent
                    }
                }
                contentItem: Text {
                    text: apply.text + "   ↵"
                    font.pixelSize: 15; font.weight: Font.DemiBold
                    color: root.paper; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                }
            }
        }

        GridView {
            id: strip
            objectName: "themeStrip"
            x: root.gutter - 5
            y: hero.height + tools.height
            width: sheet.width - x * 2
            cellWidth: width / root.columns
            cellHeight: Math.round(Math.min(110, cellWidth * 0.54 + 36))
            height: Math.min(cellHeight * Math.ceil(root.items.length / root.columns), Math.max(cellHeight, Math.floor((root.height - 275) / cellHeight) * cellHeight))
            clip: true
            model: root.filtered
            currentIndex: root.index
            focus: true
            activeFocusOnTab: true
            keyNavigationEnabled: false
            boundsBehavior: Flickable.StopAtBounds
            Accessible.name: "テーマ一覧"
            delegate: MenuButton {
                id: tile
                thumbnail: true
                required property var modelData
                readonly property bool selected: modelData.name === root.selected
                readonly property bool applied: modelData.name === root.catalog.current
                objectName: "preset-" + modelData.name
                text: modelData.title
                focusPolicy: Qt.NoFocus
                Accessible.name: text + (applied ? "、適用中" : "")
                Accessible.selected: selected
                width: strip.cellWidth; height: strip.cellHeight
                onClicked: { root.previewTile(tile, modelData.name); strip.forceActiveFocus() }
                onDoubleClicked: { root.selected = modelData.name; root.accept() }
                background: Item {
                    Rectangle {
                        x: 2; y: 1
                        width: parent.width - 4; height: parent.height - 30
                        radius: 11; color: "transparent"
                        border.width: tile.selected ? 2 : 1
                        border.color: tile.selected ? root.accent : tile.hovered ? root.secondary : "transparent"
                        Image {
                            anchors.fill: parent; anchors.margins: 4
                            asynchronous: true
                            source: tile.modelData.image
                            sourceSize.width: Math.round(width * Screen.devicePixelRatio * 1.25)
                            fillMode: Image.PreserveAspectCrop
                            opacity: tile.hovered || tile.selected ? 1 : 0.83
                            Behavior on opacity { enabled: root.motion; NumberAnimation { duration: 100 } }
                            layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
                            layer.effect: MultiEffect { maskEnabled: true; maskSource: thumbMask }
                        }
                        Rectangle {
                            id: thumbMask
                            anchors.fill: parent; anchors.margins: 4; radius: 7
                            visible: false; layer.enabled: true
                        }
                        Rectangle {
                            visible: tile.applied
                            width: 19; height: 19; radius: 10
                            anchors { right: parent.right; top: parent.top; margins: 8 }
                            color: "#ea111827"
                            Text { anchors.centerIn: parent; text: "✓"; color: "white"; font.pixelSize: 12; font.bold: true }
                        }
                    }
                    Text {
                        anchors { left: parent.left; right: parent.right; margins: 3; bottom: parent.bottom }
                        text: tile.text; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                        font.family: root.typeface; font.pixelSize: 13
                        font.weight: tile.selected ? Font.DemiBold : Font.Medium
                        color: tile.selected ? root.accent : root.secondary
                    }
                }
            }
        }
        Text {
            anchors.centerIn: strip
            visible: !root.canChoose
            text: "一致するテーマがありません"
            font.pixelSize: 15; color: root.secondary
        }
    }
}
