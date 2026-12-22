import { siteCopy } from "../src/copy";
import { renderFinder } from "../src/render";

document.querySelector("h1")!.textContent = siteCopy.en.heroTitle;
document.querySelector(".demo")!.innerHTML = renderFinder("en");
