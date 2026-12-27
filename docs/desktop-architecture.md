# デスクトップの構成

標準の NixOS 環境は Niri 上で [Jeebis Island](tide-island.md) を動かす。PC の共通設定は [home.nix](../home.nix) にまとめ、各ホストでウィンドウ管理と OS 側のサービスを選ぶ。

| 環境 | 入口 | 管理する範囲 |
|---|---|---|
| [NixOS](nixos-install.md) | [hosts/nixos.nix](../hosts/nixos.nix) | `nixosModules.personal` が既存の OS 設定に Niri、SDDM、Mejiro IME、Home Manager を統合する |
| Omarchy | [hosts/omarchy.nix](../hosts/omarchy.nix) | 既存の Hyprland と OS 側の入力環境を使い、Home Manager で Island やアプリを設定する |
| [Android](android-install.md) | [hosts/nix-on-droid.nix](../hosts/nix-on-droid.nix) → [hosts/android.nix](../hosts/android.nix) | Nix-on-Droid で共通 CLI、fish、開発ツール、標準の Helix を使う。PC 用の `home.nix` は読み込まない |

## 設定を変更する場所

| 変更したいもの | 主な定義 |
|---|---|
| 各環境で共有する fish・CLI・開発ツール | [modules/common.nix](../modules/common.nix) から `cli.nix`、`fish.nix`、`development.nix` を読み込む |
| Niri のウィンドウ配置・ショートカット | [files/niri/config.kdl](../files/niri/config.kdl) と [アプリ一覧](../files/desktop/applications.nix) を [modules/niri.nix](../modules/niri.nix) で組み合わせる。[キー操作](niri-keybindings.md)も参照 |
| アプリ・既定のファイル関連付け | [modules/apps.nix](../modules/apps.nix)、[modules/desktop-preferences.nix](../modules/desktop-preferences.nix) |
| Ghostty・tmux・Helix | [modules/terminal.nix](../modules/terminal.nix)、[modules/editor.nix](../modules/editor.nix) |
| Island、テーマ、壁紙、画面回転 | [modules/desktop.nix](../modules/desktop.nix)、[テーマと壁紙](theme-tooling.md) |
| 日本語入力・クラウドマウント | [nixos/input-method.nix](../nixos/input-method.nix)、[modules/input-method-files.nix](../modules/input-method-files.nix)、[modules/mounts.nix](../modules/mounts.nix) |
| ログインとセッション | [nixos/desktop.nix](../nixos/desktop.nix) で SDDM、PAM、通信・音声・電源管理を構成し、[nixos/niri.nix](../nixos/niri.nix) で Niri セッションを選ぶ |

## Jeebis Island

時計、ランチャー、通知、コントロールセンター、ロック画面は同じ Quickshell シェルで動く。[同梱ソース](../vendor/jeebis-tide-shell/PROVENANCE.md) を [packages/tide-island.nix](../packages/tide-island.nix) でビルドする。サービス名と設定ディレクトリには `tide-island` を使う。ホーム画面の壁紙は独立した mpvpaper サービスが描画する。

## Hyprland との互換性

Omarchy 環境では OS が提供する `/usr/share/omarchy` と Hyprland の設定を使う。[同梱ランタイム](../vendor/desktop-runtime/PROVENANCE.md) は Omarchy 由来の補助コマンドと設定で、NixOS で Hyprland を選ぶ場合に [packages/desktop/runtime.nix](../packages/desktop/runtime.nix) がパスを調整する。標準の Niri セッションは Hyprland、UWSM、Omarchy のインストールを必要としない。

`omarchy-*` のコマンド名はスクリプト間の呼び出しにも使う。Hyprland の角丸と動きは `files/desktop/curvature.lua` と `files/desktop/motion.lua`、画面回転は `files/desktop/display-rotation.json` で設定する。
