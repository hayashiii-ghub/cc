# cc:

資料や成果物をエージェントと受け渡す、macOSの小さな棚。
ファイル・画像・リンク・テキストを集めて「棚の資料を読んで」「cc:に置いて」と頼めます。

macOS 26以降・Apple Silicon / Intel対応。無料・オープンソース。
[サイト](https://cc.shigoto.dev) · [ダウンロード](https://github.com/hayashiii-ghub/cc/releases/latest)

## 使い方

1. DMGまたはZIPの`cc.app`をApplicationsへ入れて起動します。
2. 棚右上の **… → Settings → AI Tools → Set Up** でCodex・Claude Code・Antigravity向けのCLIとスキルを設定します。更新は同じ画面の **Update** から。
3. メニューバーの`cc:`をクリックして棚を開きます。**Paste**（⌘V）でコピーしたファイル・画像・リンク・テキストを、**Files…**（⌘O）でファイルやフォルダを追加します。棚全体またはメニューバーの`cc:`にもドロップできます。

項目をクリックするたびに選択・解除できます。Shift＋クリックで範囲選択、⌘A で全選択。選んだ項目をドラッグするか **Copy**（⌘C）で取り出します。テキストとリンクだけをまとめてコピーすると改行でつながります。ダブルクリックでファイルやリンクを開き、テキストはコピーします。

**Remove**（⌘⌫）で選択した項目をすぐ棚から外します。直後の **Undo**（⌘Z）で7秒以内に戻せます。次の追加・削除やアプリ終了で取り消しは終了します。Esc で選択を解除し、選択がないときは棚を閉じます。

**…** でリストとアイコンの表示切り替え、**Keep Open**（棚を開いたままにする）、まとめてフォルダへ書き出す操作ができます。全件を消す場合はメニューバーの`cc:`を右クリックし、**Clear All** で件数を確認します。クリップボードを読むのは貼り付けを実行したときだけです。`cc://clipboard` を開いた場合も、棚で ⌘V を押して追加します。

**Option + C** を短く押すと棚が開閉します。Finderで項目を選び、同じキーを0.35秒以上押して離すと、選択した項目を棚に追加します。
**Settings** のキー表示を押すと変更でき、Escで取り消せます。旧版で個別に変更した2つのキーは引き継がれ、**Reset to ⌥C** で短押し・長押しに切り替えられます。
開くアプリは**Settings → Open with**で選べます。AIにも棚の項目を開く・削除するよう頼めます。
設定の一番下にある **Help** でこの手順を開き、**Quit cc:** で終了します。メニューバーの「cc:」を右クリックしても選べます。

資料はMac内にコピーして保存し、棚から削除しても元ファイルは残ります。
アカウント登録・クラウド同期・利用状況の収集はありません。
**Settings → Updates**でバージョンを確認し、**Check for Updates…**で更新を確認できます。**Open at login**で、ログイン時に自動で起動できます。v0.4.0より前の版は手動導入とデータ・設定の移行が必要です。

Appleの公証は未対応です。初回起動がブロックされた場合は、信頼できる配布版か確かめて、macOSの**プライバシーとセキュリティ → このまま開く**を使います。
セットアップ・開発・公開手順は[AGENTS.md](AGENTS.md)へ。

サイトの表現は[CodexIsland](https://github.com/ericjypark/codex-island)を参考にしています。独立したプロジェクトです。
[MIT](LICENSE) · [第三者ライセンス](THIRD_PARTY_NOTICES.md)

## サイトを開発する

共通のDockerイメージ `dev-environment` を使い、リポジトリのルートで実行します。Node.js は [`site/.node-version`](site/.node-version)、Bun とビルドツールは [`site/package.json`](site/package.json) に固定しています。

```sh
docker compose run --rm dev bun install --frozen-lockfile
docker compose run --rm dev bun run check
docker compose run --rm dev bun run test
docker compose run --rm --service-ports dev bun run dev
```

[プレビュー](http://localhost:8795)を確認したら、Control + Cで終了します。同じコンテナで `bun run cf:check` と `bun run cf:check:production` を実行すると、公開せずに検査できます。公開手順は [AGENTS.md](AGENTS.md#site) にあります。
