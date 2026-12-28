import { siteCopy } from "../src/copy";
const lang = new URLSearchParams(location.search).get("lang") === "ja" ? "ja" : "en";
document.documentElement.lang = lang;
const [first, second] = siteCopy[lang].meta.cardTitle;
const heading = document.querySelector("h1")!;
const line = document.createElement("span");
line.textContent = second;
heading.append(first, line);
document.querySelector(".action")!.textContent = lang === "ja" ? "長押し" : "Hold";
