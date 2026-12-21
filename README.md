# cc:

Finderのフォルダで、Mac上のAIとファイルのコピーを受け渡します。

**macOS 26以降・Apple Silicon / Intel** · [サイトで試す](https://cc.shigoto.dev) · [最新版をダウンロード（DMG）](https://github.com/hayashiii-ghub/cc/releases/latest/download/cc-macos.dmg) · [更新履歴](https://github.com/hayashiii-ghub/cc/releases)

以下はFinder版（v0.7.0以降）の手順です。v0.6.0をお使いの方は[棚版の使い方](https://github.com/hayashiii-ghub/cc/blob/v0.6.0/README.md)をご覧ください。

## セットアップ

DMGまたはZIPを開き、`cc.app` を「アプリケーション」に移します。
Appleの公証は受けていません。[初回起動がブロックされたら](https://support.apple.com/102445)、配布元を確認したうえで、システム設定の「プライバシーとセキュリティ」から「このまま開く」を選びます。

初めて設定を開いたとき、AI連携が未設定なら隣に「AI Tools」が開きます。「Not Now」で閉じた場合はメニューバーの「cc:」から「AI Tools」を開けます。「Set Up」を押すと、共通のCLIと、Codex・Claude Code・Antigravity・Grok Build用のスキルが入ります。名前はどちらも `cc-box` です。設定後はAIで新しいセッションを開いてください。

旧版の `cc-shelf`・`cc-handoff` を使っている場合は「AI Tools」で更新してください。選んだアプリの旧CLIリンクと未編集の旧スキルを移行し、手で編集した旧スキルは残します。自作のスクリプトからは `cc-box` を呼び出してください。

<a name="finderで受け渡す"></a>

## 使い方

設定で「Open in Finder」を押すと、最初は「書類」の `cc` が開きます。保存先に独自のアイコンがなければ、cc: のロゴ入りフォルダになります。よく使う場合はFinderのサイドバーにドラッグできます。cc: を終了しても、このフォルダと `cc-box` は使えます。

普段の受け渡しは `cc` 直下で行います。設定の保存先の横には `cc-box list` と同じ件数が表示されます。よく使う素材用の `Pinned` と定型文（`.txt`）用の `Snippets` は自動で作られ、件数には含まれません。残したいものはFinderで移動し、AIには `Pinned/Logo.png` のように指定してください。同名のフォルダはそのまま使い、既存のファイルは自動で移動しません。

- cc: の起動中は **Option + C** でフォルダを開けます。Finderでファイルを選んで0.35秒以上長押しすると、選択したファイルをコピーします。初回はFinderの操作許可が必要です。
- `Snippets` 直下のテキストファイルを1つ選んで **Option + C** を長押しすると、本文をコピーします。貼り付け先で **⌘V** を押してください。ほかの場所でも、Finderでテキストファイルを右クリックして「サービス → Copy Text」を選べます。2 MiBまでのUTF-8またはBOM付きUTF-16に対応しています。
- メニューバーのフォルダを右クリックして「Copy Files…」を選ぶか、Finderの「サービス → Copy to cc:」でも原本を残してコピーできます。Finderで普通にドラッグするとファイルが移動する場合があります。
- AIに「ccに入れた画像を使って」「結果をccに入れて」と伝えます。Finderで名前を変えたら新しいファイル名で指定してください。

### CLI

```sh
cc-box path
cc-box add "/path/to/example.png"
cc-box list
cc-box get "example.png" --output "/new/path/example.png"
cc-box open "example.png"
cc-box add "/path/to/Logo.png" --to Pinned
cc-box add --text "Thank you." --title Reply --to Snippets
cc-box list Pinned
cc-box list Snippets
cc-box get "Snippets/Reply.txt" --text
```

`cc-box list` は受け渡し中の項目だけを表示します。`Pinned` と `Snippets` はそれぞれ指定して中身を確認できます。どちらも直下の項目を扱えます。

名前が重なると追加は止まります。明示的に差し替えるには `cc-box replace "example.png" "/path/to/revision.png"`、取り除くには `cc-box remove "example.png"` を使います。いずれも対象の旧ファイルはMacのゴミ箱に入ります。フォルダを指定すると中身も対象です。`Pinned` と `Snippets` 自体はCLIから差し替えたり削除したりできません。

## 設定と更新

メニューバーの「cc:」入りフォルダをクリックすると設定が開きます。「Show in menu bar」は初期設定でオンです。オフにしてもショートカットは使えます。設定に戻るには「アプリケーション」から `cc.app` をもう一度開きます。

- 「Change…」で別の専用フォルダを選べます。選択したフォルダ内のファイルはAI連携の対象になります。前のフォルダの中身は移動しません。書類をiCloudで同期しているときは受け渡し用のコピーも同期対象です。
- 「Shortcuts」でキーの表示をクリックし、新しい組み合わせを押します。Escか再クリックで入力を取り消せます。「Reset to ⌥C」で初期設定に戻せます。
- 「AI Tools」で連携を確認できます。左下の「?」はヘルプ、右下の電源は終了です。
- 「Open at login」でログイン時の起動を切り替えます。更新後に「Operation not permitted」と出た場合は、システム設定の「一般 → ログイン項目と機能拡張 → ログイン時に開く」に以前の「cc」が残っていれば、その項目だけを「−」で外し、cc: でオンにし直してください。
- 本体の更新は「About cc:」を開き、ロゴ横で確認します。「Install」でダウンロードし、「Relaunch」で再起動します。「Learn More」と表示される版はリンク先の手順で更新してください。

## 以前の棚を使っていた方へ

Finder版はクリップボードの履歴を記録しません。以前の棚やピンは元の保存先に残り、新しいフォルダには自動で移りません。必要な項目は[棚版](https://github.com/hayashiii-ghub/cc/releases/tag/v0.6.0)で書き出し、Finderでコピーしてください。旧版の依頼・返信コマンドはFinder版では使えません。

## ソースから実行する

Xcodeを用意し、リポジトリのルートで実行します。

```sh
make check
make run
```

## サイトを開発する

共通のDockerイメージ `dev-environment` を使い、リポジトリのルートで実行します。Node.js は [`site/.node-version`](site/.node-version)、Bun とビルドツールは [`site/package.json`](site/package.json) に固定しています。

```sh
docker compose run --rm dev bun install --frozen-lockfile
docker compose run --rm dev bun run check
docker compose run --rm dev bun run test
docker compose run --rm --service-ports dev bun run dev
```

[プレビュー](http://localhost:8795)を確認したら、Control + Cで終了します。同じサービスで `bun run cf:check` と `bun run cf:check:production` を実行すると、公開せずに検査できます。公開手順は [AGENTS.md](AGENTS.md#site) にあります。

## ライセンスとクレジット

サイトの表現は[CodexIsland](https://github.com/ericjypark/codex-island)を参考にしています。独立したプロジェクトです。

[MIT](LICENSE) · [第三者ライセンス](THIRD_PARTY_NOTICES.md)
