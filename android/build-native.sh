#!/bin/bash
# Builds the Swift engine and the JNI file for arm64 and puts every .so the app needs into app/src/main/jniLibs.
set -euo pipefail
cd "$(dirname "$0")"
NDK="${ANDROID_NDK_HOME:-$HOME/Library/Android/sdk/ndk/android-ndk-r30}"
SDK="$HOME/Library/org.swift.swiftpm/swift-sdks/swift-6.4.3-RELEASE_android.artifactbundle/swift-android"
CONFIG="${1:-release}"
export LAYDIO_ANDROID_LOG="$(mktemp "${TMPDIR:-/tmp}/laydio-android.XXXXXX")"
bash ../core/Scripts/android.sh -c "$CONFIG" | tail -1
grep -q "Build complete" "$LAYDIO_ANDROID_LOG"
BIN=$(cd ../core && "$HOME/Library/Developer/Toolchains/swift-6.4.3-RELEASE.xctoolchain/usr/bin/swift" build --swift-sdk aarch64-unknown-linux-android28 -c "$CONFIG" --show-bin-path)
CORE="$BIN/libLaydioCore.so"
[ -f "$CORE" ] || { echo "libLaydioCore.so not found in $BIN" >&2; exit 1; }
rm -f "$LAYDIO_ANDROID_LOG"
OUT=app/src/main/jniLibs/arm64-v8a
rm -rf "$OUT" && mkdir -p "$OUT"
cp "$CORE" "$OUT/"
TOOLS="$NDK/toolchains/llvm/prebuilt/darwin-x86_64/bin"
"$TOOLS/aarch64-linux-android28-clang" -shared -fPIC -O2 -Wl,-z,max-page-size=16384 native/laydio_jni.c -L"$OUT" -lLaydioCore -o "$OUT/libLaydioJNI.so"
# The Swift runtime libraries and libc++, as far as they are actually needed.
SEARCH=("$SDK/swift-resources/usr/lib/swift-aarch64/android" "$NDK/toolchains/llvm/prebuilt/darwin-x86_64/sysroot/usr/lib/aarch64-linux-android")
added=1
while [ $added = 1 ]; do
  added=0
  for lib in "$OUT"/*.so; do
    for need in $("$TOOLS/llvm-readelf" -d "$lib" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p'); do
      [ -f "$OUT/$need" ] && continue
      for dir in "${SEARCH[@]}"; do
        if [ -f "$dir/$need" ]; then cp "$dir/$need" "$OUT/"; added=1; break; fi
      done
    done
  done
done
"$TOOLS/llvm-strip" --strip-unneeded "$OUT"/*.so
du -sh "$OUT"
