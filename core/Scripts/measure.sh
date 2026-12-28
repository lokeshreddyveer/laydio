#!/bin/bash
# Compiles portable-files.txt + Overlay/ for Android and lists the errors. This is the real target, so macOS-only blocks are left out as they should be.
cd "$(dirname "$0")/.."
export LAYDIO_ANDROID_LOG="$(mktemp "${TMPDIR:-/tmp}/laydio-android.XXXXXX")"
bash Scripts/android.sh > /dev/null
sed -E 's#[^ ]*/Sources/LaydioCore/Shared/##g; s#[^ ]*/apple/Sources/Laydio/##g' "$LAYDIO_ANDROID_LOG" > /tmp/laydio-core-measure.log
rm -f "$LAYDIO_ANDROID_LOG"
grep -E "^[^ ]+\.swift:[0-9]+:[0-9]+: error|^error:" /tmp/laydio-core-measure.log | sed -E 's/:[0-9]+:[0-9]+:/:/' | sort | uniq -c | sort -rn | head -${1:-30}
echo "errors: $(grep -c 'error:' /tmp/laydio-core-measure.log)"
