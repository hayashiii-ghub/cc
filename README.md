# cc:

FinderからAIにファイルを渡すMacアプリです。ファイルを選んで **Option + C を長押し** すると、原本を残してコピーを渡せます。

**[cc: をダウンロード](https://github.com/hayashiii-ghub/cc/releases/latest/download/cc-macos.dmg)** · [デモ](https://cc.shigoto.dev/) · [更新履歴](https://github.com/hayashiii-ghub/cc/releases)

macOS 26以降 · Apple Silicon / Intel

<a href="https://cc.shigoto.dev/?lang=ja">
  <picture>
    <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="./.github/readme/compact-dark.png">
    <source media="(max-width: 600px)" srcset="./.github/readme/compact-light.png">
    <source media="(prefers-color-scheme: dark)" srcset="./.github/readme/wide-dark.png">
    <img src="./.github/readme/wide-light.png" width="640" alt="cc: のデモを見る。猫の元写真と、AIが背景を消した画像がFinderに並ぶ様子">
  </picture>
</a>

## セットアップ

1. DMGを開き、「cc:」を「Applications」にドラッグします。コピーした「cc:」をアプリケーションフォルダから開きます。
2. 保存先を選びます。迷ったら「On This Mac」で始められます。
3. 「Integrations」で使うAIの「Connect」を押し、そのAIで新しい会話を開きます。

Appleの公証は受けていません。開けないときは配布元を確認し、[Appleの案内](https://support.apple.com/ja-jp/102445)に従ってください。

<a name="finderで受け渡す"></a>

## 使い方

| やりたいこと | 操作 |
| --- | --- |
| ファイルをAIに渡す | Finderで選んで **Option + C を長押し**。`Inbox` にコピーされます。 |
| 受け取ったファイルを見る | **Option + C を短く押す** と、専用のFinderを表示・非表示にできます。 |
| 定型文を使う | `Pinned` 直下のテキストファイルを1つ選び、**Option + C を長押し**。本文を **⌘V** で貼れます。 |

たとえば画像を1枚入れたら、AIにこう頼めます。

> ccに入れた画像を幅800pxに縮めて、別名でccに戻して。

初回設定の「Show cc in Finder」で選択された `cc` フォルダを、Finderのサイドバーの「よく使う項目」にドラッグすると、いつでも開けます。後から追加する場合はホームフォルダの `~/cc` を使います。

初回はFinderの操作許可が必要です。普通にドラッグすると原本が移動することがあります。

<details>
<summary>保存先とiCloud Drive</summary>

「Storage」で `Inbox` と `Pinned` の保存先を選びます。

- 「On This Mac」の保存先は `~/cc/.local` です。
- 「iCloud Drive」ではiPhoneの「ファイル → iCloud Drive → cc」からも開けます。**削除も同期されます。**
- 「Choose Folder…」で任意のフォルダを指定できます。

保存先を変えるとリンクだけが切り替わります。以前のファイルは元の場所に残ります。「AI Folder」から開く指示書やスキルは原本なので、編集内容が直接反映されます。

</details>

<details>
<summary>AIとの接続とターミナル操作</summary>

「Integrations」でCodex、Claude Code、Antigravity、Grok Buildを個別に接続できます。「Update」で更新、「Connected → Disconnect…」で解除します。解除後も共通CLIは残ります。

```sh
cc-box path
cc-box add "/path/to/example.png"
cc-box list
cc-box get "example.png" --output "/new/path/example.png"
cc-box add --text "ありがとうございます。" --title Reply --to Pinned
cc-box get "Pinned/Reply.txt" --text
```

同名のファイルは上書きしません。`replace` と `remove` は元の項目をゴミ箱に移します。[コマンドの使い方](skills/cc-box/SKILL.md)

</details>

<details>
<summary>設定と更新</summary>

メニューバーの「cc:」から歯車を開きます。「Folders」で表示と並び順、「Shortcuts」でキー、「General」でログイン時の起動を変更できます。更新は「Version」で確認します。

</details>

<details>
<summary>開発者向けの手順</summary>

### ソースから実行する

Xcodeを用意し、リポジトリのルートで実行します。

```sh
make check
make run
```

### サイトを開発する

共通のDockerイメージ `dev-environment` を使います。

```sh
docker compose run --rm dev bun install --frozen-lockfile
docker compose run --rm dev bun run check
docker compose run --rm dev bun run test
docker compose run --rm --service-ports dev bun run dev
```

[プレビュー](http://localhost:8795)は Control + C で終了します。[公開手順](AGENTS.md#site)

</details>

[MIT](LICENSE) · [第三者ライセンス](THIRD_PARTY_NOTICES.md) · サイトの参考 [CodexIsland](https://github.com/ericjypark/codex-island)
