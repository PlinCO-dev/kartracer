// Serves the game and relays online races. No accounts: a lobby code is enough.
//   npm install && npm start      (PORT and DATA_DIR are optional)
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { WebSocketServer } from 'ws';

const ROOT = path.dirname(fileURLToPath(import.meta.url)), PORT = +process.env.PORT || 8080;
const DATA = process.env.DATA_DIR || path.join(ROOT, 'data'), FILE = path.join(DATA, 'db.json');
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.webmanifest': 'application/manifest+json', '.svg': 'image/svg+xml', '.png': 'image/png', '.jpg': 'image/jpeg', '.webp': 'image/webp', '.txt': 'text/plain; charset=utf-8', '.woff2': 'font/woff2' };
const PUBLIC = /^\/(index\.html|style\.css|manifest\.webmanifest|icon\.svg|sw\.js|src\/[\w-]+\.js|tex\/[\w-]+\.(?:jpg|webp)|vendor\/[\w.-]+)$/;

let db = { tracks: {}, laps: {} }, timer = null;
try { db = { ...db, ...JSON.parse(fs.readFileSync(FILE, 'utf8')) }; } catch { /* first run */ }
const save = () => { clearTimeout(timer); timer = setTimeout(() => { fs.mkdirSync(DATA, { recursive: true }); fs.writeFileSync(FILE + '.tmp', JSON.stringify(db)); fs.renameSync(FILE + '.tmp', FILE); }, 800); };
const json = (res, code, o) => { res.writeHead(code, { 'content-type': 'application/json', 'cache-control': 'no-store' }); res.end(JSON.stringify(o)); };

const server = http.createServer((req, res) => {
  const url = new URL(req.url, 'http://x'), m = url.pathname.match(/^\/api\/(tracks|laps)(?:\/([\w.-]{1,120}))?$/);
  if (m) {
    const col = db[m[1]];
    if (req.method === 'GET' && !m[2]) {
      let rows = Object.values(col); const b = url.searchParams.get('board'); if (b) rows = rows.filter((r) => r.board === b).sort((p, q) => p.time - q.time);
      return json(res, 200, rows.slice(0, 60));
    }
    if (req.method === 'PUT' && m[2] && m[2] !== '__proto__') {
      let body = ''; req.on('data', (c) => { body += c; if (body.length > 24000) req.destroy(); });
      return void req.on('end', () => {
        let o; try { o = JSON.parse(body); } catch { return json(res, 400, { error: 'bad json' }); }
        if (!o || typeof o !== 'object' || Array.isArray(o)) return json(res, 400, { error: 'bad record' });
        const old = Object.hasOwn(col, m[2]) ? col[m[2]] : null;
        if (!old && Object.keys(col).length >= 4000) return json(res, 507, { error: 'full' });
        if (m[1] === 'laps') { if (!(o.time > 3 && o.time < 600)) return json(res, 400, { error: 'bad time' }); if (old && old.time <= o.time) return json(res, 200, { kept: true }); }
        if (m[1] === 'tracks' && old && old.owner !== o.owner) return json(res, 403, { error: 'not yours' });
        col[m[2]] = o; save(); json(res, 200, { ok: true });
      });
    }
    return json(res, 405, { error: 'method' });
  }
  const p = url.pathname === '/' ? '/index.html' : url.pathname;
  if (req.method !== 'GET' || !PUBLIC.test(p)) { res.writeHead(404); return res.end('Not found'); }
  fs.readFile(path.join(ROOT, p), (e, buf) => { if (e) { res.writeHead(404); return res.end('Not found'); } res.writeHead(200, { 'content-type': TYPES[path.extname(p)] || 'application/octet-stream', 'cache-control': 'no-cache' }); res.end(buf); });
});

// Rooms hold one small public object per racer and pass changes along. Nothing is stored.
const rooms = new Map(), wss = new WebSocketServer({ server, path: '/ws', maxPayload: 8192 });
const send = (ws, o) => { if (ws.readyState === 1 && ws.bufferedAmount < 1e6) ws.send(JSON.stringify(o)); };
const leave = (ws, r) => { const room = rooms.get(r); if (!room?.delete(ws)) return; ws.rooms.delete(r); for (const o of room.keys()) send(o, { a: 'left', r, id: ws.id }); if (!room.size) rooms.delete(r); };
wss.on('connection', (ws) => {
  ws.id = crypto.randomBytes(8).toString('hex'); ws.rooms = new Set(); ws.alive = true; ws.budget = 120; ws.on('pong', () => { ws.alive = true; }); ws.on('error', () => {});
  ws.on('message', (buf) => {
    if (--ws.budget < 0) return; let d; try { d = JSON.parse(buf); } catch { return; }
    if (typeof d?.r !== 'string' || !/^[a-z0-9][a-z0-9_.-]{0,47}$/.test(d.r)) return;
    if (d.a === 'join') {
      const room = rooms.get(d.r) || new Map();
      if (d.r !== 'lobby' && room.size >= 12) return send(ws, { a: 'full', r: d.r }); if (ws.rooms.size > 4 || rooms.size > 5000) return;
      rooms.set(d.r, room); room.set(ws, {}); ws.rooms.add(d.r);
      send(ws, { a: 'in', r: d.r, id: ws.id, peers: [...room].map(([o, p]) => [o.id, p]) });
      for (const o of room.keys()) if (o !== ws) send(o, { a: 'p', r: d.r, id: ws.id, patch: {} });
    } else if (d.a === 'p' && d.patch && typeof d.patch === 'object' && !Array.isArray(d.patch)) {
      const room = rooms.get(d.r); if (!room?.has(ws)) return; const next = { ...room.get(ws), ...d.patch };
      for (const k in next) if (next[k] === null) delete next[k]; if (JSON.stringify(next).length > 4096) return;
      room.set(ws, next); for (const o of room.keys()) if (o !== ws) send(o, { a: 'p', r: d.r, id: ws.id, patch: d.patch });
    } else if (d.a === 'leave') leave(ws, d.r);
  });
  ws.on('close', () => { for (const r of [...ws.rooms]) leave(ws, r); });
});
setInterval(() => { for (const ws of wss.clients) ws.budget = Math.min(120, ws.budget + 60); }, 1000).unref();
setInterval(() => { for (const ws of wss.clients) { if (!ws.alive) { ws.terminate(); continue; } ws.alive = false; ws.ping(); } }, 20000).unref();
server.listen(PORT, () => console.log(`Kartracer is running at http://localhost:${PORT}`));
