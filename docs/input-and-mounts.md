# 日本語入力・クラウドマウント

## NixOS の日本語入力

Niri では Fcitx5 と Mejiro IME を使う。[NixOS モジュール](../nixos/input-method.nix) が Fcitx5 のアドオンと Wayland フロントエンドを有効にする。Mejiro IME と変換エンジンのソースは [flake.nix](../flake.nix) で個別に固定している。

初回の Home Manager 適用時に `~/.config/fcitx5/profile` がなければ、日本語キーボードと Mejiro IME の [初期プロファイル](../modules/input-method-files.nix) を作成する。既存のプロファイルやシンボリックリンクは保持する。以前から Fcitx5 を使っていて Mejiro が候補にない場合は、Fcitx5 の設定で入力メソッドの一覧を確認する。学習履歴・ユーザー辞書は各端末で管理する。

新しい入力コンテキストは IME オフで始まる。別の入力欄に移動して戻ると、元のコンテキストの状態に戻る。同じコンテキストを複数の入力欄で使うアプリでは、オン・オフの状態も共有される。

- [入力経路と開発版の指定](input-method-routing.md) では GTK、Qt、XWayland、ブラウザーでの入力と、ローカルの Mejiro ソースを使う方法を説明する。
- [ビルド時のメモリ対策](nixos-install.md#mejiro-ime-のビルドがメモリ不足で止まる場合) ではスワップと並列数を確認できる。

Omarchy では既存の OS 側の IME を使う。Android の CLI 構成には PC の IME やマウント設定を含めない。

## PC のクラウドマウント

[ユーザーサービス](../modules/mounts.nix) は `~/.config/rclone/rclone.conf` がある場合に起動する。認証情報を含むこのファイルは端末ごとに作成する。

| リモート名 | マウント先 | ユーザーサービス |
|---|---|---|
| `gdrive` | `~/GoogleDrive` | `rclone-gdrive` |
| `onedrive` | `~/OneDrive` | `rclone-onedrive` |

```bash
just rclone-auth
just rclone-start
systemctl --user status rclone-gdrive rclone-onedrive
```

未作成なら表の名前で対話設定し、既存なら再認証する。片方だけ設定する場合は `just rclone-auth gdrive` のようにリモートを指定し、対応するサービスだけを `systemctl --user start rclone-gdrive` で起動する。詳しくは [認証とセットアップ](authentication.md) を参照。
