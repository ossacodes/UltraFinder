#!/bin/zsh
# Builds a signed UltraFinder release zip and Sparkle appcast for a git tag.
#
#   Scripts/make_release.sh v1.0.1 [build-number]
#
# Output (Release/<tag>/):
#   archives/UltraFinder-<version>.zip     upload to the GitHub release
#   archives/*.delta                       delta updates, upload alongside
#   appcast.xml                            upload to the GitHub release (the
#                                          app's SUFeedURL is
#                                          .../releases/latest/download/appcast.xml)
#
# Environment:
#   UF_SPARKLE_KEY_FILE  EdDSA private key file
#                        (default: ~/.config/ultrafinder/sparkle-ed25519-private-key;
#                         CI passes the SPARKLE_ED_PRIVATE_KEY secret file)
#   UF_PREVIOUS_ZIPS     directory of previous full release zips; including
#                         them lets generate_appcast build delta updates
#   UF_SPARKLE_VERSION   Sparkle tools version to download (default: 2.11.0)
#
# After running, publish with:
#   gh release create $TAG Release/$TAG/archives/*.zip Release/$TAG/archives/*.delta Release/$TAG/appcast.xml \
#     --title "UltraFinder <version>" --generate-notes
# (or just push the tag and let .github/workflows/release.yml do all of it)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TAG="${1:?usage: Scripts/make_release.sh v<version> [build-number]}"
VERSION="${TAG#v}"
BUILD_NUMBER="${2:-${UF_BUILD:-$(git rev-list --count HEAD)}}"
REPO_SLUG="ossacodes/UltraFinder"
KEY_FILE="${UF_SPARKLE_KEY_FILE:-$HOME/.config/ultrafinder/sparkle-ed25519-private-key}"
SPARKLE_VERSION="${UF_SPARKLE_VERSION:-2.11.0}"
STAGE="$ROOT/Release/$TAG"
ARCHIVES="$STAGE/archives"

[[ -f "$KEY_FILE" ]] || { echo "error: Sparkle private key not found at $KEY_FILE" >&2; exit 1; }
[[ -f "$ROOT/SparklePublicKey.txt" ]] || { echo "error: SparklePublicKey.txt missing in repo root" >&2; exit 1; }

# --- Sparkle CLI tools (cached; only sign/generate steps need them) ----------
TOOLS_DIR="$ROOT/.sparkle-tools/$SPARKLE_VERSION"
if [[ ! -x "$TOOLS_DIR/bin/generate_appcast" ]]; then
  echo "▸ Downloading Sparkle $SPARKLE_VERSION tools…"
  mkdir -p "$TOOLS_DIR"
  curl -fsSL "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz" \
    | tar -xJ -C "$TOOLS_DIR"
fi
GENERATE_APPCAST="$TOOLS_DIR/bin/generate_appcast"
SIGN_UPDATE="$TOOLS_DIR/bin/sign_update"

# --- Build the app at the release version ------------------------------------
echo "▸ Building UltraFinder $VERSION ($BUILD_NUMBER)…"
rm -rf "$STAGE"
mkdir -p "$ARCHIVES"
UF_VERSION="$VERSION" UF_BUILD="$BUILD_NUMBER" "$ROOT/Scripts/build_app.sh" "$STAGE/build-out" >/dev/null
APP="$STAGE/build-out/UltraFinder.app"
[[ -d "$APP" ]] || { echo "error: built app not found at $APP" >&2; exit 1; }

# Sparkle updates are zip archives of the .app bundle (ditto preserves the
# resource fork / ownership metadata Sparkle's installer expects).
ZIP_PATH="$ARCHIVES/UltraFinder-$VERSION.zip"
echo "▸ Zipping $APP…"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP_PATH"

# Previous full zips become delta-update sources. They are not uploaded:
# their appcast items are pruned below because their download URLs live
# under their own release tags, not this one.
if [[ -n "${UF_PREVIOUS_ZIPS:-}" && -d "${UF_PREVIOUS_ZIPS}" ]]; then
  echo "▸ Staging previous release zips from $UF_PREVIOUS_ZIPS for delta updates…"
  cp "$UF_PREVIOUS_ZIPS"/*.zip "$ARCHIVES/" 2>/dev/null || true
fi

# --- Appcast (signed; includes delta enclosures when previous zips staged) ---
echo "▸ Generating signed appcast…"
"$GENERATE_APPCAST" \
  --ed-key-file "$KEY_FILE" \
  --download-url-prefix "https://github.com/$REPO_SLUG/releases/download/$TAG/" \
  -o "$STAGE/appcast.xml" \
  "$ARCHIVES"

# Keep only the newest item: a releases/latest/download feed only ever needs
# the latest update. Then re-sign, since pruning changes the feed bytes.
python3 - "$STAGE/appcast.xml" <<'PYEOF'
import re, sys
path = sys.argv[1]
src = open(path, encoding="utf-8").read()
items = list(re.finditer(r"<item>.*?</item>", src, re.S))
if len(items) > 1:
    kept = items[0].group(0)
    src = src[:items[0].start()] + kept + src[items[-1].end():]
    open(path, "w", encoding="utf-8").write(src)
print(f"appcast: kept newest of {len(items)} item(s)")
PYEOF
echo "▸ Re-signing pruned appcast…"
"$SIGN_UPDATE" --ed-key-file "$KEY_FILE" "$STAGE/appcast.xml" >/dev/null

echo
echo "▸ Release artifacts in Release/$TAG/:"
find "$STAGE/archives" -maxdepth 1 -type f | sort
echo "       $STAGE/appcast.xml"
echo
echo "Publish with:"
echo "  gh release create $TAG $ARCHIVES/*.zip ${ARCHIVES}/*.delta $STAGE/appcast.xml --title \"UltraFinder $VERSION\" --generate-notes"
