#!/bin/zsh
# Builds the release binary and assembles a self-contained, runnable
# UltraFinder.app bundle (ad-hoc signed) in the repository root.
#
#   Scripts/build_app.sh            # -> ./UltraFinder.app
#   Scripts/build_app.sh /Applications
#
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="${1:-$ROOT}"
APP="$OUT_DIR/UltraFinder.app"
CONFIG="release"
BUNDLE_ID="com.ultrafinder.app"
# Version and build number are overridable so Scripts/make_release.sh and CI
# can stamp a release without editing this script. Sparkle compares
# CFBundleVersion first, so BUILD_NUMBER must increase on every release.
VERSION="${UF_VERSION:-1.0.0}"
BUILD_NUMBER="${UF_BUILD:-1}"

# Sparkle: feed is the appcast.xml asset attached to the latest GitHub
# release; each release's enclosure is its versioned release zip.
SU_FEED_URL="${UF_FEED_URL:-https://github.com/ossacodes/UltraFinder/releases/latest/download/appcast.xml}"
SUPUBLIC_ED_KEY="${UF_SUPUBLIC_ED_KEY:-}"
if [[ -z "$SUPUBLIC_ED_KEY" && -f "$ROOT/SparklePublicKey.txt" ]]; then
  SUPUBLIC_ED_KEY="$(tr -d ' \n\r\t' < "$ROOT/SparklePublicKey.txt")"
fi

cd "$ROOT"

echo "▸ Building UltraFinder ($CONFIG)…"
# Always build against the macOS SDK explicitly: a plain `swift build` on some
# machines resolves the iPhoneOS SDK first.
xcrun --sdk macosx swift build -c "$CONFIG"
BIN_DIR="$(xcrun --sdk macosx swift build -c "$CONFIG" --show-bin-path)"
BIN="$BIN_DIR/UltraFinder"
[[ -x "$BIN" ]] || { echo "error: binary not found at $BIN" >&2; exit 1; }

ICON="$ROOT/Assets/AppIcon.icns"
if [[ ! -f "$ICON" ]]; then
  echo "▸ Assets/AppIcon.icns missing — generating…"
  python3 "$ROOT/Tools/generate_icon.py"
fi

echo "▸ Assembling $APP…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN" "$APP/Contents/MacOS/UltraFinder"
chmod +x "$APP/Contents/MacOS/UltraFinder"
cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"

# Embed Sparkle.framework (SwiftPM does not copy binary-target frameworks
# into hand-assembled bundles) and make @rpath resolve to Contents/Frameworks.
SPARKLE_FW="$(find "$ROOT/.build/artifacts" -path '*Sparkle.xcframework/macos-*' -name 'Sparkle.framework' -type d 2>/dev/null | head -1)"
if [[ -z "$SPARKLE_FW" ]]; then
  SPARKLE_FW="$(find "$BIN_DIR" -maxdepth 1 -name 'Sparkle.framework' -type d 2>/dev/null | head -1)"
fi
if [[ -n "$SPARKLE_FW" && -d "$SPARKLE_FW" ]]; then
  echo "▸ Embedding Sparkle.framework…"
  mkdir -p "$APP/Contents/Frameworks"
  cp -R "$SPARKLE_FW" "$APP/Contents/Frameworks/Sparkle.framework"
  if ! otool -l "$APP/Contents/MacOS/UltraFinder" | grep -q '@executable_path/../Frameworks'; then
    install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/UltraFinder"
  fi
else
  echo "warning: Sparkle.framework not found under .build — app will fail to launch (dyld)" >&2
fi

SU_PLIST=""
if [[ -n "$SUPUBLIC_ED_KEY" ]]; then
  SU_PLIST="    <key>SUFeedURL</key>
    <string>$SU_FEED_URL</string>
    <key>SUPublicEDKey</key>
    <string>$SUPUBLIC_ED_KEY</string>
    <key>SUEnableAutomaticChecks</key>
    <true/>
    <key>SUScheduledCheckInterval</key>
    <integer>86400</integer>
    <key>SUAllowsAutomaticUpdates</key>
    <false/>
"
else
  echo "warning: no EdDSA public key (UF_SUPUBLIC_ED_KEY / SparklePublicKey.txt) — Sparkle keys omitted" >&2
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>UltraFinder</string>
    <key>CFBundleExecutable</key>
    <string>UltraFinder</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>UltraFinder</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSDownloadsFolderUsageDescription</key>
    <string>UltraFinder needs access to browse and manage your Downloads.</string>
    <key>NSDocumentsFolderUsageDescription</key>
    <string>UltraFinder needs access to browse and manage your Documents.</string>
    <key>NSDesktopFolderUsageDescription</key>
    <string>UltraFinder needs access to browse and manage your Desktop.</string>
    <key>NSHumanReadableCopyright</key>
    <string>UltraFinder — a native macOS file browser built with SwiftUI and AppKit.</string>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Folder</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.folder</string>
            </array>
        </dict>
    </array>
$SU_PLIST</dict>
</plist>
PLIST

printf 'APPL????' > "$APP/Contents/PkgInfo"

# Ad-hoc signature: enough to launch locally and keep Finder happy.
codesign --force --deep --sign - "$APP" >/dev/null

echo "▸ Built $APP"
echo "  bundle id : $BUNDLE_ID"
echo "  version   : $VERSION ($BUILD_NUMBER)"
echo "  executable: $(du -h "$APP/Contents/MacOS/UltraFinder" | cut -f1)"
echo
echo "Run it with:  open \"$APP\""
