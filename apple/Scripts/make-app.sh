#!/bin/zsh
# Builds Laydio.app for this Mac and signs it ad hoc for local use. Nothing is uploaded or published.
#
#   Scripts/make-app.sh            release build into dist/Laydio.app
#   Scripts/make-app.sh debug      debug build (faster to compile)
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=${1:-release}
read -r AUTO_VERSION AUTO_BUILD < <(python3 -I Scripts/bump-build.py)
VERSION=${LAYDIO_VERSION:-$AUTO_VERSION}
BUILD=${LAYDIO_BUILD:-$AUTO_BUILD}
[ -x Scripts/gen-builtin-key.py ] && python3 -I Scripts/gen-builtin-key.py
swift build -c "$CONFIG" --product Laydio
BIN=$(swift build -c "$CONFIG" --product Laydio --show-bin-path)/Laydio
APP=dist/Laydio.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Laydio"
# The program that ships has no symbol table (about 64 MB of the build); the symbols stay next to the app, in dist/Laydio.app.dSYM, for reading crash reports.
# Exported symbols and the program's UUID are unchanged, so the dSYM keeps matching.
if [ "$CONFIG" = release ]; then
  rm -rf dist/Laydio.app.dSYM
  dsymutil "$BIN" -o dist/Laydio.app.dSYM 2>/dev/null
  strip -S -x "$APP/Contents/MacOS/Laydio"
fi
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Configuration/Info.plist > "$APP/Contents/Info.plist"
for LANG in en hi te; do cp -R "Resources/Localization/$LANG.lproj" "$APP/Contents/Resources/$LANG.lproj"; done
mkdir -p "$APP/Contents/Resources/Notices" && cp Resources/Notices/*.txt "$APP/Contents/Resources/Notices/"
if [ -d Resources/Models/SpleeterVocals2.mlmodelc ]; then
  mkdir -p "$APP/Contents/Resources/Models" && cp -R Resources/Models/SpleeterVocals2.mlmodelc "$APP/Contents/Resources/Models/"
  cp Resources/Notices/Spleeter-NOTICE.txt "$APP/Contents/Resources/Models/SpleeterVocals2-NOTICE.txt"
fi
ICONSET=$(mktemp -d)/AppIcon.iconset
swift Scripts/make-icon.swift "$ICONSET" >/dev/null
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
# Sparkle (updates for the downloadable app): the framework ships inside the app and the program looks for it there.
SPARKLE="$(ls -d .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-*/Sparkle.framework | head -1)"
[ -d "$SPARKLE" ] || { echo "✘ Sparkle.framework not found. Run: swift package resolve"; exit 1; }
mkdir -p "$APP/Contents/Frameworks" && cp -R "$SPARKLE" "$APP/Contents/Frameworks/"
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/Laydio" 2>/dev/null || true
# The public half of Laydio's own update key (the private half is in the login Keychain, account "laydio").
SPARKLE_PUBLIC_KEY="HrTcVbLESusqb6MQjLn+umrz3mC/hg30PRoI14J5ifc="
FEED_URL="https://raw.githubusercontent.com/lokeshreddyveer/laydio/main/appcast.xml"

# Ad-hoc by default. Set LAYDIO_SIGN_IDENTITY to a certificate name (e.g. "Developer ID Application: …") to sign with a stable identity: saved
# logins (Keychain, Laydio only) then stay readable across updates without a prompt.
# With the Developer ID provisioning profile (kept outside the repository) the app is signed with iCloud: its library syncs through iCloud Drive,
# with the Hardened Runtime and a secure timestamp so Apple can notarize it, and it carries the update feed: only this build checks for updates.
# Without it (another machine) the build is ad-hoc signed as before: no feed, so no update checks, and sync reports that iCloud Drive is not available.
PROFILE=${LAYDIO_PROFILE:-$HOME/Documents/keys/laydio/Laydio-Mac-DeveloperID.provisionprofile}
if [ -z "${LAYDIO_SIGN_IDENTITY:-}" ] && [ -f "$PROFILE" ]; then
  LAYDIO_SIGN_IDENTITY=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1)
fi
if [ -n "${LAYDIO_SIGN_IDENTITY:-}" ] && [ -f "$PROFILE" ]; then
  cp "$PROFILE" "$APP/Contents/embedded.provisionprofile"
  PB=/usr/libexec/PlistBuddy
  $PB -c "Add :SUFeedURL string $FEED_URL" -c "Add :SUPublicEDKey string $SPARKLE_PUBLIC_KEY" -c "Add :SUEnableAutomaticChecks bool true" -c "Add :SUScheduledCheckInterval integer 86400" "$APP/Contents/Info.plist"
  # Sparkle's pieces, innermost first (its documented order), then the framework, then the app.
  SP="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
  for x in "$SP/XPCServices/Installer.xpc" "$SP/XPCServices/Downloader.xpc" "$SP/Autoupdate" "$SP/Updater.app"; do
    [ -e "$x" ] && codesign --force --timestamp --options runtime --preserve-metadata=entitlements --sign "$LAYDIO_SIGN_IDENTITY" "$x"
  done
  codesign --force --timestamp --options runtime --sign "$LAYDIO_SIGN_IDENTITY" "$APP/Contents/Frameworks/Sparkle.framework"
  codesign --force --timestamp --options runtime --sign "$LAYDIO_SIGN_IDENTITY" --entitlements Configuration/Laydio.entitlements "$APP"
else
  codesign --force --deep --sign "${LAYDIO_SIGN_IDENTITY:--}" "$APP"
fi
# The commit this app was built from: the release checks refuse files built from other code than the one being released.
git rev-parse HEAD > dist/Laydio.commit 2>/dev/null || true
echo "✔ $APP ($VERSION, build $BUILD, $CONFIG)"
