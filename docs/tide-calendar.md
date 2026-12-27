# Tide Island と Google カレンダー

Google カレンダーの予定を月表示や日ごとのメモと一緒に確認できる。日時、件名、Google Meet へのリンクを取り込み、Google 側のポップアップ通知の時刻に Island で知らせる。連携は任意で、接続するまで Google には通信しない。メモは従来どおり端末内だけに保存する。

## 接続

1. [Google Cloud で Calendar API を有効にする](https://developers.google.com/workspace/calendar/api/quickstart/python#enable_the_api)。OAuth 同意画面を設定し、テスト公開の場合は自分の Google アカウントをテストユーザーに加える。
2. [デスクトップ アプリ用 OAuth クライアント](https://developers.google.com/identity/protocols/oauth2/native-app) を作成する。ダウンロードした JSON を自分だけが読める場所に保存する。ファイルを dotfiles や Nix ストアに入れない。
3. ログイン中のグラフィカルセッションの端末から以下を実行し、ブラウザで予定の読み取りを許可する。Google パスワードをコマンドに渡す必要はない。

```sh
chmod 600 ~/.config/tide-island/google-client.json
tide-calendar login --client ~/.config/tide-island/google-client.json
tide-calendar status
```

既定ではそのアカウントのメインカレンダーを読む。複数のカレンダーを選ぶ場合は接続時に `--calendar primary --calendar '別のカレンダーのID'` を加える。ID は各カレンダーの設定にある「カレンダーの統合」で確認できる。再接続すると、以前のアカウントと選択を置き換える。

ブラウザからの認可結果は一度だけ、最長4分間、端末内のループバックアドレスで受け取る。認可コードを PKCE と照合して交換し、[予定の読み取り専用スコープ](https://developers.google.com/workspace/calendar/api/auth) だけを要求する。認可の有効期限切れや権限変更後は再接続する。

## 表示と通知

- 月表示では予定がある日に最大3つの点が付く。日付を選ぶと全件をスクロールできる。方向キーで日付や予定を選択し、Enter で予定を開く。Tab で Meet ボタンやメモへ移動し、Esc で月表示に戻る。
- 終日は指定日のまま、時刻のある予定は端末の時刻で表示する。繰り返し予定は各回を区別し、辞退済みと取り消し済みの回を除く。非公開の件名は「非公開の予定」に置き換える。
- [Google の予定とリマインダー](https://developers.google.com/workspace/calendar/api/v3/reference/events/list) のうちポップアップだけを対象にする。個別設定、既定の設定、通知なしを尊重する。メール通知は扱わない。ブラウザからも同じ通知が来る場合は Google カレンダーのブラウザ通知を調整する。
- 通知から予定を開く、Meet を開く、5分後に再通知する、閉じる操作ができる。終了まで5分以下の予定には5分後の再通知を出さない。これらの操作で Google 側の予定を変更しない。
- 直近42日から先76日までを約3分ごとに更新し、通知時刻を約10秒ごとに確認する。スリープ復帰時には直近5分以内の未通知分を扱う。取り消しや時刻変更は次の同期で反映する。
- 通信に失敗した場合は再試行し、月表示に「同期を確認」と表示する。同じログインセッション中は最終同期から24時間までキャッシュを使う。この間はオフライン中の予定変更を反映できない。`tide-calendar status` で接続状況と最終同期時刻を確認できる。

## 保存と切断

OAuth クライアント情報、更新トークン、選択したカレンダー ID と再通知の記録は `$XDG_STATE_HOME/tide-island/calendar/`（既定では `~/.local/state/tide-island/calendar/`）に保存する。ファイルは所有者のみ読み書きできる平文のため、他者への共有や公開バックアップは避ける。予定の件名、日時、カレンダーや Meet のリンクは `$XDG_RUNTIME_DIR/tide-island/calendar*.json` に保存する。説明文・参加者一覧は保存しない。画面共有などで Island が非公開モードになると、予定とマーカーを隠す。

`tide-calendar logout` は端末内の認証情報、再通知の記録、予定キャッシュを削除する。自分でダウンロードしたクライアント JSON は残る。Google 側のアクセス許可も取り消すには [Google アカウントの接続管理](https://myaccount.google.com/connections) を使用する。

## 検証

`python3 -B scripts/check-tide-calendar.py` で一時ディレクトリとループバック上のテストサーバーを使い、認可応答の照合、トークン更新、複数ページの取得、時差、予定変更、再通知、オフライン動作、切断を検証する。個人の Google アカウントは使用しない。
