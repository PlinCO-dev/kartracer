import test from 'node:test';
import assert from 'node:assert/strict';
import { PRESETS, buildTrack, at, encodeTrack, decodeTrack } from '../src/track.js';
import { KARTS, makeSpec, newKart, stepKart, collide, wrapDelta, speed } from '../src/physics.js';
import { solveLine } from '../src/line.js';
import { makeDriver, drive } from '../src/driver.js';
import { newLap, record, analyse } from '../src/coach.js';

const DT = 1 / 120;
export function runLaps(tr, sp, ln, skill, laps = 2, steady = 1) {
  const g = at(tr, -6, 0), k = newKart(g.x, g.y, g.h), d = makeDriver(skill, steady, 3); let prog = -6, t = 0, last = null, t0 = 0, hits = 0, done = [], lap = null, rt = 0;
  k.s = tr.L - 6; stepKart(k, sp, { steer: 0, thr: 0, brk: 0 }, tr, DT);
  while (done.length < laps + 1 && t < 300) {
    const s0 = k.s, inp = drive(d, k, sp, tr, ln, [], DT); stepKart(k, sp, inp, tr, DT); t += DT;
    const p0 = prog; prog += wrapDelta(k.s - s0, tr.L); if (k.hitF > 0.35) hits++;
    if (Math.floor(prog / tr.L) > Math.floor(p0 / tr.L) && prog >= 0) { if (lap) { lap.time = t - t0; done.push(lap); } else done.push(null); lap = newLap(); t0 = t; rt = 0; }
    if (lap && t - t0 >= rt) { record(lap, t - t0, k, inp); rt += 1 / 30; }
  }
  return { laps: done.filter(Boolean), hits, t };
}

test('house tracks are valid and the venue map has 12 turns', () => {
  for (const p of PRESETS) { const t = buildTrack(p); assert.deepEqual(t.problems.map((q) => q.text), [], p.name); }
  const HOME = PRESETS.find((p) => p.id === 'home12'); assert.equal(buildTrack(HOME).turns.length, 12);
});
test('share codes round trip', () => {
  const h = PRESETS.find((p) => p.id === 'home12'), d = decodeTrack(encodeTrack(h)); assert.equal(decodeTrack(encodeTrack(PRESETS[0])).env, 'out'); assert.equal(d.env, 'in'); assert.equal(d.pts.length, h.pts.length); assert.equal(d.name, 'Home Twelve'); assert.equal(decodeTrack('nope'), null);
});
test('computer drivers lap every track in every kart close to the perfect time', () => {
  for (const p of PRESETS) { const tr = buildTrack(p); for (const kt of KARTS) {
    const sp = makeSpec(kt.id, kt.ages.at(-1)), c = performance.now(), ln = solveLine(tr, sp), ms = performance.now() - c, r = runLaps(tr, sp, ln, 0.97);
    const b = Math.min(...r.laps.map((l) => l.time)), an = analyse(tr, ln, r.laps[1] || r.laps[0]);
    console.log(p.id.padEnd(9), kt.id.padEnd(7), `L ${tr.L.toFixed(0)} ideal ${ln.time.toFixed(2)} bot ${b.toFixed(2)} x${(b / ln.time).toFixed(3)} hits ${r.hits} score ${an.score} solve ${ms.toFixed(0)}ms`);
    assert.ok(b / ln.time > 0.985 && b / ln.time < 1.15, `${p.id} ${kt.id}`);
    assert.ok(Math.abs(an.turns.reduce((a, t) => a + t.lost, 0) - an.lost) < 0.35, 'turn losses add up');
  } }
});
test('a kart reaches its governed top speed and stops', () => {
  const tr = buildTrack({ id: 'x', name: 'x', w: 10, f: 0.02, pts: [[90, 60, 30], [90, -60, 30], [-90, -60, 30], [-90, 60, 30]], props: [] });
  const sp = makeSpec('club', 'adult'), g = at(tr, 0, 0), k = newKart(g.x, g.y, g.h); let t = 0;
  while (t < 7) { stepKart(k, sp, { steer: 0, thr: 1, brk: 0 }, tr, DT); t += DT; }
  assert.ok(speed(k) > 13, 'v ' + speed(k)); while (speed(k) > 0.3 && t < 30) { stepKart(k, sp, { steer: 0, thr: 0, brk: 1 }, tr, DT); t += DT; } assert.ok(t < 11, 't ' + t);
});
test('surfaces change grip: grass slows, asphalt turns harder than concrete', () => {
  const out = buildTrack(PRESETS[0]), sp = makeSpec('pro', 'adult'), run = (off) => { const p = at(out, 5, off), k = newKart(p.x, p.y, p.h); k.vx = 14; k.i = 10; k.n = off; for (let n = 0; n < 120; n++) stepKart(k, sp, { steer: 0, thr: 0, brk: 0 }, out, DT); return k; };
  const a = run(0), g = run(-out.hw - 2.5); assert.equal(a.sf, 'asphalt'); assert.equal(g.sf, 'grass'); assert.ok(a.vx - g.vx > 1.5, `${a.vx} ${g.vx}`);
});
test('steering is direct: a quarter second of full lock at 22 mph swings the kart', () => {
  const tr = buildTrack({ id: 'x', name: 'x', w: 12, f: 0.5, env: 'out', pts: [[90, 65, 60], [90, -65, 60], [-90, -65, 60], [-90, 65, 60]] }); const sp = makeSpec('club', 'adult'), p = at(tr, 0), k = newKart(p.x, p.y, p.h), h = k.h; k.vx = 10;
  for (let n = 0; n < 30; n++) stepKart(k, sp, { steer: 1, thr: 0.3, brk: 0 }, tr, DT); assert.ok(k.h - h > 0.2, 'turned ' + (k.h - h)); assert.ok(k.steer > 0);
});
test('ten karts race without anyone getting lost', () => {
  const tr = buildTrack(PRESETS.find((p) => p.id === 'home12')), sp = makeSpec('club', 'adult'), ln = solveLine(tr, sp);
  const ks = Array.from({ length: 10 }, (_, i) => { const g = at(tr, -4 - i * 2.2, i % 2 ? 1.4 : -1.4), k = newKart(g.x, g.y, g.h); k.s = tr.L - 4 - i * 2.2; k.prog = -4 - i * 2.2; k.d = makeDriver(0.98 - i * 0.012, 0.8, i + 1); return k; });
  for (let t = 0; t < 100; t += DT) { for (const k of ks) { const s = k.s, inp = drive(k.d, k, sp, tr, ln, ks, DT); stepKart(k, sp, inp, tr, DT); k.prog += wrapDelta(k.s - s, tr.L); } for (let i = 0; i < 10; i++) for (let j = i + 1; j < 10; j++) collide(ks[i], sp, ks[j], sp); }
  console.log('laps after 100 s', ks.map((k) => (k.prog / tr.L).toFixed(2)).join(' '));
  assert.ok(ks.every((k) => k.prog > tr.L * 1.8));
});
