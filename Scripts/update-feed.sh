#!/bin/bash
# The update feed and the README download table for a published release. release.sh runs it after publishing; run it again on its own if that step failed
# (it adds nothing twice).
#
#   MAC=<version> Scripts/update-feed.sh <tag> <notes file>
set -euo pipefail
ROOT="${RELEASE_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"; cd "$ROOT"
TAG="${1:?usage: MAC=<version> Scripts/update-feed.sh <tag> <notes file>}"; NOTES="${2:?notes file}"; MAC="${MAC:?set MAC}"
REPO="${RELEASES_REPO:-lokeshreddyveer/laydio}"
ZIP="apple/dist/LaydioMusicBeta-$MAC-Mac.zip"; DMG="apple/dist/LaydioMusicBeta-$MAC-Mac.dmg"; APP="apple/dist/Laydio.app"
feed() {
  local build sign arch
  build="$(${PLISTBUDDY:-/usr/libexec/PlistBuddy} -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")"
  sign="$(apple/.build/artifacts/sparkle/Sparkle/bin/sign_update --account laydio "$ZIP" | grep -o 'sparkle:edSignature="[^"]*" length="[0-9]*"')"
  arch="$(${LIPO:-lipo} -archs "$APP/Contents/MacOS/Laydio" | grep -q arm64 && echo arm64 || echo x86_64)"
  python3 Scripts/appcast_add.py appcast.xml "$MAC" "$build" "https://github.com/$REPO/releases/download/$TAG/$(basename "$ZIP")" "$sign" "$(python3 Scripts/notes_html.py "$NOTES")" "$arch"
}
feed

# 4. The README's download table points at this release.
python3 - "../../releases/download/$TAG/$(basename "$DMG")" "$MAC" "$(basename "$DMG")" "../../releases/download/$TAG/$(basename "$ZIP")" <<'PY'
import sys, re, pathlib
url, ver, name, zurl = sys.argv[1:5]
p = pathlib.Path("README.md"); s = p.read_text()
row = f"| **Mac** | [`{name}`]({url}) (or the [zip]({zurl})) | macOS 14 or later, version {ver}. Signed and notarized by Apple. Updates itself. |"
s, n = re.subn(r"(?m)^\| \*\*Mac\*\* \|.*$", lambda m: row, s, count=1)
if n == 0: sys.exit("the README has no Mac row to update")
p.write_text(s)
PY
git add README.md appcast.xml && git commit -qm "Publish $TAG: update feed and download links" || true
echo "✔ feed and README updated for $TAG. Push now, so the update feed goes live: git push origin main"
