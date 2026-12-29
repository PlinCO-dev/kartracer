// Electric karts whine rather than roar: two detuned voices follow wheel speed,
// filtered noise makes the tyres squeal and the air rush.
export class Sound {
  constructor() { this.on = true; this.ctx = null; }
  wake() {
    if (this.ctx) { if (this.ctx.state === 'suspended') this.ctx.resume(); return; }
    const A = window.AudioContext || window.webkitAudioContext; if (!A) return;
    const c = (this.ctx = new A()), out = (this.out = c.createGain()); out.gain.value = 0; out.connect(c.destination);
    const g = (v, to) => { const n = c.createGain(); n.gain.value = v; n.connect(to); return n; };
    this.mg = g(0, out); const lp = c.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = 2600; lp.connect(this.mg);
    this.o1 = c.createOscillator(); this.o1.type = 'sawtooth'; this.o2 = c.createOscillator(); this.o2.type = 'triangle'; this.o1.connect(g(0.22, lp)); this.o2.connect(g(0.5, lp)); this.o1.start(); this.o2.start();
    const b = c.createBuffer(1, c.sampleRate * 2, c.sampleRate), d = b.getChannelData(0); for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
    const noise = (type, f, q) => { const s = c.createBufferSource(); s.buffer = b; s.loop = true; const fl = c.createBiquadFilter(); fl.type = type; fl.frequency.value = f; fl.Q.value = q; const v = g(0, out); s.connect(fl); fl.connect(v); s.start(); return { fl, v }; };
    this.sq = noise('bandpass', 1150, 9); this.wd = noise('lowpass', 420, 0.4);
  }
  drive(v, vmax, load, slip) {
    if (!this.ctx) return; const t = this.ctx.currentTime, f = 90 + v * 62;
    this.out.gain.setTargetAtTime(this.on ? 0.5 : 0, t, 0.05);
    this.o1.frequency.setTargetAtTime(f, t, 0.03); this.o2.frequency.setTargetAtTime(f * 2.51, t, 0.03);
    this.mg.gain.setTargetAtTime(0.02 + 0.1 * Math.min(1, v / vmax) + 0.07 * Math.abs(load), t, 0.05);
    const s = Math.max(0, Math.min(1, (slip - 0.14) * 4)); this.sq.v.gain.setTargetAtTime(s * 0.32, t, 0.04); this.sq.fl.frequency.setTargetAtTime(900 + 500 * s, t, 0.08); this.wd.v.gain.setTargetAtTime(0.16 * (v / 20) ** 2, t, 0.1);
  }
  quiet() { if (this.ctx) this.out.gain.setTargetAtTime(0, this.ctx.currentTime, 0.08); }
  hit(f) { this.tone(70, 0.16, Math.min(0.5, f * 0.12), 'square'); }
  beep(hi) { this.tone(hi ? 880 : 440, hi ? 0.5 : 0.16, 0.22, 'triangle'); }
  tone(f, len, vol, type) { if (!this.ctx || !this.on) return; const c = this.ctx, o = c.createOscillator(), g = c.createGain(), t = c.currentTime; o.type = type; o.frequency.setValueAtTime(f, t); if (type === 'square') o.frequency.exponentialRampToValueAtTime(f * 0.5, t + len); g.gain.setValueAtTime(vol, t); g.gain.exponentialRampToValueAtTime(0.001, t + len); o.connect(g); g.connect(c.destination); o.start(); o.stop(t + len); }
}
