#!/usr/bin/env python3
"""Turns release notes (the small markdown the notes use: a # title, ## headings, - bullets, **bold**, `code`) into HTML for the update dialog.

  notes_html.py NOTES.md
"""
import html, re, sys

def inline(text):
    text = html.escape(text, quote=False)
    text = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", text)
    return re.sub(r"`(.+?)`", r"<code>\1</code>", text)

out, in_list = [], False
for line in open(sys.argv[1]).read().splitlines():
    if line.startswith("- "):
        if not in_list: out.append("<ul>"); in_list = True
        out.append(f"<li>{inline(line[2:])}</li>"); continue
    if in_list: out.append("</ul>"); in_list = False
    if line.startswith("## "): out.append(f"<h4>{inline(line[3:])}</h4>")
    elif line.startswith("# "): out.append(f"<h3>{inline(line[2:])}</h3>")
    elif line.strip(): out.append(f"<p>{inline(line)}</p>")
if in_list: out.append("</ul>")
print("".join(out))
