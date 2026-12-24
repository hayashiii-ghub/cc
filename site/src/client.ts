import { bindLanguage, language } from "./language";
import {
  defaultPreviewState,
  renderInteractivePreview,
  renderPage,
  steps,
  type PreviewState,
} from "./render";
import "./styles/global.css";
import "./styles/cc.css";
import "./styles/preview.css";
import "./styles/tour.css";

let preview = defaultPreviewState;
const scrollStory = window.matchMedia(
  "(prefers-reduced-motion: no-preference) and (min-height: 610px)",
);
let manual = false;
let position = 0;
let cover: HTMLElement;
let section: HTMLElement;
let stage: HTMLElement;
let film: HTMLElement;
let frames: HTMLElement[];
let sky: HTMLElement;
let plane: HTMLElement;
let route: SVGPathElement;
let routeLength: number;

const clamp = (n: number) => Math.max(0, Math.min(n, 1));
const mix = (a: number, b: number, t: number) => a + (b - a) * t;

function travel() {
  return section.offsetHeight - stage.offsetHeight;
}
function start() {
  return (
    section.getBoundingClientRect().top + window.scrollY - parseFloat(getComputedStyle(stage).top)
  );
}

// The plane lives in the sky, so it can cross the seam without switching images.
function flyToMac(after: number, distance: number) {
  const height = stage.offsetHeight;
  const takeoff = (-0.42 * distance) / steps.length;
  if (after < takeoff) {
    plane.hidden = true;
    return;
  }
  const box = sky.getBoundingClientRect();
  const edge = height * 0.27;
  const leftMac = box.top + box.height * 0.45;
  const crossing = after + leftMac - window.innerHeight + height * 0.18;
  const flight = clamp((after - crossing) / (height * 0.48));
  let x: number, y: number, angle: number, scale: number;
  if (after < edge) {
    const origin = section.querySelector(".myReply .avatar")!.getBoundingClientRect();
    const t = clamp((after - takeoff) / (edge - takeoff));
    x = mix(origin.left + origin.width / 2 - box.left, box.width * 0.065, 1 - (1 - t) ** 2);
    y = mix(origin.top + origin.height / 2, section.getBoundingClientRect().bottom, t) - box.top;
    angle = mix(186, 107, t);
    scale = Math.min(1, t * 4) * 0.64;
  } else if (after < crossing) {
    const t = clamp((after - edge) / (crossing - edge));
    x = box.width * (0.065 + 0.145 * t ** 4);
    y = mix(section.getBoundingClientRect().bottom - box.top, box.height * 0.45, t);
    angle = mix(107, -17, t ** 3);
    scale = 0.64 + 0.36 * t;
  } else {
    const point = route.getPointAtLength(flight * routeLength);
    const view = route.ownerSVGElement!.viewBox.baseVal;
    x = (box.width * point.x) / view.width;
    y = (box.height * point.y) / view.height;
    angle = mix(-17, 66, flight);
    scale = 1;
  }
  plane.hidden = false;
  plane.style.transform = `translate(${x}px,${y}px) translate(-50%,-50%) rotate(${angle}deg) scale(${scale})`;
}

function updateStory() {
  document.querySelector(".masthead")?.classList.toggle("compact", window.scrollY > 56);
  if (!scrollStory.matches || manual) return;
  const top = start();
  const offset = window.scrollY - top;
  const distance = travel();
  if (distance <= 0) return;
  position = clamp(offset / distance);
  const progress = position * steps.length;
  const index = Math.min(steps.length - 1, Math.floor(progress));
  if (film.dataset.scene !== steps[index]) {
    film.dataset.scene = steps[index];
    frames.forEach((frame, i) => {
      frame.hidden = i !== index;
    });
  }
  film.style.setProperty("--phase", String(progress - index));
  const entry = clamp((window.scrollY / top - 0.14) / 0.84);
  cover.classList.toggle("passed", entry >= 0.2);
  section.classList.toggle("entering", entry < 0.75);
  cover.style.setProperty("--entry", String(entry));
  section.style.setProperty("--entry", String(entry));
  if (entry < 1) {
    const folderCenter =
      cover.offsetHeight * (cover.clientWidth < cover.offsetHeight ? 0.62 : 0.72);
    const windowCenter =
      film.parentElement!.getBoundingClientRect().top + window.scrollY + film.offsetHeight / 2;
    const shift = folderCenter - windowCenter;
    film.style.transform = `translateY(${shift * (1 - entry)}px) scale(${0.43 + 0.57 * entry}) rotate(${-6 * (1 - entry)}deg)`;
  } else film.style.removeProperty("transform");
  flyToMac(offset - distance, distance);
}

function setMode(handsOn: boolean) {
  manual = handsOn;
  section.classList.toggle("scrollStory", scrollStory.matches && !manual);
  film.hidden = manual;
  document.getElementById("handsOn")!.hidden = !manual;
  section.querySelector(".switchMode")!.setAttribute("aria-expanded", String(manual));
  if (!scrollStory.matches || manual) {
    cover.classList.remove("passed");
    section.classList.remove("entering");
    cover.style.removeProperty("--entry");
    section.style.removeProperty("--entry");
    film.style.removeProperty("transform");
    delete film.dataset.scene;
    frames.forEach((frame) => {
      frame.hidden = false;
    });
    plane.hidden = false;
    plane.style.removeProperty("transform");
  }
  updateStory();
}

function goToScene(index: number) {
  if (scrollStory.matches) {
    const point = (index + (steps[index] === "draft" ? 0.9 : 0.33)) / steps.length;
    window.scrollTo({ top: start() + travel() * point });
  } else frames[index]?.scrollIntoView({ block: "center" });
}

function mountStory() {
  cover = document.getElementById("top")!;
  section = document.getElementById("about")!;
  stage = section.querySelector(".storyStage")!;
  film = section.querySelector(".film")!;
  frames = Array.from(film.querySelectorAll(".frame"));
  sky = document.querySelector(".sky")!;
  plane = sky.querySelector(".airmail")!;
  route = sky.querySelector("path")!;
  routeLength = route.getTotalLength();
  setMode(manual);
}
bindLanguage((next) => renderPage(next, preview), mountStory);
window.addEventListener("scroll", updateStory, { passive: true });
window.addEventListener("resize", updateStory);
window.addEventListener("pageshow", updateStory);
scrollStory.addEventListener("change", () => setMode(manual));
void document.fonts.ready.then(updateStory);

function updatePreview(next: PreviewState) {
  const active = document.activeElement;
  const element = document.querySelector<HTMLElement>('[data-preview-variant="interactive"]');
  if (!element) return;
  const action =
    active instanceof HTMLButtonElement && element.contains(active)
      ? active.dataset.action
      : undefined;
  preview = next;
  element.outerHTML = renderInteractivePreview(language, preview);
  if (action)
    document
      .querySelector<HTMLButtonElement>(
        `button[data-action="${action === "open" ? "shortcut" : CSS.escape(action)}"]`,
      )
      ?.focus({ preventScroll: true });
}

const systemLight = window.matchMedia("(prefers-color-scheme: light)");
function syncPreviewTheme() {
  if (systemLight.matches !== preview.light)
    updatePreview({ ...preview, light: systemLight.matches });
}
syncPreviewTheme();
systemLight.addEventListener("change", syncPreviewTheme);

function shortcutTarget(event: Event): event is Event & { target: HTMLButtonElement } {
  return event.target instanceof HTMLButtonElement && event.target.dataset.action === "shortcut";
}

const holdDuration = 350;
let press: { button: HTMLButtonElement; start: number } | undefined;
function beginPress(button: HTMLButtonElement) {
  press = { button, start: performance.now() };
  button.style.setProperty("--hold-duration", `${holdDuration}ms`);
  button.dataset.pressing = "";
}
function cancelPress() {
  if (!press) return;
  delete press.button.dataset.pressing;
  press = undefined;
}
function finishPress() {
  const held = press && performance.now() - press.start >= holdDuration;
  cancelPress();
  if (held) {
    updatePreview({
      light: preview.light,
      scene: preview.scene === "pinned" ? "pinned" : "give",
      copied: true,
    });
  } else {
    updatePreview({ ...preview, closed: !preview.closed, copied: false });
  }
}

document.addEventListener("pointerdown", (event) => {
  if (shortcutTarget(event) && event.button === 0) beginPress(event.target);
});
document.addEventListener("pointerup", (event) => {
  if (!shortcutTarget(event)) cancelPress();
});
document.addEventListener("pointercancel", cancelPress);
window.addEventListener("blur", cancelPress);
document.addEventListener("focusout", (event) => {
  if (shortcutTarget(event)) cancelPress();
});
document.addEventListener("keydown", (event) => {
  if (!shortcutTarget(event) || !["Enter", " "].includes(event.key)) return;
  event.preventDefault();
  if (!event.repeat) beginPress(event.target);
});
document.addEventListener("keyup", (event) => {
  if (!shortcutTarget(event) || !["Enter", " "].includes(event.key)) return;
  event.preventDefault();
  if (press) finishPress();
});
document.addEventListener("click", (event) => {
  const handoff =
    event.target instanceof Element
      ? event.target.closest<HTMLAnchorElement>("a[data-handoff]")?.dataset.handoff
      : undefined;
  if (
    (handoff === "give" || handoff === "receive") &&
    !event.metaKey &&
    !event.ctrlKey &&
    !event.shiftKey &&
    !event.altKey
  ) {
    setMode(false);
    if (handoff === "receive") {
      event.preventDefault();
      goToScene(steps.indexOf("draft"));
    }
  }
  const button =
    event.target instanceof Element ? event.target.closest<HTMLButtonElement>("button") : null;
  const menu = document.querySelector<HTMLDialogElement>("#menu");
  if (
    menu?.open &&
    event.target instanceof Element &&
    (event.target === menu || event.target.closest("a"))
  )
    menu.close();
  if (button?.dataset.folder) {
    document
      .querySelectorAll("[data-folder]")
      .forEach((b) => b.setAttribute("aria-pressed", String(b === button)));
    document.querySelectorAll<HTMLElement>(".aliases").forEach((item, i) => {
      item.hidden = i !== Number(button.dataset.folder);
    });
  }
  if (
    event.target instanceof Element &&
    event.target.closest('a[href="#about"]:not([data-handoff])')
  ) {
    setMode(false);
  }
  switch (button?.dataset.action) {
    case "menu":
      menu?.showModal();
      break;
    case "close-menu":
      menu?.close();
      break;
    case "advance": {
      const frame = button?.closest<HTMLElement>(".frame");
      if (frame) goToScene(frames.indexOf(frame) + 1);
      break;
    }
    case "switch": {
      const resume = position;
      if (!manual) updatePreview({ light: preview.light, scene: "give" });
      setMode(!manual);
      if (scrollStory.matches && !manual) {
        window.scrollTo({ top: start() + resume * travel(), behavior: "instant" });
      } else section.scrollIntoView({ behavior: "instant" });
      break;
    }
    case "preview-theme":
      updatePreview({ ...preview, light: !preview.light });
      break;
    case "preview-give":
      updatePreview({ light: preview.light, scene: "give" });
      break;
    case "preview-receive":
      updatePreview({ light: preview.light, scene: "receive" });
      break;
    case "preview-pinned":
      updatePreview({ light: preview.light, scene: "pinned" });
      break;
    case "shortcut":
      finishPress();
      break;
    case "open":
      updatePreview({ ...preview, closed: false });
      break;
  }
});
