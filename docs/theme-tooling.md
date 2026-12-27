# テーマツール

固定の配色・ホーム壁紙・ロック壁紙をセットで切り替える。Aether・Matugenは不要。

## 設定元

[`presets.json`](../files/desktop/presets.json) の配列順が切替順を決める。Tokyonight、Kanagawa、Catppuccin に続いて、下の 5 種類を選べる。

| プリセット | 指定名 | 壁紙 |
|---|---|---|
| 余光 | `afterglow` | [夕暮れの灯台と六色の光](../files/desktop/backgrounds/afterglow.png) |
| 雨音 | `amane` | [雨の鉄橋を渡る電車](../files/desktop/backgrounds/amane.png) |
| 白磁 | `hakuji` | [明け方の雪山と湖](../files/desktop/backgrounds/hakuji.png) |
| 残火 | `ember` | [日没の港とクレーン](../files/desktop/backgrounds/ember.png) |
| 深翠 | `shinsui` | [月明かりの杉林と滝](../files/desktop/backgrounds/shinsui.png) |

この 5 種類は `compact_lock = "true"` を使う。左上の時計の下に日付と取得できた情報をまとめ、矢印で詳細を開く。手動で配置したウィジェットはその位置を優先する。Niri のフォーカス枠は配色の `accent` に連動し、バッテリー駆動で残量が 30% 以下になると警告色を優先する。

paletteは`files/desktop/themes/<名前>.toml`、wallpaperは`files/desktop/backgrounds/<ファイル名>`。配色と画像は独立して選べる。壁紙を変更しても配色は変わらない。

## 操作

`jeebis-desktop theme menu` で壁紙、時計、配色をまとめてプレビューできる。チェックマークは適用中のテーマ、枠はプレビュー中のテーマを示す。動画や GIF のプレビューにはロック用の静止画を使う。

| 操作 | 結果 |
|---|---|
| 矢印キー、ホイール、サムネイルのクリック | プレビューを切り替える |
| 日本語の表示名または英字名を入力 | 候補を絞り込む |
| Enter、適用ボタン、ダブルクリック | 選択した配色と壁紙を適用する |
| Escape、閉じるボタン、メニューの外をクリック | 変更を破棄する |

`jeebis-desktop theme pick` は同じ画面で選んだ識別子だけを標準出力に返し、実際のテーマを変えない。キャンセルした場合は何も出力しない。

```sh
jeebis-desktop theme list
jeebis-desktop theme show afterglow
jeebis-desktop theme set afterglow
jeebis-desktop theme cycle
```

`show` は組み合わせを表示し、`set` は配色と壁紙の両方を適用する。`cycle` は次のセットに進む。Catppuccin に戻すには `jeebis-desktop theme set catppuccin` を実行する。

Omarchyでは共通paletteをユーザーテーマのcolors.tomlとして配置し、既存生成器で配色を適用した後、指定壁紙を設定する。NixOSでは同じpaletteと画像を独立生成器とシェルへ渡す。アプリごとに別のテーマ選択を追加しない。

設定を反映するHome Managerのswitch自体では現在の選択や壁紙を変更しない。次にset/cycleを実行した時から固定の組が使われる。

## 配色定義とbat用テーマ

`files/desktop/themes/*.toml`はアプリ共通の配色定義。テンプレートから`preview.tmTheme`等を生成し、batは`~/.config/bat/themes/Desktop.tmTheme`を介して現在の配色を使う。`Desktop`はbat側の共通テーマ識別名。

deltaも同じ`Desktop`テーマを使用する。Home Managerの適用時に`git config --global delta.syntax-theme Desktop`を設定する。Gitの名前・メール・認証情報は管理対象に含めない。独立したbat用テーマは同梱しない。配色の変更後はbatのテーマキャッシュを更新するため、deltaのシンタックスハイライトにも反映される。

## Tide Islandとの連携

配色とホーム・ロック壁紙のセットは共通プリセットで管理する。Tide Islandは生成された`tide-colors.json`の配色と静止画のロック壁紙を読み込む。

```bash
jeebis-desktop theme menu
jeebis-desktop theme set kanagawa
jeebis-desktop wallpaper set /path/to/image.png
```

Tideの壁紙ピッカーも共通のwallpaper窓口へ渡す。壁紙だけの変更では配色とロック壁紙を維持する。静止画・動画・GIFの描画はmpvpaperが担当する。別プリセットの選択時はそのホーム壁紙へ置き換える。追加メディアは`~/Pictures/Wallpapers`等に置く。実ファイルや再生履歴はGitへ含めない。詳細は[Tide Island](tide-island.md)を参照。

## ホーム・ロック・ログインのセット

各プリセットの`wallpaper`はホーム、`lockWallpaper`はロックの静止画。省略時はホームと同じ画像。相対パスは`files/desktop/backgrounds/`内、絶対パスと`~/`は外部同期するファイルを参照する。外部画像は適用時点で存在する必要がある。

```json
{
  "name": "kanagawa",
  "palette": "kanagawa",
  "wallpaper": "kanagawa.jpg",
  "lockWallpaper": "tokyonight.jpg"
}
```

`presets.json`を編集し、`just switch`で宣言を反映してから`jeebis-desktop theme set kanagawa`を実行する。ロックの認証処理は既存のPAMを維持する。Tideの設定は書き込み可能なローカルの`userconfig.json`に保存する。

ホームの動画/GIFも指定可能。その場合は`lockWallpaper`に別途静止画を必ず指定する。切替時は静止画を基底に設定した後、ログイン済みシェルへ再生IPCを送る。ログイン前・初期化時のホームは静止画で、動画の実再生には起動済みシェルが必要。`theme refresh`は現在の配色で外観アセットだけを再生成し、ホーム壁紙は変更しない。

共通パレットからGTKの色定義を生成し、NixOSではQt5/Qt6のFusion/qtctパレットも生成する。GTK/libadwaitaやQtアプリ独自の描画は完全一致を保証しない。起動済みアプリは配色反映に再起動が必要な場合がある。OmarchyのQtは既存GTK連携を維持する。

SDDMとTideのロック画面は、共通の`lockWallpaper`を使用する。NixOSではJeebis Tide Loginとログイン前の自動回転を宣言的に設定する。ユーザーのホームをログイン前に読み込ませず、`/var/lib/jeebis-theme/`へ選択した静止画と色設定を公開する。その画像と設定は他ユーザーからも読めるため、公開したくない画像をロック壁紙に指定しない。自動ログインは設定しない。SDDMを再起動せず、次に表示されるログイン画面から反映する。既存Omarchyへのシステム設定は、ビルド済みJeebis Loginテーマと回転パッケージを引数に`sudo bash scripts/install-astronaut-login.sh <theme-store-path> <rotation-store-path>`で適用する。設定を退避し、SDDMは再起動しない。自動ログイン設定は保持する。

生成物は`~/.local/state/jeebis-theme/current/`。GTK/Qtはこの共通出力を参照する。ホーム壁紙だけの変更はロック・ログイン壁紙を変えず、次にプリセットを選ぶとセットに戻る。

`python3 scripts/check-theme.py` は隔離した HOME と IPC モックを使い、両 OS の生成、別壁紙、選択・取消、動画と GIF の処理を確認する。PySide6 のある環境では `python3 scripts/check-theme-menu.py` で画面サイズ別の検索・選択・確定も検証できる。

ロックにはTide Islandの`LockScreenView.qml`と`WlSessionLock`、専用の`tide-island` PAMサービスを使用する。SDDMはログインだけを担当する。

## ログイン画面の統一

SDDM は `nix build .#jeebis-login-theme` で構築する Jeebis Tide Login テーマを使う。Tide と共通の表示用 `LockScreenView` が、公開済みの `/var/lib/jeebis-theme/current/lock-wallpaper` と同じ場所にある `sddm.conf` の配色・レイアウト指定を読む。テーマ切替後の再ビルドは不要。色指定が無効または未設定なら、ビルド時の `palette` 引数（既定 `afterglow`）の値を使う。音楽、バッテリー、個別の配置はログイン中のセッションだけで表示する。

ログイン専用のユーザー選択・セッション選択・電源操作・画面キーボードは維持し、認証はSDDMの既存PAMへ委譲する。テーマ単体では指紋認証を有効にしない。ロック側の認証処理も変更しない。

既存Omarchyでは上記インストーラーへ`jeebis-login-theme`のビルド結果を渡す。SDDMの再起動や現在のセッション終了は行わず、次回ログインから反映される。

ログインUI検証: PySide6/Qt VirtualKeyboardのある環境で`python3 scripts/check-login-theme.py <theme-store-path>/share/sddm/themes/jeebis-login-theme`。ソフトウェア描画とモックSDDMで送信・失敗後の再入力と縦横描画を検証する。GPUのぼかしと実際の画面回転は別途実機確認が必要。実際のPAM認証は次回ログインで確認する。
