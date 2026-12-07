#!/usr/bin/env python3
"""Writes ios/SharedSources.txt: every Laydio source file the iPhone and iPad app compiles (all of them; platform-only code sits inside #if)."""
import os
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
SRC = os.path.join(ROOT, "..", "apple", "Sources", "Laydio")
files = sorted(os.path.relpath(os.path.join(dp, f), SRC) for dp, dn, fn in os.walk(SRC) for f in fn if f.endswith(".swift") and not os.path.relpath(dp, SRC).startswith("Generated"))
open(os.path.join(ROOT, "SharedSources.txt"), "w").write("\n".join(files) + "\n")
print(f"{len(files)} shared files")
