// One outing on track: any mode, any mix of player, computer and online racers.
import { buildTrack, at, project, trackHash, wrap, surface } from './track.js';
import { makeSpec, newKart, stepKart, collide, wrapDelta, speed, kartById, ageById, AGES } from './physics.js';
import { solveLine, lineAt, lineAtTime } from './line.js';
import { makeDriver, drive } from './driver.js';
import { newLap, record, REC_DT, ghostAt, packGhost, unpackGhost } from './coach.js';
import { buildKart } from './kartmodel.js';
import { lineRibbon, Skids } from './venue.js';
import { LS } from './net.js';

export const DT = 1 / 120;
export const COLORS = ['#d21f2b', '#1f5fd1', '#ef7d14', '#13935a', '#7b35c9', '#e3b505', '#0f97a8', '#e0508d', '#e9e7e0', '#3a3d45'];
export const HELMETS = ['#1f49b8', '#f0d312', '#e9e7e0', '#c2202c', '#15161a', '#13935a', '#ef7d14', '#7b35c9'];
const NAMES = { cadet: ['Milo', 'Poppy', 'Theo', 'Wren', 'Otis', 'Junie', 'Kit', 'Nell', 'Gus'], junior: ['Zadie', 'Rafi', 'Marlo', 'Ines', 'Dex', 'Tova', 'Cruz', 'Bea', 'Finn'], teen: ['Kaia', 'Jonah', 'Sloane', 'Mateo', 'Priya', 'Eli', 'Noor', 'Cass', 'Remy'], adult: ['Dana', 'Marcus', 'Yuki', 'Ade', 'Lena', 'Omar', 'Frankie', 'Ingrid', 'Pavel'], master: ['Walt', 'Rosalind', 'Hank', 'Marguerite', 'Sal', 'Bernice', 'Desmond', 'Ruth', 'Lou'] };
export const LEVELS = [{ id: 'easy', name: 'Easy', k: 0.86 }, { id: 'medium', name: 'Medium', k: 0.94 }, { id: 'hard', name: 'Hard', k: 1.0 }, { id: 'expert', name: 'Expert', k: 1.035 }];

export function makeField(n, kartId, seed = 1, taken = []) {
  const ages = kartById(kartId).ages; let r = seed >>> 0; const rnd = () => ((r = (Math.imul(r, 1664525) + 1013904223) >>> 0) / 4294967296); rnd(); const out = [];
  for (let i = 0; i < n; i++) { const age = ages[Math.floor(rnd() * ages.length)], pool = NAMES[age].filter((q) => !out.some((o) => o.name === q)); out.push({ name: pool[Math.floor(rnd() * pool.length)], num: String(2 + Math.floor(rnd() * 97)), color: COLORS[(i + 1 + (taken.length ? taken.length - 1 : 0)) % COLORS.length], helmet: HELMETS[Math.floor(rnd() * HELMETS.length)], age }); }
  return out;
}

export class Session {
  // opt: {mode, track, kart, laps, level, bots:[...], me, online, ghost, startAt, attract}
  constructor(app, opt) {
    this.app = app; this.o = opt; this.mode = opt.mode; this.tr = buildTrack(opt.track); this.t = 0; this.acc = 0; this.racers = []; this.done = []; this.over = false; this.contact = !(opt.online && (opt.mode === 'attack'));
    this.solo = ['attack', 'coach'].includes(opt.mode) && !opt.online; this.laps = this.solo ? 0 : opt.laps || 3; this.drift = opt.mode === 'drift';
    this.hash = trackHash(opt.track); this.board = `${this.hash}-${opt.kart}`; this.key = `best.${this.board}${this.drift ? '-d' : ''}`;
    this.group = app.dyn; this.group.clear(); this.skids = new Skids(app.low ? 500 : 1400); this.group.add(this.skids.mesh);
    const me = opt.me, sp = makeSpec(opt.kart, me.age, this.drift); this.ln = solveLine(this.tr, sp); this.sp = sp; app.venue.build(this.tr, { ln: this.ln, low: app.low }); app.light();
    this.ribbon = lineRibbon(this.ln); this.group.add(this.ribbon); this.showLine = opt.mode === 'coach' || (!this.drift && LS.get('line', false)); this.ribbon.visible = this.showLine && !opt.attract;
    const grid = opt.grid || [...(opt.attract ? [] : [{ id: 'me', kind: 'me', ...me }]), ...(opt.bots || []).map((b, i) => ({ id: 'b' + i, kind: 'bot', ...b }))];
    if (!opt.online && !this.solo && grid.length > 1 && !opt.attract) grid.push(grid.shift()); // start at the back and work forward
    grid.forEach((g, i) => this.add(g, i));
    this.me = this.racers.find((r) => r.kind === 'me') || null;
    this.best = opt.attract ? null : LS.get(this.key, null); if (this.best && !(this.best.time > 0 && this.best.t?.length)) this.best = null;
    this.setGhost(opt.ghost || (opt.mode === 'coach' ? 'perfect' : opt.mode === 'attack' ? 'best' : 'none'));
    this.phase = this.solo || opt.attract ? 'run' : 'grid'; this.count = opt.attract || this.solo ? 0 : 4.2; this.startAt = opt.startAt || 0; this.lit = -1;
    this.assist = makeDriver(1, 1, 5); this.inp = { steer: 0, thr: 0, brk: 0, hand: false }; this.score = 0; this.chain = 0; this.mult = 1; this.chT = 0; this.idle = 0; this.laplist = []; this.wrong = 0; this.scoreT = 0;
  }
  add(g, i) {
    const tr = this.tr, sp = makeSpec(this.o.kart, g.age, this.drift), back = this.solo ? Math.min(24, tr.L * 0.2) : 4.2 + i * 2.3, off = this.solo ? 0 : (i % 2 ? 1 : -1) * tr.hw * 0.42, p = at(tr, -back, off), k = newKart(p.x, p.y, p.h);
    k.s = tr.L - back; k.i = wrap(Math.round(k.s / tr.ds), tr.N); k.n = off;
    const a = ageById(g.age), lv = LEVELS.find((l) => l.id === this.o.level) || LEVELS[1], mesh = buildKart({ color: g.color, num: g.num, size: a.size, scale: kartById(this.o.kart).scale, helmet: g.helmet, level: this.o.kart, detail: g.kind === 'me' }); this.group.add(mesh.root);
    const skill = Math.min(1.045, (a.skill + 0.035) * lv.k * (1 - i * 0.004) + (this.drift ? 0.1 : 0));
    const r = { ...g, k, sp, mesh, prog: -back, drv: makeDriver(skill, a.steady, i * 31 + 7), best: 0, last: 0, lapT: null, fin: 0, score: 0, lap: null, rt: 0, st: g.kind === 'net' || g.kind === 'netbot' ? { t: 0 } : null }; mesh.pose(k.x, k.y, k.h, 0, 0, 0.01);
    this.racers.push(r); return r;
  }
  drop(id) { const i = this.racers.findIndex((r) => r.id === id); if (i < 0) return; this.racers[i].mesh.dispose(); this.racers.splice(i, 1); }
  setGhost(kind, rec) {
    this.ghostKind = kind; if (this.ghost) { this.ghost.mesh.dispose(); this.ghost = null; } if (kind === 'none' || this.o.attract) return;
    const data = kind === 'record' ? unpackGhost(rec) : kind === 'best' ? this.best : null; if (kind !== 'perfect' && !data) { if (kind === 'record') this.setGhost('best'); return; }
    const mesh = buildKart({ color: kind === 'perfect' ? '#35d873' : kind === 'record' ? '#f0d312' : '#9fd0ff', num: kind === 'perfect' ? 'P' : kind === 'record' ? '1' : 'me', size: ageById(this.o.me.age).size, scale: kartById(this.o.kart).scale, ghost: true }); mesh.root.visible = false; this.group.add(mesh.root); this.ghost = { kind, data, mesh };
  }
  order() { const v = (r) => (this.drift ? r.score : this.o.online && this.mode === 'attack' ? -(r.best || 1e6) : r.fin ? 1e7 - r.fin : r.prog); return [...this.racers].sort((a, b) => v(b) - v(a)); }

  frame(dt, input) {
    const now = Date.now();
    if (this.phase === 'grid') {
      this.count = this.startAt ? (this.startAt - now) / 1000 : this.count - dt; const n = this.count > 3.6 ? 0 : Math.max(0, Math.min(5, Math.ceil((3.6 - this.count) / 0.6)));
      if (n !== this.lit && this.count > 0) { this.lit = n; this.app.venue.lampsOn(n); if (n > 0) this.app.sound.beep(false); }
      if (this.count <= 0) { this.phase = 'run'; this.app.venue.lampsOn(5, '#2bff70'); this.app.sound.beep(true); this.app.msg('Go', 0.9); this.lampOff = 3; if (this.startAt) this.t = -this.count; }
    } else if (this.lampOff > 0 && (this.lampOff -= dt) <= 0) this.app.venue.lampsOn(0);
    this.acc = Math.min(0.12, this.acc + dt); while (this.acc >= DT) { this.acc -= DT; this.step(input); }
    for (const r of this.racers) {
      if (r.st) this.follow(r, dt); const k = r.k, v = k.vx; { const c = this.app.cam.position, near = (c.x - k.x) ** 2 + (c.z - k.y) ** 2 < 500, lat = v * k.r, pt = lineAt(this.ln, k.s + 4 + Math.max(0, v) * 0.75), dl = Math.atan2(pt.y - k.y, pt.x - k.x) - k.h, look = v > 1 && !this.drift ? Math.atan2(Math.sin(dl), Math.cos(dl)) : Math.max(-0.7, Math.min(0.7, k.steer + k.slip)), I = r === this.me && !r.fin ? this.lastInp : r.st ? { thr: Math.max(0, k.ax / 4), brk: Math.max(0, -k.ax / 6) } : r.drv.out; r.mesh.pose(k.x, k.y, k.h, k.steer, v, dt, k.slip, { near, lat, acc: k.ax, look, throttle: this.phase === 'grid' ? 0 : I?.thr || 0, pedal: I?.brk || 0, lock: k.lock, brake: r === this.me ? (this.lastInp?.brk || 0) > 0.1 : k.ax < -1.5, rough: Math.abs(v) < 1 ? 0 : k.sf === 'kerb' ? 1 : k.sf === 'grass' ? 0.8 : 0.05 }); }
      const sl = k.sf === 'grass' || k.sf === 'wet' ? 0 : k.lock && v > 2 ? 0.4 : Math.abs(k.slip) > 0.12 && Math.abs(v) > 2.5 ? Math.min(0.55, Math.abs(k.slip) * 1.1) : 0, c = Math.cos(k.h), s = Math.sin(k.h); for (const z of [-0.56, 0.56]) this.skids.put(r.id + z, k.x - c * 0.5 - s * z, k.y - s * 0.5 + c * z, k.h, sl);
    }
    if (this.ghost && this.me) { const g = this.ghost, lt = this.me.lapT == null ? -1 : this.t - this.me.lapT, q = lt < 0 ? null : g.kind === 'perfect' ? lineAtTime(this.ln, lt) : ghostAt(g.data, lt); g.mesh.root.visible = !!q && (q.x - this.me.k.x) ** 2 + (q.y - this.me.k.y) ** 2 > 1.4; if (q) g.mesh.pose(q.x, q.y, q.h, 0, 8, dt); }
    this.ribbon.visible = this.showLine && !this.o.attract;
  }

  step(input) {
    const { tr, racers, me } = this, run = this.phase !== 'grid'; if (run) this.t += DT;
    for (const r of racers) {
      if (r.st) continue; const k = r.k, s0 = k.s; let inp;
      if (r.kind === 'me' && !r.fin) { inp = this.inp; this.player(input, r); } else inp = drive(r.drv, k, r.sp, tr, this.ln, this.contact ? racers.map((q) => q.k) : [k], DT);
      if (r.fin && r.kind === 'me') { inp.thr *= 0.5; }
      if (!run) inp = { steer: inp.steer, thr: 0, brk: 0, hand: false };
      stepKart(k, r.sp, inp, tr, DT); if (!run) { k.vx = k.vy = k.r = 0; }
      const p0 = r.prog; r.prog += wrapDelta(k.s - s0, tr.L);
      if (r.lap && this.t - r.lapT >= r.rt) { record(r.lap, this.t - r.lapT, k, inp); r.rt += REC_DT; }
      const L0 = Math.floor(p0 / tr.L), L1 = Math.floor(r.prog / tr.L); if (L1 > L0 && L1 > (r.top ?? -1)) { r.top = L1; this.cross(r, (r.prog - L1 * tr.L) / Math.max(1, k.vx)); }
      if (r === me) this.mine(inp);
      if (this.drift && !r.fin && run) this.slide(r);
    }
    if (this.contact) for (let i = 0; i < racers.length; i++) for (let j = i + 1; j < racers.length; j++) {
      const a = racers[i], b = racers[j]; if (a.st && b.st) continue; const f = a.st ? collide(b.k, b.sp, a.k, a.sp, true) : collide(a.k, a.sp, b.k, b.sp, !!b.st); if (f > 0.6 && (a === me || b === me)) this.app.sound.hit(f);
    }
  }
  cross(r, over) {
    const t = this.t - over, tr = this.tr, n = Math.round(Math.floor(r.prog / tr.L)); r.laps = n;
    if (n > 0) {
      const from = r.lapT ?? 0, time = n === 1 && !this.solo ? t : t - from; r.last = time; if (!r.best || time < r.best) r.best = time;
      if (r.lap) { r.lap.time = t - r.lapT; if (r === this.me) this.lapDone(r, n); }
    }
    r.lapT = t; r.rt = over; r.lap = r.kind === 'me' && !r.fin ? newLap() : null;
    if (this.laps && n >= this.laps && !r.fin && !this.o.attract) { r.fin = Math.max(0.01, t); r.lap = null; if (r === this.me) this.app.finished(this); }
  }
  lapDone(r, n) {
    const lap = r.lap; lap.label = n; if (lap.t.length < 30) return; this.laplist.push(lap); if (this.laplist.length > 30) this.laplist.shift();
    this.prevBest = this.best?.time; const pb = !this.best || lap.time < this.best.time; let shown = `${lap.time.toFixed(2)}`;
    if (pb && !this.drift && this.o.assistLevel < 2) { this.best = lap; LS.set(this.key, lap); if (this.ghostKind === 'best') this.setGhost('best'); shown += ' best'; this.app.publishLap(this, lap, packGhost(lap)); }
    this.app.lapShown(this, lap, pb, shown);
  }
  // Player input plus whatever driving help is switched on.
  player(i, r) {
    const o = this.inp, k = r.k, lv = this.o.assistLevel | 0; o.steer = i.steer; o.thr = i.thr; o.brk = i.brk; o.hand = i.hand;
    if (this.phase === 'grid' || this.drift) return;
    if (lv >= 1 && k.vx > 2) { const need = k.vx - lineAt(this.ln, k.s + k.vx * 0.14).v * (lv === 2 ? 0.93 : 0.99); if (need > 0.25) { o.thr = 0; o.brk = Math.max(o.brk, Math.min(1, need)); } }
    if (lv === 2) { const a = drive(this.assist, k, r.sp, this.tr, this.ln, [k], DT), w = 0.72 - 0.4 * Math.abs(i.steer); o.steer = Math.max(-1, Math.min(1, i.steer * (1 - w) + a.steer * w + i.steer * 0.12)); }
  }
  mine(inp) {
    const k = this.me.k; if (k.hitF > 0.5) this.app.sound.hit(k.hitF);
    const p = this.tr, dot = Math.cos(k.h) * p.tx[k.i] + Math.sin(k.h) * p.ty[k.i]; this.wrong = dot < -0.3 && k.vx > 1 ? this.wrong + DT : 0;
    this.lastInp = inp;
  }
  slide(r) {
    const k = r.k, v = speed(k), a = Math.abs(k.slip); r.ch ??= 0; r.mu ??= 1; r.idle ??= 0; r.cT ??= 0;
    if (k.hitF > 0.8) { if (r === this.me && r.ch > 60) this.app.msg('Barrier! Slide lost', 1.1); r.ch = 0; r.cT = 0; r.mu = 1; return; }
    if (a > 0.17 && v > 3 && a < 1.3) { r.cT += DT; r.idle = 0; r.mu = Math.min(5, 1 + Math.floor(r.cT / 1.4)); r.ch += Math.min(a, 0.8) * v * 13 * DT; } else if (r.ch > 0 && (r.idle += DT) > 0.75) { const g = Math.round(r.ch * r.mu); r.score += g; if (r === this.me && g > 40) this.app.msg('+' + g, 0.9); r.ch = 0; r.cT = 0; r.mu = 1; }
    if (r.laps >= this.laps && r.ch) { r.score += Math.round(r.ch * r.mu); r.ch = 0; }
  }
  // Online karts: glide towards where the last update says they are by now.
  follow(r, dt) {
    const s = r.st, k = r.k; if (!s.t) return; const age = Math.min(0.4, (performance.now() - s.t) / 1000 + 0.04), h = s.h + s.r * age * 0.8, hm = s.h + s.r * age * 0.4, x = s.x + (Math.cos(hm) * s.vx - Math.sin(hm) * s.vy) * age, y = s.y + (Math.sin(hm) * s.vx + Math.cos(hm) * s.vy) * age;
    const f = (x - k.x) ** 2 + (y - k.y) ** 2 > 16 ? 1 : Math.min(1, dt * 13); k.x += (x - k.x) * f; k.y += (y - k.y) * f; k.h += Math.atan2(Math.sin(h - k.h), Math.cos(h - k.h)) * f; k.ax += ((s.vx - k.vx) / Math.max(dt, 0.004) - k.ax) * Math.min(1, dt * 5); k.vx = s.vx; k.vy = s.vy; k.r = s.r; k.steer = s.steer; k.slip = Math.abs(s.vx) > 1.5 ? Math.atan2(s.vy, Math.abs(s.vx)) : 0; const p = project(this.tr, k.x, k.y, k.i); k.i = p.i; k.s = p.s; k.n = p.n; k.sf = surface(this.tr, p.i, p.n, k.x, k.y);
  }
  reset() { const r = this.me; if (!r || r.fin || this.phase === 'grid') return; const k = r.k, p = at(this.tr, k.s, 0); Object.assign(k, { x: p.x, y: p.y, h: p.h, vx: 0, vy: 0, r: 0, steer: 0, slip: 0, n: 0 }); }
  // Seconds ahead of or behind the reference at this point of the lap.
  delta() {
    const r = this.me; if (!r?.lap || r.lapT == null) return null; const t = this.t - r.lapT, s = r.k.s; if (t < 0.6) return null; const g = this.ghost;
    if (this.mode === 'coach' || !g || g.kind === 'perfect') return t - lineAt(this.ln, s).t; const l = g.data; if (!l) return null;
    if (l.s) { let a = 0, b = l.s.length - 1; if (s < 2) return null; while (b - a > 1) { const m = (a + b) >> 1; if (l.s[m] <= s) a = m; else b = m; } return t - (l.t[a] + (l.t[b] - l.t[a]) * Math.max(0, Math.min(1, (s - l.s[a]) / (l.s[b] - l.s[a] || 1)))); } return t - lineAt(this.ln, s).t * l.time / this.ln.time;
  }
  cue() { const k = this.me?.k; if (!k || k.vx < 1) return null; const a = lineAt(this.ln, k.s + k.vx * 0.32); if (a.acc < -1.1 || k.vx > a.v + 1) return ['Brake', 'brake']; if (a.acc > 0.4 || k.vx < a.v - 0.7 || a.v > this.sp.vmax - 0.6) return ['Full power', '']; return ['Hold it', 'hold']; }
  end() { for (const r of this.racers) r.mesh.dispose(); this.ghost?.mesh.dispose(); this.group.clear(); this.app.sound.quiet(); }
}
export { AGES };
