# cc:

Keep user instructions in `README.md` and repository rules here. Ask before adding other documentation. Retain licenses and the functional `skills/cc-box/SKILL.md`. PR descriptions state the change and validation.

## Agent setup

Locate the installed `cc.app` and use its bundled installer. These commands assume `/Applications`; for another location, use its script path and set `CC_INSTALL_APP` to that app's absolute path:

```sh
"/Applications/cc.app/Contents/Resources/install_agent_tools.sh" --check
"/Applications/cc.app/Contents/Resources/install_agent_tools.sh" --print-plan
"/Applications/cc.app/Contents/Resources/install_agent_tools.sh"
```

`--check` is read-only: inspect JSON `status`; exit 0 alone does not mean current. Failed/invalid inspection means unknown. Run the final command only for requested setup/update. It installs CLI/skills without network or shell changes; rerun after app updates. Preserve edited skills, unrelated commands/settings, and rollback on failure. Remove only links owned by the selected app.

The `cc-box` skill is installed for Codex, Claude Code, Antigravity (`~/.gemini/config/skills/cc-box`), and Grok Build (`~/.grok/skills/cc-box`).

For Finder transfers, follow [cc-box](skills/cc-box/SKILL.md). Setup does not start agents or read chats. For a requested app install/update, use `make install-latest` or GitHub Releases; preserve existing data and unrelated installations.

## App

- `FinderApplication` opens the shared settings panel. `CCBox` uses regular files in the selected folder (default `~/cc/.local`). Keep `~/cc` as the fixed Finder entry with symlinks for Inbox and visible Pinned. AI and extra folders use local Finder aliases. Keep the app and CLI on the same folder, copy originals, reject collisions and trash replaced or removed copies. Test with `CC_BOX_DIR` pointing to a temporary directory.
- Keep Finder transfers independent of old shelf storage. Do not read or migrate the old database or pins. Preserve existing shortcut bindings and the `cc://shelf` link that opens the Finder folder.
- `Sources/CC`, `CCCore`, `CCCLI`: app, storage, CLI; matching tests are in `Tests/`. Source builds require Xcode and macOS 26+.
- `Sources/CC/Shared` (settings panel, controls, footer, Sparkle user driver) is mirrored by hand in ato?'s `Sources/UsageRings/Shared`. Keep both copies identical to nee.'s `Sources/Nee/Shared`; `make check` compares them when both checkouts sit side by side. Do not add a dependency between the repositories. Update progress renders inside the settings panel, not in Sparkle's standard windows.
- Preserve product `cc:`, CLI `cc-box` (`Contents/Helpers/cc-box`, installed at `~/.local/bin/cc-box`), identity `work.hayashigoto.cc`, store `~/Library/Application Support/cc`, and scheme `cc:`. Do not use the system `cc` compiler as the CLI or add aliases.

## Development

- `make check` validates app/CLI/installer/packaging scripts; `make run` builds/opens. `swift run cc-box --help` inspects CLI options.
- `make install-agent-tools` uses `/Applications/cc.app`; set `CC_INSTALL_APP` for another app and `CC_INSTALL_HOME` for isolated tests.
- Preserve ignored raw recordings during cleanup.

## Site

- Use the README's Docker Compose `dev` service from the repo root. Keep Node and Bun aligned with the shared image. Do not edit generated files in `site/.cloudflare/` or `node_modules/`.
- Vite+ renders the initial English page from `site/src/document.ts` in development and at build time. Put bilingual copy in `copy.ts`, markup in `render.ts`, language selection in `language.ts`, and demo events in `client.ts`. Keep this repository independently buildable.
- Check both languages, language changes across tabs, mobile and desktop layouts, and preview controls. Stop the server afterward. Capture `/media/cc-og.html` at 1200×630 with local fonts for `site/public/cc/cc-og.png` if its design changes. Keep the Finder illustration separate from the interactive demo controls. Check favicon changes at 16/32px on light and dark backgrounds.
- `bun run cf:check` targets the domainless `cc-site-preview` and `bun run cf:check:production` targets `cc-site` on `cc.shigoto.dev` only. Both are dry runs. Keep deployment settings in `site/cloudflare.config.ts` and production workers.dev disabled.
- Once the approved main trigger is active, merging into `main` publishes the site. Workers Builds runs `bun run check && bun run test && bun run cf:build:production` in `site/`, then `node node_modules/cf/bin/cf deploy --prebuilt --mode production --worker cc-site`. Verify the build for the merged commit, DNS, HTTPS, live assets and interactions before reporting publication.
- Manual deployment needs approval. Run `docker compose run --rm dev node node_modules/cf/bin/cf` with `auth login --no-browser` if needed. Build the chosen mode explicitly. Builds overwrite `site/.cloudflare/output/v1/`. Verify `buildContext.mode` in `config.json` and `name` and `domains` in `workers/default/worker.config.json` before `deploy --prebuilt --mode <mode> --worker <name> --no-provision`. Confirm zone, DNS handover and HTTPS readiness before applying domains, including via `workers triggers deploy`. Preserve unrelated DNS, email records, app packaging and update feeds.

## Release

`make package VERSION=vX.Y.Z` builds the DMG, ZIP and signed Sparkle feed locally. Use the signing Mac's existing `nee Code Signing` identity pinned in `script/app_bundle.sh` and the existing cc: Sparkle key. Never export private keys. Changing the certificate can reset macOS permissions and needs owner approval. Unversioned development builds can use ad-hoc signing. Developer ID notarization requires explicit local configuration.

After upload approval, use `make release VERSION=vX.Y.Z` on a clean checkout matching GitHub main. It builds universal packages locally and creates a draft with the DMG, ZIP and appcast. No tag build runs on GitHub. Verify the draft before separately approved publication. Keep pre-v0.4.0 Sparkle updates informational because identity/storage migration requires manual installation.

Verify app installation and agent-tool updates separately.
