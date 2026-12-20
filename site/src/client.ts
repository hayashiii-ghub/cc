import { siteCopy } from "./copy";
import { bindLanguage, language } from "./language";
import { renderInteractivePreview, renderPage, type PreviewState } from "./render";
import "./styles/global.css";
import "./styles/cc.css";
import "./styles/preview.css";

let copyRevision = 0;
let preview: PreviewState = { light: false, received: true };

bindLanguage((next) => {
  copyRevision++;
  return renderPage(next, preview);
});

function updatePreview(next: PreviewState) {
  const active = document.activeElement;
  preview = next;
  const element = document.querySelector<HTMLElement>('[data-preview-variant="interactive"]');
  if (!element) return;
  const action =
    active instanceof HTMLButtonElement && element.contains(active)
      ? active.dataset.action
      : undefined;
  element.outerHTML = renderInteractivePreview(language, preview);
  if (action)
    document
      .querySelector<HTMLButtonElement>(`button[data-action="${CSS.escape(action)}"]`)
      ?.focus({ preventScroll: true });
}

const systemLight = window.matchMedia("(prefers-color-scheme: light)");
function syncPreviewTheme() {
  const light = systemLight.matches;
  if (light !== preview.light) updatePreview({ ...preview, light });
}
syncPreviewTheme();
systemLight.addEventListener("change", syncPreviewTheme);

async function copySetupRequest() {
  const revision = ++copyRevision;
  const copy = siteCopy[language];
  let message: string;
  try {
    await navigator.clipboard.writeText(copy.agentSetupPrompt);
    message = copy.setupPromptCopied;
  } catch {
    message = copy.setupPromptCopyFailed;
  }
  if (revision === copyRevision) {
    const status = document.querySelector<HTMLElement>("[data-copy-status]");
    if (status) status.textContent = message;
  }
}

document.addEventListener("click", (event) => {
  const target = event.target;
  const button =
    target instanceof Element ? target.closest<HTMLButtonElement>("button[data-action]") : null;
  if (!button) return;
  switch (button.dataset.action) {
    case "preview-theme":
      updatePreview({ ...preview, light: !preview.light });
      break;
    case "preview-give":
    case "preview-receive":
      updatePreview({ ...preview, received: button.dataset.action === "preview-receive" });
      break;
    case "copy-setup":
      void copySetupRequest();
      break;
  }
});
