// Electric kart dynamics: a planar two-axle model with slip angles, a friction
// ellipse per axle, a constant-torque / constant-power motor and regen braking.
import { project, wrap, surface, wallAt, GRIP } from './track.js';

export const G = 9.81;

// vmax in m/s, power in W, force in N at the rear axle, mu is tyre grip.
export const KARTS = [
  { id: 'cadet', name: 'Spark', level: 'Cadet', vmax: 7.2, power: 2200, force: 420, mu: 1.15, brake: 0.62, mass: 78, scale: 0.86, blurb: 'Gentle motor, sticks to the floor', ages: ['cadet', 'junior'] },
  { id: 'junior', name: 'Arc', level: 'Junior', vmax: 11.2, power: 4500, force: 640, mu: 1.22, brake: 0.66, mass: 96, scale: 0.93, blurb: 'Quick enough to need a brake pedal', ages: ['junior', 'teen'] },
  { id: 'club', name: 'Fifty-One', level: 'Club', vmax: 15.6, power: 9000, force: 1050, mu: 1.34, brake: 0.7, mass: 135, scale: 1, blurb: 'Sprint chassis, gold rims, chain drive', ages: ['teen', 'adult', 'master'] },
  { id: 'pro', name: 'Surge', level: 'Pro', vmax: 20.1, power: 15000, force: 1450, mu: 1.55, brake: 0.76, mass: 128, scale: 1, blurb: 'Panelled body, cooled packs, sharp nose', ages: ['teen', 'adult', 'master'] },
  { id: 'super', name: 'Tesla Coil', level: 'Super', vmax: 26.8, power: 26000, force: 2100, mu: 1.78, brake: 0.82, mass: 122, scale: 1.02, blurb: 'Bare chassis, big wing, sixty flat out', ages: ['adult', 'master'] },
];
export const AGES = [
  { id: 'cadet', name: 'Cadet', range: '5 to 7', mass: 23, size: 0.72, skill: 0.84, steady: 0.5 },
  { id: 'junior', name: 'Junior', range: '8 to 12', mass: 36, size: 0.82, skill: 0.89, steady: 0.65 },
  { id: 'teen', name: 'Teen', range: '13 to 17', mass: 58, size: 0.95, skill: 0.95, steady: 0.75 },
  { id: 'adult', name: 'Adult', range: '18 to 49', mass: 76, size: 1, skill: 0.965, steady: 0.88 },
  { id: 'master', name: 'Masters', range: '50 and up', mass: 80, size: 0.99, skill: 0.95, steady: 0.97 },
];
export const kartById = (id) => KARTS.find((k) => k.id === id) || KARTS[2];
export const ageById = (id) => AGES.find((a) => a.id === id) || AGES[3];

export function makeSpec(kartId, ageId, drift = false) {
  const k = kartById(kartId), a = ageById(ageId), m = k.mass + a.mass;
  return {
    kart: k.id, age: a.id, m, vmax: k.vmax, P: k.power, F: k.force, mu: k.mu, brake: k.brake, drift,
    la: 0.6, lb: 0.46, iz: m * (drift ? 0.34 : 0.21), muF: drift ? 1.06 : 1.12, muR: drift ? 0.74 : 1.24,
    drag: 0.42 / m, roll: 0.16, r: 0.62, reach: 0.62 * k.scale, maxSteer: drift ? 0.72 : 0.62,
  };
}

export const newKart = (x, y, h) => ({ x, y, h, vx: 0, vy: 0, r: 0, steer: 0, slip: 0, sat: 0, kw: 0, bat: 1, i: -1, s: 0, n: 0, hit: 0, hitF: 0, ax: 0, sf: 'asphalt', lock: 0 });
export const speed = (k) => Math.hypot(k.vx, k.vy);

// Kart slicks are stiff: full cornering force arrives at about seven degrees of slip.
export const STIFF = 15;
const tyre = (al, b) => Math.sin(1.45 * Math.atan(b * al));

export function stepKart(k, sp, inp, tr, dt) {
  const v = k.vx, av = Math.abs(v), L = sp.la + sp.lb;
  // Steering is one-to-one like a real kart: no slack, full lock in about a tenth of a second.
  // The limit follows speed and sits just past the front tyres' peak, so more wheel is always more turn.
  k.sf = surface(tr, Math.max(0, k.i), k.n, k.x, k.y); const mu = sp.mu * GRIP[k.sf], B = sp.drift ? 9.5 : STIFF;
  const lim = Math.min(sp.maxSteer, Math.atan(L * mu * G * 1.12 / Math.max(v * v, 4)) + (sp.drift ? 0.42 : 0.145) + Math.min(0.4, Math.abs(k.slip)) * 0.9);
  // Drift karts countersteer by themselves up to a point, so a slide can be held.
  const want = Math.max(-1, Math.min(1, inp.steer)) * lim * (sp.drift ? 0.8 : 1) + (sp.drift ? k.slip * 1.15 : 0), rate = (sp.drift ? 6.5 : 8.5) * dt;
  k.steer += Math.max(-rate, Math.min(rate, want - k.steer));

  const Wf = sp.m * G * sp.lb / L, Wr = sp.m * G * sp.la / L;
  const xf = sp.drift ? 0.2 : 0.09, Nf = Math.max(Wf * 0.4, Wf - k.ax * sp.m * xf), Nr = Math.max(Wr * 0.4, Wr + k.ax * sp.m * xf);
  const capF = mu * sp.muF * Nf, capR = mu * sp.muR * Nr;

  const thr = Math.max(0, Math.min(1, inp.thr)), brk = Math.max(0, Math.min(1, inp.brk));
  const gov = Math.max(0, Math.min(1, (sp.vmax - v) / 0.8));
  let drive = thr * (1 - brk) * Math.min(sp.F, sp.P / Math.max(av, 0.5)) * gov;
  let fF = 0, fR = drive;
  if (brk > 0.01) {
    if (v > 0.4) { const Q = brk * sp.brake * sp.mu * sp.m * G; fF -= Q * 0.52; fR -= Q * 0.48; } else if (thr < 0.05) { fR = -brk * sp.F * 0.45 * (v > -2.2 ? 1 : 0); }
  } else if (thr < 0.05 && v > 0.5) fR -= sp.m * 0.75; // lift-off regen
  k.kw = (fR > 0 ? fR * av : (fR + fF) * av * 0.55) / 1000;
  k.bat = Math.max(0, Math.min(1, k.bat - k.kw * dt / 5200));

  // Torque control: the motor only gets the grip that cornering leaves over.
  if (fR > 0 && !sp.drift) fR = Math.min(fR, capR * 0.9 * Math.sqrt(Math.max(0.04, 1 - Math.min(1, (k.lat || 0) ** 2))) * (1 - Math.min(0.7, Math.max(0, Math.abs(k.slip) - 0.1) * 4)));
  // Brakes ease off the rear axle while it is busy cornering, so a late dab does not spin the kart.
  if (fR < 0 && v > 1 && !sp.drift) fR = Math.max(fR, -capR * 0.9 * Math.sqrt(Math.max(0.03, 1 - Math.min(1, (k.lat || 0) ** 2 * 1.1))));
  const slide = inp.hand && av > 1.5;
  if (slide) fR -= Math.sign(v) * capR * 0.32;
  fF = Math.max(-capF * 0.97, Math.min(capF * 0.97, fF)); fR = Math.max(-capR * 0.97, Math.min(capR * 0.97, fR));
  k.lock = Math.abs(fR) / capR > 0.94 && (brk > 0.5 || (thr > 0.9 && av < 5)) ? 1 : 0;
  const ref = Math.max(av, 1.4), sgn = v < -0.3 ? -1 : 1;
  const aF = Math.atan2(k.vy + sp.la * k.r, ref) - k.steer * sgn, aR = Math.atan2(k.vy - sp.lb * k.r, ref);
  const yF = -capF * Math.sqrt(1 - (fF / capF) ** 2) * tyre(aF, B);
  const yR = -capR * Math.sqrt(1 - (fR / capR) ** 2) * tyre(aR, B) * (slide ? 0.5 : 1);
  k.lat = yR / capR; k.sat = Math.max(Math.abs(aF), Math.abs(aR)) * Math.min(1, av / 3);

  const c = Math.cos(k.steer), s = Math.sin(k.steer);
  const rr = v === 0 ? 0 : Math.sign(v) * Math.min(av / dt, sp.roll + sp.drag * v * v + (k.sf === 'grass' ? 1.6 + av * 0.12 : k.sf === 'kerb' ? 0.25 : 0));
  const ax = (fF * c - yF * s + fR) / sp.m - rr, ay = (yF * c + fF * s + yR) / sp.m;
  k.ax += (ax - k.ax) * Math.min(1, dt * 14);
  let nr = k.r + (sp.la * (yF * c + fF * s) - sp.lb * yR) / sp.iz * dt;
  const deep = sp.drift ? Math.max(0, Math.abs(k.slip) - 0.5) * 26 : 0;
  nr *= 1 - Math.min(0.5, dt * ((sp.drift ? 1.8 : 1) + deep));
  k.vx += (ax + k.vy * k.r) * dt; k.vy += (ay - v * k.r) * dt; k.r = nr;
  if (av < 0.25 && thr < 0.02 && brk < 0.02) { k.vx *= 0.96; k.vy *= 0.9; k.r *= 0.9; }
  if (brk > 0 && v > 0.4 && k.vx < 0) k.vx = 0;
  k.h += k.r * dt;
  const ch = Math.cos(k.h), sh = Math.sin(k.h);
  k.x += (k.vx * ch - k.vy * sh) * dt; k.y += (k.vx * sh + k.vy * ch) * dt;
  k.slip = av > 1.5 ? Math.atan2(k.vy, av) : 0;
  k.hitF = 0;
  walls(k, sp, tr);
  const p = project(tr, k.x, k.y, k.i); k.i = p.i; k.s = p.s; k.n = p.n;
  k.hit = Math.max(0, k.hit - dt);
}

// Apply a push at a point on the kart; returns closing speed. (nx,ny) points out of the wall.
function bump(k, sp, px, py, nx, ny, e, fr) {
  const ch = Math.cos(k.h), sh = Math.sin(k.h);
  let wx = k.vx * ch - k.vy * sh, wy = k.vx * sh + k.vy * ch; const rx = px - k.x, ry = py - k.y;
  const cx = wx - k.r * ry, cy = wy + k.r * rx, vn = cx * nx + cy * ny; if (vn >= 0) return 0;
  const tx = -ny, ty = nx, vt = cx * tx + cy * ty, cn = rx * ny - ry * nx, ct = rx * ty - ry * tx;
  const j = -(1 + e) * vn / (1 / sp.m + cn * cn / sp.iz);
  const jt = Math.max(-fr * j, Math.min(fr * j, -vt / (1 / sp.m + ct * ct / sp.iz)));
  wx += (j * nx + jt * tx) / sp.m; wy += (j * ny + jt * ty) / sp.m; k.r += (cn * j + ct * jt) / sp.iz;
  k.r = Math.max(-6, Math.min(6, k.r));
  k.vx = wx * ch + wy * sh; k.vy = -wx * sh + wy * ch;
  return -vn;
}

function walls(k, sp, tr) {
    for (const e of [sp.reach, -sp.reach]) {
    const px = k.x + Math.cos(k.h) * e, py = k.y + Math.sin(k.h) * e, p = project(tr, px, py, k.i);
    const o = Math.abs(p.n) - wallAt(tr, p.i, p.n) + sp.r;
    if (o > 0) {
      const sg = -Math.sign(p.n), nx = -p.ty * sg, ny = p.tx * sg;
      k.x += nx * o; k.y += ny * o;
      const f = bump(k, sp, px - nx * sp.r, py - ny * sp.r, nx, ny, 0.22, 0.28);
      if (f > 0.35) { k.hit = 0.35; k.hitF = Math.max(k.hitF, f); }
    }
    for (const q of tr.props) if (q[0] === 'tyre') {
      const dx = px - q[1], dy = py - q[2], d = Math.hypot(dx, dy) || 1e-6, ov = sp.r + 0.55 - d;
      if (ov > 0) { k.x += dx / d * ov; k.y += dy / d * ov; const f = bump(k, sp, px, py, dx / d, dy / d, 0.2, 0.3); if (f > 0.35) { k.hit = 0.35; k.hitF = Math.max(k.hitF, f); } }
    }
  }
}

// Kart to kart. `fixed` means b is driven elsewhere (an online racer), so only a moves.
export function collide(a, sa, b, sb, fixed = false) {
  if ((a.x - b.x) ** 2 + (a.y - b.y) ** 2 > 8) return 0;
  let hit = 0;
  for (const e of [sa.reach, -sa.reach]) for (const f of [sb.reach, -sb.reach]) {
    const ax = a.x + Math.cos(a.h) * e, ay = a.y + Math.sin(a.h) * e, bx = b.x + Math.cos(b.h) * f, by = b.y + Math.sin(b.h) * f;
    let dx = ax - bx, dy = ay - by; const d = Math.hypot(dx, dy) || 1e-6, ov = 1.24 - d; if (ov <= 0) continue;
    dx /= d; dy /= d; const w = fixed ? 1 : sb.m / (sa.m + sb.m);
    a.x += dx * ov * w; a.y += dy * ov * w; if (!fixed) { b.x -= dx * ov * (1 - w); b.y -= dy * ov * (1 - w); }
    const V = (k) => [k.vx * Math.cos(k.h) - k.vy * Math.sin(k.h), k.vx * Math.sin(k.h) + k.vy * Math.cos(k.h)];
    const va = V(a), vb = V(b), rel = (va[0] - vb[0]) * dx + (va[1] - vb[1]) * dy; if (rel >= 0) continue;
    const j = -1.25 * rel / (1 / sa.m + (fixed ? 0 : 1 / sb.m));
    const put = (k, vx, vy, m, s) => { vx += s * j * dx / m; vy += s * j * dy / m; const c = Math.cos(k.h), n = Math.sin(k.h); k.vx = vx * c + vy * n; k.vy = -vx * n + vy * c; };
    put(a, va[0], va[1], sa.m, 1); if (!fixed) put(b, vb[0], vb[1], sb.m, -1);
    hit = Math.max(hit, -rel);
  }
  return hit;
}

export const wrapDelta = (d, L) => (d > L / 2 ? d - L : d < -L / 2 ? d + L : d);
export { wrap };
