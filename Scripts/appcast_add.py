#!/usr/bin/env python3
"""Adds one file of a release to the Sparkle update feed, unless the feed already offers that file.

  appcast_add.py FEED VERSION BUILD URL SIGN_ATTRIBUTES NOTES ARCH

NOTES is HTML (Scripts/notes_html.py turns the release notes into it).
ARCH is `arm64` (Apple silicon) or `x86_64` (Intel). An arm64 item carries `<sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>`
(Sparkle 2.9 and later), so an Intel Mac is never offered a file it cannot run.

Prints "added" or "already offered". Running it again for the same version and file changes nothing.
"""
import email.utils, html, os, re, sys

path, version, build, url, sign, notes, arch = sys.argv[1:8]
if arch not in ("arm64", "x86_64"):
    sys.exit(f"✘ architecture {arch!r} is not arm64 or x86_64")
old = open(path).read() if os.path.exists(path) else ""
items = re.findall(r"(?s)    <item>.*?</item>\n", old)

def is_arm(item): return "<sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>" in item
def of_version(item): return f"<sparkle:shortVersionString>{version}</sparkle:shortVersionString>" in item

if any(of_version(i) and is_arm(i) == (arch == "arm64") for i in items):
    print("already offered"); sys.exit(0)
# Sparkle offers the entry with the highest build, so a new one must be higher than every build of an older version already in the feed.
if not build.isdigit():
    sys.exit(f"✘ build {build!r} is not a whole number")
older = [int(b) for i in items if not of_version(i) for b in re.findall(r"<sparkle:version>(\d+)</sparkle:version>", i)]
if older and int(build) <= max(older):
    sys.exit(f"✘ build {build} is not higher than {max(older)}, the highest build the feed already offers for an older version")
requirement = "      <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>\n" if arch == "arm64" else ""
label = "Apple silicon" if arch == "arm64" else "Intel"
item = f"""    <item>
      <title>Laydio Music Beta {version} ({label})</title>
      <pubDate>{email.utils.formatdate(localtime=False)}</pubDate>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
{requirement}      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <description><![CDATA[{notes.replace(']]>', ']]&gt;')}]]></description>
      <enclosure url="{url}" type="application/octet-stream" {sign}/>
    </item>
"""
head = """<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Laydio Music Beta</title>
"""
open(path, "w").write(head + item + "".join(items) + "  </channel>\n</rss>\n")
print("added")
