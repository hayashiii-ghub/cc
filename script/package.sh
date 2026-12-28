#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/script/app_bundle.sh"
source "$ROOT_DIR/script/sparkle.sh"
source "$ROOT_DIR/script/version.sh"

APP_BUNDLE_NAME="$CC_APP_BUNDLE_NAME"
APP_EXECUTABLE_NAME="$CC_EXECUTABLE_NAME"
APP_VERSION="$(resolve_cc_version "$ROOT_DIR")"
ARTIFACT_BASENAME="cc-macos"
DIST_DIR="$ROOT_DIR/dist"
DIST_PACKAGE_DIR="$DIST_DIR/package"
STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cc-package.XXXXXX")"
PACKAGE_DIR="$STAGING_DIR/package"
DMG_STAGING_DIR="$STAGING_DIR/dmg"
DMG_MOUNT_DIR="$STAGING_DIR/dmg-mount"
DMG_RW_PATH="$STAGING_DIR/$APP_BUNDLE_NAME-rw.dmg"
DMG_BACKGROUND_DIR="$DMG_STAGING_DIR/.background"
DMG_BACKGROUND_PATH="$DMG_BACKGROUND_DIR/background.png"
APP_BUNDLE="$PACKAGE_DIR/$APP_BUNDLE_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_RESOURCES="$APP_CONTENTS/Resources"
APP_BINARY="$APP_MACOS/$APP_EXECUTABLE_NAME"
INFO_PLIST="$APP_CONTENTS/Info.plist"
ZIP_PATH="$DIST_DIR/$ARTIFACT_BASENAME.zip"
DMG_PATH="$DIST_DIR/$ARTIFACT_BASENAME.dmg"
SWIFTPM_CACHE_DIR="$ROOT_DIR/.build/cache"
VALIDATION_DIR="$STAGING_DIR/validation"
NOTARY_APP_ZIP_PATH="$STAGING_DIR/$APP_BUNDLE_NAME-notary.zip"
CC_NOTARIZE="${CC_NOTARIZE:-0}"
CC_NOTARY_KEYCHAIN_PROFILE="${CC_NOTARY_KEYCHAIN_PROFILE:-}"
CC_NOTARY_KEY_PATH="${CC_NOTARY_KEY_PATH:-}"
CC_NOTARY_KEY_ID="${CC_NOTARY_KEY_ID:-}"
CC_NOTARY_ISSUER_ID="${CC_NOTARY_ISSUER_ID:-}"
DMG_MOUNTED=0
DMG_DETACH_FAILED=0

detach_dmg() {
  local attempt
  for attempt in 1 2 3 4 5; do
    if hdiutil detach "$DMG_MOUNT_DIR" >/dev/null; then
      DMG_MOUNTED=0
      DMG_DETACH_FAILED=0
      return 0
    fi
    if (( attempt < 5 )); then
      sleep 2
    fi
  done
  DMG_DETACH_FAILED=1
  return 1
}

cleanup() {
  local exit_status=$?
  if (( DMG_MOUNTED )); then
    if (( DMG_DETACH_FAILED )) || ! detach_dmg; then
      printf 'Disk image is still mounted. Preserved staging directory: %s\n' "$STAGING_DIR" >&2
      if (( exit_status == 0 )); then
        exit_status=1
      fi
      exit "$exit_status"
    fi
  fi
  rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$ROOT_DIR/.build/module-cache}"

cd "$ROOT_DIR"

if [[ "$CC_NOTARIZE" == 1 || "$CC_NOTARIZE" == true ]]; then
  cc_configure_signing notarized
elif [[ "$APP_VERSION" == 0.0.0 ]]; then
  cc_configure_signing development
else
  cc_configure_signing release
fi

sign_app() {
  local app="$1"
  xattr -cr "$app" 2>/dev/null || true
  cc_sign_sparkle "$app"
  cc_sign_cli_and_app "$app"
}

sign_disk_image() {
  local dmg="$1"

  if [[ "$CC_CODESIGN_IDENTITY" == "-" ]]; then
    return
  fi

  if [[ "$CC_CODESIGN_IDENTITY" == "$CC_RELEASE_CERT" ]]; then
    codesign --force --sign "$CC_CODESIGN_IDENTITY" "$dmg"
    codesign --verify -R "$CC_RELEASE_REQUIREMENT" "$dmg"
  else
    codesign --force --sign "$CC_CODESIGN_IDENTITY" --timestamp "$dmg"
  fi
  codesign --verify --verbose "$dmg"
}

notary_submit() {
  local artifact="$1"
  local -a args=()

  if [[ -n "$CC_NOTARY_KEYCHAIN_PROFILE" ]]; then
    args=(--keychain-profile "$CC_NOTARY_KEYCHAIN_PROFILE")
  elif [[ -n "$CC_NOTARY_KEY_PATH" \
      && -n "$CC_NOTARY_KEY_ID" \
      && -n "$CC_NOTARY_ISSUER_ID" ]]; then
    args=(
      --key "$CC_NOTARY_KEY_PATH"
      --key-id "$CC_NOTARY_KEY_ID"
      --issuer "$CC_NOTARY_ISSUER_ID"
    )
  else
    echo "Missing notarization credentials" >&2
    echo "Set CC_NOTARY_KEY_PATH, CC_NOTARY_KEY_ID, and CC_NOTARY_ISSUER_ID." >&2
    return 2
  fi

  xcrun notarytool submit "$artifact" "${args[@]}" --wait --timeout 30m
}

notarize_app_bundle() {
  local app="$1"

  if [[ "$CC_CODESIGN_IDENTITY" == "-" ]]; then
    echo "CC_NOTARIZE=1 requires a Developer ID signing identity." >&2
    return 2
  fi

  ditto -c -k --keepParent "$app" "$NOTARY_APP_ZIP_PATH"
  notary_submit "$NOTARY_APP_ZIP_PATH"
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
}

notarize_disk_image() {
  local dmg="$1"

  notary_submit "$dmg"
  xcrun stapler staple "$dmg"
  xcrun stapler validate "$dmg"
}

DEVELOPER_DIR_PATH="$(xcode-select -p 2>/dev/null || true)"
XCBUILD_PATH="$(dirname "$DEVELOPER_DIR_PATH")/SharedFrameworks/XCBuild.framework/Versions/A/Support/xcbuild"
SWBUILD_PATH="$(dirname "$DEVELOPER_DIR_PATH")/SharedFrameworks/SwiftBuild.framework/Versions/A/Support/swbuild"
UNIVERSAL_MODE="${CC_UNIVERSAL:-auto}"

if [[ "$UNIVERSAL_MODE" == "1" || "$UNIVERSAL_MODE" == "true" ]]; then
  SWIFT_BUILD_FLAGS=(-c release --arch arm64 --arch x86_64 --cache-path "$SWIFTPM_CACHE_DIR")
  BUILD_KIND="universal"
elif [[ -x "$XCBUILD_PATH" || -x "$SWBUILD_PATH" ]]; then
  SWIFT_BUILD_FLAGS=(-c release --arch arm64 --arch x86_64 --cache-path "$SWIFTPM_CACHE_DIR")
  BUILD_KIND="universal"
else
  SWIFT_BUILD_FLAGS=(-c release --cache-path "$SWIFTPM_CACHE_DIR")
  BUILD_KIND="host-architecture"
fi

echo "Building $BUILD_KIND release..."
swift build "${SWIFT_BUILD_FLAGS[@]}"
BUILD_BIN_DIR="$(swift build "${SWIFT_BUILD_FLAGS[@]}" --show-bin-path)"
BUILD_BINARY="$BUILD_BIN_DIR/$APP_EXECUTABLE_NAME"

rm -rf "$DIST_PACKAGE_DIR" "$ZIP_PATH" "$DMG_PATH"
mkdir -p "$APP_MACOS" "$APP_RESOURCES"
cp "$BUILD_BINARY" "$APP_BINARY"
cc_copy_bundle_resources "$ROOT_DIR" "$APP_RESOURCES" "$BUILD_BIN_DIR"
chmod +x "$APP_BINARY"
cc_embed_sparkle "$ROOT_DIR" "$APP_BUNDLE" "$APP_BINARY"
cc_embed_cli "$APP_BUNDLE" "$BUILD_BIN_DIR/$CC_CLI_PRODUCT_NAME"

cc_write_info_plist "$INFO_PLIST" "$APP_VERSION"

# Strip Finder/resource metadata before signing so strict validation and
# distribution zips do not contain AppleDouble files or disallowed xattrs.
sign_app "$APP_BUNDLE"

mkdir -p "$DIST_PACKAGE_DIR"
COPYFILE_DISABLE=1 ditto --norsrc --noextattr --noqtn --noacl \
  "$APP_BUNDLE" "$DIST_PACKAGE_DIR/$APP_BUNDLE_NAME.app"
sign_app "$DIST_PACKAGE_DIR/$APP_BUNDLE_NAME.app"

if [[ "$CC_NOTARIZE" == "1" || "$CC_NOTARIZE" == "true" ]]; then
  notarize_app_bundle "$DIST_PACKAGE_DIR/$APP_BUNDLE_NAME.app"
fi

mkdir -p "$DIST_DIR"
COPYFILE_DISABLE=1 ditto -c -k --keepParent --norsrc --noextattr --noqtn --noacl \
  "$DIST_PACKAGE_DIR/$APP_BUNDLE_NAME.app" "$ZIP_PATH"
mkdir -p "$VALIDATION_DIR"
ditto -x -k "$ZIP_PATH" "$VALIDATION_DIR"
cc_verify_bundle "$VALIDATION_DIR/$APP_BUNDLE_NAME.app"

mkdir -p "$DMG_STAGING_DIR"
COPYFILE_DISABLE=1 ditto --norsrc --noextattr --noqtn --noacl \
  "$DIST_PACKAGE_DIR/$APP_BUNDLE_NAME.app" "$DMG_STAGING_DIR/$APP_BUNDLE_NAME.app"
cc_verify_bundle "$DMG_STAGING_DIR/$APP_BUNDLE_NAME.app"
ln -s /Applications "$DMG_STAGING_DIR/Applications"
mkdir -p "$DMG_BACKGROUND_DIR"
swift - "$DMG_BACKGROUND_PATH" <<'SWIFT'
import AppKit

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let canvasSize = NSSize(width: 580, height: 320)
let image = NSImage(size: canvasSize)

image.lockFocus()
NSColor.clear.setFill()
NSRect(origin: .zero, size: canvasSize).fill()

let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center

let attributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 54, weight: .semibold),
    .foregroundColor: NSColor.tertiaryLabelColor,
    .paragraphStyle: paragraph
]

NSAttributedString(string: ">", attributes: attributes)
    .draw(in: NSRect(x: 0, y: 126, width: canvasSize.width, height: 72))

image.unlockFocus()

guard
    let tiffData = image.tiffRepresentation,
    let bitmap = NSBitmapImageRep(data: tiffData),
    let pngData = bitmap.representation(using: .png, properties: [:])
else {
    exit(1)
}

try pngData.write(to: outputURL)
SWIFT

hdiutil create \
  -volname "$APP_BUNDLE_NAME" \
  -srcfolder "$DMG_STAGING_DIR" \
  -fs HFS+ \
  -format UDRW \
  -ov \
  "$DMG_RW_PATH"

mkdir -p "$DMG_MOUNT_DIR"
# An attach can fail after mounting; cleanup must detach before deleting staging.
DMG_MOUNTED=1
hdiutil attach -readwrite -noverify -noautoopen -mountpoint "$DMG_MOUNT_DIR" "$DMG_RW_PATH" >/dev/null

osascript <<APPLESCRIPT
tell application "Finder"
  set dmgFolderAlias to POSIX file "$DMG_MOUNT_DIR" as alias
  set backgroundImageAlias to POSIX file "$DMG_MOUNT_DIR/.background/background.png" as alias
  tell folder dmgFolderAlias
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {120, 120, 700, 440}
    set icon size of icon view options of container window to 96
    set text size of icon view options of container window to 16
    set background picture of icon view options of container window to backgroundImageAlias
    set position of item "$APP_BUNDLE_NAME.app" to {180, 150}
    set position of item "Applications" to {420, 150}
    update without registering applications
    close container window
  end tell
end tell
APPLESCRIPT

sync
detach_dmg

hdiutil convert "$DMG_RW_PATH" \
  -format UDZO \
  -imagekey zlib-level=9 \
  -o "$DMG_PATH"
sign_disk_image "$DMG_PATH"
if [[ "$CC_NOTARIZE" == "1" || "$CC_NOTARIZE" == "true" ]]; then
  notarize_disk_image "$DMG_PATH"
fi
hdiutil verify "$DMG_PATH"

DMG_MOUNTED=1
hdiutil attach -nobrowse -readonly -mountpoint "$DMG_MOUNT_DIR" "$DMG_PATH" >/dev/null
test -d "$DMG_MOUNT_DIR/$APP_BUNDLE_NAME.app"
test -L "$DMG_MOUNT_DIR/Applications"
cc_verify_bundle "$DMG_MOUNT_DIR/$APP_BUNDLE_NAME.app"
if [[ "$CC_NOTARIZE" == "1" || "$CC_NOTARIZE" == "true" ]]; then
  xcrun stapler validate "$DMG_MOUNT_DIR/$APP_BUNDLE_NAME.app"
fi
detach_dmg

if [[ "$APP_VERSION" != "0.0.0" ]]; then
  prefix="${CC_DOWNLOAD_URL_PREFIX:-$CC_RELEASES_URL/download/v$APP_VERSION/}"
  cc_write_appcast "$ROOT_DIR" "$ZIP_PATH" "$prefix"
  swift "$ROOT_DIR/script/verify_update.swift" "$DIST_DIR/appcast.xml" "$ZIP_PATH" \
    "$CC_SPARKLE_PUBLIC_ED_KEY" "$APP_VERSION" "$prefix"
fi

echo "$ZIP_PATH"
echo "$DMG_PATH"
