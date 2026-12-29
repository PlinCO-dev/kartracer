// Computer drivers. They chase the same perfect line as the coach, scaled by skill,
// and move off it to pass or to avoid contact.
import { lineAt } from './line.js';
import { at, wrap, GRIP } from './track.js';
import { wrapDelta } from './physics.js';

export function makeDriver(skill = 0.95, steady = 0.8, seed = 1) {
  let r = (seed * 7919 + 13) >>> 0;
  const rnd = () => ((r = (Math.imul(r, 1664525) + 1013904223) >>> 0) / 4294967296);
  return { skill, steady, off: 0, want: 0, mood: 0, moodT: 0, stuck: 0, back: 0, rnd, out: { steer: 0, thr: 0, brk: 0, hand: false } };
}

export function drive(d, k, sp, tr, ln, others, dt) {
  const out = d.out, v = Math.max(0, k.vx);
  d.moodT -= dt;
  if (d.moodT <= 0) { d.moodT = 1.2 + d.rnd() * 3; d.mood = (d.rnd() - 0.62) * (1 - d.steady) * 0.16; d.want = (d.rnd() - 0.5) * (1 - d.steady) * 1.6; }
  let want = d.want, slow = 1;
  for (const q of others) {
    if (q === k) continue;
    const gap = wrapDelta(q.s - k.s, tr.L), side = q.n - k.n;
    if (gap > 0 && gap < 3 + v * 0.45 && Math.abs(side) < 1.6) {
      const go = side > 0 ? -1 : 1, room = go > 0 ? tr.hw - q.n : tr.hw + q.n;
      want = (q.n + (room > 2.4 ? go : -go) * 1.6) - lineAt(ln, k.s + 3).o;
      if (gap < 2.4 && Math.abs(side) < 1.1 && v > q.vx) slow = 0.9;
    } else if (Math.abs(gap) < 1.9 && Math.abs(side) < 2) want = k.n - Math.sign(side || 1) * 0.5 - lineAt(ln, k.s).o;
  }
  const edge = tr.hw - (tr.out ? 0.1 : sp.r + 0.25);
  d.off += Math.max(-2.2 * dt, Math.min(2.2 * dt, want - d.off));
  const look = 1.7 + v * 0.26, p = lineAt(ln, k.s + look), o = Math.max(-edge, Math.min(edge, p.o + d.off)), q = at(tr, k.s + look, o);
  const dx = q.x - k.x, dy = q.y - k.y, c = Math.cos(k.h), s = Math.sin(k.h), fx = dx * c + dy * s, fy = -dx * s + dy * c;
  const L2 = fx * fx + fy * fy, kap = 2 * fy / Math.max(L2, 0.5);
  const mu = sp.mu * (GRIP[k.sf] || 1), lat = v * v * kap, ang = Math.atan((sp.la + sp.lb) * kap) + lat * (sp.drift ? 0.0055 : 0.0016) / mu - k.slip * (sp.drift ? 0 : 0.35);
  const lim = Math.min(sp.maxSteer, Math.atan((sp.la + sp.lb) * mu * 10.99 / Math.max(v * v, 4)) + (sp.drift ? 0.42 : 0.145) + Math.min(0.4, Math.abs(k.slip)) * 0.9);
  out.steer = Math.max(-1, Math.min(1, ang / lim));

  const f = Math.max(0.55, d.skill + d.mood) * slow;
  const a = lineAt(ln, k.s + v * 0.1), miss = Math.abs(k.n - lineAt(ln, k.s).o);
  const target = a.v * f * (miss > 1.5 && Math.abs(a.k) > 0.05 ? 0.94 : 1);
  const e = target - v;
  out.thr = e > 0 ? Math.min(1, 0.25 + e * 1.6) : 0; out.brk = e < -0.15 ? Math.min(1, -e * 1.1) : 0; out.hand = false;
  if (Math.abs(k.slip) > 0.22) out.thr *= 0.4;

  // Get out of trouble: reverse for a moment if wedged.
  if (Math.abs(k.vx) < 0.5) d.stuck += dt; else d.stuck = Math.max(0, d.stuck - dt * 2);
  if (d.stuck > 1.1) { d.back = 0.9; d.stuck = 0; }
  if (d.back > 0) { d.back -= dt; out.thr = 0; out.brk = 1; out.steer = -out.steer; }
  return out;
}
export { wrap };
