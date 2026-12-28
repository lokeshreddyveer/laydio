#!/bin/bash
# Fails when a release artifact is larger than its budget in Scripts/size-budgets.txt, when the Mac program was shipped with its full symbol table,
# or when the matching dSYM is missing or belongs to another build. Read-only. Artifacts that were not built are skipped, not failed.
#
#   Scripts/check-size-budgets.sh [mac-app] [dmg] [zip] [apk]      (defaults: apple/dist and android/app/build/outputs; an empty fourth argument skips the APK)
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; cd "$ROOT"
APP="${1:-apple/dist/Laydio.app}"; DMG="${2:-$(ls apple/dist/*-Mac.dmg 2>/dev/null | tail -1)}"; ZIP="${3:-$(ls apple/dist/*-Mac.zip 2>/dev/null | tail -1)}"
APK="${4-$(ls android/app/build/outputs/apk/release/*.apk 2>/dev/null | tail -1)}"
get() { grep -E "^$1=" Scripts/size-budgets.txt | cut -d= -f2; }
size() { stat -f%z "$1" 2>/dev/null || stat -c%s "$1"; }
FAILED=0
ok()  { echo "  ✔ $1"; }
bad() { echo "  ✘ $1"; FAILED=$((FAILED + 1)); }
check() { # label file budget-key
  local n; [ -n "$2" ] && [ -e "$2" ] || { echo "  - $1: not built, skipped"; return; }
  n="$(size "$2")"; local max; max="$(get "$3")"
  if [ "$n" -le "$max" ]; then ok "$1: $n bytes (budget $max)"; else bad "$1: $n bytes is over the budget of $max"; fi
}
echo "Sizes"
BIN="$APP/Contents/MacOS/Laydio"
check "Mac program" "$BIN" mac_executable_max
[ -d "$APP" ] && { n=$(( $(du -sk "$APP" | cut -f1) * 1024 )); max="$(get mac_app_max)"; [ "$n" -le "$max" ] && ok "Mac app folder: $n bytes (budget $max)" || bad "Mac app folder: $n bytes is over the budget of $max"; }
check "disk image" "$DMG" mac_dmg_max
check "update zip" "$ZIP" mac_zip_max
check "Android APK" "$APK" android_apk_max
if [ -f "$BIN" ]; then
  echo "Symbols"
  N="$(nm -a "$BIN" 2>/dev/null | wc -l | tr -d ' ')"
  [ "$N" -le "$(get mac_symbols_max)" ] && ok "the program is stripped ($N symbol-table entries)" || bad "the program carries $N symbol-table entries: it was not stripped before signing"
  DSYM="${DSYM:-apple/dist/Laydio.app.dSYM}"
  if [ -d "$DSYM" ]; then
    A="$(dwarfdump --uuid "$BIN" | awk '{print $2}' | head -1)"; B="$(dwarfdump --uuid "$DSYM" | awk '{print $2}' | head -1)"
    [ -n "$A" ] && [ "$A" = "$B" ] && ok "the dSYM matches the program ($A)" || bad "the dSYM does not match the program ($A against $B)"
  else bad "$DSYM is missing: crash reports from this build could not be read"; fi
fi
[ "$FAILED" -eq 0 ] && { echo "Size budgets: all met"; exit 0; } || { echo "Size budgets: $FAILED failed"; exit 1; }
