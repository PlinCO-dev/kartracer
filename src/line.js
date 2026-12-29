// The perfect lap: find the path across the track width that takes least time for
// this kart, then the speed it can carry at every metre.
import { G, tyreLimit } from './limits.js';
import { wrap, GRIP } from './track.js';

export function solveLine(tr, sp, quality = 2) {
  const M = Math.max(24, Math.round(Math.min(tr.L, 330 + tr.L * 0.2))), h = tr.L / M;
  const cx = new Float64Array(M), cy = new Float64Array(M), nx = new Float64Array(M), ny = new Float64Array(M);
  const lo = new Float64Array(M), hi = new Float64Array(M), edge = tr.out ? tr.hw - 0.1 : tr.hw - sp.r - 0.28;
  for (let i = 0; i < M; i++) {
    const f = i * h / tr.ds, a = Math.floor(f) % tr.N, b = (a + 1) % tr.N, u = f - Math.floor(f);
    cx[i] = tr.x[a] * (1 - u) + tr.x[b] * u; cy[i] = tr.y[a] * (1 - u) + tr.y[b] * u;
    const tx = tr.tx[a] * (1 - u) + tr.tx[b] * u, ty = tr.ty[a] * (1 - u) + tr.ty[b] * u, l = Math.hypot(tx, ty) || 1;
    nx[i] = -ty / l; ny[i] = tx / l; lo[i] = -edge; hi[i] = edge;
  }
  // Tyre stacks on the track squeeze the usable width to whichever side has more room.
  for (const p of tr.props) if (p[0] === 'tyre') for (let i = 0; i < M; i++) {
    const dx = p[1] - cx[i], dy = p[2] - cy[i], al = dx * ny[i] - dy * nx[i], o = dx * nx[i] + dy * ny[i], clear = 0.55 + sp.r + 0.3;
    if (Math.abs(al) < 2.6 && Math.abs(o) < tr.hw + 0.5) { if (o > 0) hi[i] = Math.max(lo[i] + 0.05, Math.min(hi[i], o - clear)); else lo[i] = Math.min(hi[i] - 0.05, Math.max(lo[i], o + clear)); }
  }
  const slick = tr.props.filter((p) => p[0] === 'slick');

  const relax = (o, lam) => {
    for (const st of [8, 4, 2, 1]) {
      const K = Math.floor(M / st); if (K < 8) continue;
      const id = Array.from({ length: K }, (_, q) => Math.floor(q * M / K)), l2 = lam * (st * h) ** 2;
      const X = id.map((i) => cx[i] + nx[i] * o[i]), Y = id.map((i) => cy[i] + ny[i] * o[i]);
      for (let it = 0; it < (st > 1 ? 160 : 90); it++) for (let q = 0; q < K; q++) {
        const i = id[q], a = (q + K - 1) % K, b = (q + 1) % K, c = (q + K - 2) % K, d = (q + 2) % K;
        const S1x = X[a] + X[b], S1y = Y[a] + Y[b], den = 6 + 2 * l2;
        const px = ((4 + l2) * S1x - X[c] - X[d]) / den, py = ((4 + l2) * S1y - Y[c] - Y[d]) / den;
        let v = (px - cx[i]) * nx[i] + (py - cy[i]) * ny[i]; v = o[i] + 1.45 * (v - o[i]);
        o[i] = v < lo[i] ? lo[i] : v > hi[i] ? hi[i] : v; X[q] = cx[i] + nx[i] * o[i]; Y[q] = cy[i] + ny[i] * o[i];
      }
      if (st > 1) for (let q = 0; q < K; q++) { const a = id[q], b = q + 1 < K ? id[q + 1] : M, ob = o[b % M]; for (let i = a + 1; i < b; i++) o[i] = o[a] + (ob - o[a]) * (i - a) / (b - a); }
    }
    return o;
  };

  const X = new Float64Array(M), Y = new Float64Array(M), D = new Float64Array(M), K = new Float64Array(M), V = new Float64Array(M), C = new Float64Array(M);
  const lim = tyreLimit(sp, GRIP[tr.base]);
  const lapTime = (o) => {
    for (let i = 0; i < M; i++) { X[i] = cx[i] + nx[i] * o[i]; Y[i] = cy[i] + ny[i] * o[i]; }
    for (let i = 0; i < M; i++) { const j = i + 1 < M ? i + 1 : 0; D[i] = Math.hypot(X[j] - X[i], Y[j] - Y[i]); }
    for (let i = 0; i < M; i++) {
      const a = (i + M - 2) % M, b = (i + 2) % M, ax = X[i] - X[a], ay = Y[i] - Y[a], bx = X[b] - X[i], by = Y[b] - Y[i];
      K[i] = Math.atan2(ax * by - ay * bx, ax * bx + ay * by) / (0.5 * (Math.hypot(ax, ay) + Math.hypot(bx, by)));
    }
    for (let i = 0; i < M; i++) {
      let g = lim.lat; for (const p of slick) if ((p[1] - X[i]) ** 2 + (p[2] - Y[i]) ** 2 < 2.6) g *= 0.45;
      C[i] = Math.min(lim.vmax, Math.sqrt(g / Math.max(1e-5, Math.abs(K[i])))); V[i] = C[i];
    }
    for (let q = 0, n = 2 * M; q < n; q++) {
      const i = q % M, j = (i + 1) % M, v = V[i], use = Math.min(1, v * v * Math.abs(K[i]) / lim.lat);
      const a = Math.min(lim.traction * Math.sqrt(1 - use * use), sp.F / sp.m, sp.P / Math.max(v, 1) / sp.m) - sp.roll - sp.drag * v * v;
      const w = Math.sqrt(Math.max(0.04, v * v + 2 * a * D[i])); if (w < V[j]) V[j] = w;
    }
    for (let q = 2 * M - 1; q >= 0; q--) {
      const j = q % M, i = (j + M - 1) % M, v = V[j], use = Math.min(1, v * v * Math.abs(K[j]) / lim.lat);
      const w = Math.sqrt(v * v + 2 * (lim.stop * Math.sqrt(1 - use * use) + sp.roll) * D[i]); if (w < V[i]) V[i] = w;
    }
    let T = 0; for (let i = 0; i < M; i++) T += 2 * D[i] / (V[i] + V[(i + 1) % M]);
    return T;
  };

  let best = null, bt = 1e9;
  for (const lam of [0, 0.002, 0.008, 0.03]) { const o = relax(new Float64Array(M), lam), t = lapTime(o); if (t < bt) { bt = t; best = o; } }
  // Polish on lap time itself: nudge stretches of the path and keep what is faster.
  const tryO = new Float64Array(M);
  for (let pass = 0; pass < quality; pass++) for (const w of [14, 8, 5]) for (let c = 0; c < M; c += Math.max(2, w >> 1)) for (const amp of [0.35, -0.35, 0.1, -0.1]) {
    tryO.set(best);
    for (let q = -w; q <= w; q++) { const i = wrap(c + q, M), v = best[i] + amp * (0.5 + 0.5 * Math.cos(Math.PI * q / w)); tryO[i] = v < lo[i] ? lo[i] : v > hi[i] ? hi[i] : v; }
    const t = lapTime(tryO); if (t < bt - 1e-5) { bt = t; best.set(tryO); }
  }
  lapTime(best);
  const t = new Float64Array(M + 1), acc = new Float64Array(M), head = new Float64Array(M);
  for (let i = 0; i < M; i++) {
    const j = (i + 1) % M; t[i + 1] = t[i] + 2 * D[i] / (V[i] + V[j]);
    acc[i] = (V[j] * V[j] - V[i] * V[i]) / (2 * D[i]); head[i] = Math.atan2(Y[j] - Y[(i + M - 1) % M], X[j] - X[(i + M - 1) % M]);
  }
  return { M, h, L: tr.L, o: best, x: X.slice(), y: Y.slice(), v: V.slice(), k: K.slice(), acc, t, head, time: bt };
}

// Interpolate the perfect lap by distance or by time.
export function lineAt(ln, s) {
  const f = wrap(s / ln.h, ln.M), i = Math.floor(f) % ln.M, j = (i + 1) % ln.M, u = f - Math.floor(f), mix = (a) => a[i] * (1 - u) + a[j] * u;
  return { i, x: mix(ln.x), y: mix(ln.y), v: mix(ln.v), o: mix(ln.o), k: mix(ln.k), acc: ln.acc[i], t: ln.t[i] + (ln.t[i + 1] - ln.t[i]) * u, h: ln.head[i] + Math.atan2(Math.sin(ln.head[j] - ln.head[i]), Math.cos(ln.head[j] - ln.head[i])) * u };
}
export function lineAtTime(ln, t) {
  t = wrap(t, ln.time); let a = 0, b = ln.M; while (b - a > 1) { const m = (a + b) >> 1; if (ln.t[m] <= t) a = m; else b = m; }
  return lineAt(ln, (a + (t - ln.t[a]) / (ln.t[a + 1] - ln.t[a] || 1)) * ln.h);
}
export { G };
