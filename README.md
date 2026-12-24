# cc:

Finderのフォルダで、Mac上のAIとファイルのコピーを受け渡します。

**macOS 26以降・Apple Silicon / Intel** · [サイトで試す](https://cc.shigoto.dev) · [最新版をダウンロード（DMG）](https://github.com/hayashiii-ghub/cc/releases/latest/download/cc-macos.dmg) · [更新履歴](https://github.com/hayashiii-ghub/cc/releases)

## セットアップ

DMGまたはZIPを開き、`cc.app` を「アプリケーション」に移します。
Appleの公証は受けていません。[初回起動がブロックされたら](https://support.apple.com/102445)、配布元を確認したうえで、システム設定の「プライバシーとセキュリティ」から「このまま開く」を選びます。

Finderの入口は常にホームフォルダ直下の `~/cc` です。初回は保存先を選び、Finderの使い方を確認してから、連携したいAIを選びます。「Not Now」で後回しにできます。あとから「Integrations」でCodex・Claude Code・Antigravity・Grok Buildごとに「Connect」で接続し、「Update」で更新できます。「Connected」（更新がある場合は「…」）から「Disconnect…」を選ぶと、確認後に解除します。選んだAIのスキルと共通CLIの名前はどちらも `cc-box` です。設定後はAIで新しいセッションを開いてください。解除しても共通CLIは残ります。

<a name="finderで受け渡す"></a>

## 使い方

メニューバーの「cc:」をクリックし、開きたいフォルダを選びます。普段の受け渡しには `Inbox`、繰り返し使う素材や定型文には `Pinned` を使います。Inboxの右の数字は中の項目数です。

右クリックの「Open cc in Finder」で `~/cc` を開けます。初回の「Show cc in Finder」で選択される `cc` をFinderの「よく使う項目」に追加すると、保存先を変えても同じ入口を使えます。旧 `cc Inbox` や `Snippets` の中身は元の場所に残ります。

- cc: の起動中に **Option + C** を短く押すと、専用のFinderウインドウで `~/cc` をカラム表示し、`Inbox` を選択します。背面にあるときは前面に戻し、もう一度押すと閉じます。⌥Cで閉じたときの位置とサイズを次回も使います。Finderでファイルを選んで0.35秒以上長押しすると、選択したファイルを `Inbox` にコピーします。初回はFinderの操作許可が必要です。
- `Pinned` 直下のテキストファイルを1つ選んで **Option + C** を長押しすると、本文をコピーします。貼り付け先で **⌘V** を押してください。ほかの場所でも、Finderでテキストファイルを右クリックして「サービス → Copy Text」を選べます。2 MiBまでのUTF-8またはBOM付きUTF-16に対応しています。
- メニューバーのフォルダを右クリックして「Copy Files…」を選ぶか、Finderの「サービス → Copy to cc:」でも原本を残してコピーできます。Finderで普通にドラッグするとファイルが移動する場合があります。
- コピーに成功するとメニューバーのフォルダに紙が入り、1件でも失敗すると横に揺れます。メニューバーのアイコンを非表示にすると、コピー結果は表示されません。
- AIに「ccに入れた画像を使って」「結果をccに入れて」と伝えます。Finderで名前を変えたら新しいファイル名で指定してください。

### CLI

```sh
cc-box path
cc-box add "/path/to/example.png"
cc-box list
cc-box get "example.png" --output "/new/path/example.png"
cc-box open "example.png"
cc-box add "/path/to/Logo.png" --to Pinned
cc-box add --text "Thank you." --title Reply --to Pinned
cc-box list Pinned
cc-box get "Pinned/Reply.txt" --text
```

引数なしの `cc-box open` はFinderで `~/cc` を開きます。`cc-box path` は現在の保存先を、`list` と `get` はそこにある実ファイルのパスを返します。

`cc-box list` はInbox直下、`cc-box list Pinned` はPinned直下の項目を表示します。AIフォルダや追加したリンクは対象外です。

名前が重なると追加は止まります。明示的に差し替えるには `cc-box replace "example.png" "/path/to/revision.png"`、取り除くには `cc-box remove "example.png"` を使います。いずれも対象の旧ファイルはMacのゴミ箱に入ります。フォルダを指定すると中身も対象です。組み込みのフォルダ自体はCLIから差し替えたり削除したりできません。

## 設定と更新

フォルダ一覧の歯車をクリックすると設定が開きます。左上の矢印で一覧に戻ります。Escで詳細、設定、一覧の順に閉じます。

- 「Folders」でPinnedとAIの表示を切り替えます。「Add Folder…」でダウンロードなどへのリンクをこのMacに追加できます。上下の矢印で一覧の並び順を変え、鉛筆でリンクの名前を変更します。右端の「−」を押し、「Remove Link」で確認するとリンクだけが外れます。元のフォルダやファイルはそのままです。
- 「Storage」でInboxとPinnedの保存先を選びます。初期設定の「On This Mac」では隠しフォルダ `~/cc/.local` に保存します。「Choose Folder…」で任意のフォルダも選べます。「iCloud Drive」では削除も同期されます。iPhone側では「ファイル → iCloud Drive → cc」を開きます。保存先を変えると `~/cc` 内のInboxとPinnedのシンボリックリンクだけが切り替わります。以前のファイルは元の場所に残り、元の保存先に戻すと再び使えます。AIや任意のフォルダのリンクはこのMacに残ります。
- 「AI Folder」で指示・メモリ・スキルへのFinderエイリアスを個別に表示できます。「Add Project…」でプロジェクトの指示書を追加できます。同じ名前のプロジェクトは同時に登録できません。「Remove…」でそのプロジェクトのエイリアスだけを外せます。開いて編集すると原本が変わります。AIの原本は同期・受け渡しの対象外です。

- 「Shortcuts」でキーの表示をクリックし、新しい組み合わせを押します。Escか再クリックで入力を取り消せます。「Reset to ⌥C」で初期設定に戻せます。
- 「General」にメニューバー表示、ログイン時の起動、ヘルプ、ライセンス、終了があります。「Show in menu bar」をオフにしてもショートカットは使えます。一覧に戻るには「アプリケーション」から `cc.app` を開きます。

- 「Open at login」でログイン時の起動を切り替えます。更新後に「Operation not permitted」と出た場合は、システム設定の「一般 → ログイン項目と機能拡張 → ログイン時に開く」に以前の「cc」が残っていれば、その項目だけを「−」で外し、cc: でオンにし直してください。
- 本体の更新は「Version」で確認します。「Install」でダウンロードし、「Relaunch」で再起動します。「Learn More」と表示される版はリンク先の手順で更新してください。

### 旧版からの切り替え

旧版の `~/cc/Inbox` や `~/cc/Pinned` が実フォルダの場合、cc: は自動で移動・上書きしません。データがあるMacごとに、以下をMacを操作できるAIに渡せます。

> cc: のFinderの入口を `~/cc` に切り替えてください。新しい版が `~/cc/.local` に対応していることと、現在の保存先を確認してください。cc: を終了し、変更前の状態を復元できるようにしてから、旧ローカル保存分と確認できる実フォルダのInboxとPinnedだけを `~/cc/.local/` の下へ移してください。移動先に同名の項目がある場合や出所が不明な場合は上書き・統合せず確認してください。旧設定の保存先が `~/cc` ならアプリのStorageで「On This Mac」を選び直し、iCloudや任意の保存先は維持してください。新しい版で⌥Cの入口とリンク先、cc-box path、list、list Pinnedを照合してください。接続済みのAIだけにcc-boxの更新を適用し、編集済みのスキルは残してください。確認後、不要と確かめた旧エイリアスと空の旧フォルダだけをゴミ箱へ移してください。同期中のフォルダや実ファイルのある旧フォルダは残してください。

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
