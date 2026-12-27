# dotfiles 作業方針

このファイルは本リポジトリ固有の指示である。利用者の共通作業方針が別途提供される場合は併せて適用する。現在のブランチ・差分・README・関連仕様とテストを確認してから作業する。

## 構成
- `README.md`、`docs/desktop-architecture.md`、`docs/development.md`、`flake.nix`、`flake.lock`、`justfile` と対象ホストの設定を参照する。 `just host` で対象を確認し、NixOS・他の環境・Android向け構成の適用範囲を区別する。
- バージョンや仕様の変更に起因する問題は対象の現行仕様に合わせて解決する。関連しないlockfile・環境の更新を混ぜない。独自パッチの導入は事前に利用者の確認を得る。
- UIの開発・レビューでは、必要に応じて `files/codex/AGENTS.md` を参照する。このファイルの既存配置はCodexとの互換性のため維持するが、記載原則は他のエージェントにも適用できる。

## 検証・反映
- `just test`、`just lint` を変更範囲に応じて実行する。 `just build` も環境によっては初回に `/etc/nixos` の準備を伴う。対象ホスト・既存設定・権限を確認し、安全に実行できない場合は保留する。
- `just switch`、`just sync`、`just update-apps` は実環境への反映や更新を伴う。通常の検証の代わりに使わず、対象・変更範囲・実行許可を確認する。
- NixOS のスマホ承認は `files/codex/AGENTS.md` と `docs/phone-approval.md` に従う。切り替えの依頼前に反映先のストアパス、対象コミット、同期するホスト用 lock を照合し、完了後は稼働中のシステムと `/etc/nixos/flake.lock` を確認する。
- コミットには GitHub の noreply アドレスを使い、`just check-publication` でインデックスと未送信の履歴を検査する。端末固有の URL、登録情報、秘密鍵、通知の購読先、個人の添付ファイルを含めない。
- 初回 clone 時と検査コード更新時は内容を確認して `just install-publication-hook` を実行する。`just check-push` は全ローカルブランチとタグを送信せずに検査する。検出や検査エラーがあれば公開を止め、フックを回避しない。詳細は `docs/phone-approval.md` を参照する。
- 実装・修正が問題なく完了し、対象実環境で安全に検証できる場合は、依頼範囲内で反映、動作確認し、commitする。実環境にアクセスできない場合は未反映として記録する。push・公開は承認された範囲に限る。
