# Android / Nix-on-Droid（Galaxy Tab S11）

## 構成の分離

`flake.nix` の `nixOnDroidConfigurations.galaxy-tab-s11` は `aarch64-linux` 用。
Nix-on-DroidをAndroidアプリとして導入した環境が対象。通常のTermux単体やNixOSでは使わない。

```text
PC:      hosts/{omarchy,nixos}.nix → home.nix → modules/common.nix + PC用モジュール
Android: hosts/nix-on-droid.nix → hosts/android.nix → modules/common.nix
共通:    modules/common.nix → modules/cli.nix + modules/fish.nix
```

Androidのimport経路には `modules/desktop.nix`、`modules/apps.nix`、
`modules/editor.nix`、`modules/app-files.nix`、`modules/input-method-files.nix`、
`modules/mounts.nix` と `nixos/` を含めない。無効化フラグによる切替ではなく、
PC用モジュールを読み込まない。Niri、Hyprland、Quickshell、Ghostty、Fcitx5 と Mejiro IME、
rcloneのsystemd/FUSEマウント、PCのテーマ生成とパスはAndroidには配置しない。

共有するものはfishのプロンプト・関数・キー設定、CLIパッケージ定義。
AndroidでもHelixを既定エディターにするが、公式パッケージと組み込みのKanagawaテーマを使う。
Steel拡張・PCのHelixキー設定とLSP一式、Neovim/Yaziの独自設定はPC側のみ。
AndroidのNeovim/Yaziは各パッケージの既定設定で動く。GUI起動・クリップボード連携は
共有エイリアス中にあるが、Android側の専用連携はまだ追加していない。

## バージョンとパス

[Nix-on-Droid公式advancedテンプレート](https://github.com/nix-community/nix-on-droid/blob/release-24.05/templates/advanced/flake.nix)
に合わせ、Android用のNix-on-Droid / nixpkgs / Home Managerは24.05系列で独立させる。
CLI・Helix は PC と共通の `nixpkgs-apps`（`nixos-26.11`）から ARM 版を使う。
共有fishで使う新しいfzfオプションも、このアプリ用pinで揃える。
Home ManagerやNix-on-Droidの基盤ツールは24.05系列。
`system.stateVersion` / `home.stateVersion` は初期状態の互換性設定なので、
パッケージ更新時にも機械的に変更しない。

ユーザー名とホームはNix-on-DroidのHome Manager統合から受け取る。
既定では `nix-on-droid` / `/data/data/com.termux.nix/files/home`。
AndroidのUID/GIDをGitに書き込まない。リポジトリの配置先は任意。

## 導入・適用

1. Nix-on-Droidを導入し、初回セットアップを完了する。
2. Nix-on-Droid内で取得する。Gitがなければ先に `nix-shell -p git` を起動する。

   ```bash
   git clone https://github.com/JEEBIS27/dotfiles.git ~/dotfiles
   cd ~/dotfiles
   ```

3. 初回はNixからjustを一時起動し、ビルドだけで確認する。

   ```bash
   nix --extra-experimental-features 'nix-command flakes' run "path:$PWD#just" -- host
   nix --extra-experimental-features 'nix-command flakes' run "path:$PWD#just" -- build
   ```

   Nix-on-Droid 24.05 は起動に使う proot を固定のストアパスで参照する。このため Android の `just build` は `nix-on-droid switch` と同じく `--impure` で評価する。ビルドだけでは設定は切り替わらない。

4. 適用する。justもCLIパッケージとして導入される。

   ```bash
   nix --extra-experimental-features 'nix-command flakes' run "path:$PWD#just" -- switch
   ```

5. Nix-on-Droidのセッションを開き直す。`echo "$HOME"`、`echo "$EDITOR"`、
   `just --version`、`fish --version`、`hx --version`、`yazi --version` を確認する。
   fishの補完・構文強調・入力候補は標準機能を使用し、Sheldonは不要。
   以後はリポジトリ内で `just switch`、更新も含める場合は `just sync` を使う。

従来の `nix-on-droid switch --flake "path:$PWD#galaxy-tab-s11"` も引き続き使える。

既存ファイルと衝突したら、表示された対象だけをバックアップして再実行する。
自動上書きや全ホームの移行は行わない。PC用の `scripts/nixos.sh` は実行しない。

## 更新・検証

通常の設定更新はリポジトリ内で `just sync` を実行する。ローカル編集の適用は `just switch`、ビルドのみは `just build`。
Android だけの依存更新は `nix flake update nixpkgs-droid home-manager-droid nix-on-droid`。
アプリの更新はPCと共有する `nixpkgs-apps` のpinを更新する。
PC用の入力まで意図せず更新しないよう `flake.lock` の差分を確認する。

`python3 scripts/check-android.py` はAndroid構成の評価結果から、
CPUアーキテクチャ、ホーム、シェル、CLI、PC用設定・サービスの混入を確認する。
PC上での評価・derivation生成は実機のビルド・起動確認とは別。
Android用の完全ビルドはaarch64 Linuxビルダーか端末上で実施する。
Galaxy Tab S11実機のproot動作、ストレージ権限、日本語入力、ソフト/外付けキーボード、
端末の修飾キー送信は実機確認が必要。
