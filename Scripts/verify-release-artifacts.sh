#!/bin/bash
# Every check a release must pass BEFORE anything is uploaded or published. Read-only: it changes nothing and talks to GitHub only to ask whether the tag is free
# and whether the commit is on the remote.
#
#   MAC=<version> TAG=<tag> NOTES=<file> Scripts/verify-release-artifacts.sh
#
# Hard gates (every failure is listed, not only the first):
#   * the code is committed and pushed, and the app was built from it (apple/dist/Laydio.commit is HEAD, or apple/ has not changed since, apart from the build counter)
#   * the disk image is notarized and stapled, Gatekeeper accepts it, the app inside is signed, hardened, accepted, arm64, the right version and build, and carries the update feed and key
#   * the zip is intact, holds the same app version, and its checksum is written; the update feed is signed with the key in the Keychain and the build is higher than the feed's
#   * iPhone and iPad keep the pinned version until the App Store release
#   * no secrets in tracked files, no AI attribution in files or commits, the dependency report is clean
#   * the notes describe this release; the tag is free (or REPLACE=1 says the person means to replace it)
#
# Tools can be replaced from the environment (HDIUTIL, CODESIGN, SPCTL, XCRUN, LIPO, GH, PLISTBUDDY, UNZIP, PYTHON3) so the gates themselves are tested with stand-ins (Scripts/test-release-gates.sh).
set -uo pipefail
ROOT="${RELEASE_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"; cd "$ROOT"
MAC="${MAC:?set MAC to the Mac app version}"; : "${TAG:?set TAG}" "${NOTES:?set NOTES}"
HDIUTIL="${HDIUTIL:-hdiutil}"; CODESIGN="${CODESIGN:-codesign}"; SPCTL="${SPCTL:-spctl}"; XCRUN="${XCRUN:-xcrun}"; LIPO="${LIPO:-lipo}"; GH="${GH:-gh}"
PB="${PLISTBUDDY:-/usr/libexec/PlistBuddy}"; UNZIP="${UNZIP:-unzip}"; PYTHON3="${PYTHON3:-python3}"
REPO="${RELEASES_REPO:-lokeshreddyveer/laydio}"; GUARD="${SETU_GUARD:-$HOME/.config/setu-guard}"
ZIP="${ZIP:-apple/dist/LaydioMusicBeta-$MAC-Mac.zip}"; DMG="${DMG:-apple/dist/LaydioMusicBeta-$MAC-Mac.dmg}"
FAILED=0; MNT=""
ok()  { echo "  ✔ $1"; }
bad() { echo "  ✘ $1"; FAILED=$((FAILED + 1)); }
cleanup() { [ -n "$MNT" ] && { "$HDIUTIL" detach "$MNT" -quiet >/dev/null 2>&1 || "$HDIUTIL" detach "$MNT" -force -quiet >/dev/null 2>&1 || echo "  ! the disk image at $MNT would not detach: hdiutil detach $MNT -force" >&2; rmdir "$MNT" 2>/dev/null; }; true; }
trap cleanup EXIT
echo "Verifying release $TAG (Mac $MAC)"

echo "Files"
for f in "$DMG" "$ZIP" "$NOTES"; do [ -f "$f" ] && ok "$f" || bad "$f is missing"; done

echo "Source"
DIRTY="$(git status --porcelain 2>/dev/null | grep -v '^??.*dist/' | head -5)"
if [ -z "$DIRTY" ]; then ok "no uncommitted changes"; else bad "uncommitted changes (a release is built from committed code only):"; echo "$DIRTY" | sed 's/^/      /'; fi
HEAD_SHA="$(git rev-parse HEAD 2>/dev/null || echo none)"
REMOTE="$(git ls-remote origin refs/heads/main 2>/dev/null | cut -f1)"
if [ -n "$REMOTE" ] && { [ "$REMOTE" = "$HEAD_SHA" ] || git merge-base --is-ancestor "$HEAD_SHA" "$REMOTE" 2>/dev/null; }; then ok "this commit is on origin/main"; else bad "this commit is not pushed to origin/main (push first: the update feed and the release point at it)"; fi
REC="apple/dist/Laydio.commit"
if [ -f "$REC" ]; then
  SHA="$(tr -d '[:space:]' < "$REC")"
  if [ "$SHA" = "$HEAD_SHA" ]; then ok "the app was built from this commit"
  elif git cat-file -e "$SHA^{commit}" 2>/dev/null && git diff --quiet "$SHA" HEAD -- apple ':(exclude)apple/build-number.txt' 2>/dev/null; then ok "apple/ has not changed since the app was built ($(git rev-parse --short "$SHA"))"
  else bad "the app was built from another commit than HEAD and apple/ has changed since; build again"; fi
else bad "$REC is missing (make-app.sh records the commit the app was built from)"; fi

echo "Mac disk image"
if [ -f "$DMG" ]; then
  N="$(basename "$DMG")"
  "$XCRUN" stapler validate "$DMG" >/dev/null 2>&1 && ok "$N: notarized and stapled" || bad "$N: not notarized and stapled"
  "$SPCTL" --assess --type open --context context:primary-signature "$DMG" >/dev/null 2>&1 && ok "$N: Gatekeeper accepts the disk image" || bad "$N: Gatekeeper does not accept the disk image"
  MNT="$(mktemp -d)"
  if "$HDIUTIL" attach -readonly -nobrowse -noautoopen -mountpoint "$MNT" "$DMG" -quiet >/dev/null 2>&1; then
    APP="$(ls -d "$MNT"/*.app 2>/dev/null | head -1)"
    if [ -n "$APP" ]; then
      "$CODESIGN" --verify --strict --deep "$APP" >/dev/null 2>&1 && ok "the app inside: signature is valid" || bad "the app inside: signature is not valid"
      INFO="$("$CODESIGN" -dvv "$APP" 2>&1)"      # read whole: with pipefail, grep -q can end early and make the signer fail on a closed pipe
      case "$INFO" in *"Authority=Developer ID Application"*) ok "the app inside: Developer ID signature" ;; *) bad "the app inside: not signed with a Developer ID certificate" ;; esac
      case "$INFO" in *"flags="*runtime*) ok "the app inside: Hardened Runtime is on" ;; *) bad "the app inside: Hardened Runtime is off" ;; esac
      "$SPCTL" --assess --type execute "$APP" >/dev/null 2>&1 && ok "the app inside: Gatekeeper accepts it" || bad "the app inside: Gatekeeper does not accept it"
      V="$("$PB" -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist" 2>/dev/null)"; B="$("$PB" -c 'Print CFBundleVersion' "$APP/Contents/Info.plist" 2>/dev/null)"
      [ "$V" = "$MAC" ] && ok "the app inside is version $V build $B" || bad "the app inside is version '$V', not $MAC"
      ARCHS="$("$LIPO" -archs "$APP/Contents/MacOS/Laydio" 2>/dev/null)"
      [ "$ARCHS" = "arm64" ] && ok "the app is arm64 (Apple silicon)" || bad "the app has architectures '$ARCHS', not arm64 (the feed item says arm64)"
      FEED="$("$PB" -c 'Print SUFeedURL' "$APP/Contents/Info.plist" 2>/dev/null)"; KEY="$("$PB" -c 'Print SUPublicEDKey' "$APP/Contents/Info.plist" 2>/dev/null)"
      [ -n "$FEED" ] && [ -n "$KEY" ] && ok "the app carries the update feed and its public key" || bad "the app has no update feed or public key"
    else bad "no app inside the disk image"; fi
  else bad "$N: the disk image could not be opened"; rmdir "$MNT" 2>/dev/null; MNT=""; fi
fi

echo "Mac zip and update feed"
if [ -f "$ZIP" ]; then
  Z="$(basename "$ZIP")"
  "$UNZIP" -tq "$ZIP" >/dev/null 2>&1 && ok "$Z: the zip is intact" || bad "$Z: the zip is damaged"
  LIST="$("$UNZIP" -l "$ZIP" 2>/dev/null)"
  case "$LIST" in *"Laydio.app/Contents/MacOS/Laydio"*) ok "$Z: holds the app" ;; *) bad "$Z: no app inside" ;; esac
  TMPZ="$(mktemp -d)"; "$UNZIP" -q "$ZIP" 'Laydio.app/Contents/Info.plist' -d "$TMPZ" 2>/dev/null
  ZV="$("$PB" -c 'Print CFBundleShortVersionString' "$TMPZ/Laydio.app/Contents/Info.plist" 2>/dev/null)"; rm -rf "$TMPZ"
  [ "$ZV" = "$MAC" ] && ok "$Z: the app inside is version $ZV" || bad "$Z: the app inside is version '$ZV', not $MAC"
  SIGNER="apple/.build/artifacts/sparkle/Sparkle/bin/sign_update"
  if [ -x "$SIGNER" ]; then
    "$SIGNER" --account laydio "$ZIP" 2>/dev/null | grep -q 'sparkle:edSignature=' && ok "the update key is in the Keychain and signs the zip" || bad "the update key (Keychain account laydio) could not sign the zip"
  else bad "the Sparkle signing tool is missing ($SIGNER): build the app once"; fi
fi
BUILD_NOW="$(cat apple/build-number.txt 2>/dev/null | tr -d '[:space:]')"
OLDEST="$(grep -o '<sparkle:version>[0-9]*' appcast.xml 2>/dev/null | grep -o '[0-9]*$' | sort -n | tail -1)"
HAS="$(grep -c "<sparkle:shortVersionString>$MAC<" appcast.xml 2>/dev/null)"
if [ "${HAS:-0}" -gt 0 ]; then ok "the feed already lists $MAC (it will not be added twice)"
elif [ -z "$OLDEST" ] || [ "${BUILD_NOW:-0}" -gt "$OLDEST" ]; then ok "build ${BUILD_NOW:-?} is higher than the feed's highest (${OLDEST:-none})"
else bad "build $BUILD_NOW is not higher than $OLDEST, the highest build in the feed: the updater would not offer it"; fi

echo "iPhone and iPad"
IOSV="$(sed -n 's/^VERSION = "\(.*\)"/\1/p' ios/Scripts/generate-project.py | head -1)"
[ "$IOSV" = "1.0" ] && ok "the iPhone and iPad version stays 1.0 until the App Store release" || bad "ios/Scripts/generate-project.py says version '$IOSV', not 1.0 (only build numbers change before the App Store release)"

echo "Secrets and attribution"
Scripts/check-no-secrets.sh >/dev/null 2>&1 && ok "no secrets in tracked files" || bad "a secret is visible: run Scripts/check-no-secrets.sh"
"$PYTHON3" -I "$GUARD/check.py" >/dev/null 2>&1 && ok "no AI attribution in files or commits" || bad "the attribution check failed: run python3 -I $GUARD/check.py"

echo "Owner name"
# The owner's name appears only in the licence text (LICENSE and its in-app copies), and only as "Lokesh Reddy". Everywhere else the studio name is used.
NAMED="$(git grep -l -e "Veerabhadra" -e "Lokesh" -- . ':!LICENSE' ':!apple/Resources/Notices/LICENSE.txt' ':!android/app/src/main/assets/LICENSE.txt' ':!Scripts/verify-release-artifacts.sh' ':!apple/Tests' ':!apple/Sources/Laydio/Services/Music/Core/MusicDeviceName.swift' 2>/dev/null | head -5)"
RM="$(git grep -il "Reddy Apps" -- README.md 2>/dev/null | head -1)"
LONG="$(git grep -l "Veerabhadra" -- LICENSE apple/Resources/Notices/LICENSE.txt android/app/src/main/assets/LICENSE.txt 2>/dev/null | head -5)"
if [ -z "$NAMED$LONG$RM" ]; then ok "the owner's name appears only in the licence text, as 'Lokesh Reddy'"; else bad "the owner's name appears outside the licence text, or in full (use 'Reddy Apps'):"; echo "$NAMED$LONG$RM" | sed 's/^/      /'; fi

echo "Dependencies"
"$PYTHON3" Scripts/audit-dependencies.py >/dev/null 2>&1 && ok "dependency report is clean" || bad "dependency report is not clean (vulnerable or could not be checked): run Scripts/audit-dependencies.py"

echo "Notes and tag"
if [ -f "$NOTES" ]; then
  case "$(head -1 "$NOTES")" in "# "*) ok "notes have a title" ;; *) bad "the notes' first line must be a '# title'" ;; esac
  grep -q "$MAC" "$NOTES" && ok "notes name the Mac version" || bad "the notes do not mention Mac $MAC"
fi
STATE="$("$GH" release view "$TAG" --repo "$REPO" --json isDraft --jq '.isDraft' 2>/dev/null || echo none)"
case "$STATE" in
  none) ok "tag $TAG is free" ;;
  true) ok "tag $TAG exists only as an unpublished draft (it will be replaced)" ;;
  *) [ "${REPLACE:-0}" = "1" ] && ok "tag $TAG is published and REPLACE=1 was given" || bad "tag $TAG is already published (set REPLACE=1 only if replacing it is the intention)" ;;
esac

if [ $FAILED -eq 0 ]; then echo "✔ all release checks passed"; exit 0; fi
echo "✘ $FAILED release check(s) failed. Nothing was uploaded or published."; exit 1
