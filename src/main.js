// Start-up, screens, input, cameras and the head-up display.
import * as T from '../vendor/three.module.min.js';
import { PRESETS, buildTrack, cleanTrack, encodeTrack, trackHash, at } from './track.js';
import { KARTS, AGES, kartById, ageById } from './physics.js';
import { Venue } from './venue.js';
import { buildKart } from './kartmodel.js';
import { Session, COLORS, HELMETS, LEVELS, makeField } from './session.js';
import { Net, LS } from './net.js';
import { Online, MODES, cleanRacer } from './online.js';
import { Builder, drawTrack } from './builder.js';
import { Review } from './review.js';
import { Sound } from './engine-sound.js';
import { loadTextures } from './tex.js';
import { sky } from './outdoor.js';

const $ = (id) => document.getElementById(id), el = (t, o = {}, ...k) => { const e = Object.assign(document.createElement(t), o); e.append(...k); return e; };
const fmt = (t) => (t >= 60 ? Math.floor(t / 60) + ':' + (t % 60).toFixed(2).padStart(5, '0') : t.toFixed(2));
const calm = matchMedia('(prefers-reduced-motion: reduce)');

class App {
  constructor() {
    this.me = { id: Math.random().toString(36).slice(2, 12), name: 'Racer', num: '51', age: 'adult', kart: 'pro', color: COLORS[0], helmet: HELMETS[0], ...LS.get('me', {}) }; LS.set('me', this.me);
    this.set = { units: /-US|-GB/.test(navigator.language) ? 'mph' : 'kmh', auto: 0, sound: 1, gfx: 'auto', cam: 0, assist: null, ...LS.get('set', {}) };
    this.pick = { track: 'parkland', laps: 3, bots: 5, level: 'medium', ghost: 'best', ...LS.get('pick', {}) };
    if (!LS.get('v2', 0)) { LS.set('v2', 1); this.pick.track = 'parkland'; this.pick.laps = 3; if (!['cadet', 'junior'].includes(this.me.age)) this.me.kart = 'pro'; LS.set('pick', this.pick); LS.set('me', this.me); LS.set('draft', null); }
    this.low = this.set.gfx === 'low' || (this.set.gfx === 'auto' && (navigator.hardwareConcurrency || 4) < 4); this.sound = new Sound(); this.sound.on = !!this.set.sound; this.net = new Net(); this.shared = [];
    this.gl(); this.online = new Online(this); this.builder = new Builder(this); this.review = new Review(this); this.inp = { steer: 0, thr: 0, brk: 0, hand: false }; this.keys = new Set(); this.tch = { steer: 0, go: 0, brk: 0, hand: 0 };
    this.input(); this.wire(); this.show('home'); this.attract(); $('loading').hidden = true; this.last = performance.now(); requestAnimationFrame((t) => this.loop(t));
    this.net.ready.then(async () => { this.shared = await this.loadShared(); const m = location.hash.match(/^#join-([a-z0-9]{4,8})$/i); if (m && this.screen === 'home') { this.show('online'); $('o-code').value = m[1].toUpperCase(); } });
    if (!window.claude?.use && /^https?:$/.test(location.protocol)) { document.head.append(el('link', { rel: 'manifest', href: 'manifest.webmanifest' })); navigator.serviceWorker?.register('sw.js').catch(() => {}); }
    window.claude?.hot?.snapshot?.(() => ({}));
  }
  gl() {
    const r = (this.r = new T.WebGLRenderer({ canvas: $('gl'), antialias: !this.low, powerPreference: 'high-performance' })); this.dpr = Math.min(devicePixelRatio || 1, this.low ? 1 : this.set.gfx === 'high' ? 2 : 1.6); r.setPixelRatio(this.dpr);
    r.toneMapping = T.ACESFilmicToneMapping; r.shadowMap.enabled = !this.low; r.shadowMap.type = T.PCFSoftShadowMap;
    this.scene = new T.Scene(); this.cam = new T.PerspectiveCamera(70, 1, 0.06, 1400); this.sky = sky(); this.scene.add(this.sky);
    this.hemi = new T.HemisphereLight('#fff', '#777', 1); this.sun = new T.DirectionalLight('#fff', 1); this.sunDir = new T.Vector3(); const c = this.sun.shadow; this.sun.castShadow = !this.low; c.mapSize.setScalar(matchMedia('(pointer: coarse)').matches ? 1024 : 2048); c.bias = -0.0004; c.normalBias = 0.025; c.camera.near = 1; c.camera.far = 170; this.scene.add(this.hemi, this.sun, this.sun.target);
    // Reflections: the sky outdoors, rows of strip lights indoors.
    const pm = new T.PMREMGenerator(r), hall = new T.Scene(), bx = (w, h, d, x, y, z, col, k = 1) => { const m = new T.Mesh(new T.BoxGeometry(w, h, d), new T.MeshBasicMaterial({ color: new T.Color(col).multiplyScalar(k), side: T.DoubleSide })); m.position.set(x, y, z); hall.add(m); }; bx(40, 12, 40, 0, 2, 0, '#5d5148', 0.55); bx(39, 5, 39, 0, 2, 0, '#7a2226', 0.5); for (let i = -2; i < 3; i++) for (let j = -2; j < 3; j++) bx(2.6, 0.1, 0.7, i * 7, 6.5, j * 7, '#fff6ea', 13);
    const out = new T.Scene(); out.add(sky()); this.envs = { in: pm.fromScene(hall, 0.02, 0.1, 100).texture, out: pm.fromScene(out, 0.02, 1, 1000).texture }; pm.dispose();
    this.venue = new Venue(); this.dyn = new T.Group(); this.scene.add(this.venue.group, this.dyn);
    const fit = () => { const w = innerWidth, h = innerHeight; r.setSize(w, h, false); this.cam.aspect = w / h; this.cam.updateProjectionMatrix(); this.W = w; this.H = h; }; addEventListener('resize', fit); fit();
  }
  light() {
    const o = this.venue.env === 'out', S = this.scene; this.sky.visible = o; S.background = new T.Color(o ? '#a9c6da' : '#0d0d10'); S.fog = new T.Fog(o ? '#b4ccd8' : '#1a181b', o ? 110 : 45, o ? 620 : 210); S.environment = this.envs[o ? 'out' : 'in']; this.r.toneMappingExposure = o ? 0.92 : 1.2;
    this.sunDir.set(...(o ? [-0.42, 0.62, -0.5] : [0.25, 1, 0.18])).normalize(); this.sun.color.set(o ? '#fff0d4' : '#fff4e4'); this.sun.intensity = o ? 3.9 : 1.5; this.hemi.color.set(o ? '#b9d6f7' : '#f3f3f6'); this.hemi.groundColor.set(o ? '#5e6a38' : '#8f8375'); this.hemi.intensity = o ? 0.55 : 1.6; this.far = S.fog.far; this.near = S.fog.near;
  }
  // Keep the shadow map tight around what the camera is looking at.
  shade(x, y, r) { const c = this.sun.shadow.camera, st = r * 2 / 2048 * 8; x = Math.round(x / st) * st; y = Math.round(y / st) * st; this.sun.target.position.set(x, 0, y); this.sun.position.copy(this.sunDir).multiplyScalar(80).add(this.sun.target.position); if (c.right !== r) { c.left = c.bottom = -r; c.right = c.top = r; c.updateProjectionMatrix(); } }
  // ---- tracks
  tracks() { const mine = LS.get('tracks', []).map(cleanTrack).filter(Boolean); return [...PRESETS, ...mine, ...this.shared.filter((s) => !mine.some((m) => m.id === s.id))]; }
  trackById(id) { return this.tracks().find((t) => t.id === id) || PRESETS[0]; }
  saveTrack(t) { const a = LS.get('tracks', []).filter((q) => q.id !== t.id); a.unshift(t); LS.set('tracks', a.slice(0, 40)); this.setPick('track', t.id); }
  async loadShared() { const J = (s) => (typeof s === 'string' ? JSON.parse(s) : s); return (await this.net.list('tracks')).map((t) => { try { const c = cleanTrack({ ...t, pts: J(t.pts), props: J(t.props) }); return c && !buildTrack(c).problems.length ? { ...c, note: 'Shared by ' + (c.by || 'a racer') } : null; } catch { return null; } }).filter(Boolean); }
  setPick(k, v) { this.pick[k] = v; LS.set('pick', this.pick); }
  assistLevel() { return this.set.assist ?? (this.me.age === 'cadet' ? 2 : this.me.age === 'junior' ? 1 : 0); }

  // ---- screens
  show(n) {
    for (const s of document.querySelectorAll('.screen')) s.hidden = s.id !== n; this.screen = n; $('hud').hidden = n !== 'drive'; $('pause').hidden = $('results').hidden = true; this.paused = false; document.body.classList.toggle('driving', n === 'drive'); if (n !== 'review') this.review.close(); document.body.classList.toggle('touch', matchMedia('(pointer: coarse)').matches || !!this.touched);
    if (n === 'home') { this.sound.quiet(); } if (n === 'garage') this.garage(); if (n === 'online') this.lobbyList(); if (n === 'setup') { this.setupUI(); for (const q of ['s-tracks', 's-karts']) { const e = $(q).querySelector('[aria-selected=true]'); if (e) $(q).scrollLeft = e.offsetLeft - $(q).offsetLeft - 40; } }
  }
  back() {
    const s = this.screen; if (s === 'review') return this.reviewBack ? this.reviewBack() : this.show('home');
    if (s === 'room') { this.online.leave(); return this.show('online'); } if (s === 'setup' && this.setup === 'online') return this.show('online'); if (s === 'garage') { this.stage?.dispose(); this.stage = null; if (this.garageBack) return this.show(this.garageBack); this.attract(); }
    this.show('home'); if (!this.session?.o.attract) this.attract();
  }
  wire() {
    document.querySelectorAll('[data-back]').forEach((b) => b.addEventListener('click', () => this.back()));
    document.querySelectorAll('[data-go]').forEach((b) => b.addEventListener('click', () => { this.sound.wake(); const g = b.dataset.go; if (g === 'builder') { this.show('builder'); this.fromList(); this.builder.open(LS.get('draft', null) || this.trackById(this.pick.track)); } else if (['garage', 'online'].includes(g)) this.show(g); else { this.setup = g; this.show('setup'); } }));
    $('b-from').addEventListener('change', (e) => { const v = e.target.value; if (!v) return; this.builder.load(v === '_blank' ? { id: 'custom', name: 'Untitled', w: 7.5, f: 0.5, pts: [[26, 16, 10], [26, -16, 10], [-26, -16, 10], [-26, 16, 10]], props: [], env: 'out' } : this.trackById(v), true); });
    $('s-go').addEventListener('click', () => this.setupGo()); $('o-join').addEventListener('click', () => this.joinCode($('o-code').value)); $('o-code').addEventListener('keydown', (e) => e.key === 'Enter' && this.joinCode(e.target.value)); $('o-new').addEventListener('click', () => { if (this.net.kind === 'off') return this.toast(this.net.note || 'Still connecting. Try again in a moment.'); this.setup = 'online'; this.show('setup'); });
    $('r-go').addEventListener('click', () => { this.sound.wake(); if (this.online.host) this.online.go(); else { this.online.setReady(!this.online.ready); this.roomChanged(true); } });
    $('r-copy').addEventListener('click', () => { const c = this.online.code, s = this.net.kind === 'server' ? `Race me on Kartracer: ${location.origin}/#join-${c.toLowerCase()}` : `Race me on Kartracer. Lobby code: ${c}`; navigator.clipboard?.writeText(s).then(() => this.toast('Invite copied.'), () => this.toast('Lobby code: ' + c)); });
    $('pause').addEventListener('click', (e) => { const p = e.target.dataset?.p; if (!p) return; const s = this.session; if (p === 'resume') this.pause(false); if (p === 'reset') { s.reset(); this.pause(false); } if (p === 'restart') this.again(); if (p === 'line') { s.showLine = !s.showLine; LS.set('line', s.showLine); this.pauseUI(); } if (p === 'review') this.openReview(() => { this.show('drive'); this.pause(true); }); if (p === 'quit') this.quit(); });
    $('e-again').addEventListener('click', () => this.again()); $('e-quit').addEventListener('click', () => this.quit()); $('e-review').addEventListener('click', () => this.openReview(() => { this.show('drive'); $('results').hidden = false; }));
    $('h-cam').addEventListener('click', () => this.nextCam()); $('h-pause').addEventListener('click', () => this.pause(true)); document.addEventListener('visibilitychange', () => { if (document.hidden) { this.keys.clear(); if (this.screen === 'drive' && !this.session?.o.online) this.pause(true); this.sound.quiet(); } });
    const c = el('canvas', { width: 256, height: 110 }), g = c.getContext('2d'); for (let i = 0; i < 90; i++) { g.fillStyle = `rgba(0,0,0,${0.02 + Math.random() * 0.09})`; g.fillRect(Math.random() * 200, 80 + (Math.random() + Math.random()) * 14, 20 + Math.random() * 90, 1 + Math.random() * 2); } document.documentElement.style.setProperty('--scuff', `url(${c.toDataURL()})`);
    const name = $('g-name'); name.addEventListener('input', () => { this.me.name = name.value.trim().slice(0, 14) || 'Racer'; LS.set('me', this.me); }); $('g-num').addEventListener('input', (e) => { this.me.num = e.target.value = e.target.value.replace(/\D/g, '').slice(0, 2); if (this.me.num) { LS.set('me', this.me); this.stageKart(); } });
    for (const [id, k] of [['g-units', 'units'], ['g-auto', 'auto'], ['g-sound', 'sound'], ['g-gfx', 'gfx']]) $(id).addEventListener('change', (e) => { this.set[k] = /^\d$/.test(e.target.value) ? +e.target.value : e.target.value; LS.set('set', this.set); this.sound.on = !!this.set.sound; if (k === 'gfx') { this.low = this.set.gfx === 'low'; this.dpr = Math.min(devicePixelRatio || 1, this.low ? 1 : this.set.gfx === 'high' ? 2 : 1.6); this.r.setPixelRatio(this.dpr); this.r.setSize(this.W, this.H, false); } });
  }
  fromList() { $('b-from').replaceChildren(new Option('Choose a track to edit', ''), new Option('Blank loop', '_blank'), ...this.tracks().map((t) => new Option(t.name, t.id))); }
  card(tr, sel, onClick) {
    const c = el('canvas', { width: 372, height: 224 }), t = buildTrack(tr), g = c.getContext('2d'), b = t.box, k = Math.min(350 / (b[2] - b[0]), 204 / (b[3] - b[1])); drawTrack(g, t, (x) => (x - (b[0] + b[2]) / 2) * k + 186, (y) => (y - (b[1] + b[3]) / 2) * k + 112, k, { w: 0.9 }); const p = at(t, 0); g.fillStyle = '#fff'; g.save(); g.translate((p.x - (b[0] + b[2]) / 2) * k + 186, (p.y - (b[1] + b[3]) / 2) * k + 112); g.rotate(p.h); g.fillRect(-3, -t.hw * k, 6, t.hw * 2 * k); g.restore();
    const e = el('button', { type: 'button' }, c, el('b', { textContent: tr.name }), el('i', { textContent: tr.note || 'Your track' })); e.setAttribute('role', 'option'); e.setAttribute('aria-selected', sel); e.addEventListener('click', onClick); return e;
  }
  setupUI() {
    const m = this.setup, on = m === 'online'; $('s-title').textContent = on ? 'New lobby' : { race: 'Race', duel: '1 v 1', attack: 'Time attack', drift: 'Drift', coach: 'Lap coach' }[m];
    const T0 = $('s-tracks'), sx = T0.scrollLeft; T0.replaceChildren(...this.tracks().map((t) => this.card(t, t.id === this.pick.track, () => { this.setPick('track', t.id); this.setupUI(); }))); T0.scrollLeft = sx;
    const K = $('s-karts'), kx = K.scrollLeft; K.replaceChildren(...KARTS.map((k) => { const ok = k.ages.includes(this.me.age) || on, sp = this.set.units === 'mph' ? Math.round(k.vmax * 2.237) + ' mph' : Math.round(k.vmax * 3.6) + ' km/h', e = el('button', { type: 'button' }, el('b', { textContent: `${k.name}, ${k.level}` }), el('i', { textContent: ok ? `${sp}. ${k.blurb}` : `${sp}. For ages ${k.ages.map((a) => ageById(a).range)[0].split(' ')[0]} and up` }), el('span', { className: 'm', innerHTML: [['Speed', k.vmax / 27], ['Power', k.power / k.mass / 215], ['Grip', (k.mu - 0.75) / 1.05]].map(([n, v]) => `<span>${n}</span><u style="--w:${Math.round(v * 100)}%"></u>`).join('') })); if (!ok && k.ages.every((a) => AGES.findIndex((q) => q.id === a) < AGES.findIndex((q) => q.id === this.me.age))) e.children[1].textContent = `${sp}. Built for ${k.ages.map((a) => ageById(a).name.toLowerCase()).join(' and ')} drivers`; e.setAttribute('role', 'option'); e.setAttribute('aria-selected', k.id === this.me.kart); e.disabled = !ok; e.addEventListener('click', () => { this.me.kart = k.id; LS.set('me', this.me); this.setupUI(); }); return e; })); K.scrollLeft = kx;
    if (!on && !kartById(this.me.kart).ages.includes(this.me.age)) { this.me.kart = KARTS.filter((k) => k.ages.includes(this.me.age)).at(-1).id; LS.set('me', this.me); return this.setupUI(); }
    const sel = (label, id, list, cur, f) => { const s = el('select', { id }); s.append(...list.map(([v, t]) => new Option(t, v))); s.value = cur; if (s.selectedIndex < 0) s.selectedIndex = 0; s.addEventListener('change', () => f(s.value)); return el('label', {}, label, s); };
    const nums = (a, w) => a.map((n) => [n, `${n} ${w}${n === 1 ? '' : 's'}`]), O = []; if (on) O.push(sel('Mode', 'so-mode', Object.entries(MODES), this.pick.omode || 'race', (v) => { this.setPick('omode', v); this.setupUI(); }));
    const mm = on ? this.pick.omode || 'race' : m; if (mm === 'race') O.push(sel(on ? 'Computer racers' : 'Rivals', 'so-bots', nums(on ? [0, 1, 2, 3, 4, 5, 6, 7, 8, 9] : [1, 2, 3, 4, 5, 6, 7, 8, 9], on ? 'racer' : 'rival'), on ? this.pick.obots ?? 0 : this.pick.bots, (v) => this.setPick(on ? 'obots' : 'bots', +v)));
    if ((mm === 'race' || (mm === 'duel' && !on))) O.push(sel('Rivals drive', 'so-level', LEVELS.map((l) => [l.id, l.name]), this.pick.level, (v) => this.setPick('level', v)));
    if (on || ['race', 'duel', 'drift'].includes(mm)) O.push(sel('Distance', 'so-laps', nums([1, 2, 3, 5, 8, 12, 20], 'lap'), this.pick.laps, (v) => this.setPick('laps', +v)));
    if (mm === 'attack' && !on) O.push(sel('Chase', 'so-ghost', [['best', 'My best lap'], ['perfect', 'The perfect lap'], ['record', 'The record holder'], ['none', 'Nobody']], this.pick.ghost, (v) => this.setPick('ghost', v)));
    if (!on) O.push(sel('Driver', 'so-age', AGES.map((a) => [a.id, `${a.name}, ${a.range}`]), this.me.age, (v) => { this.me.age = v; LS.set('me', this.me); this.setupUI(); })); $('s-opts').replaceChildren(...O); $('s-go').textContent = on ? 'Open lobby' : 'Drive'; this.boardUI(mm);
  }
  async boardUI(m) {
    const B = $('s-board'); B.replaceChildren(); if (m !== 'attack') return; const id = `${trackHash(this.trackById(this.pick.track))}-${this.me.kart}`; this.boardId = id; const rows = (await this.net.list('laps', id)).filter((r) => Number.isFinite(r?.time)).slice(0, 5); if (this.boardId !== id) return; this.record = rows[0] || null;
    B.replaceChildren(el('h3', { textContent: 'Fastest laps' }), rows.length ? el('table', {}, el('tbody', {}, ...rows.map((r, i) => el('tr', {}, el('td', { textContent: i + 1 }), el('td', { textContent: String(r.name || 'Racer').slice(0, 14) }), el('td', { textContent: ageById(r.age).name }), el('td', { textContent: r.time.toFixed(2) }))))) : el('p', { className: 'dim', textContent: 'No laps yet with this track and kart. Set the first.' }), el('p', { className: 'dim', textContent: this.net.db || this.net.kind === 'server' ? 'Your racer name and best lap are visible to everyone who can open this page.' : 'Kept on this device.' }));
  }
  async setupGo() {
    this.sound.wake(); const track = this.trackById(this.pick.track), m = this.setup;
    if (m === 'online') { try { await this.online.create({ track, mode: this.pick.omode || 'race', laps: this.pick.laps, kart: this.me.kart, bots: this.pick.obots ?? 0, level: this.pick.level }); this.show('room'); this.roomKey = ''; this.roomChanged(); } catch (e) { this.toast(e.message); } return; }
    this.start({ mode: m, track });
  }
  async joinCode(c) { this.sound.wake(); try { $('o-join').disabled = true; await this.net.ready; await this.online.join(c); this.roomKey = ''; this.show('room'); this.roomChanged(); } catch (e) { this.toast(e.message); } finally { $('o-join').disabled = false; } }
  lobbyList() {
    if (this.screen !== 'online') return; clearTimeout(this.lt); this.lt = setTimeout(() => this.lobbyList(), 1000); const L = this.online.lobbies(), k = JSON.stringify([L, this.net.kind, this.net.note]); if (k === this.lk) return; this.lk = k;
    $('o-list').replaceChildren(...(L.length ? L.map((q) => { const b = el('button', { type: 'button', disabled: q.busy || q.n >= q.max }, el('b', { textContent: `${q.name}'s ${q.mode.toLowerCase()} at ${q.track}` }), el('span', { textContent: q.busy ? 'Racing now' : `${q.n} of ${q.max}` })); b.addEventListener('click', () => this.joinCode(q.code)); return b; }) : [el('p', { className: 'dim', textContent: 'No open lobbies right now. Start one and send the code to a friend.' })]));
    $('o-note').textContent = { claude: 'Anyone you share this page with can join while they have it open and are signed in.', server: 'Anyone who can open this address can join.', local: 'No race server here, so lobbies reach other tabs of this browser only. Run the server to race other people.', off: this.net.note || 'Connecting.' }[this.net.kind];
  }
  roomChanged(force) {
    const o = this.online; if (this.screen !== 'room' || !o.room) return; const ps = o.people(), key = JSON.stringify([o.host, o.cfg?.trk, o.cfg?.mode, o.cfg?.laps, o.cfg?.kart, o.cfg?.bots, o.cfg?.level, ps.map((p) => [p.id, p.p.n, p.p.no, p.p.rdy, p.p.a, p.p.c, p.p.host]), o.ready, !!o.leader()?.p.go]); if (key === this.roomKey && !force) return; this.roomKey = key;
    $('r-code').textContent = o.code; const c = o.cfg, L = o.leader(); $('r-list').replaceChildren(...Array.from({ length: o.max() }, (_, i) => { const p = ps[i]; if (!p) return el('li', { className: 'off', textContent: c && i < ps.length + (c.mode === 'duel' ? 0 : c.bots) ? 'Computer racer' : 'Open' }); const q = cleanRacer(p.me ? o.card() : p.p), e = el('em', { textContent: q.num }); e.style.setProperty('--c', q.color); return el('li', {}, e, `${q.name}${p.me ? ' (you)' : ''}`, el('span', { className: q.ready ? 'rdy' : '', textContent: p.p.host ? 'Host' : q.ready ? 'Ready' : ageById(q.age).name })); }));
    $('r-count').textContent = `Racers, ${ps.length} of ${o.max()}`; const go = $('r-go'), others = ps.filter((p) => !p.me), rdy = others.filter((p) => p.p.rdy).length;
    if (o.host) { go.textContent = 'Start race'; go.disabled = c?.mode === 'duel' && !rdy; $('r-status').textContent = others.length ? `${rdy} of ${others.length} ready. Anyone not ready sits this one out.` : 'Send the code to a friend, or start with computer racers.'; } else { go.textContent = o.ready ? 'Not ready' : 'Ready'; go.disabled = !c; $('r-status').textContent = !c ? 'Waiting for the host.' : L?.p.go ? 'A race is under way. You are in for the next one.' : o.ready ? 'Waiting for the host to start.' : 'Press Ready when you are strapped in.'; }
    if (!c) return; $('r-info').textContent = `${MODES[c.mode]} at ${c.track.name}, ${c.laps} lap${c.laps > 1 ? 's' : ''}, ${kartById(c.kart).name} karts`;
    const cv = $('r-map'), g = cv.getContext('2d'), t = buildTrack(c.track), b = t.box, k = Math.min(570 / (b[2] - b[0]), 350 / (b[3] - b[1])); g.fillStyle = '#6f675b'; g.fillRect(0, 0, 600, 380); drawTrack(g, t, (x) => (x - (b[0] + b[2]) / 2) * k + 300, (y) => (y - (b[1] + b[3]) / 2) * k + 190, k, { fill: '#a59a88' });
    if (!o.host) { $('r-opts').replaceChildren(); return; } const up = (p) => { o.setCfg({ ...o.wireCfg, ...p }); this.roomChanged(true); }, S = (l, id, list, cur, f) => { const s = el('select', { id }); s.append(...list.map(([v, n]) => new Option(n, v))); s.value = cur; s.addEventListener('change', () => f(s.value)); return el('label', {}, l, s); };
    if (document.activeElement?.closest?.('#r-opts') && !force) return; const tl = this.tracks(), cur = tl.find((q) => encodeTrack(q) === c.trk);
    $('r-opts').replaceChildren(S('Track', 'ro-t', [...(cur ? [] : [['', c.track.name]]), ...tl.map((q) => [q.id, q.name])], cur?.id || '', (v) => v && up({ trk: encodeTrack(this.trackById(v)) })), S('Mode', 'ro-m', Object.entries(MODES), c.mode, (v) => up({ mode: v })), S('Kart', 'ro-k', KARTS.map((q) => [q.id, q.name]), c.kart, (v) => up({ kart: v })), S('Laps', 'ro-l', [1, 2, 3, 5, 8, 12, 20].map((q) => [q, q]), c.laps, (v) => up({ laps: +v })), ...(c.mode === 'duel' ? [] : [S('Computer racers', 'ro-b', [0, 1, 2, 3, 4, 5, 6, 7, 8, 9].map((q) => [q, q]), c.bots, (v) => up({ bots: +v }))]));
  }
  garage() {
    this.session?.end(); this.session = null; const me = this.me, seg = (id, list, cur, f, key = 'aria-pressed') => $(id).replaceChildren(...list.map(([v, t]) => { const b = el('button', { type: 'button', textContent: t }); b.setAttribute(key, String(v === cur)); b.addEventListener('click', () => { f(v); LS.set('me', me); LS.set('set', this.set); this.garage(); }); return b; }));
    if (document.activeElement !== $('g-name')) $('g-name').value = me.name === 'Racer' ? '' : me.name; $('g-name').placeholder = 'Racer'; $('g-num').value = me.num; const a = ageById(me.age);
    seg('g-ages', AGES.map((q) => [q.id, q.name]), me.age, (v) => { me.age = v; if (!kartById(me.kart).ages.includes(v)) me.kart = KARTS.filter((k) => k.ages.includes(v)).at(-1).id; }); $('g-age-note').textContent = `Ages ${a.range}. A lighter driver gets away quicker; the seat height sets how far ahead you see.`;
    seg('g-karts', KARTS.filter((k) => k.ages.includes(me.age)).map((k) => [k.id, k.name]), me.kart, (v) => { me.kart = v; }); const k = kartById(me.kart); $('g-kart-note').textContent = `${k.level} level, ${(k.power / 1000).toFixed(k.power < 1e4 ? 1 : 0)} kW electric. ${k.blurb}.`;
    const sw = (id, list, key) => $(id).replaceChildren(...list.map((c, i) => { const b = el('button', { type: 'button', ariaLabel: `Colour ${i + 1}` }); b.style.setProperty('--c', c); b.setAttribute('aria-pressed', c === me[key]); b.addEventListener('click', () => { me[key] = c; LS.set('me', me); this.garage(); }); return b; })); sw('g-color', COLORS, 'color'); sw('g-helmet', HELMETS, 'helmet');
    seg('g-assist', [[0, 'None'], [1, 'Brakes'], [2, 'Brakes and steering']], this.assistLevel(), (v) => { this.set.assist = v; }); $('g-assist-note').textContent = ['Everything is up to you.', 'The kart slows for corners by itself.', 'The kart slows and leans towards the line. Laps with steering help do not count as records.'][this.assistLevel()];
    $('g-units').value = this.set.units; $('g-auto').value = this.set.auto; $('g-sound').value = this.set.sound; $('g-gfx').value = this.set.gfx; { const d = this.trackById(this.pick.track); if (!this.venue.tr || this.venue.tr.def.id !== d.id) { this.venue.build(buildTrack(d), { low: this.low }); this.light(); } } this.stageKart();
  }
  stageKart() { if (this.screen !== 'garage') return; this.stage?.dispose(); const m = this.me; this.stage = buildKart({ color: m.color, num: m.num || '0', size: ageById(m.age).size, scale: kartById(m.kart).scale, helmet: m.helmet, level: m.kart }); const p = at(this.venue.tr, -5); this.stage.pose(p.x, p.y, p.h, 0.12, 0, 0.01); this.stageAt = p; this.dyn.add(this.stage.root); }

  // ---- sessions
  attract() { this.session?.end(); this.session = new Session(this, { mode: 'race', attract: true, track: this.trackById(this.pick.track), kart: 'club', laps: 0, level: 'medium', bots: makeField(7, 'club', 11), me: this.me }); this.shot = 0; }
  start(o) {
    const m = this.me, n = o.mode === 'race' ? this.pick.bots : o.mode === 'duel' ? 1 : 0; this.stage?.dispose(); this.stage = null; this.session?.end(); this.lastOpt = o; this.startBack = o.back; if (o.back === 'builder') LS.set('draft', o.track);
    this.msg('Loading', 0); this.show('drive'); this.session = new Session(this, { kart: m.kart, laps: this.pick.laps, level: this.pick.level, bots: n ? makeField(n, m.kart, (Math.random() * 1e6) | 0, [m]) : [], me: m, ghost: o.mode === 'attack' ? this.pick.ghost : undefined, assistLevel: this.assistLevel(), ...o }); this.begin();
    if (o.mode === 'attack' && this.pick.ghost === 'record') { const s = this.session; this.net.list('laps', s.board).then((r) => { if (this.session === s) s.setGhost('record', r[0]?.ghost && { time: r[0].time, f: typeof r[0].ghost === 'string' ? JSON.parse(r[0].ghost) : r[0].ghost.f }); }).catch(() => {}); }
  }
  startOnline(o) { this.session?.end(); this.lastOpt = null; this.show('drive'); this.session = new Session(this, { ...o, me: this.me, assistLevel: this.assistLevel() }); this.begin(); }
  begin() {
    const s = this.session; this.msg('', 0); this.applyCam(); this.llN = -1; this.pw = 0; $('h-drift').hidden = !s.drift; $('h-cue').hidden = s.mode !== 'coach'; $('h-order').hidden = $('h-pos').hidden = s.racers.length < 2; $('h-ref').hidden = s.drift; $('h-flash').hidden = true; this.pauseUI(); this.last = performance.now();
    if (s.solo) this.msg(s.mode === 'coach' ? 'Follow the line' : 'Out lap', 1.6); if (!LS.get('seen', 0)) { LS.set('seen', 1); this.toast(document.body.classList.contains('touch') ? 'Drag on the left to steer. Go and Brake are on the right.' : 'Arrows or WASD to drive, C changes camera, R puts you back on track.'); }
  }
  again() { if (this.session?.o.online) { this.online.back(); this.show('room'); this.session.end(); this.session = null; this.roomKey = ''; this.roomChanged(true); this.attract(); return; } this.start(this.lastOpt); }
  quit() { const s = this.session; if (s?.o.online) { $('results').hidden = true; return this.again(); } const b = this.startBack; this.show(b === 'builder' ? 'builder' : 'setup'); if (b === 'builder') this.builder.open(LS.get('draft', PRESETS[0])); this.attract(); }
  pause(v) { if (!this.session || this.session.o.attract) return; this.paused = v && !this.session.o.online; $('pause').hidden = !v; if (v) { this.pauseUI(); this.sound.quiet(); } this.last = performance.now(); }
  pauseUI() { const s = this.session, q = (p) => $('pause').querySelector(`[data-p=${p}]`); q('review').disabled = !s.laplist.length; q('restart').hidden = !!s.o.online; q('line').textContent = s.showLine ? 'Hide racing line' : 'Show racing line'; $('pause').querySelector('h2').textContent = s.o.online ? 'Race menu' : 'Paused'; }
  openReview(back) { const s = this.session; if (!s?.laplist.length) return this.toast('Finish a lap first.'); this.reviewBack = back; this.show('review'); this.paused = !s.o.online; this.review.open(s.tr, s.ln, s.laplist); $('v-title').textContent = s.o.track.name; }
  lapShown(s, lap, pb) { const ref = s.prevBest; this.flash(pb ? 'Best lap' : 'Lap time', this.clock(lap.time), ref ? lap.time - ref : null); if (s.mode === 'coach' && s.laplist.length === 1) setTimeout(() => this.session === s && this.screen === 'drive' && this.toast('Lap recorded. Pause and choose Review my laps to see where the time went.'), 2700); }
  async publishLap(s, lap, ghost) { const m = this.me; await this.net.put('laps', `${s.board}-${m.id}`, { board: s.board, time: +lap.time.toFixed(3), name: m.name, age: m.age, ghost: JSON.stringify(ghost.f), at: Date.now() }); }
  finished(s) { this.msg(s.drift ? 'Time' : 'Finish', 1.8); setTimeout(() => { if (this.session === s) { this.resUI(); $('results').hidden = false; } }, 1900); }
  resUI() {
    const s = this.session, O = s.order(), pos = O.indexOf(s.me) + 1, w = O[0], one = s.racers.length === 1; $('e-title').textContent = s.drift ? `${s.me.score.toLocaleString()} points` : one ? 'Finished' : pos === 1 ? 'You won' : `P${pos}`;
    const target = Math.round(s.tr.L * s.laps * 9); $('e-sub').textContent = s.drift && one ? (s.me.score >= target ? 'Gold. That is the target beaten.' : `Gold is ${target.toLocaleString()}. Longer slides build the multiplier.`) : `${s.o.track.name}, best lap ${s.me.best ? s.me.best.toFixed(2) : '–'} s`;
    $('e-rows').replaceChildren(...(one ? [] : O).map((r, i) => el('li', { className: r === s.me ? 'me' : '' }, el('b', { textContent: i + 1 }), r.name, el('span', { textContent: s.drift ? r.score.toLocaleString() : s.o.online && s.mode === 'attack' ? (r.best ? r.best.toFixed(2) : 'No lap yet') : r.fin ? (i && w.fin ? '+' + (r.fin - w.fin).toFixed(2) : fmt(r.fin)) : `Lap ${Math.min(s.laps, (r.laps || 0) + 1)}` })))); $('e-again').textContent = s.o.online ? 'Back to lobby' : 'Again'; $('e-quit').hidden = !!s.o.online; $('e-review').disabled = !s.laplist.length;
  }

  // ---- input
  input() {
    const K = this.keys; addEventListener('keydown', (e) => { if (/INPUT|SELECT|TEXTAREA/.test(e.target.tagName)) return; if (this.screen !== 'drive') return; if (/^(Arrow|Space)/.test(e.code)) e.preventDefault(); if (e.repeat) return; K.add(e.code); this.sound.wake(); if (e.code === 'KeyC') this.nextCam(); if (e.code === 'KeyR') this.session?.reset(); if ((e.code === 'Escape' || e.code === 'KeyP') && $('results').hidden) this.pause($('pause').hidden); });
    addEventListener('keyup', (e) => K.delete(e.code)); addEventListener('blur', () => K.clear()); addEventListener('pointerdown', (e) => { if (e.pointerType === 'touch' && !this.touched) { this.touched = true; document.body.classList.add('touch'); } }, true);
    const t = this.tch, S = $('t-steer'), kn = S.firstElementChild; let id = null, x0 = 0; const set = (v) => { t.steer = v; kn.style.setProperty('--v', v.toFixed(3)); }; S.addEventListener('pointerdown', (e) => { id = e.pointerId; S.setPointerCapture(id); const r = kn.getBoundingClientRect(); x0 = e.clientX > r.left && e.clientX < r.right && e.clientY > r.top - 30 ? r.left + r.width / 2 : e.clientX; set(Math.max(-1, Math.min(1, (e.clientX - x0) / 52))); }); S.addEventListener('pointermove', (e) => { if (e.pointerId === id) set(Math.max(-1, Math.min(1, (e.clientX - x0) / 52))); }); for (const q of ['pointerup', 'pointercancel', 'lostpointercapture']) S.addEventListener(q, (e) => { if (e.pointerId === id) { id = null; set(0); } });
    for (const [b, k] of [['t-go', 'go'], ['t-brk', 'brk'], ['t-hand', 'hand']]) { const e = $(b), off = () => { t[k] = 0; e.classList.remove('on'); }; e.addEventListener('pointerdown', (q) => { q.preventDefault(); e.setPointerCapture(q.pointerId); t[k] = 1; e.classList.add('on'); this.sound.wake(); }); for (const q of ['pointerup', 'pointercancel', 'lostpointercapture']) e.addEventListener(q, off); } document.addEventListener('contextmenu', (e) => { if (this.screen === 'drive') e.preventDefault(); });
  }
  read(dt) {
    const K = this.keys, i = this.inp, t = this.tch, L = K.has('ArrowLeft') || K.has('KeyA'), R = K.has('ArrowRight') || K.has('KeyD'), vk = Math.max(0, this.session?.me?.k.vx || 0), full = this.session?.drift ? 1 : 0.68 + 0.32 * Math.max(0, 1 - vk / 9), goal = ((R ? 1 : 0) - (L ? 1 : 0)) * full, rate = goal === 0 ? 8 : Math.sign(goal) !== Math.sign(this.ks || 0) && this.ks ? 9 : this.session?.drift ? 4.2 : 2.7; this.ks = (this.ks || 0) + Math.max(-rate * dt, Math.min(rate * dt, goal - (this.ks || 0)));
    let s = this.ks, a = K.has('ArrowUp') || K.has('KeyW') ? 1 : 0, b = K.has('ArrowDown') || K.has('KeyS') ? 1 : 0, h = K.has('Space'); if (Math.abs(t.steer) > 0.02) s = Math.sign(t.steer) * Math.abs(t.steer) ** 1.1; if (t.go) a = 1; if (t.brk) b = 1; if (t.hand) h = true;
    const g = navigator.getGamepads?.() || []; for (const p of g) if (p?.connected && p.axes.length) { const x = p.axes[0]; if (Math.abs(x) > 0.08) s = Math.sign(x) * ((Math.abs(x) - 0.08) / 0.92) ** 1.4; a = Math.max(a, p.buttons[7]?.value || 0, p.buttons[0]?.value || 0); b = Math.max(b, p.buttons[6]?.value || 0); h = h || !!p.buttons[1]?.pressed; if (p.buttons[3]?.pressed && !this.gpC) this.nextCam(); this.gpC = p.buttons[3]?.pressed; if (p.buttons[9]?.pressed && !this.gpP) this.pause($('pause').hidden); this.gpP = p.buttons[9]?.pressed; }
    if (this.set.auto && document.body.classList.contains('touch') && !b) a = 1; i.steer = s; i.thr = b ? 0 : a; i.brk = b; i.hand = h; return i;
  }

  // ---- cameras: in the kart, behind it, above it, and the whole track from the roof
  nextCam() { this.set.cam = (this.set.cam + 1) % 4; LS.set('set', this.set); this.applyCam(); this.camInit = true; this.msg(['First person', 'Chase', 'Top down', 'Whole track'][this.set.cam], 0.8); }
  applyCam() { const s = this.session; this.camInit = true; if (!s?.me) return; const c = this.set.cam; s.me.mesh.firstPerson(c === 0); this.venue.sky.visible = c < 2; this.venue.gantry.visible = c < 2; this.fogFor(c < 2); }
  fogFor(on) { this.scene.fog.near = on ? this.near : 900; this.scene.fog.far = on ? this.far : 1800; }
  hfov(deg) { const a = this.cam.aspect, v = 2 * Math.atan(Math.tan(deg * Math.PI / 360) / a) * 180 / Math.PI; this.cam.fov = Math.max(52, Math.min(88, v)); }
  camera(dt) {
    const c = this.cam, s = this.session, f = (r) => (this.camInit ? 1 : 1 - Math.exp(-dt * r)); let near = 0.05; this.sky.position.copy(c.position);
    if (this.screen === 'garage' && this.stage) { const p = this.stageAt, a = p.h + 0.6 + (calm.matches ? 0 : Math.sin(performance.now() / 2600) * 0.45), tall = this.W < 760, q = tall ? 4.6 : 4.1; this.venue.sky.visible = true; this.venue.gantry.visible = true; this.fogFor(true); c.up.set(0, 1, 0); c.position.set(p.x + Math.cos(a) * q * 0.86, 1.35, p.y + Math.sin(a) * q); c.lookAt(p.x, tall ? 0.45 : 0.55, p.y); this.shade(p.x, p.y, 7); this.cam.fov = 48; if (!tall) c.setViewOffset(this.W, this.H, -210, 0, this.W, this.H); else c.setViewOffset(this.W, this.H, 0, this.H * 0.27, this.W, this.H); c.updateProjectionMatrix(); return; }
    if (c.view?.enabled) c.clearViewOffset(); if (!s) return;
    if (s.o.attract) {
      this.venue.sky.visible = this.venue.gantry.visible = true; this.fogFor(true); this.shot -= dt; const lead = s.order()[Math.min(1, s.racers.length - 1)]; if (this.shot <= 0) { this.shot = calm.matches ? 1e9 : 9; const p = at(s.tr, lead.k.s + 15, -Math.sign(s.tr.k[lead.k.i] || 1) * (s.tr.hw + (s.tr.out ? 0.9 : -0.4))); this.trk = p; this.look = null; }
      c.up.set(0, 1, 0); c.position.set(this.trk.x, 1.15, this.trk.y); const k = lead.k; this.look ??= { x: k.x, y: k.y }; const g = 1 - Math.exp(-dt * 6); this.look.x += (k.x - this.look.x) * g; this.look.y += (k.y - this.look.y) * g; c.lookAt(this.look.x, 0.45, this.look.y); this.shade(k.x, k.y, 20); this.hfov(58); c.updateProjectionMatrix(); return;
    }
    const m = s.me; if (!m) return; const k = m.k, v = Math.max(0, k.vx), ch = Math.cos(k.h), sh = Math.sin(k.h);
    if (this.set.cam === 0) {
      // Fixed to the kart like a helmet camera: horizon a quarter of the way down, wheel and front tyres in shot.
      const e = m.mesh.eye, look = k.h + k.steer * 0.12, still = calm.matches ? 0 : 1, rg = Math.abs(v) < 1 ? 0 : k.sf === 'kerb' ? 1 : k.sf === 'grass' ? 0.85 : 0.09; this.lh = this.camInit ? look : this.lh + Math.atan2(Math.sin(look - this.lh), Math.cos(look - this.lh)) * f(22); this.rg = this.camInit ? 0 : (this.rg || 0) + (rg - (this.rg || 0)) * f(16); const t = performance.now() / 1000, j = still * ((this.rg * (Math.sin(t * 61) * 0.007 + Math.sin(t * 97) * 0.005)) * Math.min(1, v / 9) + k.hit * 0.03 * Math.sin(t * 80));
      this.gx = this.camInit ? 0 : (this.gx || 0) + (k.ax - (this.gx || 0)) * f(7); const tall = this.cam.aspect < 1, pitch = (tall ? 14.5 : 15.6) * Math.PI / 180 - still * this.gx * 0.0009 + j * 0.6, fx = e.x - still * this.gx * 0.0012, sway = -still * k.vx * k.r * 0.0011;
      c.up.set(0, 1, 0); c.position.set(k.x + ch * fx - sh * sway, e.y + j, k.y + sh * fx + ch * sway); c.lookAt(c.position.x + Math.cos(this.lh) * 6, c.position.y - Math.tan(pitch) * 6, c.position.z + Math.sin(this.lh) * 6); c.rotateZ(-still * k.vx * k.r * 0.0011); this.cam.fov = tall ? 83 : Math.max(56, Math.min(66, 2 * Math.atan(1 / this.cam.aspect) * 180 / Math.PI)) + v * 0.12; this.shade(k.x + ch * 14, k.y + sh * 14, 22);
    } else if (this.set.cam === 1) {
      const h = k.h + k.slip * 0.7; this.ch = this.camInit ? h : this.ch + Math.atan2(Math.sin(h - this.ch), Math.cos(h - this.ch)) * f(5); c.up.set(0, 1, 0); const d = 3.5 + v * 0.035; c.position.set(k.x - Math.cos(this.ch) * d * 0.86, 1.38, k.y - Math.sin(this.ch) * d * 0.86); c.lookAt(k.x + Math.cos(this.ch) * 3, 0.45, k.y + Math.sin(this.ch) * 3); this.shade(k.x + ch * 10, k.y + sh * 10, 20); this.hfov(72);
    } else if (this.set.cam === 2) {
      this.th = this.camInit ? k.h : this.th + Math.atan2(Math.sin(k.h - this.th), Math.cos(k.h - this.th)) * f(3.2); const a = Math.cos(this.th), b = Math.sin(this.th), lead = 3 + v * 0.35; c.fov = 40; const H = (this.cam.aspect < 0.8 ? 34 : 27) + v * 0.4; c.up.set(a, 0, b); c.position.set(k.x + a * lead, H, k.y + b * lead); c.lookAt(k.x + a * lead, 0, k.y + b * lead); near = 3; this.shade(k.x + a * lead, k.y + b * lead, 30);
    } else {
      const b = s.tr.box, w = b[2] - b[0] + 5, d = b[3] - b[1] + 5, turn = this.cam.aspect < 1 && w > d, W = turn ? d : w, D = turn ? w : d, top = this.H < 460 ? 0.94 : 0.72; c.fov = 40; const t = Math.tan(20 * Math.PI / 180), H = Math.max(D / 2 / t / top, W / 2 / (t * this.cam.aspect)); const cx = (b[0] + b[2]) / 2, cy = (b[1] + b[3]) / 2; c.up.set(turn ? 1 : 0, 0, turn ? 0 : -1); c.position.set(cx, H, cy); c.lookAt(cx, 0, cy); near = 10; this.shade(cx, cy, Math.max(w, d) / 2);
    }
    c.near = near; c.updateProjectionMatrix(); this.camInit = false;
  }

  // ---- display
  msg(t, s) { const e = $('h-msg'); e.textContent = t; clearTimeout(this.mt); if (s) this.mt = setTimeout(() => { e.textContent = ''; }, s * 1000); }
  toast(t) { const e = $('toast'); e.textContent = t; e.classList.add('on'); clearTimeout(this.tt); this.tt = setTimeout(() => e.classList.remove('on'), 3800); }
  clock(t) { return t == null ? '-:--.---' : `${Math.floor(t / 60)}:${(t % 60).toFixed(3).padStart(6, '0')}`; }
  flash(title, time, d) { const e = $('h-flash'), [a, b, u] = e.children; a.textContent = title; b.textContent = time; u.textContent = d == null ? '' : `${d >= 0 ? '+' : ''}${d.toFixed(3)}`; u.className = d < 0 ? 'dn' : ''; e.hidden = false; clearTimeout(this.ft2); this.ft2 = setTimeout(() => { e.hidden = true; }, 2600); }
  hud() {
    const s = this.session, r = s.me, k = r.k, im = this.set.units === 'mph', q = (id, v) => { const e = typeof id === 'string' ? $(id) : id; if (e.textContent !== v) e.textContent = v; }, spd = String(Math.round(Math.hypot(k.vx, k.vy) * (im ? 2.237 : 3.6))), lt = r.lapT == null ? 0 : s.t - r.lapT, shown = s.phase === 'grid' ? 0 : r.fin ? r.fin : r.laps == null && s.solo ? 0 : (r.laps || 0) < 1 && !s.solo ? s.t : lt;
    q('h-speed', spd); q('h-unit', im ? 'mph' : 'km/h'); q('h-time', this.clock(shown)); const mx = s.sp.P / 1000, w = Math.max(-1, Math.min(1, k.kw / mx)); this.pw = (this.pw || 0) + (w - (this.pw || 0)) * 0.25; const A = $('h-arc'); A.style.strokeDasharray = `${(Math.abs(this.pw) * 100).toFixed(1)} 200`; A.classList.toggle('re', this.pw < -0.02);
    if (this.fc % 5) return; const n = Math.max(1, (r.laps || 0) + 1), L = $('h-lap').children, d = s.drift ? null : s.delta(), bst = r.best || s.best?.time || null; q(L[0], String(s.laps ? Math.min(n, s.laps) : r.laps == null ? 0 : n)); q(L[1], s.laps ? '/' + s.laps : '');
    q('h-best', this.clock(bst)); q('h-perf', this.clock(s.ln.time)); const D = $('h-delta'); q(D, d == null ? '-.--' : `${d >= 0 ? '+' : ''}${d.toFixed(2)}`); D.className = d == null ? '' : d > 0 ? 'up' : 'dn'; q('h-dl', { best: 'To best', record: 'To record' }[s.mode === 'coach' ? '' : s.ghost?.kind] || 'To perfect');
    r.mesh.dash({ time: this.clock(shown).slice(0, 8), speed: spd, kw: Math.round(k.kw), best: bst ? bst.toFixed(2) : '--', delta: d == null ? '-.--' : (d >= 0 ? '+' : '') + d.toFixed(2), lap: n, bat: Math.round(k.bat * 100) + '%', frac: Math.max(0, this.pw) });
    q('h-surf', s.phase === 'grid' ? '' : { grass: 'On the grass', wet: 'Slippery' }[k.sf] || '');
    if (s.racers.length > 1) { const O = s.order(), i = O.indexOf(r), H = $('h-pos').children; q(H[0], String(i + 1)); q(H[1], '/' + O.length); const a = Math.max(0, Math.min(O.length - 4, i - 2)), rows = a > 0 ? [O[0], ...O.slice(a + 1, a + 4)] : O.slice(0, 4); $('h-order').replaceChildren(...rows.map((x) => { const v = Math.max(4, k.vx), gap = (O[0].prog - x.prog) / v, li = el('li', { className: x === r ? 'me' : '' }, el('b', { textContent: O.indexOf(x) + 1 }), el('s'), el('em', { textContent: x.name }), el('span', { textContent: s.drift ? x.score : x === O[0] ? 'Leader' : x.fin && O[0].fin ? '+' + (x.fin - O[0].fin).toFixed(1) : '+' + gap.toFixed(1) })); li.style.setProperty('--c', x.color); return li; })); }
    const LL = s.laplist.length; if (this.llN !== LL) { this.llN = LL; $('h-laps').replaceChildren(...s.laplist.slice(-5).reverse().map((l) => el('li', {}, el('b', { textContent: l.label }), el('span', { textContent: this.clock(l.time) })))); }
    if (s.drift) { $('h-drift').firstElementChild.textContent = Math.round(r.score + (r.ch || 0) * (r.mu || 1)).toLocaleString(); $('h-drift').lastElementChild.textContent = r.ch > 5 ? `${Math.round(r.ch)} × ${r.mu}` : 'Slide to score'; }
    if (s.mode === 'coach') { const c = s.cue(), e = $('h-cue'); e.hidden = !c || !!r.fin; if (c) { e.textContent = c[0]; e.className = c[1]; } }
    if (s.wrong > 0.8) this.msg('Wrong way', 0.6); if (r.fin && !$('results').hidden && this.fc % 30 === 0) this.resUI();
    if (this.fc % 60 === 0) this.venue.timing(s.order().map((x) => [x.name, s.drift ? String(x.score) : x.best ? x.best.toFixed(2) : '--'])); this.mini(s);
  }
  // The track as a thin line, turned so that the kart always points up.
  mini(s) {
    const c = $('h-map'), g = c.getContext('2d'), k = s.me.k, t = s.tr, z = 1.75, C = Math.cos(-k.h - Math.PI / 2), S = Math.sin(-k.h - Math.PI / 2), X = (x, y) => 130 + ((x - k.x) * C - (y - k.y) * S) * z, Y = (x, y) => 150 + ((x - k.x) * S + (y - k.y) * C) * z; g.clearRect(0, 0, 260, 260); g.lineJoin = 'round'; g.beginPath(); for (let i = 0; i <= t.N; i += 4) { const q = i % t.N; i ? g.lineTo(X(t.x[q], t.y[q]), Y(t.x[q], t.y[q])) : g.moveTo(X(t.x[q], t.y[q]), Y(t.x[q], t.y[q])); } g.closePath(); g.strokeStyle = '#0005'; g.lineWidth = 9; g.stroke(); g.strokeStyle = '#fff'; g.lineWidth = 4.5; g.stroke();
    const dot = (x, y, col, R) => { g.beginPath(); g.arc(X(x, y), Y(x, y), R, 0, 7); g.fillStyle = col; g.fill(); g.lineWidth = 2; g.strokeStyle = '#0009'; g.stroke(); }; dot(t.x[0], t.y[0], '#e33b2b', 5); if (s.ghost?.mesh.root.visible) dot(s.ghost.mesh.root.position.x, s.ghost.mesh.root.position.z, '#35d873', 7); for (const r of s.racers) if (r !== s.me) dot(r.k.x, r.k.y, r.color, 7); dot(k.x, k.y, '#111', 8); g.beginPath(); g.arc(130, 150, 4, 0, 7); g.fillStyle = '#fff'; g.fill();
    // Fade the ends of the line so it reads as the stretch around you.
    g.globalCompositeOperation = 'destination-in'; const f = g.createRadialGradient(130, 140, 70, 130, 140, 128); f.addColorStop(0, '#000'); f.addColorStop(1, '#0000'); g.fillStyle = f; g.fillRect(0, 0, 260, 260); g.globalCompositeOperation = 'source-over';
  }
  hear(s) {
    const k = s.me.k, near = s.phase === 'grid' ? [] : s.racers.filter((r) => r !== s.me).map((r) => { const dx = r.k.x - k.x, dy = r.k.y - k.y, d = Math.hypot(dx, dy) || 1, c = Math.cos(k.h), n = Math.sin(k.h), rv = ((r.k.vx * Math.cos(r.k.h) - k.vx * c) * dx + (r.k.vx * Math.sin(r.k.h) - k.vx * n) * dy) / d; return { d, pan: (-dx * n + dy * c) / d, v: r.k.vx, load: Math.max(0.3, Math.min(1, (r.k.kw || 0) / (s.sp.P / 1000))), app: rv }; }).filter((r) => r.d < 32).sort((a, b) => a.d - b.d).slice(0, 3);
    const mx = s.sp.P / 1000; this.sound.drive({ v: k.vx, load: Math.max(-1, Math.min(1, Math.abs(k.vx) < 3 ? (s.lastInp?.thr || 0) : k.kw / mx)), surf: k.sf, sat: s.phase === 'grid' ? 0 : k.sat, lock: k.lock, indoor: !s.tr.out, rivals: near });
  }
  loop(t) {
    requestAnimationFrame((q) => this.loop(q)); const dt = Math.min(0.1, Math.max(0.001, (t - this.last) / 1000)); this.last = t; this.fc = (this.fc || 0) + 1; const s = this.session, drive = this.screen === 'drive', flat = ['builder', 'review', 'setup', 'online', 'room'].includes(this.screen);
    if (s && !this.paused && (drive || !s.o.attract || !flat)) { s.frame(dt, this.read(dt)); if (s.o.online) this.online.frame(s); if (drive && s.me) this.hear(s); }
    if (flat) return; this.camera(dt); if (drive && s?.me && !this.paused) this.hud(); this.r.render(this.scene, this.cam);
    // Drop resolution if frames run long, so phones stay smooth.
    if (drive && !this.paused && this.set.gfx === 'auto') { this.ft = (this.ft || 0.016) * 0.97 + dt * 0.03; if (this.ft > 0.026 && this.dpr <= 0.76 && this.sun.castShadow && this.fc % 180 === 0) this.sun.castShadow = false; else if (this.ft > 0.026 && this.dpr > 0.75 && this.fc % 90 === 0) { this.dpr = Math.max(0.75, this.dpr * 0.82); this.r.setPixelRatio(this.dpr); this.r.setSize(this.W, this.H, false); } }
  }
}
// Signs and kart numbers are painted with the display face, so give it a moment to arrive.
await Promise.race([Promise.all(['900 20px', '800 20px', '700 20px', '600 20px'].map((f) => document.fonts.load(f + ' "Saira Condensed"'))).catch(() => {}), new Promise((r) => setTimeout(r, 2500))]);
await loadTextures((f) => { $('loading').textContent = `Loading the circuit, ${Math.round(f * 100)}%`; });
try { window.app = new App(); } catch (e) { console.error(e); $('loading').hidden = false; $('loading').textContent = 'This browser could not start 3D graphics. Try turning on hardware acceleration, or another browser.'; }
