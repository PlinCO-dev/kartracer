// Kart and driver models, built from simple shapes and merged so ten of them stay cheap.
// Model space: x forward, y up, z to the driver's right.
import * as T from '../vendor/three.module.min.js';

const M4 = T.Matrix4, V3 = T.Vector3, Q = T.Quaternion;

class Kit {
  constructor() { this.p = []; this.n = []; this.c = []; }
  add(geo, color, pos = [0, 0, 0], rot = [0, 0, 0], sc = [1, 1, 1]) {
    let g = geo.index ? geo.toNonIndexed() : geo;
    g = g.clone().applyMatrix4(new M4().compose(new V3(...pos), new Q().setFromEuler(new T.Euler(...rot)), new V3(...sc)));
    this.p.push(...g.attributes.position.array); this.n.push(...g.attributes.normal.array);
    const c = new T.Color(color); for (let i = 0; i < g.attributes.position.count; i++) this.c.push(c.r, c.g, c.b);
    return this;
  }
  limb(a, b, r, color) {
    const A = new V3(...a), B = new V3(...b), d = B.clone().sub(A), l = d.length(), g = new T.CapsuleGeometry(r, Math.max(0.01, l - r), 3, 8);
    g.applyQuaternion(new Q().setFromUnitVectors(new V3(0, 1, 0), d.normalize())); const m = A.add(B).multiplyScalar(0.5);
    return this.add(g, color, [m.x, m.y, m.z]);
  }
  mesh(mat) {
    const g = new T.BufferGeometry();
    g.setAttribute('position', new T.Float32BufferAttribute(this.p, 3)); g.setAttribute('normal', new T.Float32BufferAttribute(this.n, 3)); g.setAttribute('color', new T.Float32BufferAttribute(this.c, 3));
    return new T.Mesh(g, mat);
  }
}
// A side-view outline given thickness across the kart, with rounded edges.
function slab(pts, w, b = 0.03) {
  const s = new T.Shape(); pts.forEach((p, i) => (i ? (p.length === 4 ? s.quadraticCurveTo(...p) : s.lineTo(...p)) : s.moveTo(...p)));
  const g = new T.ExtrudeGeometry(s, { depth: w - 2 * b, bevelEnabled: true, bevelSize: b, bevelThickness: b, bevelSegments: 2, curveSegments: 6 });
  return g.translate(0, 0, -(w - 2 * b) / 2);
}
function ring(L, W, r, t, h) {
  const rr = (s, l, w, q) => { s.moveTo(-l + q, -w); s.lineTo(l - q, -w); s.quadraticCurveTo(l, -w, l, -w + q); s.lineTo(l, w - q); s.quadraticCurveTo(l, w, l - q, w); s.lineTo(-l + q, w); s.quadraticCurveTo(-l, w, -l, w - q); s.lineTo(-l, -w + q); s.quadraticCurveTo(-l, -w, -l + q, -w); return s; };
  const s = rr(new T.Shape(), L / 2, W / 2, r); s.holes.push(rr(new T.Path(), L / 2 - t, W / 2 - t, r * 0.8));
  return new T.ExtrudeGeometry(s, { depth: h, bevelEnabled: false, curveSegments: 5 }).rotateX(Math.PI / 2);
}

function plate(num, fg = '#fff', bg = null) {
  const c = document.createElement('canvas'); c.width = 128; c.height = 96; const g = c.getContext('2d');
  if (bg) { g.fillStyle = bg; g.fillRect(0, 0, 128, 96); }
  g.font = 'italic 900 78px "Saira Condensed", Impact, sans-serif'; g.textAlign = 'center'; g.textBaseline = 'middle'; g.lineWidth = 9; g.strokeStyle = '#111'; g.strokeText(num, 64, 52); g.fillStyle = fg; g.fillText(num, 64, 52);
  const t = new T.CanvasTexture(c); t.colorSpace = T.SRGBColorSpace; return t;
}

const paint = new T.MeshStandardMaterial({ vertexColors: true, roughness: 0.38, metalness: 0.05 });
const soft = new T.MeshStandardMaterial({ vertexColors: true, roughness: 0.85 });
let wheelGeo = null;
const wheelMesh = () => {
  if (!wheelGeo) {
    const k = new Kit(), cyl = (r, w, s = 16) => new T.CylinderGeometry(r, r, w, s).rotateX(Math.PI / 2);
    k.add(new T.LatheGeometry([[0.07, -0.085], [0.125, -0.085], [0.142, -0.06], [0.142, 0.06], [0.125, 0.085], [0.07, 0.085]].map((p) => new T.Vector2(...p)), 18).rotateX(Math.PI / 2), '#16171a');
    k.add(cyl(0.072, 0.15), '#aab0b6').add(cyl(0.03, 0.18, 8), '#55595f');
    for (let i = 0; i < 5; i++) k.add(new T.BoxGeometry(0.03, 0.05, 0.16), '#2b2d31', [Math.cos(i * 1.257) * 0.052, Math.sin(i * 1.257) * 0.052, 0], [0, 0, i * 1.257]);
    wheelGeo = k.mesh(paint).geometry;
  }
  return new T.Mesh(wheelGeo, soft);
};

let blob = null;
function shadowTex() {
  if (blob) return blob; const c = document.createElement('canvas'); c.width = c.height = 64; const g = c.getContext('2d'), r = g.createRadialGradient(32, 32, 6, 32, 32, 32);
  r.addColorStop(0, 'rgba(0,0,0,.75)'); r.addColorStop(0.65, 'rgba(0,0,0,.45)'); r.addColorStop(1, 'rgba(0,0,0,0)'); g.fillStyle = r; g.fillRect(0, 0, 64, 64); return (blob = new T.CanvasTexture(c));
}

export function buildKart({ color = '#d21f2b', num = '51', size = 1, scale = 1, helmet = '#1f49b8', suit = '#1a2338', ghost = false, level = 'club' }) {
  const root = new T.Group(), body = new T.Group(); root.add(body); body.scale.setScalar(scale);
  const dark = '#15161a', k = new Kit(), trim = new T.Color(color).multiplyScalar(0.55).getStyle();
  k.add(ring(2.02, 1.4, 0.26, 0.085, 0.13), dark, [0, 0.21, 0]);
  k.add(new T.BoxGeometry(1.5, 0.03, 0.62), '#2a2c31', [0.05, 0.09, 0]);
  for (const z of [-0.47, 0.47]) {
    k.add(slab([[-0.93, 0.13], [-0.96, 0.36], [-0.9, 0.5, -0.72, 0.5], [-0.35, 0.46], [0.02, 0.4, 0.1, 0.16], [0.08, 0.12]], 0.3, 0.05), color, [0, 0, z]);
    k.add(new T.BoxGeometry(0.55, 0.022, 0.012), '#f2f2ee', [-0.42, 0.33, z + Math.sign(z) * 0.152]);
    k.add(new T.CylinderGeometry(0.014, 0.014, 0.3, 6), '#8b9097', [0.52, 0.15, z * 0.7], [Math.PI / 2, 0, 0]);
  }
  k.add(slab([[-0.96, 0.16], [-0.98, 0.42], [-0.9, 0.56, -0.74, 0.55], [-0.6, 0.48], [-0.6, 0.16]], 0.95, 0.05), color);
  // Nose, fairing and front corners.
  k.add(slab([[0.98, 0.13], [0.97, 0.2], [0.8, 0.27], [0.62, 0.27], [0.6, 0.13]], 1.08, 0.04), color);
  k.add(slab([[0.92, 0.2], [0.8, 0.33], [0.6, 0.55, 0.5, 0.58], [0.45, 0.56], [0.52, 0.42], [0.62, 0.22]], 0.3, 0.035), color);
  k.add(new T.BoxGeometry(0.04, 0.05, 0.9), trim, [0.99, 0.17, 0]);
  if (level === 'pro' || level === 'super') { k.add(slab([[1.06, 0.1], [0.86, 0.16], [0.84, 0.1]], 1.3, 0.015), dark); }
  if (level === 'super') { k.add(slab([[-1.1, 0.86], [-0.84, 0.82], [-0.84, 0.85], [-1.1, 0.92]], 1.16, 0.012), dark); for (const z of [-0.4, 0.4]) k.add(new T.BoxGeometry(0.03, 0.34, 0.03), dark, [-0.92, 0.68, z]); }
  // Battery box with a charge light: this is an electric kart.
  k.add(new T.BoxGeometry(0.3, 0.2, 0.6), '#23262c', [-0.78, 0.24, 0]).add(new T.BoxGeometry(0.02, 0.03, 0.4), '#37e07a', [-0.985, 0.3, 0]);
  const shell = k.mesh(paint); body.add(shell);

  const s2 = new Kit();
  s2.add(slab([[-0.5, 0.12], [-0.62, 0.55], [-0.75, 1.02], [-0.72, 1.1, -0.66, 1.06], [-0.5, 0.55], [-0.36, 0.2], [0.02, 0.16], [0.02, 0.12]], 0.4, 0.03), '#1b1c20');
  s2.limb([-0.86, 0.3, 0], [-0.74, 0.95, 0], 0.022, '#0d0d0f');
  s2.limb([0.62, 0.2, 0], [0.3, 0.55, 0], 0.017, '#3a3d43');
  const seat = s2.mesh(soft); body.add(seat);

  // Driver, scaled to the age group. Hips stay on the seat, hands stay on the wheel.
  const z = size, hip = [-0.3, 0.27, 0], sh = 0.46 * z, neck = [-0.36 - 0.1 * z, 0.27 + sh, 0], w = 0.19 * z, jeans = '#3d5f86';
  const wheelC = [0.24, 0.6, 0], low = new Kit(), hi = new Kit();
  for (const sg of [-1, 1]) {
    const knee = [0.12 + 0.1 * z, 0.36 + 0.07 * z, sg * 0.15], foot = [0.44 + 0.12 * z, 0.2, sg * 0.14];
    low.limb([hip[0] + 0.05, hip[1], sg * 0.09], knee, 0.072 * z + 0.008, jeans).limb(knee, foot, 0.055 * z + 0.006, jeans);
    low.add(new T.BoxGeometry(0.21, 0.08, 0.08), '#e6e6e2', [foot[0] + 0.05, 0.19, foot[2]], [0, 0, 0.7]);
    const elbow = [neck[0] + 0.3 * z, neck[1] - 0.2 * z, sg * (w + 0.09)], hand = [wheelC[0] - 0.03, wheelC[1] + 0.02, sg * 0.135];
    low.limb([neck[0] + 0.03, neck[1] - 0.05, sg * w], elbow, 0.048 * z + 0.006, suit).limb(elbow, hand, 0.042 * z + 0.006, suit).add(new T.SphereGeometry(0.05, 10, 8), '#1d8fd1', hand);
  }
  hi.add(new T.CapsuleGeometry(0.155 * z, sh * 0.62, 4, 12), suit, [(hip[0] + neck[0]) / 2, (hip[1] + neck[1]) / 2, 0], [0, 0, 0.2], [0.85, 1, 1.2]);
  const hd = [neck[0] + 0.05, neck[1] + 0.12 * (0.6 + 0.4 * z), 0], hr = 0.15 * (0.55 + 0.45 * z);
  hi.add(new T.CapsuleGeometry(0.055, 0.08, 3, 8), dark, [neck[0], neck[1], 0]);
  const hel = new Kit(); hel.add(new T.SphereGeometry(hr, 20, 16), helmet, hd, [0, 0, 0], [1.1, 1.04, 0.94]);
  hel.add(new T.SphereGeometry(hr * 1.02, 16, 8, Math.PI * 0.63, Math.PI * 0.74, 1.12, 0.62), '#0a0c10', hd, [0, 0, 0], [1.13, 1.04, 0.96]);
  hel.add(new T.BoxGeometry(hr * 0.7, hr * 0.42, hr * 1.15), helmet, [hd[0] + hr * 0.75, hd[1] - hr * 0.62, 0]);
  hel.add(new T.BoxGeometry(hr * 1.9, 0.012, hr * 0.34), '#f4f4f0', [hd[0], hd[1] + hr * 1.03, 0]);
  const lowM = low.mesh(soft), headM = new T.Group(); headM.add(hi.mesh(soft), hel.mesh(paint)); body.add(lowM, headM);

  const st = new Kit(); st.add(new T.TorusGeometry(0.145, 0.018, 8, 26), '#121316').add(new T.BoxGeometry(0.26, 0.035, 0.012), '#2c2f35').add(new T.CylinderGeometry(0.035, 0.035, 0.02, 12).rotateX(Math.PI / 2), color);
  const steer = new T.Group(), sw = st.mesh(soft); steer.position.set(...wheelC); steer.rotation.set(0, Math.PI / 2, 0); const tilt = new T.Group(); tilt.rotation.x = -0.75; tilt.add(sw); steer.add(tilt); body.add(steer);

  const wheels = [[0.56, 0.53], [0.56, -0.53], [-0.5, 0.56], [-0.5, -0.56]].map(([x, zz], i) => { const p = new T.Group(), w2 = wheelMesh(); p.position.set(x, 0.142, zz); if (i > 1) w2.scale.set(1.05, 1.05, 1.25); p.add(w2); body.add(p); return { p, w: w2 }; });

  const tex = plate(num), dm = new T.MeshBasicMaterial({ map: tex, transparent: true, polygonOffset: true, polygonOffsetFactor: -2 });
  const dec = (W, H, pos, rot) => { const d = new T.Mesh(new T.PlaneGeometry(W, H), dm); d.position.set(...pos); d.rotation.set(...rot, 'YXZ'); body.add(d); };
  dec(0.25, 0.19, [0.752, 0.462, 0], [-0.86, Math.PI / 2, 0]); dec(0.27, 0.2, [-0.72, 0.31, 0.626], [0, 0, 0]); dec(0.27, 0.2, [-0.72, 0.31, -0.626], [0, Math.PI, 0]);
  const sd = new T.Mesh(new T.PlaneGeometry(2.5, 1.9).rotateX(-Math.PI / 2), new T.MeshBasicMaterial({ map: shadowTex(), transparent: true, depthWrite: false })); sd.position.y = 0.012; sd.scale.setScalar(scale); sd.renderOrder = 1; root.add(sd);

  if (ghost) {
    const gm = new T.MeshBasicMaterial({ color, transparent: true, opacity: 0.5 });
    root.traverse((o) => { if (o.isMesh && o.material !== dm) o.material = gm; }); sd.visible = false;
  }
  const eye = new V3(hd[0] + 0.02, hd[1] + 0.09, 0).multiplyScalar(scale);
  return {
    root, body, eye,
    firstPerson(on) { headM.visible = !on; seat.visible = !on; },
    pose(x, y, h, steerA, v, dt, slip = 0) {
      root.position.set(x, 0, y); root.rotation.y = -h; sw.rotation.z = -steerA * 3.2;
      for (let i = 0; i < 4; i++) { if (i < 2) wheels[i].p.rotation.y = -steerA; wheels[i].w.rotation.z -= v * dt / 0.142; }
      body.rotation.x += (Math.max(-0.05, Math.min(0.05, slip * 0.1)) - body.rotation.x) * Math.min(1, dt * 8);
    },
    dispose() { root.traverse((o) => { if (o.isMesh && o.geometry !== wheelGeo) o.geometry.dispose(); }); dm.dispose(); tex.dispose(); root.removeFromParent(); },
  };
}
