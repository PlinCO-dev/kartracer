// A physically simulated kart driver.
//   Skeleton  hips > lumbar > thorax > neck > head, thorax > clavicle > upper arm > forearm > hand,
//             hips > thigh > shank > foot. Lengths are fixed fractions of standing height.
//   Hips      rigidly pinned to the seat, with a very stiff spring for bumps only.
//   Spine     damped springs carry the upper body and head under cornering, braking and power.
//   Hands     two-bone IK to nodes on the rim at nine and three o'clock.
//   Feet      heels pinned in front of the pedals; ankle angle follows throttle and brake.
//   Gaze      neck and head turn towards the next apex.
// Body space: x forward, y up, z to the driver's right. In the bind pose the driver stands,
// arms at the sides, and every bone has the same axes as the kart.
import * as T from '../vendor/three.module.min.js';

const V = T.Vector3, Q = T.Quaternion, D2R = Math.PI / 180, G = 9.81;
const clamp = (v, a, b) => Math.max(a, Math.min(b, v)), smooth = (a, b, x) => { const t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); };

// Segment lengths as a share of height (Drillis and Contini).
const SEG = { upper: 0.186, fore: 0.146, thigh: 0.245, shank: 0.246, trunk: 0.288, neck: 0.05, shoulder: 0.106, hip: 0.052 };
// Joint limits in degrees. Hinges: 0 is straight, and they never open past it.
export const LIMITS = { elbow: [6, 148], knee: [6, 140], ankle: [-48, 26], wrist: 62, clavicle: 30, shoulder: 118, hip: 100, spineRoll: 15, spinePitch: [-15, 5], neckRoll: 24, neckPitch: [-28, 30], neckYaw: 58 };
const REST = { hips: 20 * D2R, lumbar: 24 * D2R, thorax: 13 * D2R, head: 3 * D2R, foot: 61 * D2R, press: 21 * D2R };

// Where seat, wheel and pedals must be for a driver of this height to sit properly.
export function fitCockpit(H) {
  const z = H / 1.76, L = { upper: SEG.upper * H, fore: SEG.fore * H, thigh: SEG.thigh * H, shank: SEG.shank * H, trunk: SEG.trunk * H, neck: SEG.neck * H, sh: SEG.shoulder * H, hp: SEG.hip * H }, hip = new V(-0.285, 0.075 + 0.088 * z, 0), l1 = L.trunk * 0.42, l2 = L.trunk * 0.58;
  const sh = new V(hip.x - Math.sin(REST.lumbar) * l1 - Math.sin(REST.thorax) * l2 + 0.03 * z, hip.y + Math.cos(REST.lumbar) * l1 + Math.cos(REST.thorax) * l2, 0);
  const wy = sh.y - 0.115 * z, off = [-0.098, -0.05], reach = (L.upper + L.fore) * 0.8, dy = wy + off[1] - sh.y, dz = 0.198 - L.sh, wheel = new V(sh.x + Math.sqrt(reach ** 2 - dy * dy - dz * dz) - off[0], wy, 0);
  const f = { back: 0.045 * z, down: 0.068 * z, ball: 0.17 * z }, heelY = 0.056, c = Math.cos(REST.foot), s = Math.sin(REST.foot), ax = f.back * c - f.down * s, ay = f.back * s + f.down * c, leg = (L.thigh + L.shank) * 0.895, pz = 0.105 + 0.045 * z, heel = new V(hip.x + Math.sqrt(leg ** 2 - (heelY + ay - hip.y) ** 2 - (pz - L.hp) ** 2) - ax, heelY, pz);
  return { H, z, L, l1, l2, hip, sh, wheel, foot: f, heel, eye: new V(wheel.x - 0.49, wheel.y + 0.212, 0) };
}

// Two-bone IK with a hinge in the middle. The hinge range sets how near or far the target may
// be, so the joint cannot lock out or fold through itself. Returns the hinge angle.
const _d = new V(), _p = new V(), _q = new Q();
export function solveLimb(root, target, l1, l2, pole, range, mid, end) {
  _d.copy(target).sub(root); const far = (deg) => Math.sqrt(l1 * l1 + l2 * l2 + 2 * l1 * l2 * Math.cos(deg * D2R)), raw = _d.length() || 1e-6, d = clamp(raw, far(range[1]), far(range[0])); _d.multiplyScalar(1 / raw);
  const a = (l1 * l1 - l2 * l2 + d * d) / (2 * d), h = Math.sqrt(Math.max(0, l1 * l1 - a * a)); _p.copy(pole).addScaledVector(_d, -pole.dot(_d)).normalize();
  mid.copy(root).addScaledVector(_d, a).addScaledVector(_p, h); end.copy(root).addScaledVector(_d, d); return Math.acos(clamp((d * d - l1 * l1 - l2 * l2) / (2 * l1 * l2), -1, 1)) / D2R;
}
// Keep a ball joint inside its cone.
const _ax = new V();
export function limitCone(dir, axis, deg) { const a = dir.angleTo(axis), m = deg * D2R; if (a <= m) return false; _ax.crossVectors(axis, dir).normalize(); dir.copy(axis).applyAxisAngle(_ax, m); return true; }

const _x = new V(), _y = new V(), _z = new V(), _m = new T.Matrix4();
// Orientation of a limb pair whose shared hinge is the local z axis. bend +1 folds forward (elbow), -1 back (knee).
function limbQuats(root, mid, end, bend, q1, q2) {
  const a = _y.copy(root).sub(mid).normalize(), f = _p.copy(end).sub(mid).normalize(); _x.copy(f).addScaledVector(a, -f.dot(a)); if (_x.lengthSq() < 1e-8) _x.set(1, 0, 0); _x.normalize().multiplyScalar(bend); _z.crossVectors(_x, a).normalize(); q1.setFromRotationMatrix(_m.makeBasis(_x, a, _z));
  const y2 = _y.copy(mid).sub(end).normalize(); _x.crossVectors(y2, _z).normalize(); q2.setFromRotationMatrix(_m.makeBasis(_x, y2, _z));
}

// Spring with damping, stepped finely enough to stay stable at low frame rates.
class Spring { constructor(w, z, lo, hi) { Object.assign(this, { w, z, lo, hi, x: 0, v: 0 }); } step(t, dt) { const n = Math.ceil(dt * 120), h = dt / n; for (let i = 0; i < n; i++) { this.v += (this.w * this.w * (t - this.x) - 2 * this.z * this.w * this.v) * h; this.x += this.v * h; if (this.x < this.lo) { this.x = this.lo; this.v = Math.max(0, this.v); } if (this.x > this.hi) { this.x = this.hi; this.v = Math.min(0, this.v); } } return this.x; } }

export class DriverRig {
  // o: {fit, geo:{loft, oval}, cloth, suit, trim, wheel:{group, spin, nodes:[left,right]}}
  constructor(o) {
    const { fit } = o, L = fit.L; this.fit = fit; this.wheel = o.wheel; const B = (this.b = {}), bone = (n, p, x, y, z) => { const b = new T.Bone(); b.name = n; b.position.set(x, y, z); if (p) B[p].add(b); B[n] = b; b.abs = new Q(); b.at = new V(); return b; };
    bone('Hips', null, fit.hip.x, fit.hip.y, 0); bone('Lumbar', 'Hips', 0, 0, 0); bone('Thorax', 'Lumbar', 0, fit.l1, 0); bone('Neck', 'Thorax', 0.012, fit.l2 + 0.03 * fit.z, 0); bone('Head', 'Neck', 0.018, L.neck, 0);
    for (const [s, n] of [[-1, 'L'], [1, 'R']]) { bone('Clavicle' + n, 'Thorax', 0.03 * fit.z, fit.l2, s * 0.02 * fit.z); bone('UpperArm' + n, 'Clavicle' + n, 0, 0, s * (L.sh - 0.02 * fit.z)); bone('ForeArm' + n, 'UpperArm' + n, 0, -L.upper, 0); bone('Hand' + n, 'ForeArm' + n, 0, -L.fore, 0); bone('Thigh' + n, 'Hips', 0, 0, s * L.hp); bone('Shank' + n, 'Thigh' + n, 0, -L.thigh, 0); bone('Foot' + n, 'Shank' + n, 0, -L.shank, 0); }
    this.root = B.Hips; this.bones = Object.values(B); this.group = new T.Group(); this.group.add(this.root); if (o.geo) this.skin(o);
    const l = LIMITS; this.s = { roll: new Spring(13, 0.5, -l.spineRoll * D2R, l.spineRoll * D2R), pitch: new Spring(12, 0.55, l.spinePitch[0] * D2R, l.spinePitch[1] * D2R), hroll: new Spring(9.5, 0.42, -l.neckRoll * D2R, l.neckRoll * D2R), hpitch: new Spring(9, 0.45, l.neckPitch[0] * D2R, l.neckPitch[1] * D2R), yaw: new Spring(8.5, 0.85, -l.neckYaw * D2R, l.neckYaw * D2R), seat: new Spring(75, 0.35, -0.006, 0.006), thr: new Spring(26, 0.9, 0, 1), brk: new Spring(26, 0.9, 0, 1) };
    this.info = {}; this.grip = [new Q(), new Q()]; this.ball = [new V(), new V()]; this.update(0.001, {});
  }

  // One continuous suit in two pieces (the upper one hides in first person), skinned to the bones.
  skin({ fit, geo, cloth, suit, trim }) {
    const { z, L, l1, l2 } = fit, ix = Object.fromEntries(this.bones.map((b, i) => [b.name, i])), oy = this.root.position, low = [], up = [], S = new T.Color(suit), W = new T.Color(trim), dk = new T.Color('#17181a'), X0 = [1, 0, 0], Z0 = [0, 0, 1];
    const wgt = (g, chain) => { const p = g.attributes.position, si = [], sw = [], id = g.index.array, A = new V(), B2 = new V(), C2 = new V(); let vol = 0; for (let i = 0; i < id.length; i += 3) vol += A.fromBufferAttribute(p, id[i]).dot(B2.fromBufferAttribute(p, id[i + 1]).cross(C2.fromBufferAttribute(p, id[i + 2]))); if (vol < 0) { for (let i = 0; i < id.length; i += 3) { const q = id[i]; id[i] = id[i + 1]; id[i + 1] = q; } g.computeVertexNormals(); } for (let i = 0; i < p.count; i++) { const y = p.getY(i); let k = 0; while (k < chain.length - 1 && y < chain[k][1] - chain[k][2]) k++; const [n, j, w] = chain[k], nx = chain[k + 1], t = nx ? smooth(j + w, j - w, y) : 0; si.push(ix[n], nx ? ix[nx[0]] : 0, 0, 0); sw.push(1 - t, t, 0, 0); } g.setAttribute('skinIndex', new T.Uint16BufferAttribute(si, 4)); g.setAttribute('skinWeight', new T.Float32BufferAttribute(sw, 4)); return g; };
    const ring = (x, y, zz, rx, rz, n = 10) => geo.oval([x, y, zz], Z0, X0, rz, rx, n);
    // Torso. Rows: height, half depth, half width, forward offset.
    const Y = L.trunk, torso = [[1.36, 0.052, 0.055, 0.028], [1.24, 0.054, 0.058, 0.022], [1.13, 0.057, 0.063, 0.012], [1.075, 0.07, 0.092, 0.006], [1.01, 0.09, 0.15, 0], [0.9, 0.112, 0.18, 0.004], [0.72, 0.122, 0.174, 0.012], [0.5, 0.114, 0.156, 0.012], [0.28, 0.108, 0.148, 0.01], [0.1, 0.12, 0.163, 0.002], [-0.06, 0.122, 0.168, -0.004], [-0.17, 0.09, 0.13, -0.006]].map(([y, d, w, x]) => ring(x * z, y * Y, 0, d * z, w * z, 12));
    up.push(wgt(geo.loft(torso, (u, v, q) => (q.y > 1.1 * Y ? dk : Math.abs(q.y - 0.17 * Y) < 0.018 ? dk : Math.abs(q.z) > 0.125 * z && q.y > 0.2 * Y && q.y < 0.8 * Y ? W : S)), [['Head', 1.27 * Y, 0.03 * z], ['Neck', 1.09 * Y, 0.03 * z], ['Thorax', l1, 0.07 * z], ['Lumbar', 0.08 * Y, 0.06 * z], ['Hips', -9, 0.01]]));
    for (const [s, n] of [[-1, 'L'], [1, 'R']]) {
      const ax = 0.03 * z, az = s * L.sh, y0 = Y, ye = Y - L.upper, yw = ye - L.fore, side = (u, v, q) => ((q.z - az) * s > 0.028 * z ? W : S), ac = [['Clavicle' + n, y0 + 0.012 * z, 0.05 * z], ['UpperArm' + n, ye, 0.042 * z], ['ForeArm' + n, -9, 0.01]];
      // Deltoid, biceps, elbow, forearm swell, wrist.
      up.push(wgt(geo.loft([[y0 + 0.062 * z, 0.026, 0.024, -0.05], [y0 + 0.05 * z, 0.05, 0.052, -0.022], [y0 + 0.012 * z, 0.064, 0.063, 0], [y0 - 0.06 * z, 0.0625, 0.058, 0.004], [y0 - 0.15 * z, 0.056, 0.052, 0.002], [ye + 0.13 * z, 0.0515, 0.049, 0]].map(([y, d, w, o]) => ring(ax, y, az + s * o * z, d * z, w * z)), side), ac));
      low.push(wgt(geo.loft([[ye + 0.15 * z, 0.0525, 0.0495], [ye + 0.075 * z, 0.049, 0.046], [ye + 0.03 * z, 0.0475, 0.0445], [ye, 0.0475, 0.044], [ye - 0.03 * z, 0.0485, 0.045], [ye - 0.075 * z, 0.0495, 0.0465], [ye - 0.14 * z, 0.043, 0.041], [yw + 0.03 * z, 0.036, 0.035], [yw + 0.004, 0.035, 0.034]].map(([y, d, w]) => ring(ax, y, az, d * z, w * z)), (u, v, q) => (q.y < yw + 0.016 * z ? W : (q.z - az) * s > 0.024 * z ? W : S)), ac));
      const hz = s * L.hp, yk = -L.thigh, ya = yk - L.shank; low.push(wgt(geo.loft([[0.075, 0.085, 0.07, 0.006], [0.03, 0.098, 0.086, 0.012], [-0.05, 0.096, 0.088, 0.014], [-0.16, 0.086, 0.08, 0.012]].map(([y, d, w, o]) => ring(0, y * z, hz + s * o * z, d * z, w * z)).concat([[yk + 0.13 * z, 0.073, 0.069], [yk + 0.045 * z, 0.0645, 0.06], [yk, 0.063, 0.058], [yk - 0.045 * z, 0.061, 0.056], [yk - 0.12 * z, 0.0605, 0.055], [yk - 0.22 * z, 0.052, 0.048], [ya + 0.07 * z, 0.044, 0.042], [ya + 0.015 * z, 0.045, 0.043]].map(([y, d, w]) => ring(-0.004 * z, y, hz, d * z, w * z))), (u, v, q) => ((q.z - hz) * s > 0.045 * z && q.y < 0 ? W : S)), [['Hips', 0.012 * z, 0.065 * z], ['Thigh' + n, yk, 0.05 * z], ['Shank' + n, ya, 0.018 * z], ['Foot' + n, -9, 0.01]]));
    }
    // Seat of the suit, so the hips read as one piece under first person.
    low.push(wgt(geo.loft([[0.11, 0.115, 0.158], [0.02, 0.122, 0.168], [-0.05, 0.11, 0.15], [-0.085, 0.07, 0.1]].map(([y, d, w]) => ring(-0.004, y * z, 0, d * z, w * z, 12)), suit), [['Hips', -9, 0.01]]));
    const merge = (list) => { const g = new T.BufferGeometry(); for (const [k, n, A] of [['position', 3, Float32Array], ['normal', 3, Float32Array], ['color', 3, Float32Array], ['uv', 2, Float32Array], ['skinWeight', 4, Float32Array], ['skinIndex', 4, Uint16Array]]) { const tot = list.reduce((a, q) => a + q.attributes[k].array.length, 0), arr = new A(tot); let o = 0; for (const q of list) { arr.set(q.attributes[k].array, o); o += q.attributes[k].array.length; } g.setAttribute(k, new T.BufferAttribute(arr, n)); } const id = []; let v = 0; for (const q of list) { for (const i of q.index.array) id.push(i + v); v += q.attributes.position.count; } g.setIndex(id); return g; };
    // Bind with the skeleton standing at the origin, then hand it back to the seat.
    const keep = oy.clone(); this.root.position.set(0, 0, 0); this.group.updateMatrixWorld(true); const sk = new T.Skeleton(this.bones); this.root.position.copy(keep);
    const make = (l) => { const m = new T.SkinnedMesh(merge(l), cloth); m.bind(sk, new T.Matrix4()); m.castShadow = m.receiveShadow = true; m.frustumCulled = false; this.group.add(m); return m; }; this.upper = make(up); this.lower = make(low);
  }

  // Distance from a point to the chest wall, taken as an ellipse square to the thorax.
  ribGap(p) { const t = this.b.Thorax, q = _y.copy(p).sub(t.at).applyQuaternion(_q.copy(t.abs).invert()), a = 0.122 * this.fit.z, c = 0.177 * this.fit.z, r = Math.hypot((q.x - 0.008) / a, q.z / c); return (r - 1) * Math.hypot(q.x, q.z) / (r || 1); }
  place(n, parent, off) { const b = this.b[n], p = this.b[parent]; b.at.copy(off).applyQuaternion(p.abs).add(p.at); return b.at; }

  // i: {wheel angle, throttle, brake, lat and acc in m/s2, look angle to the apex, bump}
  update(dt, i) {
    const { b, s, fit, info } = this, L = fit.L, lat = clamp((i.lat || 0) / G, -2.4, 2.4), acc = clamp((i.acc || 0) / G, -1.8, 1.5), U = new V();
    // Hips stay in the seat. Everything above follows on springs and lags behind the kart.
    const roll = s.roll.step(-lat * 0.105, dt), pitch = s.pitch.step(acc > 0 ? acc * 0.06 : acc * 0.13, dt), hr = s.hroll.step(-lat * 0.14 + (i.look || 0) * 0.1, dt), hp = s.hpitch.step(acc * 0.17, dt), yaw = s.yaw.step(clamp((i.look || 0) * 0.72 + (i.wheel || 0) * 0.2, -0.95, 0.95), dt), bump = s.seat.step((i.bump || 0) * 0.004, dt), thr = s.thr.step(clamp(i.throttle || 0, 0, 1), dt), brk = s.brk.step(clamp(i.brake || 0, 0, 1), dt);
    const E = (x, y, z) => new Q().setFromEuler(new T.Euler(x, y, z, 'YXZ')), H = b.Hips; H.at.copy(fit.hip); H.at.y += bump; H.abs.copy(E(0, 0, REST.hips)); b.Lumbar.at.copy(H.at); b.Lumbar.abs.copy(E(roll * 0.45, 0, REST.lumbar + pitch * 0.45)); this.place('Thorax', 'Lumbar', U.set(0, fit.l1, 0)); b.Thorax.abs.copy(E(roll, -yaw * 0.1, REST.thorax + pitch)); this.place('Neck', 'Thorax', b.Neck.position);
    b.Neck.abs.copy(E(roll * 0.6 + hr * 0.45, -yaw * 0.45, REST.head + pitch * 0.5 + hp * 0.45)); this.place('Head', 'Neck', b.Head.position); b.Head.abs.copy(E(roll * 0.35 + hr, -yaw, REST.head + pitch * 0.3 + hp));
    const mid = new V(), end = new V(), tgt = new V(), pole = new V(), dir = new V(), ref = new V(), wq = new Q().copy(this.wheel.group.quaternion).multiply(this.wheel.spin.quaternion);
    [['L', -1], ['R', 1]].forEach(([n, sd], k) => {
      // Arm. The palm is fixed to the rim node; the wrist sits a hand's length behind it.
      const up = b['UpperArm' + n], fo = b['ForeArm' + n], ha = b['Hand' + n], node = this.wheel.nodes[k], hold = ref.copy(node.position).applyQuaternion(wq).add(this.wheel.group.position).clone(), palm = new V(sd * 0.048, -0.088, 0.066), g = this.grip[k].identity(); const cl = b['Clavicle' + n]; this.place('Clavicle' + n, 'Thorax', cl.position); let flex = 0;
      for (let pass = 0; pass < 2; pass++) {
        tgt.copy(palm).applyQuaternion(g).applyQuaternion(wq).add(hold);
        // The shoulder blade slides forward when the rim is far away, as it does in life.
        for (let a = 0; a <= LIMITS.clavicle; a += 3) { cl.abs.setFromAxisAngle(ref.set(0, 1, 0), sd * a * D2R).premultiply(b.Thorax.abs); this.place('UpperArm' + n, 'Clavicle' + n, up.position); info['clavicle' + n] = a; if (up.at.distanceTo(tgt) <= (L.upper + L.fore) * 0.955) break; }
        // Elbows hang down and out. If one would touch the ribs, swing it further out.
        for (let q = 0; q < 6; q++) { pole.set(-0.18, -0.86 + q * 0.2, sd * (0.62 + q * 0.22)); flex = solveLimb(up.at, tgt, L.upper, L.fore, pole, LIMITS.elbow, mid, end); if ((info['ribGap' + n] = this.ribGap(mid)) > 0.05 * fit.z) break; }
        dir.copy(mid).sub(up.at).normalize(); ref.set(0.55, -0.78, sd * 0.3).normalize().applyQuaternion(b.Thorax.abs); if (limitCone(dir, ref, LIMITS.shoulder)) mid.copy(up.at).addScaledVector(dir, L.upper);
        // Wrist: past its limit the hand rolls round the rim instead of breaking the joint.
        const back = dir.copy(mid).sub(tgt).normalize().clone(), hand = palm.clone().applyQuaternion(wq).normalize(), a = hand.angleTo(back) / D2R; info['wrist' + n] = Math.min(a, LIMITS.wrist); if (a <= LIMITS.wrist || pass) break; const ax = new V().crossVectors(hand, back).normalize(), inv = wq.clone().invert(); g.setFromAxisAngle(ax.applyQuaternion(inv), (a - LIMITS.wrist) * D2R);
      }
      limbQuats(up.at, mid, end, 1, up.abs, fo.abs); fo.at.copy(mid); ha.at.copy(end); ha.abs.copy(fo.abs); info['elbow' + n] = flex; info['handGap' + n] = end.distanceTo(tgt); info['elbowDrop' + n] = up.at.y - mid.y;
      // Leg. The heel is the pivot; pressing rolls the ball of the foot onto the pedal.
      const th = b['Thigh' + n], sh = b['Shank' + n], ft = b['Foot' + n], f = fit.foot, press = sd > 0 ? thr : brk, phi = REST.foot - REST.press * press, c = Math.cos(phi), v = Math.sin(phi), heel = fit.heel, hz = heel.z * sd; this.place('Thigh' + n, 'Hips', th.position);
      tgt.set(heel.x + f.back * c - f.down * v, heel.y + f.back * v + f.down * c, hz); this.ball[k].set(heel.x + f.ball * c, heel.y + f.ball * v, hz); pole.set(0.25, 1, sd * 0.34); info['knee' + n] = solveLimb(th.at, tgt, L.thigh, L.shank, pole, LIMITS.knee, mid, end);
      dir.copy(mid).sub(th.at).normalize(); ref.set(0.8, 0.5, sd * 0.33).normalize(); if (limitCone(dir, ref, LIMITS.hip)) mid.copy(th.at).addScaledVector(dir, L.thigh); limbQuats(th.at, mid, end, -1, th.abs, sh.abs); sh.at.copy(mid); ft.at.copy(end); ft.abs.setFromAxisAngle(ref.set(0, 0, 1), phi);
      const sa = Math.atan2(end.y - mid.y, Math.hypot(end.x - mid.x, end.z - mid.z)); info['ankle' + n] = (phi - (sa + Math.PI / 2)) / D2R; info['heelGap' + n] = end.distanceTo(tgt);
    });
    // Write local rotations down the hierarchy. Bone offsets never change, so nothing stretches.
    for (const q of this.bones) { if (q === H) { q.position.copy(H.at); q.quaternion.copy(q.abs); } else q.quaternion.copy(q.parent.abs).invert().multiply(q.abs); }
    this.view = { yaw, roll: roll * 0.5 + hr * 0.4, pitch: pitch * 0.4 + hp * 0.4, x: b.Neck.at.x - (this.nx ??= b.Neck.at.x), z: b.Neck.at.z }; info.throttle = thr; info.brake = brk; info.hips = H.at.distanceTo(fit.hip); info.head = { yaw: yaw / D2R, roll: hr / D2R, pitch: hp / D2R }; info.spine = { roll: roll / D2R, pitch: pitch / D2R };
  }
}
