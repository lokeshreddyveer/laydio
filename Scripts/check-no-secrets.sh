#!/bin/bash
# Fails if a signing file, a private key or an API key shows up in files git can see. Prints no secret. Safe in CI (needs no key).
# usage: Scripts/check-no-secrets.sh
set -uo pipefail
cd "$(dirname "$0")/.."
FILES=$(git ls-files --cached --others --exclude-standard)
BAD=0
for f in $FILES; do
  case "$f" in
    *.p8|*.p12|*.pem|*.mobileprovision|*.provisionprofile|*.keystore|*.jks|.env*) echo "✘ signing or secret file is tracked: $f"; BAD=1 ;;
  esac
done
# Key-shaped text (PEM blocks, long hex or base64 values assigned to a key-like name) in text files.
HITS=$(printf '%s\n' $FILES | grep -vE '\.(png|jpg|jpeg|gif|icns|mlmodelc|bin|zip|a)$|^docs/' | xargs grep -lIE -e '-----BEGIN [A-Z ]*PRIVATE KEY-----' -e '(api[_-]?key|secret|token)[A-Za-z_]*[[:space:]]*[:=][[:space:]]*"[A-Za-z0-9_\-]{32,}"' 2>/dev/null || true)
if [ -n "$HITS" ]; then echo "✘ possible secret in:"; echo "$HITS" | sed 's/^/  /'; BAD=1; fi
[ "$BAD" = 0 ] && echo "✔ no secrets found in tracked files"
exit $BAD
