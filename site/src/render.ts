import { repositoryUrl, siteCopy, type SiteLanguage } from "./copy";

export type PreviewState = {
  light: boolean;
  received: boolean;
};

const defaultPreviewState: PreviewState = { light: false, received: true };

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

export function renderFinder(language: SiteLanguage, state: PreviewState = defaultPreviewState) {
  const copy = siteCopy[language].preview;
  const files = state.received ? copy.sampleItems : copy.sampleItems.slice(0, 2);
  const rows = files.map(
    ({ title, kind }) => `<li class="finderRow${kind === "MD" ? " result" : ""}">
      <span class="fileIcon ${kind.toLowerCase()}" aria-hidden="true"></span>
      <span>${escapeHtml(title)}</span>
    </li>`,
  );
  return `<div class="stage${state.light ? " light" : ""}">
    <div class="finder" role="group" aria-label="${escapeHtml(copy.contents)}">
      <div class="finderBar" aria-hidden="true">
        <span class="lights"></span>
        <img class="folderIcon" src="/cc/cc-inbox.svg" alt="" width="32" height="32">Inbox
        <svg viewBox="0 0 24 24"><rect x="2" y="4" width="20" height="16" rx="3"/><path d="M9 4v16m6-16v16"/></svg>
        <svg viewBox="0 0 24 24"><circle cx="10" cy="10" r="7"/><path d="m15 15 6 6"/></svg>
      </div>
      <div class="finderColumns">
        <div class="finderFolders" aria-hidden="true">
          <div class="finderRow current"><img src="/cc/cc-inbox.svg" alt="">Inbox</div>
          <div class="finderRow"><span class="folderBadge"><svg viewBox="0 0 16 16"><path d="M4 2h8l-1.5 6 2.5 2v1H8.6L8 16l-.6-5H3v-1l2.5-2Z"/></svg></span>Pinned</div>
          <div class="finderRow"><span class="folderBadge"><svg viewBox="0 0 16 16"><path d="M2 12V8q0-4 5-5v2Q4 6 4 8h3v4Zm7 0V8q0-4 5-5v2q-3 1-3 3h3v4Z"/></svg></span>Snippets</div>
        </div>
        <ul class="finderList" role="list">${rows.join("")}</ul>
      </div>
      <div class="finderPath"><img src="/cc/cc-favicon.svg" alt="" width="18" height="18">cc <span aria-hidden="true">›</span> <img src="/cc/cc-inbox.svg" alt="" width="18" height="18">Inbox</div>
    </div>
  </div>`;
}

export function renderInteractivePreview(language: SiteLanguage, state: PreviewState): string {
  const copy = siteCopy[language].preview;
  const theme = escapeHtml(state.light ? copy.dark : copy.light);
  return `<div class="demo" data-preview-variant="interactive">
    ${renderFinder(language, state)}
    <div class="previewControls">
      <div class="segmented" role="group" aria-label="${escapeHtml(copy.contents)}">
        <button type="button" aria-pressed="${!state.received}" data-action="preview-give">${escapeHtml(copy.give)}</button>
        <button type="button" aria-pressed="${state.received}" data-action="preview-receive">${escapeHtml(copy.receive)}</button>
      </div>
      <button class="tool" type="button" aria-label="${theme}" title="${theme}" aria-pressed="${state.light}" data-action="preview-theme"><svg viewBox="0 0 24 24" aria-hidden="true">
  <g class="sun"><circle cx="12" cy="12" r="4"/><path d="M12 2v2m0 16v2M2 12h2m16 0h2M5 5l1.4 1.4m11.2 11.2L19 19M5 19l1.4-1.4M17.6 6.4 19 5"/></g>
  <path class="moon" d="M20.7 13.6A9 9 0 0 1 10.4 3.3a9 9 0 1 0 10.3 10.3Z"/>
</svg></button>
    </div>
    <p class="demoNote" role="status"><span>${escapeHtml(state.received ? "Codex" : copy.you)}</span> ${escapeHtml(state.received ? copy.reply : copy.request)}</p>
  </div>`;
}

function renderSetup(language: SiteLanguage): string {
  const copy = siteCopy[language];
  return `<section id="install" class="setup" aria-label="${escapeHtml(copy.setup)}">
    <ol>
      <li>
        <h2>${escapeHtml(copy.installTitle)}</h2>
        <p>${escapeHtml(copy.installNote)}</p>
      </li>
      <li>
        <h2>${escapeHtml(copy.agentTitle)}</h2>
        <p>${escapeHtml(copy.agentNote)}</p>
      </li>
    </ol>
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
    `<nav class="navPill" aria-label="${escapeHtml(copy.primary)}">`,
    `<a class="brand" href="#"><img src="/cc/cc-mark.svg" alt="${escapeHtml(copy.home)}" width="45" height="44" decoding="async"></a>`,
    `<a href="${escapeHtml(repositoryUrl)}">GitHub</a>`,
    `<div class="languageSwitch" role="group" aria-label="${escapeHtml(copy.languageLabel)}">`,
    `<button class="languageButton" type="button" lang="ja" aria-label="日本語" aria-pressed="${language === "ja" ? "true" : "false"}" data-action="language" data-language="ja">JA</button>`,
    `<button class="languageButton" type="button" lang="en" aria-label="English" aria-pressed="${language === "en" ? "true" : "false"}" data-action="language" data-language="en">EN</button>`,
    "</div></nav>",
    '<main id="content"><section class="hero" id="top" aria-labelledby="cc-title">',
    `<div class="heroIntro"><h1 id="cc-title">${escapeHtml(copy.heroTitle)}</h1>
       <p class="lead">${copy.heroLead.map(escapeHtml).join("<br>")}</p></div>`,
    renderInteractivePreview(language, state),
    `<div class="heroDownload">
      <a class="button" href="${downloadUrl}">
        <svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.55" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M10 2v10m-4-4 4 4 4-4M3 13v2.5A1.5 1.5 0 0 0 4.5 17h11a1.5 1.5 0 0 0 1.5-1.5V13"/></svg>
        ${escapeHtml(copy.downloadForMac)}
      </a>
      <p class="heroMeta">${escapeHtml(copy.heroMeta)}</p>
    </div>`,
    "</section>",
    renderSetup(language),
    "</main>",
    `<footer class="footer">
      <a class="brand" href="#"><img src="/cc/cc-mark.svg" alt="${escapeHtml(copy.home)}" width="24" height="24"></a>
      <a href="${repositoryUrl}">GitHub</a>
      <a href="${repositoryUrl}#finderで受け渡す">${escapeHtml(copy.guideLabel)}</a>
    </footer>`,
    "</div>",
  ].join("");
}
