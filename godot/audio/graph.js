// Web Audio back end. One graph, built once; every frame the game writes one block of floats.
// Per wheel: rolling texture, carcass resonance, scrub, squeal, kerb ridges and grit.
(function (root) {
  const S = 14, WHEELS = 4, BED = 0.34;
  function build(c, dest) {
    const G = (v, to) => { const n = c.createGain(); n.gain.value = v; if (to) n.connect(to); return n; };
    const F = (type, f, q, to, g) => { const n = c.createBiquadFilter(); n.type = type; n.frequency.value = f; n.Q.value = q; if (g) n.gain.value = g; if (to) n.connect(to); return n; };
    const comp = c.createDynamicsCompressor(); comp.threshold.value = -13; comp.ratio.value = 4; comp.attack.value = 0.004; comp.connect(dest || c.destination);
    // Driver's view: a light veil, as through a helmet. Other cameras hear the mix open.
    const veil = F('lowpass', 20000, 0.5, F('lowpass', 20000, 0.5, G(1.8, comp))), veil2 = F('lowpass', 20000, 0.5, veil), shell = veil2;
    const master = G(0, shell), dry = G(1, master), sr = c.sampleRate;
    const buf = (sec, fn, ch = 1) => { const b = c.createBuffer(ch, Math.floor(sr * sec), sr); for (let q = 0; q < ch; q++) fn(b.getChannelData(q)); return b; };
    // Hall response: early slaps off the barriers, then a short tail. Longer ones hold on to engine tones and ring.
    const ir = buf(0.6, (d) => { for (let i = 0; i < d.length; i++) { const t = i / sr; d[i] = (Math.random() * 2 - 1) * Math.exp(-t * 12) * (t < 0.014 ? 0 : 0.55); } for (const t of [0.017, 0.029, 0.043, 0.061]) d[Math.floor((t + Math.random() * 0.004) * sr)] += 0.8; }, 2);
    const cv = c.createConvolver(); cv.buffer = ir; const send = G(0.3, cv); dry.connect(send); cv.connect(F('lowpass', 4200, 0.4, master));
    const loop = (b, to, rate = 1, off = Math.random() * 1.5) => { const s = c.createBufferSource(); s.buffer = b; s.loop = true; s.playbackRate.value = rate; s.connect(to); s.start(0, off); return s; };
    const white = buf(3, (d) => { for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1; });
    const pink = buf(4, (d) => { let a = 0, b = 0, e = 0; for (let i = 0; i < d.length; i++) { const w = Math.random() * 2 - 1; a = 0.99765 * a + w * 0.099; b = 0.963 * b + w * 0.2965; e = 0.57 * e + w * 1.0527; d[i] = (a + b + e + w * 0.1848) * 0.2; } });
    const brown = buf(4, (d) => { let a = 0; for (let i = 0; i < d.length; i++) { a = (a + (Math.random() * 2 - 1) * 0.05) / 1.012; d[i] = a * 3.4; } });
    // Grit: thousands of tiny separate clicks.
    const grit = buf(2.5, (d) => { for (let n = 0; n < 1500; n++) { const p = Math.floor(Math.random() * (d.length - 90)), a = Math.random() ** 3, l = 8 + Math.random() * 50; for (let i = 0; i < l; i++) d[p + i] += a * (Math.random() * 2 - 1) * Math.exp(-i / l * 5); } });
    const wave = (a) => { const r = new Float32Array(a.length + 1), m = new Float32Array(a.length + 1); a.forEach((v, k) => { m[k + 1] = v; }); return c.createPeriodicWave(r, m); };
    const osc = (w, to, f = 100) => { const o = c.createOscillator(); if (typeof w === 'string') o.type = w; else o.setPeriodicWave(w); o.frequency.value = f; o.connect(to); o.start(); return o; };
    const pan = (p) => { const n = c.createStereoPanner ? c.createStereoPanner() : G(1); if (n.pan) n.pan.value = p; n.connect(dry); return n; };
    const pulse = c.createPeriodicWave(new Float32Array([0, 1, 0.9, 0.75, 0.6, 0.45, 0.3, 0.2]), new Float32Array(8), { disableNormalization: false });

    const wheels = [-0.55, 0.55, -0.7, 0.7].map((p, i) => {
      const out = pan(p), body = F('peaking', 210, 1.5, out, 0), w = {};
      w.body = body; w.roll = G(0, body); w.rf = F('bandpass', 900, 0.7, w.roll); loop(pink, w.rf, 1 + i * 0.03);
      w.rum = G(0, body); loop(brown, F('lowpass', 190, 0.6, w.rum), 0.9 + i * 0.05);
      w.cav = G(0, out); w.cf = F('bandpass', 210, 2.5, w.cav); loop(brown, w.cf, 1.2 + i * 0.07);
      w.scr = G(0, body); w.sf = F('bandpass', 2800, 1.1, w.scr); loop(pink, w.sf, 1 + i * 0.04);
      w.sq = G(0, out); w.sb = F('bandpass', 1200, 8, w.sq); w.o = [[1, 'triangle', 0.9], [1.011, 'sine', 0.6], [2.02, 'sine', 0.16]].map(([m, t, g]) => ({ m, o: osc(t, G(g, w.sb), 1200) }));
      w.fm = G(18); loop(white, F('lowpass', 38, 0.6, w.fm), 0.4); for (const q of w.o) w.fm.connect(q.o.frequency); const rough = G(0.35, w.sq.gain); w.ra = G(0, rough); loop(white, F('lowpass', 70, 0.6, w.ra), 0.35);
      w.kb = G(0, body); w.ka = G(0, w.kb); loop(pink, F('bandpass', 640, 0.6, w.ka), 0.9); w.kt = G(0, w.ka); w.ko = osc(pulse, w.ka.gain, 40); w.kl = osc(pulse, G(0.55, w.kb), 40);
      w.cr = G(0, out); loop(grit, F('highpass', 2600, 0.6, w.cr), 1 + i * 0.06); return w;
    });

    // Wash of tread, chain and air: even power in every octave, as in the recording. It follows the tyres' own rolling sound.
    const bed = G(0, dry); loop(pink, F('highpass', 330, 0.5, F('lowpass', 9500, 0.5, bed)), 1); const bedR = G(0, pan(0.6)); loop(pink, F('highpass', 500, 0.5, bedR), 1.13);
    // Electric motor, from the recording: one tone that is never quite still (about 20 Hz wide), overtones at 2, 4 and 5 times,
    // a second tone 1.45 times higher that comes in under hard drive at low speed, and a little gear whirr.
    
    const mo = {}, mbus = pan(0.25); mo.g = G(0, mbus); mo.a = osc(wave([1, 0.22, 0.05, 0.125, 0.125]), G(0.62, mo.g)); mo.bg = G(0.5, mo.g); mo.b = osc(wave([1, 0.2, 0.09, 0.05]), mo.bg); const wob = G(900, mo.a.detune); wob.connect(mo.b.detune); loop(white, F('lowpass', 34, 0.5, wob), 0.3);
    mo.am = G(5, mo.g.gain); mo.amd = G(0, mo.am); loop(white, F('lowpass', 24, 0.5, mo.amd), 0.35);
    mo.wg = G(0, mbus); mo.wa = G(0.75, mo.wg); mo.w1 = F('bandpass', 300, 1.3, mo.wa); mo.w2 = F('bandpass', 700, 1.0, G(0.7, mo.wa)); loop(pink, mo.w1, 1.1); loop(pink, mo.w2, 0.85); mo.wt = G(0, mo.wa.gain); loop(white, F('lowpass', 60, 0.5, mo.wt), 0.5);
    mo.rg = G(0, mo.a.detune); mo.rg.connect(mo.b.detune); mo.r = osc('sine', mo.rg, 30); mo.ig = G(0, mbus); mo.i1 = osc('sine', G(0.6, mo.ig)); mo.i2 = osc('sine', G(0.4, mo.ig)); mo.sg = G(0, mbus); mo.s = osc('triangle', mo.sg);
    // Two-stroke: one bang per turn into a tuned pipe, which brightens as it comes on the pipe.
    const en = {}, sat = c.createWaveShaper(), cu = new Float32Array(1024); for (let i = 0; i < 1024; i++) { const x = i / 512 - 1; cu[i] = Math.tanh(2.6 * x + 0.35) - Math.tanh(0.35); } sat.curve = cu;
    en.g = G(0, mbus); en.lp = F('lowpass', 2500, 0.7, en.g); en.p2 = F('peaking', 1450, 0.9, en.lp, 3); en.p1 = F('peaking', 520, 0.7, en.p2, 3); sat.connect(en.p1); const pre = G(1, sat), bang = wave([1, 0.82, 0.66, 0.58, 0.44, 0.38, 0.3, 0.26, 0.2, 0.17, 0.14, 0.12, 0.1, 0.08]);
    en.o = osc(bang, G(0.5, pre)); en.h = osc(wave([1, 0.4, 0.5, 0.2]), G(0.16, pre)); en.jit = G(0, en.o.detune); en.jit.connect(en.h.detune); loop(white, F('lowpass', 45, 0.5, en.jit), 0.5); en.brk = G(0, pre.gain); loop(white, F('lowpass', 70, 0.5, en.brk), 0.4); en.blat = G(0, pre); en.am = G(0, en.blat); loop(pink, F('bandpass', 900, 0.5, en.am), 1.3); en.amo = osc(pulse, en.am.gain); en.ring = G(0, mbus); en.rf = F('bandpass', 5200, 3, en.ring); loop(white, en.rf, 1);
    const chain = G(0, mbus), cf = F('bandpass', 2400, 1.4, chain); loop(white, cf, 1.1); const wind = G(0, master), wf = F('bandpass', 420, 0.35, wind); loop(pink, wf, 0.7);
    // Contact sounds, as in kart_collision_audio.gd: a scrape voice for each kart, knocks made as they happen, and the motors
    // of the three nearest rivals.
    const place = (to) => { const n = c.createStereoPanner ? c.createStereoPanner() : G(1); n.connect(to); return n; };
    const scr = [], rv = [];
    const scrapeVoice = () => { const v = { p: place(dry) }; v.g = G(0, v.p); v.am = G(0.75, v.g); v.f = F('bandpass', 620, 4.5, v.am); loop(white, v.f, 1); v.lfo = osc('sine', G(0.25, v.am.gain), 32); return v; };
    const rivalVoice = () => { const v = { p: place(dry) }; v.g = G(0, v.p); v.o = osc(wave([1, 0.22, 0.05, 0.125, 0.125]), G(0.10, v.g), 320); wob.connect(v.o.detune); v.n = F('bandpass', 900, 0.5, G(0.5, v.g)); loop(pink, v.n, 1.05); return v; };

    const set = (p, v, t, k) => p.setTargetAtTime(Number.isFinite(v) ? v : 0, t, k);
    const api = {
      ctx: c, master, wheels,
      // a: Float32Array. 4 x 14 wheel values, then the globals listed in kart_audio.gd.
      write(a) {
        const t = c.currentTime;
        for (let i = 0; i < WHEELS; i++) {
          const w = wheels[i], o = i * S, k = 0.018, near = i < 2 ? 1 : 0.92;
          set(w.roll.gain, a[o] * near * 3.0, t, k); set(w.rf.frequency, a[o + 1], t, 0.04); w.rf.Q.value = a[o + 2]; set(w.rum.gain, a[o + 3] * 0.8, t, k);
          set(w.cav.gain, a[o + 4] * 0.45, t, k); set(w.cf.frequency, a[o + 5], t, 0.05); set(w.body.frequency, a[o + 5], t, 0.05); set(w.body.gain, Math.min(4, a[o + 4] * 7), t, 0.05);
          set(w.scr.gain, a[o + 6] * near * 5.0, t, k); set(w.sf.frequency, a[o + 7], t, 0.05);
          set(w.sq.gain, a[o + 8] * 0.24, t, k); set(w.ra.gain, a[o + 8] * 6, t, k); for (const q of w.o) set(q.o.frequency, a[o + 9] * q.m, t, 0.03); set(w.sb.frequency, a[o + 9], t, 0.03); w.sb.Q.value = a[o + 10]; set(w.fm.gain, a[o + 9] * 0.12, t, 0.1);
          set(w.kb.gain, a[o + 11], t, 0.012); if (a[o + 12] > 0.5) { set(w.ko.frequency, a[o + 12], t, 0.015); set(w.kl.frequency, a[o + 12], t, 0.015); }
          set(w.cr.gain, a[o + 13] * 0.9, t, k);
        }
        const o = WHEELS * S, kind = a[o], f = a[o + 1], ld = a[o + 2], v = a[o + 3], th = a[o + 4], al = Math.abs(ld), n = Math.min(1, v / 24), mv = Math.min(1, v / 1.2);
        set(master.gain, a[o + 5] * 0.95, t, 0.05); { const hd = a[o + 7] > 0.5; set(veil.frequency, hd ? 3400 : 20000, t, 0.08); set(veil2.frequency, hd ? 6000 : 20000, t, 0.08); let ro = 0; for (let i = 0; i < WHEELS; i++) ro += a[i * S]; ro = Math.sqrt(ro); set(bed.gain, ro * BED, t, 0.05); set(bedR.gain, ro * BED * 0.5, t, 0.05); } set(send.gain, a[o + 6], t, 0.15);
        if (kind < 0.5) {
          const f1 = f; set(mo.a.frequency, f1, t, 0.02); set(mo.b.frequency, f1 * 1.45, t, 0.02); { const lv = mv * (0.030 + 0.075 * al) * (1 + 0.25 * n); set(mo.g.gain, lv, t, 0.03); set(mo.amd.gain, lv * 2, t, 0.05); } set(mo.wg.gain, mv * (0.03 + 0.16 * al), t, 0.04); set(mo.w1.frequency, f1 * 1.15, t, 0.03); set(mo.w2.frequency, f1 * 2.3, t, 0.03); set(mo.wt.gain, 7, t, 0.1); set(mo.bg.gain, 0.10 + 0.85 * al * Math.exp(-v / 7), t, 0.05); set(mo.r.frequency, 24 + v * 3, t, 0.05); set(mo.rg.gain, 5 + al * 22, t, 0.05);
          set(mo.i1.frequency, f1 * 3.6, t, 0.03); set(mo.i2.frequency, f1 * 4.4, t, 0.03); set(mo.ig.gain, mv * al * 0.02, t, 0.04); set(mo.s.frequency, 34 + v * 4.2, t, 0.05); set(mo.sg.gain, al * 0.012 * Math.min(1, v / 2 + 0.3), t, 0.05); set(en.g.gain, 0, t, 0.03); set(en.ring.gain, 0, t, 0.03);
        } else {
          const hz = Math.max(20, f / 60), pipe = Math.max(0, Math.min(1, (f - 6800) / 2600)), up = Math.min(1, f / 14000); set(mo.g.gain, 0, t, 0.03); set(mo.amd.gain, 0, t, 0.03); set(mo.wg.gain, 0, t, 0.03); set(mo.ig.gain, 0, t, 0.03); set(mo.sg.gain, 0, t, 0.03);
          set(en.o.frequency, hz, t, 0.012); set(en.h.frequency, hz * 0.5, t, 0.012); set(en.amo.frequency, hz, t, 0.012); set(en.jit.gain, 900 + 1100 * (1 - up) + (1 - th) * 500, t, 0.05); set(en.brk.gain, 9, t, 0.05);
          set(en.g.gain, 0.036 + 0.085 * th + 0.033 * up, t, 0.025); set(en.lp.frequency, 900 + 2600 * up + (1300 + 3200 * pipe) * th, t, 0.03); set(en.p1.frequency, 380 + 330 * up, t, 0.04); set(en.p2.frequency, 1150 + 1100 * pipe, t, 0.04); set(en.p2.gain, 2 + 3 * pipe * th, t, 0.04); set(en.blat.gain, 1.6 + 1.8 * th, t, 0.03); set(en.ring.gain, 0.012 * up + 0.01 * th * pipe, t, 0.04);
        }
        set(chain.gain, 0.018 * n + 0.012 * al * Math.min(1, v / 3), t, 0.04); set(cf.frequency, 1500 + v * 70, t, 0.05); set(wind.gain, 0.035 * (v / 24) ** 2, t, 0.1); set(wf.frequency, 130 + v * 7, t, 0.1);
       
      },
      knock(amp, pitch, pan) {
        if (amp < 0.01) return; const t = c.currentTime, out = place(dry), g = G(amp * 0.85, out); if (out.pan) out.pan.value = pan; g.gain.setTargetAtTime(0, t, 0.045);
        for (const [f0, f1, v] of [[135, 52, 0.75], [290, 160, 0.25]]) { const o = c.createOscillator(); o.frequency.setValueAtTime(f0 * pitch, t); o.frequency.setTargetAtTime(f1 * pitch, t, 0.045); o.connect(G(v, g)); o.start(t); o.stop(t + 0.4); if (v < 0.5) o.onended = () => out.disconnect(); }
      },
      scrape(i, speed, pitch, near, pan) {
        if (speed <= 0.25 && !scr[i]) return; const v = scr[i] || (scr[i] = scrapeVoice()), t = c.currentTime, n = Math.min(1, speed / 14);
        set(v.g.gain, speed > 0.25 ? n * 1.6 * near : 0, t, 0.02); set(v.f.frequency, (620 + 1230 * n) * pitch, t, 0.03); set(v.lfo.frequency, 32 + 26 * n, t, 0.05); if (v.p.pan) set(v.p.pan, pan, t, 0.05);
      },
      rival(i, hz, load, near, pan) {
        if (near < 0.005 && !rv[i]) return; const v = rv[i] || (rv[i] = rivalVoice()), t = c.currentTime;
        set(v.g.gain, near * (0.35 + 0.65 * load), t, 0.06); set(v.o.frequency, hz, t, 0.04); set(v.n.frequency, 700 + hz, t, 0.08); if (v.p.pan) set(v.p.pan, pan, t, 0.06);
      },
      chime() { for (const [f, at] of [[880, 0], [660, 0.17]]) { const o = c.createOscillator(), t = c.currentTime + at, g = G(0, comp); o.type = 'triangle'; o.frequency.value = f; g.gain.setValueAtTime(0, t); g.gain.linearRampToValueAtTime(0.17, t + 0.012); g.gain.setTargetAtTime(0, t + 0.05, 0.10); o.connect(g); o.start(t); o.stop(t + 0.7); } },
      beep(f, len) { const o = c.createOscillator(), g = G(0.18, comp), t = c.currentTime; o.type = 'triangle'; o.frequency.value = f; g.gain.setValueAtTime(0.18, t); g.gain.exponentialRampToValueAtTime(0.001, t + len); o.connect(g); o.start(); o.stop(t + len); },
    };
    return api;
  }
  let live = null, fbuf = new Float32Array(72);
  root.KartAudio = {
    build,
    wake() { const A = root.AudioContext || root.webkitAudioContext; if (!A) return; if (!live) live = build(new A({ latencyHint: 'interactive' })); if (live.ctx.state !== 'running') live.ctx.resume(); },
    put(o, a, b, c, d, e, f, g, h) { fbuf[o] = a; fbuf[o + 1] = b; fbuf[o + 2] = c; fbuf[o + 3] = d; fbuf[o + 4] = e; fbuf[o + 5] = f; fbuf[o + 6] = g; fbuf[o + 7] = h; },
    flush() { if (live) live.write(fbuf); }, data: fbuf,
    beep(f, l) { if (live) live.beep(f, l); }, chime() { if (live) live.chime(); }, knock(a, p, x) { if (live) live.knock(a, p, x); },
    scrape(i, s, p, n, x) { if (live) live.scrape(i, s, p, n, x); }, rival(i, h, l, n, x) { if (live) live.rival(i, h, l, n, x); },
    state() { return live ? live.ctx.state : 'none'; },
  };
  if (!root.__kartWake) { root.__kartWake = true; for (const e of ['pointerdown', 'pointerup', 'touchend', 'keydown']) root.addEventListener(e, () => root.KartAudio.wake(), { capture: true, passive: true }); root.document && document.addEventListener('visibilitychange', () => { if (live) document.hidden ? live.ctx.suspend() : live.ctx.resume(); }); }
})(typeof window !== 'undefined' ? window : globalThis);
