// Keyboard, gamepad, racing wheel and touch, merged into one set of driving inputs.
// Rules that keep the kart responsive:
//   a held key keeps working after the window loses and regains focus
//   resting triggers and drifting sticks are ignored, and a light brake never cancels power
//   a pad is only listened to once it has been touched, so idle devices cannot interfere
//   if the browser blocks controllers, everything else still works
import { LS } from './net.js';

const clamp = (v, a, b) => Math.max(a, Math.min(b, v)), $ = (id) => document.getElementById(id);
const KEY = { ArrowUp: 'go', KeyW: 'go', ArrowDown: 'brk', KeyS: 'brk', ArrowLeft: 'left', KeyA: 'left', ArrowRight: 'right', KeyD: 'right', Space: 'hand', ShiftLeft: 'hand', ShiftRight: 'hand' };
const BYKEY = { arrowup: 'ArrowUp', arrowdown: 'ArrowDown', arrowleft: 'ArrowLeft', arrowright: 'ArrowRight', w: 'KeyW', a: 'KeyA', s: 'KeyS', d: 'KeyD', ' ': 'Space', shift: 'ShiftLeft', c: 'KeyC', r: 'KeyR', p: 'KeyP', escape: 'Escape' };
const pedal = (v) => clamp((v - 0.07) / 0.88, 0, 1), stick = (v) => (Math.abs(v) < 0.075 ? 0 : Math.sign(v) * ((Math.abs(v) - 0.075) / 0.925) ** 1.25);
const typing = (t) => t?.matches?.('input:not([type=range]):not([type=checkbox]),textarea,select');

export class Controls {
  // on: {camera, reset, pause, wake, driving()}
  constructor(on) {
    this.on = on; this.keys = new Set(); this.tch = { steer: 0, go: 0, brk: 0, hand: 0 }; this.ks = 0; this.pads = new Map(); this.active = null; this.source = 'keyboard'; this.blocked = false; this.btn = {}; this.out = { steer: 0, thr: 0, brk: 0, hand: false };
    // Capture phase, so nothing on the page can swallow a driving key.
    addEventListener('keydown', (e) => this.down(e), true); addEventListener('keyup', (e) => { this.keys.delete(this.code(e)); if (!e.shiftKey) { this.keys.delete('ShiftLeft'); this.keys.delete('ShiftRight'); } }, true);
    addEventListener('blur', () => this.keys.clear()); addEventListener('gamepadconnected', (e) => this.on.pad?.(this.label(e.gamepad)));
    addEventListener('pointerdown', () => { if (on.driving()) this.focus(); }, true); this.touch();
  }
  code(e) { return e.code || BYKEY[(e.key || '').toLowerCase()] || ''; }
  down(e) {
    const drive = this.on.driving(); if (!drive && typing(e.target)) return; const c = this.code(e); if (e.ctrlKey || e.metaKey || e.altKey) return;
    // Repeats count too: that is how a held key comes back after focus returns.
    if (KEY[c]) this.keys.add(c); if (!drive) return; if (KEY[c] || c === 'Tab') e.preventDefault(); if (e.repeat) return; this.on.wake(); if (c === 'KeyC') this.on.camera(); if (c === 'KeyR') this.on.reset(); if (c === 'Escape' || c === 'KeyP') this.on.pause();
  }
  // Take keyboard focus off menus and into the game.
  focus() { const a = document.activeElement; if (a && a !== document.body && a.id !== 'gl' && a.blur) a.blur(); try { window.focus(); $('gl')?.focus({ preventScroll: true }); } catch { /* frame may refuse */ } }
  has(n) { for (const k of this.keys) if (KEY[k] === n) return 1; return 0; }

  // ---- controllers
  list() { if (this.blocked || !navigator.getGamepads) return []; try { return [...navigator.getGamepads()].filter((p) => p && p.connected && (p.axes.length || p.buttons.length)); } catch { this.blocked = true; return []; } }
  label(p) { return String(p.id || 'Controller').replace(/\s*\(.*$/, '').replace(/^[0-9a-f]{4}-[0-9a-f]{4}-/i, '').slice(0, 40) || 'Controller'; }
  poll() {
    const now = performance.now(), L = this.list(); for (const k of [...this.pads.keys()]) if (!L.some((p) => p.index === k)) { this.pads.delete(k); if (this.active === k) { this.active = null; this.on.lost?.(); } }
    for (const p of L) {
      let s = this.pads.get(p.index); if (!s || s.id !== p.id) { s = { id: p.id, rest: [...p.axes], low: p.axes.map(() => 0), high: p.axes.map(() => 0), t: 0, map: LS.get('pad.' + p.id, null) }; this.pads.set(p.index, s); }
      let moved = p.buttons.some((b) => b.pressed || b.value > 0.3); p.axes.forEach((v, i) => { s.low[i] = Math.min(s.low[i], v); s.high[i] = Math.max(s.high[i], v); if (Math.abs(v - s.rest[i]) > 0.3) moved = true; }); if (moved) { s.t = now; if (this.active == null || this.active === p.index || now - (this.pads.get(this.active)?.t || 0) > 1500) this.active = p.index; }
    }
    return L.find((p) => p.index === this.active) || null;
  }
  // Turn any device into steer, throttle and brake.
  decode(p) {
    const s = this.pads.get(p.index), A = p.axes, b = (i) => { const q = p.buttons[i]; return q ? Math.max(q.value || 0, q.pressed ? 1 : 0) : 0; }, m = s.map;
    if (m) { const g = (c) => { if (!c) return 0; const v = c.k === 'a' ? A[c.i] ?? c.rest : b(c.i); return clamp((v - c.rest) / (c.full - c.rest || 1), -1, 1); }; return { steer: stick(g(m.steer)), thr: pedal(g(m.thr)), brk: pedal(g(m.brk)), hand: g(m.hand) > 0.5, cam: 0, pause: b(9), reset: 0 }; }
    if (p.mapping === 'standard') { const d = b(15) - b(14), x = stick(A[0] || 0); return { steer: d || x, thr: Math.max(pedal(b(7)), b(0) > 0.5 ? 1 : 0), brk: Math.max(pedal(b(6)), b(2) > 0.5 ? 1 : 0), hand: b(1) > 0.5 || b(5) > 0.5, cam: b(3), pause: b(9), reset: b(8) }; }
    // No standard layout. Pedal axes give themselves away by resting at one end of their travel.
    const neg = [], pos = []; for (let i = 1; i < A.length; i++) { if (s.rest[i] < -0.85 || (s.low[i] < -0.95 && s.rest[i] === 0 && i > 1)) neg.push(i); else if (s.rest[i] > 0.85 && s.rest[i] <= 1.01) pos.push(i); }
    let thr = b(0) > 0.5 ? 1 : 0, brk = b(2) > 0.5 ? 1 : 0; if (pos.length >= 2) { thr = Math.max(thr, pedal((1 - A[pos[0]]) / 2)); brk = Math.max(brk, pedal((1 - A[pos[1]]) / 2)); } else if (neg.length >= 2) { brk = Math.max(brk, pedal((A[neg[0]] + 1) / 2)); thr = Math.max(thr, pedal((A[neg[1]] + 1) / 2)); } else { thr = Math.max(thr, pedal(b(7))); brk = Math.max(brk, pedal(b(6))); }
    return { steer: stick(A[0] || 0), thr, brk, hand: b(1) > 0.5, cam: b(3), pause: b(9), reset: 0 };
  }
  edge(n, v, f) { if (v > 0.5 && !this.btn[n]) f(); this.btn[n] = v > 0.5; }

  read(dt, auto) {
    const t = this.tch, o = this.out, goal = this.has('right') - this.has('left'), rate = goal === 0 ? 12 : Math.sign(goal) !== Math.sign(this.ks) && this.ks ? 16 : 7.5; this.ks += clamp(goal - this.ks, -rate * dt, rate * dt);
    let s = this.ks, a = this.has('go'), b = this.has('brk'), h = this.has('hand') > 0, src = goal || a || b || h ? 'keyboard' : null; if (Math.abs(t.steer) > 0.02) { s = Math.sign(t.steer) * Math.abs(t.steer) ** 1.1; src = 'touch'; } if (t.go) { a = 1; src = 'touch'; } if (t.brk) { b = 1; src = 'touch'; } if (t.hand) h = true;
    const p = this.poll(); if (p) { const g = this.decode(p); if (Math.abs(g.steer) > Math.abs(s)) s = g.steer; a = Math.max(a, g.thr); b = Math.max(b, g.brk); h = h || g.hand; if (g.steer || g.thr || g.brk) src = 'pad'; if (this.on.driving()) { this.edge('cam', g.cam, this.on.camera); this.edge('pause', g.pause, this.on.pause); this.edge('reset', g.reset, this.on.reset); } }
    if (auto && b < 0.05) a = 1; if (src) this.source = src; o.steer = clamp(s, -1, 1); o.thr = clamp(a, 0, 1); o.brk = clamp(b, 0, 1); o.hand = h; return o;
  }

  // ---- set-up: watch for the control that moves most from rest
  async learn(say, cancelled) {
    const wait = (ms) => new Promise((r) => setTimeout(r, ms)), p0 = this.poll() || this.list()[0]; if (!p0) return false; const get = () => this.list().find((q) => q.index === p0.index), map = {}; say('Let go of everything.'); await wait(1300); const r0 = get(); if (!r0) return false; const ra = [...r0.axes], rb = r0.buttons.map((q) => q.value);
    for (const [k, text] of [['steer', 'Steer fully right and hold.'], ['thr', 'Press the throttle all the way.'], ['brk', 'Press the brake all the way.'], ['hand', 'Press a button for sliding.']]) {
      say(text); let best = null, held = 0; for (let n = 0; n < 500 && held < 6; n++) { await wait(40); if (cancelled()) return false; const q = get(); if (!q) return false; let m = 0.45, c = null; q.axes.forEach((v, i) => { const d = Math.abs(v - ra[i]); if (d > m) { m = d; c = { k: 'a', i, rest: ra[i], full: v }; } }); if (k !== 'steer') q.buttons.forEach((v, i) => { const d = v.value - rb[i]; if (d > m) { m = d; c = { k: 'b', i, rest: rb[i], full: Math.max(0.6, v.value) }; } }); if (c && best && c.k === best.k && c.i === best.i) { held++; if (Math.abs(c.full - c.rest) > Math.abs(best.full - best.rest)) best = c; } else { best = c; held = 0; } }
      if (held < 6) return false; map[k] = best; say('Got it. Let go.'); for (let n = 0; n < 75; n++) { await wait(40); const q = get(); if (!q || (best.k === 'a' ? Math.abs(q.axes[best.i] - best.rest) : q.buttons[best.i].value) < 0.2) break; }
    }
    const s = this.pads.get(p0.index); s.map = map; LS.set('pad.' + p0.id, map); return true;
  }
  forget() { for (const s of this.pads.values()) { s.map = null; LS.set('pad.' + s.id, null); } }

  touch() {
    const t = this.tch, S = $('t-steer'), kn = S.firstElementChild; let id = null, x0 = 0; const set = (v) => { t.steer = v; kn.style.setProperty('--v', v.toFixed(3)); }, at = (e) => clamp((e.clientX - x0) / 52, -1, 1);
    S.addEventListener('pointerdown', (e) => { id = e.pointerId; S.setPointerCapture(id); const r = kn.getBoundingClientRect(); x0 = e.clientX > r.left && e.clientX < r.right && e.clientY > r.top - 30 ? r.left + r.width / 2 : e.clientX; set(at(e)); }); S.addEventListener('pointermove', (e) => { if (e.pointerId === id) set(at(e)); }); for (const q of ['pointerup', 'pointercancel', 'lostpointercapture']) S.addEventListener(q, (e) => { if (e.pointerId === id) { id = null; set(0); } });
    for (const [b, k] of [['t-go', 'go'], ['t-brk', 'brk'], ['t-hand', 'hand']]) { const e = $(b), off = () => { t[k] = 0; e.classList.remove('on'); }; e.addEventListener('pointerdown', (q) => { q.preventDefault(); e.setPointerCapture(q.pointerId); t[k] = 1; e.classList.add('on'); this.on.wake(); }); for (const q of ['pointerup', 'pointercancel', 'lostpointercapture']) e.addEventListener(q, off); }
  }
}
