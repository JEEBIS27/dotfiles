# Jeebis Island と AI エージェント

デスクトップの Home Manager 適用時に、各クライアントの標準のユーザー設定へ作業通知用のフックと、質問用のローカル MCP サーバー `tide_island` を登録する。エージェント本体のインストールやログインは各クライアントで行う。新しいセッションで設定を読み込み、クライアントがフックやサーバーの確認を求めた場合は内容を確認する。

| クライアント | 作業通知 | MCP 設定 |
|---|---|---|
| Codex | `~/.codex/hooks.json` | `~/.codex/config.toml` |
| Claude Code | `~/.claude/settings.json` | `~/.claude.json` |
| Gemini CLI | `~/.gemini/settings.json` | 同左 |
| Antigravity IDE・App・CLI | `~/.gemini/config/hooks.json` | `~/.gemini/config/mcp_config.json` |

Claude Code、Gemini CLI、Antigravity の設定は `scripts/tide-agents.py` が追加する。既存の別のフック、同名の MCP 設定、無効化の指定は保持する。シンボリックリンクや重複キーのある JSON、コメント付きなど標準 JSON として読めないファイルは変更せず、Home Manager のログに対象ファイル名を出す。これらのファイルの内容や認証情報を Nix store や Git に保存しない。

## 作業と質問

作業中は経過時間と利用中のツール名、終了時は完了や失敗が表示される。クライアントとセッションの組み合わせで識別するため、別のエージェントを同時に使える。Antigravity はモデルの呼び出し前に作業中となり、バックグラウンドの処理が残る停止イベントでは完了扱いにしない。Herdr 内では `HC_TERMINAL_ID` で同じ端末からの報告をまとめる。専用フックのないクライアントも Herdr が状態を検出できれば表示される。

- 通常のフックは会話ログを開かず、プロンプト、コマンド引数、実行結果を Island に送らない。ローカルのソケットに接続できないときもエージェントを止めない。
- Claude Code や Gemini CLI が操作待ちを通知した場合、Island から元のアプリに戻って応答する。ツール実行前のイベントだけで操作待ちとは判定しない。承認・拒否の操作はクライアントが扱う。
- エージェントが明示的に `tide_island` の `ask_user` を呼んだときは、その質問と選択肢を表示する。回答は呼び出し中のクライアントに返す。クライアントの組み込み質問が自動で置き換わることはない。

## 動作確認

`python3 scripts/check-tide-activities.py "$HOME/.local/bin/tide-activity"` は、一時ディレクトリの設定、専用ソケット、各社の形式に合わせたテスト入力と模擬 Herdr で、重複の抑制、通知、質問への返信、キャンセル、オフライン時の挙動を検証する。実際のエージェントのアカウントや API は使わない。

仕様は [Claude Code フック](https://code.claude.com/docs/en/hooks) と [MCP](https://code.claude.com/docs/en/mcp)、[Gemini CLI フック](https://geminicli.com/docs/hooks/reference/) と [MCP](https://geminicli.com/docs/tools/mcp-server/)、[Antigravity フック](https://antigravity.google/docs/hooks/) と [MCP](https://antigravity.google/docs/mcp/) を参照。
