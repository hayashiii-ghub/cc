import { cloudflare } from "@cloudflare/vite-plugin";
import { defineConfig, type Plugin } from "vite-plus";

// index.html は空の入口にして、ページは既存の renderPage から毎回組み立てる。
const renderSite = (): Plugin => ({
  name: "cc-render-site",
  transformIndexHtml: {
    order: "pre",
    async handler(_html, { server }) {
      const document = server
        ? ((await server.ssrLoadModule("/src/document.ts")) as typeof import("./src/document.ts"))
        : await import("./src/document.ts");
      return document.renderSiteDocument();
    },
  },
});

export default defineConfig({
  // テストはビルド結果と描画関数を確かめるだけなので、Worker を起動しない。
  plugins: process.env.VITEST ? [] : [renderSite(), cloudflare()],
  server: { host: "0.0.0.0", port: 8795 },
  // public/ は配るファイルそのものなので整形しない。
  fmt: { ignorePatterns: ["public/**"] },
  lint: { options: { typeAware: true, typeCheck: true } },
});
