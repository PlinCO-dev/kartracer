#!/usr/bin/env python3
"""Builds build/web, ready to host anywhere, and copies it to play/, which the site serves at /godot/:
python3 godot/tools/export_web.py        GODOT is the engine binary.
Textures go in as WebP, at most 1024 pixels: a smaller download, and phones cannot read the desktop's
block compression. The .import files are put back afterwards."""
import glob, hashlib, json, os, re, shutil, subprocess, sys
R = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'); W = os.path.join(R, 'build', 'web'); shutil.rmtree(W, ignore_errors=True); os.makedirs(W)
G = os.environ.get('GODOT', 'godot')
def godot(*a):
    r = subprocess.run([G, '--headless', '--path', R, *a], capture_output=True, text=True, timeout=400)
    return [l for l in (r.stdout + r.stderr).splitlines() if 'ERROR' in l]
kept = {}
for f in glob.glob(os.path.join(R, 'assets', '**', '*.import'), recursive=True):
    old = open(f, 'rb').read(); s = old.decode('utf-8')
    # Block-compressed textures, and photographs that were stored without loss.
    if 'importer="texture"' not in s or not ('compress/mode=2' in s or (f.endswith('.jpg.import') and 'compress/mode=0' in s)): continue
    s = re.sub(r'compress/mode=\d', 'compress/mode=1', s); s = re.sub(r'compress/lossy_quality=[\d.]+', 'compress/lossy_quality=0.85', s); s = re.sub(r'process/size_limit=\d+', 'process/size_limit=1024', s)
    kept[f] = old; open(f, 'wb').write(s.encode('utf-8'))
try: bad = godot('--import') + godot('--export-release', 'Web', 'build/web/index.html')
finally:
    for f, old in kept.items(): open(f, 'wb').write(old)
if bad: print('\n'.join(bad[:10]))
P = lambda f: os.path.join(W, f)
for f in os.listdir(W):
    if f not in ('index.js', 'index.wasm', 'index.pck', 'index.audio.worklet.js', 'index.audio.position.worklet.js', 'index.icon.png', 'index.apple-touch-icon.png'): os.remove(P(f))
shutil.copy(os.path.join(R, 'audio', 'graph.js'), W); shutil.copy(os.path.join(R, 'tools', 'game.webmanifest'), W)
# The engine's parts end in .wasm, which the host then sends compressed: 10 MB in place of 32.
# Named after what is in them: just after an update a visitor could otherwise get one old part and one new one.
MAX, parts, total = 16 << 20, {}, 0
for f in ('index.wasm', 'index.pck'):
    d = open(P(f), 'rb').read(); total += len(d); names = []
    for i in range(0, len(d), MAX): c = d[i:i + MAX]; n = '%s-%d-%s.%s' % (f.split('.')[1], i // MAX, hashlib.sha256(c).hexdigest()[:10], 'wasm' if f == 'index.wasm' else 'bin'); open(P(n), 'wb').write(c); names.append(n)
    parts[f] = names; os.remove(P(f))
open(P('index.html'), 'w').write(open(os.path.join(R, 'tools', 'shell.html')).read().replace('$PARTS', json.dumps(parts)).replace('$TOTAL', str(total)))
print({f: os.path.getsize(P(f)) for f in sorted(os.listdir(W))})
S = os.path.join(R, '..', 'play'); shutil.rmtree(S, ignore_errors=True); shutil.copytree(W, S)
