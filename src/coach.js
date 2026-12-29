// Lap recorder and coach. Compares a lap with the perfect lap metre by metre,
// splits the difference turn by turn and says what to change.
import { wrap } from './track.js';

export const REC_DT = 1 / 30;
export const newLap = () => ({ t: [], s: [], x: [], y: [], h: [], v: [], n: [], thr: [], brk: [], steer: [], slip: [], hit: [], time: 0 });
export function record(lap, t, k, inp) {
  const r = (v, d) => +v.toFixed(d);
  lap.t.push(r(t, 3)); lap.s.push(r(k.s, 2)); lap.x.push(r(k.x, 2)); lap.y.push(r(k.y, 2)); lap.h.push(r(k.h, 3)); lap.v.push(r(Math.hypot(k.vx, k.vy), 2)); lap.n.push(r(k.n, 2));
  lap.thr.push(r(inp.thr, 2)); lap.brk.push(r(inp.brk, 2)); lap.steer.push(r(inp.steer, 2)); lap.slip.push(r(k.slip, 2)); lap.hit.push(k.hit > 0 ? 1 : 0);
}
// Small version for sharing: ten frames a second, position and heading only.
export function packGhost(lap) {
  const o = []; for (let i = 0; i < lap.t.length; i += 3) o.push([Math.round(lap.t[i] * 100), Math.round(lap.x[i] * 100), Math.round(lap.y[i] * 100), Math.round(lap.h[i] * 100)]);
  return { time: +lap.time.toFixed(3), f: o.flat() };
}
export function unpackGhost(g) {
  if (!g || !Array.isArray(g.f) || g.f.length < 40 || g.f.length > 12000 || !g.f.every(Number.isFinite)) return null;
  const l = { t: [], x: [], y: [], h: [], time: +g.time || 0 };
  for (let i = 0; i + 3 < g.f.length; i += 4) { l.t.push(g.f[i] / 100); l.x.push(g.f[i + 1] / 100); l.y.push(g.f[i + 2] / 100); l.h.push(g.f[i + 3] / 100); }
  return l;
}
export function ghostAt(l, t) {
  let a = 0, b = l.t.length - 1; if (b < 1) return null; t = Math.max(l.t[0], Math.min(l.t[b], t));
  while (b - a > 1) { const m = (a + b) >> 1; if (l.t[m] <= t) a = m; else b = m; }
  const u = (t - l.t[a]) / (l.t[b] - l.t[a] || 1), dh = Math.atan2(Math.sin(l.h[b] - l.h[a]), Math.cos(l.h[b] - l.h[a]));
  return { x: l.x[a] + (l.x[b] - l.x[a]) * u, y: l.y[a] + (l.y[b] - l.y[a]) * u, h: l.h[a] + dh * u, i: a, u };
}

export function analyse(tr, ln, lap) {
  const M = ln.M, h = ln.h, n = lap.t.length;
  // Lap time at every metre, forward only.
  const T = new Float64Array(M + 1), V = new Float64Array(M), O = new Float64Array(M), SL = new Float64Array(M), HT = new Uint8Array(M);
  let j = 0; const S = new Float64Array(n); let acc = lap.s[0] > tr.L / 2 ? lap.s[0] - tr.L : lap.s[0];
  for (let i = 0; i < n; i++) { if (i) { let d = lap.s[i] - lap.s[i - 1]; if (d > tr.L / 2) d -= tr.L; if (d < -tr.L / 2) d += tr.L; acc = Math.max(acc, acc + d); } S[i] = acc; }
  for (let i = 0; i < M; i++) {
    const s = i * h; while (j < n - 2 && S[j + 1] < s) j++;
    const u = Math.max(0, Math.min(1, (s - S[j]) / (S[j + 1] - S[j] || 1))), mix = (a) => a[j] * (1 - u) + a[j + 1] * u;
    T[i] = mix(lap.t); V[i] = mix(lap.v); O[i] = mix(lap.n); SL[i] = Math.abs(lap.slip[j]); HT[i] = lap.hit[j];
  }
  T[0] = 0; T[M] = lap.time;
  for (let i = 1; i <= M; i++) if (T[i] < T[i - 1]) T[i] = T[i - 1];
  const delta = Array.from({ length: M + 1 }, (_, i) => T[i] - ln.t[i]);
  const A = new Float64Array(M); for (let i = 0; i < M; i++) { const a = wrap(i - 2, M), b = wrap(i + 2, M); A[i] = (V[b] ** 2 - V[a] ** 2) / (8 * h); }

  const tn = tr.turns.map((t) => ({ ...t, a: Math.round(t.a * tr.ds / h), b: Math.round(t.b * tr.ds / h) }));
  const turns = tn.map((t, q) => {
    const p = tn[(q + tn.length - 1) % tn.length], x = tn[(q + 1) % tn.length];
    const before = wrap(t.a - p.b, M) || 1, after = wrap(x.a - t.b, M) || 1;
    // Each turn owns most of the straight that follows it, because its exit decides that speed.
    const A0 = t.a - Math.round(before * 0.35), B0 = A0 + Math.round(before * 0.35) + wrap(t.b - t.a, M) + Math.round(after * 0.65);
    const it = []; for (let i = A0; i < B0; i++) it.push(wrap(i, M));
    let me = 0, id = 0; for (const i of it) { me += T[i + 1] - T[i]; id += ln.t[i + 1] - ln.t[i]; }
    let vi = it[0], vm = it[0]; for (const i of it.slice(0, Math.round(before * 0.35) + wrap(t.b - t.a, M) + 4)) { if (ln.v[i] < ln.v[vi]) vi = i; if (V[i] < V[vm]) vm = i; }
    // Clipping point: where the perfect line is nearest the inside.
    let ap = wrap(t.a, M), bo = -9; for (let i = t.a; i <= t.a + wrap(t.b - t.a, M); i++) { const w = wrap(i, M), v = ln.o[w] * t.sg; if (v > bo) { bo = v; ap = w; } }
    const ix = (i) => it.indexOf(i), look = [...Array.from({ length: Math.round(before * 0.6) }, (_, q2) => wrap(A0 - Math.round(before * 0.6) + q2, M)), ...it];
    const bp = (arr, stop) => { const e = look.indexOf(stop); let s0 = -1; for (let q2 = e; q2 >= 0; q2--) { if (arr[look[q2]] < -1.1) s0 = q2; else if (s0 >= 0 && arr[look[q2]] > -0.3) break; } return s0; };
    const gp = (arr, from) => { for (let q2 = Math.max(0, ix(from)); q2 < it.length; q2++) if (arr[it[q2]] > 0.45) return q2; return -1; };
    const bi = bp(ln.acc, vi), bm = bp(A, vm), gi = gp(ln.acc, vi), gm = gp(A, vm);
    const ex = it[Math.min(it.length - 1, Math.round(before * 0.35) + wrap(t.b - t.a, M) + 2)];
    const r = {
      n: t.n, sg: t.sg, from: A0, to: B0, apex: ap, lost: me - id, mine: me, ideal: id,
      vMin: V[vm], vMinIdeal: ln.v[vi], vExit: V[ex], vExitIdeal: ln.v[ex],
      brakeEarly: bi >= 0 && bm >= 0 ? (bi - bm) * h : bi < 0 && bm >= 0 ? null : 0, flat: bi < 0, lifted: bm >= 0,
      apexMiss: (ln.o[ap] - O[ap]) * t.sg, throttleLate: gi >= 0 && gm >= 0 ? (ix(it[gm]) - ix(it[gi])) * h : 0,
      slide: Math.max(...it.map((i) => SL[i])), hits: it.some((i) => HT[i]),
    };
    r.notes = notes(r); return r;
  });
  const lost = lap.time - ln.time;
  const score = Math.max(0, Math.min(100, Math.round(100 - (lost / ln.time) * 260)));
  let dev = 0; for (let i = 0; i < M; i++) dev += Math.abs(O[i] - ln.o[i]); dev /= M;
  return { lost, score, turns, delta, v: V, off: O, dev, lineScore: Math.round(Math.max(0, 100 - dev / tr.hw * 110)), ideal: ln.time, time: lap.time };
}

// Tips are data (kind + numbers) so the page can show them in the driver's units.
function notes(r) {
  const o = [];
  if (r.hits) o.push({ k: 'hit', w: 9 });
  if (r.flat && r.lifted && r.lost > 0.04) o.push({ k: 'flat', w: 5 });
  if (r.brakeEarly > 2) o.push({ k: 'early', w: 2 + r.brakeEarly * 0.5, d: r.brakeEarly });
  if (r.brakeEarly < -2 && r.lost > 0.05) o.push({ k: 'late', w: 2 - r.brakeEarly * 0.5, d: -r.brakeEarly });
  if (r.apexMiss > 0.8) o.push({ k: 'apex', w: 1.5 + r.apexMiss * 1.6, d: r.apexMiss });
  if (r.vMinIdeal - r.vMin > 0.5) o.push({ k: 'slow', w: 1 + (r.vMinIdeal - r.vMin) * 1.6, a: r.vMin, b: r.vMinIdeal });
  if (r.throttleLate > 2.5) o.push({ k: 'throttle', w: 1.5 + r.throttleLate * 0.45, d: r.throttleLate });
  if (r.slide > 0.3) o.push({ k: 'slide', w: 2 + r.slide * 6 });
  if (r.vExitIdeal - r.vExit > 0.7) o.push({ k: 'exit', w: 1 + (r.vExitIdeal - r.vExit), a: r.vExit, b: r.vExitIdeal });
  o.sort((a, b) => b.w - a.w);
  if (r.lost < 0.05 || !o.length) return r.lost < 0.05 ? [{ k: 'good' }] : [{ k: 'tidy' }];
  return o.slice(0, 3);
}
