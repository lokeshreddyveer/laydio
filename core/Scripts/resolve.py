#!/usr/bin/env python3
"""Adds the defining file of each missing symbol to portable-files.txt until nothing more can be added. Never removes a file."""
import os, re, subprocess, collections
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
SRC = '../apple/Sources/Laydio'
HARD = {'SwiftUI','AppKit','UIKit','AVFoundation','AVKit','MediaPlayer','Accelerate','ShazamKit','Security','CryptoKit','WebKit','Network','CloudKit','UserNotifications','Speech','AppIntents','WidgetKit','ActivityKit','GroupActivities','JavaScriptCore'}
defs = {}
for root, _, files in os.walk(SRC):
    for f in files:
        if not f.endswith('.swift'): continue
        p = os.path.join(root, f); text = open(p).read()
        hard = set(re.findall(r'^import (\w+)', text, re.M)) & HARD
        for m in re.finditer(r'^(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|internal|final|nonisolated|indirect)\s+)*(?:class|struct|enum|actor|protocol|typealias|func|let|var)\s+(\w+)', text, re.M):
            defs.setdefault(m.group(1), (os.path.relpath(p, SRC), hard))
while True:
    subprocess.run('bash Scripts/measure.sh >/dev/null', shell=True, check=True)
    log = open('/tmp/laydio-core-measure.log').read()
    missing = collections.Counter(re.findall(r"cannot find (?:type )?'(\w+)' in scope", log))
    have = set(open('portable-files.txt').read().split())
    skip = set(open('excluded.txt').read().split()) if os.path.exists('excluded.txt') else set()
    add = {defs[s][0] for s in missing if s in defs and not defs[s][1] and defs[s][0] not in have | skip}
    print('errors', log.count('error:'), 'adding', len(add), flush=True)
    if not add: break
    open('portable-files.txt', 'w').write('\n'.join(sorted(have | add)) + '\n')
print('BLOCKED:')
for s, n in missing.most_common(40): print(f'  {n:3} {s} -> {defs.get(s, ("?", set()))}')
