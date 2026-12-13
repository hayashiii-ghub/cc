export type SiteLanguage = "en" | "ja";
export const siteLanguageStorageKey = "cc-language";
export const repositoryUrl = "https://github.com/hayashiii-ghub/cc";

export const siteCopy = {
  en: {
    meta: {
      title: "cc:",
      description:
        "Share files and notes with your AI from the Mac menu bar. Ask it to leave the finished work on the same shelf.",
      imageAlt: "cc:, a shared shelf for AI on your Mac. The shelf shows sample items.",
    },
    skip: "Skip to content",
    primary: "Primary",
    home: "cc: home",
    languageLabel: "Display language",
    heroTitle: "A shelf to share with AI",
    heroLead: [
      "Share files and notes from your Mac’s menu bar.",
      "Get your AI’s work back on the same shelf.",
    ],
    downloadForMac: "Download for macOS",
    heroMeta: "macOS 26+ · Apple Silicon & Intel",
    setup: "Setup",
    installTitle: "Install cc:",
    installNote:
      "Open the DMG and drag cc: to Applications. Not notarized by Apple. macOS may ask for approval on first launch.",
    downloadDmg: "Download DMG",
    agentTitle: "Connect your AI",
    agentNote:
      "Choose Set Up in Settings → AI Tools to connect Codex, Claude Code and Antigravity. Or ask your AI to set it up.",
    agentSetupPrompt:
      "https://github.com/hayashiii-ghub/cc\nRead this repository's AGENTS.md and set up agent integration for the installed cc: app.",
    copySetupPrompt: "Copy setup request",
    setupPromptCopied: "Copied",
    setupPromptCopyFailed: "Couldn’t copy. See the user guide.",
    guideLabel: "User guide ↗",
    preview: {
      contents: "Sample handoff with Codex",
      light: "Light preview",
      dark: "Dark preview",
      give: "Share files",
      receive: "Get summary",
      request: "“Leave a summary of these on the shelf.”",
      reply: "“I put the summary on the shelf.”",
      sampleItems: [
        { title: "Summary.md", source: "Codex", kind: "md" },
        { title: "Project brief.pdf", source: "You", kind: "pdf" },
        { title: "Meeting notes", source: "You", kind: "text" },
      ],
    },
  },
  ja: {
    meta: {
      title: "cc:",
      description:
        "Macのメニューバーから、ファイルやメモをまとめてAIに渡せます。AIが作った資料も、同じ棚で受け取れます。",
      imageAlt: "cc:。Mac上でAIと資料や成果物を受け渡す棚。表示はサンプルです。",
    },
    skip: "本文へ移動",
    primary: "メインナビゲーション",
    home: "cc: ホーム",
    languageLabel: "表示言語",
    heroTitle: "AIと、同じ棚を。",
    heroLead: ["資料をまとめて、メニューバーからAIへ。", "成果物は、同じ棚で受け取れます。"],
    downloadForMac: "macOS用をダウンロード",
    heroMeta: "macOS 26+ · Apple Silicon・Intel",
    setup: "セットアップ",
    installTitle: "cc: を入れる",
    installNote:
      "DMGを開き、cc: を「アプリケーション」に移します。Apple未公証のため、初回起動時に確認が出る場合があります。",
    downloadDmg: "DMGをダウンロード",
    agentTitle: "AIとつなぐ",
    agentNote:
      "Settings → AI Tools の「Set Up」で、Codex、Claude Code、Antigravity と連携します。下の依頼文でAIに設定を任せられます。",
    agentSetupPrompt:
      "https://github.com/hayashiii-ghub/cc\nこのリポジトリのAGENTS.mdを読んで、インストール済みのcc:のエージェント連携を設定して。",
    copySetupPrompt: "設定依頼文をコピー",
    setupPromptCopied: "コピーしました",
    setupPromptCopyFailed: "コピーできませんでした。「使い方」をご確認ください。",
    guideLabel: "使い方 ↗",
    preview: {
      contents: "Codexとの受け渡し例",
      light: "ライト表示",
      dark: "ダーク表示",
      give: "AIに渡す",
      receive: "AIから受け取る",
      request: "「要約して、棚に置いて」",
      reply: "「要約を棚に置きました」",
      sampleItems: [
        { title: "要約.md", source: "Codex", kind: "md" },
        { title: "企画書.pdf", source: "あなた", kind: "pdf" },
        { title: "打ち合わせメモ", source: "あなた", kind: "text" },
      ],
    },
  },
} as const;
