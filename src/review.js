// Lap review: your line over the perfect line, where the time went, and what to change.
import { analyse, ghostAt } from './coach.js';
import { lineAt, lineAtTime } from './line.js';
import { drawTrack } from './builder.js';
import { wrap } from './track.js';

const $ = (id) => document.getElementById(id);
export function tipText(n, r, im) {
  const d = (v) => (im ? `${Math.max(1, Math.round(v * 3.281))} ft` : `${v.toFixed(v < 3 ? 1 : 0)} m`), s = (v) => (im ? (v * 2.237).toFixed(1) + ' mph' : (v * 3.6).toFixed(0) + ' km/h'), side = r.sg > 0 ? 'right' : 'left';
  return {
    hit: 'You touched the barrier. Leave a hand of space on the way out.', flat: 'This one is flat out. Keep your foot in and let the kart run wide.',
    early: `You slowed ${d(n.d)} too soon. Hold full power a little longer.`, late: `You braked ${d(n.d)} too deep and paid for it at the exit. Slow earlier, leave faster.`,
    apex: `You missed the inside by ${d(n.d)}. Get closer to the ${side} barrier at the middle of the turn.`, slow: `Slowest point ${s(n.a)}, and ${s(n.b)} will stick. Carry more speed in.`,
    throttle: `Power came on ${d(n.d)} late. Squeeze it on as you pass the inside.`, slide: 'The kart was sliding. Turn the wheel less and let the tyres roll.',
    exit: `Left the turn at ${s(n.a)} against ${s(n.b)}. Open the wheel sooner and use all the track.`, good: 'As good as it gets. Same again.', tidy: 'Small losses all through. Smoother hands will find it.',
  }[n.k];
}

export class Review {
  constructor(app) {
    this.app = app; this.map = $('v-map'); this.ch = $('v-chart'); this.pos = 0; this.turn = null; this.on = false;
    $('v-lap').addEventListener('change', (e) => this.pick(+e.target.value)); $('v-scrub').addEventListener('input', (e) => { this.playing = false; this.pos = +e.target.value * this.lap.time; this.draw(); });
    $('v-pp').addEventListener('click', () => { this.playing = !this.playing; if (this.playing) { this.last = performance.now(); this.loop(); } this.draw(); });
    this.ch.addEventListener('pointerdown', (e) => this.seek(e)); this.ch.addEventListener('pointermove', (e) => e.buttons && this.seek(e));
    this.ro = new ResizeObserver(() => this.on && this.draw()); this.ro.observe(this.map); this.ro.observe(this.ch);
  }
  open(tr, ln, laps) {
    this.tr = tr; this.ln = ln; this.laps = laps; this.on = true; const best = laps.reduce((b, l, i) => (l.time < laps[b].time ? i : b), 0);
    $('v-lap').replaceChildren(...laps.map((l, i) => new Option(`${l.label || i + 1}: ${l.time.toFixed(2)} s${i === best ? ' (best)' : ''}`, i))); $('v-lap').value = best; this.pick(best);
  }
  close() { this.on = this.playing = false; }
  pick(i) {
    this.lap = this.laps[i]; const a = (this.a = analyse(this.tr, this.ln, this.lap)); this.turn = null; this.pos = 0; this.playing = false;
    const N = [[a.score, 'Lap score out of 100'], [a.time.toFixed(2), 'Your lap'], [a.ideal.toFixed(2), 'Perfect lap'], [(a.lost >= 0 ? '+' : '') + a.lost.toFixed(2), 'Seconds lost', 1], [a.lineScore + '%', 'Line match']];
    $('v-nums').replaceChildren(...N.map(([v, t, bad]) => { const d = document.createElement('div'), b = document.createElement('b'); b.textContent = v; d.append(b, t); if (bad) d.className = 'bad'; return d; }));
    const max = Math.max(0.15, ...a.turns.map((t) => t.lost)), im = this.app.set.units === 'mph', h = document.createElement('h3'), top = [...a.turns].sort((p, q) => q.lost - p.lost)[0];
    h.textContent = top && top.lost > 0.08 ? `Start with turn ${top.n}: ${top.lost.toFixed(2)} s to find` : 'Turn by turn';
    $('v-turns').replaceChildren(h, ...[...a.turns].sort((p, q) => q.lost - p.lost).map((t) => {
      const b = document.createElement('button'); b.setAttribute('aria-pressed', 'false'); b.innerHTML = `<b>Turn ${t.n}</b><s style="--w:${Math.max(0, t.lost / max * 100).toFixed(0)}%"></s><u>${t.lost >= 0 ? '+' : ''}${t.lost.toFixed(2)}</u>`;
      for (const n of t.notes.slice(0, 2)) { const p = document.createElement('p'); p.textContent = tipText(n, t, im); b.append(p); }
      b.addEventListener('click', () => { const same = this.turn === t; this.turn = same ? null : t; for (const q of $('v-turns').querySelectorAll('button')) q.setAttribute('aria-pressed', String(q === b && !same)); if (!same) { this.pos = this.timeAt(t.a) - 0.8; if (this.pos < 0) this.pos = 0; } this.draw(); }); return b;
    })); this.draw();
  }
  timeAt(i) { return this.a.delta[wrap(i, this.ln.M)] + this.ln.t[wrap(i, this.ln.M)]; }
  seek(e) { const f = (e.offsetX - 40) / (this.ch.clientWidth - 48), i = Math.max(0, Math.min(this.ln.M - 1, Math.round(f * this.ln.M))); this.playing = false; this.pos = this.timeAt(i); this.draw(); }
  loop() { if (!this.playing || !this.on) return; const n = performance.now(); this.pos += (n - this.last) / 1000 * 0.75; this.last = n; if (this.pos >= this.lap.time) this.pos = 0; this.draw(); requestAnimationFrame(() => this.loop()); }
  fit(c) { const d = Math.min(2, devicePixelRatio || 1), w = c.clientWidth, h = c.clientHeight; if (c.width !== Math.round(w * d) || c.height !== Math.round(h * d)) { c.width = Math.round(w * d); c.height = Math.round(h * d); } const g = c.getContext('2d'); g.setTransform(d, 0, 0, d, 0, 0); g.clearRect(0, 0, w, h); return [g, w, h]; }
  draw() {
    if (!this.on || !this.a) return; const { tr, ln, a, lap } = this; $('v-pp').textContent = this.playing ? 'Pause' : 'Play'; $('v-scrub').value = this.pos / lap.time;
    const me = ghostAt(lap, this.pos), s = lap.s[me.i], im = this.app.set.units === 'mph', sp = (v) => (im ? v * 2.237 : v * 3.6);
    const [g, W, H] = this.fit(this.map); if (!W) return; let [x0, y0, x1, y1] = tr.box;
    if (this.turn) { const i = this.turn.apex, r = 15; x0 = ln.x[i] - r; x1 = ln.x[i] + r; y0 = ln.y[i] - r; y1 = ln.y[i] + r; }
    const k = Math.min((W - 24) / (x1 - x0), (H - 24) / (y1 - y0)), X = (x) => (x - (x0 + x1) / 2) * k + W / 2, Y = (y) => (y - (y0 + y1) / 2) * k + H / 2;
    drawTrack(g, tr, X, Y, k, { fill: '#57514a' }); g.lineCap = 'round';
    // Loss band: how fast time is slipping away at each metre.
    for (let i = 0; i < ln.M; i++) { const r = (a.delta[Math.min(ln.M, i + 3)] - a.delta[Math.max(0, i - 3)]) / (Math.min(ln.M, i + 3) - Math.max(0, i - 3)); if (r < 0.004) continue; const j = Math.floor(i * ln.h / tr.ds) % tr.N, q = Math.floor((i + 1) * ln.h / tr.ds) % tr.N; g.strokeStyle = `rgba(255,74,60,${Math.min(0.85, r * 22)})`; g.lineWidth = tr.hw * 2 * k * 0.94; g.lineCap = 'butt'; g.beginPath(); g.moveTo(X(tr.x[j]), Y(tr.y[j])); g.lineTo(X(tr.x[q]), Y(tr.y[q])); g.stroke(); }
    const poly = (xs, ys, c, w, close) => { g.beginPath(); for (let i = 0; i < xs.length; i++) i ? g.lineTo(X(xs[i]), Y(ys[i])) : g.moveTo(X(xs[i]), Y(ys[i])); if (close) g.closePath(); g.strokeStyle = c; g.lineWidth = w; g.stroke(); };
    g.lineJoin = 'round'; poly(ln.x, ln.y, '#35d873', this.turn ? 4 : 2.4, true); poly(lap.x, lap.y, '#fff', this.turn ? 4 : 2.4);
    g.font = `800 ${this.turn ? 24 : 16}px "Saira Condensed", sans-serif`; g.textAlign = 'center'; g.textBaseline = 'middle'; for (const t of tr.turns) { const o = -t.sg * (tr.hw + 1.9); g.fillStyle = '#fff'; g.fillText(t.n, X(tr.x[t.mid] - tr.ty[t.mid] * o), Y(tr.y[t.mid] + tr.tx[t.mid] * o)); }
    const kart = (x, y, h, c) => { g.save(); g.translate(X(x), Y(y)); g.rotate(h); const z = Math.max(5, k * 0.95); g.fillStyle = c; g.strokeStyle = '#111'; g.lineWidth = 2; g.beginPath(); g.roundRect(-z, -z * 0.65, z * 2, z * 1.3, z * 0.35); g.fill(); g.stroke(); g.restore(); };
    const id = lineAtTime(ln, Math.min(this.pos, ln.time - 0.001)); kart(id.x, id.y, id.h, '#35d873'); kart(me.x, me.y, me.h, '#fff');
    const il = lineAt(ln, s), dl = a.delta[il.i]; $('v-now').textContent = `${sp(lap.v[me.i]).toFixed(0)} ${im ? 'mph' : 'km/h'}, ${dl >= 0 ? '+' : ''}${dl.toFixed(2)} s`;

    const [c, w, h] = this.fit(this.ch), L = 40, R = w - 8, T = 22, B = h - 20, vm = Math.max(...ln.v, ...a.v) * 1.06, px = (i) => L + (R - L) * i / ln.M, py = (v) => B - (B - T) * v / vm;
    c.font = '600 13px Saira, sans-serif'; c.textBaseline = 'middle'; for (const v of [0, 0.5, 1]) { const q = Math.round(sp(vm) * v / 5) * 5, y = py(q / sp(1)); c.strokeStyle = '#34363d'; c.lineWidth = 1; c.beginPath(); c.moveTo(L, y); c.lineTo(R, y); c.stroke(); c.fillStyle = '#b9b4a9'; c.textAlign = 'right'; c.fillText(q, L - 7, y); }
    for (const t of a.turns) { c.fillStyle = this.turn === t ? '#4a4629' : '#24262c'; const p = px(wrap(t.a, ln.M)), q = px(wrap(t.b, ln.M)); if (q > p) c.fillRect(p, T, q - p, B - T); c.fillStyle = '#b9b4a9'; c.textAlign = 'center'; c.fillText(t.n, px(t.apex), B + 11); }
    const ln2 = (v, col, lw) => { c.beginPath(); for (let i = 0; i < ln.M; i++) i ? c.lineTo(px(i), py(v[i])) : c.moveTo(px(i), py(v[i])); c.strokeStyle = col; c.lineWidth = lw; c.lineJoin = 'round'; c.stroke(); }; ln2(ln.v, '#35d873', 2); ln2(a.v, '#fff', 2.2);
    c.textAlign = 'left'; c.fillStyle = '#f4f2ec'; c.fillText(`Speed in ${im ? 'mph' : 'km/h'} by turn`, L, 9); c.strokeStyle = '#f0d312'; c.lineWidth = 2; c.beginPath(); c.moveTo(px(il.i), T); c.lineTo(px(il.i), B); c.stroke();
  }
}
