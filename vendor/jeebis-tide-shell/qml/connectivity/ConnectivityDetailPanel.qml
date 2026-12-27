pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import "ConnectionText.js" as ConnectionText
import IslandBackend
import "../common"

FocusScope {
    id: root

    required property real materialOpacity
    required property real frameWidth
    property var provider: null
    property string panelKind: "wifi"
    property string iconFontFamily: ""
    property string textFontFamily: ""
    property string heroFontFamily: textFontFamily
    property real presentationProgress: 1
    property point shift: Qt.point(0, 0)

    readonly property bool isWifi: panelKind === "wifi"
    readonly property bool isBluetooth: panelKind === "bluetooth"
    readonly property bool isRadio: isWifi || isBluetooth
    readonly property bool isOutput: panelKind === "audio" || panelKind === "video"
    readonly property var hub: provider?.activityHub
    readonly property var choices: {
        if (panelKind === "audio") return hub?.audioChoices
        if (panelKind === "video") return hub?.videoChoices
        if (panelKind === "awake") {
            const minutes = hub?.awake ? hub.awakeMinutes : 0
            return [
                {id: 0, label: "オフ", glyph: "\uf011", selected: minutes === 0},
                {id: 30, label: "30 分", glyph: "\uf017", selected: minutes === 30},
                {id: 60, label: "1 時間", glyph: "\uf017", selected: minutes === 60},
                {id: -1, label: "解除するまで", glyph: "\uf0f4", selected: minutes === -1}
            ]
        }
        if (panelKind === "capture") return [
            {id: "region", label: "範囲を選択", glyph: "\uf125"},
            {id: "window", label: "ウィンドウ", glyph: "\uf2d0"},
            {id: "screen", label: "画面全体", glyph: "\uf108"}
        ]
        return null
    }
    readonly property string title: ({"wifi": "Wi-Fi", "bluetooth": "Bluetooth",
        "audio": "音声出力", "video": "画面出力", "awake": "点灯維持", "capture": "画面撮影"})[panelKind] || ""
    onPanelKindChanged: {
        contentFlick.cancelFlick()
        contentFlick.contentY = 0
    }
    readonly property var bluetoothDevices: isBluetooth && provider ? provider.bluetoothDeviceValues || [] : []
    readonly property var bluetoothConnectedDevices: bluetoothDevicesForSection("connected")
    readonly property var bluetoothPairedDevices: bluetoothDevicesForSection("paired")
    readonly property var bluetoothAvailableDevices: bluetoothDevicesForSection("available")
    readonly property int bluetoothDeviceCount: bluetoothConnectedDevices.length
        + bluetoothPairedDevices.length
        + bluetoothAvailableDevices.length
    readonly property bool bluetoothScanning: provider && provider.bluetoothAdapter
        ? provider.bluetoothAdapter.discovering
        : !!(provider && provider.bluetoothListRunning)

    function safeString(value) {
        return value === undefined || value === null ? "" : String(value);
    }

    function wifiEntryVisible(connected) {
        if (!root.provider) return false;
        return !(connected && root.provider.wifiEnabled && safeString(root.provider.wifiCurrentSsid).length > 0);
    }

    function bluetoothDeviceVisible(device, section) {
        return root.provider && root.provider.bluetoothDeviceMatchesSection
            ? root.provider.bluetoothDeviceMatchesSection(device, section)
            : false;
    }

    function bluetoothDevicesForSection(section) {
        const devices = root.bluetoothDevices || [];
        const filtered = [];

        for (let index = 0; index < devices.length; index++) {
            const device = devices[index];
            if (root.bluetoothDeviceVisible(device, section))
                filtered.push(device);
        }

        filtered.sort(function(left, right) {
            const leftNamed = root.provider && root.provider.bluetoothDeviceHasFriendlyName
                ? root.provider.bluetoothDeviceHasFriendlyName(left)
                : false;
            const rightNamed = root.provider && root.provider.bluetoothDeviceHasFriendlyName
                ? root.provider.bluetoothDeviceHasFriendlyName(right)
                : false;
            if (leftNamed !== rightNamed)
                return leftNamed ? -1 : 1;

            const leftName = root.provider && root.provider.bluetoothDeviceName
                ? root.provider.bluetoothDeviceName(left)
                : "";
            const rightName = root.provider && root.provider.bluetoothDeviceName
                ? root.provider.bluetoothDeviceName(right)
                : "";
            return leftName.localeCompare(rightName);
        });

        return filtered;
    }

    readonly property bool available: isRadio && !!provider && (isWifi
        ? provider.wifiSupported && provider.wifiAvailable : provider.bluetoothAvailable)
    readonly property bool radioOn: available && (isWifi ? provider.wifiEnabled : provider.bluetoothEnabled)
    readonly property bool scanning: radioOn && (isWifi ? provider.wifiListRunning : bluetoothScanning)
    readonly property bool passwordNeeded: isWifi && !!provider && provider.wifiPendingPasswordSsid.length > 0
    readonly property bool pairing: isBluetooth && !!provider && provider.bluetoothPairingActive
    readonly property bool inputNeeded: passwordNeeded || (pairing && provider.bluetoothPairingRequiresInput)
    readonly property bool confirmationNeeded: pairing && provider.bluetoothPairingRequiresConfirmation
    readonly property bool numeric: pairing && provider.bluetoothPairingNumericInput
    readonly property var pairingAgent: pairing ? provider.bluetoothPairingAgent : null
    readonly property string serviceMessage: !provider || !isRadio ? "" : isWifi
        ? provider.wifiAvailabilityMessage : provider.bluetoothAvailabilityMessage
    readonly property string errorMessage: !provider || !isRadio ? "" : isWifi
        ? provider.wifiError : provider.bluetoothError
    readonly property string infoMessage: {
        if (!provider || !isRadio || errorMessage || serviceMessage || passwordNeeded || pairing) return "";
        const message = isWifi ? provider.wifiInfoMessage : provider.bluetoothInfoMessage;
        if (message === "Scanning for nearby devices...") return "";
        return message;
    }

    function reveal(item) {
        const top = item.mapToItem(contentColumn, 0, 0).y;
        if (top < contentFlick.contentY)
            contentFlick.contentY = top;
        else if (top + item.height > contentFlick.contentY + contentFlick.height)
            contentFlick.contentY = top + item.height - contentFlick.height;
    }

    function enterPanel() {
        if (!visible || !enabled || !provider) return;
        if (choices && choiceRows.count) {
            const selected = choices.findIndex(row => row.selected)
            const row = choiceRows.itemAt(Math.max(0, selected))
            if (row) {
                row.forceActiveFocus(Qt.TabFocusReason)
                return
            }
        }
        if (inputNeeded) secretField.forceActiveFocus();
        else if (confirmationNeeded) cancelButton.forceActiveFocus(Qt.TabFocusReason);
        else if (scanButton.visible && scanButton.enabled) scanButton.forceActiveFocus(Qt.TabFocusReason);
        else forceActiveFocus(Qt.TabFocusReason);
    }

    function submitPrompt() {
        if (passwordNeeded) provider.submitWifiPassword();
        else if (confirmationNeeded) provider.confirmBluetoothPairing();
        else if (inputNeeded) provider.submitBluetoothPairingSecret();
    }

    function cancelPrompt() {
        if (passwordNeeded) provider.clearWifiPrompt();
        else if (pairing) provider.cancelBluetoothPairing();
    }

    onInputNeededChanged: if (inputNeeded || activeFocus) promptFocusTimer.restart()
    onConfirmationNeededChanged: if (confirmationNeeded || activeFocus) promptFocusTimer.restart()
    Timer {
        id: promptFocusTimer
        interval: 0
        onTriggered: if (root.activeFocus || root.inputNeeded || root.confirmationNeeded) root.enterPanel()
    }

    // Escape unwinds the current prompt, hints or panel before the window.
    Keys.onShortcutOverride: event => {
        if (event.key === Qt.Key_Escape) event.accepted = true
    }
    Keys.onPressed: event => {
        if (!provider) return;
        if (event.key === Qt.Key_Escape) {
            if (passwordNeeded || pairing) cancelPrompt()
            else provider.back()
            event.accepted = true
            return
        }
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab
                || event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
            const forward = event.key !== Qt.Key_Up && event.key !== Qt.Key_Backtab
                && !(event.modifiers & Qt.ShiftModifier);
            const target = (Window.activeFocusItem || root).nextItemInFocusChain(forward);
            let ancestor = target;
            while (ancestor && ancestor !== root) ancestor = ancestor.parent;
            if (ancestor) target.forceActiveFocus(forward ? Qt.TabFocusReason : Qt.BacktabFocusReason);
            else if (!passwordNeeded && !pairing) provider.closeDetail()
            event.accepted = true;
        } else if (!secretField.activeFocus && !pairing && !passwordNeeded) {
            if (event.key === Qt.Key_Right && !provider.keyboardHintsVisible) {
                provider.closeDetail()
                event.accepted = true
            } else if (event.key === Qt.Key_F || provider.keyboardHintsVisible) {
                provider.handleKeyboard(event)
            }
        }
    }

    component DetailLabel: Text {
        width: parent.width
        textFormat: Text.PlainText
        font.family: root.textFontFamily
        font.pixelSize: 12
        color: StyleTokens.textSecondary
        wrapMode: Text.Wrap
    }

    component DetailButton: Button {
        id: button
        property bool primary: false
        property string glyph: ""
        readonly property bool iconOnly: glyph !== "" && !hovered && !activeFocus
        width: iconOnly ? height : Math.max(64, label.implicitWidth + 24)
        height: 34
        padding: 0
        focusPolicy: Qt.TabFocus
        hoverEnabled: true
        Accessible.name: text
        Keys.onReturnPressed: event => { if (!event.isAutoRepeat) click(); }
        Keys.onEnterPressed: event => { if (!event.isAutoRepeat) click(); }
        HoverHandler { cursorShape: button.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
        background: Rectangle {
            radius: height / 2
            color: button.primary ? (button.down ? StyleTokens.accentPressed : StyleTokens.accent)
                : Qt.alpha(StyleTokens.textPrimary, button.down ? 0.24 : button.hovered ? 0.18 : 0.10)
            border.color: button.primary ? StyleTokens.textPrimary : StyleTokens.accent
            border.width: button.activeFocus ? 2 : 0
        }
        contentItem: Text {
            id: label
            text: button.iconOnly ? button.glyph : button.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.family: button.iconOnly ? root.iconFontFamily : root.textFontFamily
            font.pixelSize: button.iconOnly ? 14 : 12
            font.weight: Font.DemiBold
            color: button.primary ? StyleTokens.onAccent : StyleTokens.textPrimary
        }
    }

    GlassSurface {
        materialOpacity: root.materialOpacity
        frameWidth: root.frameWidth
        anchors.fill: parent
    }

    Item {
        anchors.fill: parent
        anchors.margins: 16
        opacity: (0.45 + root.presentationProgress * 0.55) * (1 - Math.min(0.65, Math.hypot(root.shift.x, root.shift.y) / 30))
        transform: Translate { x: root.shift.x; y: root.shift.y }

        Item {
            id: headerRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 36

            Item {
                id: routeMark
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 24; height: 24
                Accessible.ignored: true
                WifiStrength {
                    anchors.fill: parent
                    ink: StyleTokens.textPrimary; strength: -1
                    visible: root.isWifi
                    activation: root.radioOn ? 1 : 0
                    scanning: root.scanning
                }
                ControlGlyph {
                    anchors.fill: parent
                    ink: StyleTokens.textPrimary
                    visible: !root.isWifi && !root.isOutput
                    symbol: root.panelKind
                    amount: root.radioOn || root.hub?.awake ? 1 : 0
                    expansion: 1
                }
                Text {
                    anchors.centerIn: parent
                    visible: root.isOutput
                    text: root.panelKind === "audio" ? "\uf025" : "\uf108"
                    font.family: root.iconFontFamily
                    font.pixelSize: 18
                    color: StyleTokens.textPrimary
                }
            }
            Text {
                anchors.left: routeMark.right
                anchors.leftMargin: 8
                anchors.right: scanButton.visible ? scanButton.left : parent.right
                anchors.rightMargin: 6
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
                text: root.title
                color: StyleTokens.textPrimary
                font.pixelSize: 17
                font.family: root.heroFontFamily
                font.weight: Font.Bold
            }

            DetailButton {
                id: scanButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: root.isOutput || root.available
                enabled: !!root.provider && (root.isOutput || (root.isWifi
                    ? !root.provider.wifiBusy && !root.scanning : !root.provider.bluetoothBusy))
                text: root.isOutput ? "再検索" : !root.radioOn ? "オンにする" : root.isWifi ? (root.scanning ? "検索中…" : "再検索")
                    : root.scanning ? "検索を停止" : "検索"
                primary: root.scanning
                glyph: root.isOutput ? "\uf021" : !root.radioOn ? "\uf011" : root.scanning && root.isBluetooth ? "\uf04d"
                    : root.isWifi ? "\uf021" : "\uf002"
                onClicked: {
                    if (root.isOutput) {
                        root.hub?.send({op: "outputs", kind: root.panelKind})
                    } else if (root.isWifi) {
                        if (root.radioOn) root.provider.requestWifiListRefresh(true);
                        else root.provider.toggleWifiEnabled();
                    } else if (root.radioOn) root.provider.toggleBluetoothScan();
                    else root.provider.toggleBluetoothEnabled();
                }
            }
        }

        Flickable {
            id: contentFlick
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: headerRow.bottom
            anchors.topMargin: 12
            anchors.bottom: parent.bottom
            clip: true
            contentWidth: width
            contentHeight: contentColumn.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded; width: 4 }

            Column {
                id: contentColumn
                width: contentFlick.width
                spacing: 8

                DetailLabel {
                    visible: text.length > 0
                    text: ConnectionText.message(root.errorMessage || root.serviceMessage || root.infoMessage)
                    color: root.errorMessage ? StyleTokens.error : StyleTokens.textSecondary
                }

                Rectangle {
                    id: prompt
                    width: parent.width
                    height: promptContent.implicitHeight + 24
                    radius: StyleTokens.radiusPrompt
                    color: Qt.alpha(StyleTokens.textPrimary, 0.10)
                    visible: root.passwordNeeded || root.pairing
                    onVisibleChanged: if (visible) contentFlick.contentY = 0

                    Column {
                        id: promptContent
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 12
                        spacing: 8

                        DetailLabel {
                            text: root.passwordNeeded ? root.provider.wifiPendingPasswordSsid
                                : root.pairingAgent ? (root.pairingAgent.deviceName || "Bluetooth 機器") : ""
                            color: StyleTokens.textPrimary
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                        DetailLabel {
                            visible: root.pairing
                            text: ConnectionText.pairingMessage(root.pairingAgent)
                        }
                        TextField {
                            id: secretField
                            width: parent.width
                            height: 38
                            visible: root.inputNeeded
                            Accessible.name: placeholderText
                            placeholderText: root.passwordNeeded ? "パスワード" : root.numeric ? "6桁のパスキー" : "PIN"
                            placeholderTextColor: StyleTokens.textSecondary
                            color: StyleTokens.textPrimary
                            selectionColor: StyleTokens.accent
                            selectedTextColor: StyleTokens.onAccent
                            font.family: root.textFontFamily
                            font.pixelSize: 13
                            leftPadding: 12
                            rightPadding: 12
                            selectByMouse: true
                            echoMode: root.passwordNeeded ? TextInput.Password : TextInput.Normal
                            inputMethodHints: root.passwordNeeded ? Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                                : root.numeric ? Qt.ImhDigitsOnly : Qt.ImhNoPredictiveText
                            maximumLength: root.passwordNeeded ? 32767 : root.numeric ? 6 : 16
                            text: root.passwordNeeded ? root.provider.wifiPendingPasswordValue
                                : root.inputNeeded ? root.provider.bluetoothPendingSecretValue : ""
                            onTextEdited: {
                                if (root.passwordNeeded) root.provider.wifiPendingPasswordValue = text;
                                else if (root.inputNeeded) root.provider.bluetoothPendingSecretValue = text;
                            }
                            onAccepted: root.submitPrompt()
                            background: Rectangle {
                                radius: StyleTokens.radiusButton
                                color: Qt.alpha(StyleTokens.input, 0.65)
                                border.color: secretField.activeFocus ? StyleTokens.accent : StyleTokens.inputBorder
                                border.width: secretField.activeFocus ? 2 : 1
                            }
                        }
                        Row {
                            anchors.right: parent.right
                            visible: root.inputNeeded || root.confirmationNeeded
                            spacing: 8
                            DetailButton {
                                id: cancelButton
                                text: "キャンセル"
                                onClicked: root.cancelPrompt()
                            }
                            DetailButton {
                                text: root.passwordNeeded ? "接続" : root.confirmationNeeded ? "許可" : "ペアリング"
                                primary: true
                                onClicked: root.submitPrompt()
                            }
                        }
                    }
                }

                DetailLabel {
                    visible: root.isOutput && !choiceRows.count
                    text: root.hub?.errorText || (root.choices ? "出力先がありません" : "読み込み中…")
                }

                Repeater {
                    id: choiceRows
                    model: root.choices ?? []
                    // A refresh or an expired timer can replace the focused row.
                    onItemAdded: if (root.enabled) choiceFocus.restart()
                    delegate: ConnectionRow {
                        required property var modelData
                        width: contentColumn.width
                        iconFontFamily: root.iconFontFamily
                        textFontFamily: root.textFontFamily
                        glyph: modelData.glyph || (root.panelKind === "audio" ? "\uf025" : "\uf108")
                        text: modelData.label || modelData.id
                        current: !!modelData.selected
                        Accessible.selected: current
                        actionName: current ? "選択中" : ({"audio": "出力先に設定", "video": "ウィンドウを移動",
                            "awake": "点灯維持を設定", "capture": "撮影"})[root.panelKind] || ""
                        onClicked: root.provider.chooseDetail(root.panelKind, modelData.id)
                        onRevealRequested: root.reveal(this)
                    }
                }
                Timer {
                    id: choiceFocus
                    interval: 0
                    onTriggered: if (root.enabled && choiceRows.count) root.enterPanel()
                }

                ConnectionRow {
                    id: currentWifi
                    width: parent.width
                    visible: root.isWifi && root.radioOn && root.provider.wifiCurrentSsid.length > 0
                    enabled: !!root.provider && !root.provider.wifiBusy
                    current: true
                    iconFontFamily: root.iconFontFamily
                    textFontFamily: root.textFontFamily
                    wifi: true
                    text: root.provider ? root.provider.wifiCurrentSsid : ""
                    subtitle: strength >= 0 ? "接続中  ·  " + strength + "%" : "接続中"
                    actionText: "切断"
                    onClicked: root.provider.disconnectWifi()
                    onRevealRequested: root.reveal(this)
                }

                DetailLabel {
                    visible: root.available && !root.radioOn
                    text: root.isWifi ? "Wi-Fi はオフです" : "Bluetooth はオフです"
                }

                DetailLabel {
                    visible: root.radioOn && (root.scanning || (!root.isWifi && !root.bluetoothDeviceCount)
                        || (root.isWifi && !networks.count && !root.provider.wifiCurrentSsid))
                    text: root.scanning ? (root.isWifi ? "周辺のネットワークを検索中…" : "周辺の機器を検索中…")
                        : root.isWifi ? "ネットワークが見つかりません。再検索してください。"
                        : "機器が見つかりません。ペアリングモードにして再検索してください。"
                }

                Repeater {
                    id: networks
                    model: root.isWifi && root.radioOn ? root.provider.wifiNetworks : null
                    delegate: ConnectionRow {
                        id: network
                        required property var model
                        width: contentColumn.width
                        visible: root.wifiEntryVisible(model.connected)
                        enabled: !!root.provider && !root.provider.wifiBusy
                        current: model.connected
                        locked: model.secure
                        iconFontFamily: root.iconFontFamily
                        textFontFamily: root.textFontFamily
                        wifi: true
                        strength: model.signal
                        saved: model.savedConnection
                        // The connected entry is already shown above the list.
                        Binding {
                            target: currentWifi
                            property: "strength"
                            when: network.current && network.model.ssid === currentWifi.text
                            value: network.strength
                        }
                        text: model.ssid ? model.displayName : "非公開ネットワーク"
                        subtitle: model.connected ? "接続中" : (model.savedConnection ? "保存済み  ·  " : "")
                            + (model.secure ? "保護あり" : "保護なし")
                        actionText: model.signal >= 0 ? model.signal + "%" : ""
                        actionName: "接続" + (actionText ? "、電波強度 " + actionText : "")
                        onRevealRequested: root.reveal(this)
                        onClicked: root.provider.connectWifiNetwork({
                            ssid: model.ssid, type: model.type, secure: model.secure,
                            savedConnection: model.savedConnection, connected: model.connected
                        })
                    }
                }

                Repeater {
                    model: root.isBluetooth && root.radioOn ? [
                        { section: "connected", label: "接続中", devices: root.bluetoothConnectedDevices },
                        { section: "paired", label: "ペアリング済み", devices: root.bluetoothPairedDevices },
                        { section: "available", label: "周辺の機器", devices: root.bluetoothAvailableDevices }
                    ] : []
                    delegate: Column {
                        id: group
                        required property var modelData
                        width: contentColumn.width
                        visible: modelData.devices.length > 0
                        spacing: 4
                        DetailLabel {
                            topPadding: 4
                            leftPadding: 4
                            text: group.modelData.label
                            font.weight: Font.DemiBold
                        }
                        Repeater {
                            model: group.modelData.devices
                            delegate: BluetoothDeviceRow {
                                required property var modelData
                                width: group.width
                                provider: root.provider
                                device: modelData
                                section: group.modelData.section
                                iconFontFamily: root.iconFontFamily
                                textFontFamily: root.textFontFamily
                                onRevealRequested: root.reveal(this)
                            }
                        }
                    }
                }
            }
        }
    }
}
