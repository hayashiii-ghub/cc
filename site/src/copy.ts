export type SiteLanguage = "en" | "ja";
export const siteLanguageStorageKey = "cc-language";
export const repositoryUrl = "https://github.com/hayashiii-ghub/cc";

export const siteCopy = {
  en: {
    meta: {
      title: "cc:",
      description:
        "Share files with Codex, Claude Code, Grok Build and Antigravity in Finder. Copy files to the cc folder with Option + C and get the results there.",
      imageAlt: "The cc folder in Finder with two source files and a summary from Codex.",
    },
    skip: "Skip to content",
    primary: "Primary",
    home: "cc: home",
    languageLabel: "Display language",
    heroTitle: "Meet your AI in Finder",
    heroLead: [
      "Select files in Finder. Hold ⌥C to copy them to cc.",
      "Ask your AI to save its work in the same folder.",
    ],
    downloadForMac: "Download for macOS",
    heroMeta: "macOS 26+ · Apple Silicon & Intel",
    setup: "Setup",
    installTitle: "Install cc:",
    installNote:
      "Drag cc.app from the DMG to Applications. Not notarized by Apple. macOS may ask for approval on first launch.",
    downloadDmg: "Download DMG",
    previousGuide: "Moving from the old shelf? ↗",
    agentTitle: "Connect your AI",
    agentNote:
      "In AI Tools, choose Set Up for Codex, Claude Code, Grok Build and Antigravity. Start a new session, then tap ⌥C to open the cc folder.",
    agentSetupPrompt: `${repositoryUrl}\nFollow AGENTS.md to set up cc-box for the installed cc: app. Keep my existing files and edited skills. Check the installation when done.`,
    copySetupPrompt: "Copy setup request for AI",
    setupPromptCopied: "Copied",
    setupPromptCopyFailed: "Couldn’t copy. See the user guide.",
    guideLabel: "User guide ↗",
    preview: {
      contents: "Sample file exchange with Codex",
      light: "Light preview",
      dark: "Dark preview",
      give: "Share files",
      receive: "Get summary",
      request: "“Summarize the two files in cc.”",
      reply: "“I saved Summary.md in cc.”",
      documents: "Documents",
      folder: "Folder",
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
        "Finderでファイルを選び、Option + Cを長押ししてccフォルダにコピー。Codex、Claude Code、Grok Build、Antigravityの成果物も同じ場所で受け取れます。",
      imageAlt: "Finderで開いたccフォルダ。資料2点とCodexが作った要約が並んでいます。",
    },
    skip: "本文へ移動",
    primary: "メインナビゲーション",
    home: "cc: ホーム",
    languageLabel: "表示言語",
    heroTitle: "AIと、Finderで。",
    heroLead: ["ファイルを選んで⌥Cを長押し。", "AIが作った資料も、同じフォルダで受け取れます。"],
    downloadForMac: "macOS用をダウンロード",
    heroMeta: "macOS 26+ · Apple Silicon・Intel",
    setup: "セットアップ",
    installTitle: "cc: を入れる",
    installNote:
      "DMGを開き、cc.appを「アプリケーション」に移します。Apple未公証のため、初回起動時に確認が出る場合があります。",
    downloadDmg: "DMGをダウンロード",
    previousGuide: "以前の棚を使っていた方へ ↗",
    agentTitle: "AIとつなぐ",
    agentNote:
      "「AI Tools」で「Set Up」を押すと、Codex、Claude Code、Grok Build、Antigravityと連携できます。AIで新しいセッションを開き、⌥Cでccフォルダを開きます。",
    agentSetupPrompt: `${repositoryUrl}\nAGENTS.mdに沿って、インストール済みのcc: のAI連携（cc-box）を設定して。既存のファイルと編集済みのスキルは残し、最後に設定の状態を確認して。`,
    copySetupPrompt: "AIへの設定依頼文をコピー",
    setupPromptCopied: "コピーしました",
    setupPromptCopyFailed: "コピーできませんでした。「使い方」をご確認ください。",
    guideLabel: "使い方 ↗",
    preview: {
      contents: "Codexとのファイルの受け渡し例",
      light: "ライト表示",
      dark: "ダーク表示",
      give: "AIに渡す",
      receive: "要約を受け取る",
      request: "「ccの資料2つを要約して」",
      reply: "「ccに要約.mdを保存しました」",
      documents: "書類",
      folder: "フォルダ",
      you: "あなた",
      sampleItems: [
        { title: "企画書.pdf", kind: "PDF" },
        { title: "打ち合わせメモ.txt", kind: "TXT" },
        { title: "要約.md", kind: "MD" },
      ],
    },
  },
} as const;
