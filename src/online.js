// Lobbies. The host's object carries the settings and the start signal; everyone's
// object carries their own kart, so nobody needs special rights to take part.
import { decodeTrack, encodeTrack } from './track.js';
import { KARTS, AGES } from './physics.js';
import { COLORS, HELMETS, LEVELS, makeField } from './session.js';
import { newCode } from './net.js';

const num = (v, lo, hi, d) => (Number.isFinite(v) ? Math.min(hi, Math.max(lo, v)) : d), pick = (v, list, d) => (list.includes(v) ? v : d);
const text = (s, n) => String(s ?? '').replace(/[^\p{L}\p{N} .'_-]/gu, '').slice(0, n);
export const cleanRacer = (p = {}) => ({ name: text(p.n, 14) || 'Racer', num: text(p.no, 2) || '0', age: pick(p.a, AGES.map((a) => a.id), 'adult'), color: COLORS[num(p.c | 0, 0, COLORS.length - 1, 0)], helmet: HELMETS[num(p.hc | 0, 0, HELMETS.length - 1, 0)], ready: !!p.rdy });
export const MODES = { race: 'Race', duel: '1 v 1', attack: 'Time attack', drift: 'Drift' };
export function cleanCfg(c) {
  if (!c || typeof c !== 'object') return null; const track = typeof c.trk === 'string' && c.trk.length < 3000 ? decodeTrack(c.trk) : null; if (!track) return null;
  return { trk: c.trk, track, mode: pick(c.mode, Object.keys(MODES), 'race'), laps: num(c.laps | 0, 1, 20, 3), kart: pick(c.kart, KARTS.map((k) => k.id), 'club'), bots: num(c.bots | 0, 0, 9, 0), level: pick(c.level, LEVELS.map((l) => l.id), 'medium') };
}

export class Online {
  constructor(app) { this.app = app; this.room = null; this.cfg = null; this.host = false; this.seq = 0; this.off = null; this.lone = 0; this.lastSend = 0; }
  card() { const m = this.app.me; return { n: m.name, no: m.num, a: m.age, c: Math.max(0, COLORS.indexOf(m.color)), hc: Math.max(0, HELMETS.indexOf(m.helmet)), rdy: this.ready ? 1 : 0 }; }
  lobbies() {
    const l = this.app.net.lobby; if (!l) return []; return l.peers().filter((p) => !p.me && p.p.host && typeof p.p.host === 'object').map((p) => ({ code: text(p.p.host.code, 8).toUpperCase(), name: text(p.p.host.name, 14), track: text(p.p.host.track, 28), mode: MODES[p.p.host.mode] || 'Race', n: num(p.p.host.n | 0, 1, 10, 1), max: num(p.p.host.max | 0, 2, 10, 10), busy: !!p.p.host.busy })).filter((q) => q.code.length >= 4);
  }
  async create(cfg) { this.code = newCode(); this.room = await this.app.net.join(this.code); this.host = true; this.ready = true; this.seq = 0; this.off = 0; this.setCfg(cfg); this.room.presence({ ...this.card(), host: 1, go: null, st: null, bots: null }); this.run(); }
  async join(code) { this.code = code.toUpperCase().replace(/[^A-Z0-9]/g, ''); this.room = await this.app.net.join(this.code); this.host = false; this.ready = false; this.seq = -1; this.off = null; this.cfg = null; this.room.presence({ ...this.card(), host: null, st: null }); this.run(); }
  setCfg(c) { this.cfg = cleanCfg({ ...c, trk: c.trk || encodeTrack(c.track) }); if (this.cfg.mode === 'duel') this.cfg.bots = 0; const { track, ...w } = this.cfg; this.wireCfg = w; this.room.presence({ cfg: w }); this.advertise(); }
  max() { return this.cfg?.mode === 'duel' ? 2 : 10; }
  advertise() { if (this.host) this.app.net.lobby?.presence({ host: { code: this.code, name: this.app.me.name, track: this.cfg.track.name, mode: this.cfg.mode, n: this.people().length, max: this.max(), busy: this.racing ? 1 : 0 } }); }
  people() { return (this.room?.peers() || []).filter((p) => p.me || p.p.n).sort((a, b) => (a.id < b.id ? -1 : 1)); }
  leader() { const h = this.people().filter((p) => p.p.host); return h[0] || null; }
  setReady(v) { this.ready = v; this.room.presence({ rdy: v ? 1 : 0 }); }
  run() { clearInterval(this.iv); this.iv = setInterval(() => this.tick(), 250); this.n = 0; }
  tick() {
    if (!this.room) return; this.n++; const L = this.leader(), me = this.room.peers().find((p) => p.me);
    if (this.host && L && !L.me && me) { this.host = false; this.room.presence({ host: null, cfg: null, go: null, clk: null }); this.app.net.lobby?.presence({ host: null }); }
    if (!L && !this.host) { this.lone++; const first = this.people()[0]; if (this.lone > 10 && this.cfg && first?.me) this.promote(); } else this.lone = 0;
    if (this.host) { this.room.presence({ clk: Date.now() }); if (this.n % 8 === 0) this.advertise(); }
    else if (L) {
      const s = JSON.stringify(L.p.cfg); if (s !== this.cs) { const c = cleanCfg(L.p.cfg); if (c) { this.cfg = c; this.cs = s; } }
      if (Number.isFinite(L.p.clk) && L.p.clk !== this.lk) { this.lk = L.p.clk; const o = Date.now() - L.p.clk; this.off = this.off == null ? o : Math.min(this.off, o); }
      const g = L.p.go; if (g && Number.isFinite(g.seq) && g.seq !== this.seq && this.cfg && this.off != null) { const first = this.seq === -1; this.seq = g.seq; const at = g.at + this.off; if (at > Date.now() - 1500 && !(first && at < Date.now())) this.launch(g, at); }
      if (!g && this.seq === -1) this.seq = 0;
    }
    this.app.roomChanged();
  }
  promote() { this.host = true; this.lone = 0; this.off = 0; this.seq = Math.max(0, this.seq); const { track, ...w } = this.cfg; this.wireCfg = w; this.room.presence({ host: 1, cfg: w, go: null }); this.advertise(); if (this.racing) for (const r of this.app.session?.racers || []) if (r.kind === 'netbot') { r.kind = 'bot'; r.st = null; } this.app.toast('The host left, so you are hosting now.'); }
  go() {
    const ps = this.people().filter((p) => p.me || p.p.rdy).slice(0, this.max()), bots = this.cfg.mode === 'duel' ? 0 : Math.min(this.cfg.bots, 10 - ps.length), seed = (Math.random() * 1e6) | 0;
    this.seq++; const go = { seq: this.seq, at: Date.now() + 5200, grid: ps.map((p) => p.id).sort(() => Math.random() - 0.5), bots, seed }; this.room.presence({ go, clk: Date.now(), fin: null, st: null }); this.launch(go, go.at);
  }
  launch(go, startAt) {
    const ps = new Map(this.people().map((p) => [p.id, p])), ids = (Array.isArray(go.grid) ? go.grid : []).slice(0, 10), grid = [];
    for (const id of ids) { const p = ps.get(id); if (p) grid.push({ id, ...cleanRacer(p.me ? this.card() : p.p), kind: p.me ? 'me' : 'net' }); } if (!grid.some((g) => g.kind === 'me')) return;
    makeField(num(go.bots | 0, 0, 10 - grid.length, 0), this.cfg.kart, num(go.seed | 0, 0, 1e6, 1), grid).forEach((b, i) => grid.push({ id: 'b' + i, ...b, kind: this.host ? 'bot' : 'netbot' }));
    this.racing = true; this.advertise(); this.app.startOnline({ mode: this.cfg.mode, track: this.cfg.track, kart: this.cfg.kart, laps: this.cfg.laps, level: this.cfg.level, grid, startAt, online: true });
  }
  pack(r) { const k = r.k, f = (v, d = 2) => +v.toFixed(d); return [f(k.x), f(k.y), f(k.h, 3), f(k.vx), f(k.vy), f(k.r), f(k.steer), f(r.prog, 1), f(r.fin, 2), f(r.best, 2), Math.round(r.score)]; }
  apply(r, a, now) {
    if (!Array.isArray(a) || a.length < 11 || !a.every(Number.isFinite) || r.raw === a) return; r.raw = a;
    r.st = { t: now, x: num(a[0], -200, 200), y: num(a[1], -150, 150), h: a[2] % 628.4, vx: num(a[3], -10, 32), vy: num(a[4], -20, 20), r: num(a[5], -7, 7), steer: num(a[6], -0.8, 0.8) }; r.prog = num(a[7], -200, 40000); r.laps = Math.max(0, Math.floor(r.prog / this.app.session.tr.L)); r.fin = num(a[8], 0, 36000); r.best = num(a[9], 0, 3600); r.score = num(a[10], 0, 1e7);
  }
  frame(s) {
    if (!this.room) return; const now = performance.now(), ps = this.room.peers();
    if (now - this.lastSend > 50 && s.me) { this.lastSend = now; const p = { st: this.pack(s.me) }; if (this.host) p.bt = s.racers.filter((r) => r.kind === 'bot').map((r) => this.pack(r)); this.room.presence(p); }
    const by = new Map(ps.map((p) => [p.id, p])), L = this.leader();
    for (const r of [...s.racers]) { if (r.kind === 'net') { const p = by.get(r.id); if (!p) { r.gone = (r.gone || 0) + 1; if (r.gone > 180) { s.drop(r.id); this.app.toast(r.name + ' left the race.'); } continue; } r.gone = 0; if (p.p.st) this.apply(r, p.p.st, now); } else if (r.kind === 'netbot' && Array.isArray(L?.p.bt)) { const a = L.p.bt[+r.id.slice(1)]; if (a) this.apply(r, a, now); } }
  }
  back() { this.racing = false; if (!this.room) return; this.ready = this.host; this.room.presence({ st: null, bt: null, rdy: this.ready ? 1 : 0, ...(this.host ? { go: null } : {}) }); this.advertise(); }
  leave() { clearInterval(this.iv); this.app.net.lobby?.presence({ host: null }); this.room?.presence({ host: null, n: null, st: null, bt: null, cfg: null, go: null }); this.room?.leave(); this.room = null; this.racing = false; this.host = false; }
}
