#!/bin/bash
# One GitHub release for Laydio Music Beta. The release holds the signed, notarized Mac app twice: a disk image (the first download) and a zip (what the in-app updater reads).
# iPhone and iPad go to TestFlight.
#
#   MAC=<version> Scripts/release.sh <tag> <notes file>
#   e.g.  MAC=0.1.45 Scripts/release.sh 2026.12.06 docs/releases/2026.12.06.md
#
# Build the files first: apple/Scripts/make-app.sh release, notarize and staple, then Scripts/make-mac-packages.sh.
#
# The order is the safety:
#   1. VERIFY every file (Scripts/verify-release-artifacts.sh): signing, notarization, versions, the committed and pushed code, secrets, attribution, dependencies, notes, tag.
#      Nothing is uploaded, drafted or published unless all of it passes.
#   2. UPLOAD as a DRAFT (not visible to anyone), one file at a time, each tried up to four times, then check that what arrived is exactly what was sent (size and SHA-256).
#   3. PUBLISH the draft (as the latest release), and only then add the zip to the update feed (the feed must never point at a file nobody can download). The feed step can be run again safely.
#   4. README download table.
# A failure in 2 deletes the unpublished draft; a failure in 3 or 4 leaves a published release and says which step to repeat. REPLACE=1 is needed to replace a published tag.
set -euo pipefail
ROOT="${RELEASE_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"; cd "$ROOT"
TAG="${1:?usage: MAC=<version> Scripts/release.sh <tag> <notes file>}"; NOTES="${2:?notes file}"
MAC="${MAC:?set MAC to the Mac app version}"
GH="${GH:-gh}"; REPO="${RELEASES_REPO:-lokeshreddyveer/laydio}"
ZIP="apple/dist/LaydioMusicBeta-$MAC-Mac.zip"; DMG="apple/dist/LaydioMusicBeta-$MAC-Mac.dmg"; APP="apple/dist/Laydio.app"
export MAC TAG NOTES ZIP DMG

# 1. Verify. Read-only; a failure here has changed nothing anywhere. The sizes are held to Scripts/size-budgets.txt first.
Scripts/check-size-budgets.sh "$APP" "$DMG" "$ZIP" "" || { echo "✘ A size or symbol check failed. Nothing was uploaded or published."; exit 1; }
Scripts/verify-release-artifacts.sh || { echo "✘ Verification failed. Nothing was uploaded or published."; exit 1; }
FILES=("$DMG" "$ZIP")
for f in "${FILES[@]}"; do shasum -a 256 "$f" | awk -v n="$(basename "$f")" '{print $1"  "n}' > "$f.sha256"; done

BODY="$(mktemp)"; DOWNLOADS="$(mktemp -d)"; DRAFT_MADE=0; PUBLISHED=0
cleanup() {
  rm -rf "$BODY" "$DOWNLOADS"
  if [ "$DRAFT_MADE" = "1" ] && [ "$PUBLISHED" = "0" ]; then
    echo "✘ Stopped before publishing: removing the unpublished draft $TAG (nothing was ever visible)."
    "$GH" release delete "$TAG" --repo "$REPO" --yes --cleanup-tag >/dev/null 2>&1 || echo "  ! could not remove the draft; remove it by hand: gh release delete $TAG"
  fi
}
trap cleanup EXIT

{ cat "$NOTES"; printf '\n## Checksums (SHA-256)\n\n'; for f in "${FILES[@]}"; do printf '`%s`  %s\n\n' "$(basename "$f")" "$(shasum -a 256 "$f" | cut -d' ' -f1)"; done; } > "$BODY"
TITLE="Laydio Music Beta $(sed -n 's/^# *//p' "$NOTES" | head -1)"; [ "$TITLE" = "Laydio Music Beta " ] && TITLE="Laydio Music Beta $TAG"

# 2. Upload as a draft.
STATE="$("$GH" release view "$TAG" --repo "$REPO" --json isDraft --jq '.isDraft' 2>/dev/null || echo none)"
if [ "$STATE" = "true" ]; then "$GH" release delete "$TAG" --repo "$REPO" --yes >/dev/null 2>&1 || true; fi          # an earlier unpublished draft of the same tag
if [ "$STATE" = "false" ]; then
  [ "${REPLACE:-0}" = "1" ] || { echo "✘ $TAG is already published; set REPLACE=1 to replace its files."; exit 1; }
  "$GH" release delete "$TAG" --repo "$REPO" --yes
fi
DRAFT_MADE=1
"$GH" release create "$TAG" --repo "$REPO" --draft --title "$TITLE" --notes-file "$BODY"
# One file at a time, each tried up to four times: a large file sent together with others can starve on a slow connection. Nothing is published until every file is up and checked below.
for f in "${FILES[@]}" "${FILES[0]}.sha256" "${FILES[1]}.sha256"; do
  tries=0
  until "$GH" release upload "$TAG" "$f" --repo "$REPO" --clobber; do
    tries=$((tries + 1))
    if [ "$tries" -ge 4 ]; then echo "✘ $(basename "$f") would not upload after $tries tries. Nothing was published."; exit 1; fi
    echo "  ! the upload of $(basename "$f") failed (try $tries of 4); trying again"; sleep "${UPLOAD_RETRY_SLEEP:-15}"
  done
  echo "  ↑ uploaded $(basename "$f")"
done

# What arrived must be exactly what was sent.
for f in "${FILES[@]}"; do
  name="$(basename "$f")"; want_size="$(stat -f%z "$f" 2>/dev/null || stat -c%s "$f")"; want_sha="$(shasum -a 256 "$f" | cut -d' ' -f1)"
  row="$("$GH" release view "$TAG" --repo "$REPO" --json assets --jq ".assets[] | select(.name==\"$name\") | [.size, (.digest // \"\")] | @tsv" 2>/dev/null || true)"
  size="$(cut -f1 <<<"$row")"; digest="$(cut -f2 <<<"$row")"
  [ "$size" = "$want_size" ] || { echo "✘ $name arrived with size '$size', not $want_size."; exit 1; }
  if [ -n "$digest" ]; then
    [ "$digest" = "sha256:$want_sha" ] || { echo "✘ $name arrived with a different checksum ($digest)."; exit 1; }
  else
    "$GH" release download "$TAG" --repo "$REPO" --pattern "$name" --dir "$DOWNLOADS" >/dev/null
    [ "$(shasum -a 256 "$DOWNLOADS/$name" | cut -d' ' -f1)" = "$want_sha" ] || { echo "✘ $name arrived with a different checksum."; exit 1; }
  fi
  echo "  ✔ $name arrived intact"
done

# 3. Publish, then the update feed.
"$GH" release edit "$TAG" --repo "$REPO" --draft=false --latest
PUBLISHED=1
MAC="$MAC" Scripts/update-feed.sh "$TAG" "$NOTES" || { echo "! The release is published, but the update feed was not updated. After fixing the cause, run: MAC=$MAC Scripts/update-feed.sh $TAG $NOTES"; exit 1; }
echo "✔ published: https://github.com/$REPO/releases/tag/$TAG"
