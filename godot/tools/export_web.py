#!/usr/bin/env python3
"""Builds build/web, ready to host anywhere: python3 godot/tools/export_web.py
GODOT is the engine binary."""
import json, os, shutil, subprocess, sys
R = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'); W = os.path.join(R, 'build', 'web'); shutil.rmtree(W, ignore_errors=True); os.makedirs(W)
r = subprocess.run([os.environ.get('GODOT', 'godot'), '--headless', '--path', R, '--export-release', 'Web', 'build/web/index.html'], capture_output=True, text=True, timeout=400); bad = [l for l in (r.stdout + r.stderr).splitlines() if 'ERROR' in l]
if bad: print('\n'.join(bad[:10]))
P = lambda f: os.path.join(W, f)
for f in os.listdir(W):
    if f not in ('index.js', 'index.wasm', 'index.pck', 'index.audio.worklet.js', 'index.audio.position.worklet.js'): os.remove(P(f))
shutil.copy(os.path.join(R, 'audio', 'graph.js'), W)
MAX, parts, total = 16 << 20, {}, 0
for f in ('index.wasm', 'index.pck'):
    d = open(P(f), 'rb').read(); total += len(d); names = []
    for i in range(0, len(d), MAX): n = '%s-%d.bin' % (f.split('.')[1], i // MAX); open(P(n), 'wb').write(d[i:i + MAX]); names.append(n)
    parts[f] = names; os.remove(P(f))
open(P('index.html'), 'w').write(open(os.path.join(R, 'tools', 'shell.html')).read().replace('$PARTS', json.dumps(parts)).replace('$TOTAL', str(total)))
print({f: os.path.getsize(P(f)) for f in sorted(os.listdir(W))})
