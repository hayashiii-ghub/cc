import { readFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { join } from "node:path";
import { siteCopy, type SiteLanguage } from "./copy.ts";
import { escapeHtml, renderPage } from "./render.ts";

const siteURL = "https://cc.shigoto.dev";
const imageHash = createHash("sha256")
  .update(readFileSync(join(import.meta.dirname, "../public/cc/cc-og.png")))
  .digest("hex")
  .slice(0, 12);
const imageURL = `${siteURL}/cc/cc-og.png?v=${imageHash}`;

type Assets = { scripts: string[]; styles: string[] };

export function renderDocument(
  body: string,
  assets: Assets,
  language: SiteLanguage = "en",
): string {
  const meta = siteCopy[language].meta;
  const title = escapeHtml(meta.title);
  const description = escapeHtml(meta.description);
  const imageAlt = escapeHtml(meta.imageAlt);
  const styles = assets.styles
    .map((url) => `<link rel="stylesheet" href="${escapeHtml(url)}">`)
    .join("\n");
  const scripts = assets.scripts
    .map((url) => `<script type="module" src="${escapeHtml(url)}"></script>`)
    .join("\n");
  return `<!DOCTYPE html>
<html lang="${language}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${title}</title>
<meta name="description" content="${description}">
<link rel="canonical" href="${siteURL}/">
<link rel="icon" href="/cc/cc-favicon.svg" type="image/svg+xml">
<link rel="shortcut icon" href="/cc/cc-favicon.svg">
<meta property="og:title" content="${title}">
<meta property="og:description" content="${description}">
<meta property="og:type" content="website">
<meta property="og:url" content="${siteURL}/">
<meta property="og:image" content="${imageURL}">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:image:alt" content="${imageAlt}">
<meta name="twitter:card" content="summary_large_image">
<meta name="twitter:title" content="${title}">
<meta name="twitter:description" content="${description}">
<meta name="twitter:image" content="${imageURL}">
<meta name="twitter:image:alt" content="${imageAlt}">
${styles}
</head>
<body>
${body}
${scripts}
</body>
</html>
`;
}

// Vite の入口。client.ts が読む CSS は、Vite がビルド時に <link> として差し込む。
export function renderSiteDocument(): string {
  return renderDocument(renderPage("en"), { scripts: ["/src/client.ts"], styles: [] });
}
