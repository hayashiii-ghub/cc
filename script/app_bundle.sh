#!/usr/bin/env bash

CC_APP_NAME="cc:"
CC_APP_BUNDLE_NAME="cc"
CC_EXECUTABLE_NAME="cc"
CC_BUNDLE_ID="work.hayashigoto.cc"
CC_MIN_SYSTEM_VERSION="26.0"
CC_SPARKLE_FEED_URL="https://github.com/hayashiii-ghub/cc/releases/latest/download/appcast.xml"
CC_SPARKLE_PUBLIC_ED_KEY="RfBevuBjjY33b182nr6OCFHD3Ifgd+25deHDmpeR9ug="
CC_RELEASES_URL="https://github.com/hayashiii-ghub/cc/releases"
CC_CLI_NAME="cc-box"
CC_CLI_PRODUCT_NAME="cc-box"
CC_RELEASE_CERT="AE0F6A45B17CFFC475A97FC1D2ADCA3218FA3473"
CC_RELEASE_REQUIREMENT="=certificate leaf = H\"$CC_RELEASE_CERT\""

cc_configure_signing() {
  local mode="$1"
  if [[ -z "${CC_CODESIGN_IDENTITY:-}" ]]; then
    # -v excludes the self-signed identity even when its private key is available.
    if security find-identity -p codesigning | awk -v cert="$CC_RELEASE_CERT" '$2 == cert { found=1 } END { exit !found }'; then
      CC_CODESIGN_IDENTITY="$CC_RELEASE_CERT"
    else
      CC_CODESIGN_IDENTITY=-
    fi
  fi
  if [[ "$mode" == notarized ]]; then
    security find-identity -v -p codesigning | awk -F'"' -v identity="$CC_CODESIGN_IDENTITY" \
      '$2 ~ /^Developer ID Application:/ && ($2 == identity || index($1,identity) && length(identity) == 40) { found=1 } END { exit !found }' || {
        echo "Notarization requires an installed Developer ID Application identity." >&2
        return 1
      }
  elif [[ "$mode" == release && "$CC_CODESIGN_IDENTITY" != "$CC_RELEASE_CERT" ]]; then
    echo "Release requires the pinned nee Code Signing certificate on the signing Mac." >&2
    return 1
  elif [[ "$CC_CODESIGN_IDENTITY" == - ]]; then
    echo "Using ad-hoc signing for development only." >&2
  fi
}

cc_copy_bundle_resources() {
  local root_dir="$1"
  local resources_dir="$2"
  local bin_dir="$3"

  xcrun actool "$root_dir/Assets/cc.icon" \
    --compile "$resources_dir" \
    --platform macosx \
    --minimum-deployment-target "$CC_MIN_SYSTEM_VERSION" \
    --app-icon cc \
    --output-partial-info-plist "$resources_dir/ccIcon.plist"
  cp "$root_dir/Assets/MenuBarTemplate.svg" "$root_dir/Assets/SettingsWordmark.svg" "$resources_dir/"
  cp "$root_dir/Assets/cc.icon/Assets/Folder.svg" "$resources_dir/"
  # Finder uses the localized display name when the base name matches cc.app.
  local language
  for language in en ja; do
    mkdir -p "$resources_dir/$language.lproj"
    printf '"CFBundleDisplayName" = "%s";\n' "$CC_APP_NAME" > "$resources_dir/$language.lproj/InfoPlist.strings"
  done
  ditto "$bin_dir/cc_CC.bundle" "$resources_dir/cc_CC.bundle"
  cp "$root_dir/LICENSE" "$root_dir/THIRD_PARTY_NOTICES.md" "$resources_dir/"
  cp "$root_dir/script/install_agent_tools.sh" "$resources_dir/install_agent_tools.sh"
  chmod +x "$resources_dir/install_agent_tools.sh"
  mkdir -p "$resources_dir/skills"
  ditto "$root_dir/skills/cc-box" "$resources_dir/skills/cc-box"
}

cc_embed_cli() {
  local app_bundle="$1"
  local cli_binary="$2"
  local destination="$app_bundle/Contents/Helpers/$CC_CLI_NAME"

  if [[ ! -x "$cli_binary" ]]; then
    echo "cc-box executable not found at $cli_binary" >&2
    return 1
  fi
  mkdir -p "$app_bundle/Contents/Helpers"
  cp "$cli_binary" "$destination"
  chmod +x "$destination"
}

cc_sign_cli_and_app() {
  local app_bundle="$1"
  local identity="${CC_CODESIGN_IDENTITY:--}"
  local -a codesign_args=(--force --sign "$identity")

  if [[ "$identity" != "-" && "$identity" != "$CC_RELEASE_CERT" ]]; then
    codesign_args+=(--options runtime --timestamp)
  fi
  codesign "${codesign_args[@]}" "$app_bundle/Contents/Helpers/$CC_CLI_NAME"
  codesign "${codesign_args[@]}" "$app_bundle"
  cc_verify_bundle "$app_bundle"
}

cc_verify_bundle() {
  local app_bundle="$1"
  codesign --verify --deep --strict "$app_bundle"
  if [[ "${CC_CODESIGN_IDENTITY:-}" == "$CC_RELEASE_CERT" ]]; then
    codesign --verify --strict -R "$CC_RELEASE_REQUIREMENT" "$app_bundle/Contents/Helpers/$CC_CLI_NAME"
    codesign --verify --strict -R "$CC_RELEASE_REQUIREMENT" "$app_bundle"
  fi
}

cc_write_info_plist() {
  local info_plist="$1"
  local app_version="$2"

  cat >"$info_plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>$CC_EXECUTABLE_NAME</string>
  <key>CFBundleIdentifier</key>
  <string>$CC_BUNDLE_ID</string>
  <key>CFBundleName</key>
  <string>$CC_APP_NAME</string>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>$CC_APP_BUNDLE_NAME</string>
  <key>CFBundleIconFile</key>
  <string>cc.icns</string>
  <key>CFBundleIconName</key>
  <string>cc</string>
  <key>CFBundleShortVersionString</key>
  <string>$app_version</string>
  <key>CFBundleVersion</key>
  <string>$app_version</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>LSMinimumSystemVersion</key>
  <string>$CC_MIN_SYSTEM_VERSION</string>
  <key>SUFeedURL</key>
  <string>$CC_SPARKLE_FEED_URL</string>
  <key>SUPublicEDKey</key>
  <string>$CC_SPARKLE_PUBLIC_ED_KEY</string>
  <key>SUEnableAutomaticChecks</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSAppleEventsUsageDescription</key>
  <string>cc: uses Finder access to copy selected files to your cc: folder or copy text from Snippets.</string>
  <key>NSDocumentsFolderUsageDescription</key>
  <string>cc: uses your cc folder in Documents to copy files and show how many items are ready to share.</string>
  <key>NSServices</key>
  <array>
    <dict>
      <key>NSMenuItem</key>
      <dict><key>default</key><string>Copy to cc:</string></dict>
      <key>NSMessage</key><string>copyToCC</string>
      <key>NSPortName</key><string>$CC_APP_NAME</string>
      <key>NSSendTypes</key>
      <array><string>public.file-url</string><string>NSFilenamesPboardType</string></array>
      <key>NSRequiredContext</key><dict/>
    </dict>
    <dict>
      <key>NSMenuItem</key>
      <dict><key>default</key><string>Copy Text</string></dict>
      <key>NSMessage</key><string>copyText</string>
      <key>NSPortName</key><string>$CC_APP_NAME</string>
      <key>NSSendFileTypes</key>
      <array><string>public.plain-text</string><string>net.daringfireball.markdown</string></array>
      <key>NSRequiredContext</key>
      <dict><key>NSApplicationIdentifier</key><string>com.apple.finder</string></dict>
    </dict>
  </array>
  <key>LSUIElement</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key>
      <string>$CC_BUNDLE_ID</string>
      <key>CFBundleURLSchemes</key>
      <array><string>cc</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST
}
