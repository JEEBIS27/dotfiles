import QtQuick
import Quickshell.Bluetooth

ConnectionRow {
    id: root

    property var provider: null
    property var device: null
    property string section: "available"

    readonly property bool paired: !!device && !!(device.paired || device.bonded)
    readonly property bool connecting: !!device && device.state === BluetoothDeviceState.Connecting
    readonly property bool disconnecting: !!device && device.state === BluetoothDeviceState.Disconnecting
    readonly property bool busy: !!device && (device.pairing || connecting || disconnecting)
    readonly property string pendingPath: provider ? provider.bluetoothPairAndConnectPath : ""
    readonly property bool anotherOperationActive: pendingPath.length > 0
        && !!device && pendingPath !== device.dbusPath

    current: !!device && device.connected
    battery: provider && device && device.batteryAvailable ? provider.bluetoothBatteryPercent(device) : -1
    persistentSubtitle: busy || (!!device && !!provider && !provider.bluetoothDeviceHasFriendlyName(device))
    canForget: paired && !current && enabled
    enabled: !!provider && !!device && provider.bluetoothEnabled && !busy && !anotherOperationActive
    glyph: provider ? provider.bluetoothGlyph : ""
    text: provider && device ? provider.bluetoothDeviceName(device) : ""
    subtitle: {
        if (!provider || !device) return "";
        const parts = [];
        if (device.pairing) parts.push("ペアリング中");
        else if (connecting) parts.push("接続しています");
        else if (disconnecting) parts.push("切断しています");
        else parts.push(current ? "接続中" : paired ? "ペアリング済み" : "未接続");
        if (battery >= 0) parts.push(battery + "%");
        if (!provider.bluetoothDeviceHasFriendlyName(device)) {
            const address = provider.bluetoothDeviceAddress(device);
            if (address) parts.push(address);
        }
        return parts.join("  ·  ");
    }
    actionText: busy ? "" : current ? "切断" : paired ? "接続" : "ペアリング"
    onClicked: provider.handleBluetoothDevicePressed(device)
    onForgetRequested: provider.forgetBluetoothDevice(device)
}
