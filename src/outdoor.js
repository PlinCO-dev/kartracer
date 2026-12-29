// Outdoor circuit: worn asphalt, painted edges, kerbs, grass banks, teal barriers,
// hoardings, floodlights, a grandstand and a tree line. Built around any outdoor track.
import * as T from '../vendor/three.module.min.js';
import { TEX } from './tex.js';
import { KERB, wrap } from './track.js';

const FONT = '"Saira Condensed", Impact, sans-serif';
export function sky() {
  const g = new T.SphereGeometry(600, 32, 20), m = new T.ShaderMaterial({ side: T.BackSide, depthWrite: false, fog: false, toneMapped: false, uniforms: {}, vertexShader: 'varying vec3 d; void main(){ d = normalize(position); gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.); }',
    fragmentShader: `varying vec3 d;
      float h(vec2 p){ return fract(sin(dot(p, vec2(127.1,311.7)))*43758.5453); }
      float n(vec2 p){ vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f); return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+vec2(1,1)),f.x),f.y); }
      float fb(vec2 p){ float a=.5,s=0.; for(int i=0;i<5;i++){ s+=a*n(p); p=p*2.07+vec2(3.1,1.7); a*=.5; } return s; }
      void main(){ vec3 v=normalize(d); float y=max(v.y,0.); vec3 c=mix(vec3(.80,.89,.95), vec3(.42,.66,.88), pow(min(y*2.6,1.),.6)); c=mix(c, vec3(.20,.42,.72), smoothstep(.25,.95,y));
        vec2 p=v.xz/(y+.16)*1.25; float k=smoothstep(.56,.82,fb(p+vec2(4.,9.)))*smoothstep(.03,.2,y)*.75; c=mix(c, vec3(.97,.98,1.), k);
        float s=max(dot(v, normalize(vec3(-.42,.62,-.5))),0.); c+=vec3(1.,.93,.78)*(pow(s,900.)*3.+pow(s,14.)*.16); if(v.y<0.) c=mix(vec3(.62,.72,.70), vec3(.24,.30,.14), min(1.,-v.y*6.)); gl_FragColor=vec4(pow(c, vec3(1.)),1.);
        #include <colorspace_fragment>
      }` });
  const s = new T.Mesh(g, m); s.renderOrder = -10; s.frustumCulled = false; return s;
}

export function buildOutdoor(v, tr, ln, { low, L, inst, canvas, tex, banner, lathe, rng }) {
  const G = v.group, S = v.sky, r = rng(77), { x, y, tx, ty, N, hw, ds, run } = tr, b = tr.box, PAD = 95, X0 = b[0] - PAD, X1 = b[2] + PAD, Z0 = b[1] - PAD, Z1 = b[3] + PAD, W = X1 - X0, D = Z1 - Z0;
  v.bounds = { X0, X1, Z0, Z1, CX: (X0 + X1) / 2, CZ: (Z0 + Z1) / 2, W, D };
  const step = Math.max(2, Math.round(2.2 / ds)), cs = []; for (let i = 0; i < N; i += step) cs.push(x[i], y[i]);
  const dist = (px, pz) => { let m = 1e9; for (let i = 0; i < cs.length; i += 2) { const d = (cs[i] - px) ** 2 + (cs[i + 1] - pz) ** 2; if (d < m) m = d; } return Math.sqrt(m); };
  const at = (i, o) => { const q = wrap(i, N); return [x[q] - ty[q] * o, y[q] + tx[q] * o]; }, n2 = (a, c) => { const h = (i, j) => { const s = Math.sin(i * 127.1 + j * 311.7) * 43758.5453; return s - Math.floor(s); }, i = Math.floor(a), j = Math.floor(c), f = a - i, g = c - j, u = f * f * (3 - 2 * f), w = g * g * (3 - 2 * g); return (h(i, j) * (1 - u) + h(i + 1, j) * u) * (1 - w) + (h(i, j + 1) * (1 - u) + h(i + 1, j + 1) * u) * w; };
  const edge = hw + 8.6, sm = (a, c, q) => { const t = Math.max(0, Math.min(1, (q - a) / (c - a))); return t * t * (3 - 2 * t); }, land = (px, pz, d) => sm(edge + 5, edge + 26, d) * (1.6 + 5.2 * n2(px / 46 + 9, pz / 46 + 3)) + sm(edge + 40, edge + 85, d) * 5 * n2(px / 70, pz / 70);

  // Ground. World-space texture, with larger patches of tint so the repeat does not show.
  const cell = low ? 6 : 4, nx = Math.ceil(W / cell), nz = Math.ceil(D / cell), P = [], U = [], C = [], I = [];
  for (let j = 0; j <= nz; j++) for (let i = 0; i <= nx; i++) { const px = X0 + W * i / nx, pz = Z0 + D * j / nz, d = dist(px, pz), q = 0.72 + 0.5 * n2(px / 13, pz / 13) * n2(px / 5 + 7, pz / 5), e = n2(px / 21 + 40, pz / 21); P.push(px, -0.035 + land(px, pz, d), pz); U.push(px / 5.3, pz / 5.3); C.push(q * (1.08 + e * 0.3), q * (1.06 + e * 0.1), q * 0.92); }
  for (let j = 0; j < nz; j++) for (let i = 0; i < nx; i++) { const a = j * (nx + 1) + i; I.push(a, a + nx + 1, a + 1, a + 1, a + nx + 1, a + nx + 2); }
  const surf = (p, u, c, id, mat, o = {}) => { const g = new T.BufferGeometry(), F = T.Float32BufferAttribute; g.setAttribute('position', new F(p, 3)); g.setAttribute('uv', new F(u, 2)); if (c) g.setAttribute('color', new F(c, 3)); { let up = 0; for (let i = 0; i < Math.min(id.length, 90); i += 3) { const [a, b2, c2] = [id[i] * 3, id[i + 1] * 3, id[i + 2] * 3]; up += (p[b2 + 2] - p[a + 2]) * (p[c2] - p[a]) - (p[b2] - p[a]) * (p[c2 + 2] - p[a + 2]); } if (up < 0) for (let i = 0; i < id.length; i += 3) { const q = id[i]; id[i] = id[i + 1]; id[i + 1] = q; } } g.setIndex(id); g.computeVertexNormals(); const m = new T.Mesh(g, mat); m.receiveShadow = true; Object.assign(m, o); G.add(m); return m; };
  surf(P, U, C, I, new T.MeshStandardMaterial({ map: TEX.grass, vertexColors: true, roughness: 1 }));

  // Asphalt ribbon, darkened where tyres run. Without a solved line the middle is darkened instead.
  { const p = [], u = [], c = [], id = [], q = Math.max(1, Math.round(1 / ds)), M = Math.floor(N / q), K = 14; for (let i = 0; i <= M; i++) { const s = (i % M) * q, lo = ln ? ln.o[Math.floor(s * ds / ln.h) % ln.M] : 0; for (let j = 0; j <= K; j++) { const o = (j / K * 2 - 1) * (hw + 0.12), [a, z] = at(s, o), g = Math.exp(-(((o - lo) / 1.5) ** 2)), t = 0.97 + 0.16 * (n2(a / 9, z / 9) - 0.5) - 0.42 * g + 0.05 * Math.sin(o * 5 + n2(a / 20, z / 20) * 6) * (1 - g); p.push(a, 0, z); u.push(a / 2.5, z / 2.5); c.push(t * 1.03, t, t * 0.97); } if (i < M) for (let j = 0; j < K; j++) { const e = i * (K + 1) + j; id.push(e, e + K + 1, e + 1, e + 1, e + K + 1, e + K + 2); } }
    const m = surf(p, u, c, id, new T.MeshStandardMaterial({ map: TEX.asphalt, normalMap: TEX.asphaltN, normalScale: new T.Vector2(0.42, 0.42), vertexColors: true, roughness: 0.86, side: T.DoubleSide })); m.geometry.attributes.normal.array.forEach((_, i, a) => { a[i] = i % 3 === 1 ? 1 : 0; }); }

  // White edge lines, scuffed by tyres.
  const worn = tex(canvas(256, 64, (g, w, h) => { g.fillStyle = '#e8e8e4'; g.fillRect(0, 0, w, h); for (let i = 0; i < 700; i++) { g.fillStyle = `rgba(70,70,72,${0.05 + r() * 0.25})`; g.fillRect(r() * w, r() * h, 1 + r() * 7, 1 + r() * 1.5); } }), [1, 1]);
  { const p = [], u = [], id = []; let k = 0; for (const s of [-1, 1]) for (let i = 0; i <= N; i += 2) { for (const o of [hw - 0.2, hw - 0.03]) { const [a, z] = at(i, s * o); p.push(a, 0.008, z); u.push(i * ds / 3, o > hw - 0.1 ? 1 : 0); } if (i + 2 <= N) id.push(k, k + 2, k + 1, k + 1, k + 2, k + 3); k += 2; } surf(p, u, null, id, new T.MeshStandardMaterial({ map: worn, roughness: 0.7, side: T.DoubleSide, polygonOffset: true, polygonOffsetFactor: -1 })); }

  // Kerbs: raised, ramped and painted red and white in metre blocks.
  { const p = [], u = [], c = [], id = [], red = new T.Color('#a8201a'), wh = new T.Color('#d9d7d0'), pf = [[0, 0.004], [0.12, 0.028], [0.72, 0.05], [0.88, 0.036], [KERB, -0.03]], bl = Math.round(1.1 / ds); let k = 0;
    for (const s of [0, 1]) { const sg = s ? 1 : -1; for (let i = 0; i < N; i++) if (tr.kerb[s][i]) { let e = 99; for (let q = 0; q < 14; q++) if (!tr.kerb[s][wrap(i + q, N)] || !tr.kerb[s][wrap(i - q, N)]) { e = q; break; } const taper = (a) => Math.min(1, a / 9), col = Math.floor(i / bl) % 2 ? red : wh; for (const [j, t] of [[i, taper(e)], [i + 1, taper(e)]]) for (const [o, h] of pf) { const [a, z] = at(j, sg * (hw + o * (0.35 + 0.65 * t))); p.push(a, h * t + (o === KERB ? 0 : 0.004), z); u.push(j * ds / 2.2, o); const q = 0.82 + 0.3 * n2(a * 2, z * 2); c.push(col.r * q, col.g * q, col.b * q); } for (let q = 0; q < 4; q++) id.push(k + q, k + 5 + q, k + q + 1, k + q + 1, k + 5 + q, k + 6 + q); k += 10; } }
    if (k) surf(p, u, c, id, new T.MeshStandardMaterial({ map: worn, vertexColors: true, roughness: 0.62, side: T.DoubleSide })); }

  // Barriers: runs of teal plastic blocks, broken up by banded tyre walls.
  const teal = [], tyre = [], band = [], ads = [], fence = [];
  for (const s of [0, 1]) {
    const sg = s ? 1 : -1, pts = Array.from({ length: N }, (_, i) => at(i, sg * (hw + run[s][i] + 0.42))); let acc = 0, pv = pts[0], cnt = 0, sect = 0;
    for (let i = 1; i <= N; i++) {
      const q = pts[i % N], d = Math.hypot(q[0] - pv[0], q[1] - pv[1]); if (d < 1.5) continue; acc += d; const px = (q[0] + pv[0]) / 2, pz = (q[1] + pv[1]) / 2, an = -Math.atan2(q[1] - pv[1], q[0] - pv[0]) + (sg < 0 ? Math.PI : 0), out = dist(px + (-ty[i % N]) * sg * 14, pz + tx[i % N] * sg * 14) > hw + run[s][i % N] + 13; pv = q; cnt++;
      if (cnt % 22 === 0) sect = r() < 0.34 ? 1 : 0;
      if (sect) { for (const o of [-0.5, 0, 0.5]) { const ax = px + Math.cos(an) * o * d * 0.66, az = pz - Math.sin(an) * o * d * 0.66; tyre.push({ p: [ax, 0.04, az], c: cnt % 6 < 1 ? '#d9d8d2' : '#232325' }); } band.push({ p: [px - tx[i % N] * 0 + ty[i % N] * sg * 0.31, 0.4, pz - tx[i % N] * sg * 0.31], r: [0, an, 0], s: [d * 1.02, 0.42, 0.03] }); } else teal.push({ p: [px, 0.4, pz], r: [0, an + (r() - 0.5) * 0.03, 0], s: [d * 0.985, 1, 1], c: new T.Color('#0d8d74').multiplyScalar(0.86 + r() * 0.26).getStyle() });
      if (out) { const e = 2.4, fx = px - ty[i % N] * sg * e, fz = pz + tx[i % N] * sg * e; if (dist(fx, fz) > hw + run[s][i % N] + e - 0.4) { fence.push([fx, fz, an, d, land(fx, fz, dist(fx, fz))]); if (cnt % 5 === 2) ads.push([px - ty[i % N] * sg * 1.5, pz + tx[i % N] * sg * 1.5, an]); } }
    }
  }
  const blk = new T.ExtrudeGeometry((() => { const s = new T.Shape(); s.moveTo(-0.3, -0.4); s.lineTo(0.3, -0.4); s.lineTo(0.27, 0.05); s.lineTo(0.2, 0.34); s.quadraticCurveTo(0.18, 0.41, 0.1, 0.41); s.lineTo(-0.1, 0.41); s.quadraticCurveTo(-0.18, 0.41, -0.2, 0.34); s.lineTo(-0.27, 0.05); s.closePath(); return s; })(), { depth: 0.97, bevelEnabled: true, bevelSize: 0.02, bevelThickness: 0.015, bevelSegments: 1, curveSegments: 3 }).translate(0, 0, -0.485).rotateY(Math.PI / 2);
  const cast = (m, on = !low) => { if (m) { m.castShadow = on; m.receiveShadow = true; } return m; }; cast(inst(blk, L('#fff', { roughness: 0.55 }), teal)); cast(inst(new T.LatheGeometry([[0.24, 0], [0.29, 0.06], [0.29, 0.19], [0.24, 0.25], [0.29, 0.31], [0.29, 0.44], [0.24, 0.5], [0.29, 0.56], [0.29, 0.69], [0.24, 0.75], [0.15, 0.73]].map((q) => new T.Vector2(...q)), low ? 8 : 11), L('#fff', { roughness: 0.92 }), tyre)); inst(new T.BoxGeometry(1, 1, 1), L('#1a1a1c', { roughness: 0.8 }), band);

  // Hoardings and catch fence on the outside of the circuit.
  const boards = Array.from({ length: 6 }, (_, i) => new T.MeshStandardMaterial({ map: banner(i), roughness: 0.6 })); ads.forEach(([a, z, an], i) => { const m = new T.Mesh(new T.BoxGeometry(5.6, 1.25, 0.08), [...Array(4).fill(boards[0]), boards[i % 6], boards[i % 6]]); m.position.set(a, 0.95, z); m.rotation.y = an + Math.PI; G.add(m); });
  { const net = tex(canvas(64, 64, (g) => { g.strokeStyle = 'rgba(40,60,52,.95)'; g.lineWidth = 3; g.beginPath(); g.moveTo(0, 0); g.lineTo(64, 64); g.moveTo(64, 0); g.lineTo(0, 64); g.stroke(); }), [1, 1]), p = [], u = [], id = [], post = []; let k = 0; fence.forEach(([a, z, an, d, h], i) => { const c = Math.cos(an) * d / 2, s = -Math.sin(an) * d / 2; p.push(a - c, h, z - s, a + c, h, z + s, a - c, h + 2.5, z - s, a + c, h + 2.5, z + s); const w = d * 5; u.push(0, 0, w, 0, 0, 12, w, 12); id.push(k, k + 1, k + 2, k + 1, k + 3, k + 2); k += 4; if (i % 2 === 0) post.push({ p: [a, h + 1.3, z], s: [0.055, 2.6, 0.055] }); });
    if (k && !low) surf(p, u, null, id, new T.MeshStandardMaterial({ map: net, transparent: true, depthWrite: false, side: T.DoubleSide, roughness: 0.8 }), { receiveShadow: false }); inst(new T.BoxGeometry(1, 1, 1), L('#22483a'), post); }

  // Grass blades beside the track, thickest near the edge.
  { const n = low ? 1800 : 11000, a = [], q = new T.PlaneGeometry(1, 1).translate(0, 0.5, 0), p2 = q.clone().rotateY(Math.PI / 2), g = new T.BufferGeometry(); for (const k of ['position', 'normal', 'uv']) g.setAttribute(k, new T.Float32BufferAttribute([...q.toNonIndexed().attributes[k].array, ...p2.toNonIndexed().attributes[k].array], k === 'uv' ? 2 : 3)); const nn = g.attributes.normal.array; for (let i = 0; i < nn.length; i += 3) { nn[i] = nn[i + 2] = 0; nn[i + 1] = 1; }
    for (let i = 0; i < n; i++) { const s = r() > 0.5 ? 1 : 0, j = Math.floor(r() * N), w = run[s][j], o = (tr.kerb[s][j] ? KERB + 0.08 : 0.06) + (r() ** 1.7) * Math.max(0, w - 0.4 - (tr.kerb[s][j] ? KERB : 0)); if (o > w) continue; const [a1, z1] = at(j, (s ? 1 : -1) * (hw + o)), h = 0.05 + r() * 0.09; a.push({ p: [a1, -0.04, z1], r: [0, r() * 3, 0], s: [0.1 + r() * 0.12, h * 0.8, 0.1 + r() * 0.12], c: new T.Color(1.0 + r() * 0.35, 1.02 + r() * 0.22, 0.7 + r() * 0.25) }); }
    const m = inst(g, new T.MeshBasicMaterial({ map: TEX.tuft, alphaTest: 0.35, side: T.DoubleSide }), a); if (m) m.receiveShadow = true; }

  // Trees: photographic cards crossed in pairs, each with a soft shadow on the bank.
  { const kinds = [[], [], [], []], sh = [], want = low ? 200 : 520; for (let q = 0, k = 0; k < want && q < want * 14; q++) { const px = X0 + r() * W, pz = Z0 + r() * D, d = dist(px, pz); if (d < edge + 11 || n2(px / 32 + 50, pz / 32) < 0.4 || (v.stand && Math.hypot(px - v.stand[0], pz - v.stand[1]) < 34)) continue; const t = Math.floor(r() * 4), h = t === 3 ? 3 + r() * 3 : 8 + r() * 6, y0 = land(px, pz, d); kinds[t].push({ p: [px, y0 - 0.15, pz], r: [0, r() * 3, 0], s: [h * (0.95 + r() * 0.2), h, h * (0.95 + r() * 0.2)], c: new T.Color(0.86 + r() * 0.24, 0.9 + r() * 0.18, 0.78 + r() * 0.2).getStyle() }); sh.push({ p: [px + 1.2, y0 + 0.12, pz + 1.6], s: [h * 0.9, 1, h * 0.8] }); k++; }
    kinds.forEach((a, t) => { const g = new T.BufferGeometry(), p = [], u = [], n = [], u0 = (t % 2) / 2, v0 = t < 2 ? 0.5 : 0; for (const an of [0, 1.047, 2.094]) { const c = Math.cos(an) / 2, s = Math.sin(an) / 2; for (const [e, f] of [[-1, 0], [1, 0], [1, 1], [-1, 0], [1, 1], [-1, 1]]) { p.push(e * c, f, e * s); u.push(u0 + (e + 1) / 4, v0 + f / 2); n.push(e * c * 0.7, 0.75, e * s * 0.7); } } g.setAttribute('position', new T.Float32BufferAttribute(p, 3)); g.setAttribute('uv', new T.Float32BufferAttribute(u, 2)); g.setAttribute('normal', new T.Float32BufferAttribute(n, 3)); inst(g, new T.MeshBasicMaterial({ map: TEX.trees, alphaTest: 0.42, side: T.DoubleSide }), a); });
    inst(new T.PlaneGeometry(1, 1).rotateX(-Math.PI / 2), new T.MeshBasicMaterial({ map: v.blob, transparent: true, depthWrite: false, opacity: 0.5 }), sh); }

  // Floodlight masts with yellow feet.
  { const m = [], f = [], h = []; for (let i = 0; i < N; i += Math.round(62 / ds)) for (const s of [0, 1]) { const o = (s ? 1 : -1) * (hw + run[s][i] + 4), [a, z] = at(i, o); if (dist(a, z) < Math.abs(o) - 0.6) continue; const y0 = land(a, z, dist(a, z)); m.push({ p: [a, y0 + 5.5, z], s: [0.13, 11, 0.13], c: '#8f979c' }); f.push({ p: [a, y0 + 0.8, z], s: [0.34, 1.6, 0.34], c: '#e2b714' }); m.push({ p: [a, y0 + 11, z], s: [2.6, 0.08, 0.08], c: '#8f979c' }); for (const q of [-1.1, -0.4, 0.4, 1.1]) h.push({ p: [a + q, y0 + 11.2, z], s: [0.42, 0.26, 0.3], c: '#33383c' }); break; } cast(inst(new T.CylinderGeometry(0.5, 0.5, 1, 10), L('#fff', { roughness: 0.6 }), [...m.filter((q) => q.s[1] > 1), ...f])); inst(new T.BoxGeometry(1, 1, 1), L('#fff', { roughness: 0.6 }), [...h, ...m.filter((q) => q.s[1] < 1)]); }

  // Grandstand with a crowd, or a pit building where there is less room.
  if (v.stand) {
    const [a, z, an] = v.stand, q = new T.Group(); q.position.set(a, 0, z); q.rotation.y = an; G.add(q); const bx = [], ppl = [], hd = [], LEN = 40;
    for (let i = 0; i < 8; i++) { bx.push({ p: [0, 0.25 + i * 0.24, i * 0.85], s: [LEN, 0.5 + i * 0.48, 0.85], c: i % 2 ? '#a9a9a5' : '#9c9d9a' }); for (let e = -LEN / 2 + 0.6; e < LEN / 2; e += 0.62) if (r() < 0.66) { const hy = 0.5 + i * 0.48; ppl.push({ p: [e + r() * 0.1, hy + 0.36, i * 0.85 + 0.1], r: [0, r() - 0.5, 0], s: [0.4, 0.62, 0.28], c: ['#c7362e', '#2c56a8', '#e8e6df', '#23262b', '#e3b62a', '#3d7b56', '#8a8f98', '#d77f35'][Math.floor(r() * 8)] }); hd.push({ p: [e + r() * 0.1, hy + 0.8, i * 0.85 + 0.08], c: ['#e1b48f', '#8d5b3c', '#c98f66', '#f0cbaa'][Math.floor(r() * 4)] }); } }
    for (let e = -LEN / 2; e <= LEN / 2; e += 8) bx.push({ p: [e, 3.6, 7.3], s: [0.22, 7.2, 0.22], c: '#d7dadb' }); bx.push({ p: [0, 7.3, 3.1], s: [LEN + 2, 0.18, 10.4], c: '#dfe2e2' }, { p: [0, 7.05, -2.1], s: [LEN + 2, 0.7, 0.12], c: '#0d7a66' }, { p: [0, 3.2, 7.6], s: [LEN, 6.4, 0.15], c: '#c9cbc8' });
    cast(inst(new T.BoxGeometry(1, 1, 1), L('#fff', { roughness: 0.85 }), bx, q)); inst(new T.CapsuleGeometry(0.42, 0.3, 2, 6), L('#fff', { roughness: 0.95 }), ppl, q); inst(new T.SphereGeometry(0.115, 8, 6), L('#fff', { roughness: 0.8 }), hd, q);
  }
  // Marshal cones at a few exits.
  { const c = [], w = []; for (const t of tr.turns.slice(0, 5)) for (let i = 0; i < 4; i++) { const s = t.sg > 0 ? 0 : 1, j = wrap(t.b + Math.round((15 + i * 3) / ds), N), o = hw + Math.min(run[s][j] - 0.5, 2.6); if (o < hw + 1.2) continue; const [a, z] = at(j, (s ? 1 : -1) * o); c.push({ p: [a, 0.2, z] }); w.push({ p: [a, 0.24, z] }); } inst(new T.ConeGeometry(0.13, 0.46, 12), L('#e8541c', { roughness: 0.6 }), c); inst(new T.CylinderGeometry(0.066, 0.092, 0.1, 12), L('#f0efe9'), w); }
  return dist;
}
// A flat stretch outside the start line big enough for the stand.
export function standSpot(tr) {
  const { x, y, tx, ty, N, hw, ds, run } = tr; const far = (a, z) => { let m = 1e9; for (let i = 0; i < N; i += 5) m = Math.min(m, (x[i] - a) ** 2 + (y[i] - z) ** 2); return Math.sqrt(m); };
  for (let k = 0; k < N; k += Math.round(6 / ds)) { const i = wrap(k + Math.round(10 / ds), N); if (Math.abs(tr.k[i]) > 0.004) continue; for (const s of [0, 1]) { const sg = s ? 1 : -1, o = hw + run[s][i] + 5, c = [x[i] - ty[i] * sg * o, y[i] + tx[i] * sg * o]; let ok = true; for (const l of [-21, 0, 21]) for (const d of [0, 9]) if (far(c[0] + tx[i] * l - ty[i] * sg * d, c[1] + ty[i] * l + tx[i] * sg * d) < hw + run[s][i] + 3.6) ok = false; if (ok) return [c[0], c[1], -Math.atan2(ty[i], tx[i]) + (sg > 0 ? 0 : Math.PI)]; } } return null;
}
