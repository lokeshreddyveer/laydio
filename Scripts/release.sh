#!/bin/bash
# One GitHub release for Laydio Music Beta. iPhone and iPad go to TestFlight; the release holds the signed, notarized Mac app as a zip.
#
#   MAC=<version> Scripts/release.sh <tag> <notes file>
#   e.g.  MAC=0.1.33 Scripts/release.sh 2026.12.06 docs/releases/2026.12.06.md
#
# Build the file first (docs/RELEASING.md). The order is the safety:
#   1. VERIFY: no secrets in tracked files, the app is signed with Developer ID, notarized and stapled, the version matches, the checksum is written.
#      Nothing is uploaded unless all of it passes.
#   2. UPLOAD as a DRAFT (not visible to anyone), then check that what arrived is exactly what was sent (size and SHA-256).
#   3. PUBLISH the draft.
#   4. Update feed (appcast.xml), signed with Laydio's Sparkle key from the Keychain.
#   5. README download table.
# A failure in 2 deletes the unpublished draft. REPLACE=1 is needed to replace a published tag.
set -euo pipefail
cd "$(cd "$(dirname "$0")/.." && pwd)"
TAG="${1:?usage: MAC=<version> Scripts/release.sh <tag> <notes file>}"; NOTES="${2:?notes file}"
MAC="${MAC:?set MAC to the Mac app version}"
GH="${GH:-gh}"; REPO="${RELEASES_REPO:-lokeshreddyveer/laydio}"
ZIP="apple/dist/LaydioMusicBeta-$MAC-Mac.zip"; DMG="apple/dist/LaydioMusicBeta-$MAC-Mac.dmg"; APP="apple/dist/Laydio.app"
[ -f "$NOTES" ] || { echo "✘ $NOTES not found. Nothing was uploaded."; exit 1; }
[ -f "$ZIP" ] && [ -f "$DMG" ] || { echo "✘ $ZIP or $DMG not found (run Scripts/make-mac-packages.sh first). Nothing was uploaded."; exit 1; }

# 1. Verify (read-only)
Scripts/check-no-secrets.sh || { echo "✘ secrets check failed. Nothing was uploaded."; exit 1; }
if [ -d "$APP" ]; then
  codesign --verify --deep --strict "$APP" || { echo "✘ signature is not valid. Nothing was uploaded."; exit 1; }
  SIGINFO=$(codesign -dvv "$APP" 2>&1); case "$SIGINFO" in *"Authority=Developer ID Application"*) ;; *) false;; esac || { echo "✘ not signed with Developer ID. Nothing was uploaded."; exit 1; }
  xcrun stapler validate "$APP" >/dev/null || { echo "✘ not notarized and stapled. Nothing was uploaded."; exit 1; }
  V=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
  [ "$V" = "$MAC" ] || { echo "✘ the app is version $V, not $MAC. Nothing was uploaded."; exit 1; }
fi
SUM=$(shasum -a 256 "$ZIP" | awk '{print $1}'); echo "$SUM  $(basename "$ZIP")" > "$ZIP.sha256"
SUMD=$(shasum -a 256 "$DMG" | awk '{print $1}'); echo "$SUMD  $(basename "$DMG")" > "$DMG.sha256"
xcrun stapler validate "$DMG" >/dev/null || { echo "✘ the disk image is not notarized and stapled. Nothing was uploaded."; exit 1; }
python3 -I "${SETU_GUARD:-$HOME/.config/setu-guard}/check.py" || { echo "✘ attribution check failed. Nothing was uploaded."; exit 1; }
git diff --quiet && git diff --cached --quiet || { echo "✘ the working tree has uncommitted changes; commit first. Nothing was uploaded."; exit 1; }

if $GH release view "$TAG" --repo "$REPO" >/dev/null 2>&1 && [ "${REPLACE:-0}" != "1" ]; then echo "✘ release $TAG already exists (REPLACE=1 to replace). Nothing was uploaded."; exit 1; fi

# 2. Draft, then confirm what arrived
DRAFT=0; PUBLISHED=0
cleanup() { [ "$DRAFT" = 1 ] && [ "$PUBLISHED" = 0 ] && $GH release delete "$TAG" --repo "$REPO" --yes --cleanup-tag >/dev/null 2>&1 || true; }
trap cleanup EXIT
$GH release create "$TAG" "$DMG" "$DMG.sha256" "$ZIP" "$ZIP.sha256" --repo "$REPO" --draft --title "Laydio Music Beta $TAG" --notes-file "$NOTES"; DRAFT=1
TMP=$(mktemp -d); $GH release download "$TAG" --repo "$REPO" --pattern "$(basename "$ZIP")" --dir "$TMP"
$GH release download "$TAG" --repo "$REPO" --pattern "$(basename "$DMG")" --dir "$TMP"
[ "$(shasum -a 256 "$TMP/$(basename "$DMG")" | awk '{print $1}')" = "$SUMD" ] || { echo "✘ the uploaded disk image differs from the local one. The draft was removed."; exit 1; }
[ "$(shasum -a 256 "$TMP/$(basename "$ZIP")" | awk '{print $1}')" = "$SUM" ] || { echo "✘ the uploaded file differs from the local one. The draft was removed."; exit 1; }
rm -rf "$TMP"

# 3. Publish
$GH release edit "$TAG" --repo "$REPO" --draft=false; PUBLISHED=1

# 4. Update feed: the Mac app finds new versions here. Only after the release is public (the feed must never point at a file nobody can download).
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")
SIGN=$(apple/.build/artifacts/sparkle/Sparkle/bin/sign_update --account laydio "$ZIP" | grep -o 'sparkle:edSignature="[^"]*" length="[0-9]*"')
ARCH=$(lipo -archs "$APP/Contents/MacOS/Laydio" | grep -q arm64 && echo arm64 || echo x86_64)
python3 Scripts/appcast_add.py appcast.xml "$MAC" "$BUILD" "https://github.com/$REPO/releases/download/$TAG/$(basename "$ZIP")" "$SIGN" "$(head -n 3 "$NOTES" | tr '\n' ' ')" "$ARCH"

# 5. README download table
URL="../../releases/download/$TAG/$(basename "$DMG")"; ZURL="../../releases/download/$TAG/$(basename "$ZIP")"
python3 - "$URL" "$MAC" "$(basename "$DMG")" "$ZURL" <<'PY'
import sys,re,pathlib
url,ver,name,zurl=sys.argv[1:5]
p=pathlib.Path("README.md"); s=p.read_text()
row=f"| **Mac** | [`{name}`]({url}) (or the [zip]({zurl})) | macOS 14 or later, version {ver}. Signed and notarized by Apple. |"
s=re.sub(r"^\| \*\*Mac\*\* \|.*$",row,s,flags=re.M); p.write_text(s)
PY
echo "✔ released $TAG. Commit appcast.xml and README.md and push when you are ready: the feed only goes live once it is pushed."
