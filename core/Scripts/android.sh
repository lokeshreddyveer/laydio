#!/bin/bash
# Cross-compiles LaydioCore for Android (arm64). Needs the swift.org 6.4.3 toolchain, its Android SDK and NDK r30.
set -euo pipefail
cd "$(dirname "$0")/.."
export ANDROID_NDK_HOME="${ANDROID_NDK_HOME:-$HOME/Library/Android/sdk/ndk/android-ndk-r30}"
export ANDROID_NDK_ROOT="$ANDROID_NDK_HOME"
[ -d ThirdParty/SQLite3 ] || bash Scripts/fetch-sqlite.sh
bash Scripts/sync.sh >/dev/null
# One log per run (callers may name it with LAYDIO_ANDROID_LOG), so two builds never read each other's.
LOG="${LAYDIO_ANDROID_LOG:-$(mktemp "${TMPDIR:-/tmp}/laydio-android.XXXXXX")}"
"$HOME/Library/Developer/Toolchains/swift-6.4.3-RELEASE.xctoolchain/usr/bin/swift" build --swift-sdk aarch64-unknown-linux-android28 "$@" 2>&1 | perl -pe 's/\e\[[0-9;]*m//g' > "$LOG" || true
grep -E "^/.*error:|^error:|Build complete" "$LOG" | sed -E 's#.*/(Shared|Overlay)/##' | sort -u
