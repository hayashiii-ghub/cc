export type SiteLanguage = "en" | "ja";
export const siteLanguageStorageKey = "cc-language";
export const repositoryUrl = "https://github.com/hayashiii-ghub/cc";

export const siteCopy = {
  en: {
    meta: {
      title: "cc:",
      description:
        "Share files with Codex, Claude Code, Grok Build, and Antigravity in Finder. Tap Option + C to open Inbox. Hold it to copy selected files there.",
      imageAlt: "Finder with Inbox selected in cc, showing two files and a summary from Codex.",
    },
    skip: "Skip to content",
    primary: "Primary",
    home: "cc: home",
    languageLabel: "Display language",
    heroTitle: "Meet your AI in Finder",
    heroLead: ["Tap ⌥C to open or close Inbox in Finder.", "Hold ⌥C to copy selected files there."],
    downloadForMac: "Download for macOS",
    heroMeta: "macOS 26+ · Apple Silicon & Intel",
    setup: "Setup",
    installTitle: "Install cc:",
    installNote:
      "Drag cc.app to Applications. Finder always opens ~/cc. Store files on this Mac, in iCloud Drive, or in another folder. Not notarized by Apple. macOS may ask for approval on first launch.",
    agentTitle: "Connect your AI",
    agentNote:
      "In Integrations, click Connect for Codex, Claude Code, Grok Build, or Antigravity. Start a new chat and ask your AI to save the results in cc.",
    guideLabel: "User guide",
    preview: {
      contents: "Sample file exchange with Codex",
      light: "Light preview",
      dark: "Dark preview",
      give: "Share files",
      receive: "Get summary",
      request: "“Summarize the two files in cc.”",
      reply: "“I saved Summary.md in Inbox.”",
      you: "You",
      sampleItems: [
        { title: "Project brief.pdf", kind: "PDF" },
        { title: "Meeting notes.txt", kind: "TXT" },
        { title: "Summary.md", kind: "MD" },
      ],
    },
  },
  ja: {
    meta: {
      title: "cc:",
      description:
        "Option + CでFinderのInboxを開き、長押しで選択したファイルをコピー。Codex、Claude Code、Grok Build、Antigravityの成果物も同じ場所で受け取れます。",
      imageAlt: "FinderでccのInboxを選択した画面。資料2点とCodexが作った要約が並んでいます。",
    },
    skip: "本文へ移動",
    primary: "メインナビゲーション",
    home: "cc: ホーム",
    languageLabel: "表示言語",
    heroTitle: "AIと、Finderで。",
    heroLead: ["⌥CでFinderのInboxを開閉。", "長押しで、選んだファイルをコピー。"],
    downloadForMac: "macOS用をダウンロード",
    heroMeta: "macOS 26+ · Apple Silicon・Intel",
    setup: "セットアップ",
    installTitle: "cc: を入れる",
    installNote:
      "cc.appを「アプリケーション」に移します。Finderの入口はいつも ~/cc です。保存先はこのMac、iCloud Drive、任意のフォルダから選べます。Apple未公証のため、初回起動時に確認が出る場合があります。",
    agentTitle: "AIとつなぐ",
    agentNote:
      "「Integrations」でCodex、Claude Code、Grok Build、Antigravityのうち使いたいAIの「Connect」を押します。新しい会話で「結果をccに入れて」と頼むと、Inboxで受け取れます。",
    guideLabel: "使い方",
    preview: {
      contents: "Codexとのファイルの受け渡し例",
      light: "ライト表示",
      dark: "ダーク表示",
      give: "AIに渡す",
      receive: "要約を受け取る",
      request: "「ccの資料2つを要約して」",
      reply: "「Inboxに要約.mdを保存しました」",
      you: "あなた",
      sampleItems: [
        { title: "企画書.pdf", kind: "PDF" },
        { title: "打ち合わせメモ.txt", kind: "TXT" },
        { title: "要約.md", kind: "MD" },
      ],
    },
  },
} as const;
