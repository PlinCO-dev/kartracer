// node tools/track.mjs [id]: a preset, or a circuit of its own in tools/<id>.json. Turns it into the data the Godot game reads: centreline, racing line, grip and surface maps.
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { PRESETS, buildTrack, wrap } from '../../src/track.js';
import { solveLine, lineAt } from '../../src/line.js';
const id = process.argv[2] || 'home12', own = new URL(id + '.json', import.meta.url);
const def = existsSync(own) ? JSON.parse(readFileSync(own)) : PRESETS.find((p) => p.id === id), t = buildTrack(def), R = (a, d = 4) => Array.from(a, (v) => +v.toFixed(d));
const sp = { mu: 2.30, muF: 1, muR: 1, la: 0.61, lb: 0.44, brake: 0.38, F: 499, P: 2630, m: 170, roll: 0.17, drag: 0.0026, r: 0.66, vmax: 23.5 };
const ln = solveLine(t, sp, 3), o = [], v = [], k = [];
for (let i = 0; i < t.N; i++) { const q = lineAt(ln, i * t.ds); o.push(q.o); v.push(q.v); k.push(q.k); }
// 0 sealed concrete, 1 asphalt, 2 painted kerb, 3 dust
const cell = 0.2, pad = 2, x0 = t.box[0] - pad, y0 = t.box[1] - pad, w = Math.ceil((t.box[2] - x0 + pad) / cell), h = Math.ceil((t.box[3] - y0 + pad) / cell), g = new Uint8Array(w * h), s = new Uint8Array(w * h).fill(3);
const kerb = [new Uint8Array(t.N), new Uint8Array(t.N)], m = (a) => Math.round(a / t.ds);
// A circuit with modelled curbs has them on the inside of its tight corners only.
if (def.curb) { for (let i = 0; i < t.N; i++) if (Math.abs(t.k[i]) > 1 / def.curb.radius) for (let q = -m(def.curb.lead); q <= m(def.curb.lead); q++) kerb[t.k[i] > 0 ? 1 : 0][wrap(i + q, t.N)] = 1; }
else for (const c of t.turns) { const ins = c.sg > 0 ? 1 : 0, len = wrap(c.b - c.a, t.N); for (let q = Math.round(len * 0.2); q <= len * 0.85; q++) kerb[ins][wrap(c.a + q, t.N)] = 1; if (Math.abs(c.ang) > 0.9) for (let q = len; q <= len + m(5); q++) kerb[1 - ins][wrap(c.a + q, t.N)] = 1; }
const rnd = (a, b) => { const q = Math.sin(a * 12.9898 + b * 78.233) * 43758.5453; return q - Math.floor(q); };
// Every cell takes its values from the nearest stretch of track, so there are no holes.
for (let b = 0; b < h; b++) for (let a = 0; a < w; a++) {
  const X = x0 + (a + 0.5) * cell, Y = y0 + (b + 0.5) * cell, j = b * w + a; let i = 0, bd = 1e9; for (let q = 0; q < t.N; q++) { const e = (t.x[q] - X) ** 2 + (t.y[q] - Y) ** 2; if (e < bd) { bd = e; i = q; } }
  const n = (Y - t.y[i]) * t.tx[i] - (X - t.x[i]) * t.ty[i], off = n - o[i], line = Math.exp(-((off / 1.15) ** 2)), edge = Math.max(0, (Math.abs(n) - (t.hw - 1.5)) / 1.5), dust = Math.max(0, Math.min(1, edge * 1.1 + 0.35 * rnd(a >> 2, b >> 2) - line * 1.6)), on = t.hw - Math.abs(n) < (def.curb ? def.curb.width : 0.62) && kerb[n > 0 ? 1 : 0][i];
  s[j] = on ? 2 : dust > 0.42 ? 3 : 0; g[j] = Math.round(200 * (on ? 0.96 : 0.96 + 0.04 * line - 0.1 * dust));
}
const b64 = (a) => Buffer.from(a).toString('base64');
writeFileSync(new URL('../assets/' + def.id + '.json', import.meta.url), JSON.stringify({ id: def.id, name: def.name, n: t.N, ds: t.ds, length: t.L, half: t.hw, wall: def.wall || t.hw, x: R(t.x), y: R(t.y), tx: R(t.tx, 6), ty: R(t.ty, 6), line_o: R(o), line_v: R(v, 3), line_k: R(k, 5), line_t: ln.time, turns: t.turns.map((c) => ({ a: c.a, b: c.b, mid: c.mid, sg: c.sg, n: c.n })), box: t.box, kerb: kerb.map((q) => Array.from(q)), grip: { w, h, x: x0, y: y0, cell, data: b64(g), surface: b64(s) } }));
console.log(def.name, t.L.toFixed(1) + ' m', 'perfect', ln.time.toFixed(2), 'v', Math.min(...v).toFixed(1), Math.max(...v).toFixed(1), w, h, t.box);
