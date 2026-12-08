#!/bin/bash
# Links every file in portable-files.txt (paths under apple/Sources/Laydio) into Sources/LaydioCore/Shared as a hard link (the same file, not a copy).
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf Sources/LaydioCore/Shared Sources/LaydioCore/Overlay
mkdir -p Sources/LaydioCore/Shared
ln -s ../../Overlay Sources/LaydioCore/Overlay
while IFS= read -r f; do
  f=${f%$'\r'}   # a Windows checkout adds CR
  [ -z "$f" ] && continue
  mkdir -p "Sources/LaydioCore/Shared/$(dirname "$f")"
  ln "../apple/Sources/Laydio/$f" "Sources/LaydioCore/Shared/$f"   # hard link: SwiftPM skips symlinked files
done < portable-files.txt
echo "linked $(wc -l < portable-files.txt | tr -d ' ') shared files + overlay"
