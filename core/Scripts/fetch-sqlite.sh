#!/bin/bash
# Fetches the official SQLite amalgamation (public domain) used on Android and Windows. Not checked in.
set -euo pipefail
cd "$(dirname "$0")/.."
V=3550000
t=$(mktemp -d)
SHA3=d1ae05ff834bde94ce8d795034d3727ea12fae09711b96703539ba580b824214   # SHA3-256 of the zip, as published on https://sqlite.org/download.html
curl -fsSL -o "$t/s.zip" "https://sqlite.org/2026/sqlite-amalgamation-$V.zip"
PY=$(command -v python3 || command -v python)
got=$("$PY" -c 'import hashlib,sys;print(hashlib.sha3_256(open(sys.argv[1],"rb").read()).hexdigest())' "$t/s.zip")
if [ "$got" != "$SHA3" ]; then echo "The SQLite download does not match its published checksum (got $got)." >&2; rm -rf "$t"; exit 1; fi
# Some Windows runners have no unzip; 7-Zip is there instead.
if command -v unzip >/dev/null; then unzip -q "$t/s.zip" -d "$t"; else 7z x -y -o"$t" "$t/s.zip" >/dev/null; fi
mkdir -p ThirdParty/SQLite3/include
cp "$t/sqlite-amalgamation-$V/sqlite3.c" ThirdParty/SQLite3/
cp "$t/sqlite-amalgamation-$V/sqlite3.h" ThirdParty/SQLite3/include/
printf 'module SQLite3 {\n  header "sqlite3.h"\n  export *\n}\n' > ThirdParty/SQLite3/include/module.modulemap
rm -rf "$t"
