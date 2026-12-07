#!/usr/bin/env python3
"""Checks every pinned Swift package of the Apple app against the public OSV vulnerability database.

  Scripts/audit-dependencies.py [--strict]

Exit 0: clean. 1: a known vulnerability. 2: unknown (offline, the lookup failed, or a pin has no version), which stops a release like a vulnerability does.
Only the public package address and version are sent; nothing of this project.
"""
import json, sys, urllib.request, pathlib

root = pathlib.Path(__file__).resolve().parent.parent
resolved = root / "apple" / "Package.resolved"
if not resolved.exists():
    print("✘ apple/Package.resolved is missing"); sys.exit(2)
pins = json.loads(resolved.read_text())["pins"]
vulnerable, unknown = [], []
for pin in pins:
    name, version = pin["location"], pin["state"].get("version")
    if not version:
        unknown.append(f"{pin['identity']}: pinned to a branch or revision, not a version"); continue
    body = json.dumps({"version": version, "package": {"name": name.removesuffix(".git"), "ecosystem": "SwiftURL"}}).encode()
    try:
        req = urllib.request.Request("https://api.osv.dev/v1/query", data=body, headers={"Content-Type": "application/json"})
        found = json.load(urllib.request.urlopen(req, timeout=30)).get("vulns", [])
    except Exception as e:
        unknown.append(f"{pin['identity']} {version}: lookup failed ({e})"); continue
    if found:
        vulnerable.append(f"{pin['identity']} {version}: " + ", ".join(v["id"] for v in found))
    else:
        print(f"  ✔ {pin['identity']} {version}: no known vulnerabilities")
for line in vulnerable: print(f"  ✘ {line}")
for line in unknown: print(f"  ? {line}")
sys.exit(1 if vulnerable else 2 if unknown else 0)
