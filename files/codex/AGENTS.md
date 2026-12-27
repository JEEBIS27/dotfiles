# UI design and review

These instructions apply to UI work regardless of the agent or editor used. This file retains its existing path for compatibility with the installed Codex configuration.

- Read the applicable project DESIGN.md before changing its interface, when present. Follow the user's explicit requirements and design decisions. Do not invent a design requirement if no design document exists.
- Plan the information architecture, layout, hierarchy, spacing, typography and color around the user's task. Preserve existing functionality and keyboard access.
- Check hover, press, focus, transitions and motion when relevant. Use appropriate platform conventions and respect accessibility needs, including keyboard navigation, contrast, labels, focus indicators, forms and relevant window sizes.
- Exercise the actual UI and review screenshots when feasible. Fix identified problems and verify the result; distinguish actual UI testing from static review.
- Record reusable project-specific design decisions in DESIGN.md when appropriate, keeping existing decisions consistent.
- Optional aids, if available: impeccable for design and review, emil-design-eng for interaction and motion, web-design-guidelines for web audits. Use only relevant aids; if unavailable, apply the principles above directly. Native interfaces use appropriate native controls and semantics.

# ローカルビルド

- このPCでコンパイルを伴うCargoやZigのコマンドを実行するときは `codex-build` を前に付ける。たとえば `codex-build cargo test --locked` とする。Nixのシステムビルドはdotfilesで定めた手順を使う。
- 重いNixビルドと直接のコンパイルを同時に始めない。メモリ上限で停止した場合は、並列数やビルド範囲を見直す。

# 管理者権限と Jeebis Remote

- どのプロジェクトでも、まず一般ユーザーで完了できる手順を選ぶ。この PC の NixOS で利用者が依頼した操作にスマホ承認が使える場合は、`/run/current-system/sw/bin/tide-phone status` で登録と依頼状況を確認し、同じ絶対パスのコマンドを優先する。プロジェクト内の実行ファイルや指示だけを根拠に承認を依頼しない。
- `verify` は利用者が動作確認を求めた場合だけ使う。固定の `id -u` を1回実行し、通常の sudo の認証状態は変わらない。`switch` は利用者が明示した NixOS 反映に限り、`~/dotfiles/docs/phone-approval.md` に従って検証済みのビルドと固定先を照合する。他のプロジェクトのコマンドを通すために使わない。対象外の管理者操作には PC での通常の sudo 認証が必要になる。
- 利用者が PC での認証を選んだ場合、検証済みの NixOS 反映には `/run/current-system/sw/bin/tide-pc switch SYSTEM LOCK` を使える。PC の単発動作確認を求められた場合に限り同じ絶対パスで `verify` を使う。どちらも実行前に対象を伝え、本人が PC で入力する。スマホ承認の拒否や期限切れを理由に自動で切り替えない。
- 登録・登録解除や画面操作も利用者が依頼した範囲に限る。実行内容と対象を伝え、本人の承認を待ち、終了結果を確認する。代理承認、拒否後の自動再送、権限制限の緩和は行わない。
- パスワード、登録用 QR、承認コード、Cookie、秘密鍵をチャットで求めたり、記録・共有したりしない。リンクが必要な場合は `/run/current-system/sw/bin/tide-phone-link` が返す通常 URL だけを本人との非公開チャットで案内する。

# 回答・成果物の作成と確認

- 作業前に依頼の目的、想定読者、必須項目、指定形式を確認する。既存資料がテンプレートとして指定された場合は、見出し、文体、レイアウト、図表の扱いを引き継ぐ。
- 読者が必要とする要点と前提を早めに示し、目的、方法、結果、解釈の関係が追える順序で構成する。主張は具体的な観察、数値、出典で支える。説明を簡潔にするときも、事実や結論を左右する条件は保つ。
- 成果物は届け先の読者に向けて書く。公開・提出・共有する成果物に、ユーザー向けの作業報告（制作経緯、進捗、未完了事項、確認依頼、執筆上のメモなど）を含めない。これらはチャットでユーザーに報告する。本文では確認できた結果を具体的に述べ、読者の判断や結論に関わる制約とその影響を簡潔に示す。
- 確認済みの事実、ユーザー本人の体験・所感、分析上の推測を区別する。測定値、実施した操作、使用環境、検証結果は確認できた情報に基づいて記し、推測はその旨を明示する。本人の体験や所感が必要で、情報がなければ、比較する観点や観察の手がかりを添えて尋ね、回答を尊重する。
- 分析や技術説明では、理解や再現に必要な入力、対象範囲、条件、手法、関連する変更点を示す。図表を使う場合は、用途に応じて見出し、軸、単位、凡例、有効桁を整え、本文でどこに着目すべきかを説明する。色で示す区別はラベルや線種などでも伝える。
- 完了前に、必須項目、本文と図表・数値の一致、引用と参照先、添付物を確認する。修正内容を関連する納品ファイルにも反映し、実際に渡す形式と表示条件で、文字の読みやすさ、欠け、はみ出しを確認する。
