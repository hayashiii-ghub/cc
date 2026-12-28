import { bindTour } from "./tour";
import { bindLaunchGuide } from "./launch";
import { bindLanguage } from "./language";
import { agents, renderPage } from "./render";
import "./styles/global.css";
import "./styles/preview.css";
import "./styles/cc.css";
import "./styles/launch.css";

const preview = document.querySelector(".related[data-preview]") !== null;
const steps = [1400, 2000, 1450, 3050, 4150, 3250];
const end = steps.length - 1;
let step = 0;
const still = matchMedia("(prefers-reduced-motion: reduce)");
// The compact Finder uses icon view, so the path must follow the visible thumbnail.
function placeFile() {
  if (still.matches || (step !== 1 && step !== 4)) return;
  const desk = document.querySelector<HTMLElement>(".tour .desk")!;
  const bounds = desk.getBoundingClientRect();
  const sending = step === 1;
  const file = desk.querySelector<HTMLElement>(sending ? ".outgoing" : ".incoming")!;
  function center(selector: string) {
    const target = Array.from(desk.querySelectorAll(selector)).find(
      (el) => el.getClientRects().length,
    )!;
    const box = target.getBoundingClientRect();
    return {
      x: ((box.left + box.width / 2 - bounds.left) * desk.offsetWidth) / bounds.width,
      y: ((box.top + box.height / 2 - bounds.top) * desk.offsetHeight) / bounds.height,
      width: (box.width * desk.offsetWidth) / bounds.width,
    };
  }
  const from = center(sending ? ".desktop .chosen .shot" : ".attachment .shot");
  const to = center(sending ? ".ccItem" : ".inbox .made .shot");
  // Arc away from the text while the file is large, then settle into the destination.
  const dx = to.x - from.x;
  const crest = Math.max(52, Math.min(from.y - 92, to.y - 50));
  const bend = Math.abs(dx) < 130 ? -Math.min(86, from.x * 0.5) : dx * 0.24;
  file.style.offsetPath = `path("M ${from.x} ${from.y} C ${from.x + bend} ${crest}, ${to.x - dx * 0.22} ${crest}, ${to.x} ${to.y}")`;
  file.style.setProperty("--arrival", String(to.width / file.offsetWidth));
}
const desktopSize = new ResizeObserver(placeFile);

function show(current: number, round: number) {
  step = current;
  const tour = document.querySelector<HTMLElement>(".tour")!;
  if (step === end) delete tour.dataset.step;
  else tour.dataset.step = String(step);
  tour.querySelectorAll<HTMLElement>("[data-agent]").forEach((name, i) => {
    name.hidden = i % agents.length !== round % agents.length;
  });
  tour.querySelector<HTMLElement>(".frontAgent")!.textContent = agents[round % agents.length]![1];
  placeFile();
}

const watch = bindTour(steps, show);
bindLaunchGuide();
bindLanguage(
  (language) => renderPage(language, preview),
  () => {
    desktopSize.disconnect();
    desktopSize.observe(document.querySelector(".desk")!);
    watch();
  },
);
