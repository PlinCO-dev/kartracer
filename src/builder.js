// Track builder: drag corners, pull a straight to add one, drop tyres and slick patches.
import { buildTrack, cleanTrack, encodeTrack, decodeTrack } from './track.js';
import { solveLine } from './line.js';
import { makeSpec } from './physics.js';

const $ = (id) => document.getElementById(id);
export const drawTrack = (g, tr, sx, sy, k, { fill = '#8f8576', kerb = true, w = 0.5 } = {}) => {
  const path = (o) => { g.beginPath(); for (let i = 0; i <= tr.N; i += 1) { const q = i % tr.N, X = sx(tr.x[q] - tr.ty[q] * o), Y = sy(tr.y[q] + tr.tx[q] * o); i ? g.lineTo(X, Y) : g.moveTo(X, Y); } };
  g.lineJoin = 'round'; path(0); g.closePath(); g.strokeStyle = fill; g.lineWidth = tr.hw * 2 * k; g.stroke();
  if (kerb) for (const s of [-1, 1]) { path(s * (tr.hw + w / 2)); g.lineWidth = Math.max(1.5, w * k); g.strokeStyle = '#111215'; g.stroke(); g.setLineDash([1.15 * k, 1.15 * k]); g.strokeStyle = '#f0d312'; g.stroke(); g.setLineDash([]); }
};

export class Builder {
  constructor(app) {
    this.app = app; this.cv = $('b-canvas'); this.g = this.cv.getContext('2d'); this.view = { x: 0, y: 0, k: 6 }; this.tool = 'corner'; this.sel = -1; this.hist = []; this.fut = []; this.ptr = new Map(); this.showLine = true;
    const c = this.cv; c.addEventListener('pointerdown', (e) => this.down(e)); c.addEventListener('pointermove', (e) => this.move(e)); for (const t of ['pointerup', 'pointercancel']) c.addEventListener(t, (e) => this.up(e));
    c.addEventListener('wheel', (e) => { e.preventDefault(); this.zoom(Math.exp(-e.deltaY * 0.0014), e.offsetX, e.offsetY); }, { passive: false });
    this.ro = new ResizeObserver(() => this.size()); this.ro.observe(c);
    document.querySelectorAll('#b-tools [data-tool]').forEach((b) => b.addEventListener('click', () => { this.tool = b.dataset.tool; this.sel = -1; this.ui(); }));
    const on = (id, f, ev = 'click') => $(id).addEventListener(ev, f);
    on('b-undo', () => this.undo()); on('b-redo', () => this.redo());
    on('b-radius', (e) => { if (this.sel >= 0) { this.def.pts[this.sel][2] = +e.target.value; this.changed(false); } }, 'input'); on('b-radius', () => this.push(), 'change');
    on('b-width', (e) => { this.def.w = +e.target.value; this.changed(false); }, 'input'); on('b-width', () => this.push(), 'change');
    on('b-start', (e) => { this.def.f = +e.target.value; this.changed(false); }, 'input'); on('b-start', () => this.push(), 'change');
    on('b-env', (e) => { this.def.env = e.target.value; this.push(); this.changed(); }, 'change'); on('b-del', () => this.remove()); on('b-startline', () => { if (this.sel < 0) return; const n = this.def.pts.length, i = (this.sel + 1) % n; this.def.pts = [...this.def.pts.slice(i), ...this.def.pts.slice(0, i)]; this.def.f = 0.5; this.sel = n - 1; this.push(); this.changed(); });
    on('b-flip', () => { const d = this.def; d.pts = [...d.pts].reverse(); d.f = 1 - d.f; this.sel = -1; this.push(); this.changed(); });
    on('b-mirror', () => { for (const p of this.def.pts) p[0] = -p[0]; for (const p of this.def.props) p[1] = -p[1]; this.push(); this.changed(); });
    on('b-line', () => { this.showLine = !this.showLine; this.ui(); this.draw(); });
    on('b-fit', () => { this.fit(); this.draw(); });
    on('b-name', (e) => { this.def.name = e.target.value.slice(0, 28) || 'Untitled'; }, 'input');
    on('b-random', () => { this.load({ ...randomTrack(), name: this.def.name === 'Untitled' ? 'Surprise' : this.def.name, id: this.def.id, env: this.def.env }, true); });
    on('b-drive', () => { if (this.ok()) { this.save(true); app.start({ mode: 'attack', track: this.def, back: 'builder' }); } });
    on('b-save', async () => { if (!this.ok()) return; this.save(true); app.toast('Saved. It is in your track list now.'); });
    on('b-share', async () => { if (!this.ok()) return; this.save(true); const d = this.def, w = await app.net.put('tracks', d.id, { ...JSON.parse(JSON.stringify(d)), pts: JSON.stringify(d.pts), props: JSON.stringify(d.props), by: app.me.name, owner: app.me.id, at: Date.now() }); app.toast(w === 'shared' ? 'Shared. Everyone here can race it.' : 'Kept on this device. Send the code to share it.'); });
    on('b-copy', () => { const s = encodeTrack(this.def); $('b-code').value = s; navigator.clipboard?.writeText(s).then(() => app.toast('Track code copied.'), () => { $('b-code').select(); app.toast('Select the code and copy it.'); }); });
    on('b-paste', () => { const d = decodeTrack($('b-code').value); if (!d) return app.toast('That is not a track code.'); this.load(d, true); app.toast('Loaded ' + d.name + '.'); });
    addEventListener('keydown', (e) => { if (app.screen !== 'builder' || /INPUT|SELECT/.test(e.target.tagName)) return; const z = e.ctrlKey || e.metaKey; if (z && e.key.toLowerCase() === 'z') { e.preventDefault(); e.shiftKey ? this.redo() : this.undo(); } else if (z && e.key.toLowerCase() === 'y') this.redo(); else if (e.key === 'Delete' || e.key === 'Backspace') this.remove(); });
  }
  open(def) { this.load(def); }
  load(def, keep = false) { this.def = cleanTrack(JSON.parse(JSON.stringify(def))); this.sel = -1; this.selProp = null; this.tr = buildTrack(this.def); if (!keep) { this.hist = []; this.fut = []; } this.push(); this.size(); this.fit(); this.changed(); }
  save() { const d = this.def; if (!/^my-/.test(d.id)) d.id = 'my-' + Math.random().toString(36).slice(2, 9); d.by = this.app.me.name; d.note = Math.round(this.tr.L) + ' m, ' + this.tr.turns.length + ' turns'; this.app.saveTrack(JSON.parse(JSON.stringify(d))); }
  ok() { if (this.tr.problems.length) { this.app.toast(this.tr.problems[0].text); return false; } return true; }
  push() { const s = JSON.stringify(this.def); if (this.hist.at(-1) === s) return; this.hist.push(s); if (this.hist.length > 80) this.hist.shift(); this.fut = []; this.ui(); }
  undo() { if (this.hist.length < 2) return; this.selProp = null; this.fut.push(this.hist.pop()); this.def = JSON.parse(this.hist.at(-1)); this.sel = -1; this.changed(); }
  redo() { const s = this.fut.pop(); if (!s) return; this.selProp = null; this.hist.push(s); this.def = JSON.parse(s); this.sel = -1; this.changed(); }
  remove() { if (this.selProp != null) { this.def.props.splice(this.selProp, 1); this.selProp = null; } else if (this.sel >= 0) { if (this.def.pts.length <= 3) return this.app.toast('A loop needs at least three corners.'); this.def.pts.splice(this.sel, 1); this.sel = -1; } else return; this.push(); this.changed(); }
  changed(ui = true) { this.tr = buildTrack(this.def); clearTimeout(this.lt); this.line = null; this.lt = setTimeout(() => { if (!this.tr.problems.length) { this.line = solveLine(this.tr, makeSpec('club', 'adult')); this.ui(); this.draw(); } }, 220); if (ui) this.ui(); else this.stats(); this.draw(); }
  stats() {
    const t = this.tr, p = t.problems, im = this.app.set.units === 'mph';
    $('b-stats').textContent = p.length ? p[0].text : `${im ? Math.round(t.L * 3.281) + ' ft' : Math.round(t.L) + ' m'}, ${t.turns.length} turns${this.line ? ', perfect Club lap ' + this.line.time.toFixed(1) + ' s' : ''}`;
    $('b-stats').classList.toggle('bad', !!p.length); $('b-drive').disabled = $('b-save').disabled = $('b-share').disabled = !!p.length;
  }
  ui() {
    document.querySelectorAll('#b-tools [data-tool]').forEach((b) => b.setAttribute('aria-pressed', b.dataset.tool === this.tool)); $('b-line').setAttribute('aria-pressed', this.showLine);
    $('b-undo').disabled = this.hist.length < 2; $('b-redo').disabled = !this.fut.length; $('b-width').value = this.def.w; $('b-env').value = this.def.env || 'in'; $('b-start').value = this.def.f; if (document.activeElement !== $('b-name')) $('b-name').value = this.def.name;
    const s = this.sel >= 0; $('b-corner').hidden = !s && this.selProp == null; $('b-radius').disabled = $('b-startline').disabled = !s; if (s) $('b-radius').value = this.def.pts[this.sel][2];
    $('b-hint').textContent = { corner: 'Drag a corner to move it. Drag a + to add one. Tap a corner to change its radius.', tyre: 'Tap the track to stack tyres. Drag a stack to move it.', slick: 'Tap the track to spill a slick patch. Drag it to move it.' }[this.tool]; this.stats();
  }
  size() { const r = this.cv.getBoundingClientRect(), d = Math.min(2, devicePixelRatio || 1); if (!r.width) return; this.W = r.width; this.H = r.height; this.cv.width = r.width * d; this.cv.height = r.height * d; this.d = d; if (this.def) { if (!this.fitted) this.fit(); this.draw(); } }
  fit() { if (!this.W) return; const b = buildTrack(this.def).box; this.view.k = Math.min((this.W - 30) / (b[2] - b[0] + 2), (this.H - 30) / (b[3] - b[1] + 2)); this.view.x = (b[0] + b[2]) / 2; this.view.y = (b[1] + b[3]) / 2; this.fitted = true; }
  X = (x) => (x - this.view.x) * this.view.k + this.W / 2;
  Y = (y) => (y - this.view.y) * this.view.k + this.H / 2;
  inv(px, py) { return [(px - this.W / 2) / this.view.k + this.view.x, (py - this.H / 2) / this.view.k + this.view.y]; }
  zoom(f, px, py) { const a = this.inv(px, py); this.view.k = Math.max(1, Math.min(40, this.view.k * f)); const b = this.inv(px, py); this.view.x += a[0] - b[0]; this.view.y += a[1] - b[1]; this.draw(); }
  mids() { const P = this.def.pts; return P.map((p, i) => { const q = P[(i + 1) % P.length]; return [(p[0] + q[0]) / 2, (p[1] + q[1]) / 2]; }); }
  pick(list, px, py, r) { let b = -1, d = r * r; list.forEach((p, i) => { const e = (this.X(p[0]) - px) ** 2 + (this.Y(p[1]) - py) ** 2; if (e < d) { d = e; b = i; } }); return b; }
  down(e) {
    this.cv.setPointerCapture(e.pointerId); const px = e.offsetX, py = e.offsetY; this.ptr.set(e.pointerId, [px, py]); if (this.ptr.size === 2) { this.drag = null; const [a, b] = [...this.ptr.values()]; this.pinch = Math.hypot(a[0] - b[0], a[1] - b[1]); return; }
    const R = e.pointerType === 'touch' ? 28 : 16, w = this.inv(px, py); this.moved = false;
    if (this.tool === 'corner') {
      const i = this.pick(this.def.pts, px, py, R); if (i >= 0) { this.sel = i; this.selProp = null; this.drag = { i }; this.ui(); this.draw(); return; }
      const m = this.pick(this.mids(), px, py, R); if (m >= 0 && this.def.pts.length < 40) { this.drag = { add: m, at: [px, py] }; return; }
    } else {
      const i = this.pick(this.def.props.map((p) => [p[1], p[2]]), px, py, R); if (i >= 0) { this.selProp = i; this.sel = -1; this.drag = { prop: i }; this.ui(); this.draw(); return; }
      if (this.def.props.length < 40) { this.def.props.push([this.tool, +w[0].toFixed(1), +w[1].toFixed(1)]); this.selProp = this.def.props.length - 1; this.sel = -1; this.drag = { prop: this.selProp, fresh: true }; this.changed(); return; }
    }
    this.sel = -1; this.selProp = null; this.drag = { pan: [px, py, this.view.x, this.view.y] }; this.ui(); this.draw();
  }
  move(e) {
    if (!this.ptr.has(e.pointerId)) return; const px = e.offsetX, py = e.offsetY; this.ptr.set(e.pointerId, [px, py]);
    if (this.ptr.size === 2) { const [a, b] = [...this.ptr.values()], d = Math.hypot(a[0] - b[0], a[1] - b[1]); if (this.pinch) this.zoom(d / this.pinch, (a[0] + b[0]) / 2, (a[1] + b[1]) / 2); this.pinch = d; return; }
    const d = this.drag; if (!d) return; const w = this.inv(px, py), sn = (v, m) => Math.max(-m, Math.min(m, Math.round(v * 2) / 2));
    if (d.add != null) { if (Math.hypot(px - d.at[0], py - d.at[1]) < 6) return; this.def.pts.splice(d.add + 1, 0, [w[0], w[1], 8]); if (d.add === this.def.pts.length - 2) this.def.f = 0.5; this.sel = d.add + 1; this.drag = { i: this.sel }; this.moved = true; }
    if (this.drag.i != null) { const p = this.def.pts[this.drag.i]; p[0] = sn(w[0], 165); p[1] = sn(w[1], 115); this.moved = true; this.changed(false); if (d.add != null) this.ui(); }
    else if (d.prop != null) { const p = this.def.props[d.prop]; p[1] = sn(w[0], 168); p[2] = sn(w[1], 118); this.moved = true; this.changed(false); }
    else if (d.pan) { this.view.x = d.pan[2] - (px - d.pan[0]) / this.view.k; this.view.y = d.pan[3] - (py - d.pan[1]) / this.view.k; this.draw(); }
  }
  up(e) { this.ptr.delete(e.pointerId); if (this.ptr.size < 2) this.pinch = 0; if (this.drag && (this.moved || this.drag.fresh)) { this.push(); this.changed(); } this.drag = null; }
  draw() {
    if (!this.W || !this.tr) return; const { g, X, Y, tr } = this, k = this.view.k; g.setTransform(this.d, 0, 0, this.d, 0, 0); g.fillStyle = '#6f675b'; g.fillRect(0, 0, this.W, this.H);
    const st = k < 5 ? 10 : 5, a = this.inv(0, 0), b = this.inv(this.W, this.H); g.strokeStyle = 'rgba(0,0,0,.13)'; g.lineWidth = 1; g.beginPath(); for (let x = Math.ceil(a[0] / st) * st; x < b[0]; x += st) { g.moveTo(X(x), 0); g.lineTo(X(x), this.H); } for (let y = Math.ceil(a[1] / st) * st; y < b[1]; y += st) { g.moveTo(0, Y(y)); g.lineTo(this.W, Y(y)); } g.stroke();
    drawTrack(g, tr, X, Y, k, { fill: '#a59a88' });
    const bad = tr.problems.find((p) => p.type === 'overlap'); if (bad) { g.fillStyle = 'rgba(214,30,40,.55)'; for (const i of bad.at) { g.beginPath(); g.arc(X(tr.x[i]), Y(tr.y[i]), tr.hw * k * 0.5, 0, 7); g.fill(); } }
    for (const p of this.def.props) { g.beginPath(); g.arc(X(p[1]), Y(p[2]), (p[0] === 'slick' ? 1.6 : 0.55) * k, 0, 7); g.fillStyle = p[0] === 'slick' ? 'rgba(60,90,120,.65)' : '#1b1b1e'; g.fill(); if (p[0] === 'tyre') { g.beginPath(); g.arc(X(p[1]), Y(p[2]), 0.26 * k, 0, 7); g.fillStyle = '#a59a88'; g.fill(); } if (this.def.props[this.selProp] === p) { g.strokeStyle = '#fff'; g.lineWidth = 2; g.beginPath(); g.arc(X(p[1]), Y(p[2]), 1.9 * k, 0, 7); g.stroke(); } }
    if (this.showLine && this.line) { const l = this.line; g.lineWidth = Math.max(2, 0.35 * k); g.lineCap = 'round'; for (let i = 0; i < l.M; i++) { const j = (i + 1) % l.M, c = l.acc[i]; g.strokeStyle = c < -1 ? '#d21f2b' : c > 0.4 ? '#137a3e' : '#f7e24a'; g.beginPath(); g.moveTo(X(l.x[i]), Y(l.y[i])); g.lineTo(X(l.x[j]), Y(l.y[j])); g.stroke(); } }
    // Start line and direction.
    g.save(); g.translate(X(tr.x[0]), Y(tr.y[0])); g.rotate(Math.atan2(tr.ty[0], tr.tx[0])); const h = tr.hw * k; for (let i = 0; i < 10; i++) for (let j = 0; j < 2; j++) { g.fillStyle = (i + j) % 2 ? '#111' : '#fff'; g.fillRect((j - 1) * h / 5, -h + i * h / 5, h / 5, h / 5); } g.fillStyle = '#c2202c'; g.beginPath(); g.moveTo(h * 0.5, -h * 0.42); g.lineTo(h * 1.2, 0); g.lineTo(h * 0.5, h * 0.42); g.fill(); g.restore();
    g.textAlign = 'center'; g.textBaseline = 'middle'; g.font = `800 ${Math.max(12, Math.min(20, k * 2))}px "Saira Condensed", sans-serif`; for (const t of tr.turns) { const o = -t.sg * (tr.hw + 2.2); g.fillStyle = '#fff'; g.fillText(t.n, X(tr.x[t.mid] - tr.ty[t.mid] * o), Y(tr.y[t.mid] + tr.tx[t.mid] * o)); }
    if (this.tool === 'corner') {
      const P = this.def.pts; g.setLineDash([5, 5]); g.strokeStyle = 'rgba(255,255,255,.55)'; g.lineWidth = 1.3; g.beginPath(); P.forEach((p, i) => (i ? g.lineTo(X(p[0]), Y(p[1])) : g.moveTo(X(p[0]), Y(p[1])))); g.closePath(); g.stroke(); g.setLineDash([]);
      this.mids().forEach((p) => { g.fillStyle = '#15161a'; g.beginPath(); g.arc(X(p[0]), Y(p[1]), 8, 0, 7); g.fill(); g.strokeStyle = '#fff'; g.lineWidth = 1.8; g.beginPath(); g.moveTo(X(p[0]) - 4, Y(p[1])); g.lineTo(X(p[0]) + 4, Y(p[1])); g.moveTo(X(p[0]), Y(p[1]) - 4); g.lineTo(X(p[0]), Y(p[1]) + 4); g.stroke(); });
      const tight = tr.problems.find((p) => p.type === 'tight')?.corners || []; P.forEach((p, i) => { g.beginPath(); g.arc(X(p[0]), Y(p[1]), i === this.sel ? 13 : 10, 0, 7); g.fillStyle = tight.includes(i) ? '#d21f2b' : i === this.sel ? '#f0d312' : '#fff'; g.fill(); g.strokeStyle = '#15161a'; g.lineWidth = 3; g.stroke(); });
    }
  }
}

// Random loops: jitter points round an oval until one passes every check.
export function randomTrack() {
  for (let q = 0; q < 400; q++) {
    const n = 7 + Math.floor(Math.random() * 6), pts = Array.from({ length: n }, (_, i) => { const a = i / n * 6.283 + (Math.random() - 0.5) * 0.35, r = 0.5 + Math.random() * 0.55; return [Math.round(Math.cos(a) * 44 * r), Math.round(Math.sin(a) * 31 * r), 5 + Math.round(Math.random() * 6)]; });
    const d = { id: 'custom', name: 'Surprise', w: 7, f: 0.5, pts, props: [] }, t = buildTrack(d); if (!t.problems.length && t.L > 130 && t.turns.length > 5) return d;
  }
  return { id: 'custom', name: 'Oval', w: 8, f: 0.5, pts: [[24, 14, 11], [24, -14, 11], [-24, -14, 11], [-24, 14, 11]], props: [] };
}
