# 新規 minimal NixOS から環境を構築する

対象は x86_64 の NixOS とユーザー `jeebis`。インストーラーでは minimal 構成を選び、デスクトップ環境は追加しない。デスクトップ、Niri、SDDM、Fcitx5、基本アプリは dotfiles から導入する。

## 1. NixOS をインストールする

インストーラーでディスクとブート方式を設定し、NixOS を起動できる状態にする。インストール時に作成する `/etc/nixos/configuration.nix` と `hardware-configuration.nix` は、この PC 固有の設定として残す。

初回起動に必要な点を確認する。

- ユーザー名を `jeebis`、ホームを `/home/jeebis` にする。
- `jeebis` を `wheel` グループに加え、sudo を使えるようにする。
- ネットワーク接続を用意する。
- GPU など固有のハードウェア設定を確認する。特に NVIDIA は適切な NixOS ドライバー設定が必要。

dotfiles は `jeebis` として実行する。別の管理ユーザーでインストールした場合は、先に `jeebis` のログインと sudo を設定する。

## 2. dotfiles を取得して適用する

端末にログインし、次を実行する。

```bash
nix-shell -p git
git clone https://github.com/JEEBIS27/dotfiles.git ~/dotfiles
cd ~/dotfiles
nix --extra-experimental-features 'nix-command flakes' run "git+file://$PWD#just" -- switch
```

`/etc/nixos/flake.nix` がない場合、初回の `just switch` は `/etc/nixos` を日時付きでバックアップし、統合用の flake を生成してからビルド・適用する。既存の flake を使う場合は先に[統合時の注意点](#注意点)を確認する。途中でパスワードを求められたら `jeebis` の sudo パスワードを入力する。ビルドや適用が失敗した場合は、最初のエラーを確認してから続ける。

NixOS では Git で追跡した dotfiles を入力にする。追跡中のローカル編集はその回のビルドに反映し、ホストの固定先にはコミットを保存する。新規ファイルは内容を確認してからステージする。公開前の検査とスマホの登録に関しては[Jeebis Remote](phone-approval.md)を参照。

適用後、PC を再起動する。SDDM のログイン画面で **Niri** セッションを選んでログインする。初回は desktop、IME、テーマなどの初期設定が行われる。

## 3. 更新と個別操作

```bash
cd ~/dotfiles
just sync
```

`just sync` は Git の fast-forward pull 後に設定を適用する。手元の変更を適用するときは `just switch` を使う。

`just build` はシステムを切り替えずにビルドする。統合用の flake がない場合は初回の準備も行う。`build` と `switch` はどちらも成功後に `/etc/nixos/flake.lock` を更新するため、sudo 認証が必要になる。対象 OS だけを確認するには `just host` を使う。

公開リポジトリの取得には GitHub 認証は不要。push 用の HTTPS 認証には 1Password を使う `just git-auth` か、ブラウザーでログインする `just git-auth-web` を使う。[認証手順](authentication.md)を参照。

## Mejiro IME のビルドがメモリ不足で止まる場合

設定画面のコンパイル中に `rustc` が終了したら、カーネルの記録とスワップの空きを確認する。

```bash
journalctl -k -b -g 'oom-kill|Out of memory|Killed process'
free -h
swapon --show
```

`global_oom` と記録され、スワップがない場合は、ホスト側にスワップを用意する。Nix デーモンのメモリ上限を引き上げても、PC 全体の空きメモリは増えない。

次は暗号化された ext4 のルートに 16 GiB を確保する例。既存のスワップが十分なら追加は不要。`findmnt -T /var/lib` と `df -h /var/lib` で保存先と空き容量を確認する。Btrfs などではファイルの作成方法が異なる。

1. この PC の `/etc/nixos/configuration.nix` に次の設定を加える。`size` の単位は MiB。既存ファイルを変更しないよう、未使用のパスを選ぶ。

   ```nix
   swapDevices = [
     { device = "/var/lib/jeebis-build.swap"; size = 16384; priority = 10; }
   ];
   ```

2. 初回は新しい構成が適用される前にビルドが走る。先に同じパスと容量でスワップを有効にする。以下は `mkswap --file` を使える環境向け。ファイルが既にある場合は再初期化せず、`swapon --show` と所有者・権限を確認する。

   ```bash
   file=/var/lib/jeebis-build.swap
   if [[ ! -e "$file" && ! -L "$file" ]]; then
     sudo mkswap --file --size 16GiB "$file" &&
       sudo swapon --priority 10 "$file"
   fi
   swapon --show
   ```

3. スワップが有効になったことを確認して `just switch` を実行する。次回の起動からは NixOS が同じファイルを有効にする。

## 注意点

- `/etc/nixos/flake.nix` が既にある場合、自動生成と初回バックアップは行わない。先に既存設定を退避する。`just build` と `just switch` が使う入力名は `dotfiles`、出力名は `nixosConfigurations.jeebis`。既存のホスト構成に `dotfiles.nixosModules.personal` を追加する。生成例は [scripts/nixos.sh](../scripts/nixos.sh) の `setup` を参照する。
- ハードウェア、ディスク、ブート、ホスト固有の GPU 設定、ユーザーとパスワード、`system.stateVersion` はこの PC の NixOS 設定で管理する。VM 用の仮ディスク設定を使わない。
- TPM measured boot は初回構築に必要ない。別途有効化する場合だけ [TPM 設定手順](nixos-tpm-unlock.md)を参照する。
- GitHub、rclone、アプリのログイン、ライセンスなどの認証情報は同期しない。rclone の設定やクラウドの実ファイルも別途用意する。
- Home Manager が既存ファイルとの衝突で停止した場合、エラーに表示されたファイルを確認する。ファイルの内容が必要なら先にバックアップし、対象を確認してから再実行する。

切り替え後に起動できない場合は、ブートメニューから以前の NixOS 世代を選ぶ。起動後に戻す場合は次を使う。

```bash
sudo nixos-rebuild switch --rollback
```
