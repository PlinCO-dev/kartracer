// Online play and shared storage behind one small interface, with three ways to connect:
//   claude  the page is open on claude.ai: its live room and database
//   server  the page is served by server.js: a WebSocket relay and a JSON store
//   local   neither: other tabs of this browser, for trying things out
// A room is a set of peers; each peer owns one small object ("presence") that everyone sees.

const clone = (o) => JSON.parse(JSON.stringify(o));
const LS = { get(k, d) { try { return JSON.parse(localStorage.getItem('kr.' + k)) ?? d; } catch { return d; } }, set(k, v) { try { localStorage.setItem('kr.' + k, JSON.stringify(v)); } catch { /* private mode */ } } };
export { LS };
export const roomName = (code) => 'kr-' + String(code).toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 8);
export const newCode = () => Array.from({ length: 4 }, () => 'ABCDEFGHJKMNPQRSTUVWXYZ'[Math.floor(Math.random() * 23)]).join('');

class ClaudeRoom {
  constructor(r) { this.r = r; }
  presence(p) { return this.r.presence(p).catch(() => {}); }
  peers() { return this.r.peers().filter((q) => q.kind === 'viewer').map((q) => ({ id: q.peer, me: q.sameTab, p: q.presence || {} })); }
  leave() { return this.r.leave?.().catch(() => {}); }
}
class WireRoom {
  constructor(net, r) { this.net = net; this.r = r; this.m = new Map(); this.mine = {}; }
  presence(patch) { this.mine = merge(this.mine, patch); this.net.wire({ a: 'p', r: this.r, patch }); }
  peers() { return [{ id: this.net.id, me: true, p: this.mine }, ...[...this.m].map(([id, p]) => ({ id, me: false, p }))]; }
  leave() { this.net.wire({ a: 'leave', r: this.r }); this.net.rooms.delete(this.r); }
}
const merge = (a, b) => { const o = { ...a, ...b }; for (const k in o) if (o[k] === null) delete o[k]; return o; };

export class Net {
  constructor() { this.kind = 'off'; this.rooms = new Map(); this.lobby = null; this.db = null; this.note = ''; this.ready = this.start(); }
  async start() {
    if (window.claude?.use) {
      window.claude.use('db').then((d) => { this.db = d; }).catch(() => {});
      const r = await window.claude.use('room').catch(() => null);
      if (r) { this.kind = 'claude'; this.raw = r; this.lobby = new ClaudeRoom(r); r.onPeers(() => {}, () => { this.kind = 'off'; this.lobby = null; this.note = 'The connection to other racers ended. Reload to try again.'; }); return; }
      this.note = 'Online racing needs you to be signed in, and invited by whoever owns this page.'; return;
    }
    if (/^https?:$/.test(location.protocol) && await this.openSocket()) { this.kind = 'server'; this.lobby = await this.wireJoin('lobby'); return; }
    if ('BroadcastChannel' in window) { this.openTabs(); this.kind = 'local'; this.lobby = await this.wireJoin('lobby'); }
  }
  openSocket() {
    return new Promise((done) => {
      let ws; try { ws = new WebSocket(location.origin.replace(/^http/, 'ws') + '/ws'); } catch { return done(false); }
      const t = setTimeout(() => done(false), 2500);
      ws.onopen = () => { clearTimeout(t); this.ws = ws; this.wire = (o) => ws.readyState === 1 && ws.send(JSON.stringify(o)); done(true); };
      ws.onerror = () => { clearTimeout(t); done(false); };
      ws.onmessage = (e) => { let d; try { d = JSON.parse(e.data); } catch { return; } this.hear(d); };
      ws.onclose = () => { if (this.kind === 'server') { this.kind = 'off'; this.lobby = null; this.note = 'Lost the race server. Reload to reconnect.'; } };
    });
  }
  openTabs() {
    this.id = Math.random().toString(36).slice(2, 12); const bc = new BroadcastChannel('kartracer'), mine = new Set(), seen = new Map();
    this.wire = (o) => {
      if (o.a === 'join') { mine.add(o.r); queueMicrotask(() => this.hear({ a: 'in', r: o.r, id: this.id, peers: [] })); bc.postMessage({ a: 'hello', r: o.r, id: this.id }); return; }
      if (o.a === 'leave') { mine.delete(o.r); bc.postMessage({ a: 'left', r: o.r, id: this.id }); return; }
      bc.postMessage({ ...clone(o), id: this.id });
    };
    bc.onmessage = ({ data: d }) => { if (!mine.has(d.r)) return; seen.set(d.id, Date.now()); if (d.a === 'hello') { this.hear({ a: 'p', r: d.r, id: d.id, patch: {} }); bc.postMessage({ a: 'p', r: d.r, id: this.id, patch: this.rooms.get(d.r)?.mine || {} }); } else this.hear(d); };
    setInterval(() => { for (const r of mine) bc.postMessage({ a: 'p', r, id: this.id, patch: {} }); for (const [id, t] of seen) if (Date.now() - t > 6000) { seen.delete(id); for (const r of mine) this.hear({ a: 'left', r, id }); } }, 1500);
    addEventListener('pagehide', () => { for (const r of mine) bc.postMessage({ a: 'left', r, id: this.id }); });
  }
  wireJoin(r) {
    const room = new WireRoom(this, r); this.rooms.set(r, room);
    return new Promise((ok, no) => { room.ok = () => ok(room); room.no = no; this.wire({ a: 'join', r }); setTimeout(() => no(new Error('No answer from the race server.')), 6000); });
  }
  hear(d) {
    const room = this.rooms.get(d.r); if (!room) return;
    if (d.a === 'in') { this.id = d.id; for (const [id, p] of d.peers) if (id !== d.id) room.m.set(id, p); room.ok(); }
    else if (d.a === 'full') { this.rooms.delete(d.r); room.no(new Error('That lobby is full.')); }
    else if (d.a === 'p' && d.id !== this.id) room.m.set(d.id, merge(room.m.get(d.id) || {}, d.patch || {}));
    else if (d.a === 'left') room.m.delete(d.id);
  }
  async join(code) {
    const n = roomName(code); if (n.length < 5) throw new Error('Lobby codes have four letters.');
    if (this.kind === 'claude') { try { return new ClaudeRoom(await this.raw.join(n)); } catch (e) { throw new Error(e?.code === 'not_permitted' ? 'You are not allowed to join lobbies on this page.' : 'Could not reach that lobby. Try again.'); } }
    if (this.kind === 'server' || this.kind === 'local') return this.wireJoin(n);
    throw new Error(this.note || 'You are offline.');
  }

  // Shared tracks and lap records. Falls back to this device only.
  async list(col, board) {
    try {
      if (this.db) { let q = this.db.collection(col); if (board) q = q.where('board', '==', board).orderBy('time'); return (await q.limit(40).get()).docs.map((d) => d.data()); }
      if (this.kind === 'server') return await (await fetch('/api/' + col + (board ? '?board=' + encodeURIComponent(board) : ''))).json();
    } catch { /* fall through */ }
    const all = Object.values(LS.get('shared.' + col, {})); return board ? all.filter((r) => r.board === board).sort((a, b) => a.time - b.time) : all;
  }
  async put(col, id, rec) {
    try {
      if (this.db) { await this.db.doc(col + '/' + id).set(rec); return 'shared'; }
      if (this.kind === 'server') { const r = await fetch('/api/' + col + '/' + id, { method: 'PUT', body: JSON.stringify(rec) }); if (r.ok) return 'shared'; }
    } catch { /* viewers may not be allowed to write: keep it here */ }
    const a = LS.get('shared.' + col, {}); a[id] = rec; LS.set('shared.' + col, a); return 'device';
  }
}
