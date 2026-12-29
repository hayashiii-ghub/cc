#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/script/app_bundle.sh"
source "$ROOT_DIR/script/sparkle.sh"
TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/cc-app-bundle-test.XXXXXX")"
TMP_ROOT="$(cd "$TMP_ROOT" && pwd)"
trap 'rm -rf "$TMP_ROOT"' EXIT
FAKE_ROOT="$TMP_ROOT/project"
FAKE_BIN="$TMP_ROOT/fakebin"
mkdir -p "$FAKE_ROOT" "$FAKE_BIN"
export CC_TEST_SIGN_LOG="$TMP_ROOT/sign.log"
cat >"$FAKE_BIN/codesign" <<'CODESIGN'
#!/bin/bash
printf '%s\n' "$*" >>"$CC_TEST_SIGN_LOG"
CODESIGN
cat >"$FAKE_BIN/security" <<'SECURITY'
#!/bin/bash
if [[ "$*" == 'find-identity -v -p codesigning' ]]; then
  echo '  1) AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA "Developer ID Application: cc Test"'
elif [[ "$*" == 'find-identity -p codesigning' ]]; then
  echo "  1) $TEST_SIGNING_CERT \"nee Code Signing\" (CSSMERR_TP_NOT_TRUSTED)"
else
  exit 1
fi
SECURITY
cat >"$FAKE_BIN/xcrun" <<'XCRUN'
#!/bin/bash
[[ "$1" == actool ]] || exit 1
while [[ "$#" -gt 0 ]]; do
  if [[ "$1" == --compile ]]; then
    printf 'test icon\n' >"$2/cc.icns"
    exit 0
  fi
  shift
done
exit 1
XCRUN
cat >"$FAKE_BIN/otool" <<'OTOOL'
#!/bin/bash
printf '@executable_path/../Frameworks\n'
OTOOL
chmod +x "$FAKE_BIN"/*
PATH="$FAKE_BIN:$PATH"

SPARKLE_FRAMEWORK="$FAKE_ROOT/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
SPARKLE_BIN_DIR="$FAKE_ROOT/.build/artifacts/sparkle/Sparkle/bin"
mkdir -p "$SPARKLE_FRAMEWORK/Updater.app" "$SPARKLE_BIN_DIR"
printf '#!/bin/sh\nexit 0\n' >"$SPARKLE_FRAMEWORK/Sparkle"
printf '#!/bin/sh\nexit 0\n' >"$SPARKLE_BIN_DIR/generate_appcast"
chmod +x "$SPARKLE_FRAMEWORK/Sparkle" "$SPARKLE_BIN_DIR/generate_appcast"
test "$(cc_sparkle_framework_path "$FAKE_ROOT")" = "$SPARKLE_FRAMEWORK"
test "$(cc_sparkle_bin_dir "$FAKE_ROOT")" = "$SPARKLE_BIN_DIR"

APP_BUNDLE="$TMP_ROOT/$CC_APP_BUNDLE_NAME.app"
APP_MACOS="$APP_BUNDLE/Contents/MacOS"
APP_HELPERS="$APP_BUNDLE/Contents/Helpers"
APP_RESOURCES="$APP_BUNDLE/Contents/Resources"
mkdir -p "$APP_MACOS" "$APP_RESOURCES"
printf '#!/bin/sh\nexit 0\n' >"$APP_MACOS/cc"
cp "$APP_MACOS/cc" "$TMP_ROOT/cc-host"
printf '#!/bin/sh\nprintf "test CLI\\n"\n' >"$TMP_ROOT/$CC_CLI_PRODUCT_NAME"
chmod +x "$APP_MACOS/cc" "$TMP_ROOT/$CC_CLI_PRODUCT_NAME"
cc_embed_cli "$APP_BUNDLE" "$TMP_ROOT/$CC_CLI_PRODUCT_NAME"
cmp -s "$TMP_ROOT/cc-host" "$APP_MACOS/cc"
MARKS="cc_CC.bundle/Contents/Resources/AgentMarks"
ditto "$ROOT_DIR/Sources/CC/AgentMarks" "$TMP_ROOT/build-bin/$MARKS"
cc_copy_bundle_resources "$ROOT_DIR" "$APP_RESOURCES" "$TMP_ROOT/build-bin"
cc_embed_sparkle "$FAKE_ROOT" "$APP_BUNDLE" "$APP_MACOS/cc"
cc_write_info_plist "$APP_BUNDLE/Contents/Info.plist" 1.2.3
INFO_PLIST="$APP_BUNDLE/Contents/Info.plist"
plutil -lint "$INFO_PLIST" >/dev/null
test "$(plutil -extract CFBundleShortVersionString raw "$INFO_PLIST")" = 1.2.3
test "$(basename "$APP_BUNDLE")" = cc.app
test "$CC_CLI_NAME" = cc-box
test "$CC_CLI_PRODUCT_NAME" = cc-box
test "$(plutil -extract CFBundleName raw "$INFO_PLIST")" = cc:
test "$(plutil -extract CFBundleDisplayName raw "$INFO_PLIST")" = "$(basename "$APP_BUNDLE" .app)"
test "$(plutil -extract CFBundleDevelopmentRegion raw "$INFO_PLIST")" = en
for language in en ja; do
  test "$(plutil -extract CFBundleDisplayName raw "$APP_RESOURCES/$language.lproj/InfoPlist.strings")" = cc:
done
test "$(plutil -extract CFBundleExecutable raw "$INFO_PLIST")" = cc
test -n "$(plutil -extract NSDocumentsFolderUsageDescription raw "$INFO_PLIST")"
test "$(plutil -extract CFBundleIconFile raw "$INFO_PLIST")" = cc.icns
test "$(plutil -extract CFBundleIconName raw "$INFO_PLIST")" = cc
test "$(plutil -extract CFBundleIdentifier raw "$INFO_PLIST")" = work.hayashigoto.cc
test "$(plutil -extract SUFeedURL raw "$INFO_PLIST")" = "$CC_SPARKLE_FEED_URL"
test "$(plutil -extract SUPublicEDKey raw "$INFO_PLIST")" = "$CC_SPARKLE_PUBLIC_ED_KEY"
test "$(plutil -extract SUScheduledCheckInterval raw "$INFO_PLIST")" = 21600
test "$(plutil -extract SUEnableAutomaticChecks raw "$INFO_PLIST")" = true
test "$(plutil -extract CFBundleURLTypes.0.CFBundleURLSchemes.0 raw "$INFO_PLIST")" = cc
test "$(plutil -extract NSServices.0.NSMessage raw "$INFO_PLIST")" = copyToCC
test "$(plutil -extract NSServices.1.NSMessage raw "$INFO_PLIST")" = copyText
test "$(plutil -extract NSServices.1.NSMenuItem.default raw "$INFO_PLIST")" = "Copy Text"
test "$(plutil -extract NSServices.1.NSSendFileTypes.0 raw "$INFO_PLIST")" = public.plain-text
test "$(plutil -extract NSServices.1.NSRequiredContext.NSApplicationIdentifier raw "$INFO_PLIST")" = com.apple.finder
test ! -e "$APP_BUNDLE/Contents/PlugIns"
test -d "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
test -x "$APP_HELPERS/cc-box"
test ! -e "$APP_HELPERS/cc:"
cmp -s "$TMP_ROOT/$CC_CLI_PRODUCT_NAME" "$APP_HELPERS/cc-box"
test "$("$APP_HELPERS/cc-box")" = "test CLI"
test -x "$APP_RESOURCES/install_agent_tools.sh"
cmp -s "$ROOT_DIR/Assets/SettingsWordmark.svg" "$APP_RESOURCES/SettingsWordmark.svg"
cmp -s "$ROOT_DIR/Assets/FinderFolder.svg" "$APP_RESOURCES/FinderFolder.svg"
for mark in codex claude grok antigravity; do
  cmp -s "$ROOT_DIR/Sources/CC/AgentMarks/$mark.svg" "$APP_RESOURCES/$MARKS/$mark.svg"
done
cmp -s "$ROOT_DIR/THIRD_PARTY_NOTICES.md" "$APP_RESOURCES/THIRD_PARTY_NOTICES.md"
cmp -s "$ROOT_DIR/script/install_agent_tools.sh" "$APP_RESOURCES/install_agent_tools.sh"
cmp -s "$ROOT_DIR/skills/cc-box/SKILL.md" "$APP_RESOURCES/skills/cc-box/SKILL.md"

unset CC_CODESIGN_IDENTITY
export TEST_SIGNING_CERT=BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB
if cc_configure_signing release 2>/dev/null; then
  echo "A different certificate with the same name was accepted" >&2
  exit 1
fi
unset CC_CODESIGN_IDENTITY
cc_configure_signing development
test "$CC_CODESIGN_IDENTITY" = -
cc_sign_cli_and_app "$APP_BUNDLE"
test "$(sed -n '1p' "$CC_TEST_SIGN_LOG")" = "--force --sign - $APP_HELPERS/cc-box"
test "$(sed -n '2p' "$CC_TEST_SIGN_LOG")" = "--force --sign - $APP_BUNDLE"
test "$(sed -n '3p' "$CC_TEST_SIGN_LOG")" = "--verify --deep --strict $APP_BUNDLE"
: >"$CC_TEST_SIGN_LOG"
unset CC_CODESIGN_IDENTITY
TEST_SIGNING_CERT="$CC_RELEASE_CERT"
cc_configure_signing release
test "$CC_CODESIGN_IDENTITY" = "$CC_RELEASE_CERT"
cc_sign_sparkle "$APP_BUNDLE"
cc_sign_cli_and_app "$APP_BUNDLE"
test "$(sed -n '1p' "$CC_TEST_SIGN_LOG")" = "--force --sign $CC_RELEASE_CERT $APP_HELPERS/cc-box"
test "$(sed -n '2p' "$CC_TEST_SIGN_LOG")" = "--force --sign $CC_RELEASE_CERT $APP_BUNDLE"
test "$(sed -n '4p' "$CC_TEST_SIGN_LOG")" = "--verify --strict -R $CC_RELEASE_REQUIREMENT $APP_HELPERS/cc-box"
test "$(sed -n '5p' "$CC_TEST_SIGN_LOG")" = "--verify --strict -R $CC_RELEASE_REQUIREMENT $APP_BUNDLE"
if cc_configure_signing notarized 2>/dev/null; then
  echo "Self-signed identity was accepted for notarization" >&2
  exit 1
fi
: >"$CC_TEST_SIGN_LOG"
CC_CODESIGN_IDENTITY='Developer ID Application: cc Test'
cc_configure_signing notarized
cc_sign_cli_and_app "$APP_BUNDLE"
test "$(sed -n '1p' "$CC_TEST_SIGN_LOG")" = "--force --sign $CC_CODESIGN_IDENTITY --options runtime --timestamp $APP_HELPERS/cc-box"
test "$(sed -n '2p' "$CC_TEST_SIGN_LOG")" = "--force --sign $CC_CODESIGN_IDENTITY --options runtime --timestamp $APP_BUNDLE"
if grep -q -- --entitlements "$CC_TEST_SIGN_LOG"; then
  echo "cc-box packaging must not request App Group entitlements" >&2
  exit 1
fi
APPCAST_PATH="$FAKE_ROOT/dist/appcast.xml"
APPCAST_ZIP="$TMP_ROOT/cc-macos.zip"
export CC_TEST_APPCAST_LOG="$TMP_ROOT/appcast.log"
mkdir -p "$FAKE_ROOT/dist"
printf 'test archive\n' >"$APPCAST_ZIP"
cat >"$SPARKLE_BIN_DIR/generate_appcast" <<'APPCAST'
#!/bin/bash
set -euo pipefail
cat >/dev/null
output=''
informational_versions=''
while [[ "$#" -gt 0 ]]; do
  if [[ "$1" == --informational-update-versions ]]; then
    informational_versions="$2"
    shift 2
    continue
  fi
  if [[ "$1" == -o ]]; then
    output="$2"
    break
  fi
  shift
done
[[ -n "$output" ]]
[[ "$informational_versions" == '<1.0.0' ]]
printf '%s\n' "$output" >>"$CC_TEST_APPCAST_LOG"
case "${CC_TEST_APPCAST_MODE:-success}" in
  fail)
    printf 'partial feed\n' >"$output"
    exit 1
    ;;
  missing)
    exit 0
    ;;
esac
# Match Sparkle's behavior: an existing feed retains its old CPU requirements.
[[ ! -f "$output" ]] || exit 0
printf '<rss><title>Universal</title></rss>\n' >"$output"
APPCAST
chmod +x "$SPARKLE_BIN_DIR/generate_appcast"

write_stale_appcast() {
  printf '<rss><hardwareRequirements>arm64</hardwareRequirements></rss>\n' >"$APPCAST_PATH"
}

# A rebuild of the same version must replace, rather than reuse, the old feed.
write_stale_appcast
SPARKLE_ED_PRIVATE_KEY=test-dummy-key cc_write_appcast \
  "$FAKE_ROOT" "$APPCAST_ZIP" 'https://example.invalid/releases/v1.0.0/'
grep -q '<title>Universal</title>' "$APPCAST_PATH"
if grep -q hardwareRequirements "$APPCAST_PATH"; then
  echo 'Appcast retained stale CPU requirements' >&2
  exit 1
fi
test "$(wc -l <"$CC_TEST_APPCAST_LOG")" -eq 1

# Missing keys must remove a stale feed without invoking the generator.
write_stale_appcast
CC_SPARKLE_KEY_FILE= SPARKLE_ED_PRIVATE_KEY= cc_write_appcast \
  "$FAKE_ROOT" "$APPCAST_ZIP" 'https://example.invalid/releases/v1.0.0/' 2>/dev/null
test ! -e "$APPCAST_PATH"
test "$(wc -l <"$CC_TEST_APPCAST_LOG")" -eq 1

# Failed generation, including partial output, must not leave a publishable feed.
write_stale_appcast
if SPARKLE_ED_PRIVATE_KEY=test-dummy-key CC_TEST_APPCAST_MODE=fail \
    cc_write_appcast "$FAKE_ROOT" "$APPCAST_ZIP" \
    'https://example.invalid/releases/v1.0.0/'; then
  echo 'Appcast generation failure was accepted' >&2
  exit 1
fi
test ! -e "$APPCAST_PATH"

# An exit-zero generator that writes no feed is also a failed generation.
write_stale_appcast
if SPARKLE_ED_PRIVATE_KEY=test-dummy-key CC_TEST_APPCAST_MODE=missing \
    cc_write_appcast "$FAKE_ROOT" "$APPCAST_ZIP" \
    'https://example.invalid/releases/v1.0.0/' 2>/dev/null; then
  echo 'Missing appcast output was accepted' >&2
  exit 1
fi
test ! -e "$APPCAST_PATH"
test "$(wc -l <"$CC_TEST_APPCAST_LOG")" -eq 3

# Exercise the build/run script with isolated process and build tools.
mkdir -p "$FAKE_ROOT/script" "$FAKE_ROOT/Assets" "$FAKE_ROOT/skills" "$TMP_ROOT/build-bin"
for script in app_bundle.sh layout_dmg.sh sparkle.sh version.sh build_and_run.sh install_agent_tools.sh; do
  cp "$ROOT_DIR/script/$script" "$FAKE_ROOT/script/$script"
done
cp "$ROOT_DIR/Assets/"{MenuBarTemplate,SettingsWordmark,FinderFolder}.svg "$FAKE_ROOT/Assets/"
ditto "$ROOT_DIR/Assets/cc.icon" "$FAKE_ROOT/Assets/cc.icon"
cp "$ROOT_DIR/LICENSE" "$ROOT_DIR/THIRD_PARTY_NOTICES.md" "$FAKE_ROOT/"
ditto "$ROOT_DIR/skills/cc-box" "$FAKE_ROOT/skills/cc-box"
cp "$APP_MACOS/cc" "$TMP_ROOT/build-bin/cc"
cp "$APP_HELPERS/cc-box" "$TMP_ROOT/build-bin/cc-box"
ditto "$APP_BUNDLE" "$FAKE_ROOT/dist/cc.app"
INSTALLED_APP="$TMP_ROOT/Existing Applications/cc.app"
ditto "$APP_BUNDLE" "$INSTALLED_APP"
export CC_TEST_BUILD_BIN="$TMP_ROOT/build-bin"
export CC_TEST_PS_LIST="$TMP_ROOT/process-list"
export CC_TEST_PS_AFTER_OPEN="$TMP_ROOT/process-list-after-open"
export CC_TEST_KILL_LOG="$TMP_ROOT/killed-pids"
cat >"$FAKE_BIN/swift" <<'SWIFT'
#!/bin/bash
if [[ "$1" == - ]]; then
  cat >/dev/null
  printf 'test background\n' >"$2"
  exit 0
fi
[[ "$1" == build ]] || exit 1
for argument in "$@"; do
  if [[ "$argument" == --show-bin-path ]]; then
    printf '%s\n' "$CC_TEST_BUILD_BIN"
  fi
done
SWIFT
cat >"$FAKE_BIN/ps" <<'PS'
#!/bin/bash
[[ "$*" == '-axww -o pid=,comm=' ]] || exit 1
cat "$CC_TEST_PS_LIST"
PS
cat >"$TMP_ROOT/process-test-env.sh" <<'ENV'
kill() { printf '%s\n' "$*" >>"$CC_TEST_KILL_LOG"; }
pkill() { printf 'unscoped pkill\n' >>"$CC_TEST_KILL_LOG"; return 1; }
pgrep() { printf 'unscoped pgrep\n' >>"$CC_TEST_KILL_LOG"; return 0; }
function /usr/bin/open() { cat "$CC_TEST_PS_AFTER_OPEN" >"$CC_TEST_PS_LIST"; }
ENV
chmod +x "$FAKE_BIN/swift" "$FAKE_BIN/ps"
BUILD_APP_EXECUTABLE="$FAKE_ROOT/dist/cc.app/Contents/MacOS/cc"

write_running_processes() {
  printf ' 201 %s\n 202 %s\n 203 /usr/bin/cc\n 204 %s-worker\n 205 %s\n invalid %s\n' \
    "$BUILD_APP_EXECUTABLE" "$INSTALLED_APP/Contents/MacOS/cc" \
    "$BUILD_APP_EXECUTABLE" "$TMP_ROOT/Other.app/Contents/MacOS/cc" \
    "$BUILD_APP_EXECUTABLE" >"$CC_TEST_PS_LIST"
  : >"$CC_TEST_KILL_LOG"
}

run_build_verify() {
  BASH_ENV="$TMP_ROOT/process-test-env.sh" CC_INSTALL_APP="$INSTALLED_APP" \
    CC_CODESIGN_IDENTITY=- CC_VERSION=1.2.3 \
    "$FAKE_ROOT/script/build_and_run.sh" --verify >"$TMP_ROOT/build-run.log" 2>&1
}

# Only actual app paths stop; the started build's exact path satisfies verify.
write_running_processes
printf ' 301 %s\n 302 /usr/bin/cc\n' "$BUILD_APP_EXECUTABLE" >"$CC_TEST_PS_AFTER_OPEN"
run_build_verify || { cat "$TMP_ROOT/build-run.log" >&2; exit 1; }
test "$(cat "$CC_TEST_KILL_LOG")" = $'201\n202'

# A compiler or a different cc app cannot satisfy the launch verification.
write_running_processes
printf ' 302 /usr/bin/cc\n 303 %s\n' "$TMP_ROOT/Other.app/Contents/MacOS/cc" >"$CC_TEST_PS_AFTER_OPEN"
if run_build_verify; then
  echo 'An unrelated cc process satisfied build launch verification' >&2
  exit 1
fi
test "$(cat "$CC_TEST_KILL_LOG")" = $'201\n202'

# A same-named installed app with another bundle ID must remain running.
plutil -replace CFBundleIdentifier -string example.unrelated.app "$INSTALLED_APP/Contents/Info.plist"
write_running_processes
printf ' 301 %s\n' "$BUILD_APP_EXECUTABLE" >"$CC_TEST_PS_AFTER_OPEN"
run_build_verify || { cat "$TMP_ROOT/build-run.log" >&2; exit 1; }
test "$(cat "$CC_TEST_KILL_LOG")" = 201

# The same isolated project exercises detach retries without mounting a volume.
cp "$ROOT_DIR/script/package.sh" "$FAKE_ROOT/script/package.sh"
cat >"$FAKE_BIN/mktemp" <<'MKTEMP'
#!/bin/bash
if [[ "$*" == *cc-package.XXXXXX* ]]; then
  exec /usr/bin/mktemp -d "$CC_TEST_DMG_STATE/cc-package.XXXXXX"
fi
exec /usr/bin/mktemp "$@"
MKTEMP
cat >"$FAKE_BIN/hdiutil" <<'HDIUTIL'
#!/bin/bash
set -euo pipefail
printf '%s\n' "$*" >>"$CC_TEST_DMG_STATE/commands"
case "$1" in
  create)
    image="${@: -1}"
    printf '%s\n' "$(dirname "$image")" >"$CC_TEST_DMG_STATE/staging-dir"
    while [[ "$#" -gt 0 ]]; do
      if [[ "$1" == -srcfolder ]]; then
        printf '%s\n' "$2" >"$CC_TEST_DMG_STATE/image-source"
        break
      fi
      shift
    done
    : >"$image"
    ;;
  attach)
    while [[ "$#" -gt 0 && "$1" != -mountpoint ]]; do shift; done
    mount="$2"
    ditto "$(cat "$CC_TEST_DMG_STATE/image-source")" "$mount"
    printf '%s\n' "$mount" >"$CC_TEST_DMG_STATE/mount-dir"
    printf '1\n' >"$CC_TEST_DMG_STATE/mounted"
    printf '0\n' >"$CC_TEST_DMG_STATE/attempts"
    ;;
  detach)
    [[ "$#" == 2 && "$2" == "$(cat "$CC_TEST_DMG_STATE/mount-dir")" ]]
    attempt=$(( $(cat "$CC_TEST_DMG_STATE/attempts") + 1 ))
    printf '%s\n' "$attempt" >"$CC_TEST_DMG_STATE/attempts"
    if [[ "$CC_TEST_DMG_MODE" == persistent ]] || (( attempt < 3 )); then
      printf 'hdiutil: Resource busy\n' >&2
      exit 1
    fi
    printf '0\n' >"$CC_TEST_DMG_STATE/mounted"
    ;;
  convert)
    while [[ "$#" -gt 0 && "$1" != -o ]]; do shift; done
    : >"$2"
    ;;
  verify) ;;
  *) exit 1 ;;
esac
HDIUTIL
cat >"$FAKE_BIN/osascript" <<'OSASCRIPT'
#!/bin/bash
cat >/dev/null
if [[ "$CC_TEST_DMG_MODE" == cleanup ]]; then exit 73; fi
test -s "$2/.background/background.png" || exit 1
if [[ "$CC_TEST_DMG_MODE" == missing-layout ]]; then exit 0; fi
printf 'background.png' >"$2/.DS_Store"
OSASCRIPT
cat >"$FAKE_BIN/sleep" <<'SLEEP'
#!/bin/bash
printf '%s\n' "$*" >>"$CC_TEST_DMG_STATE/sleeps"
SLEEP
printf '#!/bin/bash\nexit 0\n' >"$FAKE_BIN/sync"
chmod +x "$FAKE_BIN/mktemp" "$FAKE_BIN/hdiutil" "$FAKE_BIN/osascript" "$FAKE_BIN/sleep" "$FAKE_BIN/sync"

for mode in transient persistent cleanup missing-layout; do
  export CC_TEST_DMG_STATE="$TMP_ROOT/dmg-$mode" CC_TEST_DMG_MODE="$mode"
  mkdir "$CC_TEST_DMG_STATE"
  package_status=0
  CC_VERSION=0.0.0 CC_CODESIGN_IDENTITY=- CC_NOTARIZE=0 \
    bash "$FAKE_ROOT/script/package.sh" >"$CC_TEST_DMG_STATE/package.log" 2>&1 || package_status=$?
  staging="$(cat "$CC_TEST_DMG_STATE/staging-dir")"
  mount="$(cat "$CC_TEST_DMG_STATE/mount-dir")"
  case "$mode" in
    transient)
      test "$package_status" -eq 0
      test "$(grep -c '^detach ' "$CC_TEST_DMG_STATE/commands")" -eq 6
      test "$(wc -l <"$CC_TEST_DMG_STATE/sleeps")" -eq 4
      test "$(cat "$CC_TEST_DMG_STATE/mounted")" = 0
      test ! -e "$staging"
      ;;
    persistent)
      test "$package_status" -eq 1
      test "$(grep -c '^detach ' "$CC_TEST_DMG_STATE/commands")" -eq 5
      test "$(wc -l <"$CC_TEST_DMG_STATE/sleeps")" -eq 4
      test "$(cat "$CC_TEST_DMG_STATE/mounted")" = 1
      test -d "$staging"
      test -d "$mount/cc.app"
      grep -Fq "Preserved staging directory: $staging" "$CC_TEST_DMG_STATE/package.log"
      ;;
    cleanup)
      test "$package_status" -eq 73
      test "$(grep -c '^detach ' "$CC_TEST_DMG_STATE/commands")" -eq 3
      test "$(wc -l <"$CC_TEST_DMG_STATE/sleeps")" -eq 2
      test "$(cat "$CC_TEST_DMG_STATE/mounted")" = 0
      test ! -e "$staging"
      ;;
    missing-layout)
      test "$package_status" -eq 1
      grep -Fq 'Finder did not save' "$CC_TEST_DMG_STATE/package.log"
      test "$(grep -c '^convert ' "$CC_TEST_DMG_STATE/commands")" -eq 0
      test "$(cat "$CC_TEST_DMG_STATE/mounted")" = 0
      test ! -e "$staging"
      continue
      ;;
  esac
  test -z "$(grep -v '^2$' "$CC_TEST_DMG_STATE/sleeps")"
done
cp "$ROOT_DIR/Makefile" "$FAKE_ROOT/"
cat >"$FAKE_BIN/git" <<'GIT'
#!/bin/bash
case "$*" in
  'rev-parse HEAD') echo fixture-revision ;;
  'status --porcelain') echo "${TEST_DIRTY:-}" ;;
  'ls-remote origin refs/heads/main') echo fixture-revision ;;
  *) exit 1 ;;
esac
GIT
cat >"$FAKE_BIN/gh" <<'GH'
#!/bin/bash
printf '%s\n' "$*" >"$CC_TEST_UPLOAD"
GH
cat >"$FAKE_ROOT/script/package.sh" <<'PACKAGE'
#!/bin/bash
[[ "$CC_VERSION" == 1.2.3 && "$CC_UNIVERSAL" == 1 ]] || exit 1
exit "${TEST_PACKAGE_STATUS:-0}"
PACKAGE
chmod +x "$FAKE_BIN/git" "$FAKE_BIN/gh" "$FAKE_ROOT/script/package.sh"
export CC_TEST_UPLOAD="$TMP_ROOT/upload"
(
  cd "$FAKE_ROOT"
  [[ "$(command -v gh)" == "$FAKE_BIN/gh" && "$(command -v git)" == "$FAKE_BIN/git" ]]
  if TEST_PACKAGE_STATUS=1 make release VERSION=v1.2.3 >/dev/null 2>&1; then exit 1; fi
  if TEST_DIRTY=changed make release VERSION=v1.2.3 >/dev/null 2>&1; then exit 1; fi
  test ! -e "$CC_TEST_UPLOAD"
  make release VERSION=v1.2.3
  grep -Fqx 'release create v1.2.3 --draft --target fixture-revision --title v1.2.3 --notes cc: for macOS. dist/cc-macos.dmg dist/cc-macos.zip dist/appcast.xml' "$CC_TEST_UPLOAD"
)
printf 'App bundle resources, signing order, and appcast regression checks passed.\n'
