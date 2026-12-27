# 個別ログインと認証

Nix はアプリと CLI、just は各ユーザーのログイン操作を管理する。認証は `sudo just ...` ではなく通常ユーザーで実行する。秘密情報は Git や Nix 式に書かない。

## Fingerprint

NixOS enables `fprintd` and its global PAM integration so fingerprint
authentication is available consistently to the SDDM login, Tide lock screen,
`sudo`, Polkit and other PAM consumers. Password authentication remains as the
fallback. After `just switch`, enroll while physically at the PC:

```bash
just fingerprint
just fingerprint enroll left-thumb
just fingerprint list
just fingerprint verify
just fingerprint delete
```

Run these as the regular user, without `sudo`. Enrollment and verification are
interactive and are never performed during a build or activation.

## PC の単発認証

NixOS のローカルセッションで `tide-pc verify` を実行すると、sudo で `id -u` を一度実行する。PC を通常解除し、自分が依頼したときだけ「Jeebis · 管理者認証」で操作内容を確認する。パスワードを入力して Enter で確定する。Esc で中止できる。指紋の利用可否は PC の PAM 設定と機器による。

`tide-pc switch SYSTEM LOCK` の引数は [スマホ承認](phone-approval.md) と同じビルド済みシステムとホスト用 lock のストアパス。ローカルの develop と照合し、一般ユーザーで再評価した結果が一致すると、コミットとシステムのストアハッシュがポップアップに出る。承認後、ホストの構成が変わっていないことを確認して切り替える。成功後だけ `/etc/nixos/flake.lock` を同期する。スマホ側の独立した評価サービスが停止しているときも使える。

どちらも既存の sudo 権限を使い、`sudo -k -A` で今回の操作だけを認証する。Zenity が入力を直接 sudo に返す。パスワードは Island、エージェント、通知履歴に渡らない。Niri はこのウィンドウを画面キャプチャから除外する。対話端末の `tide-auth` は対象の端末に sudo の有効期間を設けるため、単発認証とは権限の範囲が異なる。

## 最初の導入

公開されている Mejiro IME と Mejiro_Engine の取得に GitHub 認証は不要なので、初回から `just switch` を実行できる。push や別の非公開リポジトリへのアクセスが必要な場合は、下記の GitHub 認証を設定する。

NixOS は NixOS モジュールで 1Password アプリと CLI、Polkit の許可、CLI の setgid ラッパーを導入する。Omarchy は Home Manager でアプリ・CLI を導入するが、Linux のアプリ連携に必要なホスト側の権限設定は別途必要。Android はこの PC 用の 1Password 構成の対象外。

```bash
just op-auth
```

1Password アプリにログインし、Settings > Security でシステム認証による解除、Settings > Developer で CLI 連携を有効にする。`op-auth` はアプリを開いて `op whoami` で接続を確認する。初回のアカウント追加や CLI 連携スイッチはアプリ内で操作する。

## GitHub

GitHub の personal access token (PAT) を 1Password に保存する。対象の非公開リポジトリの Contents 読み取り権限が必要。push にも使う場合は書き込み権限も付ける。GitHub アカウントのパスワードは使用しない。

1Password の対象フィールドから secret reference をコピーして実行する。

```bash
just git-auth 'op://Vault/GitHub/token'
# 引数を省略すると参照を対話入力する
just git-auth
just gh auth status
just gh repo list
```

`git-auth` は PAT が有効か確認し、参照文字列だけをローカルの Git 設定へ保存する。Git の HTTPS helper は必要時に `op read` で PAT を取得し、Git の credential protocol にのみ返す。GitHub CLI は `just gh ...` で同じ参照を使う。トークン本体を設定ファイルへ書き出さない。以前の `gh` の認証は自動削除しない。

1Password を使わない場合は `just git-auth-web` でブラウザー認証に戻せる。

NixOS の `just switch` と `just build` は `/etc/nixos` の一時コピーを作り、入力取得とビルドを通常ユーザーとして実行する。初回の統合設定、必要に応じた Nix デーモンのメモリ上限設定、システム適用、ホスト用ロックの保存には sudo を使う。一時コピーは終了時に削除する。root に 1Password のトークンは渡さない。

## Google Drive / OneDrive

```bash
just rclone-auth gdrive
just rclone-auth onedrive
# 両方を順に設定する場合
just rclone-auth
just rclone-start
```

未作成なら対話設定を開く。名前を `gdrive` / `onedrive`、種類を `drive` / `onedrive` として作成し、ブラウザーで OAuth を承認する。既存なら `rclone config reconnect` で再認証し、既存設定を保持する。設定は `~/.config/rclone/rclone.conf`（XDG_CONFIG_HOME を指定した場合はその配下）に保存し、権限を 600 にする。実行中のマウントは自動再起動しない。

## コマンドの使い分け

| コマンド | 用途 |
|---|---|
| `just switch` | 現在の設定を適用 |
| `just build` | 適用せずビルド。NixOS では初回の統合設定とホスト用ロックの保存を含む |
| `just sync` | GitHub の設定を pull して適用 |
| `just update-apps` | `nixpkgs-apps` を更新して適用。NixOS では OS 本体も更新対象 |
| `just setup` | NixOS 統合設定の初回作成とビルド |
| `just auth-status` | 1Password / GitHub の設定状態と rclone の remote 名を確認 |
| `just check` | 構文検査とテスト。Git 作業ツリーではインデックスと未送信の履歴も検査 |

ChatGPT・Slack・Spotify・ブラウザーなど GUI アプリのログインは各アプリ内で行う。rclone の OAuth は 1Password のパスワードでは代替できない。

参考: [1Password CLI のアプリ連携](https://developer.1password.com/docs/cli/get-started/)、[GitHub の PAT と 1Password](https://developer.1password.com/docs/cli/shell-plugins/github/)、[rclone reconnect](https://rclone.org/commands/rclone_config_reconnect/)。
