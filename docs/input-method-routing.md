# 入力メソッドの接続経路

WaylandネイティブのGTK3/GTK4アプリは、組み込みWayland IMから
text-input-v3を使う。そのためGTK_IM_MODULEはセッション環境で指定しない。
GTK3/GTK4の設定ファイルには、XWayland利用時の互換用としてfcitxを設定する。
QtアプリはQT_IM_MODULE=fcitx（Qt6の優先リストQT_IM_MODULESもfcitx）、
X11アプリはXMODIFIERS=@im=fcitxを使う。

ChatGPT・Helium・Slack・Obsidian・Spotifyは起動ラッパーで
--ozone-platform=wayland、--enable-wayland-ime、--wayland-text-input-version=3を指定し、
GTK4 IMモジュールを経由せずNiriのtext-input-v3に接続する。
Nixpkgs内部ラッパーとの重複を避けるため、これらのアプリに限り
NIXOS_OZONE_WLを解除する。通常のランチャーとNiriのアプリカタログは同じパッケージを使う。
追加の起動引数やアプリ内設定で入力経路を上書きした場合は別途確認が必要。

NixOSの標準構成は公開版Mejiro IMEを使う。拡張描画対応のソースを使うPCでは、
`~/.config/jeebis/mejiro-source` にMejiro IMEリポジトリの絶対パスを一行で指定する。
`just build` と `just switch` はそのソースをFcitx5アドオン、変換サーバー、設定アプリに使う。
ローカルのMejiro Engineでビルドする場合は、`~/.config/jeebis/mejiro-engine-source` に
Engineリポジトリの絶対パスを一行で指定する。ローカル指定のないPCでは、公開版と
その版に対応するEngineを使う。

ローカル指定では、両リポジトリの作業ツリーから追跡中のファイルと、Git の除外対象に
なっていない未追跡のソースやフォントを取り込む。未追跡の `target/` 以下と `*.o`
は階層を問わず除外する。元のファイルは作業ツリーに残る。

拡張描画を使うPCでは、Niriのファイラー起動とアプリメニューのNautilusが
`mejiro-inline gtk4` を使う。他のGTK 3／4・Qtアプリも `mejiro-inline gtk3|gtk4|qt アプリ名`
で試せる。ブラウザーとElectron系の入力は標準Wayland経路を使う。

NixOSの通常の切り替えは、同時ビルド1件・各ビルド2コアで行う。Nixデーモンは
物理メモリの55%で割り当てを抑え、65%を上限にする。最初のビルドから上限を適用する。
PC 全体のメモリが不足する場合は、[スワップの確認と初回設定](nixos-install.md#mejiro-ime-のビルドがメモリ不足で止まる場合)を参照する。
GhosttyのMejiro対応版は、Home Managerのユーザー設定で
`jeebis.terminal.mejiroInline = true;` を設定したときにメニュー、端末ショートカット、
TUIの起動に使う。

`just switch` 後は、NautilusとGhosttyを完全終了して開き直す。それまで使っていた
ローカル開発用のFcitx5上書きと変換サーバーの上書きは、該当するものだけ退避してから
サービスを再起動する。

参考: https://fcitx-im.org/wiki/Using_Fcitx_5_on_Wayland/en

## 過去の入力経路の検証（公開版への更新前）

ChatGPT・Helium・Spotifyの個別ビルド、Slack・Obsidianを含むHome Managerの
activationPackage全体、NixOS desktop-vm構成のビルドが成功。生成ラッパーから
--gtk-version=4が消え、--enable-wayland-imeと--wayland-text-input-version=3が入ったことを確認した。
Home Manager構成は常用環境へ適用済み。NixOS構成はビルド済みだが、非対話実行で
sudo認証できないためシステムプロファイルの切り替えは未実施。
各アプリの実入力・候補位置・配色描画は、ログインし直しと完全再起動後に確認する。
