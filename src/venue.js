// The indoor venue: concrete floor, yellow and black barrier blocks, tyres,
// yellow-footed columns, red walls and strip lights, laid out around any track.
import * as T from '../vendor/three.module.min.js';
import { wrap, wallAt } from './track.js';
import { TEX, shared } from './tex.js';
import { buildOutdoor, standSpot } from './outdoor.js';
import { shadowTex } from './kartmodel.js';

const C = { yellow: '#f0d312', black: '#1a1b1e', red: '#c2202c', wall: '#b81d2a', grey: '#54565b', steel: '#b9bdc2' };
const FONT = '"Saira Condensed", Impact, sans-serif';
function rng(s) { return () => ((s = (Math.imul(s, 1664525) + 1013904223) >>> 0) / 4294967296); }
function canvas(w, h, draw) { const c = document.createElement('canvas'); c.width = w; c.height = h; draw(c.getContext('2d'), w, h); return c; }
function tex(c, rep) { const t = new T.CanvasTexture(c); t.colorSpace = T.SRGBColorSpace; t.anisotropy = 4; if (rep) { t.wrapS = t.wrapT = T.RepeatWrapping; t.repeat.set(...rep); } return t; }

const topTex = () => canvas(256, 128, (g, w, h) => {
  g.fillStyle = '#fff'; g.fillRect(0, 0, w, h); g.strokeStyle = 'rgba(0,0,0,.4)'; g.lineWidth = 5; g.strokeRect(0, 0, w, h);
  const pill = (x, y, W, H, c) => { g.fillStyle = c; g.beginPath(); g.roundRect(x, y, W, H, H / 2); g.fill(); }; pill(46, 34, 164, 60, 'rgba(0,0,0,.22)'); pill(52, 38, 152, 50, 'rgba(255,255,255,.5)'); pill(98, 50, 60, 24, 'rgba(0,0,0,.72)');
});
const poolTex = () => canvas(128, 128, (g) => { const r = g.createRadialGradient(64, 64, 2, 64, 64, 64); r.addColorStop(0, 'rgba(255,248,232,.62)'); r.addColorStop(0.3, 'rgba(255,240,215,.22)'); r.addColorStop(1, 'rgba(255,240,215,0)'); g.fillStyle = r; g.fillRect(0, 0, 128, 128); });

const BANNERS = [
  ['VOLT CELL', 'Charge harder', '#101114', '#37e07a'], ['YOUR AD HERE', 'Ask at the counter', '#f0d312', '#15161a'], ['SLICKS & SONS', 'Tyre people since lap one', '#1c2f7a', '#fff'],
  ['REGEN COFFEE', 'Brake. Sip. Repeat.', '#5a2a18', '#ffe9c9'], ['PIT STOP PIZZA', 'Ready in 2.4 seconds', '#f4f1ea', '#c2202c'], ['APEX OPTICIANS', 'You missed it', '#0e6f8c', '#fff'],
];
const bannerTex = (b) => tex(canvas(512, 160, (g, w, h) => {
  g.fillStyle = b[2]; g.fillRect(0, 0, w, h); g.fillStyle = b[3]; g.globalAlpha = 0.16; g.beginPath(); g.moveTo(w * 0.7, 0); g.lineTo(w, 0); g.lineTo(w, h); g.lineTo(w * 0.5, h); g.fill(); g.globalAlpha = 1;
  g.textAlign = 'center'; g.font = `italic 900 82px ${FONT}`; g.fillText(b[0], w / 2, 88, w - 40); g.font = `600 32px ${FONT}`; g.fillText(b[1], w / 2, 132, w - 40);
}));

export class Venue {
  constructor() { this.group = new T.Group(); this.sky = new T.Group(); this.group.add(this.sky); this.tick = []; this.blob = shadowTex(); this.cv = { top: topTex(), pool: poolTex() }; }
  clear() { for (const g of [this.sky, this.group]) for (const c of [...g.children]) if (c !== this.sky) { c.traverse((o) => { o.geometry?.dispose(); for (const m of [].concat(o.material || [])) { if (m.map && !shared(m.map) && m.map !== this.blob) m.map.dispose(); m.dispose(); } }); g.remove(c); } this.tick = []; }

  build(tr, { ln = null, low = false, props3d = true } = {}) {
    this.clear(); this.tr = tr; const G = this.group, S = this.sky, r = rng(42), L = (c, o = {}) => new T.MeshStandardMaterial({ color: c, roughness: 0.78, ...o });
    this.env = tr.out ? 'out' : 'in';
    const { x, y, tx, ty, N, hw, ds } = tr, pad = 9, H = 6.6, b = tr.box, X0 = b[0] - pad, X1 = b[2] + pad, Z0 = b[1] - pad, Z1 = b[3] + pad, W = X1 - X0, D = Z1 - Z0, CX = (X0 + X1) / 2, CZ = (Z0 + Z1) / 2;
    this.bounds = { X0, X1, Z0, Z1, CX, CZ, W, D };
    const dist = (px, pz) => { let m = 1e9; for (let i = 0; i < N; i += 2) { const d = (x[i] - px) ** 2 + (y[i] - pz) ** 2; if (d < m) m = d; } return Math.sqrt(m); };
    const inst = (geo, mat, list, parent = G) => { if (!list.length) return null; const m = new T.InstancedMesh(geo, mat, list.length), o = new T.Object3D(); list.forEach((q, i) => { o.position.set(...q.p); o.rotation.set(...(q.r || [0, 0, 0]), 'YXZ'); o.scale.set(...(q.s || [1, 1, 1])); o.updateMatrix(); m.setMatrixAt(i, o.matrix); if (q.c) m.setColorAt(i, q.c.isColor ? q.c : new T.Color(q.c)); }); m.frustumCulled = false; parent.add(m); return m; };

    const lathe = (R, w, seg, q = 0.55) => new T.LatheGeometry([[R * q, -w * 0.4], [R * 0.9, -w / 2], [R, -w * 0.32], [R, w * 0.32], [R * 0.9, w / 2], [R * q, w * 0.4], [R * q, -w * 0.4]].map((p) => new T.Vector2(...p)), seg);
    if (tr.out) {
      this.stand = standSpot(tr); const d2 = buildOutdoor(this, tr, ln, { low, L, inst, canvas, tex, banner: (i) => bannerTex(BANNERS[i]), lathe, rng });
      this.placed(tr, L, G, inst, lathe); this.startLine(tr, L, S, G); this.signs(tr, L, G, d2); return;
    }
    this.stand = null;
    const pbr = (o) => new T.MeshStandardMaterial(o), fm = pbr({ map: TEX.concrete?.clone(), normalMap: TEX.concreteN?.clone(), normalScale: new T.Vector2(0.35, 0.35), roughness: 0.42 });
    for (const t of [fm.map, fm.normalMap]) if (t) { t.repeat.set(W / 5.5, D / 5.5); t.needsUpdate = true; }
    const floor = new T.Mesh(new T.PlaneGeometry(W, D).rotateX(-Math.PI / 2), fm); floor.position.set(CX, 0, CZ); floor.receiveShadow = true; G.add(floor);
    { const jn = []; for (let q = X0 + 9; q < X1; q += 9) jn.push({ p: [q, 0.004, CZ], s: [0.022, 1, D] }); for (let q = Z0 + 9; q < Z1; q += 9) jn.push({ p: [CX, 0.004, q], s: [W, 1, 0.022] }); inst(new T.PlaneGeometry(1, 1).rotateX(-Math.PI / 2), new T.MeshBasicMaterial({ color: '#3b342c', transparent: true, opacity: 0.7 }), jn); }

    // Darker racing groove where every kart has been.
    { const p = [], a = [], id = []; for (let i = 0; i <= N; i++) { const q = i % N; for (const o of [-hw * 0.62, 0, hw * 0.62]) { p.push(x[q] - ty[q] * o, 0.006, y[q] + tx[q] * o); a.push(0.1, 0.085, 0.07, o ? 0 : 0.3); } if (i < N) { const k = i * 3; id.push(k, k + 3, k + 1, k + 1, k + 3, k + 4, k + 1, k + 4, k + 2, k + 2, k + 4, k + 5); } }
      const g = new T.BufferGeometry(); g.setAttribute('position', new T.Float32BufferAttribute(p, 3)); g.setAttribute('color', new T.Float32BufferAttribute(a, 4)); g.setIndex(id); G.add(new T.Mesh(g, new T.MeshBasicMaterial({ vertexColors: true, transparent: true, depthWrite: false, side: T.DoubleSide }))); }

    // Barrier blocks, tyres behind them.
    const blocks = [], tyres = [], bl = 1.15;
    for (const sg of [-1, 1]) {
      const pts = [], off = hw + 0.24; for (let i = 0; i < N; i++) pts.push([x[i] - ty[i] * sg * off, y[i] + tx[i] * sg * off]);
      let tot = 0; const cum = [0]; for (let i = 0; i < N; i++) { const q = pts[(i + 1) % N]; tot += Math.hypot(q[0] - pts[i][0], q[1] - pts[i][1]); cum.push(tot); }
      const n = Math.max(6, Math.round(tot / bl / 2) * 2), step = tot / n; let j = 0;
      const pos = (s) => { s = ((s % tot) + tot) % tot; if (cum[j] > s) j = 0; while (cum[j + 1] < s) j++; const u = (s - cum[j]) / (cum[j + 1] - cum[j] || 1), a = pts[j], c = pts[(j + 1) % N]; return [a[0] + (c[0] - a[0]) * u, a[1] + (c[1] - a[1]) * u]; };
      for (let q = 0; q < n; q++) {
        const a = pos(q * step), c = pos((q + 1) * step), dx = c[0] - a[0], dz = c[1] - a[1], l = Math.hypot(dx, dz), an = -Math.atan2(dz, dx) + (sg < 0 ? Math.PI : 0), wob = (r() - 0.5) * 0.025;
        blocks.push({ p: [(a[0] + c[0]) / 2, 0.25, (a[1] + c[1]) / 2], r: [0, an + wob, 0], s: [Math.max(0.3, l * 1.01), 1, 1], k: r() < 0.015 ? 'r' : q % 2 ? 'y' : 'k' });
        const nx = -dz / (l || 1) * sg, nz = dx / (l || 1) * sg, mx = (a[0] + c[0]) / 2 + nx * 0.56, mz = (a[1] + c[1]) / 2 + nz * 0.56;
        if (props3d && l > 0.6 && dist(mx, mz) > hw + 0.65) tyres.push({ p: [mx, 0.26, mz], r: [0.05, an + (r() - 0.5) * 0.3, 0], s: [1, 1, 1] });
      }
    }
    // Block faces are photographs of the real barriers, scuffs and all.
    const cap = pbr({ map: tex(this.cv.top), roughness: 0.45 }), face = (t, c = '#fff') => pbr({ map: t, color: c, roughness: 0.42 }), box = new T.BoxGeometry(1, 0.5, 0.46), lid = new T.BoxGeometry(0.95, 0.045, 0.4), all = [];
    for (const [k, t, c] of [['y', TEX.yellow], ['k', TEX.black], ['r', TEX.yellow, '#ff4a3a']]) { const a = blocks.filter((q) => q.k === k); all.push(inst(box, face(t, c), a)); all.push(inst(lid, cap, a.map((q) => ({ ...q, p: [q.p[0], 0.522, q.p[2]], c: k === 'y' ? '#ecd016' : k === 'k' ? '#26272b' : '#b3222a' })))); }
    for (const m of all) if (m) { m.castShadow = !low; m.receiveShadow = true; }
    const rub = L('#1d1d1f', { side: T.DoubleSide });
    inst(lathe(0.3, 0.42, 10).rotateX(Math.PI / 2), rub, tyres);

    // Big loader tyres inside the corners, as at the venue.
    const big = [], small = [];
    for (const t of tr.turns) {
      const i = t.mid; for (let q = hw + 1.6; q < hw + 7; q += 0.4) { const px = x[i] - ty[i] * t.sg * q, pz = y[i] + tx[i] * t.sg * q; if (dist(px, pz) > hw + 1.45 && !big.some((k) => Math.hypot(k.p[0] - px, k.p[2] - pz) < 2.2)) { big.push({ p: [px, 0.3, pz], r: [0, r() * 6, 0] }); for (let e = 0; e < 3; e++) { const a = r() * 6.28, sx = px + Math.cos(a) * 1.5, sz = pz + Math.sin(a) * 1.5; if (dist(sx, sz) > hw + 0.9) small.push({ p: [sx, 0.21, sz], r: [0, a, 0] }); } break; } }
    }
    inst(lathe(1.0, 0.6, 22, 0.5), rub, big); inst(lathe(0.3, 0.42, 12), rub, small);

    this.placed(tr, L, G, inst, lathe);

    // Columns on a grid, skipped wherever they would stand on the track.
    const cl = [], cu = [], lights = [], pools = [], gx = Math.max(2, Math.round(W / 11)), gz = Math.max(2, Math.round(D / 10));
    for (let i = 1; i < gx; i++) for (let j = 1; j < gz; j++) { const px = X0 + W * i / gx, pz = Z0 + D * j / gz; if (dist(px, pz) > hw + 0.85) { cl.push({ p: [px, 0.9, pz] }); cu.push({ p: [px, 1.8 + (H - 1.8) / 2, pz] }); } }
    inst(new T.BoxGeometry(0.3, 1.8, 0.3), L('#e8cb10'), cl); inst(new T.BoxGeometry(0.29, H - 1.8, 0.29), L('#d9dadb'), cu, S);
    for (let i = 0; i < gx; i++) for (let j = 0; j < gz; j++) { const px = X0 + W * (i + 0.5) / gx, pz = Z0 + D * (j + 0.5) / gz; lights.push({ p: [px, H - 0.7, pz] }); pools.push({ p: [px, 0.014, pz], s: [11, 1, 7.5] }); }
    inst(new T.BoxGeometry(2.1, 0.07, 0.42), new T.MeshBasicMaterial({ color: '#f6f7ff' }), lights, S);
    inst(new T.PlaneGeometry(1, 1).rotateX(-Math.PI / 2), new T.MeshBasicMaterial({ map: tex(this.cv.pool), transparent: true, depthWrite: false, blending: T.AdditiveBlending, opacity: 0.5 }), pools);

    // Shell: red walls over a grey band, black ceiling with red ducts.
    const ceil = new T.Mesh(new T.PlaneGeometry(W, D).rotateX(Math.PI / 2), new T.MeshBasicMaterial({ color: '#141418' })); ceil.position.set(CX, H, CZ); S.add(ceil);
    const beams = [], joists = []; for (let j = 1; j < gz; j++) beams.push({ p: [CX, H - 0.32, Z0 + D * j / gz], s: [W, 0.42, 0.5], c: '#8e1a22' }); beams.push({ p: [CX - W * 0.2, H - 0.7, CZ], s: [0.8, 0.6, D], c: '#a81f29' });
    for (let q = X0; q < X1; q += 1.9) joists.push({ p: [q, H - 0.1, CZ], s: [0.06, 0.12, D], c: '#2b2c31' });
    inst(new T.BoxGeometry(1, 1, 1), L('#fff'), [...beams, ...joists], S);
    const wall = (len, px, pz, ry, k) => {
      const g = new T.Group(); g.position.set(px, 0, pz); g.rotation.y = ry; S.add(g); const add = (w, h, d, c, a, bb, cc, m) => { const q = new T.Mesh(new T.BoxGeometry(w, h, d), m || L(c)); q.position.set(a, bb, cc); g.add(q); return q; };
      add(len, H, 0.2, C.wall, 0, H / 2, 0); add(len, 1.5, 0.06, C.grey, 0, 2.0, 0.12); add(len, 1.9, 0.08, '#3a3b40', 0, H - 0.95, 0.12);
      for (let q = -len / 2 + 4; q < len / 2; q += 8.5) add(0.6, H, 0.35, C.red, q, H / 2, 0.15);
      const n = Math.floor(len / 8.5); for (let q = 0; q < n; q++) { const m = new T.Mesh(new T.PlaneGeometry(5.6, 1.75), new T.MeshLambertMaterial({ map: bannerTex(BANNERS[(q + k * 2) % 6]), emissive: '#fff', emissiveIntensity: 0 })); m.position.set(-len / 2 + 8.25 + q * 8.5, H - 1.6, 0.4); if (m.position.x < len / 2 - 3) g.add(m); }
      // Spectator rail.
      add(len - 1, 0.07, 0.3, C.steel, 0, 1.05, 2.4); const rails = []; for (let q = -len / 2 + 1; q < len / 2 - 1; q += 0.5) rails.push({ p: [q, 0.52, 2.4], s: [0.035, 1.04, 0.035] }); inst(new T.BoxGeometry(1, 1, 1), L('#17181b'), rails, g);
    };
    wall(W, CX, Z0, 0, 0); wall(W, CX, Z1, Math.PI, 1); wall(D, X0, CZ, Math.PI / 2, 2); wall(D, X1, CZ, -Math.PI / 2, 0);

    // Arcade corner glow and two inflatable trees, because the photos had them.
    ['#ff3ea5', '#2ad1ff', '#ff3322', '#ffb020'].forEach((c, i) => { const q = new T.Mesh(new T.BoxGeometry(0.8, 1.7, 0.7), L('#16161c')); q.position.set(X0 + 6 + i * 1.3, 0.85, Z0 + 1); const s = new T.Mesh(new T.PlaneGeometry(0.62, 0.95), new T.MeshBasicMaterial({ color: c })); s.position.set(0, 0.25, 0.36); q.add(s); S.add(q); });
    for (const o of [0, 1.7]) { const q = new T.Group(); [[0.8, 0.5], [0.66, 1.1], [0.5, 1.65], [0.34, 2.12]].forEach(([R, h]) => { const c = new T.Mesh(new T.ConeGeometry(R, 0.85, 14), L('#1f9a55', { emissive: '#0c5a2c', emissiveIntensity: 0.7 })); c.position.y = h; const w = new T.Mesh(new T.TorusGeometry(R * 0.93, 0.07, 6, 16).rotateX(Math.PI / 2), L('#eef4f4')); w.position.y = h - 0.38; q.add(c, w); }); const s = new T.Mesh(new T.OctahedronGeometry(0.17), new T.MeshBasicMaterial({ color: '#ffd23a' })); s.position.y = 2.65; q.add(s); q.position.set(X1 - 5 + o, 0, Z1 - 1.1); G.add(q); }

    this.startLine(tr, L, S, G);
    this.signs(tr, L, G, dist);
    // Blue tarpaulins slung under the roof.
    for (const [u, v] of [[0.3, 0.35], [0.72, 0.6]]) { const g = new T.PlaneGeometry(10, 7, 8, 6).rotateX(-Math.PI / 2), p = g.attributes.position; for (let i = 0; i < p.count; i++) p.setY(i, 0.9 * ((p.getX(i) / 5) ** 2 + (p.getZ(i) / 3.5) ** 2) * 0.6); g.computeVertexNormals(); const m = new T.Mesh(g, L('#23408c', { side: T.DoubleSide })); m.position.set(X0 + W * u, H - 1.75, Z0 + D * v); S.add(m); }
  }

  // Things placed in the track builder.
  placed(tr, L, G, inst, lathe) {
    const st = []; for (const p of tr.props) if (p[0] === 'tyre') for (let q = 0; q < 3; q++) st.push({ p: [p[1], 0.17 + q * 0.32, p[2]], s: [1.55, 0.76, 1.55], c: q === 1 ? '#f4f4f0' : '#2a2a2d' });
    const m = inst(lathe(0.34, 0.42, 18), L('#fff', { side: T.DoubleSide, roughness: 0.9 }), st); if (m) m.castShadow = true;
    for (const p of tr.props) if (p[0] === 'slick') { const w = new T.Mesh(new T.CircleGeometry(1.6, 32).rotateX(-Math.PI / 2), new T.MeshStandardMaterial({ color: '#39444c', roughness: 0.03, metalness: 0.65, transparent: true, opacity: 0.72, depthWrite: false })); w.position.set(p[1], 0.012, p[2]); G.add(w); }
  }

  startLine(tr, L, S, G) {
    const h = Math.atan2(tr.ty[0], tr.tx[0]), g = new T.Group(), hw = tr.hw; g.position.set(tr.x[0], 0, tr.y[0]); g.rotation.y = -h; G.add(g);
    const ck = canvas(32, 256, (c) => { for (let i = 0; i < 4; i++) for (let j = 0; j < 32; j++) { c.fillStyle = (i + j) % 2 ? '#111' : '#f2f2ee'; c.fillRect(i * 8, j * 8, 8, 8); } });
    const line = new T.Mesh(new T.PlaneGeometry(0.9, hw * 2).rotateX(-Math.PI / 2), new T.MeshStandardMaterial({ map: tex(ck), roughness: 0.6 })); line.position.y = 0.016; g.add(line);
    const up = new T.Group(); this.gantry = up; g.add(up);
    const side = [-1, 1].map((z) => z * (wallAt(tr, 0, z) + 0.75)), span = side[1] - side[0], mid = (side[0] + side[1]) / 2;
    for (const z of side) { const p = new T.Mesh(new T.BoxGeometry(0.24, 4.3, 0.24), L(C.steel, { metalness: 0.6, roughness: 0.4 })); p.castShadow = true; p.position.set(0, 2.15, z); up.add(p); }
    const bar = new T.Mesh(new T.BoxGeometry(0.24, 0.16, span + 0.2), L(C.steel, { metalness: 0.6, roughness: 0.4 })); bar.castShadow = true; bar.position.set(0, 4.35, mid); up.add(bar);
    const bn = canvas(1024, 160, (c, w, H) => { c.fillStyle = '#15161a'; c.fillRect(0, 0, w, H); c.fillStyle = C.red; c.beginPath(); c.moveTo(700, 0); c.lineTo(w, 0); c.lineTo(w, H); c.lineTo(630, H); c.fill(); c.fillStyle = '#f4f4f0'; c.font = `italic 900 104px ${FONT}`; c.textBaseline = 'middle'; c.textAlign = 'center'; c.fillText('KARTRACER', 512, 88, 480); c.font = `700 58px ${FONT}`; c.fillText('START', 130, 86, 190); c.fillText('FINISH', 895, 86, 190); });
    const bt = tex(bn); for (const s of [-1, 1]) { const m = new T.Mesh(new T.PlaneGeometry(hw * 2 + 0.8, 1.1), new T.MeshBasicMaterial({ map: bt, color: '#cfcfcf' })); m.position.set(s * 0.14, 3.7, 0); m.rotation.y = s * Math.PI / 2; up.add(m); }
    // Five start lamps facing the grid.
    this.lamps = [0, 1, 2, 3, 4].map((i) => { const m = new T.Mesh(new T.SphereGeometry(0.16, 14, 10), new T.MeshBasicMaterial({ color: '#2a0a0c' })); m.position.set(-0.25, 2.9, (i - 2) * 0.46); up.add(m); return m; });
    const bx = new T.Mesh(new T.BoxGeometry(0.16, 0.46, 2.5), L('#0d0d10')); bx.position.set(-0.12, 2.9, 0); up.add(bx);
    if (!tr.out) { const fp = []; for (let i = 0; i <= 60; i++) fp.push(0, 4.5 + Math.sin(i * 1.7) * 0.05, (i / 60 - 0.5) * (hw * 2 + 1.4)); const fg = new T.BufferGeometry(); fg.setAttribute('position', new T.Float32BufferAttribute(fp, 3)); up.add(new T.Points(fg, new T.PointsMaterial({ color: '#3d6bff', size: 0.13 }))); }
    // Grid boxes.
    for (let i = 0; i < 10; i++) { const s = (tr.L - 3.2 - i * 2.3) % tr.L, q = Math.round(s / tr.ds) % tr.N, o = i % 2 ? 1 : -1, m = new T.Mesh(new T.PlaneGeometry(0.08, 1.5).rotateX(-Math.PI / 2), L('#e9e4d8')); m.position.set(tr.x[q] - tr.ty[q] * o * hw * 0.42 + tr.tx[q], 0.015, tr.y[q] + tr.tx[q] * o * hw * 0.42 + tr.ty[q]); m.rotation.y = -Math.atan2(tr.ty[q], tr.tx[q]); G.add(m); }
    // Timing screen hung over the infield side of the line.
    this.screen = canvas(320, 200, (c) => { c.fillStyle = '#0a1a33'; c.fillRect(0, 0, 320, 200); }); this.screenTex = tex(this.screen);
    const tv = new T.Mesh(new T.BoxGeometry(0.1, 1.35, 2.1), [new T.MeshBasicMaterial({ color: '#111' }), new T.MeshBasicMaterial({ map: this.screenTex }), ...Array(4).fill(new T.MeshBasicMaterial({ color: '#111' }))]); tv.position.set(1.2, 2.95, side[1] + 1.4); tv.rotation.y = -0.25; up.add(tv);
  }
  lampsOn(n, color = '#ff2418') { this.lamps?.forEach((m, i) => m.material.color.set(i < n ? color : '#2a0a0c')); }
  timing(rows) {
    if (!this.screen) return; const c = this.screen.getContext('2d'); c.fillStyle = '#0a1a33'; c.fillRect(0, 0, 320, 200); c.fillStyle = '#f0d312'; c.font = `800 26px ${FONT}`; c.fillText('LIVE TIMING', 12, 30); c.font = `600 21px ${FONT}`;
    rows.slice(0, 7).forEach((r, i) => { c.fillStyle = '#fff'; c.fillText(`${i + 1}  ${r[0]}`.slice(0, 18), 12, 58 + i * 21); c.textAlign = 'right'; c.fillText(r[1], 306, 58 + i * 21); c.textAlign = 'left'; }); this.screenTex.needsUpdate = true;
  }
  signs(tr, L, G, dist) {
    if (tr.out) return;
    const chev = tex(canvas(256, 80, (g) => { g.fillStyle = '#f4f4f0'; g.fillRect(0, 0, 256, 80); g.fillStyle = C.red; for (let i = 0; i < 4; i++) { const x = 16 + i * 60; g.beginPath(); g.moveTo(x, 10); g.lineTo(x + 22, 10); g.lineTo(x + 44, 40); g.lineTo(x + 22, 70); g.lineTo(x, 70); g.lineTo(x + 22, 40); g.fill(); } }));
    const slow = tex(canvas(256, 80, (g) => { g.fillStyle = C.yellow; g.fillRect(0, 0, 256, 80); g.fillStyle = '#15161a'; for (let i = -1; i < 9; i++) { g.beginPath(); g.moveTo(i * 36, 80); g.lineTo(i * 36 + 18, 80); g.lineTo(i * 36 + 50, 0); g.lineTo(i * 36 + 32, 0); g.fill(); } g.fillRect(20, 16, 216, 48); g.fillStyle = '#fff'; g.font = `800 44px ${FONT}`; g.textAlign = 'center'; g.fillText('SLOW DOWN', 128, 55, 200); }));
    let n = 0; for (const t of tr.turns) if (Math.abs(t.ang) > 1.1) {
      // On the outside, square to an approaching kart.
      const i = t.mid, o = tr.hw + 0.95, px = tr.x[i] + tr.ty[i] * t.sg * o, pz = tr.y[i] - tr.tx[i] * t.sg * o; if (dist(px, pz) < tr.hw + 0.6) continue;
      const m = new T.Mesh(new T.PlaneGeometry(1.9, 0.6), new T.MeshLambertMaterial({ map: n++ % 3 === 1 ? slow : chev, side: T.DoubleSide })); m.position.set(px, 1.0, pz); m.rotation.y = Math.atan2(-tr.ty[i] * t.sg, tr.tx[i] * t.sg);
      if (t.sg < 0 && m.material.map === chev) { m.material.map = chev.clone(); m.material.map.repeat.x = -1; m.material.map.wrapS = T.RepeatWrapping; m.material.map.needsUpdate = true; } G.add(m);
    }
  }
}

// The perfect line painted on the floor: green to accelerate, yellow to hold, red to brake.
export function lineRibbon(ln) {
  const p = [], c = [], id = [], M = ln.M, w = 0.1, col = new T.Color(); let k = 0;
  for (let i = 0; i < M; i++) {
    const a = ln.acc[i]; col.set(a < -1 ? '#ff3a2a' : a > 0.4 ? '#35d873' : '#ffd21f');
    const j = (i + 1) % M, e = 0.62, hx = ln.x[j] - ln.x[i], hz = ln.y[j] - ln.y[i], l = Math.hypot(hx, hz) || 1, nx = -hz / l * w, nz = hx / l * w;
    for (const [u, s] of [[0, -1], [0, 1], [e, -1], [e, 1]]) { p.push(ln.x[i] + hx * u + nx * s, 0.02, ln.y[i] + hz * u + nz * s); c.push(col.r, col.g, col.b); }
    id.push(k, k + 2, k + 1, k + 1, k + 2, k + 3); k += 4;
  }
  const g = new T.BufferGeometry(); g.setAttribute('position', new T.Float32BufferAttribute(p, 3)); g.setAttribute('color', new T.Float32BufferAttribute(c, 3)); g.setIndex(id);
  return new T.Mesh(g, new T.MeshBasicMaterial({ vertexColors: true, side: T.DoubleSide, transparent: true, opacity: 0.85, depthWrite: false }));
}

// Rubber laid down by sliding tyres, oldest marks overwritten first.
export class Skids {
  constructor(max = 1400) {
    this.max = max; this.i = 0; this.last = new Map(); const g = new T.BufferGeometry(); this.p = new Float32Array(max * 12); this.c = new Float32Array(max * 16);
    g.setAttribute('position', new T.BufferAttribute(this.p, 3)); g.setAttribute('color', new T.BufferAttribute(this.c, 4)); const id = []; for (let k = 0; k < max; k++) id.push(k * 4, k * 4 + 2, k * 4 + 1, k * 4 + 1, k * 4 + 2, k * 4 + 3); g.setIndex(id);
    this.mesh = new T.Mesh(g, new T.MeshBasicMaterial({ vertexColors: true, transparent: true, depthWrite: false, side: T.DoubleSide })); this.mesh.frustumCulled = false;
  }
  put(key, x, z, h, a) {
    const q = this.last.get(key); if (a <= 0) { this.last.delete(key); return; }
    if (!q) { this.last.set(key, [x, z]); return; } const d = Math.hypot(x - q[0], z - q[1]); if (d < 0.18) return; this.last.set(key, [x, z]); if (d > 2) return;
    const nx = -(z - q[1]) / d * 0.075, nz = (x - q[0]) / d * 0.075, k = this.i++ % this.max; this.p.set([q[0] - nx, 0.01, q[1] - nz, q[0] + nx, 0.01, q[1] + nz, x - nx, 0.01, z - nz, x + nx, 0.01, z + nz], k * 12);
    for (let j = 0; j < 4; j++) this.c.set([0.05, 0.045, 0.04, a], k * 16 + j * 4); const g = this.mesh.geometry.attributes; g.position.needsUpdate = g.color.needsUpdate = true;
  }
  clear() { this.p.fill(0); this.last.clear(); this.mesh.geometry.attributes.position.needsUpdate = true; }
}
export { T, wrap };
