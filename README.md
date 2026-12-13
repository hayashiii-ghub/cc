# cc:

Macの棚にファイルや画像、リンク、テキストを集めて、AIと資料や成果物を受け渡せます。

**macOS 26以降・Apple Silicon / Intel** · [サイトで試す](https://cc.shigoto.dev) · [最新版をダウンロード](https://github.com/hayashiii-ghub/cc/releases/latest) · [更新履歴](https://github.com/hayashiii-ghub/cc/releases)

## セットアップ

DMGまたはZIPを開き、`cc.app` を「アプリケーション」に移します。
Appleの公証は受けていません。[初回起動がブロックされたら](https://support.apple.com/102445)、配布元を確認したうえで、システム設定の「プライバシーとセキュリティ」から「このまま開く」を選びます。

cc: を起動し、棚の右上の「… → Settings → AI Tools → Set Up」でCodex・Claude Code・Antigravity向けのCLIとスキルを設定します。更新するときは同じ画面で「Update」を選びます。

## 使い方

**Option + C** を短く押すか、メニューバーの「cc:」をクリックして棚を開きます。Finderで項目を選んで **Option + C** を0.35秒以上押してから離すと、選んだ項目が棚に入ります。

| 操作 | 方法 |
| --- | --- |
| 追加する | 棚やメニューバーの「cc:」にドロップします。「Paste」（⌘V）で貼り付けたり、「Files…」（⌘O）でファイルやフォルダを選んだりできます。 |
| 選ぶ | クリックで選択・解除、Shift＋クリックで範囲選択、⌘Aで全選択します。Escで選択を解除し、選択がないときは棚を閉じます。 |
| 取り出す | ドラッグするか「Copy」（⌘C）でコピーします。テキストとリンクだけをまとめてコピーすると、改行でつながります。 |
| 開く | ダブルクリックでファイルやリンクを開きます。テキストはコピーされます。 |
| 棚から外す | 「Remove」（⌘⌫）で外し、7秒以内なら「Undo」（⌘Z）で戻せます。次の追加・削除やアプリ終了で取り消しができなくなります。 |

AIには「棚の資料を読んで」「成果物をcc:に置いて」と頼めます。棚の項目を開いたり削除したりする操作も頼めます。

「…」からリストとアイコンの表示を切り替えたり、「Keep Open」で棚を開いたままにしたり、まとめてフォルダに書き出したりできます。全件を外すにはメニューバーの「cc:」を右クリックし、「Clear All」で件数を確認します。

## 設定と更新

棚の「… → Settings」を開きます。

- キー表示を押すとショートカットを変更できます。Escでキャンセルします。旧版で個別に設定した2つのキーは引き継がれます。「Reset to ⌥C」で短押し・長押しに戻せます。
- 「Open with」で項目を開くアプリを選びます。「Open at login」でログイン時の起動を切り替えます。
- 「Updates」でバージョンを確認し、「Check for Updates…」で更新を確認します。v0.4.0より前の版は手動でのインストールとデータ・設定の移行が必要です。

「Help」でこの手順を開き、「Quit cc:」で終了します。どちらもメニューバーの「cc:」を右クリックして選べます。

## データの扱い

資料はMac内にコピーされ、棚から外しても元ファイルは残ります。アカウント登録・クラウド同期・利用状況の収集はありません。クリップボードを読むのは貼り付けたときだけです。`cc://clipboard` を開いた場合も、棚で⌘Vを押して追加します。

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
