#!/usr/bin/env python3
"""Prints "<version> <build>" and advances the shared build counter (one per build, Mac and iOS alike).
Version is 0.1.<build>. Pass --peek to read without advancing."""
import sys, pathlib
f = pathlib.Path(__file__).resolve().parent.parent / "build-number.txt"
n = int(f.read_text().strip()) if f.exists() else 0
if "--peek" not in sys.argv:
    n += 1
    f.write_text(f"{n}\n")
print(f"0.1.{n} {n}")
