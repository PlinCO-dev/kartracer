// Electric racing kart and driver. Model space: x forward, y up, z to the driver's right.
// Panels are lofted from cross-sections, then merged by material so a full grid stays cheap.
import * as T from '../vendor/three.module.min.js';
import { TEX } from './tex.js';
import { DriverRig, fitCockpit } from './driver-rig.js';

const V3 = T.Vector3, Q = T.Quaternion, M4 = T.Matrix4, v3 = (a) => new V3(...a);

class Kit {
  constructor() { this.p = []; this.n = []; this.c = []; this.u = []; }
  add(geo, color, pos = [0, 0, 0], rot = [0, 0, 0], sc = [1, 1, 1]) { return this.put(geo, color, new M4().compose(v3(pos), new Q().setFromEuler(new T.Euler(...rot)), v3(sc))); }
  put(geo, color, m) {
    const g = (geo.index ? geo.toNonIndexed() : geo.clone()).applyMatrix4(m || new M4()), n = g.attributes.position.count, c = new T.Color(color);
    for (const a of g.attributes.position.array) this.p.push(a);
    for (const a of g.attributes.normal.array) this.n.push(a);
    if (g.attributes.uv) for (const a of g.attributes.uv.array) this.u.push(a); else for (let i = 0; i < n * 2; i++) this.u.push(0);
    if (g.attributes.color) for (const a of g.attributes.color.array) this.c.push(a); else for (let i = 0; i < n; i++) this.c.push(c.r, c.g, c.b);
    return this;
  }
  // Round bar from a to b, tapering from r to r2.
  bar(a, b, r, color, r2 = r, seg = 10) { const A = v3(a), d = v3(b).sub(A), l = d.length(); return this.put(new T.CylinderGeometry(r2, r, l, seg, 1).translate(0, l / 2, 0), color, new M4().compose(A, new Q().setFromUnitVectors(new V3(0, 1, 0), d.normalize()), new V3(1, 1, 1))); }
  limb(a, b, r, color, r2 = r) { this.bar(a, b, r, color, r2, 14); this.add(new T.SphereGeometry(r, 14, 10), color, a); return this.add(new T.SphereGeometry(r2, 14, 10), color, b); }
  tube(pts, r, color, closed = false) { return this.put(new T.TubeGeometry(new T.CatmullRomCurve3(pts.map(v3), closed, 'catmullrom', 0.35), pts.length * 7, r, 8, closed), color); }
  mesh(mat) {
    const g = new T.BufferGeometry(), F = T.Float32BufferAttribute;
    g.setAttribute('position', new F(this.p, 3)); g.setAttribute('normal', new F(this.n, 3)); g.setAttribute('color', new F(this.c, 3)); g.setAttribute('uv', new F(this.u, 2));
    const m = new T.Mesh(g, mat); m.castShadow = true; m.receiveShadow = true; return m;
  }
}

let fine = 3; // steps between cross-sections; rivals get fewer
// Skin a surface over a row of rings (each a list of [x,y,z]). Colour may vary along and around.
function loft(rings, color, { closed = true, caps = true, detail = fine } = {}) {
  const n = rings[0].length, m = rings.length, S = (m - 1) * detail, rows = [];
  const curves = Array.from({ length: n }, (_, j) => new T.CatmullRomCurve3(rings.map((r) => v3(r[j])), false, 'catmullrom', 0.4));
  for (let i = 0; i <= S; i++) { const c = new T.CatmullRomCurve3(curves.map((q) => q.getPoint(i / S)), closed, 'catmullrom', 0.4), k = n * fine; rows.push(Array.from({ length: k + 1 }, (_, j) => c.getPoint(closed ? (j % k) / k : j / k))); }
  const p = [], u = [], c = [], id = [], k = rows[0].length, col = new T.Color(), paint = (a, b, q) => { col.set(typeof color === 'function' ? color(a, b, q) : color); c.push(col.r, col.g, col.b); };
  rows.forEach((r, i) => r.forEach((q, j) => { p.push(q.x, q.y, q.z); u.push(j / k * 6, i / S * 6); paint(i / S, j / (k - 1), q); }));
  for (let i = 0; i < S; i++) for (let j = 0; j < k - 1; j++) { const a = i * k + j; id.push(a, a + 1, a + k, a + 1, a + k + 1, a + k); }
  if (caps && closed) for (const e of [0, S]) {
    const b = p.length / 3, o = rows[e].reduce((s, q) => s.add(q), new V3()).multiplyScalar(1 / k); p.push(o.x, o.y, o.z); u.push(0, 0); paint(e / S, 0, o);
    for (let j = 0; j < k - 1; j++) if (e) id.push(b, e * k + j, e * k + j + 1); else id.push(b, j + 1, j);
  }
  const g = new T.BufferGeometry(), F = T.Float32BufferAttribute; g.setAttribute('position', new F(p, 3)); g.setAttribute('uv', new F(u, 2)); g.setAttribute('color', new F(c, 3)); g.setIndex(id); g.computeVertexNormals(); return g;
}
const mirror = (rings) => rings.map((r) => r.map(([x, y, z]) => [x, y, -z]).reverse());
const oval = (o, a, b, ra, rb, k = 8) => Array.from({ length: k }, (_, i) => { const t = i / k * 6.2832, c = Math.cos(t) * ra, s = Math.sin(t) * rb; return [o[0] + a[0] * c + b[0] * s, o[1] + a[1] * c + b[1] * s, o[2] + a[2] * c + b[2] * s]; });
function rbox(w, h, d, r = 0.01) {
  const s = new T.Shape(), x = w / 2 - r, y = h / 2 - r, P = Math.PI; s.moveTo(-x, -h / 2); s.lineTo(x, -h / 2); s.absarc(x, -y, r, -P / 2, 0); s.absarc(x, y, r, 0, P / 2); s.absarc(-x, y, r, P / 2, P); s.absarc(-x, -y, r, P, P * 1.5);
  return new T.ExtrudeGeometry(s, { depth: Math.max(0.001, d - r), bevelEnabled: true, bevelSize: r * 0.5, bevelThickness: r * 0.5, bevelOffset: -r * 0.5, bevelSegments: 2, curveSegments: 4 }).translate(0, 0, -(d - r) / 2);
}

let M = null;
function mats() {
  if (M) return M; const fab = TEX.asphaltN?.clone(); if (fab) { fab.wrapS = fab.wrapT = T.RepeatWrapping; fab.repeat.set(1.5, 1.5); fab.needsUpdate = true; }
  const std = (o) => new T.MeshStandardMaterial({ vertexColors: true, ...o }), nm = (k) => (fab ? { normalMap: fab, normalScale: new T.Vector2(k, k) } : {});
  M = {
    paint: new T.MeshPhysicalMaterial({ vertexColors: true, roughness: 0.34, clearcoat: 0.7, clearcoatRoughness: 0.12, side: T.DoubleSide }), plastic: std({ roughness: 0.62 }), rubber: std({ roughness: 0.88, ...nm(0.35) }),
    metal: std({ roughness: 0.3, metalness: 0.92 }), frame: std({ roughness: 0.34, metalness: 0.7 }), cloth: std({ roughness: 0.95, envMapIntensity: 0.55, ...(TEX.clothN ? { normalMap: TEX.clothN, normalScale: new T.Vector2(0.72, 0.72) } : {}) }), satin: std({ roughness: 0.46, metalness: 0.25, side: T.DoubleSide }), seat: std({ roughness: 0.5, side: T.DoubleSide }), visor: std({ roughness: 0.08, metalness: 0.75 }), grip: std({ roughness: 0.97, envMapIntensity: 0.6, ...nm(0.8) }), alloy: std({ roughness: 0.42, metalness: 0.45, envMapIntensity: 0.7 }),
  };
  return M;
}
function plate(num, bg = '#f1d80f', fg = '#141414') {
  const c = document.createElement('canvas'); c.width = 128; c.height = 112; const g = c.getContext('2d'); g.fillStyle = bg; g.beginPath(); g.roundRect(2, 2, 124, 108, 16); g.fill();
  g.font = 'italic 900 88px "Saira Condensed", Impact, sans-serif'; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillStyle = fg; g.fillText(num, 62, 61, 108); const t = new T.CanvasTexture(c); t.colorSpace = T.SRGBColorSpace; t.anisotropy = 4; return t;
}
let blob = null;
export function shadowTex() {
  if (blob) return blob; const c = document.createElement('canvas'); c.width = c.height = 64; const g = c.getContext('2d'), r = g.createRadialGradient(32, 32, 4, 32, 32, 32);
  r.addColorStop(0, 'rgba(0,0,0,.8)'); r.addColorStop(0.6, 'rgba(0,0,0,.42)'); r.addColorStop(1, 'rgba(0,0,0,0)'); g.fillStyle = r; g.fillRect(0, 0, 64, 64); return (blob = new T.CanvasTexture(c));
}

const wheelGeo = {};
function wheel(rear, rim, ring) {
  const k = (rear ? 'r' : 'f') + rim + ring;
  if (!wheelGeo[k]) {
    const R = rear ? 0.141 : 0.131, W = rear ? 0.205 : 0.132, h = W / 2, t = new Kit(), m = new Kit(), rx = Math.PI / 2, lathe = (a, s) => new T.LatheGeometry(a.map((p) => new T.Vector2(...p)), s).rotateX(rx);
    t.put(lathe([[0.066, -h * 0.88], [R * 0.8, -h], [R * 0.93, -h * 0.94], [R * 0.985, -h * 0.76], [R, -h * 0.45], [R, 0], [R, h * 0.45], [R * 0.985, h * 0.76], [R * 0.93, h * 0.94], [R * 0.8, h], [0.066, h * 0.88]], 36), '#1c1c1e');
    for (const s of [-1, 1]) { t.put(new T.TorusGeometry(R * 0.58, 0.0016, 4, 32), ring, new M4().makeTranslation(0, 0, s * h * 0.965)); for (let i = 0; i < 9; i++) { const a = i * 0.13 + (s > 0 ? 0.6 : 3.4); t.add(new T.BoxGeometry(0.011, 0.0055, 0.001), '#a9aaa8', [Math.cos(a) * R * 0.76, Math.sin(a) * R * 0.76, s * h * 0.992], [0, 0, a + 1.571]); } }
    t.put(new T.TorusGeometry(R + 0.0003, 0.0009, 4, 36), '#4a4a4c');
    m.put(lathe([[0.03, -h * 0.55], [0.055, -h * 0.75], [0.067, -h * 0.9], [0.063, -h * 0.4], [0.063, h * 0.4], [0.067, h * 0.9], [0.055, h * 0.75], [0.03, h * 0.55]], 26), rim);
    m.put(lathe([[0.026, -h * 0.98], [0.034, -h * 0.98], [0.034, h * 0.98], [0.026, h * 0.98]], 18), rim); for (let i = 0; i < 6; i++) m.add(new T.BoxGeometry(0.034, 0.014, W * 0.34), rim, [Math.cos(i * 1.047) * 0.046, Math.sin(i * 1.047) * 0.046, 0], [0, 0, i * 1.047]);
    m.add(new T.CylinderGeometry(0.026, 0.026, W * 0.9, 16), '#7d8187', [0, 0, 0], [rx, 0, 0]);
    for (let i = 0; i < 3; i++) for (const s of [-1, 1]) m.add(new T.CylinderGeometry(0.006, 0.006, 0.012, 6), '#2b2d30', [Math.cos(i * 2.094) * 0.04, Math.sin(i * 2.094) * 0.04, s * h * 0.62], [rx, 0, 0]);
    wheelGeo[k] = [t.mesh(null).geometry, m.mesh(null).geometry];
  }
  const g = new T.Group(), a = new T.Mesh(wheelGeo[k][0], mats().rubber), b = new T.Mesh(wheelGeo[k][1], mats().metal); a.castShadow = true; g.add(a, b); return g;
}

// Steering wheel: alloy plate with drilled spokes, suede rim, and a dash at the top.
function steering(color) {
  const R = 0.15, rim = new Kit(), pl = new Kit(), dash = new Kit(), pt = [], N = 44;
  for (let i = 0; i < N; i++) { const a = i / N * 6.2832, y = Math.sin(a) * R; pt.push(new V3(Math.cos(a) * R, Math.max(-0.118 + (y + 0.118) * 0.25, Math.min(y, 0.112 + (y - 0.112) * 0.32)), 0)); }
  const g = new T.TubeGeometry(new T.CatmullRomCurve3(pt, true), 88, 0.0165, 14, true).toNonIndexed(), P = g.attributes.position, c = [], A = new T.Color('#17181a'), B = new T.Color('#303236'), Z = new T.Color('#26282b'), W2 = new T.Color(color);
  for (let i = 0; i < P.count; i += 3) { const y = (P.getY(i) + P.getY(i + 1) + P.getY(i + 2)) / 3, x = Math.abs(P.getX(i) + P.getX(i + 1) + P.getX(i + 2)) / 3, q = y > 0.066 && y < 0.1 && x > 0.09 ? W2 : y < -0.052 ? B : y > 0.098 ? A : Z; for (let j = 0; j < 3; j++) c.push(q.r, q.g, q.b); }
  g.setAttribute('color', new T.Float32BufferAttribute(c, 3)); rim.put(g, '#fff');
  // Four-arm plate with adjustment slots.
  const sh = new T.Shape(), arm = [[0.021, 0.07], [0.021, 0.036], [0.04, 0.022], [0.088, 0.045], [0.121, 0.077], [0.136, 0.058], [0.098, 0.018], [0.058, -0.012], [0.062, -0.03], [0.112, -0.071], [0.1, -0.088], [0.046, -0.054], [0.02, -0.042]]; arm.forEach(([x, y], i) => (i ? sh.lineTo(x, y) : sh.moveTo(x, y))); [...arm].reverse().forEach(([x, y]) => sh.lineTo(-x, y)); sh.closePath();
  const slot = (x, y, a, l = 0.011, r = 0.0042) => { const h = new T.Path(), c = Math.cos(a), n = Math.sin(a); h.absarc(x + c * l, y + n * l, r, a - 1.571, a + 1.571, false); h.absarc(x - c * l, y - n * l, r, a + 1.571, a + 4.712, false); h.closePath(); sh.holes.push(h); };
  for (const q of [-1, 1]) { slot(q * 0.092, 0.036, q > 0 ? 0.8 : 2.34); slot(q * 0.082, -0.062, q > 0 ? -0.7 : -2.44); }
  pl.put(new T.ExtrudeGeometry(sh, { depth: 0.004, bevelEnabled: true, bevelSize: 0.0012, bevelThickness: 0.0012, bevelSegments: 1, curveSegments: 8 }).translate(0, 0, -0.008), '#26282b');
  for (const [x, y] of [[-0.024, 0.004], [0.024, 0.004], [0, 0.024]]) pl.add(new T.CylinderGeometry(0.0055, 0.0055, 0.008, 10), '#d8dadd', [x, y, -0.001], [Math.PI / 2, 0, 0]);
  dash.add(rbox(0.142, 0.078, 0.026, 0.012), '#111214', [0, 0.098, 0.003]).add(rbox(0.118, 0.013, 0.012, 0.004), '#08090a', [0, 0.1375, 0.012]);
  for (const s of [-1, 1]) for (const y of [0.078, 0.1, 0.12]) dash.add(rbox(0.009, 0.011, 0.006, 0.003), '#5d6064', [s * 0.062, y, 0.018]);
  dash.add(new T.CylinderGeometry(0.032, 0.036, 0.05, 20), '#1a1b1d', [0, 0, -0.036], [Math.PI / 2, 0, 0]).add(new T.CylinderGeometry(0.013, 0.013, 0.006, 16), color, [0, 0, 0], [Math.PI / 2, 0, 0]);
  const G = new T.Group(); G.add(rim.mesh(mats().grip), pl.mesh(mats().alloy), dash.mesh(mats().plastic)); return G;
}
// Glove closed round the rim. Wheel space: x right, y up, z to the driver.
function glove(s) {
  const k = new Kit(), w = '#e4e4e0', b = '#1a1b1d', cx = s * 0.15, y0 = 0.004;
  k.put(loft([[0.034, 0.052], [0.043, 0.036], [0.042, 0.01], [0.035, -0.022], [0.03, -0.052], [0.034, -0.085]].map(([r, d], i) => oval([cx + s * (0.018 + i * 0.0055), y0 + d - 0.004, 0.018 + i * 0.0085], [1, 0, 0.25], [0, 0.2, 1], r * 0.86, r * 0.8, 8)), b), b);
  for (let i = 0; i < 4; i++) k.put(new T.TorusGeometry(0.0255, 0.0112, 8, 14, 4.3), b, new M4().compose(new V3(cx, y0 + 0.037 - i * 0.0215, 0), new Q().setFromEuler(new T.Euler(Math.PI / 2, 0, s > 0 ? -0.9 : 0.15)), new V3(1, 1, 1)));
  k.limb([cx + s * 0.006, y0 + 0.022, 0.024], [cx - s * 0.024, y0 + 0.05, 0.02], 0.0125, b, 0.0105);
  // Plain printed chevrons on the back of the hand.
  const q = (x, y, z, l, a, wd = 0.0055) => k.add(rbox(l, wd, 0.004, 0.0015), w, [cx + s * x, y0 + y, z], [-0.35, s * 0.35, s * a]);
  q(0.03, 0.026, 0.0625, 0.034, 0.75); q(0.034, 0.008, 0.064, 0.034, 0.75); q(0.036, -0.03, 0.0745, 0.042, 1.35, 0.004); q(0.056, -0.034, 0.071, 0.038, 1.35, 0.004); return k.mesh(mats().cloth);
}

export function buildKart({ color = '#d21f2b', num = '51', size = 1, scale = 1, helmet = '#1f49b8', ghost = false, level = 'club', detail = false }) {
  fine = detail ? 3 : 2;
  const X = mats(), root = new T.Group(), body = new T.Group(), RX = [Math.PI / 2, 0, 0]; root.add(body); body.scale.setScalar(scale);
  const fit = fitCockpit(1.76 * size), wx = fit.wheel.x, wy = fit.wheel.y;
  // Three families: a sprint kart, a panelled GT with split nose and cooling pods, and a bare faceted chassis with a wing.
  const kind = level === 'super' ? 'edge' : level === 'pro' ? 'gt' : 'sprint', dark = '#17181a', steel = kind === 'edge' ? '#2b2d31' : '#8b7e70', chrome = kind === 'edge' ? '#4a4d52' : '#d3d7db', gold = '#c08f3e', silver = '#b9bec5', HV = '#f2600c', col = new T.Color(color), deep = col.clone().multiplyScalar(0.55);
  const P = new Kit(), D = new Kit(), F = new Kit(), I = new Kit(), S = new Kit(), HL = new Kit(), TL = new Kit(), RX2 = RX;

  // Chassis. Paired rails that pinch in at the pedals, cross tubes, kingpin yokes, chrome side and nose bars.
  for (const s of [-1, 1]) {
    F.tube([[-0.76, 0.11, s * 0.34], [-0.46, 0.085, s * 0.345], [-0.1, 0.065, s * 0.32], [0.18, 0.065, s * 0.27], [0.4, 0.066, s * 0.215], [0.52, 0.072, s * 0.25], [0.61, 0.085, s * 0.35]], 0.0165, steel);
    F.tube([[-0.74, 0.09, s * 0.13], [-0.2, 0.063, s * 0.13], [0.26, 0.063, s * 0.095], [0.62, 0.068, s * 0.12], [0.88, 0.08, s * 0.15]], 0.0145, steel); F.bar([0.42, 0.066, s * 0.215], [0.7, 0.07, s * 0.125], 0.013, steel);
    F.bar([-0.3, 0.07, s * 0.335], [-0.4, 0.36, s * 0.235], 0.0125, steel); F.bar([-0.66, 0.095, s * 0.335], [-0.42, 0.31, s * 0.24], 0.0105, steel);
    // Kingpin yoke, stub axle, steering arm and tie rod.
    F.bar([0.6, 0.075, s * 0.352], [0.6, 0.178, s * 0.372], 0.0145, steel); for (const h of [0.088, 0.172]) I.add(rbox(0.05, 0.012, 0.055, 0.004), '#3a3d42', [0.605, h, s * 0.38]);
    I.bar([0.6, 0.131, s * 0.375], [0.6, 0.131, s * 0.5], 0.0125, silver); I.add(new T.CylinderGeometry(0.0085, 0.0085, 0.12, 10), '#d9dde0', [0.6, 0.131, s * 0.385]); I.add(rbox(0.105, 0.012, 0.024, 0.004), '#2b2d31', [0.55, 0.118, s * 0.372], [0, s * 0.24, 0]);
    I.bar([0.5, 0.124, s * 0.36], [0.37, 0.128, s * 0.028], 0.0062, '#222427'); for (const [q, w] of [[0.498, 0.355], [0.384, 0.06]]) I.add(new T.SphereGeometry(0.0115, 10, 8), '#d9dde0', [q, 0.125, s * w]);
    // Side bars that carry the pods.
    I.tube([[0.29, 0.075, s * 0.245], [0.31, 0.088, s * 0.4], [0.27, 0.095, s * 0.515], [-0.16, 0.095, s * 0.52], [-0.22, 0.088, s * 0.44], [-0.23, 0.075, s * 0.33]], 0.0095, chrome); I.tube([[0.23, 0.1, s * 0.515], [0.19, 0.19, s * 0.5], [-0.1, 0.19, s * 0.505], [-0.13, 0.1, s * 0.52]], 0.0085, chrome); for (const q of [0.12, -0.02]) I.bar([q, 0.095, s * 0.517], [q, 0.19, s * 0.503], 0.006, chrome);
  }
  for (const [q, w, r] of [[-0.75, 0.34, 0.0145], [-0.53, 0.345, 0.0145], [-0.26, 0.335, 0.0145], [0.3, 0.245, 0.014], [0.88, 0.15, 0.013], [0.62, 0.12, 0.012]]) F.bar([q, q < -0.4 ? 0.1 : 0.068, -w], [q, q < -0.4 ? 0.1 : 0.068, w], r, steel);
  if (detail) for (const s of [-1, 1]) for (const [q, y, w] of [[-0.53, 0.1, 0.345], [-0.26, 0.068, 0.335], [0.3, 0.066, 0.245], [-0.75, 0.1, 0.34], [-0.53, 0.09, 0.13], [0.62, 0.068, 0.12]]) F.add(new T.TorusGeometry(0.0165, 0.0035, 6, 14), steel, [q, y, s * w], RX);
  I.tube([[0.64, 0.1, -0.3], [0.76, 0.12, -0.315], [0.89, 0.145, -0.24], [0.89, 0.145, 0.24], [0.76, 0.12, 0.315], [0.64, 0.1, 0.3]], 0.0095, chrome); I.tube([[0.66, 0.08, -0.2], [0.93, 0.085, -0.19], [0.93, 0.085, 0.19], [0.66, 0.08, 0.2]], 0.0095, chrome);
  // Floor tray with two painted lines.
  D.add(rbox(0.78, 0.005, 0.4, 0.002), '#1d1f22', [0.36, 0.047, 0]); for (const s of [-1, 1]) { D.add(rbox(0.5, 0.002, 0.011, 0.001), silver, [0.3, 0.0515, s * 0.062], [0, s * 0.09, 0]); D.add(rbox(0.34, 0.002, 0.011, 0.001), color, [0.42, 0.0515, s * 0.155]); }
  // Steering column in an A-frame.
  const cbx = 0.5, cpt = (t) => [cbx + (wx + 0.035 - cbx) * t, 0.07 + (wy - 0.045 - 0.07) * t]; for (const s of [-1, 1]) { const u = cpt(0.72), l = cpt(0.55); F.bar([0.47, 0.066, s * 0.105], [u[0], u[1] - 0.012, s * 0.026], 0.0095, steel); F.bar([Math.min(0.28, u[0] + 0.03), 0.066, s * 0.1], [l[0], l[1] - 0.012, s * 0.024], 0.0085, steel); } { const t = cpt(1), u = cpt(0.72); I.bar([cbx, 0.07, 0], [t[0], t[1], 0], 0.0105, '#c9ccd0'); D.add(rbox(0.045, 0.045, 0.062, 0.008), dark, [u[0], u[1], 0], [0, 0, 0.6]); I.add(new T.SphereGeometry(0.019, 14, 10), '#c9ccd0', [t[0], t[1], 0]); }
  // Solid axle, bearing carriers, vented brake disc and caliper.
  I.bar([-0.46, 0.141, -0.56], [-0.46, 0.141, 0.56], 0.0215, '#b3a898', 0.0215, 18); for (const q of [-0.335, -0.12, 0.335]) { I.add(rbox(0.018, 0.13, 0.085, 0.008), '#c3c8cd', [-0.46, 0.125, q], [0, Math.PI / 2, 0]); I.add(new T.TorusGeometry(0.031, 0.009, 8, 22), '#e2e5e8', [-0.46, 0.141, q]); }
  I.add(new T.TorusGeometry(0.073, 0.0145, 4, 30), '#8f949a', [-0.46, 0.141, 0.215], [0, 0, 0], [1, 1, 0.45]); for (let i = 0; i < 6; i++) I.add(new T.BoxGeometry(0.05, 0.011, 0.007), '#4a4d52', [-0.46 + Math.cos(i * 1.047) * 0.042, 0.141 + Math.sin(i * 1.047) * 0.042, 0.215], [0, 0, i * 1.047]); D.add(rbox(0.05, 0.075, 0.052, 0.008), color, [-0.4, 0.195, 0.215], [0, 0, -0.5]);
  // Drivetrain: finned motor, sprockets and gold chain, controller heatsink, high-voltage leads.
  const mx = -0.665, my = 0.205; I.add(new T.CylinderGeometry(0.066, 0.066, 0.21, 28), '#2a2c30', [mx, my, 0.1], RX); const nf = detail ? 26 : 12; for (let i = 0; i < nf; i++) { const a = i / nf * 6.2832; I.add(new T.BoxGeometry(0.017, 0.0045, 0.15), '#3b3e43', [mx + Math.cos(a) * 0.072, my + Math.sin(a) * 0.072, 0.105], [0, 0, a]); }
  for (const [q, r, w, c] of [[0.012, 0.074, 0.022, '#d2d6da'], [0.198, 0.074, 0.022, '#1c1d20'], [0.214, 0.05, 0.02, '#1c1d20']]) I.add(new T.CylinderGeometry(r, r, w, 28), c, [mx, my, q], RX); F.tube([[mx + 0.1, 0.1, 0.0], [mx + 0.03, 0.27, 0.0], [mx - 0.05, 0.28, 0.0], [mx - 0.09, 0.1, 0.0]], 0.009, steel);
  const cz = -0.045, R1 = 0.086, R2 = 0.03, ax = -0.46, ay = 0.141, dx = mx - ax, dy = my - ay, L0 = Math.hypot(dx, dy), th = Math.atan2(dy, dx), be = Math.acos((R1 - R2) / L0); I.add(new T.TorusGeometry(R1 - 0.008, 0.008, 6, 34), '#33363b', [ax, ay, cz], [0, 0, 0], [1, 1, 0.6]); I.add(new T.TorusGeometry(0.036, 0.009, 6, 20), '#33363b', [ax, ay, cz], [0, 0, 0], [1, 1, 0.7]); for (let i = 0; i < 5; i++) I.add(new T.BoxGeometry(0.05, 0.015, 0.006), '#33363b', [ax + Math.cos(i * 1.257) * 0.055, ay + Math.sin(i * 1.257) * 0.055, cz], [0, 0, i * 1.257]); I.add(new T.CylinderGeometry(R2 - 0.004, R2 - 0.004, 0.02, 16), '#6d7176', [mx, my, cz], RX);
  { const path = []; for (let i = 0; i <= 10; i++) { const a = th + be + (6.2832 - 2 * be) * i / 10; path.push([ax + Math.cos(a) * R1, ay + Math.sin(a) * R1, cz]); } for (let i = 0; i <= 5; i++) { const a = th - be + 2 * be * i / 5; path.push([mx + Math.cos(a) * R2, my + Math.sin(a) * R2, cz]); }
    if (!detail) I.tube(path, 0.0055, gold, true); else { const c = new T.CatmullRomCurve3(path.map(v3), true, 'catmullrom', 0.2), n = 62; for (let i = 0; i < n; i++) { const p = c.getPointAt(i / n), q = c.getPointAt(((i + 0.5) / n) % 1), a = Math.atan2(q.y - p.y, q.x - p.x); I.add(new T.BoxGeometry(0.0098, 0.0072, i % 2 ? 0.0135 : 0.009), i % 2 ? gold : '#8a6b35', [p.x, p.y, p.z], [0, 0, a]); } } }
  D.add(rbox(0.15, 0.05, 0.17, 0.008), '#232529', [-0.655, 0.135, -0.2]); for (let i = 0; i < (detail ? 12 : 6); i++) I.add(new T.BoxGeometry(0.15, 0.022, 0.004), '#54575c', [-0.655, 0.17, -0.275 + i * (detail ? 0.0137 : 0.027)]);
  for (const [o, y] of [[0, 0], [0.016, 0.012], [0.032, 0.002]]) D.tube([[-0.63 + o, 0.17 + y, -0.13], [-0.6 + o, 0.235 + y, -0.09], [-0.6 + o, 0.262 + y, 0.02], [mx + 0.03 + o, my + 0.065, 0.06 + o]], 0.0068, HV); D.tube([[-0.6, 0.16, -0.28], [-0.5, 0.2, -0.33], [-0.4, 0.17, -0.375], [-0.3, 0.17, -0.4]], 0.0072, HV); D.tube([[-0.7, 0.15, -0.28], [-0.72, 0.12, -0.05], [-0.7, 0.12, 0.2], [-0.56, 0.19, 0.33], [-0.3, 0.17, 0.4]], 0.0055, '#d11a1a');
  // Batteries, slung low on both sides.
  const packX = kind === 'edge' ? -0.06 : -0.12; for (const s of [-1, 1]) { D.add(rbox(0.38, 0.125, 0.1, 0.012), '#24272c', [packX, 0.14, s * 0.41]); for (let i = 0; i < 6; i++) D.add(rbox(0.01, 0.11, 0.004, 0.0015), '#3a3e44', [packX - 0.15 + i * 0.06, 0.14, s * 0.463]); D.add(rbox(0.09, 0.03, 0.004, 0.002), HV, [packX + 0.1, 0.175, s * 0.4635]); }

  // Seat: one wrapped shell with raised shoulders and a coloured edge.
  const shell = [[0.02, 0.075, 0.15, 0.035], [-0.14, 0.05, 0.195, 0.1], [-0.33, 0.052, 0.22, 0.17], [-0.445, 0.17, 0.227, 0.19], [-0.5, 0.33, 0.227, 0.17], [-0.545, 0.47, 0.21, 0.125], [-0.58, 0.57, 0.155, 0.05]].map(([x, y, w, q]) => [[x + q, y + q * 0.62, -w], [x + q * 0.42, y + q * 0.2, -w * 0.99], [x + 0.012, y + 0.008, -w * 0.72], [x, y, 0], [x + 0.012, y + 0.008, w * 0.72], [x + q * 0.42, y + q * 0.2, w * 0.99], [x + q, y + q * 0.62, w]]);
  S.put(loft(shell, '#1a1b1e', { closed: false }), dark); for (const e of [0, 6]) S.tube(shell.map((r) => r[e]), 0.0065, kind === 'sprint' ? dark : deep); S.tube([shell[6][0], shell[6][2], [shell[6][3][0] - 0.01, shell[6][3][1] + 0.02, 0], shell[6][4], shell[6][6]], 0.0065, kind === 'sprint' ? dark : deep);
  D.put(loft(shell.slice(2, 6).map((r) => [r[2], r[3], r[4]].map(([x, y, z]) => [x + 0.012, y + 0.012, z * 0.82])), '#26282c', { closed: false }), dark);

  const both = (rings, c, o) => { P.put(loft(rings, c, o), color).put(loft(mirror(rings), c, o), color); };
  if (kind === 'sprint') {
    // Full-width swept nose, broad steering panel with vents, rounded pods.
    const nose = [-0.655, -0.6, -0.47, -0.3, -0.13, 0, 0.13, 0.3, 0.47, 0.6, 0.655].map((z) => { const a = Math.abs(z) / 0.655, x = 1.08 - 0.4 * a ** 2.3, y0 = 0.042 + 0.03 * a * a, h = 0.135 + 0.055 * a ** 2 - (a > 0.97 ? 0.05 : 0), d = 0.23 - 0.1 * a; return [[x, y0 + h * 0.28, z], [x - 0.012, y0 + h * 0.6, z], [x - d * 0.32, y0 + h * 0.9, z], [x - d * 0.72, y0 + h, z], [x - d, y0 + h * 0.95, z], [x - d * 0.93, y0 + h * 0.5, z], [x - d * 0.75, y0, z], [x - 0.03, y0, z]]; });
    P.put(loft(nose, (u, v, q) => { const a = Math.abs(q.z); return a > 0.5 ? dark : a > 0.455 ? '#f1f1ec' : a > 0.19 && a < 0.215 ? '#f1f1ec' : color; }), color); D.put(loft([-0.6, -0.3, 0, 0.3, 0.6].map((z) => { const x = 1.088 - 0.4 * (Math.abs(z) / 0.655) ** 2.3; return [[x, 0.034, z], [x, 0.046, z], [x - 0.1, 0.046, z], [x - 0.1, 0.034, z]]; }), dark), dark);
    const pan = [[0.965, 0.165, 0.105, 0.035], [0.9, 0.255, 0.135, 0.06], [0.79, 0.375, 0.15, 0.075], [0.68, 0.475, 0.152, 0.08], [0.585, 0.545, 0.142, 0.07], [0.515, 0.575, 0.12, 0.04]].map(([x, y, w, d]) => [[x + 0.016, y + 0.02, 0], [x + 0.008, y + 0.012, w * 0.62], [x - 0.02, y - 0.02, w * 0.98], [x - 0.035 - d * 0.6, y - 0.045 - d * 0.6, w], [x - 0.05 - d * 0.55, y - 0.04 - d * 0.5, w * 0.93], [x - 0.018, y - 0.022, w * 0.6], [x - 0.012, y - 0.014, 0], [x - 0.018, y - 0.022, -w * 0.6], [x - 0.05 - d * 0.55, y - 0.04 - d * 0.5, -w * 0.93], [x - 0.035 - d * 0.6, y - 0.045 - d * 0.6, -w], [x - 0.02, y - 0.02, -w * 0.98], [x + 0.008, y + 0.012, -w * 0.62]]);
    P.put(loft(pan, (u, v, q) => { const a = Math.abs(q.z); return a > 0.108 ? dark : a > 0.094 ? '#f1f1ec' : color; }), color); for (let i = 0; i < 3; i++) D.add(rbox(0.012, 0.009, 0.13, 0.003), '#0c0d0e', [0.862 - i * 0.034, 0.328 + i * 0.036, 0], [0, 0, 0.85]);
    both([-0.285, -0.24, -0.1, 0.1, 0.27, 0.345, 0.37].map((x, i) => { const e = [0.55, 0.88, 1, 1, 0.95, 0.75, 0.45][i], z1 = 0.655 * (0.9 + 0.1 * e), h = 0.175 * e; return [[x, 0.066, 0.545], [x, 0.062, z1 - 0.035], [x, 0.085, z1 - 0.004], [x, 0.07 + h * 0.6, z1], [x, 0.07 + h * 0.94, z1 - 0.025], [x, 0.07 + h, 0.565], [x, 0.07 + h * 0.6, 0.545]]; }), (u, v, q) => (u > 0.62 ? dark : u > 0.585 ? '#f1f1ec' : color));
    D.put(loft([-0.66, -0.58, -0.3, 0, 0.3, 0.58, 0.66].map((z) => { const a = Math.abs(z) / 0.66; return oval([-0.86 + 0.07 * a ** 3, 0.165, z], [1, 0, 0], [0, 1, 0], 0.036, 0.075 - 0.02 * a - (a > 0.95 ? 0.02 : 0), 10); }), dark), dark); for (const s of [-1, 1]) { D.bar([-0.75, 0.11, s * 0.28], [-0.84, 0.15, s * 0.28], 0.013, dark); TL.add(rbox(0.12, 0.018, 0.008, 0.004), '#fff', [-0.894, 0.185, s * 0.36], [0, Math.PI / 2 + s * 0.04, 0]); HL.add(rbox(0.085, 0.014, 0.008, 0.004), '#fff', [0.985, 0.125, s * 0.335], [0, Math.PI / 2 - s * 0.36, 0]); }
  } else if (kind === 'gt') {
    // Silver shells either side of a dark keel, a slim spine up to the wheel, pods with cooling fins.
    D.put(loft([-0.6, -0.42, -0.2, 0, 0.2, 0.42, 0.6].map((z) => { const a = Math.abs(z) / 0.6, x = 1.075 - 0.27 * a ** 2.4; return [[x, 0.045, z], [x + 0.004, 0.06, z], [x - 0.03, 0.115, z], [x - 0.14, 0.135, z], [x - 0.24, 0.1, z], [x - 0.22, 0.045, z]]; }), '#1b1c20'), dark);
    both([0.205, 0.25, 0.36, 0.5, 0.61, 0.655].map((z, i) => { const a = z / 0.655, x = 1.075 - 0.33 * a ** 2.4, lift = [0.075, 0.095, 0.115, 0.13, 0.14, 0.135][i], y0 = [0.128, 0.118, 0.098, 0.072, 0.062, 0.075][i], d = [0.17, 0.2, 0.22, 0.2, 0.15, 0.1][i]; return [[x + 0.004, y0, z], [x - 0.006, y0 + lift * 0.55, z], [x - d * 0.35, y0 + lift * 0.94, z], [x - d * 0.8, y0 + lift, z], [x - d, y0 + lift * 0.85, z], [x - d * 0.95, y0 + 0.02, z], [x - d * 0.5, y0 + 0.02, z]]; }), (u, v, q) => (u < 0.09 ? color : silver));
    for (const s of [-1, 1]) { HL.add(rbox(0.21, 0.0105, 0.01, 0.004), '#fff', [0.988, 0.092, s * 0.37], [0, Math.PI / 2 - s * 0.44, 0]); HL.add(rbox(0.05, 0.0105, 0.01, 0.004), '#fff', [0.905, 0.104, s * 0.5], [0, Math.PI / 2 - s * 0.72, s * 0.5]); }
    const sp = [[1.02, 0.12, 0.05, 0.03], [0.985, 0.2, 0.082, 0.06], [0.9, 0.315, 0.097, 0.075], [0.79, 0.425, 0.108, 0.08], [0.68, 0.51, 0.114, 0.075], [0.58, 0.565, 0.108, 0.06], [0.52, 0.58, 0.09, 0.035]].map(([x, y, w, d]) => [[x + 0.02, y + 0.02, 0], [x + 0.014, y + 0.014, w * 0.42], [x - 0.004, y - 0.006, w * 0.86], [x - 0.04, y - 0.045, w], [x - d, y - d * 1.05, w * 0.8], [x - d * 0.85, y - d * 0.95, 0], [x - d, y - d * 1.05, -w * 0.8], [x - 0.04, y - 0.045, -w], [x - 0.004, y - 0.006, -w * 0.86], [x + 0.014, y + 0.014, -w * 0.42]]);
    P.put(loft(sp, (u, v, q) => { const a = Math.abs(q.z); return u > 0.14 && a < 0.046 ? '#1b1c20' : u > 0.14 && a < 0.058 ? color : silver; }), color);
    both([-0.3, -0.27, -0.1, 0.12, 0.3, 0.36].map((x, i) => { const e = [0.72, 0.95, 1, 0.98, 0.9, 0.82][i], z1 = 0.62 + 0.04 * e, h = 0.2 * e; return [[x, 0.06, 0.5], [x, 0.056, z1 - 0.05], [x + 0.004, 0.085, z1 - 0.008], [x + 0.012, 0.07 + h * 0.52, z1], [x, 0.07 + h * 0.96, z1 - 0.05], [x, 0.07 + h, 0.53], [x, 0.07 + h * 0.7, 0.5]]; }), (u, v, q) => (q.y < 0.1 ? '#1b1c20' : silver));
    for (const s of [-1, 1]) { D.add(rbox(0.012, 0.125, 0.12, 0.006), '#0d0e10', [0.366, 0.145, s * 0.572]); for (let i = 0; i < 8; i++) I.add(new T.BoxGeometry(0.014, 0.112, 0.004), '#4b4e54', [0.373, 0.145, s * (0.522 + i * 0.0145)]); P.add(rbox(0.3, 0.012, 0.006, 0.003), color, [0.02, 0.205, s * 0.655], [s * 0.35, 0, 0]); TL.add(rbox(0.1, 0.01, 0.005, 0.003), '#fff', [-0.215, 0.165, s * 0.66]); }
    D.put(loft([-0.64, -0.5, -0.25, 0, 0.25, 0.5, 0.64].map((z) => { const a = Math.abs(z) / 0.64, x = -0.85 + 0.06 * a ** 3; return [[x, 0.08, z], [x - 0.03, 0.12, z], [x - 0.02, 0.21 + 0.025 * a, z], [x + 0.02, 0.235 + 0.025 * a, z], [x + 0.07, 0.22 + 0.02 * a, z], [x + 0.06, 0.09, z]]; }), '#1b1c20'), dark); both([0.3, 0.42, 0.56, 0.64].map((z, i) => { const x = -0.82 + 0.05 * (z / 0.64) ** 3, y = 0.232 + 0.02 * (z / 0.64), h = [0.004, 0.035, 0.045, 0.03][i]; return [[x - 0.045, y, z], [x - 0.04, y + h, z], [x + 0.06, y + h + 0.006, z], [x + 0.075, y - 0.005, z]]; }), silver); TL.add(rbox(0.36, 0.012, 0.008, 0.004), '#fff', [-0.882, 0.18, 0], [0, Math.PI / 2, 0]); for (const s of [-1, 1]) TL.add(rbox(0.15, 0.02, 0.008, 0.004), '#fff', [-0.876, 0.188, s * 0.42], [0, Math.PI / 2 + s * 0.05, 0]);
  } else {
    // Bare chassis with folded-plate bodywork: nothing curved, everything chamfered.
    const K = '#1e2023', K2 = '#292b2f', facet = (rings, c) => { const p = [], id = [], n = rings[0].length; rings.forEach((r) => r.forEach((q) => p.push(...q))); for (let i = 0; i < rings.length - 1; i++) for (let j = 0; j < n; j++) { const a = i * n + j, b = i * n + (j + 1) % n; id.push(a, b, a + n, b, b + n, a + n); } for (const e of [0, rings.length - 1]) for (let j = 1; j < n - 1; j++) e ? id.push(e * n, e * n + j, e * n + j + 1) : id.push(0, j + 1, j); let g = new T.BufferGeometry(); g.setAttribute('position', new T.Float32BufferAttribute(p, 3)); g.setIndex(id); g = g.toNonIndexed(); g.computeVertexNormals(); P.put(g, c); };
    facet([[-0.66, 0.74], [-0.58, 0.84], [-0.24, 1.0], [0.24, 1.0], [0.58, 0.84], [0.66, 0.74]].map(([z, x]) => [[x + 0.035, 0.038, z], [x + 0.035, 0.05, z], [x - 0.16, 0.056, z], [x - 0.16, 0.038, z]]), K2);
    facet([[-0.235, 0.985], [-0.17, 1.02], [0.17, 1.02], [0.235, 0.985]].map(([z, x]) => [[x - 0.012, 0.058, z], [x, 0.125, z], [x - 0.07, 0.185, z], [x - 0.27, 0.215, z], [x - 0.27, 0.1, z]]), K); D.add(rbox(0.006, 0.05, 0.33, 0.002), '#0a0b0c', [1.022, 0.09, 0]);
    for (const s of [-1, 1]) { const m = (r) => (s > 0 ? r : mirror(r)); facet(m([[0.25, 0.975, 0.14, 0.19], [0.44, 0.905, 0.15, 0.185], [0.6, 0.815, 0.14, 0.21], [0.645, 0.77, 0.12, 0.2]].map(([z, x, y0, y1]) => [[x, y0, z], [x - 0.012, y1 - 0.018, z], [x - 0.05, y1, z], [x - 0.17, y1 + 0.012, z], [x - 0.15, y0 + 0.01, z]])), K); facet(m([[0.648, 0], [0.66, 0]].map(([z]) => [[0.83, 0.04, z], [0.79, 0.15, z], [0.7, 0.25, z], [0.6, 0.235, z], [0.61, 0.04, z]])), K2);
      HL.add(rbox(0.33, 0.009, 0.01, 0.003), '#fff', [0.902, 0.118, s * 0.43], [0, Math.PI / 2 - s * 0.47, 0]); P.add(rbox(0.33, 0.006, 0.008, 0.002), color, [0.9, 0.098, s * 0.43], [0, Math.PI / 2 - s * 0.47, 0]);
      facet(m([[-0.26, 0.6], [-0.2, 1], [0.22, 1], [0.33, 0.45]].map(([x, e]) => [[x, 0.06, 0.475], [x, 0.06, 0.59], [x, 0.1, 0.632], [x, 0.1 + 0.075 * e, 0.62], [x, 0.11 + 0.095 * e, 0.56], [x, 0.11 + 0.095 * e, 0.475]])), K); for (let i = 0; i < 4; i++) D.add(rbox(0.05, 0.004, 0.09, 0.0015), '#0a0b0c', [0.12 - i * 0.075, 0.2085, s * 0.52], [0, s * 0.4, 0]); P.add(rbox(0.36, 0.007, 0.006, 0.002), color, [0.0, 0.142, s * 0.63]);
      // Swan-neck wing mounts and raked end plates.
      F.tube([[-0.66, 0.1, s * 0.25], [-0.72, 0.34, s * 0.25], [-0.78, 0.565, s * 0.25], [-0.86, 0.6, s * 0.25], [-0.9, 0.555, s * 0.25]], 0.0115, steel); F.bar([-0.53, 0.1, s * 0.25], [-0.735, 0.4, s * 0.25], 0.0085, steel); facet([[s * 0.585, 0], [s * 0.594, 0]].map(([z]) => (s > 0 ? [[-0.74, 0.5, z], [-0.77, 0.63, z], [-0.98, 0.675, z], [-1.04, 0.6, z], [-0.99, 0.455, z], [-0.84, 0.44, z]] : [[-0.74, 0.5, z], [-0.77, 0.63, z], [-0.98, 0.675, z], [-1.04, 0.6, z], [-0.99, 0.455, z], [-0.84, 0.44, z]].reverse())), K2); P.add(rbox(0.13, 0.008, 0.003, 0.001), color, [-0.89, 0.635, s * 0.5965], [0, 0, 2.93]);
      TL.add(rbox(0.13, 0.034, 0.008, 0.004), '#fff', [-0.873, 0.165, s * 0.45], [0, Math.PI / 2, 0]); D.add(rbox(0.17, 0.075, 0.05, 0.006), '#141518', [-0.845, 0.165, s * 0.45], [0, Math.PI / 2, 0]); }
    for (const [x, y, c, r] of [[-0.84, 0.54, 0.17, 0.1], [-0.975, 0.598, 0.085, 0.42]]) { const f = (z) => [[c / 2, -0.004], [c * 0.3, 0.012], [-c * 0.1, 0.009], [-c / 2, 0.001], [-c * 0.1, -0.008], [c * 0.3, -0.013]].map(([a, b]) => [x + a * Math.cos(r) + b * Math.sin(r), y - a * Math.sin(r) + b * Math.cos(r), z]); P.put(loft([-0.585, -0.2, 0.2, 0.585].map(f), K2, { detail: 1 }), K2); } TL.add(rbox(0.5, 0.008, 0.006, 0.003), '#fff', [-1.018, 0.612, 0], [0, Math.PI / 2, 0]);
    facet([[-0.56, 0], [0.56, 0]].map(([z]) => [[-0.84, 0.085, z], [-0.875, 0.095, z], [-0.875, 0.125, z], [-0.84, 0.135, z]]), K2); for (const s of [-1, 1]) F.bar([-0.75, 0.1, s * 0.3], [-0.85, 0.11, s * 0.3], 0.012, steel);
  }
  const hlm = new T.MeshBasicMaterial({ color: '#f3f7ff', toneMapped: false }), tlm = new T.MeshBasicMaterial({ color: '#8c0d0a', toneMapped: false }), lamp = (k, m) => { const q = k.mesh(m); m.vertexColors = false; q.castShadow = q.receiveShadow = false; return q; };
  body.add(P.mesh(kind === 'edge' ? X.satin : X.paint), D.mesh(X.plastic), F.mesh(X.frame), I.mesh(X.metal), S.mesh(X.seat), lamp(HL, hlm), lamp(TL, tlm)); void RX2;

  // Steering assembly, tilted towards the driver, with a grip node at nine and at three o'clock.
  const til = 0.46, wg = new T.Group(), spin = new T.Group(), nodes = [-1, 1].map((q) => { const n = new T.Object3D(); n.position.set(q * 0.15, 0.004, 0); spin.add(n); return n; }); wg.position.copy(fit.wheel); wg.quaternion.setFromRotationMatrix(new M4().makeBasis(new V3(0, 0, 1), new V3(Math.sin(til), Math.cos(til), 0), new V3(-Math.cos(til), Math.sin(til), 0))); wg.add(spin); body.add(wg);
  if (detail) spin.add(steering(color)); else spin.add(new Kit().add(new T.TorusGeometry(0.15, 0.016, 7, 20), '#26282b').add(rbox(0.14, 0.078, 0.026, 0.012), '#111214', [0, 0.098, 0]).add(new T.BoxGeometry(0.28, 0.03, 0.006), '#3a3c40', [0, 0, -0.006]).mesh(X.grip));
  const gloves = nodes.map((n, i) => { const q = i ? 1 : -1, g = new T.Group(), m = detail ? glove(q) : new Kit().add(new T.SphereGeometry(0.043, 9, 7), '#1a1b1d', [q * 0.158, 0, 0.01], [0, 0, 0], [0.85, 1.15, 1]).limb([q * 0.165, -0.01, 0.02], [q * 0.196, -0.08, 0.06], 0.034, '#1a1b1d', 0.031).mesh(X.cloth); m.position.set(-q * 0.15, -0.004, 0); g.add(m); n.add(g); return g; });

  // Driver: skeleton, joints and springs live in driver-rig.js. Helmet and boots ride on their bones.
  const z = size, suit = '#' + new T.Color(color).multiplyScalar(0.8).getHexString(), rig = new DriverRig({ fit, geo: { loft, oval }, cloth: X.cloth, suit, trim: '#e9e9e4', wheel: { group: wg, spin, nodes } }), hr = 0.137 * (0.6 + 0.4 * z), hd = [0.022 * z, hr * 0.6, 0], H = new Kit(), Vz = new Kit(), headM = new T.Group(); body.add(rig.group);
  H.put(new T.SphereGeometry(hr, 30, 22), helmet, new M4().compose(v3(hd), new Q().setFromEuler(new T.Euler(0, 0, -0.08)), new V3(1.12, 1.03, 0.93)));
  H.put(loft([-0.9, -0.55, 0, 0.55, 0.9].map((a) => { const c = Math.cos(a * 1.15), n = Math.sin(a * 1.15), R = hr * 1.13; return [[0, -0.36], [0.05, -0.5], [0.02, -0.72], [-0.12, -0.78], [-0.14, -0.4]].map(([o, y]) => [hd[0] + c * (R + o * hr) + hr * 0.02, hd[1] + y * hr, n * (R + o * hr) * 0.86]); }), helmet), helmet);
  H.put(new T.TorusGeometry(hr * 1.005, hr * 0.055, 6, 30, Math.PI), '#f3f3ef', new M4().compose(v3(hd), new Q(), new V3(1.12, 1.03, 1))); H.add(new T.TorusGeometry(hr * 0.78, hr * 0.09, 8, 24), dark, [hd[0], hd[1] - hr * 0.62, 0], RX); for (const q of [-1, 1]) H.add(new T.CylinderGeometry(hr * 0.13, hr * 0.13, hr * 0.06, 14), '#c9ccd0', [hd[0] + hr * 0.2, hd[1] + hr * 0.08, q * hr * 0.93], RX);
  Vz.put(new T.SphereGeometry(hr * 1.012, 26, 10, Math.PI * 0.62, Math.PI * 0.76, 1.13, 0.66), '#10131a', new M4().compose(v3(hd), new Q(), new V3(1.135, 1.03, 0.95))); headM.add(H.mesh(X.paint), Vz.mesh(X.visor)); rig.b.Head.add(headM);
  for (const n of 'LR') { const k = new Kit(), q = z; k.put(loft([[-0.052, 0.034, 0.03, 0.012], [-0.03, 0.052, 0.037, 0.02], [0.02, 0.05, 0.038, 0.014], [0.075, 0.034, 0.042, -0.008], [0.13, 0.024, 0.043, -0.02], [0.175, 0.018, 0.034, -0.027], [0.192, 0.01, 0.018, -0.032]].map(([x, h, w, y]) => oval([x * q, (y - 0.018) * q, 0], [0, 0, 1], [0, 1, 0], w * q, h * q, 10)), (u, v, c) => (c.y < -0.05 * q ? '#d9d9d4' : '#1b1c1f')), dark); k.add(new T.TorusGeometry(0.044 * q, 0.0075, 6, 18), '#e9e9e4', [-0.004, 0.022 * q, 0], RX); rig.b['Foot' + n].add(k.mesh(X.cloth)); }
  // Pedals hinge at the floor and are pushed by the ball of each foot: brake left, throttle right.
  const pvx = fit.heel.x + fit.foot.ball * 0.485 + 0.05, pvy = 0.062, pedals = [-1, 1].map((q) => { const g = new T.Group(), k = new Kit(), R = 0.14 * Math.sqrt(z); g.position.set(pvx, pvy, fit.heel.z * q); k.tube([[0, 0, 0], [R * 0.5, -0.008, 0], [R * 1.15, 0, 0]], 0.0075, chrome).add(new T.CylinderGeometry(0.011, 0.011, 0.075, 12), '#3a3d42', [0, 0, 0], RX).add(rbox(0.088, 0.008, 0.07, 0.003), q > 0 ? '#2fae62' : '#d43a2b', [R, 0.007, 0]); for (let i = -1; i < 2; i++) k.add(rbox(0.006, 0.004, 0.062, 0.001), '#15161a', [R + i * 0.024, 0.0125, 0]); g.add(k.mesh(X.metal)); body.add(g); return g; });
  const press = () => { rig.ball.forEach((p, i) => { pedals[i].rotation.z = Math.atan2(p.y - pvy, p.x + 0.012 - pvx); }); gloves.forEach((g, i) => g.quaternion.copy(rig.grip[i])); }; press();
  let leds = null, scr = null;
  if (detail) {
    const cv = document.createElement('canvas'); cv.width = 256; cv.height = 150; const tx = new T.CanvasTexture(cv); tx.colorSpace = T.SRGBColorSpace; tx.anisotropy = 4;
    const sm = new T.Mesh(new T.PlaneGeometry(0.1, 0.0585), new T.MeshBasicMaterial({ map: tx, toneMapped: false })); sm.position.set(0, 0.0975, 0.0185); spin.add(sm); scr = { cv, tx };
    leds = Array.from({ length: 9 }, (_, i) => { const m = new T.Mesh(new T.PlaneGeometry(0.0085, 0.0062), new T.MeshBasicMaterial({ color: '#111', toneMapped: false })); m.position.set(-0.05 + i * 0.0105 + Math.floor(i / 3) * 0.008, 0.1378, 0.0192); spin.add(m); return m; });
  }

  const wheels = [[0.6, 0.5, 0], [0.6, -0.5, 0], [-0.46, 0.56, 1], [-0.46, -0.56, 1]].map(([x, zz, r]) => { const p = new T.Group(), w = wheel(r, kind === 'edge' ? '#2f3237' : level === 'cadet' || level === 'junior' ? '#c3c7cb' : gold, kind === 'edge' ? '#' + col.getHexString() : '#8d8d8a'), R = r ? 0.141 : 0.131; p.position.set(x, R, zz); p.add(w); body.add(p); return { p, w, R }; });
  const tex = plate(num), dm = new T.MeshStandardMaterial({ map: tex, transparent: true, roughness: 0.4, polygonOffset: true, polygonOffsetFactor: -2 }), dec = (w, h, pos, rot) => { const q = new T.Mesh(new T.PlaneGeometry(w, h), dm); q.position.set(...pos); q.rotation.set(...rot, 'YXZ'); body.add(q); };
  if (kind === 'sprint') dec(0.15, 0.13, [0.748, 0.447, 0], [-0.745, Math.PI / 2, 0]); else if (kind === 'gt') { const b = new T.Mesh(rbox(0.19, 0.165, 0.012, 0.03), new T.MeshStandardMaterial({ color, roughness: 0.4 })); for (const q of [-1, 1]) { const c = q > 0 ? b : b.clone(); c.position.set(0.19, 0.235, q * 0.47); c.rotation.x = -q * 0.32; c.castShadow = true; body.add(c); } } else dec(0.15, 0.125, [0.86, 0.2115, 0], [-1.42, Math.PI / 2, 0]);
  if (kind === 'gt') { dec(0.16, 0.14, [0.19, 0.238, 0.4785], [-0.32, 0, 0]); dec(0.16, 0.14, [0.19, 0.238, -0.4785], [-0.32, Math.PI, 0]); } else { dec(0.16, 0.115, [-0.05, kind === 'edge' ? 0.14 : 0.155, kind === 'edge' ? 0.6345 : 0.6585], [0, 0, 0]); dec(0.16, 0.115, [-0.05, kind === 'edge' ? 0.14 : 0.155, kind === 'edge' ? -0.6345 : -0.6585], [0, Math.PI, 0]); }
  dec(0.17, 0.12, [kind === 'sprint' ? -0.8985 : kind === 'gt' ? -0.8825 : -0.88, kind === 'edge' ? 0.155 : kind === 'gt' ? 0.135 : 0.165, 0], [0, -Math.PI / 2, 0]);
  const sd = new T.Mesh(new T.PlaneGeometry(2.3, 1.75).rotateX(-Math.PI / 2), new T.MeshBasicMaterial({ map: shadowTex(), transparent: true, depthWrite: false, opacity: 0.75 })); sd.position.set(0.05, 0.02, 0); sd.scale.setScalar(scale); sd.renderOrder = 1; root.add(sd);
  if (ghost) { const gm = new T.MeshStandardMaterial({ color, transparent: true, opacity: 0.42, roughness: 0.4, emissive: color, emissiveIntensity: 0.25 }); root.traverse((o) => { if (o.isMesh && o.material !== dm) { o.material = gm; o.castShadow = false; } }); sd.visible = false; }

  const eye = fit.eye.clone().multiplyScalar(scale), LC = ['#27ff5a', '#27ff5a', '#27ff5a', '#f4f6ff', '#f4f6ff', '#f4f6ff', '#ff3a1e', '#ff3a1e', '#ff3a1e']; let ph = 0, skip = 0, lag = 0;
  return {
    root, body, eye, spin, rig,
    firstPerson(on) { headM.visible = !on; rig.upper.visible = !on; },
    dash(o) { // o: {time, speed, kw, best, delta, lap, bat, frac}
      if (!scr) return; leds.forEach((m, i) => m.material.color.set(i < Math.round(o.frac * 9) ? LC[i] : '#0c0d0e'));
      const g = scr.cv.getContext('2d'), ink = '#16191a', f = (s, w = 600) => `${w} ${s}px "Saira Condensed", sans-serif`, t = (s, x, y, a, w) => { g.textAlign = a; g.fillText(s, x, y, w); }; g.fillStyle = '#c4ccc6'; g.fillRect(0, 0, 256, 150); g.fillStyle = g.strokeStyle = ink; g.textBaseline = 'middle'; g.lineWidth = 2;
      for (const r of [[1, 1, 254, 38], [1, 39, 254, 60], [1, 99, 84, 50], [85, 99, 86, 50], [171, 99, 84, 50]]) g.strokeRect(...r);
      g.font = f(28); t(o.delta, 8, 21, 'left', 90); t('L' + o.lap, 128, 21, 'center'); t(o.kw + ' kW', 248, 21, 'right', 80); g.font = f(58, 700); t(o.time, 128, 72, 'center', 244); g.font = f(24); t(o.best, 43, 125, 'center', 76); t(o.bat, 213, 125, 'center', 76);
      g.fillRect(86, 100, 84, 48); g.fillStyle = '#dfe6e0'; g.font = f(42, 700); t(o.speed, 128, 126, 'center'); scr.tx.needsUpdate = true;
    },
    // steerA is the road-wheel angle, positive to the right. The wheel turns the same way: clockwise for right.
    pose(x, y, h, steerA, v, dt, slip = 0, o = {}) {
      root.position.set(x, 0, y); root.rotation.y = -h; const wa = steerA * 2.05; spin.rotation.z = -wa;
      // Far-off rivals solve their pose a few times a second; anyone near or on camera, every frame.
      lag += dt; if (detail || o.near || ++skip % 6 === 0) { rig.update(Math.min(lag, 0.1), { wheel: wa, throttle: o.throttle, brake: o.pedal, lat: o.lat, acc: o.acc, look: o.look, bump: (o.rough || 0) * Math.sin(ph * 9) }); press(); lag = 0; }
      for (let i = 0; i < 4; i++) { if (i < 2) wheels[i].p.rotation.y = -steerA; if (!(o.lock && i > 1)) wheels[i].w.rotation.z -= v * dt / wheels[i].R; }
      tlm.color.set(o.brake ? '#ff3a26' : '#a30f0b'); ph += dt * Math.abs(v); const b = o.rough || 0, f = Math.min(1, dt * 12), lim = (a, m) => Math.max(-m, Math.min(m, a)); body.position.y = b * 0.012 * Math.sin(ph * 5.7) + b * 0.006 * Math.sin(ph * 13.1);
      body.rotation.x += (lim((o.lat || 0) * 0.0022, 0.03) + b * 0.018 * Math.sin(ph * 6.9) - body.rotation.x) * f; body.rotation.z += (lim((o.acc || 0) * 0.0016, 0.018) + b * 0.012 * Math.sin(ph * 4.3) - body.rotation.z) * f;
    },
    dispose() { const keep = new Set(Object.values(wheelGeo).flat()); root.traverse((o) => { if (o.isMesh && !keep.has(o.geometry)) o.geometry.dispose(); }); rig.upper.skeleton.dispose(); dm.dispose(); tex.dispose(); hlm.dispose(); tlm.dispose(); scr?.tx.dispose(); root.removeFromParent(); },
  };
}

// Building blocks, also used by godot/tools/kart.mjs.
export const parts = { Kit, loft, mirror, oval, rbox, wheel, glove };
