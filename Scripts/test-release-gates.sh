#!/bin/bash
# Tests the release gates themselves, with stand-ins for GitHub, codesign, Gatekeeper, notarization, the disk-image tool and the dependency lookup, in a throwaway git repository.
# For every gate it proves the two things that matter: the release stops, and not one call that could change GitHub (create, upload, edit, delete) was made before it stopped.
# It also runs the whole release once with the stand-ins and checks the order of the calls. Touches nothing real: no network, no signing, no files outside a temporary folder.
#
#   Scripts/test-release-gates.sh
set -uo pipefail
SRC="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()   { PASS=$((PASS + 1)); echo "  ✔ $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  ✘ $1"; }

STUBS="$TMP/stubs"; mkdir -p "$STUBS"; export STUB_STATE="$TMP/state"; mkdir -p "$STUB_STATE/assets"; export GH_LOG="$TMP/gh.log"
stub() { printf '#!/bin/bash\n%s\n' "$2" > "$STUBS/$1"; chmod +x "$STUBS/$1"; }
stub gh 'echo "$*" >> "$GH_LOG"
case "$1 $2" in
  "release view")
    case "$*" in
      *isDraft*) case "${STUB_TAG_STATE:-none}" in none) exit 1 ;; draft) echo true ;; *) echo false ;; esac ;;
      *assets*) for f in "$STUB_STATE"/assets/*; do n=$(basename "$f"); case "$*" in *"$n"*) printf "%s\tsha256:%s\n" "$(stat -f%z "$f")" "$(shasum -a 256 "$f" | cut -d" " -f1)"; break ;; esac; done ;;
    esac ;;
  "release upload") cp "$4" "$STUB_STATE/assets/$(basename "$4")" ;;
esac
exit 0'
stub xcrun '[ "${STUB_NOT_STAPLED:-0}" = 1 ] && exit 1; exit 0'
stub spctl 'exit 0'
stub codesign 'case "$*" in *-dvv*) echo "Authority=Developer ID Application: Test (TEAM)"; [ "${STUB_NO_RUNTIME:-0}" = 1 ] && echo "CodeDirectory flags=0x0(none)" || echo "CodeDirectory flags=0x10000(runtime)" ;; esac; exit 0'
stub hdiutil 'case "$1" in attach) while [ $# -gt 0 ]; do [ "$1" = "-mountpoint" ] && M="$2"; shift; done; mkdir -p "$M/Laydio.app/Contents/MacOS"; touch "$M/Laydio.app/Contents/MacOS/Laydio"; echo "$M" > "$STUB_STATE/mnt" ;; esac; exit 0'
stub lipo 'echo "${STUB_ARCH:-arm64}"'
stub plistbuddy 'case "$2" in *CFBundleShortVersionString) echo "${STUB_APP_VERSION:-0.1.50}" ;; *CFBundleVersion) echo 50 ;; *SUFeedURL) echo https://example.invalid/appcast.xml ;; *SUPublicEDKey) echo KEY ;; esac'
stub unzip 'case "$1" in -tq) exit 0 ;; -l) echo "Laydio.app/Contents/MacOS/Laydio" ;; -q) d=""; while [ $# -gt 0 ]; do [ "$1" = "-d" ] && d="$2"; shift; done; mkdir -p "$d/Laydio.app/Contents"; touch "$d/Laydio.app/Contents/Info.plist" ;; esac; exit 0'
stub python3 'case "$*" in *audit-dependencies*) [ "${STUB_AUDIT_FAIL:-0}" = 1 ] && exit 1; exit 0 ;; *check.py*) [ "${STUB_GUARD_FAIL:-0}" = 1 ] && exit 1; exit 0 ;; *) exec /usr/bin/python3 "$@" ;; esac'
export GH="$STUBS/gh" XCRUN="$STUBS/xcrun" SPCTL="$STUBS/spctl" CODESIGN="$STUBS/codesign" HDIUTIL="$STUBS/hdiutil" LIPO="$STUBS/lipo" PLISTBUDDY="$STUBS/plistbuddy" UNZIP="$STUBS/unzip" PYTHON3="$STUBS/python3"
# release.sh and update-feed.sh call python3 directly; the stand-in forwards everything except the two checks it replaces.
export PATH="$STUBS:$PATH"; export SETU_GUARD="$TMP/guard"

make_repo() {   # a fresh repository that passes every gate; $1 = folder
  local R="$1"; rm -rf "$R" "$TMP/origin.git"; mkdir -p "$R/Scripts" "$R/apple/dist" "$R/apple/.build/artifacts/sparkle/Sparkle/bin" "$R/ios/Scripts" "$R/docs/releases"
  git init -q --bare "$TMP/origin.git"; git -C "$R" init -q -b main; git -C "$R" remote add origin "$TMP/origin.git"; git -C "$R" config user.email t@example.invalid; git -C "$R" config user.name Test
  for f in verify-release-artifacts.sh release.sh update-feed.sh notes_html.py appcast_add.py; do cp "$SRC/Scripts/$f" "$R/Scripts/"; done
  printf '#!/bin/bash\nexit 0\n' > "$R/Scripts/check-no-secrets.sh"; printf '#!/bin/bash\nexit 0\n' > "$R/Scripts/check-size-budgets.sh"; chmod +x "$R/Scripts/check-no-secrets.sh" "$R"/Scripts/*.sh
  printf '#!/bin/bash\necho "sparkle:edSignature=\\"SIG\\" length=\\"5\\""\n' > "$R/apple/.build/artifacts/sparkle/Sparkle/bin/sign_update"; chmod +x "$R/apple/.build/artifacts/sparkle/Sparkle/bin/sign_update"
  echo 'VERSION = "1.0"' > "$R/ios/Scripts/generate-project.py"; echo 50 > "$R/apple/build-number.txt"
  printf '<?xml version="1.0"?>\n<rss><channel>\n</channel></rss>\n' > "$R/appcast.xml"
  printf '# Test release\n\n- Mac 0.1.50 works.\n' > "$R/docs/releases/t.md"; printf '| **Mac** | x | y |\n' > "$R/README.md"
  mkdir -p "$R/apple/Sources"; echo a > "$R/apple/Sources/a.swift"
  echo dmgbytes > "$R/apple/dist/LaydioMusicBeta-0.1.50-Mac.dmg"; echo zipbytes > "$R/apple/dist/LaydioMusicBeta-0.1.50-Mac.zip"; mkdir -p "$R/apple/dist/Laydio.app/Contents/MacOS"; touch "$R/apple/dist/Laydio.app/Contents/MacOS/Laydio"
  printf 'dist/\n.build/\n' > "$R/.gitignore"
  git -C "$R" add -A; git -C "$R" commit -qm init; git -C "$R" push -q origin main; git -C "$R" rev-parse HEAD > "$R/apple/dist/Laydio.commit"
}
verify() { ( cd "$1" && MAC=0.1.50 TAG=t NOTES=docs/releases/t.md Scripts/verify-release-artifacts.sh ) >"$TMP/out.txt" 2>&1; }
mutated() { grep -qE "release (create|upload|edit|delete)" "$GH_LOG" 2>/dev/null; }

R="$TMP/repo"
echo "A release that passes every gate"
make_repo "$R"; : > "$GH_LOG"; unset STUB_TAG_STATE
verify "$R" && ok "all checks pass" || { fail "a clean release was stopped"; sed 's/^/      /' "$TMP/out.txt" | tail -8; }

stops() {   # $1 description; the remaining arguments: the commands that break the repository (run in $R); the environment is set by the caller
  local what="$1"; shift; make_repo "$R"; : > "$GH_LOG"
  ( cd "$R" && eval "$@" ) >/dev/null 2>&1
  if verify "$R"; then fail "$what: the release was NOT stopped"; elif mutated; then fail "$what: it stopped, but GitHub had already been changed"; else ok "$what: stopped, nothing was uploaded"; fi
}
echo "Each gate stops the release"
stops "uncommitted change"            'echo b >> apple/Sources/a.swift'
stops "commit not pushed"             'echo b >> apple/Sources/a.swift; git add -A; git commit -qm more'
stops "app built from other code"     'echo b >> apple/Sources/a.swift; git add -A; git commit -qm more; git push -q origin main'
stops "disk image missing"            'rm apple/dist/LaydioMusicBeta-0.1.50-Mac.dmg'
stops "zip missing"                   'rm apple/dist/LaydioMusicBeta-0.1.50-Mac.zip'
stops "notes without the version"     'printf "# T\n\n- nothing\n" > docs/releases/t.md; git add -A; git commit -qm n; git push -q origin main; git rev-parse HEAD > apple/dist/Laydio.commit'
stops "pinned iPhone version changed" 'echo "VERSION = \"1.1\"" > ios/Scripts/generate-project.py; git add -A; git commit -qm v; git push -q origin main; git rev-parse HEAD > apple/dist/Laydio.commit'
stops "build not higher than the feed" 'printf "<rss><channel>\n    <item>\n      <sparkle:version>60</sparkle:version>\n      <sparkle:shortVersionString>0.1.40</sparkle:shortVersionString>\n    </item>\n</channel></rss>\n" > appcast.xml; git add -A; git commit -qm f; git push -q origin main; git rev-parse HEAD > apple/dist/Laydio.commit'
export STUB_NOT_STAPLED=1; stops "disk image not notarized" 'true'; unset STUB_NOT_STAPLED
export STUB_NO_RUNTIME=1; stops "Hardened Runtime off" 'true'; unset STUB_NO_RUNTIME
export STUB_ARCH=x86_64; stops "wrong architecture" 'true'; unset STUB_ARCH
export STUB_APP_VERSION=0.1.49; stops "app of another version" 'true'; unset STUB_APP_VERSION
export STUB_AUDIT_FAIL=1; stops "dependency report not clean" 'true'; unset STUB_AUDIT_FAIL
export STUB_GUARD_FAIL=1; stops "AI attribution found" 'true'; unset STUB_GUARD_FAIL
export STUB_TAG_STATE=published; stops "tag already published" 'true'; unset STUB_TAG_STATE

echo "The whole release, with stand-ins"
make_repo "$R"; : > "$GH_LOG"; rm -f "$STUB_STATE"/assets/*
if ( cd "$R" && UPLOAD_RETRY_SLEEP=0 MAC=0.1.50 Scripts/release.sh t docs/releases/t.md ) >"$TMP/rel.txt" 2>&1; then ok "release.sh finished"; else fail "release.sh failed"; tail -8 "$TMP/rel.txt" | sed 's/^/      /'; fi
ORDER="$(grep -oE "release (create|upload|edit)" "$GH_LOG" | tr '\n' ',')"
case "$ORDER" in "release create,release upload,release upload,release upload,release upload,release edit,") ok "draft, four uploads, then publish (in that order)" ;; *) fail "unexpected order of GitHub calls: $ORDER" ;; esac
grep -q -- "--draft " "$GH_LOG" && grep -q -- "--draft=false --latest" "$GH_LOG" && ok "created as a draft, published as the latest release" || fail "draft or latest flag missing"
grep -q "0.1.50" "$R/appcast.xml" && ok "the update feed lists the new version" || fail "the update feed was not updated"
grep -q "LaydioMusicBeta-0.1.50-Mac.dmg" "$R/README.md" && ok "the README links the disk image" || fail "the README was not updated"
git -C "$R" log --format=%B -1 | grep -qiE "co-authored|generated" && fail "the commit carries an attribution line" || ok "the commit has no attribution line"

echo; echo "$PASS passed, $FAIL failed"; [ "$FAIL" -eq 0 ]
