import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { test } from "vite-plus/test";
import { shorts, siteCopy } from "../src/copy.ts";
import { agents, escapeHtml, renderPage } from "../src/render.ts";
import { renderDocument } from "../src/document.ts";

const distRoot = join(import.meta.dirname, "../.cloudflare/output/v1/workers/default/assets");
const appAsset = (path: string) => readFileSync(join(import.meta.dirname, "../../Assets", path));

test("uses the app folder, white paper and mark, with an engraved tray for Inbox", () => {
  const favicon = readFileSync(join(distRoot, "cc/cc-favicon.svg"), "utf8");
  const inbox = readFileSync(join(distRoot, "cc/cc-inbox.svg"), "utf8");
  const layer = (file: string) => appAsset(`cc.icon/Assets/${file}`).toString("utf8");
  const folder = appAsset("FinderFolder.svg").toString("utf8");
  assert.equal(layer("Folder.svg"), folder);
  for (const image of [favicon, inbox]) {
    assert.doesNotMatch(image, /class="(?:tile|edge)"/);
    assert.equal(image.match(/<rect\b/g)?.length, 2);
    for (const [element] of folder.matchAll(/<(?:linearGradient|stop|path|rect)\b[^>]*>/g))
      assert.ok(image.includes(element), element);
  }
  assert.match(favicon, /<g fill="#fff"/);
  assert.match(inbox, /id="tray"/);
  for (const file of ["Paper.svg", "01-cc.svg", "02-colon.svg"]) {
    for (const [shape] of layer(file).matchAll(/\bd="[^"]+"|<circle\b[^>]+>/g))
      assert.ok(favicon.includes(shape) && !inbox.includes(shape), file);
  }
});

test("draws the brand from the app's own wordmark and icon renders", () => {
  assert.ok(
    readFileSync(join(distRoot, "cc/cc-mark.svg")).equals(appAsset("SettingsWordmark.svg")),
  );
  // The menu bar icon carries the glyph of the app's own menu bar mark.
  const glyph = appAsset("MenuBarTemplate.svg")
    .toString("utf8")
    .match(/ d="[^"]+"/)![0];
  assert.ok(readFileSync(join(distRoot, "cc/cc-menubar.svg"), "utf8").includes(glyph));
  // Folders are the app's own Finder folder.
  assert.ok(readFileSync(join(distRoot, "cc/cc-folder.svg")).equals(appAsset("FinderFolder.svg")));
  for (const [id] of agents)
    assert.ok(
      readFileSync(join(distRoot, `cc/agent-${id}.svg`)).equals(
        appAsset(`../Sources/CC/AgentMarks/${id}.svg`),
      ),
      id,
    );
  for (const file of ["cc-icon.webp", "cc-icon-dark.webp"]) {
    const bytes = readFileSync(join(distRoot, "cc", file));
    assert.equal(bytes.subarray(0, 4).toString(), "RIFF", file);
    assert.equal(bytes.subarray(8, 12).toString(), "WEBP", file);
  }
});

function withoutBreakHints(html: string) {
  return html
    .replace(/<\/?(?:kbd|bdi)>/g, "")
    .replace(/<wbr\s*\/?\s*>/g, "")
    .replace(/<\/?span\b[^>]*>/g, "");
}

test("renders the standalone cc: site at the root", async () => {
  const html = readFileSync(join(distRoot, "index.html"), "utf8");
  const text = withoutBreakHints(html);
  const ogBytes = readFileSync(join(distRoot, "cc/cc-og.png"));
  assert.equal(ogBytes.subarray(0, 8).toString("hex"), "89504e470d0a1a0a");
  assert.deepEqual([ogBytes.readUInt32BE(16), ogBytes.readUInt32BE(20)], [1200, 630]);
  const ogHash = createHash("sha256").update(ogBytes).digest("hex").slice(0, 12);
  const ogURL = `https://cc.shigoto.dev/cc/cc-og.png?v=${ogHash}`;

  assert.match(html, /<html lang="en">/);
  assert.ok(html.includes('<meta name="color-scheme" content="light dark">'));
  for (const mode of ["light", "dark"])
    assert.ok(html.includes(`name="theme-color" media="(prefers-color-scheme: ${mode})"`));
  assert.ok(html.includes(`<title>${escapeHtml(siteCopy.en.meta.title)}</title>`));
  // The space stays between the two parts, so a narrow screen can break the title there.
  assert.ok(
    html.includes('<h1 id="cc-title"><span>Cc your AI</span> <span>from Finder.</span></h1>'),
  );
  assert.match(text, /cutout\.png/);
  assert.match(text, /Codex/);
  assert.doesNotMatch(html, /<video\b|-poster\.webp/);
  assert.ok(html.includes('<a class="brand" href="#top">'));
  assert.match(html, /property="og:type" content="website"/);
  assert.match(html, /property="og:url" content="https:\/\/cc\.shigoto\.dev\/"/);
  assert.ok(html.includes(`property="og:image" content="${ogURL}"`));
  assert.match(html, /property="og:image:width" content="1200"/);
  assert.match(html, /property="og:image:height" content="630"/);
  assert.ok(html.includes(`name="twitter:image" content="${ogURL}"`));
  const imageAlt = escapeHtml(siteCopy.en.meta.imageAlt);
  assert.ok(html.includes(`name="twitter:image:alt" content="${imageAlt}"`));
  assert.ok(html.includes(`property="og:image:alt" content="${imageAlt}"`));
  for (const { meta } of Object.values(siteCopy)) assert.ok(meta.imageAlt.includes(meta.cardTitle));
  const faviconHash = createHash("sha256")
    .update(readFileSync(join(distRoot, "cc/cc-favicon.svg")))
    .digest("hex")
    .slice(0, 12);
  assert.ok(
    html.includes(`rel="icon" href="/cc/cc-favicon.svg?v=${faviconHash}" type="image/svg+xml"`),
  );
  assert.match(html, /github\.com\/hayashiii-ghub\/cc/);
  assert.match(html, /releases\/latest\/download\/cc-macos\.dmg/);
  assert.match(html, /github\.com\/hayashiii-ghub\/cc#finderで受け渡す/);
  assert.match(text, /macOS 26\+ · Apple Silicon · Intel/);
  assert.doesNotMatch(text, /v\d+\.\d+\.\d+ · macOS/);
  assert.match(text, /isn’t notarized by Apple/);
  assert.match(html, /href="https:\/\/support\.apple\.com\/102445"/);
  assert.match(html, /cc\/blob\/main\/THIRD_PARTY_NOTICES\.md/);
  assert.doesNotMatch(html, /v1\.1\.4|Chrome Web Store|CodexIsland/);
  assert.equal(html.match(/<details\b/g)?.length, 1);
  assert.doesNotMatch(text, /On Screen|remain references|in memory|temporary copies are cleared/);
});

const strings = (value: unknown): string[] =>
  typeof value === "string" ? [value] : Object.values(value as object).flatMap(strings);

for (const language of ["en", "ja"] as const) {
  test(`renders complete ${language} copy without a framework runtime`, () => {
    const html = renderPage(language);
    const text = withoutBreakHints(html);
    const copy = siteCopy[language];
    const { meta, ...shown } = copy;
    for (const phrase of strings(shown))
      assert.ok(text.includes(escapeHtml(phrase.replaceAll("|", ""))), phrase);
    // The bars that mark line breaks in the copy never reach the page.
    assert.ok(!html.includes("|"));
    const hero = html.slice(html.indexOf('id="top"'), html.indexOf('<section class="tour"'));
    assert.match(hero, /id="top"[^>]*>\s*<p class="heroLead">.+?<\/p>\s*<h1\b/);
    assert.deepEqual(hero.match(/<p\b[^>]*>/g), [
      '<p class="heroLead">',
      '<p class="requirement">',
    ]);
    assert.ok(hero.includes("cc-macos.dmg"));
    assert.match(html, new RegExp(`class="page" lang="${language}" data-page`));
    assert.equal((html.match(/<h1\b/g) ?? []).length, 1);
    assert.equal((html.match(/<main\b/g) ?? []).length, 1);
    assert.match(
      html,
      new RegExp(`aria-pressed="true" data-action="language" data-language="${language}"`),
    );
    assert.doesNotMatch(html, /_next\/|vinext|data-rsc|<video\b/);
    const document = renderDocument(html, { styles: [], scripts: [] }, language);
    assert.ok(document.startsWith(`<!DOCTYPE html>\n<html lang="${language}">`));
    assert.ok(
      document.includes(`<meta name="description" content="${escapeHtml(meta.description)}">`),
    );
  });

  test(`keeps the ${language} downloads direct and provides a separate first-launch guide`, () => {
    const html = renderPage(language);
    for (const [, action] of html.matchAll(/data-action="([^"]+)"/g))
      assert.equal(action, "language");
    assert.doesNotMatch(
      html,
      /<button\b(?![^>]*(?:data-action="language"|type="submit"|data-guide-(?:back|next|stop)|data-request=|data-dismiss-short\b|data-short-step=))/,
    );
    assert.doesNotMatch(
      html,
      /class="(?:flight|pilot|paperPlane|delivery|scrollHint|switchMode|tourSteps|tourMarks)"|id="handsOn"/,
    );
    const dmg = "https://github.com/hayashiii-ghub/cc/releases/latest/download/cc-macos.dmg";
    // The commands on the page are ones the app's CLI takes.
    const cli = appAsset("../Sources/CCCLI/CCCLI.swift").toString("utf8");
    const commands = [...html.matchAll(/cc-box (\w+) /g)].map(([, command]) => command!);
    assert.deepEqual(commands, ["add"]);
    for (const command of commands) assert.ok(cli.includes(`case "${command}":`), command);
    // The header and the hero are the only ways in.
    assert.equal(html.split(dmg).length - 1, 2);
    const header = html.slice(html.indexOf("<header"), html.indexOf("</header>"));
    assert.match(header, /class="button small" href="[^"]+"[\s\S]*class="languageSwitch"/);
    assert.doesNotMatch(header, /<nav|data-action="menu"/);
    assert.equal(html.split(`href="${dmg}" data-launch="download"`).length - 1, 2);
    assert.equal(html.match(/data-launch="guide"/g)?.length, 1);
    assert.match(html.slice(html.indexOf("<footer")), />GitHub</);
    for (const [, target] of html.matchAll(/href="#([^"]+)"/g)) {
      assert.equal(html.split(`id="${target}"`).length, 2, `Missing or duplicate target ${target}`);
    }
  });

  test(`limits the ${language} step-by-step guide to the first verification alert`, () => {
    const html = renderPage(language);
    const guide = html.match(/<dialog class="launch\b[^>]*>[\s\S]*?<\/dialog>/g);
    assert.equal(guide?.length, 2);
    const dialog = guide![0]!;
    const copy = siteCopy[language].launch;
    assert.match(dialog, /aria-labelledby="launch-title"/);
    assert.ok(dialog.includes(`<h2 id="launch-title">${escapeHtml(copy.title)}</h2>`));
    assert.ok(
      dialog.includes(
        `<form method="dialog"><button type="submit" aria-label="${escapeHtml(copy.close)}"`,
      ),
    );
    assert.equal(dialog.match(/class="launchStep"/g)?.length, 6);
    assert.equal(dialog.match(/class="launchStep" hidden/g)?.length, 5);
    assert.equal(dialog.match(/class="launchArt" aria-hidden="true"/g)?.length, 6);
    assert.match(dialog, /<progress aria-hidden="true" max="6" value="1">/);
    assert.match(dialog, /data-guide-back hidden/);
    assert.match(dialog, /data-guide-next/);
    assert.doesNotMatch(dialog, /<input|dragApp/);
    const alerts = dialog.replace(/<section class="downloadHelp"[\s\S]*?<\/section>/, "");
    assert.match(alerts, /cc-macos\.dmg/);
    assert.ok(dialog.split("</section>")[0]!.includes(escapeHtml(copy.warning)));
    assert.match(dialog, /<details>\s*<summary>/);
    assert.match(dialog, /href="https:\/\/support\.apple\.com\/(?:ja-jp\/)?102445"/);
    assert.doesNotMatch(dialog, /\/releases\/|data-launch=/);
  });

  test(`shows the ${language} CLI result and the path to an instruction file`, () => {
    const html = renderPage(language);
    const shell = html.split('data-demo="shellArt"')[1]!.split("</h3>")[0]!;
    assert.match(shell, /cc-box add crash\.log[\s\S]*Inbox[\s\S]*crash\.log/);
    const library = html.split('data-demo="library"')[1]!.split("</section>")[0]!;
    assert.match(library, />AI<[\s\S]*Instructions[\s\S]*Global[\s\S]*CLAUDE\.md/);
    assert.ok(library.includes(escapeHtml(siteCopy[language].library.example)));
  });

  test(`offers the ${language} Shorts newest first without loading YouTube before a click`, () => {
    const html = renderPage(language);
    const ids = ["bbBLks5mn98", "HZBuSKkSeMM"];
    assert.deepEqual(
      shorts.map((video) => video.id),
      ids,
    );
    assert.deepEqual(
      Array.from(
        html.matchAll(
          /class="shortLink" href="https:\/\/www.youtube.com\/shorts\/([\w-]+)" aria-haspopup="dialog" aria-controls="shortPlayer" data-layer="(\d+)"/g,
        ),
        (match) => match.slice(1),
      ),
      ids.map((id, i) => [id, String(i)]),
    );
    for (const video of shorts) {
      assert.ok(html.includes(`url('${video.poster}')`));
      assert.ok(html.includes(escapeHtml(video[language])));
      assert.ok(existsSync(join(distRoot, video.poster)));
    }
    assert.equal(html.match(/<dialog id="shortPlayer"/g)?.length, 1);
    assert.ok(
      html.includes(
        `href="https://www.youtube.com/shorts/${ids[0]}" target="_blank" rel="noopener noreferrer"`,
      ),
    );
    for (const step of [-1, 1]) {
      assert.equal(html.split(`data-short-step="${step}"`).length - 1, 2);
    }
    assert.doesNotMatch(html, /<iframe\b|src="https:\/\/(?:i\.ytimg|www\.youtube)/);
    assert.equal(html.match(/data-dismiss-short/g)?.length, 1);
    assert.equal(html.match(/class="shortOffer"/g)?.length, 1);
    assert.ok(html.includes(`data-dismiss-short aria-label="${siteCopy[language].short.dismiss}"`));
  });

  test(`tells one ${language} task on a Mac screen that plays by itself`, () => {
    const { usage, mac } = siteCopy[language];
    const html = renderPage(language);
    const start = html.indexOf('<section class="tour"');
    const tour = html.slice(start, html.indexOf("</section>", start)).replace(/>\s+</g, "><");
    // No step is set until the script runs, so without it the stage shows how the story ends.
    assert.ok(tour.startsWith('<section class="tour" aria-labelledby="usage-title">'));
    // Screen readers get the story in words; the screen itself shows it without them.
    const told = usage.steps.map((step) => `<li>${escapeHtml(step)}</li>`).join("");
    assert.ok(tour.includes(`<ol class="sr" role="list">${told}</ol>`));
    assert.ok(tour.includes('<div class="desk" aria-hidden="true">'));
    assert.match(tour, /class="fileMotion outgoing"><span class="shot original"/);
    assert.match(tour, /class="fileMotion incoming"><span class="shot cutout"/);
    assert.doesNotMatch(tour, /bug\.png|fixed\.png|photo-save/);
    // cc: sits in the menu bar, where the app shows a copy by dropping paper into its icon.
    assert.match(tour, /<span class="ccItem"><svg viewBox="0 0 22 22"><path d="[^"]+"\/>/);
    const [desktop, inbox, chat] = tour.split('<div class="window ').slice(1);
    assert.ok(desktop!.startsWith('finder desktop"'));
    assert.ok(inbox!.startsWith('finder inbox"'));
    assert.ok(chat!.startsWith('chat"'));
    const names = (part: string) =>
      [
        ...part.matchAll(/<li(?: class="([^"]+)")?>.*?<(?:b|span)>([^<]+)<\/(?:b|span)><\/li>/g),
      ].map(([, kind, name]) => [name, kind]);
    const listed = (part: string, kind: string) => {
      const list = part.slice(part.indexOf(`<ul class="${kind}">`));
      return names(list.slice(0, list.indexOf("</ul>")));
    };
    // The photo to pass on is the chosen one among others on the desktop.
    assert.ok(desktop!.includes(`<b>${escapeHtml(mac.places[0])}</b>`));
    assert.deepEqual(listed(desktop!, "icons"), [
      ["memo.txt", undefined],
      ["cat.png", "chosen"],
      ["notes.md", undefined],
    ]);
    // Inbox holds both files with their pictures; the styles show the ones of each step.
    assert.deepEqual(listed(inbox!, "files"), [
      ["cat.png", "given"],
      ["cutout.png", "made"],
    ]);
    assert.deepEqual(inbox!.match(/class="preview \w+"/g), [
      'class="preview given"',
      'class="preview made"',
    ]);
    // A narrow window shows the same two files as icons, the one that arrives chosen.
    assert.deepEqual(listed(inbox!, "icons"), [
      ["cat.png", undefined],
      ["cutout.png", "made chosen"],
    ]);
    assert.ok(chat!.includes(`<p class="asked">${escapeHtml(usage.prompt)}</p>`));
    assert.ok(chat!.includes(`<div class="answer"><p>${escapeHtml(usage.done)}</p>`));
    assert.match(chat!, /class="attachment".*?cutout\.png<\/span>/);
    assert.doesNotMatch(tour, /cc-box|button\.css/);
    assert.ok(
      chat!.includes(
        '<div class="keys"><kbd class="option"><span>⌥</span><small>option</small></kbd><kbd><span>C</span></kbd></div>',
      ),
    );
    // The AIs take turns in the terminal; until then only the first one shows.
    const turns = [...tour.matchAll(/<b data-agent( hidden)?><i[^>]*><\/i>([^<]+)<\/b>/g)];
    assert.deepEqual(
      turns.map(([, hidden, name]) => [name, Boolean(hidden)]),
      agents.map(([, name], i) => [name, i > 0]),
    );
  });
}

test("escapes translated text, HTML attributes, and generated asset URLs", () => {
  assert.equal(escapeHtml("&<>\"'"), "&amp;&lt;&gt;&quot;&#x27;");
  const payload = '<img src=x onerror="alert(1)"> & "quoted"';
  const mutable = siteCopy.en as unknown as { home: string; heroTitle: readonly string[] };
  const previous = { home: mutable.home, heroTitle: mutable.heroTitle };
  try {
    mutable.home = payload;
    mutable.heroTitle = [payload];
    const html = renderPage("en");
    assert.ok(html.includes(`alt="${escapeHtml(payload)}"`));
    assert.ok(html.includes(`<h1 id="cc-title"><span>${escapeHtml(payload)}</span></h1>`));
    assert.ok(!html.includes(payload));
    assert.doesNotMatch(html, /<img src=x/);
  } finally {
    mutable.home = previous.home;
    mutable.heroTitle = previous.heroTitle;
  }
  const document = renderDocument("<main></main>", {
    scripts: ['/assets/a"><img>.js'],
    styles: ['/assets/a" onload="x.css'],
  });
  assert.ok(document.includes('src="/assets/a&quot;&gt;&lt;img&gt;.js"'));
  assert.ok(document.includes('href="/assets/a&quot; onload=&quot;x.css"'));
  assert.doesNotMatch(document, /<img>|href="[^"\n]*" onload=/);
});

test("build emits hashed browser assets and preserves local image, font, and OGP links", async () => {
  const html = readFileSync(join(distRoot, "index.html"), "utf8");
  assert.ok(html.startsWith("<!DOCTYPE html>"));
  assert.match(html, /<meta charset="utf-8">/);
  assert.match(html, /<meta name="viewport" content="width=device-width, initial-scale=1">/);
  const scripts = [...html.matchAll(/<script type="module"(?: crossorigin)? src="([^"]+)"/g)].map(
    (match) => match[1]!,
  );
  const styles = [...html.matchAll(/<link rel="stylesheet"(?: crossorigin)? href="([^"]+)"/g)].map(
    (match) => match[1]!,
  );
  assert.equal(scripts.length, 1);
  assert.ok(styles.length > 0);
  for (const url of [...scripts, ...styles])
    assert.match(url, /^\/assets\/[^/]+-[a-zA-Z0-9_-]+\.(?:js|css)$/);
  for (const match of html.matchAll(/(?:src|srcset|href|data-dark-href|content)="([^"]+)"/g)) {
    const value = match[1]!;
    if (!value.startsWith("/") && !value.startsWith("https://cc.shigoto.dev/")) continue;
    const pathname = new URL(value, "https://cc.shigoto.dev").pathname;
    if (pathname === "/") continue;
    assert.ok(existsSync(join(distRoot, pathname.slice(1))), `Missing built asset: ${pathname}`);
  }
  for (const style of styles) {
    const css = readFileSync(join(distRoot, style.slice(1)), "utf8");
    for (const match of css.matchAll(/url\(["']?(\/cc\/[^"')]+)["']?\)/g)) {
      assert.ok(existsSync(join(distRoot, match[1]!.slice(1))), `Missing font/image: ${match[1]}`);
    }
  }
  assert.doesNotMatch(html, /_next\/|vinext|data-rsc/);
});

test("publishes only referenced site assets and required app files", () => {
  const assets = distRoot;
  const folder = "cc";
  const jsAndCSS = readdirSync(`${assets}/assets`)
    .filter((file) => /\.(?:css|js)$/.test(file))
    .map((file) => readFileSync(`${assets}/assets/${file}`, "utf8"))
    .join("\n");
  const rendered = readFileSync(`${assets}/index.html`, "utf8") + "\n" + jsAndCSS;

  for (const file of readdirSync(`${import.meta.dirname}/../public/${folder}`)) {
    assert.ok(rendered.includes(file), `Unused font/image: ${file}`);
  }
});

test("uses the transparent header mark, a two-part title and named download actions", () => {
  for (const language of ["ja", "en"] as const) {
    const html = renderPage(language);
    const header = html.split("<header")[1]!.split("</header>")[0]!;
    const hero = html.split('<section class="hero"')[1]!.split("</section>")[0]!;
    assert.ok(header.includes('<a class="brand" href="#top">'));
    assert.ok(
      header.includes(`<img src="/cc/cc-favicon.svg" alt="${escapeHtml(siteCopy[language].home)}"`),
    );
    assert.doesNotMatch(header, /<picture|-icon(?:-dark)?\.webp/);
    assert.equal(hero.match(/<h1.*?<\/h1>/)?.[0].match(/<span>/g)?.length, 2);
    assert.doesNotMatch(hero, /<picture|<img/);
    for (const section of [header, hero]) {
      const download = section.split('data-launch="download"')[1]!.split("</a>")[0]!;
      assert.ok(download.includes(language === "ja" ? "cc:をダウンロード" : "Download cc:"));
    }
  }
});

test("opens first-launch help from the last safety row", () => {
  for (const language of ["ja", "en"] as const) {
    const html = renderPage(language);
    const group = html.split('<ul class="group"')[1]!.split("</ul>")[0]!;
    const rows = group.split("<li").slice(1);
    assert.equal(rows.length, 4);
    const path = language === "ja" ? "/ja-jp/102445" : "/102445";
    assert.ok(
      rows[3]!.includes(
        `href="https://support.apple.com${path}" data-launch="guide" aria-haspopup="dialog"`,
      ),
    );
    assert.ok(rows[3]!.includes(escapeHtml(siteCopy[language].unblock)));
    assert.ok(rows[3]!.includes(escapeHtml(siteCopy[language].finePrint).replaceAll("|", "<wbr>")));
    assert.doesNotMatch(html.split("<footer")[1]!.split("</footer>")[0]!, /data-launch="guide"/);
  }
});

test("keeps the language between apps and links the current app back to the top", () => {
  for (const preview of [true, false]) {
    const suffix = preview ? "-site-preview.hayashigoto.workers.dev" : ".shigoto.dev";
    for (const language of ["ja", "en"] as const) {
      const html = renderPage(language, preview);
      const footer = html.slice(html.indexOf("<footer"), html.indexOf("</footer>"));
      const links = footer.slice(footer.indexOf('<nav class="related"'), footer.indexOf("</nav>"));
      assert.deepEqual(
        [...links.matchAll(/<a href="([^"]+)"/g)].map((m) => m[1]),
        ["cc", "ato", "nee"].map((id) =>
          id === "cc" ? "#top" : `https://${id}${suffix}/?lang=${language}`,
        ),
      );
      assert.match(links, /<a href="#top" aria-current="page">/);
      assert.equal(links.match(/<picture>/g)?.length, 3);
      assert.doesNotMatch(footer, /class="brand/);
    }
  }
});

test("serves the Japanese description and card without running client scripts", () => {
  const html = readFileSync(join(distRoot, "ja/index.html"), "utf8");
  const png = readFileSync(join(distRoot, "cc/cc-og-ja.png"));
  assert.deepEqual([png.readUInt32BE(16), png.readUInt32BE(20)], [1200, 630]);
  const hash = createHash("sha256").update(png).digest("hex").slice(0, 12);
  const image = `https://cc.shigoto.dev/cc/cc-og-ja.png?v=${hash}`;
  assert.ok(html.includes('<html lang="ja">'));
  assert.ok(html.includes('property="og:url" content="https://cc.shigoto.dev/?lang=ja"'));
  for (const key of ['property="og', 'name="twitter']) {
    assert.ok(html.includes(`${key}:image" content="${image}"`));
    assert.ok(
      html.includes(`${key}:description" content="${escapeHtml(siteCopy.ja.meta.description)}"`),
    );
    assert.ok(
      html.includes(`${key}:image:alt" content="${escapeHtml(siteCopy.ja.meta.imageAlt)}"`),
    );
  }
});

test("connects both published languages and identifies the app in search results", () => {
  const home = "https://cc.shigoto.dev/";
  const links = { en: home, ja: home + "?lang=ja", "x-default": home };
  const sitemap = readFileSync(join(distRoot, "sitemap.xml"), "utf8");
  assert.deepEqual(
    [...sitemap.matchAll(/<loc>(.*?)<\/loc>/g)].map((m) => m[1]),
    [home, links.ja],
  );
  for (const lang of ["en", "ja"] as const) {
    const html = readFileSync(
      join(distRoot, lang === "en" ? "index.html" : "ja/index.html"),
      "utf8",
    );
    const copy = siteCopy[lang];
    assert.ok(html.includes(`<title>${escapeHtml(copy.meta.title)}</title>`));
    assert.ok(copy.meta.title.includes("Mac") || copy.meta.title.includes("Finder"));
    assert.ok(copy.meta.title.startsWith("cc:"));
    assert.ok(html.includes(`<link rel="canonical" href="${links[lang]}">`));
    for (const [locale, href] of Object.entries(links)) {
      assert.ok(html.includes(`<link rel="alternate" hreflang="${locale}" href="${href}">`));
    }
    const schema = html.match(/<script type="application\/ld\+json">(.+?)<\/script>/s);
    assert.ok(schema);
    assert.deepEqual(JSON.parse(schema[1]!), {
      "@context": "https://schema.org",
      "@type": "WebSite",
      name: "cc:",
      url: home,
    });
    assert.ok(
      copy.requirement.startsWith(lang === "ja" ? "無料 · macOS 26以降" : "Free · macOS 26+"),
    );
  }
});

test("keeps transparent browser icons separate from both opaque Home Screen icons", () => {
  const read = (path: string) => readFileSync(join(distRoot, path));
  const asset = (file: string) => read("cc/" + file);
  const version = (file: string) =>
    createHash("sha256").update(asset(file)).digest("hex").slice(0, 12);
  const tab = asset("favicon-32.png");
  assert.deepEqual([tab.readUInt32BE(16), tab.readUInt32BE(20), tab[25]], [32, 32, 6]);
  const light = "apple-touch-icon.png";
  const dark = "apple-touch-icon-dark.png";
  for (const file of [light, dark]) {
    const png = asset(file);
    assert.deepEqual([png.readUInt32BE(16), png.readUInt32BE(20), png[25]], [180, 180, 2]);
  }
  assert.notEqual(version(light), version(dark));
  for (const path of ["index.html", "ja/index.html"]) {
    const html = read(path).toString();
    assert.ok(html.includes(`rel="icon" href="/cc/favicon-32.png?v=${version("favicon-32.png")}"`));
    const links = html.match(/<link rel="apple-touch-icon"[^>]*>/g);
    assert.equal(links?.length, 1);
    assert.ok(links?.[0]?.includes(`href="/cc/${light}?v=${version(light)}"`));
    assert.ok(links?.[0]?.includes(`data-dark-href="/cc/${dark}?v=${version(dark)}"`));
  }
});
