# 管理するアプリと設定

主なパッケージを環境別に示す。実際の構成は [flake.nix](../flake.nix) のホスト定義と各モジュール、依存先のリビジョンは [flake.lock](../flake.lock) を参照。

## PC と Android の共通環境

[共通モジュール](../modules/common.nix) が [CLI](../modules/cli.nix)、[fish](../modules/fish.nix)、[開発環境](../modules/development.nix) を読み込む。Android は Nix-on-Droid の標準ユーザーで動作する。[Android の導入手順](android-install.md) に PC との機能差をまとめている。

| 分類 | 主なパッケージ |
|---|---|
| シェル・ファイル操作 | fish、Yazi、eza、bat、delta、dust、fzf、zoxide、ripgrep、fd |
| Git・通信 | Git、GitHub CLI、gh-dash、curl、wget |
| ビルド・Nix | just、GCC、GNU Make、pkg-config、nh、nix-init、nix-update、nurl、Statix、deadnix |
| 言語・開発環境 | Python、uv、Node.js、Rust、Cargo、rustfmt、Clippy、Go、mise、direnv、nix-direnv |
| アーカイブ・データ | unzip、7zz、zip、GNU tar、gzip、xz、bzip2、zstd、Stow、jq |
| メディア・情報表示 | FFmpeg、Poppler、ImageMagick、MediaInfo、ExifTool、Fastfetch |

各環境の既定エディターは Helix。PC は [Steel 対応版](helix-steel.md) とプラグインを使い、Android は標準版を使う。

## PC の共通環境

- [Ghostty と tmux](terminal-keybindings.md) を端末作業に使う。[Helix](../modules/editor.nix) の設定では `EDITOR` と `VISUAL` も指定する。
- [Jeebis Island](tide-island.md) とともに mpvpaper、swayidle、Fuzzel、Cava を導入する。配色と壁紙は [テーマツール](theme-tooling.md) で切り替える。
- [ChatGPT](../modules/chatgpt.nix)、[Herdr App](../modules/herdr.nix)、Codex CLI、Google Antigravity IDE、Discord を導入する。[エージェント連携](agent-activities.md) の対象には別途インストールが必要なクライアントもある。
- 1Password と [rclone](input-and-mounts.md) は [個別のログイン](authentication.md) が必要。認証情報や会話履歴はローカルに保存する。

Antigravity IDE の起動コマンドは `antigravity-ide`。NixOS では `appPkgs.antigravity-ide.fhs` を使い、初回セットアップで取得する `~/.gemini/bin/agy` を FHS 環境で実行する。Omarchy では `appPkgs.antigravity-ide` を使う。

[エディター用の言語サーバーと整形ツール](../modules/editor.nix) には LuaLS、gopls、TypeScript、vtsls、Vue、Prisma、JSON・HTML・CSS、YAML、Bash、Buf、Dockerfile、GraphQL、nil、ty、Ruff、shfmt、prettierd、nixfmt などを含む。

## NixOS のデスクトップ

[システム設定](../nixos/desktop.nix)、[Niri のアプリ](../modules/niri.nix)、[PC アプリ](../modules/apps.nix) で導入する。ファイルを開くアプリは [既定の関連付け](../modules/desktop-preferences.nix) で指定する。

| 用途 | アプリ・サービス |
|---|---|
| デスクトップ | Niri、SDDM、Xwayland Satellite、HackGen、wl-clipboard、grim、slurp、brightnessctl |
| 日本語入力 | Fcitx5 と [Mejiro IME](input-and-mounts.md) |
| ブラウザー・ファイル | Helium、Nautilus、LocalSend |
| 文書 | LibreOffice、Obsidian、Zathura、Xournal++、PDF Arranger |
| 画像 | Loupe、GIMP、Inkscape |
| 動画・音声 | VLC、Kdenlive、OBS Studio、HandBrake、Spotify |
| 設計・製造 | FreeCAD、Bambu Studio、SpaceMouse 用の spacenavd と spnavcfg |
| 通信・システム | Slack、NetworkManager、Bluetooth、PipeWire、polkit、電源管理、FUSE、Docker |

Omarchy は既存の Hyprland 環境を使う。Rio の互換設定は [アプリ設定](../modules/app-files.nix) の Hyprland 用の分岐にある。
