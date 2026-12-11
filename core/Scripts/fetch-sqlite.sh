#!/bin/bash
# Fetches the official SQLite amalgamation (public domain) used on Android and Windows. Not checked in.
set -euo pipefail
cd "$(dirname "$0")/.."
V=3550000
t=$(mktemp -d)
curl -fsSL -o "$t/s.zip" "https://sqlite.org/2026/sqlite-amalgamation-$V.zip"
# Some Windows runners have no unzip; 7-Zip is there instead.
if command -v unzip >/dev/null; then unzip -q "$t/s.zip" -d "$t"; else 7z x -y -o"$t" "$t/s.zip" >/dev/null; fi
mkdir -p ThirdParty/SQLite3/include
cp "$t/sqlite-amalgamation-$V/sqlite3.c" ThirdParty/SQLite3/
cp "$t/sqlite-amalgamation-$V/sqlite3.h" ThirdParty/SQLite3/include/
printf 'module SQLite3 {\n  header "sqlite3.h"\n  export *\n}\n' > ThirdParty/SQLite3/include/module.modulemap
rm -rf "$t"
