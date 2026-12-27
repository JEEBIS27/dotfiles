# Jeebis Island

画面中央の時計が、作業中のアプリや通知に合わせてカプセルに変わる。時計を押すとカレンダーが開く。[Motion Gallery](motion-gallery.md) では、操作ごとの短い動画を見られる。

画面の最上端にポインターを合わせると、左は通知センター、右はコントロールセンターの下端が少し見える。クリックすると開く。下へドラッグするとポインターの動きに合わせて引き出せる。途中で上に戻して離すと閉じる。

そのまま待つと標準で2秒後に隠れ、背後のウィンドウをクリックできる。もう一度開くには、いったん上端から離れて戻る。表示時間は設定の「画面上端のハンドル」で変更できる。

コントロールセンター上部の日付の横にある雲付きのマークは天気。ポインターを重ねると気温が表示され、クリックすると予報が開く。右側の縦ゲージにある太陽は画面の明るさを表す。

- [余光と Jeebis Island](afterglow-island.md) でカプセルのマークと操作を確認する。
- [通知とアクティビティ](tide-notifications.md) で通知の履歴、消音、アプリ別の表示方法を設定する。
- [AI エージェント連携](agent-activities.md) で Codex、Claude Code、Gemini CLI、Antigravity を接続する。

## Niri のショートカット

| キー | 操作 |
|---|---|
| Super+F | アプリランチャー |
| Super+Shift+Esc | Jeebis Island 設定 |
| Super+Esc | 画面ロック |
| Super+Space | コントロールセンター |
| Super+Ctrl+Esc | 電源メニュー |
| Super+M | 音楽プレーヤー |
| Super+Ctrl+V | クリップボード履歴 |
| Super+Ctrl+D | カレンダー |
| Super+Ctrl+W | 天気 |
| Super+Ctrl+Space | 壁紙の選択 |
| Super+N | 通知センター |
| Super+H / Super+Shift+H | Island の一時表示 / 自動非表示の切り替え |

通常は画面上部に45論理ピクセルの領域を確保する。**Super+Shift+H** で自動非表示にすると、その領域までウィンドウが広がる。マウスを上端に移動するか **Super+H** を押すと、ウィンドウの大きさを保ったまま Island が重なる。もう一度押すと一時表示の時間を延長できる。

## コントロールセンター

通知センターと共通の幅は最大340論理ピクセル。時計の横に日付が収まらない場合は、時刻の下に日付を表示する。背景のぼかしをオフにすると、両方のパネルで背景色を濃くして文字の読みやすさを保つ。

時計の下には常にメディア欄がある。プレーヤーがないときは音符と「再生待ち」を表示する。曲名や「再生待ち」を押すとプレーヤーが開く。再生や曲送りなどのボタンは、接続中のプレーヤーで使えるものだけが有効になる。

丸いボタンは操作、横長の行は接続状態や出力先を表示する。縦のゲージは左が音量、右が画面の明るさ。マウスを合わせるかキーボードで選択すると、名前や数値が表示される。

明るさを取得できないときは、右のゲージに斜線入りの太陽が出る。数値と操作ヒントは表示せず、キー移動でもこのゲージを飛ばす。明るさが0%のときは小さな太陽が表示され、引き続き調整できる。

明るさは内蔵バックライトを優先する。内蔵の値を取得できず、DDC/CI で操作できるモニターを1台に絞れる場合は、外付けモニター本体の輝度を調整する。モニターの設定で DDC/CI を有効にしてからコントロールセンターを開き直す。**F → D** でゲージを選び、**Shift+↑ / ↓** で1%ずつ調整できる。モニターの上限に応じて最も近い段階に丸める。

NixOS では `i2c-dev` と ddcutil 付属の udev ルールを使い、GPU 配下の I²C バスにローカルのアクティブユーザーからアクセスする。Island は一般ユーザーで動く。`ddcutil --terse getvcp 10` の出力が `VCP 10 C 50 100` なら、現在値は50、上限は100。Island からの書き込みは明るさ（VCP 0x10）だけを対象にし、設定値を読み戻して確認する。

- **矢印キー** で画面上の配置に沿って移動し、**Tab / Shift+Tab** で順番に選ぶ。**Enter** または **Space** で決定する。方向キーには [Graphite 配列の割り当て](niri-keybindings.md) も使える。
- **F** で操作ヒントを表示して、次の表のキーを押す。**Esc** は詳細、ヒント、パネルの順に閉じる。
- ゲージを選んだら **↑ / ↓** で5%ずつ、**Shift** を押しながらなら1%ずつ調整する。ホイールの刻みも同じ。**← / →** で隣の列へ、**Ctrl+↑ / ↓** で上下のボタンへ移動する。

| ヒント | 操作 |
|---|---|
| M | プレーヤーを開く |
| 1 / 2 / 3 | 前の曲 / 再生・一時停止 / 次の曲 |
| S / N | 消音モード / 夜間モード |
| A / T | 点灯維持 / タイマー |
| G / R | スクリーンショット / 画面録画 |
| V / D | 音量 / 明るさ |
| W / B | Wi-Fi / Bluetooth の詳細 |
| Shift+W / Shift+B | Wi-Fi / Bluetooth のオン・オフ |
| U / O | 音声出力 / 画面出力 |

Wi-Fi と Bluetooth はアイコンでオン・オフを切り替え、行の残りの部分で詳細を開く。接続先、出力先、点灯維持、画面撮影には共通の詳細パネルを使う。別の項目を開くと一覧が切り替わる。画面出力を選ぶと、選択中のウィンドウとフォーカスがそのモニターに移る。音声出力を切り替えると、再生中の音声も移る。

音量に応じて音符に波が増え、ゼロまたはミュート時には斜線が入る。明るさを上げると太陽の光が伸びる。明るさをドラッグしている間は結果を確認できるようにゲージだけを残し、指を離すとパネルに戻る。点灯維持には Wayland の自動スリープ抑制を使う。電池残量は対応するデバイスが値を返した場合に表示する。

録画では対象のモニターを選び、もう一度録画ボタンを押すと停止する。[録画処理](../packages/desktop/tide-record.py) は wf-recorder で H.264 の MP4 を生成する。映像を確認してからドキュメントフォルダーに保存し、保存先を通知する。停止から書き出し完了までは保存中のマークが続く。

電源メニューも **F** で操作ヒントを表示する。再起動と電源オフには確認が入る。電源メニュー、壁紙選択、ファイルシェルフ、クリップボードの画像プレビューでは、**↑** で左、**↓** で右へ移動する。壁紙の検索欄では文字入力を優先する。

## 表示を調整する

歯車ボタンまたは **Super+Shift+Esc** で **Jeebis Island 設定** を開く。**表示時間と操作** の変更はすぐに反映される。

| 対象 | 既定の表示時間 |
|---|---|
| 画面両端のハンドル、Island の一時表示 | 2秒 |
| ワークスペース、アプリ、音量・明るさ | 1.25秒 |
| 通知、完了、作業の中央表示 | 6秒 |
| 曲の切り替え | 5秒 |
| Bluetooth の詳細 | 2.5秒 |

**外観** で通常時と展開時の枠幅を設定する。既定値はそれぞれ1、2論理ピクセル。両端のパネルは1論理ピクセルで、Niri のフォーカス枠はウィンドウ間の4論理ピクセルを占める。

ワークスペースを切り替えると、現在の位置を横長の印で、ほかの使用中の位置を点で示す。ウィンドウのプロセスが高い CPU 使用率を維持すると回転する印が出る。同じワークスペースでアプリの最初のウィンドウを開くか最後のウィンドウを閉じると、アイコン列に出入りする様子を短く表示する。

天気、カレンダー、音楽プレーヤーを開くと、それぞれ天気記号、日付、ジャケットが詳細画面へ移る。システムの「動きを減らす」を有効にすると、作業の状態は静止したマークで表示される。各項目の表示時間はアニメーションとは独立して設定できる。

### テーマ・壁紙・ロック画面

[テーマツール](theme-tooling.md) で配色とホーム・ロック両方の壁紙を一括で変更する。Island の壁紙選択は `jeebis-desktop wallpaper set` を呼び出し、ホームの壁紙だけを変更する。動画や GIF を使うプリセットでは、ロック用の静止画を `lockWallpaper` に指定する。テーマ変更中もシェルと進行中の認証は継続する。

ロック時のウィジェットと暗転は **ロック画面** で調整できる。余光などのコンパクトな5テーマでは日付の横の矢印から詳細カードを開く。手動で配置したウィジェットがあればその位置を優先する。

NixOS の SDDM はロック画面と同じ横長のレイアウトを使う。ログイン前の天気はネットワークから推定した位置を使い、天気サービスが応答した場合に表示する。選択肢が複数ある場合はアバターでアカウント、セッションアイコンでセッションを選ぶ。

### 設定を共有する

Home Manager が [初期設定](../files/desktop/tide-preferences.json) を `~/.config/tide-island/userconfig.json` に反映する。以後は利用者の変更を残し、既定値のままの項目だけを更新する。変更前のファイルは同じディレクトリの `userconfig.before-home-manager.json` に1世代分保存する。

共有したい設定は `just tide-import` で取り込み、差分を確認する。壁紙のコマンドと Nix ストアのパスは各環境で生成する。認証情報、クリップボード履歴、カレンダーのメモ、キャッシュは端末ごとに管理する。

## アプリの通知と作業状態

NixOS の Niri では Island が `org.freedesktop.Notifications` を受け持つ。既存の通知サーバーが動作している環境では、その受信経路を維持する。通知の置き換えや取り消し、アクション、対応アプリへの返信は [通知の設定](tide-notifications.md) を参照。

`tide-activity` からも作業を登録できる。開始から終了まで同じ ID を使う。送信元へ移動できるよう、デスクトップエントリまたはウィンドウ ID を指定する。

```sh
tide-activity working --id build-17 --app Editor --desktop org.gnome.TextEditor --title "Building"
tide-activity progress --id build-17 --app Editor --desktop org.gnome.TextEditor --title "Installing" --value 48
tide-activity done --id build-17 --app Editor --desktop org.gnome.TextEditor --title "Installation complete"
tide-activity ask --app Editor --desktop org.gnome.TextEditor --title "Review the change" --body "What should change?" --choice "Keep it"
```

質問カードは選択肢、自由記述、選択肢への補足に対応する。**Enter** で改行、**Ctrl+Enter** で送信する。カードを閉じても回答待ちの間は下書きを維持する。回答は通常テキストで、補足を付けた場合は `option` と `answer` を含む JSON、スキップ時は `{"type":"skipped"}` で返る。呼び出し元を終了すると質問が取り下げられる。

[エージェント連携](agent-activities.md) では会話ごとに状態を管理する。質問はローカルの MCP サーバー `tide_island` を通じて回答できる。各クライアントの権限確認は元のアプリで行う。

## 認証状態の表示

対話端末から NixOS のセットアップ、ビルド、切り替え、同期を行うと、[実行スクリプト](../scripts/nixos.sh) が sudo の認証時に `tide-auth` を呼び出す。カプセルを開くと操作、リビジョン、端末が表示される。これらは呼び出し元が指定した情報なので、認証前に端末で実行内容を確認する。

チェックマークは `sudo -v` の成功を示す。続くコマンドの成否は端末で確認する。パスワードの入力と指紋の照合は PAM 側で処理し、Island は状態だけを表示する。

開いた錠前は監視中の端末の認証が有効であることを示す。マウスを合わせると対象の端末が分かる。監視処理は20秒ごとに `sudo -Nnv` で状態を確認し、認証期限を延ばさない。その端末で `sudo -k` を実行すると無効になる。バッジの反映には最大1回分の確認間隔がある。端末を閉じると監視も終わる。これらのイベントは通知履歴に残らない。

この表示は `tide-auth` を経由する操作が対象。呼び出し元を明示する場合は、作業に使う端末で `tide-auth switch --source codex --revision "$(git rev-parse --short HEAD)"` のように指定する。`--source` は既定の `terminal` と `codex`、`claude`、`gemini`、`antigravity` に対応する。このコマンドが行うのは sudo の認証までで、システムの切り替えは別途実行する。

NixOS のローカル Wayland 端末では、既定で「Jeebis · 管理者認証」が開く。端末内で入力したい場合は `tide-auth --terminal` を使う。SSH では端末内で認証する。通常の `sudo` の動作は変わらない。

[Jeebis Remote](phone-approval.md) の `tide-phone` と [PC の単発認証](authentication.md#pc-の単発認証) も同じ指紋を使う。スマホでの承認と処理完了は別の状態で、実行中は指紋の線が弧を描く。成功するとチェック、失敗すると×、期限切れは閉じた錠前になる。接続を失った場合は結果不明と表示する。これらの操作は端末の錠前バッジを点灯させない。

## 実装と動作確認

ビルド済みの Tide のストアパスを引数に `python3 scripts/check-tide-brightness.py <store-path>` を実行すると、模擬コマンドで内蔵バックライト、DDC/CI、連続操作、取得・設定失敗時の挙動を確認できる。実機の明るさは変更しない。

[同梱のシェル](../vendor/jeebis-tide-shell/PROVENANCE.md) は Tide Island をベースにしている。[Nix パッケージ](../packages/tide-island.nix) が Qt/C++ バックエンド、Quickshell、補助コマンドをまとめる。既存のコマンド名やサービス名には `tide` を使用する。

[Home Manager](../modules/desktop.nix) が以下のユーザーサービスをグラフィカルセッションに連動させる。Niri での自動起動に UWSM や追加の起動コマンドは不要。シェルを再起動する場合は `jeebis-desktop shell restart` を使う。再起動すると通知履歴が消える。

| ユーザーサービス | 役割 |
|---|---|
| `tide-island.service` | Island、ランチャー、通知、クリップボード、画面ロック |
| `jeebis-wallpaper.service` | mpvpaper による画像、GIF、動画の表示 |
| `jeebis-idle.service` | swayidle による10分間の無操作時とスリープ前のロック |
| `jeebis-display-rotation.service` | ロック中を含む画面回転 |

<details>
<summary>Wi-Fi 接続と認証</summary>

[Wi-Fi バックエンド](../vendor/jeebis-tide-shell/backend/WifiController.cpp) は NetworkManager の接続を [jeebis-tide-wifi](../packages/desktop/tide-wifi.py) に委ねる。libnm と libnma がアクセスポイントとデバイスに適合する保存済みプロファイルを選ぶ。SSID が同じでも Personal 用のプロファイルを Enterprise 用には使わない。新しい接続は現在のユーザーに限定し、自動接続を有効にする。

Enterprise では組織の指示に従い、EAP 方式、ID、CA とサーバーの検証、必要なクライアント証明書を指定する。新たなパスワードを求める処理などは、NixOS の `jeebis-network-agent.service` が起動する NetworkManager アプレットが扱う。認証情報は NetworkManager または設定済みの秘密情報ストアに保存する。

内部認証が MSCHAPv2 で、既存の外側の方式が PEAP、TTLS、FAST の範囲にあるパスワード用プロファイルでは、互換性のある PEAP と TTLS も候補に加えて保存する。FAST は新規追加しない。PAC、クライアント証明書、秘密鍵、ほかの内部認証方式を伴う構成は維持する。CA・サーバーの検証条件を自動で緩めることはない。

`python3 scripts/check-tide-wifi.py` は隔離した NetworkManager の模擬環境で認証画面やプロファイルの互換性を検証する。PyGObject、dbus-python、python-dbusmock、Gtk・NM・NMA の typelib が必要。[Nix パッケージ](../packages/tide-wifi.nix) の `tests.authentication` でも実行できる。

一時的に Wi-Fi 対応版を適用する場合は、ユーザーサービスの `90-jeebis-wifi-deployment.conf` と `~/.local/state/jeebis-desktop/` の `tide-wifi-deployment`、`network-agent-deployment` で保持する。Home Manager は、管理対象のサービスとパッケージが一致し、パッケージに `network-auth-version` があるときだけ一時設定を解除する。この条件は `python3 scripts/check-tide-deployment.py` で確認できる。

</details>

<details>
<summary>ポータルと操作のテスト</summary>

Qt が登録する `org.quickshell` とシェルの非表示ランチャーは、同じ実行ファイルを指す。新しい D-Bus 接続から登録を確認するには次のコマンドを使う。成功時の出力はない。

```sh
busctl --user call org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop org.freedesktop.host.portal.Registry Register 'sa{sv}' org.quickshell 0
```

以下はリポジトリのルートで実行する。順にフォーカスとゲージ、エージェントのアイコン、状態遷移、通知と質問の送受信をテストする。最後のテストにはインストール済みの `tide-activity` を使う。

```sh
node scripts/check-tide-navigation.cjs
node scripts/check-tide-agents.cjs
node scripts/check-tide-morphs.cjs
python3 scripts/check-tide-activities.py "$HOME/.local/bin/tide-activity"
```

</details>
