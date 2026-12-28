import { siteCopy } from "../src/copy";
const lang = new URLSearchParams(location.search).get("lang") === "ja" ? "ja" : "en";
document.documentElement.lang = lang;
document.querySelector("h1")!.textContent = siteCopy[lang].meta.cardTitle;
