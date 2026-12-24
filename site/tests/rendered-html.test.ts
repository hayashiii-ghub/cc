import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { test } from "vite-plus/test";
import { siteCopy } from "../src/copy.ts";
import {
  escapeHtml,
  renderInteractivePreview,
  renderPage,
  type PreviewState,
} from "../src/render.ts";
import { renderDocument } from "../src/document.ts";

const distRoot = join(import.meta.dirname, "../.cloudflare/output/v1/workers/default/assets");

test("uses the app folder, white paper and mark, with an engraved tray for Inbox", () => {
  const favicon = readFileSync(join(distRoot, "cc/cc-favicon.svg"), "utf8");
  const inbox = readFileSync(join(distRoot, "cc/cc-inbox.svg"), "utf8");
  const layer = (file: string) =>
    readFileSync(join(import.meta.dirname, "../../Assets/cc.icon/Assets", file), "utf8");
  const folder = readFileSync(join(import.meta.dirname, "../../Assets/FinderFolder.svg"), "utf8");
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

function withoutBreakHints(html: string) {
  return html
    .replace(/<\/?em>/g, "")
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
  assert.match(html, /<title>cc:<\/title>/);
  assert.match(text, /We made Finder easier for you and your AI\./);
  assert.match(
    html,
    /<h1 id="cc-title">We made Finder easier <em>for you and your AI\.<\/em><\/h1>/,
  );
  assert.match(html, /data-action="shortcut"/);
  assert.match(html, /Tap to open or close Inbox in Finder/);
  assert.match(html, /data-action="preview-pinned"/);
  assert.match(text, /Draft reply\.txt/);
  assert.match(text, /Codex/);
  assert.match(html, /Dark preview/);
  assert.doesNotMatch(html, /<video\b|-poster\.webp/);
  assert.doesNotMatch(html, /aria-label="(?:Pause|Play) /);
  assert.equal(html.match(/class="brand"[^>]*><img src="\/cc\/cc-mark\.svg"/g)?.length, 2);
  assert.match(html, /property="og:type" content="website"/);
  assert.match(html, /property="og:url" content="https:\/\/cc\.shigoto\.dev\/"/);
  assert.ok(html.includes(`property="og:image" content="${ogURL}"`));
  assert.match(html, /property="og:image:width" content="1200"/);
  assert.match(html, /property="og:image:height" content="630"/);
  assert.ok(html.includes(`name="twitter:image" content="${ogURL}"`));
  const imageAlt = escapeHtml(siteCopy.en.meta.imageAlt);
  assert.ok(html.includes(`name="twitter:image:alt" content="${imageAlt}"`));
  assert.ok(html.includes(`property="og:image:alt" content="${imageAlt}"`));
  assert.match(imageAlt, /Finder/);
  const faviconHash = createHash("sha256")
    .update(readFileSync(join(distRoot, "cc/cc-favicon.svg")))
    .digest("hex")
    .slice(0, 12);
  assert.ok(
    html.includes(`rel="icon" href="/cc/cc-favicon.svg?v=${faviconHash}" type="image/svg+xml"`),
  );
  assert.match(html, /github\.com\/hayashiii-ghub\/cc/);
  assert.match(html, /github\.com\/hayashiii-ghub\/cc\/releases/);
  assert.match(html, /releases\/latest\/download\/cc-macos\.dmg/);
  assert.match(html, /github\.com\/hayashiii-ghub\/cc#finderで受け渡す/);
  assert.match(text, /macOS 26\+ · Apple Silicon &amp; Intel/);
  assert.doesNotMatch(text, /v\d+\.\d+\.\d+ · macOS/);
  assert.match(text, /Not notarized by Apple/);
  assert.doesNotMatch(html, /v1\.1\.4|Chrome Web Store|CodexIsland/);
  assert.doesNotMatch(html, /<details\b/);
  assert.doesNotMatch(text, /On Screen|remain references|in memory|temporary copies are cleared/);
});

for (const language of ["en", "ja"] as const) {
  test(`renders complete ${language} copy without a framework runtime`, () => {
    const html = renderPage(language);
    const copy = siteCopy[language];
    assert.ok(html.includes(escapeHtml(copy.heroMeta)));
    for (const agent of ["Codex", "Claude Code", "Grok Build", "Antigravity"])
      assert.ok(html.includes(agent));
    const footer = html.slice(html.indexOf("<footer"));
    assert.doesNotMatch(footer, /以前の棚|From the shelf|棚からの移行/);
    const intro = html.slice(html.indexOf('id="top"'), html.indexOf('id="features"'));
    for (const word of ["Finder", "AI", "⌥C", copy.story.prompt]) assert.ok(intro.includes(word));
    if (language === "ja")
      assert.ok(withoutBreakHints(intro).includes("人にもAIにも使いやすいFinderを作りました。"));
    for (const line of copy.story.title) assert.ok(html.includes(escapeHtml(line)));
    assert.match(
      html,
      language === "ja" ? /Finderの入口はいつも ~\/cc/ : /Finder always opens ~\/cc/,
    );
    assert.match(html, /iCloud Drive/);
    assert.doesNotMatch(html, /cc Inbox|Documents|書類/);
    assert.match(html, /⌥C/);
    assert.ok(html.includes(escapeHtml(copy.guideLabel)));
    assert.match(html, new RegExp(`class="page" lang="${language}" data-page`));
    assert.equal((html.match(/<h1\b/g) ?? []).length, 1);
    assert.equal((html.match(/<main\b/g) ?? []).length, 1);
    for (const phrase of [copy.heroTitle, copy.agentTitle, copy.agentNote, copy.installTitle])
      assert.ok(withoutBreakHints(html).includes(escapeHtml(phrase)));
    assert.match(
      html,
      new RegExp(`aria-pressed="true" data-action="language" data-language="${language}"`),
    );
    assert.doesNotMatch(html, /_next\/|vinext|data-rsc|<video\b/);
    const document = renderDocument(html, { styles: [], scripts: [] }, language);
    assert.ok(document.startsWith(`<!DOCTYPE html>\n<html lang="${language}">`));
    assert.ok(
      document.includes(`<meta name="description" content="${escapeHtml(copy.meta.description)}">`),
    );
  });

  test(`links the ${language} cover, other uses, demo and menu to real destinations`, () => {
    const html = renderPage(language);
    const copy = siteCopy[language];
    const cover = html.slice(html.indexOf('id="top"'), html.indexOf('id="features"'));
    assert.match(
      cover,
      /<picture>[\s\S]*srcset="\/cc\/folder-portrait\.webp"[\s\S]*src="\/cc\/folder\.webp"/,
    );
    assert.match(html, /href="#features"/);
    assert.ok(cover.includes(`alt="${escapeHtml(copy.exchange.alt)}"`));
    for (const scene of ["give", "receive"] as const) {
      assert.ok(cover.includes(`href="#about" data-handoff="${scene}"`));
      assert.ok(cover.includes(escapeHtml(copy.exchange[scene])));
    }
    assert.match(html, /aria-controls="menu" aria-haspopup="dialog"/);
    assert.match(html, /<dialog id="menu"[\s\S]*data-action="close-menu"/);
    for (const text of [copy.cloud.body, copy.library.body, copy.library.note])
      assert.ok(html.includes(escapeHtml(text)));
    for (const link of [
      "AGENTS.md",
      "CLAUDE.md",
      "GEMINI.md",
      "Instructions",
      "Memories",
      "Skills",
    ])
      assert.ok(html.includes(link));
    assert.equal(html.match(/data-folder=/g)?.length, 3);
    for (const [, target] of html.matchAll(/href="#([^"]+)"/g)) {
      assert.equal(html.split(`id="${target}"`).length, 2, `Missing or duplicate target ${target}`);
    }
  });
  test(`keeps setup and the Finder preview accessible in ${language}`, () => {
    const html = renderPage(language, { light: true, scene: "receive" });
    const copy = siteCopy[language];
    assert.match(
      html,
      /<h1 [^>]+>.+?<\/h1>[\s\S]*id="about"[\s\S]*data-preview-variant="interactive"/,
    );
    assert.ok(html.includes(escapeHtml(copy.preview.dark)));
    const dmg = "https://github.com/hayashiii-ghub/cc/releases/latest/download/cc-macos.dmg";
    assert.ok(html.includes(`<a class="button" href="${dmg}">`));
    assert.equal(html.split(dmg).length - 1, 2);
    const setup = html.slice(html.indexOf('<section id="install"'), html.indexOf("</main>"));
    assert.equal(setup.match(/<li>/g)?.length, 2);
    assert.ok(setup.includes(dmg));
    assert.doesNotMatch(setup, /<button\b|AI Tools|Set Up|data-copy-status/);
    assert.ok(setup.includes(escapeHtml(copy.installNote)));
    assert.ok(html.includes(escapeHtml(copy.preview.reply)));
    assert.ok(html.includes(escapeHtml(copy.preview.contents)));
    assert.match(html, /class="demoNote" role="status"/);
  });
  test(`connects both ends of the ${language} Slack thread through the same files`, () => {
    const { story, preview } = siteCopy[language];
    const html = renderPage(language);
    const frames = [
      ...html.matchAll(/data-step="([^"]+)"([\s\S]*?)(?=data-step=|<div id="handsOn")/g),
    ];
    assert.deepEqual(
      frames.map((match) => match[1]),
      ["slack", "downloads", "inbox", "pinned", "draft", "paste", "sent"],
    );
    const scene = (i: number, text: string) =>
      assert.ok(frames[i]![2]!.includes(escapeHtml(text)), text);
    for (const i of [0, 5, 6]) {
      scene(i, story.question);
      scene(i, story.channel);
    }
    for (const i of [0, 1, 2, 4]) scene(i, preview.sampleItems[0].title);
    scene(1, preview.source);
    scene(3, story.prompt);
    for (const topic of preview.topics) scene(3, topic);
    scene(4, story.done);
    scene(4, preview.sampleItems[1].title);
    scene(4, "Copy Text");
    for (const i of [4, 5, 6]) scene(i, story.message);
    for (const [i, label] of story.steps.entries()) {
      assert.ok(frames[i]![2]!.includes(`aria-label="${escapeHtml(label)}"`));
      assert.equal(frames[i]![2]!.includes("delivery"), [2, 3, 4].includes(i));
    }
    assert.ok(html.includes(escapeHtml(story.scroll)));
    assert.match(html, /data-action="switch"/);
    assert.doesNotMatch(html, /data-frame=|class="player"|data-action="(play|pause|replay)"/);
  });
  test(`shows the source and destination of the ${language} demo copy`, () => {
    const copy = siteCopy[language].preview;
    const state = { light: true, scene: "give" } as const;
    const before = renderInteractivePreview(language, state);
    const after = renderInteractivePreview(language, { ...state, copied: true });
    for (const [html, label] of [
      [before, copy.source],
      [after, "Inbox"],
    ] as const) {
      assert.ok(html.includes(`<b>${escapeHtml(label)}</b>`));
      const active = html.match(/class="finderRow current">(.+?)<\/div>/)?.[1];
      assert.ok(active?.includes(escapeHtml(label)));
      for (const file of copy.sampleItems.slice(0, 1))
        assert.ok(html.includes(escapeHtml(file.title)));
    }
    assert.doesNotMatch(before, /data-copied/);
    assert.match(after, /data-copied/);
  });
  for (const light of [false, true]) {
    for (const scene of ["give", "receive", "pinned"] as const) {
      test(`renders the Finder demo in ${language}, light=${light}, scene=${scene}`, () => {
        const state: PreviewState = { light, scene };
        const html = renderInteractivePreview(language, state);
        const copy = siteCopy[language].preview;
        const [brief, result] = copy.sampleItems;
        for (const material of [brief])
          assert.equal(html.includes(escapeHtml(material.title)), scene !== "pinned");
        assert.equal(html.includes(escapeHtml(result.title)), scene === "receive");
        assert.equal(html.includes(escapeHtml(copy.checklist)), scene === "pinned");
        const tip = { give: copy.request, receive: copy.reply, pinned: copy.reuse }[scene];
        assert.ok(html.includes(escapeHtml(tip)));
        assert.match(html, /class="finderColumns"[\s\S]*Inbox[\s\S]*Pinned/);
        assert.match(html, /class="folderIcon" src="\/cc\/cc-inbox\.svg"/);
        assert.equal((html.match(/class="fileIcon /g) ?? []).length, scene === "receive" ? 2 : 1);
        assert.equal(html.includes('class="stage light"'), light);
        assert.ok(html.includes('data-action="preview-theme"'));
        assert.ok(html.includes(`aria-pressed="true" data-action="preview-${scene}"`));
        assert.equal(
          (html.match(/aria-pressed="true" data-action="preview-(?:give|receive|pinned)"/g) ?? [])
            .length,
          1,
        );
        const closed = renderInteractivePreview(language, { ...state, closed: true });
        assert.doesNotMatch(closed, /class="finder"/);
        assert.ok(closed.includes('data-action="open"'));
        const held = renderInteractivePreview(language, { ...state, copied: true });
        assert.ok(held.includes(escapeHtml(scene === "pinned" ? copy.copied : copy.added)));
      });
    }
  }
}

test("escapes translated text, HTML attributes, and generated asset URLs", () => {
  assert.equal(escapeHtml("&<>\"'"), "&amp;&lt;&gt;&quot;&#x27;");
  const payload = '<img src=x onerror="alert(1)"> & "quoted"';
  const mutable = siteCopy.en as unknown as { home: string; heroTitle: string };
  const previous = { home: mutable.home, heroTitle: mutable.heroTitle };
  try {
    mutable.home = payload;
    mutable.heroTitle = payload;
    const html = renderPage("en");
    assert.ok(html.includes(`alt="${escapeHtml(payload)}"`));
    assert.ok(html.includes(`<h1 id="cc-title">${escapeHtml(payload)}</h1>`));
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
  for (const match of html.matchAll(/(?:src|href|content)="([^"]+)"/g)) {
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
