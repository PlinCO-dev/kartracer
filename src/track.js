// Track geometry. A track is a closed loop of corners; each corner has a radius,
// so a layout is always straights joined by clean arcs, like real barrier runs.
// Coordinates are metres, seen from above: x to the right, y down the page.
// Lateral offsets are positive to the driver's right.

const PX = 0.095; // metres per pixel on the photographed venue map
const m = (x, y, r) => [+((x - 610) * PX).toFixed(1), +((y - 1150) * PX).toFixed(1), r];

export const PRESETS = [
  {
    id: 'parkland', name: 'Parkland', by: 'House', note: 'Outdoor asphalt, fast and flowing', env: 'out', w: 9, f: 0.4,
    pts: [[118, 62, 20], [128, 30, 16], [92, 14, 14], [104, -18, 15], [138, -34, 15], [122, -72, 20], [58, -76, 26], [40, -40, 15], [6, -34, 14], [-2, -72, 18], [-62, -78, 24], [-92, -44, 18], [-60, -18, 13], [-22, -8, 13], [-24, 16, 12], [-66, 14, 14], [-104, 0, 16], [-128, 34, 20], [-104, 62, 20]],
    props: [],
  },
  {
    id: 'millbrook', name: 'Millbrook', by: 'House', note: 'Outdoor club circuit, hairpins and a long run', env: 'out', w: 8.5, f: 0.45,
    pts: [[84, 44, 15], [84, 12, 13], [50, 6, 12], [48, -20, 12], [84, -26, 13], [80, -54, 14], [18, -54, 16], [8, -22, 13], [-22, -20, 12], [-30, -52, 14], [-80, -52, 17], [-84, -12, 15], [-46, 2, 13], [-50, 18, 9], [-86, 18, 11], [-86, 44, 12]],
    props: [],
  },
  {
    id: 'home12', name: 'Home Twelve', by: 'House', note: 'The 12-turn layout from the venue map',
    w: 7, f: 0.42,
    pts: [m(895, 1395, 9), m(895, 1205, 9), m(1025, 1100, 7), m(1025, 905, 8.5), m(782, 905, 9), m(690, 1018, 8),
      m(550, 1018, 8), m(458, 899, 9), m(190, 899, 9), m(190, 1140, 8.5), m(635, 1140, 5.8), m(635, 1262, 5.8), m(185, 1262, 6.3), m(185, 1395, 6.3)],
    props: [],
  },
  {
    id: 'cadet', name: 'Cadet Bean', by: 'House', note: 'Short and wide, ideal for first laps',
    w: 7.5, f: 0.5,
    pts: [[22, 13, 9], [22, -13, 9], [4, -13, 8], [-2, -4, 8], [-10, -13, 7], [-24, -13, 9], [-24, 13, 9]],
    props: [],
  },
  {
    id: 'zipper', name: 'The Zipper', by: 'House', note: 'Hairpin after hairpin, all about exits',
    w: 6.5, f: 0.5,
    pts: [[38, 24, 6], [38, 12, 6], [-14, 12, 6], [-14, 0, 6], [30, 0, 6], [30, -12, 6], [-14, -12, 6], [-14, -24, 6], [-34, -24, 8], [-26, -6, 14], [-34, 8, 12], [-30, 24, 8]],
    props: [],
  },
  {
    id: 'longhaul', name: 'Long Haul', by: 'House', note: 'Big straights for the fast karts',
    w: 8, f: 0.35,
    pts: [[58, 28, 12], [58, 4, 9], [30, 4, 9], [30, -10, 9], [58, -14, 9], [56, -32, 10], [8, -32, 14], [-8, -18, 12], [-26, -32, 12], [-58, -32, 14], [-58, 28, 16]],
    props: [],
  },
  {
    id: 'bowl', name: 'Drift Bowl', by: 'House', note: 'Open sweepers made for sliding',
    w: 9.5, f: 0.5,
    pts: [[34, 20, 15], [34, -20, 15], [8, -20, 13], [0, 0, 11], [-10, -20, 13], [-36, -20, 15], [-36, 20, 15]],
    props: [],
  },
];

export const DS = 0.5;
const hyp = Math.hypot;

export function cleanTrack(t) {
  const n = (v, lo, hi, d) => (Number.isFinite(+v) ? Math.min(hi, Math.max(lo, +v)) : d);
  if (!t || !Array.isArray(t.pts) || t.pts.length < 3) return null;
  return {
    id: String(t.id || 'custom').replace(/[^\w-]/g, '').slice(0, 40) || 'custom',
    env: t.env === 'out' ? 'out' : 'in', name: String(t.name || 'Untitled').slice(0, 28), by: String(t.by || '').slice(0, 20), note: String(t.note || '').slice(0, 60),
    w: n(t.w, 5, 12, 7), f: n(t.f, 0.05, 0.95, 0.5),
    pts: t.pts.slice(0, 40).map((p) => [n(p?.[0], -170, 170, 0), n(p?.[1], -120, 120, 0), n(p?.[2], 3, 40, 8)]),
    props: (Array.isArray(t.props) ? t.props : []).slice(0, 40).map((p) => [p?.[0] === 'slick' ? 'slick' : 'tyre', n(p?.[1], -170, 170, 0), n(p?.[2], -120, 120, 0)]),
  };
}

// Corner fillets, then an even resample every DS metres starting at the start line.
export function buildTrack(def) {
  const P = def.pts, n = P.length, hw = def.w / 2;
  const len = P.map((p, i) => { const q = P[(i + 1) % n]; return hyp(q[0] - p[0], q[1] - p[1]) || 1e-6; });
  const dir = P.map((p, i) => { const q = P[(i + 1) % n]; return [(q[0] - p[0]) / len[i], (q[1] - p[1]) / len[i]]; });
  const cor = P.map((p, i) => {
    const a = dir[(i + n - 1) % n], b = dir[i];
    const cr = a[0] * b[1] - a[1] * b[0], dt = a[0] * b[0] + a[1] * b[1];
    const th = Math.atan2(cr, dt), tan = Math.tan(Math.min(Math.abs(th), 3.0) / 2);
    return { th, tan, t: p[2] * tan };
  });
  const sc = cor.map((c, i) => {
    const e0 = (i + n - 1) % n, prev = cor[e0], next = cor[(i + 1) % n];
    return Math.min(1, len[e0] * 0.995 / (c.t + prev.t + 1e-9), len[i] * 0.995 / (c.t + next.t + 1e-9));
  });
  cor.forEach((c, i) => { c.t *= sc[i]; c.r = c.tan > 1e-6 ? c.t / c.tan : 1e6; });

  const raw = [];
  const last = n - 1, pl = P[last];
  const a0 = cor[last].t, a1 = len[last] - cor[0].t, sd = a0 + (a1 - a0) * def.f;
  const S = [pl[0] + dir[last][0] * sd, pl[1] + dir[last][1] * sd];
  raw.push(S);
  for (let i = 0; i < n; i++) {
    const c = cor[i], p = P[i], d = dir[(i + n - 1) % n];
    const bx = p[0] - d[0] * c.t, by = p[1] - d[1] * c.t;
    if (Math.abs(c.th) < 1e-3) { raw.push([p[0], p[1]]); continue; }
    const sg = Math.sign(c.th), cx = bx - d[1] * sg * c.r, cy = by + d[0] * sg * c.r;
    const k = Math.max(2, Math.ceil(Math.abs(c.th) * c.r / 0.25)), h0 = Math.atan2(d[1], d[0]);
    for (let j = 0; j <= k; j++) {
      const h = h0 + c.th * j / k;
      raw.push([cx + Math.sin(h) * sg * c.r, cy - Math.cos(h) * sg * c.r]);
    }
  }
  raw.push(S);
  const cum = [0];
  for (let i = 1; i < raw.length; i++) cum.push(cum[i - 1] + hyp(raw[i][0] - raw[i - 1][0], raw[i][1] - raw[i - 1][1]));
  const L = cum[cum.length - 1], N = Math.max(24, Math.round(L / DS)), ds = L / N;
  const x = new Float64Array(N), y = new Float64Array(N), tx = new Float64Array(N), ty = new Float64Array(N), k = new Float64Array(N);
  for (let i = 0, j = 0; i < N; i++) {
    const s = i * ds;
    while (cum[j + 1] < s) j++;
    const u = (s - cum[j]) / (cum[j + 1] - cum[j] || 1);
    x[i] = raw[j][0] + (raw[j + 1][0] - raw[j][0]) * u; y[i] = raw[j][1] + (raw[j + 1][1] - raw[j][1]) * u;
  }
  for (let i = 0; i < N; i++) {
    const a = (i + N - 1) % N, b = (i + 1) % N, dx = x[b] - x[a], dy = y[b] - y[a], l = hyp(dx, dy) || 1;
    tx[i] = dx / l; ty[i] = dy / l;
  }
  for (let i = 0; i < N; i++) {
    const a = (i + N - 2) % N, b = (i + 2) % N;
    k[i] = Math.atan2(tx[a] * ty[b] - ty[a] * tx[b], tx[a] * tx[b] + ty[a] * ty[b]) / (4 * ds);
  }
  const tr = { def, N, ds, L, hw, x, y, tx, ty, k, cor, props: def.props || [], out: def.env === 'out' };
  tr.base = tr.out ? 'asphalt' : 'concrete';
  tr.turns = findTurns(tr);
  let x0 = 1e9, x1 = -1e9, y0 = 1e9, y1 = -1e9;
  for (let i = 0; i < N; i++) { x0 = Math.min(x0, x[i]); x1 = Math.max(x1, x[i]); y0 = Math.min(y0, y[i]); y1 = Math.max(y1, y[i]); }
  tr.box = [x0 - hw, y0 - hw, x1 + hw, y1 + hw];
  tr.problems = validate(tr);
  runoff(tr); kerbs(tr);
  return tr;
}

// Outdoors the barriers stand back from the asphalt. Each side goes as wide as it can
// without crossing the inside of a bend or another part of the lap.
const RUN = 7.5;
function runoff(t) {
  const { N, x, y, tx, ty, hw } = t; t.run = [new Float32Array(N), new Float32Array(N)]; if (!t.out) return;
  const q = 4, near = (px, py, d) => { const d2 = d * d; for (let i = 0; i < N; i += 2) if ((x[i] - px) ** 2 + (y[i] - py) ** 2 < d2) return true; return false; };
  for (const s of [0, 1]) {
    const sg = s ? 1 : -1, r = t.run[s], c = [];
    for (let i = 0; i < N; i += q) { let w = 0; while (w < RUN) { const o = (hw + w + 0.6) * sg; if (near(x[i] - ty[i] * o, y[i] + tx[i] * o, (hw + w + 0.6) * 0.985 - 0.05)) break; w += 0.5; } c.push(Math.max(0, w - 0.4)); }
    const m = c.length, lo = c.map((_, i) => { let v = 1e9; for (let k = -5; k <= 5; k++) v = Math.min(v, c[wrap(i + k, m)]); return v; }), sm = lo.map((_, i) => { let v = 0; for (let k = -5; k <= 5; k++) v += lo[wrap(i + k, m)]; return v / 11; });
    for (let i = 0; i < N; i++) { const a = Math.min(m - 1, Math.floor(i / q)), u = Math.min(1, (i - a * q) / q); r[i] = sm[a] * (1 - u) + sm[(a + 1) % m] * u; }
  }
}
// Kerbs: inside of every bend, and outside where karts run wide on the way out.
export const KERB = 0.95;
function kerbs(t) {
  t.kerb = [new Uint8Array(t.N), new Uint8Array(t.N)]; if (!t.out) return; const m = (v) => Math.round(v / t.ds);
  for (const c of t.turns) { const ins = c.sg > 0 ? 1 : 0, len = wrap(c.b - c.a, t.N); for (let k = -m(3); k <= len + m(2); k++) t.kerb[ins][wrap(c.a + k, t.N)] = 1; if (Math.abs(c.ang) > 0.6) for (let k = Math.round(len * 0.75); k <= len + m(13); k++) t.kerb[1 - ins][wrap(c.a + k, t.N)] = 1; }
}
export const GRIP = { asphalt: 1, concrete: 0.9, kerb: 0.93, grass: 0.5, wet: 0.45 };
export function surface(t, i, n, x, y) {
  for (const p of t.props) if (p[0] === 'slick' && (p[1] - x) ** 2 + (p[2] - y) ** 2 < 2.56) return 'wet';
  const o = Math.abs(n) - t.hw; if (!t.out || o < 0.05) return t.base; return o < KERB && t.kerb[n > 0 ? 1 : 0][i] ? 'kerb' : 'grass';
}
export const wallAt = (t, i, n) => t.hw + t.run[n > 0 ? 1 : 0][i];

function findTurns(t) {
  const out = []; const { N, k, ds } = t; const bend = (i) => Math.abs(k[(i + N) % N]) > 0.012;
  let st = 0; while (st < N && bend(st)) st++;
  let cur = null;
  for (let q = 0; q < N; q++) {
    const i = (st + q) % N;
    if (bend(i)) {
      const sg = Math.sign(k[i]);
      if (cur && cur.sg === sg && q - cur.b <= 2.5 / ds) { cur.b = q; cur.ang += k[i] * ds; } else { cur = { sg, a: q, b: q, ang: k[i] * ds }; out.push(cur); }
    }
  }
  return out.filter((c) => Math.abs(c.ang) > 0.2).map((c) => ({ a: (st + c.a) % N, b: (st + c.b) % N, mid: (st + Math.round((c.a + c.b) / 2)) % N, sg: c.sg, ang: c.ang }))
    .sort((p, q) => p.mid - q.mid).map((c, i) => ({ ...c, n: i + 1 }));
}

function validate(t) {
  const out = [], { N, x, y, hw, ds } = t, st = 2, need = t.hw * 2 + 0.8;
  const bad = [];
  for (let i = 0; i < N; i += st) for (let j = i + st; j < N; j += st) {
    const gap = Math.min(j - i, N - (j - i)) * ds;
    const d = hyp(x[i] - x[j], y[i] - y[j]);
    if (d < need && gap > Math.max(need * 1.75, d * 1.75)) bad.push(i, j);
  }
  if (bad.length) out.push({ type: 'overlap', at: [...new Set(bad)], text: 'Two parts of the track touch. Move them apart.' });
  const tight = t.cor.map((c, i) => (Math.abs(c.th) > 0.15 && c.r < hw + 0.7 ? i : -1)).filter((i) => i >= 0);
  if (tight.length) out.push({ type: 'tight', corners: tight, text: 'A corner is too tight for the track width. Widen its radius or give it more room.' });
  if (t.L < 60) out.push({ type: 'short', text: 'The lap is under 60 m. Stretch it out.' });
  return out;
}

export const wrap = (i, N) => ((i % N) + N) % N;

// Nearest point on the centreline. Pass the last index as a hint to stay on the right lane.
export function project(t, px, py, hint = -1) {
  const { N, x, y, tx, ty, ds } = t; let bi = 0, bd = 1e18;
  if (hint >= 0) {
    const r = Math.ceil(7 / ds);
    for (let q = -r; q <= r; q++) { const i = wrap(hint + q, N), d = (x[i] - px) ** 2 + (y[i] - py) ** 2; if (d < bd) { bd = d; bi = i; } }
    if (bd > (t.hw + 11) ** 2) return project(t, px, py, -1);
  } else for (let i = 0; i < N; i++) { const d = (x[i] - px) ** 2 + (y[i] - py) ** 2; if (d < bd) { bd = d; bi = i; } }
  const ex = px - x[bi], ey = py - y[bi], al = Math.max(-ds, Math.min(ds, ex * tx[bi] + ey * ty[bi]));
  const s = bi * ds + al, ni = wrap(bi + (al > 0 ? 1 : -1), N), u = Math.abs(al) / ds;
  let nx = tx[bi] * (1 - u) + tx[ni] * u, ny = ty[bi] * (1 - u) + ty[ni] * u; const l = hyp(nx, ny) || 1; nx /= l; ny /= l;
  const cx = x[bi] * (1 - u) + x[ni] * u, cy = y[bi] * (1 - u) + y[ni] * u;
  return { i: bi, s: s < 0 ? s + t.L : s >= t.L ? s - t.L : s, n: (px - cx) * -ny + (py - cy) * nx, tx: nx, ty: ny };
}

export function at(t, s, off = 0) {
  const f = wrap(s / t.ds, t.N), i = Math.floor(f) % t.N, j = (i + 1) % t.N, u = f - Math.floor(f);
  const tx = t.tx[i] * (1 - u) + t.tx[j] * u, ty = t.ty[i] * (1 - u) + t.ty[j] * u, l = hyp(tx, ty) || 1;
  return { x: t.x[i] * (1 - u) + t.x[j] * u - ty / l * off, y: t.y[i] * (1 - u) + t.y[j] * u + tx / l * off, h: Math.atan2(ty, tx) };
}

// Share codes: compact text a friend can paste.
export function encodeTrack(d) {
  const s = JSON.stringify([1, d.name, d.w, d.f, d.pts.map((p) => p.map((v) => Math.round(v * 10))), (d.props || []).map((p) => [p[0][0], Math.round(p[1] * 10), Math.round(p[2] * 10)]), d.env === 'out' ? 1 : 0]);
  return 'KR1.' + btoa(unescape(encodeURIComponent(s))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}
export function decodeTrack(c) {
  try {
    const a = JSON.parse(decodeURIComponent(escape(atob(c.trim().replace(/^KR1\./, '').replace(/-/g, '+').replace(/_/g, '/')))));
    if (a[0] !== 1) return null;
    return cleanTrack({ id: 'c' + trackHash({ w: a[2], f: a[3], pts: a[4], env: a[6] ? 'out' : 'in' }), name: a[1], w: a[2], f: a[3], pts: a[4].map((p) => p.map((v) => v / 10)), props: a[5].map((p) => [p[0] === 's' ? 'slick' : 'tyre', p[1] / 10, p[2] / 10]), env: a[6] ? 'out' : 'in' });
  } catch { return null; }
}
export function trackHash(d) {
  const s = JSON.stringify([2, d.w, d.f, d.pts, d.props || [], d.env === 'out' ? 1 : 0]); let h = 2166136261;
  for (let i = 0; i < s.length; i++) h = Math.imul(h ^ s.charCodeAt(i), 16777619);
  return (h >>> 0).toString(36);
}
