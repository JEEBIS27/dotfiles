import QtQuick
import IslandBackend
import Quickshell
import Quickshell.Io

Scope {
    id: hub
    property var items: []
    property var auth: []
    property var authCache: []
    property var history: []
    property var drafts: ({})
    property string audioOutput: ""
    property string videoOutput: ""
    // Both requests can be in flight when the center opens.
    property var audioChoices: null
    property var videoChoices: null
    property string errorText: ""
    property double clock: Date.now()
    property int awakeMinutes: 0
    property double awakeUntil: 0
    readonly property bool awake: awakeUntil < 0 || awakeUntil > clock
    property bool recording: false
    property bool stoppingRecording: false
    property bool startingRecording: false
    property double recordingStarted: 0
    property string recordResult: ""
    readonly property string recordPhase: recordResult || (stoppingRecording ? "saving"
        : recording ? "recording" : startingRecording ? "starting" : "")
    function finishRecording(result) {
        recordResult = result
        clearRecordingResult.interval = result === "saved" ? 1800 : 2400
        clearRecordingResult.restart()
    }
    Timer { id: clearRecordingResult; onTriggered: hub.recordResult = "" }
    property bool silent: false
    property double lastUnsilenced: 0
    property bool locked: false
    property bool capturing: false
    property bool sharing: false
    property bool game: false
    readonly property bool desktopSources: Quickshell.env("TIDE_DESKTOP_SOURCES") === "1"
    property var rules: ({})
    property int snoozes: 0
    readonly property bool privateMode: locked || capturing || sharing
    readonly property bool quiet: silent || game
    function context() {
        send({op:"context", locked:locked, quiet:silent, recording:capturing})
    }
    onLockedChanged: context()
    onCapturingChanged: context()
    onSilentChanged: context()
    onQuietChanged: if (!quiet) lastUnsilenced = Date.now()
    onPrivateModeChanged: {
        if (privateMode) {
            errorText = ""
            auth = []
            authCache = []
            history = []
            items = items.filter(r => r.category === "privacy")
        } else lastUnsilenced = Date.now()
    }
    function keepAwake(minutes) {
        awakeMinutes = minutes
        awakeUntil = minutes <= 0 ? minutes : Date.now() + minutes * 60000
    }
    function send(command) {
        if (broker.running) broker.write(JSON.stringify(command) + "\n")
    }
    readonly property int notificationDuration: UserConfig.durations.notificationDurationMs
    onNotificationDurationChanged: send({op: "duration", ms: notificationDuration})
    function report(message) {
        if (privateMode) return
        errorText = String(message).replace(/\s+/g, " ").trim()
        errorTimeout.restart()
    }
    function toggleRecording() {
        if (stoppingRecording) return;
        if (recorder.running) {
            stoppingRecording = true;
            recorder.signal(2);
        } else if (startingRecording) {
            startCapture.stop();
            startingRecording = false;
        } else {
            clearRecordingResult.stop()
            recordResult = ""
            startingRecording = true;
            startCapture.restart();
        }
    }
    Timer {
        id: startCapture
        interval: 400
        onTriggered: {
            const screens = Quickshell.screens;
            recorder.command = ["tide-record", screens.length === 1 ? screens[0].name : ""];
            recorder.running = true;
        }
    }
    Process {
        id: recorder
        stderr: SplitParser {
            onRead: data => console.info("Screen recorder:", data)
        }
        stdout: SplitParser {
            onRead: data => {
                const message = JSON.parse(data);
                if (message.recording) {
                    hub.recording = true;
                    hub.startingRecording = false;
                    hub.recordingStarted = Date.now();
                } else if (message.saved) {
                    hub.finishRecording("saved")
                    Quickshell.execDetached(["notify-send", "Screen recording saved", message.saved]);
                } else if (message.error) {
                    hub.finishRecording("error")
                    hub.report(message.error);
                    Quickshell.execDetached(["notify-send", "Screen recording failed", message.error]);
                }
            }
        }
        onExited: {
            hub.recording = false;
            hub.startingRecording = false;
            hub.stoppingRecording = false;
        }
    }
    Timer { interval: 1000; repeat: true; running: true; onTriggered: hub.clock = Date.now() }
    Timer { id: errorTimeout; interval: 5500; onTriggered: hub.errorText = "" }
    Timer { id: retry; interval: 750; onTriggered: broker.running = true }
    Process {
        id: broker
        command: ["tide-activity", "serve"]
        onStarted: {
            hub.context()
            hub.send({op: "duration", ms: hub.notificationDuration})
        }
        stdinEnabled: true
        running: true
        stdout: SplitParser {
            onRead: data => {
                const msg = JSON.parse(data)
                if (msg.items !== undefined) {
                    hub.sharing = !!msg.sharing
                    hub.game = !!msg.game
                    hub.snoozes = msg.snoozes || 0
                    hub.rules = msg.rules || ({})
                    const pending = new Set(msg.items.filter(row => row.token).map(row => row.token))
                    for (const token of Object.keys(hub.drafts))
                        if (!hub.privateMode && !pending.has(token)) delete hub.drafts[token]
                    hub.items = hub.privateMode ? msg.items.filter(r => r.category === "privacy") : msg.items
                    hub.history = hub.privateMode ? [] : msg.history
                }
                if (msg.auth !== undefined && !hub.privateMode) {
                    hub.auth = msg.auth
                    hub.authCache = msg.authCache
                }
                if (msg.outputs !== undefined) {
                    const selected = msg.outputs.find(item => item.selected)
                    if (msg.outputKind === "audio") {
                        hub.audioOutput = selected?.label || ""
                        hub.audioChoices = msg.outputs
                    } else if (msg.outputKind === "video") {
                        hub.videoOutput = selected?.id || ""
                        hub.videoChoices = msg.outputs
                    }
                }
                if (msg.error) hub.report(msg.error)
            }
        }
        onExited: {
            hub.items = []
            hub.history = []
            hub.auth = []
            hub.authCache = []
            retry.restart()
        }
    }
}
