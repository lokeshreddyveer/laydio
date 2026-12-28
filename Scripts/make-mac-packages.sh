#!/bin/bash
# Builds the two Mac downloads from the signed, notarized, stapled app in apple/dist/:
#   LaydioMusicBeta-<version>-Mac.zip   the file the in-app updater reads
#   LaydioMusicBeta-<version>-Mac.dmg   the first download (drag to Applications); signed, notarized and stapled itself (about 2 minutes at Apple)
#
#   Scripts/make-mac-packages.sh
# Needs ASC_ENV: the file that sets the App Store Connect key variables (ASC_KEY_FILE, ASC_KEY_ID, ASC_ISSUER_ID). It stays outside the repository.
set -euo pipefail
cd "$(cd "$(dirname "$0")/.." && pwd)/apple"
APP=dist/Laydio.app
[ -d "$APP" ] || { echo "✘ $APP not found (run Scripts/make-app.sh release first)"; exit 1; }
xcrun stapler validate "$APP" >/dev/null || { echo "✘ the app is not notarized and stapled yet"; exit 1; }
VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
ZIP="dist/LaydioMusicBeta-$VER-Mac.zip"; DMG="dist/LaydioMusicBeta-$VER-Mac.dmg"
INFO=$(codesign -dvv "$APP" 2>&1); ID=$(printf '%s\n' "$INFO" | sed -n 's/^Authority=\(Developer ID Application.*\)/\1/p' | head -1)
[ -n "$ID" ] || { echo "✘ the app is not signed with a Developer ID certificate"; exit 1; }

echo "== zip"; rm -f "$ZIP"; ditto -c -k --keepParent "$APP" "$ZIP"

echo "== dmg"; STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/Laydio.app"; ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"; hdiutil create -volname "Laydio Music Beta" -srcfolder "$STAGE" -fs HFS+ -format ULMO -ov "$DMG" >/dev/null
codesign --force --timestamp --sign "$ID" "$DMG"
source "${ASC_ENV:?set ASC_ENV to the file with the App Store Connect key variables}"
KEY="$ASC_KEY_FILE"; [ -f "$KEY" ] || KEY="$(dirname "$ASC_ENV")/$(basename "$ASC_KEY_FILE")"
xcrun notarytool submit "$DMG" --key "$KEY" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" --wait 2>&1 | grep -E "status:" | tail -1 | tee /dev/stderr | grep -q Accepted || { echo "✘ the disk image was not accepted by Apple"; exit 1; }
xcrun stapler staple "$DMG" >/dev/null
spctl --assess --type open --context context:primary-signature "$DMG" 2>&1 | head -1
echo "✔ $ZIP and $DMG are ready; now: MAC=$VER Scripts/release.sh <tag> <notes>"
