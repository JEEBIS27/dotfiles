pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import Quickshell.Services.Mpris
import IslandBackend
import "../island"
import "../common/SpotifyTrack.js" as SpotifyTrack

Scope {
    id: root
    property var weatherService: null
    readonly property bool locked: sessionLock.locked
    readonly property bool secure: sessionLock.secure
    property bool savedWatchFiles: true
    property bool unlockAuthorized: false
    property var activityHub: null
    readonly property bool remoteEnabled: Quickshell.env("TIDE_REMOTE_ENABLE") === "1"
    property int screenVersion: 0
    property bool phoneWaiting: false
    property bool phoneApproved: false
    property double lastSample: 0
    property bool remoteLease: false
    property string pendingLockSource: ""

    // Only the child connected to the root verifier can return a grant.
    // No exported IPC method, signal on the view or file can unlock Tide.
    Process {
        id: phone
        command: ["/run/current-system/sw/bin/tide-phone-session"]
        stdinEnabled: true
        running: root.remoteEnabled
        stdout: SplitParser {
            onRead: line => {
                let message
                try { message = JSON.parse(line) } catch (_) { return }
                root.phoneWaiting = sessionLock.secure && message.waiting === true
                const age = Date.now() - message.sample
                if (message.version !== root.screenVersion || !Number.isFinite(age)
                        || age < 0 || age >= 2500 || message.sample <= root.lastSample) return
                root.lastSample = message.sample
                if (message.action === "lock") {
                    // Never log data from a message. Older helpers omit source.
                    root.lockFrom(message.source === "boottime" ? "boottime"
                                  : message.source === "phone" ? "phone" : "unknown")
                } else if (message.action === "awake" && message.validMs > age
                           && [0, 30, 60, -1].includes(message.minutes)) {
                    root.activityHub?.keepAwake(message.minutes)
                } else if (message.action === "unlock" && message.validMs > age
                           && [5, 15, 30].includes(message.minutes)
                           && sessionLock.locked && sessionLock.secure && !root.unlockAuthorized) {
                    const limit = message.minutes * 60000
                    const remaining = message.relockMs ?? limit
                    if (!Number.isInteger(remaining) || remaining <= 0) return
                    authentication.cancel()
                    root.clearInputs()
                    root.phoneApproved = true
                    root.remoteLease = true
                    root.unlockAuthorized = true
                    expiry.interval = Math.min(remaining, limit)
                    expiry.restart()
                    approvedMark.restart()
                }
            }
        }
        onExited: {
            root.phoneWaiting = false
            if (root.remoteLease || expiry.running) root.lockFrom("helper-exit")
            if (root.remoteEnabled) reconnect.restart()
        }
    }
    Timer { id: reconnect; interval: 3000; onTriggered: phone.running = true }
    Timer {
        interval: 850; repeat: true; running: root.remoteEnabled && phone.running
        onTriggered: {
            if (sessionLock.secure !== sessionLock.locked || root.unlockAuthorized) return
            const hub = root.activityHub
            const awake = hub?.awake ? hub.awakeMinutes : 0
            phone.write(JSON.stringify({version: root.screenVersion, locked: sessionLock.secure,
                sample: Date.now(), awake: awake, awakeSeconds: awake > 0
                    ? Math.max(0, Math.ceil((hub.awakeUntil - Date.now()) / 1000)) : 0}) + "\n")
        }
    }
    Timer {
        id: approvedMark
        interval: transition.reducedMotion ? 1 : 440
        onTriggered: if (root.phoneApproved && root.unlockAuthorized && sessionLock.secure) transition.beginExit()
    }
    Timer { id: expiry; onTriggered: root.lockFrom("shell-timer") }
    property bool capsLock: false
    property bool capsProbePending: false
    signal lockFailed(string reason)
    signal clearInputs()

    function lock() {
        // Manual requests, idle, before-sleep and the systemd fallback use
        // the same local lock IPC. Do not infer who initiated a request.
        lockFrom("desktop")
    }

    function lockFrom(source) {
        screenVersion++
        phoneWaiting = false
        expiry.stop()
        if (sessionLock.locked) {
            if (phoneApproved) {
                approvedMark.stop()
                phoneApproved = false
                remoteLease = false
                console.info("Jeebis Remote unlock cancelled", source)
                unlockAuthorized = false
                transition.enter()
            }
            return
        }
        pendingLockSource = remoteLease || source !== "desktop" ? source : ""
        UserConfig.reload();
        savedWatchFiles = Quickshell.watchFiles;
        unlockAuthorized = false;
        // Do not hot-reload the password conversation while a user is typing.
        Quickshell.watchFiles = false;
        sessionLock.locked = true;
        acquisitionTimeout.restart();
    }

    // Keyboard LEDs mirror the compositor's lock state on every Linux backend, so
    // this works the same under Hyprland and niri without compositor IPC.
    function probeCapsLock() {
        if (!sessionLock.locked) return;
        if (capsProbe.running) capsProbePending = true;
        else capsProbe.running = true;
    }
    Process {
        id: capsProbe
        command: ["sh", "-c", "cat /sys/class/leds/*::capslock/brightness 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: root.capsLock = sessionLock.secure && this.text.split("\n").some(line => line.trim() !== "" && line.trim() !== "0")
        }
        onRunningChanged: if (!running && root.capsProbePending) {
            root.capsProbePending = false;
            running = true;
        }
    }
    Timer { id: capsDebounce; interval: 40; onTriggered: root.probeCapsLock() }

    function runPowerAction(action) {
        // Only an established, secure lock may act; the view merely asks.
        if (!sessionLock.secure || root.unlockAuthorized || !(UserConfig.lockScreen.showPowerActions ?? true)) return;
        const commands = {
            suspend: ["systemctl", "suspend"],
            reboot: ["systemctl", "reboot"],
            poweroff: ["systemctl", "poweroff"]
        };
        if (commands[action]) Quickshell.execDetached(commands[action]);
    }

    PamContext { id: pamContext; config: "tide-island" }
    LockScreenTransition {
        id: transition
        active: sessionLock.secure
        onExitFinished: {
            // The visual timeline has no authority to unlock on its own.
            if (root.unlockAuthorized && sessionLock.secure && sessionLock.locked)
                sessionLock.locked = false;
        }
    }
    LockAuthentication {
        id: authentication
        pam: pamContext
        successResult: PamResult.Success
        sessionLocked: sessionLock.secure
        onClearInputs: root.clearInputs()
        onAuthenticated: {
            if (sessionLock.secure && !root.unlockAuthorized) {
                root.unlockAuthorized = true;
                root.clearInputs();
                transition.beginExit();
            }
        }
    }
    Timer {
        id: acquisitionTimeout
        interval: 5000
        onTriggered: {
            if (!sessionLock.secure) {
                if (root.pendingLockSource) {
                    console.warn("Jeebis Remote lock not confirmed", root.pendingLockSource)
                    root.pendingLockSource = ""
                }
                sessionLock.locked = false;
                Quickshell.watchFiles = root.savedWatchFiles;
                root.lockFailed("The compositor did not accept the session lock. Another locker may already be active.");
            }
        }
    }
    // System gauges sample only while the lock is up and the widget is enabled.
    readonly property bool statsWanted: sessionLock.secure && (UserConfig.lockScreen.showSystem ?? true)
    onStatsWantedChanged: SystemStats.setClientActive("lock-screen", statsWanted, statsWanted)
    Loader {
        id: mediaLoader
        active: sessionLock.locked
        sourceComponent: IslandMprisController { expanded: true; clientId: "lock-screen" }
    }

    WlSessionLock {
        id: sessionLock
        onSecureChanged: {
            root.screenVersion++
            root.phoneWaiting = false
            if (!secure) {
                if (root.remoteLease) console.info("Jeebis Remote unlock confirmed")
                return
            }
            if (root.pendingLockSource) {
                console.info("Jeebis Remote lock confirmed", root.pendingLockSource)
                root.pendingLockSource = ""
            }
            root.remoteLease = false
            acquisitionTimeout.stop();
            root.probeCapsLock();
        }
        onLockedChanged: {
            if (!locked) {
                capsDebounce.stop();
                root.capsProbePending = false;
                root.capsLock = false;
                root.phoneApproved = false;
                root.unlockAuthorized = false;
                authentication.cancel();
                root.clearInputs();
                Quickshell.watchFiles = root.savedWatchFiles;
            }
        }

        WlSessionLockSurface {
            id: surface
            color: StyleTokens.panel
            LockScreenView {
                id: view
                anchors.fill: parent
                settings: UserConfig.lockScreen
                styleTokens: StyleTokens
                interactive: sessionLock.secure && !root.unlockAuthorized
                entrance: transition.entrance
                departure: transition.departure
                unlocking: transition.exiting
                userName: Quickshell.env("USER") || "User"
                homePath: Quickshell.env("HOME")
                wallpaperPath: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/jeebis-theme/current/lock-wallpaper"
                textFont: UserConfig.textFontFamily
                timeFont: UserConfig.timeFontFamily
                busy: authentication.busy
                retryBlocked: authentication.retryBlocked
                authMessage: authentication.message
                authError: authentication.failed
                prompt: authentication.prompt
                responseVisible: authentication.responseVisible
                capsLock: root.capsLock

                readonly property var media: mediaLoader.item
                readonly property var player: media ? media.activePlayer : null
                readonly property string spotifyUri: SpotifyTrack.currentUri(player)
                trackTitle: media ? media.currentTrack : ""
                trackArtist: media ? media.currentArtist : ""
                albumArt: media ? media.currentArtUrl : ""
                playing: player !== null && player.playbackState === MprisPlaybackState.Playing
                canPlay: player !== null && player.canControl && (player.canTogglePlaying || (playing ? player.canPause : player.canPlay))
                canPrevious: player !== null && player.canControl && player.canGoPrevious
                canNext: player !== null && player.canControl && player.canGoNext
                canFavorite: SpotifyTrack.isSpotifyPlayer(player) && spotifyUri !== ""
                    && SpotifyBridge.connected && SpotifyBridge.stateKnown
                    && SpotifyBridge.trackUri === spotifyUri && !SpotifyBridge.busy
                favorite: canFavorite && SpotifyBridge.liked
                favoriteHint: canFavorite ? (favorite ? "Remove from favorites" : "Add to favorites") : "Favorite · requires connected Spotify"
                progress: media ? media.trackProgress : 0
                elapsed: media ? media.timePlayed : "0:00"
                duration: media ? media.timeTotal : "0:00"

                readonly property var weather: root.weatherService
                weatherReady: weather !== null && weather.weatherEnabled && weather.hasData
                weatherStale: weatherReady && weather.isStale
                temperature: weatherReady ? weather.tempString : "--"
                weatherCondition: weatherReady ? weather.condition : weather && !weather.weatherEnabled ? "Weather is disabled" : "Weather unavailable"
                weatherLocation: weatherReady ? weather.displayLocation : "Local weather"
                weatherType: weatherReady ? weather.weatherType : "cloudy"
                weatherRange: weatherReady ? weather.rangeString : ""
                feelsLike: weatherReady ? weather.feelsLikeString : "--"
                humidity: weatherReady ? weather.humidity + "%" : "--"
                forecast: weatherReady ? weather.forecast : []
                sunrise: weatherReady ? weather.sunrise : ""
                sunset: weatherReady ? weather.sunset : ""
                cpuUsage: SystemStats.statsError === "" ? SystemStats.cpuUsage : -1
                memoryUsage: SystemStats.statsError === "" ? SystemStats.ramUsage : -1
                storageUsage: SystemStats.storageError === "" && SystemStats.storageUsage >= 0 ? SystemStats.storageUsage / 100 : -1
                hasBattery: SysBackend.batteryCapacity >= 0
                batteryPercent: SysBackend.batteryCapacity
                charging: SysBackend.batteryStatus === "Charging" || SysBackend.batteryStatus === "Full"

                onSubmitted: response => authentication.submit(response)
                onCancelAuthentication: authentication.cancel()
                onPreviousRequested: if (canPrevious) media.previous()
                onNextRequested: if (canNext) player.next()
                onPlayPauseRequested: {
                    if (!canPlay) return;
                    if (player.canTogglePlaying) player.togglePlaying();
                    else if (playing && player.canPause) player.pause();
                    else if (player.canPlay) player.play();
                }
                onFavoriteRequested: if (canFavorite) SpotifyBridge.setFavorite(spotifyUri, !favorite)
                onPowerRequested: action => root.runPowerAction(action)
                onInputActivity: capsDebounce.restart()

                Timer { interval: 1000; running: true; repeat: true; onTriggered: view.now = new Date() }
                Connections { target: root; function onClearInputs() { view.clearInput(); } }
                Connections {
                    target: surface
                    function onVisibleChanged() {
                        if (!surface.visible) return;
                        view.focusInput();
                        view.wake();
                        root.probeCapsLock();
                    }
                }
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.max(16, parent.height * .035)
                width: 62; height: 62; radius: 31
                visible: root.phoneWaiting || root.phoneApproved
                color: StyleTokens.panel
                opacity: 1 - transition.departure
                Accessible.role: Accessible.StaticText
                Accessible.name: root.phoneApproved ? "スマホで本人確認済み" : "スマホの承認待ち"
                AuthGlyph {
                    anchors.centerIn: parent
                    width: 40; height: 40
                    identity: "remote"
                    phase: root.phoneApproved ? "success" : "waiting"
                }
            }
        }
    }
}
