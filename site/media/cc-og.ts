import { siteCopy } from "../src/copy";
import { renderShelf } from "../src/render";

document.querySelector("h1")!.textContent = siteCopy.en.heroTitle;
document.querySelector(".demo")!.innerHTML = renderShelf("en");
