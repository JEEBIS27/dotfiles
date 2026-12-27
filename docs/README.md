# dotfiles ガイド

[デスクトップの写真と動画](../README.md) · [設定ファイルの場所](desktop-architecture.md) · [導入するアプリ](managed-items.md)

## 最初に読む

- [NixOS に導入する](nixos-install.md) · [PC ごとの設定を変える](machine-profiles.md) · [Android で CLI を使う](android-install.md)
- [個別のログインと認証](authentication.md) · [日本語入力とクラウドドライブ](input-and-mounts.md) · [Mejiro IME の入力経路](input-method-routing.md)
- 起動時のディスク解除は [NixOS](nixos-tpm-unlock.md) と [既存の Omarchy](tpm-unlock.md) で手順が異なる。

## デスクトップを使う

| 目的 | ガイド |
|---|---|
| 配色や壁紙を変える | [テーマとプリセット](theme-tooling.md) · [余光とカプセルの表示](afterglow-island.md) |
| 画面とウィンドウを操作する | [Niri のキー操作](niri-keybindings.md) · [Jeebis Island と Control Center](tide-island.md) · [Motion Gallery](motion-gallery.md) |
| 作業の進み具合を見る | [通知の操作](tide-notifications.md) · [エージェント連携](agent-activities.md) · [ビルドの状態](codex-build.md) |
| 通知の連携先を設定する | [ブラウザ](tide-browser.md) · [カレンダー](tide-calendar.md) · [機器](tide-devices.md) · [ファイル操作](tide-files.md) |
| 自分のスマホで操作を承認する | [Jeebis Remote](phone-approval.md) |

## 端末と開発環境

- [端末のキー操作](terminal-keybindings.md) · [tmux](tmux-customization.md) · [Yazi](yazi-keybindings.md)
- [Helix のキー操作](helix-keybindings.md) · [Steel 拡張](helix-steel.md)
- [言語別の開発環境](development.md) · [MATLAB](matlab.md)

<details>
<summary>移行時の記録・過去の調査</summary>

当時の構成や検証条件を調べるための記録。現行環境の導入や操作には上のガイドを参照する。

- [Omarchy の同期範囲](sync-audit.md) · [NixOS と Niri への移行](nixos-native-migration.md) · [二分割時のフォーカス調査](niri-focus-investigation.md)
- [fish への移行](fish-migration.md) · [Helix への移行](editor-migration.md) · [エディターの共通キー](editor-keybindings.md)

</details>
