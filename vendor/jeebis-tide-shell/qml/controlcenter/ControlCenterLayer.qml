import QtQuick
import "../common/Motion.js" as Motion
import "../common"
import QtQuick.Controls
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import IslandBackend
import "../common/BluetoothFormatting.js" as BluetoothFormatting
import "SpatialSelection.js" as SpatialSelection
import "../island"

Item {
    id: controlCenter

    readonly property alias weatherItem: weatherSymbol
    readonly property alias dateItem: dateLabel
    readonly property alias coverItem: cover
    property bool transferringWeather: false
    property bool transferringDate: false
    property bool transferringCover: false

    signal focusModeChanged(bool enabled)
    signal nightLightModeChanged(bool enabled)
    signal requestNotification(string appName, string summary, string body)
    signal weatherRequested()
    signal calendarRequested()
    signal lockRequested()
    signal timerRequested()
    signal dismissRequested()
    property var activityHub: null
    property var player: null
    property string coverUrl: ""
    signal playerRequested()
    signal previousRequested()
    readonly property bool reduceMotion: Qt.styleHints.accessibility.motionPreference === Qt.MotionPreference.ReducedMotion
    readonly property real panelHeight: powerViewActive ? 150 : mainContent.implicitHeight + 32
    onPowerViewActiveChanged: {
        if (!powerViewActive) powerConfirmation = ""
        keyboardHintsVisible = false
        if (powerViewActive) {
            closeDetail()
            if (batteryDrawerOpen) setBatteryDrawerOpen(false)
        }
    }

    readonly property var userConfig: UserConfig

    property var weatherService: null
    property bool showCondition: false
    property string iconFontFamily: userConfig.iconFontFamily
    property string textFontFamily: userConfig.textFontFamily
    property string heroFontFamily: userConfig.heroFontFamily
    // Pointer capture, unlike a step from a key or wheel, previews the
    // desktop. Reverse one timeline in place even on a very short drag.
    readonly property bool previewBrightness: showCondition && !powerViewActive && brightnessCard.available && brightnessCard.pressed
    property real surround: previewBrightness ? 0 : 1
    Behavior on surround {
        enabled: !controlCenter.reduceMotion
        NumberAnimation { duration: controlCenter.previewBrightness ? 220 : 320 }
    }
    function smoothPhase(value) {
        const t = Math.max(0, Math.min(1, value))
        return t * t * (3 - 2 * t)
    }
    readonly property real backdropOpacity: smoothPhase(surround / 0.68)
    readonly property real neighborsOpacity: smoothPhase((surround - 0.25) / 0.75)
    onPreviewBrightnessChanged: if (previewBrightness) {
        keyboardHintsVisible = false
        keyboardNavigating = false
    }

    property string currentTime: "00:00"
    property string currentDateLabel: ""
    property int batteryCapacity: -1
    property bool isCharging: false
    property real volumeLevel: -1
    property bool volumeMuted: false
    property real brightnessLevel: -1
    property int sliderIntroDelay: 0
    property int currentWorkspace: 1
    property string currentTrack: ""
    property string currentArtist: ""

    property real localVolume: 0.5
    property real localBrightness: 0.5
    property real displayedVolume: 0.5
    property real displayedBrightness: 0.5
    property real pendingVolume: 0.5
    property real lastAppliedVolume: -1
    property bool volumeSetterRunning: false
    property bool sliderIntroPending: false
    property string detailKind: ""
    readonly property bool wifiPanelOpen: detailKind === "wifi"
    readonly property bool bluetoothPanelOpen: detailKind === "bluetooth"
    property bool powerViewActive: false
    property bool keyboardHintsVisible: false
    property bool keyboardNavigating: false
    readonly property Item keyboardTarget: keyboardFocusRing.target ?? null
    HoverHandler {
        onPointChanged: controlCenter.keyboardNavigating = false
    }
    property int keyboardSelection: 0
    property string powerConfirmation: ""
    property int powerSelection: 0
    focus: showCondition
    activeFocusOnTab: true
    property bool batteryDrawerOpen: false
    property real batteryDrawerProgress: 0
    property bool batteryDrawerSettling: false
    readonly property bool batteryDrawerMoving: batteryDrawerSettling
        || batteryDrawerProgressAnimation.running
    property bool batteryModeBusy: false
    property bool batteryModeStateRunning: false
    property bool batteryModeSetterRunning: false
    property bool batteryTlpAvailable: false
    property bool batteryTlpChecked: false
    property int batteryModeIndex: 1
    property int batteryModeAppliedIndex: 1
    property int batteryModePendingIndex: 1
    property string batteryModeInfoMessage: ""
    property string batteryModeError: ""
    property string batteryModeLastCommandOutput: ""
    property int batteryModeRefreshPollsRemaining: 0
    property bool nightLightEnabled: false
    property bool nightLightBusy: false
    property int nightLightTemperature: 4500
    readonly property bool hyprlandNightLight: CompositorBackend.compositor === "hyprland"
    readonly property bool focusEnabled: !!activityHub?.silent

    property string wifiLocalInfoMessage: ""
    property string wifiLocalError: ""
    property string wifiPendingPasswordSsid: ""
    property string wifiPendingPasswordValue: ""

    property string bluetoothInfoMessage: ""
    property string bluetoothError: ""
    property string bluetoothPairAndConnectPath: ""
    property string bluetoothPendingSecretValue: ""
    readonly property var wifiController: WifiController
    readonly property var bluetoothPairingAgent: BluetoothPairingAgent
    readonly property var wifiNetworks: wifiController ? wifiController.networks : null

    readonly property color panelColor: StyleTokens.panel
    readonly property color moduleColor: StyleTokens.module
    readonly property color moduleHover: StyleTokens.moduleHover
    readonly property color trackColor: StyleTokens.track
    readonly property color textPrimary: StyleTokens.textPrimary
    readonly property color textSecondary: StyleTokens.textSecondary
    readonly property color cardAccent: StyleTokens.accent
    readonly property color cardAccentPressed: StyleTokens.accentPressed
    readonly property color cardFillActive: StyleTokens.cardFillActive
    readonly property color cardFillHover: StyleTokens.cardFillHover
    readonly property color buttonFill: StyleTokens.buttonFill
    readonly property color buttonFillHover: StyleTokens.buttonFillHover
    readonly property color buttonFillPressed: StyleTokens.buttonFillPressed
    readonly property string bluetoothGlyph: ""
    readonly property string chargingIconGlyph: "\uf0e7"
    readonly property string nightLightGlyph: "\uf186"
    readonly property real profileCardHeight: batteryCapacity >= 0 && tlpControlsEnabled ? 75 : 0
    readonly property bool bluetoothAvailable: !!bluetoothAdapter
    readonly property var bluetoothAdapter: Bluetooth.defaultAdapter
    readonly property var bluetoothDeviceValues: bluetoothAdapter ? bluetoothAdapter.devices.values : []
    readonly property bool wifiSupported: wifiController ? wifiController.supported : false
    readonly property bool wifiReadOnly: wifiController ? wifiController.readOnly : true
    readonly property bool wifiAvailable: wifiController ? wifiController.available : false
    readonly property bool wifiEnabled: wifiController ? wifiController.enabled : false
    readonly property bool wifiBusy: wifiController ? wifiController.busy : false
    readonly property bool wifiListRunning: wifiController ? wifiController.scanning : false
    readonly property string wifiCurrentSsid: wifiController ? wifiController.currentSsid : ""
    readonly property string wifiInfoMessage: wifiLocalInfoMessage.length > 0
        ? wifiLocalInfoMessage
        : (wifiController ? wifiController.infoMessage : "")
    readonly property string wifiError: wifiLocalError.length > 0
        ? wifiLocalError
        : (wifiController ? wifiController.errorMessage : "")
    readonly property string wifiUnsupportedReason: wifiController ? wifiController.unsupportedReason : ""
    readonly property string wifiAvailabilityMessage: {
        if (wifiUnsupportedReason.length > 0) return wifiUnsupportedReason;
        if (wifiSupported && !wifiAvailable) return "No Wi-Fi device is available.";
        return "";
    }
    readonly property bool bluetoothEnabled: bluetoothAdapter ? bluetoothAdapter.enabled : false
    readonly property bool bluetoothBusy: bluetoothAdapter
        ? bluetoothAdapter.state === BluetoothAdapterState.Enabling
            || bluetoothAdapter.state === BluetoothAdapterState.Disabling
        : false
    readonly property bool bluetoothPairingActive: bluetoothPairingAgent ? bluetoothPairingAgent.requestActive : false
    readonly property bool bluetoothPairingRequiresInput: bluetoothPairingAgent ? bluetoothPairingAgent.requestRequiresInput : false
    readonly property bool bluetoothPairingNumericInput: bluetoothPairingAgent ? bluetoothPairingAgent.requestNumericInput : false
    readonly property bool bluetoothPairingRequiresConfirmation: bluetoothPairingAgent ? bluetoothPairingAgent.requestRequiresConfirmation : false
    readonly property string bluetoothPairingTitle: bluetoothPairingAgent ? bluetoothPairingAgent.promptTitle : ""
    readonly property string bluetoothPairingMessage: bluetoothPairingAgent ? bluetoothPairingAgent.promptMessage : ""
    readonly property string bluetoothPairingDisplayedCode: bluetoothPairingAgent ? bluetoothPairingAgent.displayedCode : ""
    readonly property bool hasConnectivityPrompt: wifiPendingPasswordSsid.length > 0 || bluetoothPairingActive
    readonly property bool anyConnectivityPanelOpen: detailKind !== ""
    readonly property string wifiStatusText: wifiController ? wifiController.statusText : "Unavailable"
    readonly property string bluetoothStatusText: buildBluetoothStatusText()
    readonly property string bluetoothAvailabilityMessage: bluetoothAvailable ? "" : "No Bluetooth adapter is available."
    readonly property string batteryModeStatusText: buildBatteryModeStatusText()
    readonly property string powerDriver: {
        const d = trimString(userConfig.powerProfileDriver);
        return d.length > 0 ? d : "auto";
    }
    readonly property bool tlpControlsEnabled: {
        if (powerDriver === "disabled" || powerDriver === "none") return false;
        if (powerDriver === "powerprofilesctl") return true;
        if (powerDriver === "tlp") return trimString(userConfig.tlpPermissionMode) !== "skip";
        return true;
    }

    function clamp01(value) {
        return Math.max(0, Math.min(1, value));
    }

    function trimString(value) {
        if (value === undefined || value === null) return "";
        return String(value).trim();
    }

    function batteryModeLabel(index) {
        if (index <= 0) return "省電力";
        if (index >= 2) return "高性能";
        return "バランス";
    }

    function batteryModeCommand(index) {
        if (index <= 0) return "power-saver";
        if (index >= 2) return "performance";
        return "balanced";
    }

    function batteryModeIndexForCommand(command) {
        const normalized = trimString(command).toLowerCase();
        if (normalized === "power-saver" || normalized === "bat") return 0;
        if (normalized === "performance" || normalized === "ac") return 2;
        return 1;
    }

    function setBatteryModeVisualIndex(index, animate) {
        const nextIndex = Math.max(0, Math.min(2, index));
        batteryModeIndex = nextIndex;
    }

    function setBatteryDrawerOpen(open) {
        const nextOpen = !!open;
        if (nextOpen) closeDetail()
        batteryDrawerOpen = nextOpen;
        batteryDrawerSettling = true;
        batteryDrawerProgress = nextOpen ? 1 : 0;
        batteryDrawerSettleTimer.restart();
        if (nextOpen && tlpControlsEnabled && !batteryTlpChecked)
            refreshBatteryModeState();
    }

    function toggleBatteryDrawer() {
        setBatteryDrawerOpen(!batteryDrawerOpen);
    }

    function refreshBatteryModeState() {
        if (batteryModeStateRunning)
            return;

        batteryModeStateRunning = true;
        SystemServices.requestPowerProfileState(controlCenter.powerDriver);
    }

    function applyBatteryModeState(available, profile, output, errorString) {
        batteryModeStateRunning = false;
        batteryTlpChecked = true;
        batteryTlpAvailable = !!available;

        if (!batteryTlpAvailable) {
            batteryModeBusy = false;
            batteryModeError = trimString(errorString).length > 0 ? errorString : "Power service not available.";
            setBatteryModeVisualIndex(batteryModeAppliedIndex, true);
            return;
        }

        if (batteryModeError && !batteryModeBusy && batteryModeRefreshPollsRemaining === 0)
            batteryModeError = "";

        let resolvedProfile = trimString(profile);
        if (resolvedProfile.length === 0) {
            const profileMatch = String(output || "").match(/TLP profile\s*=\s*([a-z-]+)/i);
            if (profileMatch)
                resolvedProfile = profileMatch[1];
        }

        if (resolvedProfile.length > 0) {
            const nextIndex = batteryModeIndexForCommand(resolvedProfile);
            batteryModeAppliedIndex = nextIndex;
            setBatteryModeVisualIndex(nextIndex, true);

            if (batteryModeRefreshPollsRemaining > 0 && nextIndex === batteryModePendingIndex) {
                batteryModeRefreshPollsRemaining = 0;
                batteryModeRefreshTimer.stop();
                batteryModeError = "";
                batteryModeInfoMessage = batteryModeLabel(nextIndex) + "を使用中";
            }
        }
    }

    function buildBatteryModeStatusText() {
        if (batteryModeBusy) return batteryModeLabel(batteryModePendingIndex) + "に切り替え中…";
        if (!controlCenter.tlpControlsEnabled) return "無効";
        if (!batteryTlpChecked) return "確認中…";
        if (!batteryTlpAvailable) return "電源サービスを利用できません";
        return batteryModeLabel(batteryModeIndex);
    }

    function rollbackBatteryMode(message) {
        batteryModeBusy = false;
        batteryModeError = message;
        batteryModeInfoMessage = "";
        setBatteryModeVisualIndex(batteryModeAppliedIndex, true);
    }

    function classifyBatteryModeFailure(exitCode) {
        const details = trimString(batteryModeLastCommandOutput).toLowerCase();

        if (details.indexOf("powerprofilesctl") >= 0)
            return "powerprofilesctl failed to set profile.";
        if (details.indexOf("sorry, try again") >= 0 || details.indexOf("incorrect password attempt") >= 0)
            return "The configured sudo password did not work.";
        if (details.indexOf("pkexec") >= 0 && details.indexOf("not installed") >= 0)
            return "Install pkexec or set tlpSudoPassword in userconfig.json.";
        if (details.indexOf("sudo is not installed") >= 0)
            return "sudo is not installed.";
        if (details.indexOf("sudo:") >= 0 && details.indexOf("password") >= 0) {
            if (trimString(userConfig.tlpPermissionMode) === "ask")
                return "Install pkexec or set tlpSudoPassword in userconfig.json.";
            return "sudo needs a password; set tlpSudoPassword in userconfig.json.";
        }
        if (details.indexOf("sudo:") >= 0 && details.indexOf("no new privileges") >= 0)
            return "sudo is blocked by the current process security flags.";
        if (details.indexOf("sudo:") >= 0 && details.indexOf("a terminal is required") >= 0)
            return "sudo needs a real terminal, but the panel could not open one.";
        if (details.indexOf("missing root privilege") >= 0)
            return "Power service needs admin permission.";
        if (details.indexOf("command not found") >= 0 || details.indexOf("not found") >= 0) {
            if (details.indexOf("tlp") >= 0)
                return "TLP is not installed.";
            if (details.indexOf("powerprofilesctl") >= 0)
                return "powerprofilesctl is not installed.";
        }

        if (exitCode === 127)
            return "Power service command not found.";
        if (exitCode === 126)
            return "Authentication required to apply mode.";
        return "Could not apply power mode.";
    }

    function queueBatteryModeStateRefresh(polls) {
        batteryModeRefreshPollsRemaining = Math.max(0, polls);
        if (batteryModeRefreshPollsRemaining > 0)
            batteryModeRefreshTimer.restart();
        else
            batteryModeRefreshTimer.stop();
    }

    function selectBatteryMode(index) {
        if (batteryModeBusy) {
            if (batteryModeSetterRunning)
                SystemServices.cancelPowerProfileApply();
            batteryModeBusy = false;
            batteryModeSetterRunning = false;
        }

        queueBatteryModeStateRefresh(0);

        const nextIndex = Math.max(0, Math.min(2, index));

        if (!controlCenter.tlpControlsEnabled) {
            rollbackBatteryMode("Power mode switching is disabled in userconfig.json.");
            return;
        }

        if (!batteryTlpChecked) {
            refreshBatteryModeState();
            rollbackBatteryMode("Checking power service. Try again in a moment.");
            return;
        }

        if (!batteryTlpAvailable) {
            rollbackBatteryMode(batteryModeError.length > 0 ? batteryModeError : "Power service not available.");
            return;
        }

        if (nextIndex === batteryModeAppliedIndex) {
            batteryModeError = "";
            batteryModeInfoMessage = batteryModeLabel(nextIndex) + "を使用中";
            setBatteryModeVisualIndex(nextIndex, true);
            return;
        }

        batteryModePendingIndex = nextIndex;
        batteryModeBusy = true;
        batteryModeSetterRunning = true;
        batteryModeError = "";
        batteryModeInfoMessage = batteryModeLabel(nextIndex) + "に切り替え中…";
        setBatteryModeVisualIndex(nextIndex, true);
        batteryModeLastCommandOutput = "";
        const permissionMode = trimString(userConfig.tlpPermissionMode);
        const sudoPassword = permissionMode === "password"
            ? userConfig.tlpSudoPassword
            : "";
        SystemServices.setPowerProfileMode(controlCenter.powerDriver, batteryModeCommand(nextIndex), sudoPassword, permissionMode === "ask");
    }

    function finishBatteryModeApply(success, exitCode, output, errorString) {
        batteryModeSetterRunning = false;
        batteryModeBusy = false;
        batteryModeLastCommandOutput = trimString(output);
        if (batteryModeLastCommandOutput.length === 0)
            batteryModeLastCommandOutput = trimString(errorString);

        if (!success) {
            rollbackBatteryMode(classifyBatteryModeFailure(exitCode));
            return;
        }

        batteryModeAppliedIndex = batteryModePendingIndex;
        batteryModeError = "";
        batteryModeInfoMessage = batteryModeLabel(batteryModeAppliedIndex) + "を使用中";
        setBatteryModeVisualIndex(batteryModeAppliedIndex, true);
        refreshBatteryModeState();
    }

    function toggleNightLight() {
        if (nightLightBusy)
            return;

        nightLightBusy = true;
        if (!hyprlandNightLight) {
            waylandNightLightProcess.running = !nightLightEnabled;
            return;
        }
        if (nightLightEnabled) {
            nightLightDisableProcess.running = true;
        } else {
            nightLightEnableProcess.running = true;
        }
    }

    function toggleFocus() {
        focusModeChanged(!focusEnabled)
    }

    function clearWifiPrompt() {
        wifiPendingPasswordSsid = "";
        wifiPendingPasswordValue = "";
        wifiLocalInfoMessage = "";
        wifiLocalError = "";
    }

    function clearWifiMessages() {
        wifiLocalInfoMessage = "";
        wifiLocalError = "";
        if (wifiController)
            wifiController.clearMessages();
    }

    function clearBluetoothMessages() {
        bluetoothInfoMessage = "";
        bluetoothError = "";
    }

    function submitBluetoothPairingSecret() {
        if (!bluetoothPairingAgent || !bluetoothPairingRequiresInput)
            return;

        const secret = trimString(bluetoothPendingSecretValue);
        if (!secret) {
            bluetoothError = bluetoothPairingNumericInput
                ? "Enter the 6-digit passkey first."
                : "Enter the PIN first.";
            return;
        }

        if (bluetoothPairingNumericInput && !/^\d{1,6}$/.test(secret)) {
            bluetoothError = "Passkeys must be 1 to 6 digits.";
            return;
        }

        bluetoothError = "";
        bluetoothPairingAgent.submitSecret(secret);
        bluetoothPendingSecretValue = "";
    }

    function confirmBluetoothPairing() {
        if (!bluetoothPairingAgent)
            return;

        bluetoothError = "";
        bluetoothPairingAgent.confirmRequest();
    }

    function cancelBluetoothPairing() {
        if (!bluetoothPairingAgent)
            return;

        bluetoothPairingAgent.cancelRequest();
        bluetoothPendingSecretValue = "";
    }

    // Project the actual trigger into the panel's coordinate system.
    function detailOrigin(kind) {
        let target = ({wifi: wifiCard.switchItem, bluetooth: bluetoothCard.switchItem,
                       audio: audioRoute.switchItem, video: displayRoute.switchItem})[kind]
        if (!target) target = quickDrawer.itemAt(quickDrawer.tiles.findIndex(tile => tile[0] === kind))
        return target ? target.mapToItem(controlCenter, target.width / 2, target.height / 2)
            : Qt.point(width / 2, height / 2)
    }

    function setDetail(kind) {
        if (kind === detailKind) return
        const previous = detailKind
        if (kind) {
            keyboardHintsVisible = false
            if (batteryDrawerOpen) setBatteryDrawerOpen(false)
        }

        // Publish a single change even for Wi-Fi -> Bluetooth. Never leave
        // the previous scan, credentials or pairing request running behind it.
        detailKind = kind
        if (previous === "wifi") {
            clearWifiPrompt()
            clearWifiMessages()
        } else if (previous === "bluetooth") {
            if (bluetoothPairingActive) cancelBluetoothPairing()
            if (bluetoothAdapter?.discovering) bluetoothAdapter.discovering = false
            bluetoothScanStopTimer.stop()
            bluetoothConnectAfterPairTimer.stop()
            bluetoothConnectionTimeoutTimer.stop()
            bluetoothPairAndConnectPath = ""
            bluetoothPendingSecretValue = ""
            clearBluetoothMessages()
        }

        if (kind === "wifi" && showCondition) {
            requestWifiStateRefresh()
            if (wifiSupported && wifiEnabled) requestWifiListRefresh(true)
        } else if (kind === "bluetooth" && bluetoothAdapter && bluetoothEnabled && !bluetoothAdapter.discovering) {
            bluetoothAdapter.discovering = true
            bluetoothInfoMessage = "Scanning for nearby devices..."
            bluetoothScanStopTimer.restart()
        } else if (kind === "audio" || kind === "video") {
            activityHub?.send({op: "outputs", kind})
        } else if (!kind && showCondition) {
            forceActiveFocus()
        }
    }

    function toggleDetail(kind) {
        setDetail(detailKind === kind ? "" : kind)
    }

    function closeDetail() {
        setDetail("")
    }

    function chooseDetail(kind, id) {
        if (detailKind !== kind || !activityHub) return
        closeDetail()
        if (kind === "awake") {
            activityHub.keepAwake(id)
        } else if (kind === "capture") {
            activityHub.send({op: "capture", value: id})
            dismissRequested()
        } else if (kind === "audio" || kind === "video") {
            activityHub.send({op: "choose", kind, value: id})
        }
    }

    function keyboardTargets() {
        const targets = [
            { item: dateButton, hint: "C" },
            { item: weatherChip, hint: "E" },
            { item: batteryButton, hint: "P" },
            { item: settingsButton, hint: "I" },
            { item: powerButton, hint: "X" },
            { item: trackButton, hint: "M" },
            { item: previousTrack, hint: "1" },
            { item: playback, hint: "2" },
            { item: nextTrack, hint: "3" }
        ]
        for (let i = 0; i < quickDrawer.tiles.length; ++i)
            targets.push({ item: quickDrawer.itemAt(i), hint: quickDrawer.tiles[i][3] })
        targets.push(
            { item: volumeCard, hint: "V", slider: "volume" },
            { item: brightnessCard, hint: "D", slider: "brightness" },
            { item: wifiCard.switchItem, hint: "⇧W" },
            { item: wifiCard.detailItem, hint: "W" },
            { item: bluetoothCard.switchItem, hint: "⇧B" },
            { item: bluetoothCard.detailItem, hint: "B" },
            { item: audioRoute.detailItem, hint: "U" },
            { item: displayRoute.detailItem, hint: "O" }
        )
        if (batteryDrawerOpen && profileCardHeight)
            targets.push({ item: batteryModeCard, hint: "Q", slider: "profile" })
        return targets.filter(t => t.item && t.item.visible && t.item.enabled)
    }

    function normalizedKeyboardSelection() {
        return Math.max(0, Math.min(keyboardSelection, keyboardTargets().length - 1))
    }

    property var keyboardLane: null
    onKeyboardNavigatingChanged: if (!keyboardNavigating) keyboardLane = null

    function moveByDirection(horizontal, direction) {
        const targets = keyboardTargets()
        if (!targets.length) return
        const rects = targets.map(t => t.item.mapToItem(controlCenter,
            Qt.rect(0, 0, t.item.width, t.item.height)))
        keyboardLane = SpatialSelection.next(rects, normalizedKeyboardSelection(), horizontal, direction, keyboardLane)
        keyboardSelection = keyboardLane.index
    }

    function moveKeyboardSelection(delta) {
        keyboardLane = null
        const count = keyboardTargets().length
        if (count) keyboardSelection = (normalizedKeyboardSelection() + delta + count) % count
    }

    function activateKeyboardSelection() {
        const target = keyboardTargets()[normalizedKeyboardSelection()]
        if (target && !target.slider) target.item.click()
    }

    function adjustSelectedSlider(horizontal, direction, modifiers) {
        const target = keyboardTargets()[normalizedKeyboardSelection()]
        const delta = SpatialSelection.sliderStep(target?.slider, horizontal, direction,
            modifiers & Qt.ShiftModifier, modifiers & Qt.ControlModifier)
        if (!delta) return false
        if (target.slider === "profile")
            selectBatteryMode(Math.max(0, Math.min(2, batteryModeIndex + delta)))
        else
            target.item.step(delta)
        return true
    }

    function activateHint(key, modifiers) {
        const targets = keyboardTargets()
        const letter = String.fromCharCode(key)
        const shifted = (modifiers & Qt.ShiftModifier) && (key === Qt.Key_W || key === Qt.Key_B)
        const index = targets.findIndex(t => t.hint === (shifted ? "⇧" : "") + letter)
        if (index < 0) return false
        keyboardLane = null
        keyboardSelection = index
        activateKeyboardSelection()
        return true
    }

    // Escape is also a window shortcut. Unwind only the topmost step.
    function back() {
        if (powerConfirmation) powerConfirmation = ""
        else if (keyboardHintsVisible) keyboardHintsVisible = false
        else if (wifiPanelOpen && wifiPendingPasswordSsid) clearWifiPrompt()
        else if (bluetoothPanelOpen && bluetoothPairingActive) cancelBluetoothPairing()
        else if (detailKind) closeDetail()
        else if (batteryDrawerOpen) setBatteryDrawerOpen(false)
        else return false
        return true
    }

    function beginDirectAdjustment() {
        sliderIntroTimer.stop()
        sliderIntroPending = false
        displayedBrightness = localBrightness
        displayedVolume = localVolume
    }


    function requestPowerAction(index) {
        powerSelection = index;
        if (index === 0) { triggerLock(); return; }
        if (index === 1) { triggerSleep(); return; }
        powerConfirmation = index === 2 ? "restart" : "shutdown";
    }

    function confirmPowerAction() {
        if (powerConfirmation === "restart") triggerRestart();
        else if (powerConfirmation === "shutdown") triggerShutdown();
        powerConfirmation = "";
    }

    function handleKeyboard(event) {
        if (!showCondition) return;
        if (previewBrightness && event.key !== Qt.Key_Escape) {
            event.accepted = true
            return
        }
        keyboardNavigating = true

        if (event.key === Qt.Key_Escape && back()) {
            event.accepted = true
            return
        }
        if (event.isAutoRepeat && [Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space, Qt.Key_F].includes(event.key)) {
            event.accepted = true
            return
        }
        if (powerConfirmation !== "") {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)
                confirmPowerAction();
            else if (event.key === Qt.Key_Escape)
                powerConfirmation = "";
            else
                return;
            event.accepted = true;
            return;
        }

        if (event.key === Qt.Key_F) {
            keyboardHintsVisible = !keyboardHintsVisible;
            event.accepted = true;
            return;
        }

        if (keyboardHintsVisible) {
            const handled = powerViewActive
                ? ((event.key === Qt.Key_L && (requestPowerAction(0), true))
                    || (event.key === Qt.Key_S && (requestPowerAction(1), true))
                    || (event.key === Qt.Key_R && (requestPowerAction(2), true))
                    || (event.key === Qt.Key_P && (requestPowerAction(3), true)))
                : activateHint(event.key, event.modifiers);
            if (handled) {
                keyboardHintsVisible = false;
                event.accepted = true;
                return;
            }
        }

        const modified = event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier);
        const left = event.key === Qt.Key_Left || event.key === (modified ? Qt.Key_@mod:H@ : Qt.Key_@plain:H@);
        const down = event.key === Qt.Key_Down || event.key === (modified ? Qt.Key_@mod:J@ : Qt.Key_@plain:J@);
        const up = event.key === Qt.Key_Up || event.key === (modified ? Qt.Key_@mod:K@ : Qt.Key_@plain:K@);
        const right = event.key === Qt.Key_Right || event.key === (modified ? Qt.Key_@mod:L@ : Qt.Key_@plain:L@);
        const tab = event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab
        if (tab || left || right || up || down) {
            keyboardHintsVisible = false
            const backwards = tab ? (event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier)) : left || up
            const direction = backwards ? -1 : 1
            if (powerViewActive)
                powerSelection = (powerSelection + direction + 4) % 4
            else if (tab)
                moveKeyboardSelection(direction)
            else {
                const horizontal = left || right
                if (!adjustSelectedSlider(horizontal, direction, event.modifiers))
                    moveByDirection(horizontal, direction)
            }
            event.accepted = true
            return
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            if (powerViewActive) requestPowerAction(powerSelection);
            else activateKeyboardSelection();
            event.accepted = true;
        }
    }

    Keys.onPressed: function(event) { controlCenter.handleKeyboard(event); }

    function triggerShutdown() {
        if (!shutdownProcess.running)
            shutdownProcess.running = true;
    }
    function triggerRestart() {
        if (!restartProcess.running)
            restartProcess.running = true;
    }
    function triggerSleep() {
        if (!sleepProcess.running)
            sleepProcess.running = true;
    }
    function triggerLock() {
        controlCenter.lockRequested();
    }

    function requestWifiStateRefresh() {
        if (!showCondition || !wifiController) return;
        wifiController.refreshState();
    }

    function requestWifiListRefresh(rescan) {
        if (!showCondition || !wifiController) return;
        if (!wifiSupported || !wifiAvailable || !wifiEnabled) return;
        wifiController.refreshNetworks(!!rescan);
    }

    function toggleWifiEnabled() {
        clearWifiPrompt();
        clearWifiMessages();
        if (wifiController)
            wifiController.setEnabled(!wifiEnabled);
    }

    function disconnectWifi() {
        if (!wifiSupported || !wifiAvailable) {
            wifiLocalError = wifiAvailabilityMessage.length > 0 ? wifiAvailabilityMessage : "No Wi-Fi device is available.";
            return;
        }

        clearWifiPrompt();
        clearWifiMessages();
        if (wifiController)
            wifiController.disconnectCurrent();
    }

    function connectWifiNetwork(network) {
        if (!network) return;
        if (!wifiSupported) {
            wifiLocalError = wifiAvailabilityMessage.length > 0 ? wifiAvailabilityMessage : "Wi-Fi control is unavailable.";
            return;
        }
        if (!wifiAvailable) {
            wifiLocalError = wifiAvailabilityMessage.length > 0 ? wifiAvailabilityMessage : "No Wi-Fi device is available.";
            return;
        }
        if (!wifiEnabled) {
            wifiLocalError = "Turn on Wi-Fi first.";
            return;
        }
        if (network.connected) return;

        const ssid = trimString(network.ssid);
        const networkType = trimString(network.type);
        const secure = !!network.secure;
        const savedConnection = !!network.savedConnection;

        if (!ssid) {
            wifiLocalError = "Hidden networks are not supported in this panel yet.";
            return;
        }

        if (wifiController && wifiController.backendName === "networkmanager") {
            clearWifiPrompt();
            clearWifiMessages();
            wifiController.connectToNetwork(ssid);
            return;
        }

        if (!savedConnection && networkType === "wep") {
            wifiLocalError = "WEP networks aren't supported by this panel.";
            return;
        }

        if (!savedConnection && networkType === "8021x") {
            wifiLocalError = "802.1X networks need to be provisioned first.";
            return;
        }

        clearWifiPrompt();
        clearWifiMessages();

        if (savedConnection) {
            if (wifiController)
                wifiController.connectToNetwork(ssid);
            return;
        }

        if (!secure) {
            if (wifiController)
                wifiController.connectToNetwork(ssid);
            return;
        }

        wifiPendingPasswordSsid = ssid;
        wifiPendingPasswordValue = "";
        wifiLocalInfoMessage = "Enter the password for " + ssid + ".";
    }

    function submitWifiPassword() {
        const ssid = trimString(wifiPendingPasswordSsid);
        if (!ssid) return;

        if (trimString(wifiPendingPasswordValue).length === 0) {
            wifiLocalError = "Enter a password first.";
            return;
        }

        const password = wifiPendingPasswordValue;
        clearWifiPrompt();
        clearWifiMessages();
        if (wifiController)
            wifiController.connectToNetwork(ssid, password);
    }

    function applyVolumeSnapshot(value) {
        if (value >= 0)
            syncVolumeFromLevel(value);
    }

    function flushBrightness() {
        brightnessApplyTimer.stop();
        if (brightnessCard.available) SystemServices.setBrightness(localBrightness);
    }

    function queueBrightness(value) {
        if (!brightnessCard.available) return;
        localBrightness = clamp01(value);
        if (showCondition && !sliderIntroPending) displayedBrightness = localBrightness;
        if (!brightnessApplyTimer.running) brightnessApplyTimer.start();
    }

    function flushVolume(force) {
        const nextValue = clamp01(pendingVolume);
        if (!force && Math.abs(nextValue - lastAppliedVolume) < 0.01) return;
        if (volumeSetterRunning) {
            volumeApplyTimer.restart();
            return;
        }

        lastAppliedVolume = nextValue;
        volumeSetterRunning = true;
        SystemServices.setVolume(nextValue);
    }

    function queueVolume(value) {
        localVolume = clamp01(value);
        if (showCondition && !sliderIntroPending) displayedVolume = localVolume;
        pendingVolume = localVolume;
        volumeApplyTimer.restart();
    }

    function syncBrightnessFromLevel(level) {
        if (level < 0 || brightnessCard.pressed || brightnessApplyTimer.running) return;
        localBrightness = clamp01(level);
        if (showCondition && !sliderIntroPending) displayedBrightness = localBrightness;
    }

    function syncVolumeFromLevel(level) {
        if (level < 0) return;
        localVolume = clamp01(level);
        if (showCondition && !sliderIntroPending) displayedVolume = localVolume;
        pendingVolume = localVolume;
        lastAppliedVolume = localVolume;
    }

    function syncLevelsFromProps() {
        syncBrightnessFromLevel(brightnessLevel);
        syncVolumeFromLevel(volumeLevel);
    }

    function bluetoothDeviceName(device) {
        if (!device) return "Unknown device";
        return BluetoothFormatting.displayName(
            device.name,
            device.deviceName,
            device.address,
            device.icon
        );
    }

    function bluetoothDeviceHasFriendlyName(device) {
        if (!device) return false;
        return BluetoothFormatting.friendlyName(
            device.name,
            device.deviceName,
            device.address
        ).length > 0;
    }

    function bluetoothDeviceAddress(device) {
        return device ? BluetoothFormatting.addressLabel(device.address) : "";
    }

    function bluetoothDeviceStateText(device) {
        if (!device) return "";
        if (device.pairing) return "Pairing";

        switch (device.state) {
        case BluetoothDeviceState.Connecting:
            return "Connecting";
        case BluetoothDeviceState.Connected:
            return "Connected";
        case BluetoothDeviceState.Disconnecting:
            return "Disconnecting";
        default:
            break;
        }

        if (device.paired || device.bonded) return "Paired";
        return "Available";
    }

    function bluetoothDeviceSubtitle(device) {
        const parts = [];
        const stateLabel = bluetoothDeviceStateText(device);
        if (stateLabel.length > 0) parts.push(stateLabel);
        if (device && device.batteryAvailable) parts.push(bluetoothBatteryPercent(device) + "%");
        if (device && !bluetoothDeviceHasFriendlyName(device)) {
            const address = bluetoothDeviceAddress(device);
            if (address.length > 0) parts.push(address);
        }
        return parts.join(" • ");
    }

    function bluetoothBatteryPercent(device) {
        if (!device || !device.batteryAvailable)
            return -1;

        const rawValue = Math.max(0, Number(device.battery) || 0);
        return Math.max(0, Math.min(100, Math.round(rawValue <= 1 ? rawValue * 100 : rawValue)));
    }

    function bluetoothDeviceMatchesSection(device, section) {
        if (!device) return false;

        const paired = device.paired || device.bonded;
        if (section === "connected") return device.connected;
        if (section === "paired") return !device.connected && paired;
        if (section === "available") return !paired;
        return false;
    }

    function buildBluetoothStatusText() {
        if (!bluetoothAvailable) return "Unavailable";
        if (!bluetoothEnabled) return "Off";

        const devices = bluetoothDeviceValues || [];
        const connectedNames = [];

        for (let index = 0; index < devices.length; index++) {
            const device = devices[index];
            if (device && device.connected)
                connectedNames.push(bluetoothDeviceName(device));
        }

        if (connectedNames.length === 1) return connectedNames[0];
        if (connectedNames.length > 1) return connectedNames[0] + " +" + (connectedNames.length - 1);
        if (bluetoothAdapter.discovering) return "Scanning";
        return bluetoothBusy ? "Working..." : "On";
    }

    function toggleBluetoothEnabled() {
        if (!bluetoothAdapter) {
            bluetoothError = "No Bluetooth adapter is available.";
            return;
        }

        bluetoothError = "";
        bluetoothInfoMessage = "";
        bluetoothPairAndConnectPath = "";

        if (bluetoothAdapter.discovering)
            bluetoothAdapter.discovering = false;

        bluetoothAdapter.enabled = !bluetoothAdapter.enabled;
    }

    function toggleBluetoothScan() {
        if (!bluetoothAdapter) {
            bluetoothError = "No Bluetooth adapter is available.";
            return;
        }
        if (!bluetoothEnabled) {
            bluetoothError = "Turn on Bluetooth first.";
            return;
        }

        bluetoothError = "";
        if (bluetoothAdapter.discovering) {
            bluetoothAdapter.discovering = false;
            bluetoothInfoMessage = "";
            bluetoothScanStopTimer.stop();
        } else {
            bluetoothAdapter.discovering = true;
            bluetoothInfoMessage = "Scanning for nearby devices...";
            bluetoothScanStopTimer.restart();
        }
    }

    function handleBluetoothDevicePressed(device) {
        if (!device) return;
        if (!bluetoothAdapter || !bluetoothEnabled) {
            bluetoothError = "Turn on Bluetooth first.";
            return;
        }

        bluetoothError = "";

        if (device.connected) {
            bluetoothInfoMessage = "Disconnecting from " + bluetoothDeviceName(device) + "...";
            bluetoothMessageClearTimer.restart();
            device.disconnect();
            return;
        }

        if (device.paired || device.bonded) {
            bluetoothPairAndConnectPath = device.dbusPath;
            bluetoothInfoMessage = "Connecting to " + bluetoothDeviceName(device) + "...";
            device.trusted = true;
            bluetoothConnectionTimeoutTimer.restart();
            device.connect();
            return;
        }

        bluetoothPairAndConnectPath = device.dbusPath;
        bluetoothInfoMessage = "Pairing " + bluetoothDeviceName(device) + "...";
        bluetoothConnectionTimeoutTimer.restart();
        device.pair();
    }

    function bluetoothDeviceForPath(path) {
        const devices = bluetoothDeviceValues || [];
        for (let index = 0; index < devices.length; index++) {
            const device = devices[index];
            if (device && device.dbusPath === path)
                return device;
        }
        return null;
    }

    function finishBluetoothConnection(device) {
        if (!device || bluetoothPairAndConnectPath !== device.dbusPath)
            return;

        if (device.paired || device.bonded)
            device.trusted = true;

        bluetoothConnectAfterPairTimer.stop();
        bluetoothConnectionTimeoutTimer.stop();
        bluetoothPairAndConnectPath = "";
        bluetoothInfoMessage = "";
        bluetoothError = "";
    }

    function continueBluetoothPairAndConnect(device) {
        if (!device || bluetoothPairAndConnectPath !== device.dbusPath)
            return;
        if (device.pairing)
            return;

        if (!(device.paired || device.bonded)) {
            bluetoothConnectAfterPairTimer.stop();
            bluetoothConnectionTimeoutTimer.stop();
            bluetoothPairAndConnectPath = "";
            bluetoothInfoMessage = "";
            if (!bluetoothPairingActive)
                bluetoothError = "Pairing failed or was canceled.";
            return;
        }

        device.trusted = true;
        if (device.connected) {
            finishBluetoothConnection(device);
            return;
        }

        bluetoothInfoMessage = "Connecting to " + bluetoothDeviceName(device) + "...";
        bluetoothConnectAfterPairTimer.restart();
    }

    function handleBluetoothConnectionStateChanged(device) {
        if (!device || bluetoothPairAndConnectPath !== device.dbusPath)
            return;

        if (device.connected) {
            if (device.pairing)
                return;
            finishBluetoothConnection(device);
            return;
        }

        if (!device.pairing
                && (device.paired || device.bonded)
                && device.state === BluetoothDeviceState.Disconnected
                && !bluetoothConnectAfterPairTimer.running) {
            bluetoothConnectionTimeoutTimer.stop();
            bluetoothPairAndConnectPath = "";
            bluetoothInfoMessage = "";
            bluetoothError = "Paired successfully, but the connection failed. Make sure the device is still ready to connect.";
        }
    }

    function forgetBluetoothDevice(device) {
        if (!device) return;
        const name = bluetoothDeviceName(device);
        if (bluetoothPairAndConnectPath === device.dbusPath) {
            bluetoothConnectAfterPairTimer.stop();
            bluetoothConnectionTimeoutTimer.stop();
            bluetoothPairAndConnectPath = "";
        }
        device.forget();
        bluetoothError = "";
        bluetoothInfoMessage = "Forgot " + name + ".";
        bluetoothMessageClearTimer.restart();
    }

    anchors.fill: parent
    anchors.margins: powerViewActive ? 12 : 16
    opacity: showCondition ? 1 : 0
    visible: opacity > 0

    onBrightnessLevelChanged: syncBrightnessFromLevel(brightnessLevel)
    onVolumeLevelChanged: syncVolumeFromLevel(volumeLevel)
    onShowConditionChanged: {
        if (showCondition) {
            keyboardHintsVisible = false;
            keyboardSelection = 0;
            keyboardNavigating = false;
            powerSelection = 0;
            powerConfirmation = "";
            Qt.callLater(function() { controlCenter.forceActiveFocus(); });
            syncLevelsFromProps();
            sliderIntroPending = true;
            displayedBrightness = localBrightness;
            displayedVolume = localVolume;
            sliderIntroTimer.interval = sliderIntroDelay;
            sliderIntroTimer.restart();
            refreshBatteryModeState();
            requestWifiStateRefresh();
            refreshOutputs()
            if (wifiPanelOpen && wifiSupported && wifiEnabled)
                requestWifiListRefresh(true);
        } else {
            sliderIntroTimer.stop();
            sliderIntroPending = false;
            displayedBrightness = localBrightness;
            displayedVolume = localVolume;
            closeDetail();
        }
    }

    function refreshOutputs() {
        if (!activityHub || powerViewActive || !showCondition) return
        activityHub.send({op:"outputs", kind:"audio"})
        activityHub.send({op:"outputs", kind:"video"})
    }

    Component.onCompleted: {
        syncLevelsFromProps();
        displayedBrightness = localBrightness;
        displayedVolume = localVolume;
        SystemServices.requestBrightness();
        SystemServices.requestVolume();
        refreshBatteryModeState();
    }

    Behavior on opacity {
        enabled: !controlCenter.reduceMotion
        NumberAnimation {
            duration: showCondition ? 155 : 95
            easing.type: Easing.InOutQuad
        }
    }

    Behavior on displayedBrightness {
        enabled: !controlCenter.reduceMotion && controlCenter.showCondition && !controlCenter.sliderIntroPending && !brightnessCard.pressed

        NumberAnimation {
            duration: 130
            easing.type: Easing.OutCubic
        }
    }

    Behavior on displayedVolume {
        enabled: !controlCenter.reduceMotion && controlCenter.showCondition && !controlCenter.sliderIntroPending && !volumeCard.pressed

        NumberAnimation {
            duration: 130
            easing.type: Easing.OutCubic
        }
    }

    Behavior on batteryDrawerProgress {
        enabled: !controlCenter.reduceMotion

        NumberAnimation {
            id: batteryDrawerProgressAnimation
            duration: 170
            easing.type: Easing.OutCubic
        }
    }

    Process {
        id: waylandNightLightProcess
        // Keep ownership of the Wayland gamma control until the user turns it off.
        command: [
            "gammastep", "-m", "wayland", "-P", "-r", "-l", "0:0", "-t",
            controlCenter.nightLightTemperature + ":" + controlCenter.nightLightTemperature
        ]
        onStarted: {
            controlCenter.nightLightBusy = false;
            controlCenter.nightLightEnabled = true;
            controlCenter.nightLightModeChanged(true);
        }
        onExited: function(exitCode) {
            controlCenter.nightLightBusy = false;
            controlCenter.nightLightEnabled = false;
            controlCenter.nightLightModeChanged(false);
            if (exitCode !== 0)
                controlCenter.requestNotification("Night Light", "Night Light unavailable",
                    "Could not control the display color temperature.");
        }
    }

    Process {
        id: nightLightEnableProcess
        command: [
            "sh",
            "-c",
            controlCenter.hyprlandNightLight
                ? "temp=\"$1\"\n"
                    + "if ! command -v hyprsunset >/dev/null 2>&1; then exit 127; fi\n"
                    + "if hyprctl hyprsunset temperature \"$temp\" >/dev/null 2>&1; then exit 0; fi\n"
                    + "if ! command -v pgrep >/dev/null 2>&1 || ! pgrep -x hyprsunset >/dev/null 2>&1; then\n"
                    + "  if command -v setsid >/dev/null 2>&1; then\n"
                    + "    setsid hyprsunset >/dev/null 2>&1 < /dev/null &\n"
                    + "  else\n"
                    + "    nohup hyprsunset >/dev/null 2>&1 < /dev/null &\n"
                    + "  fi\n"
                    + "fi\n"
                    + "i=0\n"
                    + "while [ \"$i\" -lt 24 ]; do\n"
                    + "  if hyprctl hyprsunset temperature \"$temp\" >/dev/null 2>&1; then exit 0; fi\n"
                    + "  i=$((i + 1))\n"
                    + "  sleep 0.04\n"
                    + "done\n"
                    + "exit 1"
                : "temp=\"$1\"\n"
                    + "if ! command -v gammastep >/dev/null 2>&1; then exit 127; fi\n"
                    + "gammastep -m wayland -P -O \"$temp\" >/dev/null 2>&1",
            "tide-night-light",
            controlCenter.nightLightTemperature.toString()
        ]
        running: false

        onExited: function(exitCode) {
            if (exitCode === 0) {
                controlCenter.nightLightBusy = false;
                controlCenter.nightLightEnabled = true;
                controlCenter.nightLightModeChanged(true);
                controlCenter.requestNotification("Night Light", "Night Light enabled", controlCenter.nightLightTemperature + "K");
                return;
            }

            controlCenter.nightLightBusy = false;
            controlCenter.nightLightEnabled = false;
            controlCenter.nightLightModeChanged(false);
            controlCenter.requestNotification("Night Light", "Night Light unavailable",
                controlCenter.hyprlandNightLight
                    ? "Install hyprsunset to use Night Light."
                    : "Install gammastep to use Night Light.");
        }
    }

    Process {
        id: nightLightDisableProcess
        command: [
            "sh",
            "-c",
            controlCenter.hyprlandNightLight
                ? "hyprctl hyprsunset identity >/dev/null 2>&1 || true"
                : "if ! command -v gammastep >/dev/null 2>&1; then exit 127; fi\n"
                    + "gammastep -m wayland -x >/dev/null 2>&1 || true"
        ]
        running: false

        onExited: function(exitCode) {
            controlCenter.nightLightBusy = false;
            controlCenter.nightLightEnabled = false;
            controlCenter.nightLightModeChanged(false);
            if (exitCode === 127)
                controlCenter.requestNotification("Night Light", "Night Light unavailable",
                    controlCenter.hyprlandNightLight
                        ? "Install hyprsunset to use Night Light."
                        : "Install gammastep to use Night Light.");
            else
                controlCenter.requestNotification("Night Light", "Night Light disabled", "");
        }
    }

    Process {
        id: shutdownProcess
        command: ["systemctl", "poweroff"]
        running: false
        onExited: function(exitCode) {
            if (exitCode !== 0)
                controlCenter.requestNotification("電源", "シャットダウンできませんでした",
                    "systemctl の実行に失敗しました。");
        }
    }
    Process {
        id: restartProcess
        command: ["systemctl", "reboot"]
        running: false
        onExited: function(exitCode) {
            if (exitCode !== 0)
                controlCenter.requestNotification("電源", "再起動できませんでした",
                    "systemctl の実行に失敗しました。");
        }
    }
    Process {
        id: sleepProcess
        command: ["systemctl", "suspend"]
        running: false
        onExited: function(exitCode) {
            if (exitCode !== 0)
                controlCenter.requestNotification("電源", "スリープできませんでした",
                    "systemctl の実行に失敗しました。");
        }
    }

    Connections {
        target: SystemServices

        function onTlpStateReady(available, profile, output, errorString) {
            controlCenter.applyBatteryModeState(available, profile, output, errorString);
        }

        function onTlpSetFinished(success, exitCode, output, errorString) {
            controlCenter.finishBatteryModeApply(success, exitCode, output, errorString);
        }

        function onBrightnessSnapshotReady(value, errorString) {
            if (errorString !== "") brightnessApplyTimer.stop();
            else controlCenter.syncBrightnessFromLevel(value);
        }

        function onVolumeSnapshotReady(value, muted, errorString) {
            // IslandSystemState owns mute, including subsequent key events.
            if (errorString === "")
                controlCenter.applyVolumeSnapshot(value);
        }

        function onVolumeSetFinished(value, success, errorString) {
            controlCenter.volumeSetterRunning = false;
            if (success)
                controlCenter.applyVolumeSnapshot(value);
            if (success && Math.abs(controlCenter.pendingVolume - controlCenter.lastAppliedVolume) >= 0.01)
                volumeApplyTimer.restart();
        }
    }

    Timer {
        id: brightnessApplyTimer
        interval: 55
        repeat: false
        onTriggered: controlCenter.flushBrightness()
    }

    Timer {
        id: volumeApplyTimer
        interval: 55
        repeat: false
        onTriggered: controlCenter.flushVolume(false)
    }

    Timer {
        id: sliderIntroTimer
        interval: controlCenter.sliderIntroDelay
        repeat: false

        onTriggered: {
            controlCenter.sliderIntroPending = false;
            controlCenter.displayedBrightness = controlCenter.localBrightness;
            controlCenter.displayedVolume = controlCenter.localVolume;
        }
    }

    Timer {
        id: batteryModeRefreshTimer
        interval: 1500
        repeat: true
        onTriggered: {
            if (controlCenter.batteryModeRefreshPollsRemaining <= 0) {
                stop();
                return;
            }

            controlCenter.batteryModeRefreshPollsRemaining -= 1;
            controlCenter.refreshBatteryModeState();

            if (controlCenter.batteryModeRefreshPollsRemaining <= 0)
                stop();
        }
    }

    Timer {
        id: bluetoothScanStopTimer
        interval: 8000
        repeat: false
        onTriggered: {
            if (controlCenter.bluetoothAdapter && controlCenter.bluetoothAdapter.discovering)
                controlCenter.bluetoothAdapter.discovering = false;
            controlCenter.bluetoothInfoMessage = "";
        }
    }

    Timer {
        id: bluetoothConnectAfterPairTimer
        interval: 350
        repeat: false
        onTriggered: {
            const device = controlCenter.bluetoothDeviceForPath(controlCenter.bluetoothPairAndConnectPath);
            if (!device)
                return;
            if (device.connected) {
                controlCenter.finishBluetoothConnection(device);
                return;
            }
            device.connect();
        }
    }

    Timer {
        id: bluetoothConnectionTimeoutTimer
        interval: 30000
        repeat: false
        onTriggered: {
            if (controlCenter.bluetoothPairAndConnectPath.length === 0)
                return;
            bluetoothConnectAfterPairTimer.stop();
            controlCenter.bluetoothPairAndConnectPath = "";
            controlCenter.bluetoothInfoMessage = "";
            controlCenter.bluetoothError = "Bluetooth pairing or connection timed out. Put the device back in pairing mode and try again.";
        }
    }

    Timer {
        id: bluetoothMessageClearTimer
        interval: 2500
        repeat: false
        onTriggered: {
            if (controlCenter.bluetoothPairAndConnectPath.length === 0)
                controlCenter.bluetoothInfoMessage = "";
        }
    }

    Timer {
        id: batteryDrawerSettleTimer
        interval: 300
        repeat: false
        onTriggered: controlCenter.batteryDrawerSettling = false
    }

    Connections {
        target: wifiController

        function onEnabledChanged() {
            if (!controlCenter.wifiEnabled)
                controlCenter.clearWifiPrompt();
        }
    }

    Connections {
        target: bluetoothAdapter

        function onEnabledChanged() {
            if (!controlCenter.bluetoothAdapter.enabled) {
                controlCenter.bluetoothPairAndConnectPath = "";
                controlCenter.bluetoothInfoMessage = "";
                controlCenter.bluetoothError = "";
                bluetoothScanStopTimer.stop();
                bluetoothConnectAfterPairTimer.stop();
                bluetoothConnectionTimeoutTimer.stop();
            }
        }

        function onDiscoveringChanged() {
            if (!controlCenter.bluetoothAdapter.discovering)
                bluetoothScanStopTimer.stop();
        }
    }

    // Keep device state observers outside the filtered UI rows. A device moves
    // from "available" to "paired" during first-time pairing, which destroys
    // its old row before a row-local PairedChanged handler can reliably finish
    // the trust-and-connect sequence.
    Repeater {
        model: controlCenter.bluetoothDeviceValues

        delegate: Item {
            width: 0
            height: 0
            visible: false

            property var bluetoothDevice: modelData

            Connections {
                target: bluetoothDevice
                ignoreUnknownSignals: true

                function onPairedChanged() {
                    controlCenter.continueBluetoothPairAndConnect(bluetoothDevice);
                }

                function onBondedChanged() {
                    controlCenter.continueBluetoothPairAndConnect(bluetoothDevice);
                }

                function onPairingChanged() {
                    controlCenter.continueBluetoothPairAndConnect(bluetoothDevice);
                }

                function onConnectedChanged() {
                    controlCenter.handleBluetoothConnectionStateChanged(bluetoothDevice);
                }

                function onStateChanged() {
                    controlCenter.handleBluetoothConnectionStateChanged(bluetoothDevice);
                }
            }
        }
    }

    Connections {
        target: bluetoothPairingAgent

        function onRequestChanged() {
            controlCenter.bluetoothPendingSecretValue = "";
            if (controlCenter.bluetoothPairingActive) {
                controlCenter.bluetoothError = "";
                controlCenter.setDetail("bluetooth");
            }
        }

        function onRegistrationErrorChanged() {
            if (!controlCenter.bluetoothPairingAgent)
                return;

            if (!controlCenter.bluetoothPairingAgent.registered
                    && controlCenter.bluetoothPairingAgent.registrationError.length > 0
                    && controlCenter.bluetoothPanelOpen) {
                controlCenter.bluetoothError = controlCenter.bluetoothPairingAgent.registrationError;
            }
        }
    }

    // Disabled controls must not pass clicks through to the Island underneath.
    MouseArea {
        anchors.fill: mainContent
        visible: mainContent.visible
        acceptedButtons: Qt.AllButtons
        onWheel: wheel => wheel.accepted = true
    }

    Column {
        id: mainContent
        width: parent.width
        visible: !controlCenter.powerViewActive
        // Reserve room for the power profile drawer even on a 600 px output.
        spacing: controlCenter.profileCardHeight > 0 && Screen.height < 623 ? 7 : 12

        Item {
            width: parent.width
            opacity: controlCenter.neighborsOpacity
            enabled: !controlCenter.previewBrightness
            height: 48
            AbstractButton {
                id: dateButton
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, tools.x - 6)
                height: 44
                hoverEnabled: true
                focusPolicy: Qt.NoFocus
                padding: 0
                leftPadding: 5
                // Extra tools and 12-hour clocks can use up the second column.
                // Keep both lines within the same calendar target and header height.
                readonly property int gap: 8
                readonly property bool stacked: timeLabel.implicitWidth + gap + dateLabel.implicitWidth > availableWidth
                Accessible.name: controlCenter.currentTime + "、" + controlCenter.currentDateLabel + "、カレンダー"
                onClicked: controlCenter.calendarRequested()
                background: Item {}
                contentItem: Item {
                    RollingNumber {
                        id: timeLabel
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: dateButton.stacked ? -10 : 0
                        text: controlCenter.currentTime
                        font.family: controlCenter.heroFontFamily
                        font.pixelSize: text.length > 5 ? 20 : 24
                        font.weight: Font.DemiBold
                        font.letterSpacing: -0.65
                        color: StyleTokens.textPrimary
                        animateChanges: !controlCenter.reduceMotion
                    }
                    Text {
                        id: dateLabel
                        x: dateButton.stacked ? 0 : timeLabel.width + dateButton.gap
                        width: Math.min(implicitWidth, Math.max(0, parent.width - x))
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: dateButton.stacked ? 13 : 0
                        opacity: controlCenter.transferringDate ? 0 : 1
                        text: controlCenter.currentDateLabel
                        elide: Text.ElideRight
                        font.family: controlCenter.textFontFamily
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: dateButton.hovered ? StyleTokens.accent : StyleTokens.textPrimary
                    }
                }
            }
            Row {
                id: tools
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3
                AbstractButton {
                    id: weatherChip
                    visible: !!controlCenter.weatherService?.hasData && controlCenter.userConfig.weatherEnabled
                    width: 32; height: 38
                    padding: 0
                    focusPolicy: Qt.NoFocus
                    hoverEnabled: true
                    Accessible.name: "天気 " + (controlCenter.weatherService?.tempString || "")
                    onClicked: controlCenter.weatherRequested()
                    background: Rectangle {
                        radius: width / 2
                        color: Qt.alpha(StyleTokens.textPrimary, weatherChip.hovered ? 0.16 : 0)
                    }
                    contentItem: Item {
                        WeatherIcon {
                            id: weatherSymbol
                            opacity: controlCenter.transferringWeather ? 0 : 1
                            anchors.centerIn: parent
                            weatherType: controlCenter.weatherService?.weatherType || "sunny"
                            glyph: controlCenter.weatherService?.iconGlyph || "\ue30d"
                            iconColor: StyleTokens.textPrimary
                            iconFontFamily: controlCenter.iconFontFamily
                            iconSize: 20
                        }
                    }
                    IslandHint {
                        text: weatherChip.Accessible.name
                        requested: weatherChip.hovered || immediate
                        immediate: controlCenter.keyboardTarget === weatherChip
                    }
                }
                AbstractButton {
                    id: batteryButton
                    width: 42; height: 38
                    visible: controlCenter.batteryCapacity >= 0
                    focusPolicy: Qt.NoFocus
                    hoverEnabled: true
                    padding: 0
                    readonly property bool profiles: controlCenter.profileCardHeight > 0
                    readonly property bool low: controlCenter.batteryCapacity <= 15 && !controlCenter.isCharging
                    readonly property string status: (controlCenter.isCharging ? "充電中 " : "バッテリー ") + controlCenter.batteryCapacity + "%"
                    Accessible.name: status + (profiles ? "、電源モード" : "")
                    onClicked: {
                        if (profiles) controlCenter.toggleBatteryDrawer()
                        else batteryTimer.restart()
                    }
                    background: Rectangle {
                        radius: height / 2
                        color: Qt.alpha(StyleTokens.textPrimary, batteryButton.hovered || controlCenter.batteryDrawerOpen ? 0.16 : 0)
                    }
                    contentItem: Item {
                        Rectangle {
                            anchors.centerIn: parent
                            width: 28; height: 14; radius: 5
                            color: Qt.alpha(StyleTokens.textPrimary, 0.27)
                            Rectangle {
                                width: Math.max(0, Math.min(1, controlCenter.batteryCapacity / 100)) * parent.width
                                height: parent.height
                                radius: Math.min(5, width / 2)
                                color: batteryButton.low ? StyleTokens.danger : StyleTokens.textPrimary
                                Behavior on width {
                                    enabled: batteryButton.visible && !controlCenter.reduceMotion
                                    NumberAnimation { duration: Motion.toggle; easing.type: Easing.OutCubic }
                                }
                                Rectangle {
                                    id: chargeBoundary
                                    width: Math.min(parent.width, 4)
                                    height: parent.height - 3
                                    radius: width / 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.right: parent.right
                                    visible: controlCenter.isCharging && controlCenter.batteryCapacity < 100
                                    color: StyleTokens.accent
                                    opacity: 0.75
                                    SequentialAnimation on opacity {
                                        running: chargeBoundary.visible && !controlCenter.reduceMotion
                                        loops: Animation.Infinite
                                        NumberAnimation { from: 0.25; to: 1; duration: Motion.breathe / 2; easing.type: Easing.InOutSine }
                                        NumberAnimation { from: 1; to: 0.25; duration: Motion.breathe / 2; easing.type: Easing.InOutSine }
                                    }
                                }
                            }
                            Rectangle {
                                x: parent.width + 1; y: 4; width: 2; height: 6; radius: 1
                                color: StyleTokens.textPrimary
                            }
                            Canvas {
                                id: chargeMark
                                anchors.centerIn: parent
                                width: 14; height: 14
                                property real bolt: controlCenter.isCharging ? 1 : 0
                                property real emphasis: batteryButton.low || controlCenter.isCharging ? 1 : 0
                                property color ink: StyleTokens.panel
                                property color outline: StyleTokens.textPrimary
                                opacity: emphasis
                                scale: 0.7 + 0.3 * emphasis
                                Behavior on bolt {
                                    enabled: !controlCenter.reduceMotion
                                    NumberAnimation { duration: Motion.toggle; easing.type: Easing.InOutCubic }
                                }
                                Behavior on emphasis {
                                    enabled: !controlCenter.reduceMotion
                                    NumberAnimation { duration: Motion.exit; easing.type: Easing.OutCubic }
                                }
                                onBoltChanged: requestPaint()
                                onInkChanged: requestPaint()
                                onOutlineChanged: requestPaint()
                                onPaint: {
                                    const c = getContext("2d")
                                    c.reset()
                                    c.clearRect(0, 0, width, height)
                                    c.lineCap = c.lineJoin = "round"
                                    c.beginPath()
                                    c.moveTo(7 + 2 * bolt, 2)
                                    c.lineTo(7 - 3 * bolt, 7)
                                    c.lineTo(7 + 3 * bolt, 7)
                                    c.lineTo(7 - 2 * bolt, 8 + 4 * bolt)
                                    if (bolt < 0.5) { c.moveTo(7, 11); c.lineTo(7, 11.2) }
                                    c.strokeStyle = outline
                                    c.lineWidth = 3.7
                                    c.stroke()
                                    c.strokeStyle = ink
                                    c.lineWidth = 1.9
                                    c.stroke()
                                }
                            }
                        }
                    }
                    Timer { id: batteryTimer; interval: 1500 }
                    IslandHint {
                        text: batteryButton.status
                        requested: batteryButton.hovered || immediate || batteryTimer.running
                        immediate: controlCenter.keyboardTarget === batteryButton
                    }
                }
                CenterAction {
                    id: settingsButton
                    symbol: "settings"
                    keyboardSelected: controlCenter.keyboardTarget === settingsButton
                    width: 38; height: 38
                    glyph: "\uf013"; label: "設定"
                    onClicked: { Quickshell.execDetached(["tide-island-config-app"]); controlCenter.dismissRequested() }
                }
                CenterAction {
                    id: powerButton
                    symbol: "power"
                    keyboardSelected: controlCenter.keyboardTarget === powerButton
                    width: 38; height: 38
                    glyph: "\uf011"; label: "電源"
                    onClicked: controlCenter.powerViewActive = true
                }
            }
        }

        Rectangle {
            id: mediaStrip
            readonly property string title: controlCenter.currentTrack || controlCenter.player?.identity || "再生待ち"
            opacity: controlCenter.neighborsOpacity
            enabled: !controlCenter.previewBrightness
            width: parent.width
            height: 64
            radius: 32
            color: Qt.alpha(StyleTokens.textPrimary, trackButton.hovered ? 0.17 : 0.10)
            border.color: Qt.alpha(StyleTokens.textPrimary, 0.09)

            AbstractButton {
                id: trackButton
                anchors.left: parent.left
                anchors.right: transport.left
                height: parent.height
                padding: 0
                focusPolicy: Qt.NoFocus
                hoverEnabled: true
                Accessible.name: mediaStrip.title + "、プレーヤーを開く"
                onClicked: controlCenter.playerRequested()
                background: Item {}
                contentItem: Item {
                    Rectangle {
                        id: coverFrame
                        x: 8; y: 8; width: 48; height: 48
                        radius: 24
                        color: "transparent"
                        Text {
                            anchors.centerIn: parent
                            visible: cover.status !== Image.Ready
                            text: "\uf001"; color: StyleTokens.accent
                            font.family: controlCenter.iconFontFamily
                            font.pixelSize: 18
                        }
                        Image {
                            id: cover
                            opacity: controlCenter.transferringCover ? 0 : 1
                            anchors.centerIn: parent; width: 36; height: 36
                            fillMode: Image.PreserveAspectCrop
                            source: controlCenter.coverUrl
                            sourceSize.width: 96; sourceSize.height: 96
                            asynchronous: true
                            visible: status === Image.Ready
                        }
                    }
                    Column {
                        anchors.left: coverFrame.right
                        anchors.leftMargin: 10
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3
                        Text {
                            width: parent.width
                            text: mediaStrip.title
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            font.pixelSize: 14
                            font.family: controlCenter.textFontFamily
                            font.weight: Font.DemiBold
                            color: trackButton.hovered ? StyleTokens.accent : StyleTokens.textPrimary
                        }
                        Text {
                            width: parent.width
                            visible: !!text
                            text: controlCenter.currentArtist
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            font.pixelSize: 12
                            font.family: controlCenter.textFontFamily
                            color: StyleTokens.textSecondary
                        }
                    }
                }
            }
            Row {
                id: transport
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3
                CenterAction {
                    id: previousTrack
                    keyboardSelected: controlCenter.keyboardTarget === previousTrack
                    width: 34; height: 34
                    anchors.verticalCenter: parent.verticalCenter
                    glyph: "\uf048"; label: "前の曲"
                    enabled: !!controlCenter.player?.canGoPrevious || !!controlCenter.player?.canSeek
                    onClicked: controlCenter.previousRequested()
                }
                CenterAction {
                    id: playback
                    symbol: "playback"
                    playing: !!controlCenter.player?.isPlaying
                    keyboardSelected: controlCenter.keyboardTarget === playback
                    width: 42; height: 42
                    glyph: controlCenter.player?.isPlaying ? "\uf04c" : "\uf04b"
                    label: controlCenter.player?.isPlaying ? "一時停止" : "再生"
                    enabled: !!controlCenter.player?.canTogglePlaying
                    onClicked: controlCenter.player.togglePlaying()
                }
                CenterAction {
                    id: nextTrack
                    keyboardSelected: controlCenter.keyboardTarget === nextTrack
                    width: 34; height: 34
                    anchors.verticalCenter: parent.verticalCenter
                    glyph: "\uf051"; label: "次の曲"
                    enabled: !!controlCenter.player?.canGoNext
                    onClicked: controlCenter.player.next()
                }
            }
        }

        Item {
            id: controls
            width: parent.width
            // A route spans two square cells and their shared gap.
            readonly property real gap: mainContent.spacing
            readonly property real meterWidth: Math.max(0, (width - 3 * gap) / 4)
            height: (meterWidth + gap) * 3 - gap
            QuickDrawer {
                id: quickDrawer
                opacity: controlCenter.neighborsOpacity
                enabled: !controlCenter.previewBrightness
                x: 0
                width: controls.width - meters.width - controls.gap
                gap: controls.gap
                height: parent.height
                columns: 2
                control: controlCenter
                hub: controlCenter.activityHub
            }
            Row {
                id: meters
                spacing: controls.gap
                anchors.right: parent.right
                height: parent.height
                ControlSliderCard {
                    id: volumeCard
                    opacity: controlCenter.neighborsOpacity
                    enabled: !controlCenter.previewBrightness
                    keyboardSelected: controlCenter.keyboardTarget === volumeCard
                    width: controls.meterWidth; height: parent.height
                    title: "音量"; muted: controlCenter.volumeMuted
                    kind: "volume"
                    value: controlCenter.displayedVolume
                    onInteractionStarted: controlCenter.beginDirectAdjustment()
                    onValueMoved: value => controlCenter.queueVolume(value)
                    onCommitRequested: { volumeApplyTimer.stop(); controlCenter.flushVolume(true) }
                    onCancelRequested: SystemServices.requestVolume()
                }
                ControlSliderCard {
                    id: brightnessCard
                    keyboardSelected: controlCenter.keyboardTarget === brightnessCard
                    available: controlCenter.brightnessLevel >= 0
                    width: controls.meterWidth; height: parent.height
                    title: "明るさ"
                    kind: "brightness"
                    value: controlCenter.displayedBrightness
                    onInteractionStarted: controlCenter.beginDirectAdjustment()
                    onValueMoved: value => controlCenter.queueBrightness(value)
                    onCommitRequested: controlCenter.flushBrightness()
                    onCancelRequested: { brightnessApplyTimer.stop(); SystemServices.requestBrightness() }
                }
            }
        }

        Grid {
            id: routes
            opacity: controlCenter.neighborsOpacity
            enabled: !controlCenter.previewBrightness
            width: parent.width
            columns: 2
            columnSpacing: mainContent.spacing
            rowSpacing: mainContent.spacing
            readonly property real slotWidth: (width - columnSpacing) / 2
            readonly property int slotHeight: 54
            CenterRoute {
                id: wifiCard
                width: routes.slotWidth; height: routes.slotHeight
                keyboardTarget: controlCenter.keyboardTarget
                wifi: true
                showDetail: available && connected && !!controlCenter.wifiCurrentSsid
                title: "Wi-Fi"
                detail: !available ? "利用不可" : !connected ? "オフ" : controlCenter.wifiCurrentSsid || "未接続"
                separateToggle: true
                connected: controlCenter.wifiEnabled
                available: controlCenter.wifiSupported && controlCenter.wifiAvailable
                busy: controlCenter.wifiBusy
                scanning: controlCenter.wifiListRunning
                failed: !!controlCenter.wifiError
                links: [controlCenter.wifiCurrentSsid]
                current: controlCenter.wifiPanelOpen
                onToggleRequested: controlCenter.toggleWifiEnabled()
                onOpenRequested: controlCenter.toggleDetail("wifi")
            }
            CenterRoute {
                id: bluetoothCard
                width: routes.slotWidth; height: routes.slotHeight
                keyboardTarget: controlCenter.keyboardTarget
                glyph: controlCenter.bluetoothGlyph
                showDetail: available && connected && controlCenter.bluetoothStatusText !== "On" && !!controlCenter.bluetoothStatusText
                title: "Bluetooth"
                detail: !available ? "利用不可" : !connected ? "オフ"
                    : controlCenter.bluetoothStatusText === "On" ? "未接続"
                    : controlCenter.bluetoothStatusText === "Scanning" ? "検索中…" : controlCenter.bluetoothStatusText
                separateToggle: true
                connected: controlCenter.bluetoothEnabled
                available: controlCenter.bluetoothAvailable
                busy: controlCenter.bluetoothBusy
                scanning: !!controlCenter.bluetoothAdapter?.discovering
                pairing: !!controlCenter.bluetoothPairAndConnectPath
                failed: !!controlCenter.bluetoothError
                links: controlCenter.bluetoothDeviceValues.filter(d => d?.connected).map(d => d.dbusPath)
                current: controlCenter.bluetoothPanelOpen
                onToggleRequested: controlCenter.toggleBluetoothEnabled()
                onOpenRequested: controlCenter.toggleDetail("bluetooth")
            }
            CenterRoute {
                id: audioRoute
                width: routes.slotWidth; height: routes.slotHeight
                keyboardTarget: controlCenter.keyboardTarget
                glyph: "\uf025"
                title: "音声出力"
                detail: controlCenter.activityHub?.audioOutput || "出力先を選択"
                current: controlCenter.detailKind === "audio"
                onOpenRequested: controlCenter.toggleDetail("audio")
            }
            CenterRoute {
                id: displayRoute
                width: routes.slotWidth; height: routes.slotHeight
                keyboardTarget: controlCenter.keyboardTarget
                glyph: "\uf108"
                title: "画面出力"
                detail: controlCenter.activityHub?.videoOutput || "ウィンドウを移動"
                current: controlCenter.detailKind === "video"
                onOpenRequested: controlCenter.toggleDetail("video")
            }
        }

        Item {
            id: batteryDrawer
            width: parent.width
            opacity: controlCenter.neighborsOpacity
            enabled: !controlCenter.previewBrightness
            height: controlCenter.profileCardHeight * controlCenter.batteryDrawerProgress
            visible: height > 0
            clip: true

            Rectangle {
                id: batteryModeCard
                width: parent.width
                height: controlCenter.profileCardHeight
                y: parent.height - height
                radius: 23
                color: Qt.alpha(StyleTokens.textPrimary, 0.10)
                opacity: Math.min(1, controlCenter.batteryDrawerProgress * 1.4)
                readonly property bool available: controlCenter.batteryTlpAvailable && !controlCenter.batteryModeBusy
                readonly property bool failed: !!controlCenter.batteryModeError
                readonly property int selected: modeDrag.active ? Math.max(0, Math.min(2,
                    Math.floor(modeDrag.centroid.position.x * 3 / modes.width))) : controlCenter.batteryModeIndex

                Text {
                    id: modeTitle
                    x: 16; y: 9
                    text: "電源モード"
                    color: StyleTokens.textPrimary
                    font.family: controlCenter.textFontFamily
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                Text {
                    anchors.left: modeTitle.right
                    anchors.leftMargin: 12
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: modeTitle.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    elide: Text.ElideRight
                    font.pixelSize: 12
                    font.family: controlCenter.textFontFamily
                    color: batteryModeCard.failed ? StyleTokens.error : StyleTokens.textSecondary
                    text: !controlCenter.batteryTlpAvailable ? controlCenter.batteryModeStatusText
                        : batteryModeCard.failed ? "切り替えに失敗しました"
                        : controlCenter.batteryModeInfoMessage || controlCenter.batteryModeStatusText
                    ToolTip.visible: batteryModeCard.failed && modeHover.hovered
                    ToolTip.text: controlCenter.batteryModeError
                    HoverHandler { id: modeHover }
                }
                // Move one shared fill between fixed controls. The check
                // stays on the confirmed profile until the service replies.
                Rectangle {
                    id: modeHighlight
                    visible: controlCenter.batteryTlpAvailable
                    width: (modes.width - modes.spacing * 2) / 3
                    height: modes.height
                    radius: height / 2
                    color: StyleTokens.accent
                    x: modes.x + batteryModeCard.selected * (width + modes.spacing)
                    y: modes.y
                    Behavior on x {
                        enabled: !controlCenter.reduceMotion && !controlCenter.keyboardNavigating
                            && controlCenter.batteryDrawerOpen && !modeDrag.active
                        NumberAnimation { duration: Motion.toggle; easing.type: Easing.InOutCubic }
                    }
                }
                Row {
                    id: modes
                    x: 7; y: 32
                    width: parent.width - 14
                    height: 36
                    spacing: 4
                    Repeater {
                        model: 3
                        delegate: AbstractButton {
                            id: mode
                            required property int index
                            readonly property bool current: controlCenter.batteryTlpAvailable && index === controlCenter.batteryModeAppliedIndex
                            readonly property bool overFill: modeHighlight.visible && Math.abs(modeHighlight.x - modes.x - x) <= width / 2
                            width: (modes.width - 2 * modes.spacing) / 3
                            height: modes.height
                            padding: 0
                            hoverEnabled: true
                            focusPolicy: Qt.NoFocus
                            enabled: batteryModeCard.available
                            text: controlCenter.batteryModeLabel(index)
                            Accessible.name: text
                            Accessible.checkable: true
                            Accessible.checked: current
                            onClicked: controlCenter.selectBatteryMode(index)
                            background: Rectangle {
                                radius: height / 2
                                color: Qt.alpha(StyleTokens.textPrimary, mode.overFill ? 0 : mode.hovered || mode.down ? 0.18 : 0.09)
                                Behavior on color {
                                    enabled: !controlCenter.reduceMotion
                                    ColorAnimation { duration: Motion.hover }
                                }
                            }
                            contentItem: Text {
                                text: (mode.current ? "✓  " : "") + mode.text
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                font.family: controlCenter.textFontFamily
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                color: mode.overFill ? StyleTokens.onAccent
                                    : mode.enabled ? StyleTokens.textPrimary : StyleTokens.textSecondary
                            }
                        }
                    }
                    DragHandler {
                        id: modeDrag
                        target: null
                        enabled: batteryModeCard.available
                        yAxis.enabled: false
                        onGrabChanged: (transition, point) => {
                            if (transition === PointerDevice.UngrabExclusive)
                                controlCenter.selectBatteryMode(Math.floor(point.position.x * 3 / modes.width))
                        }
                    }
                }
            }
        }
    }
    Rectangle {
        id: keyboardFocusRing
        z: 80
        color: StyleTokens.transparent
        readonly property real focusMargin: 3
        radius: target && target.radius !== undefined && target.radius > 0
            ? target.radius + focusMargin
            : StyleTokens.radiusModule + focusMargin
        border.width: 2
        border.color: StyleTokens.accent
        readonly property var target: controlCenter.showCondition && controlCenter.activeFocus
            && !controlCenter.previewBrightness && controlCenter.keyboardNavigating && !controlCenter.keyboardHintsVisible
            && !controlCenter.powerViewActive && !controlCenter.anyConnectivityPanelOpen
            ? controlCenter.keyboardTargets()[controlCenter.normalizedKeyboardSelection()].item : null
        visible: !!target
        parent: target || controlCenter
        anchors.fill: parent
        anchors.margins: -focusMargin

    }

    Repeater {
        model: controlCenter.keyboardHintsVisible && !controlCenter.powerViewActive
            ? controlCenter.keyboardTargets() : []
        delegate: Rectangle {
            required property var modelData
            z: 100
            width: hintText.implicitWidth + 10
            height: 20
            radius: 6
            color: StyleTokens.accent
            x: modelData.item.mapToItem(controlCenter, modelData.item.width, 0).x - width / 2
            y: modelData.item.mapToItem(controlCenter, 0, 0).y - height / 2
            border.width: 1
            border.color: StyleTokens.textPrimaryBright

            Text {
                id: hintText
                anchors.centerIn: parent
                text: modelData.hint
                color: StyleTokens.onAccent
                font.family: controlCenter.textFontFamily
                font.pixelSize: 11
                font.weight: Font.Bold
            }
        }
    }

    PowerMenu {
        id: powerKeyboardView
        anchors.fill: parent
        visible: controlCenter.powerViewActive
        provider: controlCenter
    }
}
