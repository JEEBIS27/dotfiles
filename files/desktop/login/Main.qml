// Tide's display-only view; SDDM owns login and session creation.
import QtQuick
import QtQuick.Controls
import QtQuick.VirtualKeyboard
import "TideLock"
import "Palette.js" as Palette

Rectangle {
    id: root
    color: "#202125"
    property bool authenticating: false
    property bool keyboardRequested: false
    property string failureMessage: ""
    property date now: new Date()
    readonly property var themeTokens: {
        const tokens = Object.assign({}, Palette.tokens);
        if (typeof config === "undefined" || typeof config.stringValue !== "function")
            return tokens;
        for (const key of Object.keys(tokens)) {
            const value = config.stringValue("Tide_" + key);
            if (key === "compactLock" && /^(true|false)$/.test(value))
                tokens[key] = value === "true";
            else if (typeof tokens[key] === "string" && /^#[0-9a-f]{6}$/i.test(value))
                tokens[key] = value;
        }
        return tokens;
    }
    Timer { interval: 1000; running: true; repeat: true; onTriggered: root.now = new Date() }
    function submit(secret: string) {
        if (authenticating || !user.selectedName || !session.selectedName) return;
        failureMessage = "";
        authenticating = true;
        keyboardRequested = false;
        Qt.inputMethod.hide();
        lockView.clearInput();
        sddm.login(user.selectedName, secret, session.selectedIndex);
    }
    Connections {
        target: sddm
        function onLoginFailed() {
            root.authenticating = false;
            root.failureMessage = "Login failed. Try again.";
            lockView.focusInput();
        }
    }
    WeatherService { id: weather }
    LockScreenView {
        id: lockView
        objectName: "tideLoginView"
        width: parent.width
        height: keyboard.visible ? keyboard.y : parent.height
        userName: user.selectedName
        now: root.now
        wallpaperPath: "/var/lib/jeebis-theme/current/lock-wallpaper"
        styleTokens: root.themeTokens
        busy: root.authenticating
        authError: root.failureMessage.length > 0
        authMessage: root.failureMessage
        prompt: "Password"
        allowEmptyPassword: true
        allowSuspend: sddm.canSuspend
        allowReboot: sddm.canReboot
        allowPowerOff: sddm.canPowerOff
        accountSelectable: user.count > 1
        onAccountSelectionRequested: anchor => user.openAbove(anchor, true)
        weatherReady: weather.hasData
        weatherStale: weather.isStale
        weatherCondition: weather.condition
        weatherLocation: weather.displayLocation
        weatherType: weather.weatherType
        temperature: weather.tempString
        feelsLike: weather.feelsLikeString
        humidity: weather.humidity + "%"
        weatherRange: weather.rangeString
        forecast: weather.forecast
        settings: ({showMusic: false, showWeather: weatherReady, showSystem: false,
                    showBattery: false, idleDim: false})
        auxiliaryActions: Row {
            spacing: 10
            visible: !keyboard.visible
            LockAction {
                id: sessionButton
                objectName: "loginSessionButton"
                glass: true
                glyph: "session"
                text: session.selectedName ? "Session: " + session.selectedName : "Select session"
                styleTokens: root.themeTokens
                visible: session.count > 1
                enabled: !root.authenticating
                onClicked: session.openAbove(sessionButton, false)
            }
            LockAction {
                objectName: "loginKeyboardButton"
                glass: true
                glyph: "keyboard"
                text: "On-screen keyboard"
                styleTokens: root.themeTokens
                enabled: !root.authenticating
                onClicked: {
                    root.keyboardRequested = true;
                    lockView.focusInput();
                    Qt.inputMethod.show();
                }
            }
        }
        onSubmitted: response => root.submit(response)
        onCancelAuthentication: root.failureMessage = ""
        onPowerRequested: action => {
            if (action === "suspend" && sddm.canSuspend) sddm.suspend();
            if (action === "reboot" && sddm.canReboot) sddm.reboot();
            if (action === "poweroff" && sddm.canPowerOff) sddm.powerOff();
        }
    }
    component ChoiceMenu: Menu {
        id: choice
        property var entries
        property int selectedIndex: Math.max(0, entries.lastIndex)
        readonly property string selectedName: selectedIndex >= 0 && selectedIndex < count ? itemAt(selectedIndex).text : ""
        signal selected()
        width: 224
        palette.window: root.themeTokens.panel
        palette.windowText: root.themeTokens.textPrimary
        palette.highlight: root.themeTokens.module
        palette.highlightedText: root.themeTokens.textPrimary

        function openAbove(anchor, centered) {
            const x = centered ? (anchor.width - width) / 2 : anchor.width - width;
            popup(anchor, x, -implicitHeight - 8);
        }

        Instantiator {
            model: choice.entries
            delegate: MenuItem {
                required property int index
                required property string name
                text: name
                checkable: true
                checked: choice.selectedIndex === index
                onTriggered: {
                    choice.selectedIndex = index;
                    choice.selected();
                }
            }
            onObjectAdded: (index, item) => choice.insertItem(index, item)
            onObjectRemoved: (index, item) => choice.removeItem(item)
        }
        onClosed: lockView.focusInput()
    }
    ChoiceMenu {
        id: user
        objectName: "loginUser"
        entries: userModel
        Accessible.name: "Select user"
        onSelected: {
            lockView.clearInput();
            root.failureMessage = "";
        }
    }
    ChoiceMenu {
        id: session
        objectName: "loginSession"
        entries: sessionModel
        Accessible.name: "Select session"
    }
    InputPanel {
        id: keyboard
        objectName: "loginKeyboard"
        visible: root.keyboardRequested && active
        z: 10
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(root.width, 900)
        y: visible ? root.height - height : root.height
        onActiveChanged: if (!active) root.keyboardRequested = false
    }
}
