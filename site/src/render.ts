import { repositoryUrl, siteCopy, type SiteLanguage } from "./copy";

export type PreviewState = {
  light: boolean;
  scene: "give" | "receive" | "pinned";
  closed?: boolean;
  copied?: boolean;
};

export const defaultPreviewState: PreviewState = { light: true, scene: "receive" };

const releasesUrl = `${repositoryUrl}/releases`;
const downloadUrl = `${releasesUrl}/latest/download/cc-macos.dmg`;
const htmlEntities: Record<string, string> = {
  "&": "&amp;",
  "<": "&lt;",
  ">": "&gt;",
  '"': "&quot;",
  "'": "&#x27;",
};

// Text and quoted HTML attributes share the same escaping boundary.
export function escapeHtml(value: string): string {
  return value.replace(/[&<>"']/g, (character) => htmlEntities[character]!);
}

const icons = {
  back: "M15 5l-7 7 7 7",
  forward: "M9 5l7 7-7 7",
  columns: "M4 4h16q2 0 2 2v12q0 2-2 2H4q-2 0-2-2V6q0-2 2-2ZM9 4v16m6-16v16",
  grid: "M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z",
  list: "M3 5h1m4 0h13M3 12h1m4 0h13M3 19h1m4 0h13",
  share: "M8 9H6q-2 0-2 2v9q0 2 2 2h12q2 0 2-2v-9q0-2-2-2h-2M12 14V2M8 6l4-4 4 4",
  tag: "M3 12V5q0-2 2-2h7l9 9q1 1 0 2l-7 7q-1 1-2 0zM8 8h.1",
  more: "M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M8 12h.2m3.7 0h.2m3.7 0h.2",
  search: "M18 10a8 8 0 1 1-16 0 8 8 0 1 1 16 0M16 16l6 6",
  check: "M5 12l4 4L19 6",
  paste: "M9 5H6q-2 0-2 2v13h16V7q0-2-2-2h-3M9 3h6v5H9zM8 13h8m-8 3h5",
  give: "M4 5h5l2 2h9q2 0 2 2v9q0 2-2 2H4q-2 0-2-2V7q0-2 2-2Z",
  receive: "M11 3Q12 11 20 12Q12 13 11 21Q10 13 2 12Q10 11 11 3ZM19 2v5m-2.5-2.5h5",
  pinned: "M14 3l7 7-2 2-1-1-5 5v4l-9-9h4l5-5-1-1zM9 15l-6 6",
  sun: "M16 12a4 4 0 1 1-8 0 4 4 0 1 1 8 0M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.4 1.4m11.2 11.2L19 19M5 19l1.4-1.4M17.6 6.4 19 5",
  moon: "M20.7 13.6A9 9 0 0 1 10.4 3.3a9 9 0 1 0 10.3 10.3Z",
  tray: "M2 12l4-6q.4-1 1.5-1h9q1.1 0 1.5 1l4 6v6q0 1-1 1H3q-1 0-1-1zM2 12h7c0 4 6 4 6 0h7",
  pointer: "M3 2l18 11-8 1.5L8 22Z",
  send: "M12 19V5m-6 6 6-6 6 6",
  download: "M12 3v12m-5-5 5 5 5-5M4 15v5h16v-5",
  down: "M12 3v18M5 14l7 7 7-7",
  external: "M5 19 19 5M6 5h13v13",
};
function icon(name: keyof typeof icons) {
  return `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${icons[name]}"/></svg>`;
}

function previewPaper(language: SiteLanguage, scene: PreviewState["scene"]) {
  const copy = siteCopy[language].preview;
  const snippet = scene === "pinned";
  const summary = scene === "receive";
  const current = (snippet ? copy.snippets[0] : copy.sampleItems[summary ? 1 : 0]).title;
  const content = snippet
    ? `<strong>${escapeHtml(copy.checklist)}</strong>${copy.topics.map((topic) => `<span>• ${escapeHtml(topic)}</span>`).join("")}`
    : summary
      ? `<p>${escapeHtml(siteCopy[language].story.message)}</p>`
      : `<strong>${escapeHtml(current)}</strong><i></i><i></i>`;
  return `<div class="filePreview"><div class="paper">${content}<i></i><i></i></div>
    <b>${escapeHtml(current)}</b></div>`;
}

export function renderFinder(language: SiteLanguage, state: PreviewState = defaultPreviewState) {
  const copy = siteCopy[language].preview;
  const pinned = state.scene === "pinned";
  const giving = state.scene === "give";
  const folder = pinned ? "Pinned" : giving && !state.copied ? copy.source : "Inbox";
  const folders = giving ? [copy.source, "Inbox", "Pinned"] : ["Inbox", "Pinned", "AI"];
  const folderRows = folders.map((label) => {
    const badge =
      label === "Inbox"
        ? '<img class="folderIcon" src="/cc/cc-inbox.svg" alt="">'
        : `<span class="folderBadge">${icon(label === copy.source ? "download" : label === "Pinned" ? "pinned" : "receive")}</span>`;
    return `<div class="finderRow${label === folder ? " current" : ""}">${badge}${escapeHtml(label)}${icon("forward")}</div>`;
  });
  const files = pinned ? copy.snippets : giving ? copy.sampleItems.slice(0, 1) : copy.sampleItems;
  const rows = files.map(({ title, kind }, i) => {
    const selected = i === files.length - 1;
    return `<li class="finderRow${selected ? " current" : ""}">
      <span class="fileIcon ${kind.toLowerCase()}" aria-hidden="true">${kind === "TXT" ? "" : "PDF"}</span>
      <span>${escapeHtml(title)}</span>
    </li>`;
  });
  return `<div class="stage${state.light ? " light" : ""}" data-scene="${state.scene}">
    <div class="finder" role="group" aria-label="${escapeHtml(copy.contents)}">
      <div class="finderBar" aria-hidden="true">
        <span class="lights"></span>${icon("back")}${icon("forward")}<b>${escapeHtml(folder)}</b>
        <span class="viewIcon">${icon("columns")}</span>${icon("grid")}${icon("list")}
        ${icon("share")}${icon("tag")}${icon("more")}${icon("search")}
      </div>
      <div class="finderColumns">
        <div class="finderFolders" aria-hidden="true">${folderRows.join("")}</div>
        <ul class="finderList" role="list">${rows.join("")}</ul>
        ${previewPaper(language, state.scene)}
      </div>
    </div>
  </div>`;
}

export function renderInteractivePreview(language: SiteLanguage, state: PreviewState): string {
  const copy = siteCopy[language].preview;
  const theme = escapeHtml(state.light ? copy.dark : copy.light);
  const note = state.closed
    ? copy.openTip
    : state.copied
      ? state.scene === "pinned"
        ? copy.copied
        : copy.added
      : { give: copy.request, receive: copy.reply, pinned: copy.reuse }[state.scene];
  const modes = (["give", "receive", "pinned"] as const).map(
    (mode) =>
      `<button type="button" aria-pressed="${!state.closed && state.scene === mode}" data-action="preview-${mode}">${icon(mode)}${escapeHtml(copy[mode])}</button>`,
  );
  return `<div class="demo" data-preview-variant="interactive"${state.copied && !state.closed ? " data-copied" : ""}>
    <div class="showcase${state.light ? "" : " night"}">
      ${state.closed ? `<button type="button" class="reopen" data-action="open" aria-label="${escapeHtml(copy.closed)}"><img src="/cc/cc-favicon.svg" alt="">cc</button>` : renderFinder(language, state)}
      <div class="previewControls">
        <div class="segmented" role="group" aria-label="${escapeHtml(copy.contents)}">${modes.join("")}</div>
        <button class="tool" type="button" aria-label="${theme}" title="${theme}" aria-pressed="${state.light}" data-action="preview-theme">${icon(state.light ? "moon" : "sun")}</button>
      </div>
    </div>
    <div class="shortcutLine">
      <button type="button" data-action="shortcut" aria-label="${escapeHtml(copy.shortcut)}" title="${escapeHtml(copy.shortcut)}">⌥C</button>
      <p class="demoNote" role="status">${escapeHtml(note)}</p>
    </div>
  </div>`;
}

export function renderTitle(language: SiteLanguage) {
  const { heroTitle, emphasis } = siteCopy[language];
  if (!heroTitle.endsWith(emphasis)) return escapeHtml(heroTitle);
  return escapeHtml(heroTitle.slice(0, -emphasis.length)) + `<em>${escapeHtml(emphasis)}</em>`;
}

function renderDownload(language: SiteLanguage) {
  const copy = siteCopy[language];
  return `<div class="heroDownload">
    <a class="button" href="${downloadUrl}">
      ${icon("download")}
      ${escapeHtml(copy.downloadForMac)}
    </a>
    <p class="heroMeta">${escapeHtml(copy.heroMeta)}</p>
  </div>`;
}

export const steps = ["slack", "downloads", "inbox", "pinned", "draft", "paste", "sent"] as const;
type Step = (typeof steps)[number];

function renderSlack(language: SiteLanguage, step: Step) {
  const { story, preview } = siteCopy[language];
  const sent = step === "sent";
  const compose = step === "paste";
  return `<div class="thread">
  <div class="threadBar"><span class="lights"></span>Slack <span># ${escapeHtml(story.channel)}</span></div>
  <div class="messages">
    <div class="chatLine"><b class="avatar">M</b><div><strong>${escapeHtml(story.colleague)}</strong><p>${escapeHtml(story.question)}</p>
    <div class="attachment"><b>PDF</b>${escapeHtml(preview.sampleItems[0].title)}
    ${step === "slack" ? `<button type="button" data-action="advance" aria-label="${escapeHtml(story.save)}">${icon("download")}</button>` : icon("check")}</div>
    </div></div>
    ${
      sent
        ? `<div class="chatLine myReply"><b class="avatar">Y</b><div><strong>${escapeHtml(story.you)}</strong><p>${escapeHtml(story.message)}</p></div></div>`
        : `<div class="threadInput">${compose ? `<span>${escapeHtml(story.message)}</span><button type="button" data-action="advance" aria-label="${escapeHtml(story.send)}">${icon("send")}</button>` : escapeHtml(story.compose)}</div>`
    }
  </div>
 </div>`;
}

function renderFrame(language: SiteLanguage, step: Step, index: number) {
  const { story } = siteCopy[language];
  const slack = step === "slack" || step === "paste" || step === "sent";
  const prompt = step === "pinned" || step === "draft";
  let cue = "";
  if (step === "slack") cue = `${icon("download")}${escapeHtml(story.save)}`;
  if (step === "downloads") cue = `<kbd>⌥</kbd><kbd>C</kbd>${escapeHtml(story.hold)}`;
  if (step === "inbox") cue = `${icon("check")}${escapeHtml(story.kept)}`;
  if (step === "draft") cue = `${icon("paste")}Copy Text`;
  if (step === "paste") cue = `<kbd>⌘</kbd><kbd>V</kbd>${escapeHtml(story.check)}`;
  const finder: PreviewState = {
    light: true,
    scene: step === "pinned" ? "pinned" : step === "draft" ? "receive" : "give",
    copied: step === "inbox",
  };
  return `<div class="frame" data-step="${step}" role="group" aria-label="${escapeHtml(story.steps[index]!)}">
  ${prompt ? `<div class="utterance">${step === "pinned" ? icon("give") : icon("receive")}<span>${escapeHtml(step === "pinned" ? story.prompt : story.done)}</span></div>` : ""}
  ${step === "slack" ? renderFinder(language, { light: true, scene: "give" }) : ""}${slack ? renderSlack(language, step) : renderFinder(language, finder)}
  ${prompt || step === "inbox" ? '<img class="delivery" src="/cc/plane.webp" width="540" height="360" alt="">' : ""}
  ${cue ? `<div class="cue">${cue}</div>` : ""}
 </div>`;
}

function renderStory(language: SiteLanguage, state: PreviewState) {
  const { story } = siteCopy[language];
  return `<section class="roundtrip" id="about" aria-label="${escapeHtml(story.name)}">
    <div class="storyStage">
      <h2>${story.title.map((text) => `<span>${escapeHtml(text)}</span>`).join(" ")}</h2>
      <div class="theater">
        <div class="film">${steps.map((step, index) => renderFrame(language, step, index)).join("")}</div>
        <div id="handsOn" hidden>${renderInteractivePreview(language, state)}</div>
        <div class="storyActions">
          <div class="scrollHint">${icon("down")}${escapeHtml(story.scroll)}</div>
          <button class="switchMode" type="button" data-action="switch" aria-controls="handsOn" aria-expanded="false"><span>${escapeHtml(story.tryIt)}</span><span>${escapeHtml(story.watch)}</span>${icon("forward")}</button>
        </div>
      </div>
    </div>
   </section>`;
}

function renderFeatures(language: SiteLanguage) {
  const { cloud, library } = siteCopy[language];
  const aliases = [
    ["Instructions", "Global", ["AGENTS.md", "CLAUDE.md", "GEMINI.md"]],
    ["Memories", "Codex", ["Summary", "Details"]],
    ["Skills", "Skills", ["Codex", "Claude Code", "Grok Build", "Antigravity"]],
  ] as const;
  const heading = (lines: readonly string[]) =>
    `<h2>${lines.map((t) => `<span>${escapeHtml(t)}</span>`).join(" ")}</h2>`;
  return `<section id="features" class="cloud">
   ${heading(cloud.title)}
   <p>${escapeHtml(cloud.body)}</p>
   <div class="sky"><img width="1672" height="941" loading="lazy" src="/cc/macs.webp" alt="${escapeHtml(cloud.alt)}">
   <svg viewBox="0 0 1000 560" aria-hidden="true"><path d="M210 252 Q478 14 785 244"/></svg>
   <img class="airmail" width="540" height="360" src="/cc/plane.webp" alt=""></div>
  </section>
  <section class="library" id="ai">
    <div>${heading(library.title)}<p>${escapeHtml(library.body)}</p><p>${escapeHtml(library.note)}</p></div>
    <div class="catalog" role="group" aria-label="${escapeHtml(library.label)}">
      <div class="catalogBar"><span class="lights"></span>${icon("back")}${icon("forward")}AI ${icon("columns")}${icon("search")}</div>
      <div class="shelves">
       <div class="categories">${aliases.map(([name], i) => `<button type="button" data-folder="${i}" aria-pressed="${i === 0}"><span class="folderBadge">${icon("receive")}</span>${name}${icon("forward")}</button>`).join("")}</div>
       ${aliases.map(([, name, files], i) => `<div class="aliases" ${i ? "hidden" : ""}><b>${name}</b>${files.map((file) => `<div><span class="${i === 2 ? "folderBadge" : "fileIcon txt"}"></span>${file}</div>`).join("")}</div>`).join("")}
      </div>
      <span class="paperPin" aria-hidden="true"></span>
    </div>
  </section>`;
}

function renderSetup(language: SiteLanguage): string {
  const copy = siteCopy[language];
  return `<section id="install" class="setup" aria-label="${escapeHtml(copy.setup)}">
    <img class="plane" src="/cc/plane.webp" width="540" height="360" alt="">
    <h2 class="closing">${escapeHtml(copy.closeTitle)}<em>${escapeHtml(copy.closeAccent)}</em></h2>
    ${renderDownload(language)}
    <ol>
      <li>
        <h3>${escapeHtml(copy.installTitle)}</h3>
        <p>${escapeHtml(copy.installNote)}</p><p class="permission">${escapeHtml(copy.permission)}</p>
      </li>
      <li>
        <h3>${escapeHtml(copy.agentTitle)}</h3>
        <p>${escapeHtml(copy.agentNote)}</p>
      </li>
    </ol>
  </section>`;
}

function brand(language: SiteLanguage) {
  return `<a class="brand" href="#top"><img src="/cc/cc-mark.svg" alt="${escapeHtml(siteCopy[language].home)}" width="56" height="55"></a>`;
}

function renderHeader(language: SiteLanguage) {
  const copy = siteCopy[language];
  const links = [
    ["#top", "Top"],
    ["#about", copy.about],
    ["#features", copy.how],
    ["#ai", "AI Folder"],
    ["#install", copy.setup],
  ] as const;
  return `<header class="masthead">
    ${brand(language)}
    <nav class="sections" aria-label="${escapeHtml(copy.primary)}">
      <a href="#about">${escapeHtml(copy.about)}</a>
      <a href="#features">${escapeHtml(copy.how)}</a>
      <a href="${repositoryUrl}">GitHub${icon("external")}</a>
    </nav>
    <div class="languageSwitch" role="group" aria-label="${escapeHtml(copy.languageLabel)}">
      <button type="button" lang="ja" aria-label="日本語" aria-pressed="${language === "ja"}" data-action="language" data-language="ja">JA</button>
      <button type="button" lang="en" aria-label="English" aria-pressed="${language === "en"}" data-action="language" data-language="en">EN</button>
    </div>
    <a class="downloadLink" href="${downloadUrl}" aria-label="${escapeHtml(copy.downloadForMac)}">${icon("download")}Download</a>
    <button class="menuButton" type="button" data-action="menu" aria-label="${escapeHtml(copy.menu)}" aria-controls="menu" aria-haspopup="dialog"><i></i></button>
  </header>
  <dialog id="menu" aria-label="${escapeHtml(copy.menu)}">
    <button class="menuButton" type="button" data-action="close-menu" aria-label="${escapeHtml(copy.closeMenu)}"><i></i>Close</button>
    <nav aria-label="${escapeHtml(copy.primary)}">
      ${links.map(([url, label]) => `<a href="${url}">${escapeHtml(label)}${icon("down")}</a>`).join("")}
      <a href="${repositoryUrl}">GitHub${icon("external")}</a>
    </nav>
  </dialog>`;
}

function renderCover(language: SiteLanguage) {
  const copy = siteCopy[language];
  const lines = (["give", "receive"] as const).map((scene) => {
    const line = escapeHtml(copy.exchange[scene]);
    return `<a class="speech" href="#about" data-handoff="${scene}" aria-label="${line} ${escapeHtml(copy.about)}">${line}${icon("down")}</a>`;
  });
  return `<section class="cover" id="top" aria-labelledby="cc-title">
    <picture>
      <source media="(max-aspect-ratio: 4/5), (max-width: 700px) and (max-aspect-ratio: 6/5)" srcset="/cc/folder-portrait.webp">
      <img src="/cc/folder.webp" fetchpriority="high" width="1586" height="992" alt="${escapeHtml(copy.exchange.alt)}">
    </picture>
    <h1 id="cc-title">${renderTitle(language)}</h1>
    ${lines.join("")}
  </section>`;
}

export function renderPage(
  language: SiteLanguage,
  state: PreviewState = defaultPreviewState,
): string {
  const copy = siteCopy[language];
  return [
    `<div class="page" lang="${escapeHtml(language)}" data-page>`,
    `<a class="skipLink" href="#content">${escapeHtml(copy.skip)}</a>`,
    renderHeader(language),
    '<main id="content">',
    renderCover(language),
    renderStory(language, state),
    renderFeatures(language),

    renderSetup(language),
    "</main>",
    `<footer class="footer">
      ${brand(language)}
      <a href="${repositoryUrl}#finderで受け渡す">${escapeHtml(copy.guideLabel)}${icon("external")}</a>
      <a href="${repositoryUrl}">GitHub${icon("external")}</a>
    </footer>`,
    "</div>",
  ].join("");
}
