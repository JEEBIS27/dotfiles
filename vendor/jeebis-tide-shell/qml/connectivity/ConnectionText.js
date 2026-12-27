.pragma library

// Keep unknown service and driver diagnostics intact. Device names and SSIDs
// are data, so display the result as plain text.
const messages = {
    "No Wi-Fi device is available.": "Wi-Fi アダプターが見つかりません。",
    "No supported Wi-Fi backend was detected.": "対応する Wi-Fi サービスが見つかりません。",
    "Detected ConnMan, but this panel currently only supports NetworkManager.": "ConnMan を検出しました。このパネルでは NetworkManager を使用してください。",
    "Wi-Fi control is unavailable.": "Wi-Fi を操作できません。",
    "Wi-Fi turned on.": "Wi-Fi をオンにしました。",
    "Wi-Fi turned off.": "Wi-Fi をオフにしました。",
    "Disconnected from Wi-Fi.": "Wi-Fi の接続を切りました。",
    "Turn on Wi-Fi first.": "先に Wi-Fi をオンにしてください。",
    "Hidden networks are not supported in this panel yet.": "このパネルでは非公開ネットワークに接続できません。",
    "Selected network is no longer available.": "選択したネットワークが見つかりません。",
    "WEP networks aren't supported by this panel.": "このパネルでは WEP ネットワークに接続できません。",
    "802.1X networks need to be provisioned first.": "先に 802.1X の接続設定を行ってください。",
    "Provision this 802.1X network in iwd first, then connect again.": "iwd で 802.1X を設定してから、もう一度接続してください。",
    "This enterprise network still needs to be provisioned in iwd.": "このネットワークの認証設定を iwd で行ってください。",
    "Unable to register the iwd passphrase agent.": "iwd のパスワード認証を開始できませんでした。",
    "Failed to export the iwd passphrase agent.": "iwd のパスワード認証を開始できませんでした。",
    "Enter a password first.": "パスワードを入力してください。",
    "Unable to update Wi-Fi state.": "Wi-Fi を切り替えられませんでした。",
    "Unable to disconnect Wi-Fi.": "Wi-Fi を切断できませんでした。",
    "Unable to connect to the selected Wi-Fi network.": "選択したネットワークに接続できませんでした。",
    "Unable to open the Wi-Fi authentication dialog.": "Wi-Fi の認証画面を開けませんでした。",
    "Saved Wi-Fi connection details are unavailable.": "保存済みの Wi-Fi 設定を取得できません。",
    "Unable to activate the saved Wi-Fi connection.": "保存済みの設定で Wi-Fi に接続できませんでした。",
    "No Bluetooth adapter is available.": "Bluetooth アダプターが見つかりません。",
    "Turn on Bluetooth first.": "先に Bluetooth をオンにしてください。",
    "Scanning for nearby devices...": "周辺の機器を検索中…",
    "Pairing failed or was canceled.": "ペアリングに失敗したか、キャンセルされました。",
    "Paired successfully, but the connection failed. Make sure the device is still ready to connect.": "ペアリングできました。接続に失敗したため、機器の状態を確認してください。",
    "Bluetooth pairing or connection timed out. Put the device back in pairing mode and try again.": "接続がタイムアウトしました。機器をペアリングモードに戻して再試行してください。",
    "The system D-Bus is unavailable.": "システムの D-Bus を利用できません。",
    "BlueZ is unavailable.": "BlueZ を利用できません。",
    "Failed to export the Bluetooth pairing agent.": "Bluetooth のペアリング機能を開始できませんでした。"
};

function message(value) {
    if (!value) return "";
    if (Object.prototype.hasOwnProperty.call(messages, value)) return messages[value];
    return value.replace(/^Connecting to (.+)\.\.\.$/, "$1 に接続しています…")
        .replace(/^Disconnecting from (.+)\.\.\.$/, "$1 を切断しています…")
        .replace(/^Pairing (.+)\.\.\.$/, "$1 とペアリングしています…")
        .replace(/^Forgot (.+)\.$/, "$1 のペアリングを解除しました。");
}

function pairingMessage(agent) {
    if (!agent) return "";
    const code = agent.displayedCode;
    switch (agent.requestKind) {
    case "requestPinCode": return "機器に表示された PIN を入力してください。";
    case "requestPasskey": return "機器に表示された6桁のパスキーを入力してください。";
    case "displayPinCode": return "機器に PIN「" + code + "」を入力してください。";
    case "displayPasskey": return "機器にパスキー「" + code + "」を入力してください。"
        + (agent.displayedEnteredCount > 0 ? "（" + agent.displayedEnteredCount + "桁入力済み）" : "");
    case "requestConfirmation": return "機器にも「" + code + "」と表示されていますか？";
    case "requestAuthorization": return "この機器とのペアリングを許可しますか？";
    case "authorizeService":
        // BlueZ includes the service UUID only in this message.
        if (agent.promptMessage === "Allow this Bluetooth service?") return "この Bluetooth サービスを許可しますか？";
        return agent.promptMessage.replace(/^Allow Bluetooth service (.+)\?$/, "Bluetooth サービス $1 を許可しますか？");
    default: return agent.promptMessage;
    }
}
