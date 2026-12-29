// Kart audio, synthesised live. The motor is modelled on a recording of a real electric
// kart: two whine tones 1.4 apart that climb from about 400 to 750 Hz under power, inverter
// tones near 8.6 and 10.6 times the lower one, and a wide band of tyre roar over 1 to 2.5 kHz.
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v));

// How each surface sounds. roll: rolling noise, squeal: tone when sliding, scrub: rough sliding noise.
export const SURF = {
  asphalt: { f: 1500, q: 0.55, roll: 0.2, lowF: 260, low: 0.05, squeal: 0.1, sqF: 1050, scrub: 0.34, scF: 1250, thump: 0 },
  concrete: { f: 720, q: 0.45, roll: 0.09, lowF: 180, low: 0.05, squeal: 0.3, sqF: 1480, scrub: 0.12, scF: 1900, thump: 0 },
  kerb: { f: 980, q: 0.5, roll: 0.24, lowF: 150, low: 0.3, squeal: 0.06, sqF: 950, scrub: 0.3, scF: 900, thump: 1 },
  grass: { f: 3900, q: 0.35, roll: 0.1, lowF: 210, low: 0.42, squeal: 0, sqF: 800, scrub: 0.26, scF: 420, thump: 0.28 },
  wet: { f: 5200, q: 0.4, roll: 0.3, lowF: 300, low: 0.05, squeal: 0, sqF: 900, scrub: 0.12, scF: 3600, thump: 0 },
};

export class Sound {
  constructor() { this.on = true; this.ctx = null; }
  wake() { if (this.ctx) { if (this.ctx.state === 'suspended') this.ctx.resume(); return; } const A = window.AudioContext || window.webkitAudioContext; if (A) this.build(new A()); }
  build(c) {
    this.ctx = c; const G = (v, to) => { const n = c.createGain(); n.gain.value = v; if (to) n.connect(to); return n; }, F = (type, f, q, to) => { const n = c.createBiquadFilter(); n.type = type; n.frequency.value = f; n.Q.value = q; if (to) n.connect(to); return n; };
    const comp = c.createDynamicsCompressor(); comp.threshold.value = -14; comp.ratio.value = 4; comp.connect(c.destination); this.master = G(0.9, comp); this.out = G(0, this.master); this.G = G; this.F = F;
    // Hall echo, used indoors.
    const ir = c.createBuffer(2, c.sampleRate * 1.3, c.sampleRate); for (let ch = 0; ch < 2; ch++) { const d = ir.getChannelData(ch); for (let i = 0; i < d.length; i++) { const t = i / c.sampleRate; d[i] = (Math.random() * 2 - 1) * Math.exp(-t * 4.6) * (t < 0.012 ? 0 : 1); } }
    const cv = c.createConvolver(); cv.buffer = ir; this.wet = G(0, cv); this.out.connect(this.wet); cv.connect(F('lowpass', 3800, 0.5, this.master));
    const nb = (this.nb = c.createBuffer(1, c.sampleRate * 3, c.sampleRate)), d = nb.getChannelData(0); for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
    const src = (to, rate = 1) => { const s = c.createBufferSource(); s.buffer = nb; s.loop = true; s.playbackRate.value = rate; s.connect(to); s.start(0, Math.random() * 2); return s; };
    const wave = (a) => { const r = new Float32Array(a.length + 1), i = new Float32Array(a.length + 1); a.forEach((v, k) => { i[k + 1] = v; }); return c.createPeriodicWave(r, i); };
    const osc = (w, to) => { const o = c.createOscillator(); if (typeof w === 'string') o.type = w; else o.setPeriodicWave(w); o.connect(to); o.start(); return o; };
    this.voice = (to) => { const g = G(0, to), a = osc(wave([1, 0.32, 0.16, 0.05, 0.07]), G(0.62, g)), bg = G(0.5, g), b = osc(wave([1, 0.2, 0.09, 0.05]), bg); return { g, a, b, bg }; };
    this.mo = this.voice(this.out); this.inv = G(0, this.out); this.i1 = osc('sine', G(0.6, this.inv)); this.i2 = osc('sine', G(0.4, this.inv)); this.sub = G(0, this.out); this.s1 = osc('triangle', this.sub);
    // Slight roughness in the whine, from rotor ripple.
    this.rip = osc('sine', (this.ripG = G(0, this.mo.a.detune))); this.ripG.connect(this.mo.b.detune); const wob = G(26, this.mo.a.detune); wob.connect(this.mo.b.detune); src(F('lowpass', 9, 0.5, wob), 0.3);
    this.chain = G(0, this.out); const cf = (this.cf = F('bandpass', 2400, 1.4, this.chain)); src(cf, 1.1);
    // Tyres: rolling band, low rumble, kerb thump, scrub and squeal.
    this.roll = G(0, this.out); this.rf = F('bandpass', 1500, 0.55, this.roll); src(this.rf); this.low = G(0, this.out); this.lf = F('lowpass', 240, 0.7, this.low); src(this.lf, 0.8);
    this.th = G(0, this.out); this.thAM = G(0, this.th); const tf = F('lowpass', 520, 0.8, this.thAM); src(tf, 0.6); this.thO = osc('triangle', G(0.45, this.thAM)); this.thO.frequency.value = 62; this.lfo = osc(wave([0.6, 0.5, 0.35, 0.2]), G(0.8, this.thAM.gain));
    this.scr = G(0, this.out); this.sf = F('bandpass', 1250, 1.6, this.scr); src(this.sf, 1.2); const gr = G(0.5, this.scr.gain); this.grain = G(0, gr); src(F('lowpass', 34, 0.7, this.grain), 0.4);
    this.sq = G(0, this.out); const sbp = (this.sbp = F('bandpass', 1500, 2.2, this.sq)); this.sqs = [1, 1.018, 1.503, 2.03].map((m, i) => ({ m, o: osc(i < 2 ? 'sawtooth' : 'triangle', G([0.4, 0.34, 0.2, 0.12][i], sbp)) })); this.sqFM = G(0); src(F('lowpass', 55, 0.7, this.sqFM), 0.5); for (const q of this.sqs) this.sqFM.connect(q.o.frequency);
    this.wind = G(0, this.out); this.wf = F('bandpass', 420, 0.35, this.wind); src(this.wf, 0.7);
    this.riv = Array.from({ length: 3 }, () => { const p = c.createStereoPanner ? c.createStereoPanner() : G(1); p.connect(this.out); const lp = F('lowpass', 3000, 0.4, p); return { p, lp, ...this.voice(lp) }; });
  }
  // o: v m/s, vmax, load -1..1 (negative is regen), surf, sat slip angle, lock, indoor, rivals [{d, pan, v, load}]
  drive(o) {
    if (!this.ctx) return; const t = this.ctx.currentTime, S = (p, v, k = 0.05) => p.setTargetAtTime(v, t, k), v = Math.abs(o.v), n = clamp(v / 24), s = SURF[o.surf] || SURF.asphalt, m = clamp(v / 14) ** 1.25, ld = Math.abs(o.load), slide = clamp((o.sat - 0.085) * 7) * clamp(v / 3.5), lk = o.lock ? clamp(v / 4) : 0;
    S(this.out.gain, this.on ? 0.85 : 0); S(this.wet.gain, o.indoor ? 0.3 : 0.015, 0.2);
    // Motor pitch is tied to axle speed. Load brings it forward; regen shifts weight to the upper tone.
    const f1 = 95 + v * 28.5, regen = o.load < -0.05; S(this.mo.a.frequency, f1, 0.025); S(this.mo.b.frequency, f1 * 1.4, 0.025); S(this.mo.g.gain, clamp(v / 1.2) * (0.045 + 0.2 * ld + 0.03 * n), 0.04); S(this.mo.bg.gain, regen ? 0.95 : 0.52, 0.05);
    S(this.rip.frequency, 24 + v * 3); S(this.ripG.gain, 5 + ld * 22); S(this.i1.frequency, f1 * 8.6, 0.03); S(this.i2.frequency, f1 * 10.6, 0.03); S(this.inv.gain, clamp(v / 2) * ld * 0.022, 0.05); S(this.s1.frequency, 34 + v * 4.2); S(this.sub.gain, ld * 0.07 * clamp(v / 2 + 0.3)); S(this.chain.gain, 0.02 * n + 0.012 * ld * clamp(v / 3)); S(this.cf.frequency, 1500 + v * 70);
    S(this.rf.frequency, s.f * (0.72 + 0.5 * n)); S(this.rf.Q, s.q); S(this.roll.gain, 1.45 * s.roll * m, 0.03); S(this.lf.frequency, s.lowF); S(this.low.gain, s.low * m * 1.5, 0.03);
    S(this.lfo.frequency, Math.max(0.5, v / 1.1 * 2), 0.03); S(this.th.gain, s.thump * clamp(v / 5) * 1.1, 0.02);
    S(this.sf.frequency, s.scF * (0.85 + 0.35 * n)); S(this.scr.gain, 2.7 * s.scrub * Math.max(slide, lk) * (0.55 + 0.45 * n), 0.03); S(this.grain.gain, s.scrub * Math.max(slide, lk) * 4, 0.03);
    const tone = clamp(slide * 1.35 - 0.3), sq = s.squeal * Math.max(tone, lk * 0.8), pf = s.sqF * (0.88 + 0.2 * slide + 0.12 * n); for (const q of this.sqs) S(q.o.frequency, pf * q.m, 0.05); S(this.sbp.frequency, pf * 1.35); S(this.sqFM.gain, 260 + 420 * slide); S(this.sq.gain, sq * 1.7, 0.045);
    S(this.wind.gain, 0.17 * (v / 24) ** 2, 0.1); S(this.wf.frequency, 300 + v * 22);
    this.riv.forEach((q, i) => { const r = o.rivals?.[i]; if (!r) { S(q.g.gain, 0, 0.1); return; } const g = 0.16 * (0.35 + Math.abs(r.load)) / (1 + (r.d / 4.5) ** 2), f = (95 + Math.abs(r.v) * 28.5) * (1 - clamp(r.app || 0, -20, 20) / 340); S(q.a.frequency, f); S(q.b.frequency, f * 1.4); S(q.g.gain, g * clamp(Math.abs(r.v)), 0.06); S(q.lp.frequency, 5200 / (1 + r.d / 9)); if (q.p.pan) S(q.p.pan, clamp(r.pan, -1, 1) * 0.85); });
  }
  quiet() { if (this.ctx) this.out.gain.setTargetAtTime(0, this.ctx.currentTime, 0.08); }
  // Plastic barrier: a dull knock with a short hollow ring. Hard hits add a slap.
  hit(f) { if (!this.ctx || !this.on || (this.lh && this.ctx.currentTime - this.lh < 0.09)) return; const c = this.ctx, t = (this.lh = c.currentTime), k = clamp(f / 7), b = (type, fr, q, vol, len) => { const s = c.createBufferSource(); s.buffer = this.nb; const g = this.G(0, this.master); g.connect(this.wet); s.connect(this.F(type, fr, q, g)); g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(0.0008, t + len); s.start(t, Math.random()); s.stop(t + len); }; b('lowpass', 210, 1.2, 0.5 + 1.3 * k, 0.2); b('bandpass', 390, 7, 0.5 + k, 0.16); if (k > 0.2) b('bandpass', 1700, 0.8, 0.5 * k, 0.07); }
  beep(hi) { this.tone(hi ? 880 : 440, hi ? 0.5 : 0.16, 0.2); }
  tone(f, len, vol) { if (!this.ctx || !this.on) return; const c = this.ctx, o = c.createOscillator(), g = c.createGain(), t = c.currentTime; o.type = 'triangle'; o.frequency.value = f; g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(0.001, t + len); o.connect(g); g.connect(this.master); o.start(); o.stop(t + len); }
}
