// Electric racing kart and driver. Model space: x forward, y up, z to the driver's right.
// Panels are lofted from cross-sections, then merged by material so a full grid stays cheap.
import * as T from '../vendor/three.module.min.js';
import { TEX } from './tex.js';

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
    metal: std({ roughness: 0.3, metalness: 0.92 }), frame: std({ roughness: 0.32, metalness: 0.25 }), cloth: std({ roughness: 0.95, envMapIntensity: 0.55, ...(TEX.clothN ? { normalMap: TEX.clothN, normalScale: new T.Vector2(0.72, 0.72) } : {}) }), visor: std({ roughness: 0.08, metalness: 0.75 }), grip: std({ roughness: 0.97, envMapIntensity: 0.6, ...nm(0.8) }), alloy: std({ roughness: 0.42, metalness: 0.45, envMapIntensity: 0.7 }),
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
function wheel(rear) {
  const k = rear ? 'r' : 'f';
  if (!wheelGeo[k]) {
    const R = rear ? 0.141 : 0.131, W = rear ? 0.205 : 0.132, h = W / 2, t = new Kit(), m = new Kit(), rx = Math.PI / 2, lathe = (a, s) => new T.LatheGeometry(a.map((p) => new T.Vector2(...p)), s).rotateX(rx);
    t.put(lathe([[0.066, -h * 0.88], [R * 0.8, -h], [R * 0.93, -h * 0.94], [R * 0.985, -h * 0.76], [R, -h * 0.45], [R, 0], [R, h * 0.45], [R * 0.985, h * 0.76], [R * 0.93, h * 0.94], [R * 0.8, h], [0.066, h * 0.88]], 36), '#1c1c1e');
    for (const s of [-1, 1]) t.put(new T.TorusGeometry(R * 0.72, 0.0022, 4, 36), '#c9b400', new M4().makeTranslation(0, 0, s * h * 0.985));
    m.put(lathe([[0.03, -h * 0.55], [0.055, -h * 0.75], [0.067, -h * 0.9], [0.063, -h * 0.4], [0.063, h * 0.4], [0.067, h * 0.9], [0.055, h * 0.75], [0.03, h * 0.55]], 24), '#c7cace');
    m.add(new T.CylinderGeometry(0.026, 0.026, W * 0.9, 16), '#7d8187', [0, 0, 0], [rx, 0, 0]);
    for (let i = 0; i < 3; i++) for (const s of [-1, 1]) m.add(new T.CylinderGeometry(0.006, 0.006, 0.012, 6), '#2b2d30', [Math.cos(i * 2.094) * 0.04, Math.sin(i * 2.094) * 0.04, s * h * 0.62], [rx, 0, 0]);
    wheelGeo[k] = [t.mesh(null).geometry, m.mesh(null).geometry];
  }
  const g = new T.Group(), a = new T.Mesh(wheelGeo[k][0], mats().rubber), b = new T.Mesh(wheelGeo[k][1], mats().metal); a.castShadow = true; g.add(a, b); return g;
}

// Steering wheel: alloy plate with drilled spokes, suede rim, and a dash at the top.
function steering(color) {
  const R = 0.15, rim = new Kit(), pl = new Kit(), dash = new Kit(), pt = [], N = 44;
  for (let i = 0; i < N; i++) { const a = i / N * 6.2832, y = Math.sin(a) * R; pt.push(new V3(Math.cos(a) * R, Math.min(y, 0.112 + (y - 0.112) * 0.32), 0)); }
  const g = new T.TubeGeometry(new T.CatmullRomCurve3(pt, true), 88, 0.0165, 14, true).toNonIndexed(), P = g.attributes.position, c = [], A = new T.Color('#17181a'), B = new T.Color('#5c5e61'), Z = new T.Color('#26282b');
  for (let i = 0; i < P.count; i += 3) { const y = (P.getY(i) + P.getY(i + 1) + P.getY(i + 2)) / 3, q = y < -0.052 ? B : y > 0.098 ? A : Z; for (let j = 0; j < 3; j++) c.push(q.r, q.g, q.b); }
  g.setAttribute('color', new T.Float32BufferAttribute(c, 3)); rim.put(g, '#fff');
  const sh = new T.Shape(); sh.moveTo(-0.026, 0.03); sh.lineTo(-0.1, -0.012); sh.lineTo(-0.142, -0.016); sh.lineTo(-0.139, -0.052); sh.lineTo(-0.094, -0.05); sh.quadraticCurveTo(-0.05, -0.034, -0.02, -0.03); sh.quadraticCurveTo(0, -0.026, 0.02, -0.03); sh.quadraticCurveTo(0.05, -0.034, 0.094, -0.05); sh.lineTo(0.139, -0.052); sh.lineTo(0.142, -0.016); sh.lineTo(0.1, -0.012); sh.lineTo(0.026, 0.03); sh.lineTo(0.021, 0.078); sh.lineTo(-0.021, 0.078); sh.closePath();
  for (const [x, y, r] of [[-0.066, -0.021, 0.0085], [0.066, -0.021, 0.0085], [-0.046, -0.012, 0.0062], [0.046, -0.012, 0.0062], [0, 0.056, 0.0065]]) { const h = new T.Path(); h.absarc(x, y, r, 0, 6.2832); sh.holes.push(h); }
  pl.put(new T.ExtrudeGeometry(sh, { depth: 0.004, bevelEnabled: true, bevelSize: 0.0012, bevelThickness: 0.0012, bevelSegments: 1, curveSegments: 10 }).translate(0, 0, -0.008), '#6f7275');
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
  const race = level === 'pro' || level === 'super', neon = '#c3e81c', acc = level === 'super' ? '#b9ef12' : race ? '#c8d0d6' : '#2a2c30', dark = '#17181a', base = race ? '#eceee9' : color, blue = '#2452cf';
  const P = new Kit(), D = new Kit(), F = new Kit(), I = new Kit(), S = new Kit();

  // Chassis: tubular frame, floor tray, axle, brakes, steering links, pedals.
  for (const s of [-1, 1]) {
    F.tube([[-0.68, 0.105, s * 0.3], [-0.3, 0.07, s * 0.31], [0.1, 0.065, s * 0.27], [0.42, 0.065, s * 0.25], [0.62, 0.075, s * 0.33]], 0.0155, acc);
    F.tube([[0.4, 0.07, s * 0.25], [0.7, 0.07, s * 0.2], [0.9, 0.085, s * 0.09]], 0.014, acc); F.bar([-0.32, 0.07, s * 0.31], [-0.24, 0.42, s * 0.23], 0.0125, acc);
    F.tube([[-0.22, 0.09, s * 0.31], [-0.2, 0.1, s * 0.5], [0.24, 0.1, s * 0.5], [0.28, 0.09, s * 0.28]], 0.011, '#8d9297'); F.bar([0.6, 0.07, s * 0.33], [0.6, 0.135, s * 0.36], 0.012, acc);
    I.bar([0.6, 0.131, s * 0.35], [0.6, 0.131, s * 0.5], 0.0105, '#c4c8cc'); I.bar([0.52, 0.12, s * 0.38], [0.33, 0.13, s * 0.03], 0.0055, '#3d6fd0'); I.add(rbox(0.1, 0.014, 0.02, 0.004), '#b9bec4', [0.555, 0.123, s * 0.375], [0, s * 0.3, 0]);
    I.bar([0.74, 0.055, s * 0.13], [0.7, 0.23, s * 0.15], 0.0065, s > 0 ? '#35b05a' : '#d63a2c'); I.bar([0.7, 0.23, s * 0.1], [0.7, 0.23, s * 0.19], 0.009, '#9a9ea3');
    // Sealed battery packs beside the seat, with high-voltage leads to the motor.
    D.add(rbox(0.36, 0.17, 0.115, 0.014), '#22262b', [-0.2, 0.165, s * 0.405]); for (let i = 0; i < 5; i++) D.add(rbox(0.012, 0.15, 0.004, 0.0015), '#33383e', [-0.33 + i * 0.065, 0.165, s * 0.466]);
    D.add(rbox(0.3, 0.014, 0.05, 0.004), level === 'super' ? neon : '#2fa866', [-0.2, 0.255, s * 0.405]); D.tube([[-0.36, 0.23, s * 0.38], [-0.46, 0.29, s * 0.3], [-0.52, 0.25, s * 0.1 + 0.1], [-0.55, 0.2, 0.16]], 0.0085, '#f07a12');
  }
  F.bar([0.9, 0.085, -0.09], [0.9, 0.085, 0.09], 0.014, acc); F.bar([0.32, 0.068, -0.26], [0.32, 0.068, 0.26], 0.0135, acc); F.bar([-0.6, 0.1, -0.3], [-0.6, 0.1, 0.3], 0.0145, acc);
  D.add(rbox(0.98, 0.006, 0.44, 0.003), '#d6dadb', [0.36, 0.045, 0]).add(rbox(0.05, 0.004, 0.07, 0.002), dark, [0.2, 0.05, 0]); for (const z of [-0.055, 0.055]) D.add(rbox(0.62, 0.012, 0.018, 0.004), '#2c2f33', [0.42, 0.053, z]);
  I.bar([-0.46, 0.141, -0.6], [-0.46, 0.141, 0.6], 0.0145, '#b9bec4'); I.add(new T.CylinderGeometry(0.082, 0.082, 0.007, 28), '#8d9196', [-0.46, 0.141, -0.2], RX); I.add(new T.CylinderGeometry(0.075, 0.075, 0.008, 26), '#c2a23a', [-0.46, 0.141, 0.24], RX);
  D.add(rbox(0.05, 0.08, 0.05, 0.008), '#1c5fc4', [-0.4, 0.2, -0.2]); I.bar([0.5, 0.075, 0], [0.31, 0.465, 0], 0.0095, '#6d7176');
  I.add(new T.CylinderGeometry(0.078, 0.078, 0.13, 26), '#4b4f55', [-0.61, 0.165, 0.13], RX); for (let i = 0; i < 7; i++) I.add(new T.CylinderGeometry(0.086, 0.086, 0.006, 26), '#787d84', [-0.61, 0.165, 0.078 + i * 0.0165], RX); D.add(rbox(0.13, 0.09, 0.16, 0.012), '#2b2f35', [-0.6, 0.27, -0.03]);

  // Bodywork.
  const nose = [-0.62, -0.5, -0.33, -0.14, 0, 0.14, 0.33, 0.5, 0.62].map((z) => { const a = Math.abs(z) / 0.62, x = 1.05 - 0.3 * a ** 2.2, y0 = 0.045 + 0.02 * a, h = 0.155 - 0.02 * a + (a > 0.75 ? 0.02 : 0), d = 0.21 - 0.07 * a; return [[x, y0 + h * 0.35, z], [x - 0.03, y0 + h * 0.78, z], [x - d * 0.55, y0 + h, z], [x - d, y0 + h * 0.92, z], [x - d * 0.92, y0 + h * 0.45, z], [x - d * 0.7, y0, z], [x - 0.03, y0, z]]; });
  P.put(loft(nose, race ? (u, v, q) => (Math.abs(q.z) > 0.47 ? neon : Math.abs(q.z) > 0.25 ? base : color) : color), color);
  const fair = [[0.86, 0.2, 0.1, 0.05], [0.79, 0.3, 0.115, 0.045], [0.69, 0.42, 0.125, 0.04], [0.6, 0.505, 0.12, 0.035], [0.55, 0.535, 0.095, 0.02]].map(([x, y, w, d]) => [[x + 0.012, y + 0.012, 0], [x, y, w * 0.75], [x - 0.035, y - 0.018, w], [x - 0.05 - d, y - 0.05, w * 0.8], [x - 0.05 - d, y - 0.055, 0], [x - 0.05 - d, y - 0.05, -w * 0.8], [x - 0.035, y - 0.018, -w], [x, y, -w * 0.75]]);
  P.put(loft(fair, race ? (u, v, q) => (Math.abs(q.z) > 0.085 ? neon : u > 0.72 ? blue : base) : color), color);
  const top = race ? 0.235 : 0.33, pod = [-0.27, -0.2, 0, 0.2, 0.36, 0.42].map((x, i) => { const e = i === 0 || i === 5, z0 = 0.475, z1 = z0 + 0.16 * (e ? 0.72 : 1), h = (top - 0.07) * (e ? 0.8 : 1) * (x > 0.25 ? 0.86 : 1); return [[x, 0.07, z0], [x, 0.065, z1 - 0.03], [x, 0.09, z1], [x, 0.07 + h * 0.62, z1], [x, 0.07 + h, z1 - 0.045], [x, 0.07 + h, z0 + 0.03], [x, 0.07 + h * 0.7, z0]]; });
  const pc = race ? (u, v, q) => (Math.abs(q.z) > 0.6 && q.y < 0.13 ? neon : u > 0.42 && u < 0.5 ? blue : u > 0.52 && u < 0.56 ? color : base) : color; P.put(loft(pod, pc), color).put(loft(mirror(pod), pc), color);
  D.put(loft([-0.66, -0.55, -0.3, 0, 0.3, 0.55, 0.66].map((z) => { const a = Math.abs(z) / 0.66; return oval([-0.76 + 0.09 * a ** 3, 0.165, z], [1, 0, 0], [0, 1, 0], 0.042, 0.062 - 0.015 * a, 8); }), dark), dark);
  if (!race) {
    // Rental karts wear a full bumper, a rear cowl and a tall seat back, as at the indoor venue.
    const path = []; for (let i = 0; i < 40; i++) { const t = i / 40 * 6.2832, c = Math.cos(t), s = Math.sin(t), e = 0.32; path.push(new V3(0.09 + Math.sign(c) * Math.abs(c) ** e * 1.02, 0.12, Math.sign(s) * Math.abs(s) ** e * 0.72)); } D.put(new T.TubeGeometry(new T.CatmullRomCurve3(path, true), 120, 0.042, 8, true), dark);
    P.put(loft([-0.5, -0.38, 0, 0.38, 0.5].map((z) => { const a = Math.abs(z) / 0.5, h = 0.46 - 0.05 * a * a; return [[-0.5, 0.14, z], [-0.52, h * 0.85, z], [-0.62, h, z], [-0.78, h * 0.93, z], [-0.86, h * 0.68, z], [-0.86, 0.17, z]]; }), color), color); for (const s of [-1, 1]) P.add(rbox(0.3, 0.012, 0.012, 0.004), '#f1f1ec', [-0.68, 0.3, s * 0.505]);
    S.put(loft([[-0.56, 0.3, 0.17], [-0.6, 0.55, 0.19], [-0.66, 0.85, 0.17], [-0.69, 0.98, 0.1]].map(([x, y, w]) => [[x, y, -w], [x + 0.03, y, -w * 0.5], [x + 0.03, y, w * 0.5], [x, y, w], [x - 0.04, y, w * 0.6], [x - 0.04, y, -w * 0.6]]), dark), dark);
  }
  if (level === 'super') { P.put(loft([[-0.98, 0.5], [-0.9, 0.485], [-0.76, 0.47]].map(([x, y]) => [[x, y, -0.5], [x, y + 0.012, 0], [x, y, 0.5], [x, y - 0.012, 0.3], [x, y - 0.012, -0.3]]), '#1b1c1f'), dark); for (const z of [-0.2, 0.2]) D.bar([-0.7, 0.2, z], [-0.86, 0.48, z], 0.01, dark); }
  // Bucket seat.
  S.put(loft([[0.02, 0.075, 0.15, 0.03], [-0.14, 0.065, 0.185, 0.09], [-0.3, 0.09, 0.2, 0.15], [-0.42, 0.21, 0.205, 0.14], [-0.49, 0.36, 0.2, 0.1], [-0.545, 0.5, 0.17, 0.05]].map(([x, y, w, d]) => [[x + d * 0.6, y + d * 0.75, -w], [x + d * 0.2, y + d * 0.2, -w * 0.88], [x, y, -w * 0.4], [x, y, w * 0.4], [x + d * 0.2, y + d * 0.2, w * 0.88], [x + d * 0.6, y + d * 0.75, w]]), '#141517', { closed: false }), dark);
  body.add(P.mesh(X.paint), D.mesh(X.plastic), F.mesh(X.frame), I.mesh(X.metal), S.mesh(X.paint));

  // Driver, scaled by age group; hips stay in the seat and hands on the wheel.
  const z = size, suit = new T.Color(color).multiplyScalar(0.72), hip = [-0.31, 0.16, 0], nk = [-0.4 - 0.09 * z, 0.18 + 0.47 * z, 0], sw = 0.185 * z, low = new Kit(), hi = new Kit(), wc = new V3(0.275, 0.505, 0);
  for (const s of [-1, 1]) {
    const knee = [0.07 + 0.09 * z, 0.215 + 0.1 * z, s * (0.15 + 0.03 * z)], foot = [0.47 + 0.14 * z, 0.13, s * 0.14];
    low.limb([hip[0] + 0.04, hip[1] + 0.015, s * 0.1], knee, 0.082 * z + 0.006, suit, 0.062 * z + 0.004).limb(knee, foot, 0.061 * z + 0.004, suit, 0.042 * z + 0.004);
    low.put(loft([[-0.075, 0.03, 0.036], [0, 0.042, 0.04], [0.08, 0.034, 0.042], [0.15, 0.02, 0.036], [0.175, 0.01, 0.02]].map(([l, h, w]) => oval([foot[0] + l * 0.37, foot[1] - 0.045 + l * 0.66, foot[2]], [0, 0, 1], [-0.78, 0.62, 0], w, h, 8)), '#18191b'), dark);
    low.add(new T.TorusGeometry(0.046 * z + 0.004, 0.009, 6, 16), '#efefec', [foot[0] - 0.035, foot[1] + 0.012, foot[2]], [0, Math.PI / 2 - 0.2, 0]);
  }
  hi.put(loft([[0, 0.15, 0.125], [0.22, 0.15, 0.11], [0.5, 0.165, 0.118], [0.78, 0.195, 0.115], [0.93, 0.15, 0.09], [1.03, 0.07, 0.065]].map(([u, w, d]) => oval([hip[0] + (nk[0] - hip[0]) * u - 0.01, hip[1] + (nk[1] - hip[1]) * u, 0], [0, 0, 1], [0.96, 0.2, 0], w * z, d * z, 10)), suit), suit);
  hi.add(new T.TorusGeometry(0.075 * z, 0.02, 8, 18), dark, [nk[0] + 0.005, nk[1] + 0.02, 0], [Math.PI / 2 + 0.2, 0, 0]);
  const hr = 0.137 * (0.6 + 0.4 * z), hd = [nk[0] + 0.045, nk[1] + hr * 0.98, 0], H = new Kit(), Vz = new Kit();
  H.put(new T.SphereGeometry(hr, 30, 22), helmet, new M4().compose(v3(hd), new Q().setFromEuler(new T.Euler(0, 0, -0.08)), new V3(1.12, 1.03, 0.93)));
  H.put(loft([-0.9, -0.55, 0, 0.55, 0.9].map((a) => { const c = Math.cos(a * 1.15), s = Math.sin(a * 1.15), R = hr * 1.13; return [[0, -0.36], [0.05, -0.5], [0.02, -0.72], [-0.12, -0.78], [-0.14, -0.4]].map(([o, y]) => [hd[0] + c * (R + o * hr) + hr * 0.02, hd[1] + y * hr, s * (R + o * hr) * 0.86]); }), helmet), helmet);
  H.put(new T.TorusGeometry(hr * 1.005, hr * 0.06, 6, 30, Math.PI), '#f3f3ef', new M4().compose(v3(hd), new Q(), new V3(1.12, 1.03, 1)));
  Vz.put(new T.SphereGeometry(hr * 1.012, 26, 10, Math.PI * 0.62, Math.PI * 0.76, 1.13, 0.66), '#10131a', new M4().compose(v3(hd), new Q(), new V3(1.135, 1.03, 0.95)));
  const headM = new T.Group(); headM.add(hi.mesh(X.cloth), H.mesh(X.paint), Vz.mesh(X.visor)); body.add(low.mesh(X.cloth), headM);

  // Steering assembly, tilted towards the driver's face.
  const til = 0.46, wg = new T.Group(), spin = new T.Group(); wg.position.copy(wc); wg.quaternion.setFromRotationMatrix(new M4().makeBasis(new V3(0, 0, 1), new V3(Math.sin(til), Math.cos(til), 0), new V3(-Math.cos(til), Math.sin(til), 0))); wg.add(spin); if (detail) spin.add(steering(color), glove(1), glove(-1)); else { const k = new Kit().add(new T.TorusGeometry(0.15, 0.016, 7, 20), '#26282b').add(rbox(0.14, 0.078, 0.026, 0.012), '#111214', [0, 0.098, 0]).add(new T.BoxGeometry(0.28, 0.03, 0.006), '#6f7275', [0, -0.025, -0.006]); for (const s of [-1, 1]) k.add(new T.SphereGeometry(0.045, 9, 7), '#1a1b1d', [s * 0.158, 0, 0.01], [0, 0, 0], [0.85, 1.15, 1]).add(new T.SphereGeometry(0.034, 8, 6), '#1a1b1d', [s * 0.185, -0.055, 0.045]); spin.add(k.mesh(X.grip)); } body.add(wg);
  let leds = null, scr = null;
  if (detail) {
    const cv = document.createElement('canvas'); cv.width = 256; cv.height = 150; const tx = new T.CanvasTexture(cv); tx.colorSpace = T.SRGBColorSpace; tx.anisotropy = 4;
    const sm = new T.Mesh(new T.PlaneGeometry(0.1, 0.0585), new T.MeshBasicMaterial({ map: tx, toneMapped: false })); sm.position.set(0, 0.0975, 0.0185); spin.add(sm); scr = { cv, tx };
    leds = Array.from({ length: 9 }, (_, i) => { const m = new T.Mesh(new T.PlaneGeometry(0.0085, 0.0062), new T.MeshBasicMaterial({ color: '#111', toneMapped: false })); m.position.set(-0.05 + i * 0.0105 + Math.floor(i / 3) * 0.008, 0.1378, 0.0192); spin.add(m); return m; });
  }
  // Arms follow the wheel: two bones each, elbows out.
  const L1 = 0.265 * z, L2 = 0.25 * z, one = (g, c) => new Kit().put(g, c).mesh(X.cloth), seg = (r0, r1) => one(new T.CylinderGeometry(r1, r0, 1, 16, 4).translate(0, 0.5, 0), suit), ball = (r) => one(new T.SphereGeometry(r, 14, 10), suit);
  const arms = [-1, 1].map((s) => { const a = { s, up: seg(0.062 * z + 0.004, 0.052 * z + 0.004), fo: seg(0.054 * z + 0.004, 0.037 * z + 0.004), el: ball(0.0545 * z + 0.004), sh: ball(0.066 * z + 0.004), cu: one(new T.TorusGeometry(0.0345, 0.0075, 8, 20).rotateX(Math.PI / 2), '#f1f1ee'), S: new V3(nk[0] + 0.045, nk[1] - 0.075 * z, s * sw) }; a.sh.position.copy(a.S); headM.add(a.up, a.sh); body.add(a.fo, a.el, a.cu); return a; });
  const W = new V3(), E = new V3(), d = new V3(), pole = new V3(), UP = new V3(0, 1, 0), span = (m, a, b) => { d.copy(b).sub(a); const l = d.length(); m.position.copy(a); m.scale.y = l; m.quaternion.setFromUnitVectors(UP, d.multiplyScalar(1 / l)); };
  const reach = () => {
    for (const a of arms) {
      W.set(a.s * 0.198, -0.088, 0.066).applyQuaternion(spin.quaternion).applyQuaternion(wg.quaternion).add(wg.position); d.copy(W).sub(a.S); const D0 = Math.min(d.length(), (L1 + L2) * 0.995), k = (L1 * L1 - L2 * L2 + D0 * D0) / (2 * D0), h = Math.sqrt(Math.max(0, L1 * L1 - k * k));
      d.normalize(); pole.set(-0.25, -0.75, a.s * 0.75); pole.addScaledVector(d, -pole.dot(d)).normalize(); E.copy(a.S).addScaledVector(d, k).addScaledVector(pole, h); span(a.up, a.S, E); span(a.fo, E, W); a.el.position.copy(E); a.cu.position.copy(W); a.cu.quaternion.copy(a.fo.quaternion);
    }
  }; reach();

  const wheels = [[0.6, 0.5, 0], [0.6, -0.5, 0], [-0.46, 0.56, 1], [-0.46, -0.56, 1]].map(([x, zz, r]) => { const p = new T.Group(), w = wheel(r), R = r ? 0.141 : 0.131; p.position.set(x, R, zz); p.add(w); body.add(p); return { p, w, R }; });
  const tex = plate(num), dm = new T.MeshStandardMaterial({ map: tex, transparent: true, roughness: 0.4, polygonOffset: true, polygonOffsetFactor: -2 }), dec = (w, h, pos, rot) => { const q = new T.Mesh(new T.PlaneGeometry(w, h), dm); q.position.set(...pos); q.rotation.set(...rot, 'YXZ'); body.add(q); }, py = race ? 0.155 : 0.2;
  dec(0.17, 0.15, [0.752, 0.386, 0], [-0.86, Math.PI / 2, 0]); dec(0.17, 0.13, [0.06, py, 0.638], [0, 0, 0]); dec(0.17, 0.13, [0.06, py, -0.638], [0, Math.PI, 0]); dec(0.19, 0.15, race ? [-0.806, 0.17, 0] : [-0.865, 0.32, 0], [0, -Math.PI / 2, 0]);
  const sd = new T.Mesh(new T.PlaneGeometry(2.3, 1.75).rotateX(-Math.PI / 2), new T.MeshBasicMaterial({ map: shadowTex(), transparent: true, depthWrite: false, opacity: 0.75 })); sd.position.set(0.05, 0.02, 0); sd.scale.setScalar(scale); sd.renderOrder = 1; root.add(sd);
  if (ghost) { const gm = new T.MeshStandardMaterial({ color, transparent: true, opacity: 0.42, roughness: 0.4, emissive: color, emissiveIntensity: 0.25 }); root.traverse((o) => { if (o.isMesh && o.material !== dm) { o.material = gm; o.castShadow = false; } }); sd.visible = false; }

  const eye = new V3(-0.215, 0.715 - (1 - z) * 0.1, 0).multiplyScalar(scale), LC = ['#27ff5a', '#27ff5a', '#27ff5a', '#f4f6ff', '#f4f6ff', '#f4f6ff', '#ff3a1e', '#ff3a1e', '#ff3a1e']; let ph = 0;
  return {
    root, body, eye, spin,
    firstPerson(on) { headM.visible = !on; },
    dash(o) { // o: {time, speed, kw, best, delta, lap, bat, frac}
      if (!scr) return; leds.forEach((m, i) => m.material.color.set(i < Math.round(o.frac * 9) ? LC[i] : '#0c0d0e'));
      const g = scr.cv.getContext('2d'), ink = '#16191a', f = (s, w = 600) => `${w} ${s}px "Saira Condensed", sans-serif`, t = (s, x, y, a, w) => { g.textAlign = a; g.fillText(s, x, y, w); }; g.fillStyle = '#c4ccc6'; g.fillRect(0, 0, 256, 150); g.fillStyle = g.strokeStyle = ink; g.textBaseline = 'middle'; g.lineWidth = 2;
      for (const r of [[1, 1, 254, 38], [1, 39, 254, 60], [1, 99, 84, 50], [85, 99, 86, 50], [171, 99, 84, 50]]) g.strokeRect(...r);
      g.font = f(28); t(o.delta, 8, 21, 'left', 90); t('L' + o.lap, 128, 21, 'center'); t(o.kw + ' kW', 248, 21, 'right', 80); g.font = f(58, 700); t(o.time, 128, 72, 'center', 244); g.font = f(24); t(o.best, 43, 125, 'center', 76); t(o.bat, 213, 125, 'center', 76);
      g.fillRect(86, 100, 84, 48); g.fillStyle = '#dfe6e0'; g.font = f(42, 700); t(o.speed, 128, 126, 'center'); scr.tx.needsUpdate = true;
    },
    // steerA is the road-wheel angle, positive to the right. The wheel turns the same way: clockwise for right.
    pose(x, y, h, steerA, v, dt, slip = 0, o = {}) {
      root.position.set(x, 0, y); root.rotation.y = -h; spin.rotation.z = -steerA * 2.05; if (detail || o.near) reach();
      for (let i = 0; i < 4; i++) { if (i < 2) wheels[i].p.rotation.y = -steerA; if (!(o.lock && i > 1)) wheels[i].w.rotation.z -= v * dt / wheels[i].R; }
      ph += dt * Math.abs(v); const b = o.rough || 0, f = Math.min(1, dt * 12), lim = (a, m) => Math.max(-m, Math.min(m, a)); body.position.y = b * 0.012 * Math.sin(ph * 5.7) + b * 0.006 * Math.sin(ph * 13.1);
      body.rotation.x += (lim((o.lat || 0) * 0.0022, 0.03) + b * 0.018 * Math.sin(ph * 6.9) - body.rotation.x) * f; body.rotation.z += (lim((o.acc || 0) * 0.0016, 0.018) + b * 0.012 * Math.sin(ph * 4.3) - body.rotation.z) * f;
    },
    dispose() { const keep = new Set(Object.values(wheelGeo).flat()); root.traverse((o) => { if (o.isMesh && !keep.has(o.geometry)) o.geometry.dispose(); }); dm.dispose(); tex.dispose(); scr?.tx.dispose(); root.removeFromParent(); },
  };
}
