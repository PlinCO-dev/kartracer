"""Builds the six optional helmets from the outlines in helmet_shapes.py: assets/models/helmets/<name>.glb and
assets/textures/helmets/<name>.png. Run from godot/: python tools/make_helmets.py

At every height the shell is an egg-shaped ring, and each ring's length is solved so that, seen from the reference
picture's angle, its two ends land exactly on the traced outline. Only the width is not in the picture; it follows a
normal adult shell. Panels, paint and fittings are placed by looking up where a point falls in the picture, and the
right side mirrors the left. Head-bone space: x forward, y up, z right, metres."""
import json, os, struct
import numpy as np
from PIL import Image, ImageColor, ImageDraw
from scipy.interpolate import PchipInterpolator
from scipy.ndimage import gaussian_filter1d
from helmet_shapes import SHAPES, YAW

C, S = np.cos(np.radians(YAW)), np.sin(np.radians(YAW))
WIDE = 128.0                     # half width, mm
P = 2.15; Q = P / (P - 1)        # roundness of a ring
CROWN, MID = .223, .033          # where the old helmet's top and middle are
VISOR_OUT = 2.6
NA, NR = 112, 140                # around one side, crown to base
TEX = (2048, 1696); BOX = (372, 308)
NOSE = .2                        # radians: pictures bend smoothly across the front centre line, where the two sides meet
COL = {"black": (.012, .012, .014), "silver": (.62, .62, .63), "gold": (.50, .33, .12)}

def spline(pts, n=1500):
    p = np.array(pts, float); t = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T) ** .6)]; s = np.linspace(0, t[-1], n)
    return np.stack([PchipInterpolator(t, p[:, 0])(s), PchipInterpolator(t, p[:, 1])(s)], 1)

def sdf(poly, X, Y):
    """Signed distance to a polygon, positive inside."""
    p = np.array(poly, float); q = np.roll(p, -1, 0); d = np.full(X.shape, 1e9); inside = np.zeros(X.shape, bool)
    for (ax, ay), (bx, by) in zip(p, q):
        ex, ey = bx - ax, by - ay
        t = np.clip(((X - ax) * ex + (Y - ay) * ey) / max(ex * ex + ey * ey, 1e-9), 0, 1)
        d = np.minimum(d, np.hypot(X - ax - t * ex, Y - ay - t * ey))
        hit = (ay > Y) != (by > Y)
        inside ^= hit & (X < ax + ex * (Y - ay) / (ey if ey else 1e-9))
    return np.where(inside, d, -d)

class Helmet:
    def __init__(h, d):
        h.d = d; sil = spline(d["sil"]); i = sil[:, 1].argmin(); h.top = sil[i, 1]; h.bot = sil[:, 1].max(); y = np.linspace(h.top, h.bot, 700); h.y = y
        front, back = sil[:i + 1], sil[i:]
        ext = lambda c, f: np.array([crossing(c, v, f) for v in y])
        h.L, h.R = ext(front, min), ext(back, max)
        m = gaussian_filter1d((h.L + h.R) / 2, 40, mode="nearest"); a = np.clip((y - h.top) / 30, 0, 1); a = a * a * (3 - 2 * a); h.M = (h.L + h.R) / 2 * (1 - a) + m * a
        u = np.clip((y - h.top) / 125, 0, 1); w = WIDE * (1 - (1 - u) ** 2.25) ** (1 / 2.25)
        low = np.clip((y - h.top - 150) / 115, 0, 1); w *= 1 - .15 * low * low * (3 - 2 * low)
        h.W = np.minimum(w, .97 * np.minimum(h.M - h.L, h.R - h.M) / S)
        v = np.array(d["visor_front"], float); fv = np.interp(y, v[:, 1], v[:, 0]); g = (v[-1, 0] - v[0, 0]) / (v[-1, 1] - v[0, 1])
        fv = np.where(y < v[0, 1], v[0, 0] + g * (y - v[0, 1]), np.where(y > v[-1, 1], v[-1, 0] + g * (y - v[-1, 1]), fv)); h.LV = np.minimum(fv, h.L - VISOR_OUT)
        far = lambda pts: [(pts[0][0] - 90, pts[0][1])] + list(pts) + [(pts[-1][0] - 90, pts[-1][1])]
        h.port, h.visor = far(spline(d["port"], 90).tolist()), far(spline(d["visor"], 110).tolist())
        h.shift = MID - 0.0005 * (h.section(y).min() + h.section(y).max())
    def ends(h, Y, grow=0., visor=False):
        g = lambda a: np.interp(Y, h.y, a); W = g(h.W); M = g(h.M); f = lambda e: np.maximum(np.maximum(e, W * S * 1.001) ** Q - (W * S) ** Q, 1e-6) ** (1 / Q) / C
        return f(M - g(h.LV if visor else h.L)) + grow, f(g(h.R) - M) + grow, W + grow, -M / C
    def section(h, Y): F, B, W, M = h.ends(Y); return np.stack([M + F, M - B])
    def point(h, a, Y, grow=0., visor=False):
        """Millimetres; a runs from 0 at the front to pi at the back, negative on the right side."""
        F, B, W, M = h.ends(Y, grow, visor); c, s = np.cos(a), np.sin(a); e = 2 / P
        return np.stack([M + np.where(c > 0, F, B) * np.sign(c) * abs(c) ** e, -Y, -W * np.sign(s) * abs(s) ** e], -1)
    def seen(h, p): return -p[..., 0] * C + abs(p[..., 2]) * S           # picture x, on the side the picture shows
    def out(h, p): return np.stack([p[..., 0] * .001 + h.shift, CROWN + (p[..., 1] + h.top) * .001, p[..., 2] * .001], -1)
    def find(h, x, Y, grow=0., visor=False):
        a = np.linspace(0, np.pi, 1500); X = np.maximum.accumulate(h.seen(h.point(np.minimum(np.hypot(a, NOSE), np.pi), np.full(1500, Y), grow, visor))); return np.interp(x, X, a)
    def frame(h, a, Y, grow=0., visor=False):
        e = 1e-3; p = h.point(a, Y, grow, visor); u = h.point(a + e, Y, grow, visor) - h.point(a - e, Y, grow, visor); v = h.point(a, Y + .5, grow, visor) - h.point(a, Y - .5, grow, visor)
        n = np.cross(v, u); n /= np.linalg.norm(n, axis=-1, keepdims=True) + 1e-12; c = p - np.stack([p[..., 0] * 0 - np.interp(Y, h.y, h.M) / C, p[..., 1], p[..., 2] * 0], -1)
        return p, n * np.where((n * c).sum(-1, keepdims=True) < 0, -1, 1)

def crossing(c, v, f):
    k = np.nonzero((c[:-1, 1] - v) * (c[1:, 1] - v) <= 0)[0]
    if not len(k): return c[abs(c[:, 1] - v).argmin(), 0]
    a, b = c[k], c[k + 1]; t = np.where(b[:, 1] != a[:, 1], (v - a[:, 1]) / np.where(b[:, 1] != a[:, 1], b[:, 1] - a[:, 1], 1), 0); return f(a[:, 0] + t * (b[:, 0] - a[:, 0]))

def grid(h, na, nr, grow=0., visor=False, y0=None, y1=None):
    """Ring grid over both sides, with where each vertex falls in the picture."""
    t = np.linspace(0, 1, nr)
    Y = h.top + (h.bot - h.top) * (.35 * t + .65 * (1 - np.cos(t * np.pi / 2)) ** .98) + 1e-3 if y0 is None else np.linspace(y0, y1, nr); Y = np.minimum(Y, h.bot)
    a = np.linspace(-np.pi, np.pi, 2 * na + 1); A, YY = np.meshgrid(a, Y); p = h.point(A, YY, grow, visor)
    X = h.seen(h.point(np.minimum(np.hypot(A, NOSE), np.pi), YY, grow, visor)); X[:, na:] = np.maximum.accumulate(X[:, na:], 1); X[:, :na + 1] = X[:, na:][:, ::-1]
    if y0 is None: p[0] = p[0].mean(0); X[0] = X[0].mean()                  # one point at the crown
    i = np.arange(nr - 1)[:, None] * (2 * na + 1) + np.arange(2 * na); q = np.stack([i, i + 1, i + 2 * na + 2, i + 2 * na + 1], -1).reshape(-1, 4)
    return p, X, YY, np.r_[q[:, [0, 1, 2]], q[:, [0, 2, 3]]]

def normals(p, tri, outward=True):
    s = p.shape; v = p.reshape(-1, 3); f = np.cross(v[tri[:, 1]] - v[tri[:, 0]], v[tri[:, 2]] - v[tri[:, 0]]); n = np.zeros_like(v)
    for k in range(3): np.add.at(n, tri[:, k], f)
    n = n.reshape(s); n[:, [0, -1]] = n[:, [0]] + n[:, [-1]]; n[0] = n[0].sum(0) if len(s) == 3 else n[0]
    return (n / (np.linalg.norm(n, axis=-1, keepdims=True) + 1e-12)).reshape(-1, 3)

def clip(att, tri, f):
    """Keeps the part of a mesh where f > 0, cutting triangles on the line."""
    keep = f[tri] > 0; k = keep.sum(1); out = [tri[k == 3]]; extra = []; n = len(att); memo = {}
    def cut(a, b):
        key = (min(a, b), max(a, b))
        if key not in memo: t = f[a] / (f[a] - f[b]); extra.append(att[a] + (att[b] - att[a]) * t); memo[key] = n + len(extra) - 1
        return memo[key]
    new = []
    for T, K in zip(tri[(k == 1) | (k == 2)], keep[(k == 1) | (k == 2)]):
        one = K.sum() == 1; r = int(np.nonzero(K if one else ~K)[0][0]); a, b, c = T[r], T[(r + 1) % 3], T[(r + 2) % 3]; ab, ac = cut(a, b), cut(a, c)
        new += [(a, ab, ac)] if one else [(ab, b, c), (ab, c, ac)]
    att = np.r_[att, np.array(extra).reshape(-1, att.shape[1])]; tri = np.r_[out[0], np.array(new, int).reshape(-1, 3)]
    use, inv = np.unique(tri, return_inverse=True); return att[use], inv.reshape(-1, 3)

def tube(path, up, r, closed, col, n=10):
    p = np.array(path); t = np.roll(p, -1, 0) - np.roll(p, 1, 0)
    if not closed: t[0], t[-1] = p[1] - p[0], p[-1] - p[-2]
    t /= np.linalg.norm(t, axis=1, keepdims=True); s = np.cross(t, up); s /= np.linalg.norm(s, axis=1, keepdims=True); u = np.cross(s, t); a = np.linspace(0, 2 * np.pi, n, endpoint=False)
    nn = np.cos(a)[None, :, None] * s[:, None] + np.sin(a)[None, :, None] * u[:, None]; v = p[:, None] + nn * r; m = len(p); F = []
    for i in range(m if closed else m - 1):
        j = (i + 1) % m
        for k in range(n): l = (k + 1) % n; F += [(i * n + k, i * n + l, j * n + l), (i * n + k, j * n + l, j * n + k)]
    return v.reshape(-1, 3), nn.reshape(-1, 3), np.array(F), np.tile(col, (m * n, 1))

def disc(p, n, r, hgt, col, seg=22):
    e = np.cross(n, [0, 1, 0]); e /= np.linalg.norm(e); g = np.cross(n, e); a = np.linspace(0, 2 * np.pi, seg, endpoint=False); ring = np.cos(a)[:, None] * e + np.sin(a)[:, None] * g
    prof = [(r, -4), (r, hgt - .9), (r - .9, hgt), (r * .58, hgt), (r * .50, hgt - 1.1), (0, hgt - 1.1)]; V, N, F, K = [], [], [], []
    for (r0, h0), (r1, h1) in zip(prof, prof[1:]):
        nr = ring * (h1 - h0) + n * (r0 - r1); nr /= np.linalg.norm(nr, axis=1, keepdims=True); b = len(V) * seg
        V += [p + ring * r0 + n * h0, p + ring * r1 + n * h1]; N += [nr, nr]; dark = .45 if r1 == 0 else 1.; K += [np.tile(np.array(col) * dark, (seg, 1))] * 2
        for i in range(seg): j = (i + 1) % seg; F += [(b + i, b + j, b + seg + j), (b + i, b + seg + j, b + seg + i)]
    return np.concatenate(V), np.concatenate(N), np.array(F), np.concatenate(K)

def merge(parts):
    V, N, F, K = [], [], [], []; b = 0
    for v, n, f, k in parts: V.append(v); N.append(n); F.append(f + b); K.append(k); b += len(v)
    return np.concatenate(V), np.concatenate(N), np.concatenate(F), np.concatenate(K)

def wind(v, n, f):
    """Front faces follow the normals."""
    g = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]]); bad = (g * n[f].mean(1)).sum(1) < 0; f = f.copy(); f[bad] = f[bad][:, ::-1]
    return f[np.linalg.norm(g, axis=1) > 1e-13]

def build(name):
    d = SHAPES[name]; h = Helmet(d); ox, oy = h.L.min() - 12, h.top - 12
    cutline = lambda X, Y: np.interp(X, *np.array(d["cut"], float).T) - Y
    # shell
    p, X, Y, tri = grid(h, NA, NR); n = normals(p, tri).reshape(p.shape); c = p - np.stack([-np.interp(Y, h.y, h.M) / C, -np.full(Y.shape, h.top + 130.), 0 * Y], -1)
    if (n * c).sum() < 0: n = -n
    lift = np.zeros(X.shape)
    for hgt, _, poly in d["relief"]: t = np.clip(sdf(poly, X, Y) / 4.2 + .3, 0, 1); lift += hgt * t * t * (3 - 2 * t)
    p = p + n * lift[..., None]; m = normals(p, tri).reshape(p.shape); m *= np.sign((m * n).sum())
    uv = np.stack([(X - ox) / BOX[0], (Y - oy) / BOX[1]], -1); f = np.minimum(-sdf(h.port, X, Y), cutline(X, Y))
    att, tr = clip(np.concatenate([h.out(p), m, uv], -1).reshape(-1, 8), tri, f.ravel()); shell = (att[:, :3], att[:, 3:6] / np.linalg.norm(att[:, 3:6], axis=1, keepdims=True), tr, att[:, 6:])
    # visor: clear over the shell, smoked over the eye opening
    p, X, Y, tri = grid(h, 60, 34, VISOR_OUT, True, min(q[1] for q in h.visor) - 2, max(q[1] for q in h.visor) + 2); n = normals(p[:, :], tri).reshape(p.shape)
    a = np.linspace(-np.pi, np.pi, 121); A = np.broadcast_to(a, X.shape); _, n = h.frame(A, Y, VISOR_OUT, True)
    t = np.clip(sdf(h.port, X, Y) / 4 + .5, 0, 1); al = .08 + .55 * t; rgb = np.full(X.shape + (3,), .012)
    if "strip" in d: s = np.clip(sdf(d["strip"], X, Y) / 1.5 + .5, 0, 1); al = al + (1 - al) * s
    att, tr = clip(np.concatenate([h.out(p), n, rgb, al[..., None]], -1).reshape(-1, 10), tri, sdf(h.visor, X, Y).ravel()); visor = (att[:, :3], att[:, 3:6], tr, att[:, 6:])
    # fittings, rubber, lining and the dark balaclava behind the visor
    parts = []; black = np.array(COL["black"])
    for x, y, r, hgt, mat in d["discs"]:
        an = h.find(x, y)
        for s in (1, -1): q, nn = h.frame(np.array(s * an), np.array(float(y))); parts.append(disc(q, nn, r, hgt, COL[mat]))
    side = [(h.find(x, y), y) for x, y in h.port[1:-1]]; ring = [q for q in side if q[0] > .06]; ring = [(0., ring[0][1])] + ring + [(0., ring[-1][1])]
    ring += [(-a_, y) for a_, y in ring[-2:0:-1]]; ar, yr = np.array(ring).T; q, nn = h.frame(ar, yr); parts.append(tube(q - nn * 2.2, nn, 4.4, True, black * 1.6))
    ar = np.linspace(-np.pi, np.pi, 97)[:-1]; yr = np.full(96, h.bot - 10.)
    for _ in range(25):
        xs = h.seen(h.point(np.minimum(np.hypot(ar, NOSE), np.pi), yr)); back = np.interp(yr, h.y, h.R); over = abs(ar) > np.array([h.find(b - .02, v) for b, v in zip(back, yr)]) if _ == 24 else abs(ar) > 2.6
        yr = np.interp(np.where(over, back, xs), *np.array(d["cut"], float).T)
    q, nn = h.frame(ar, yr); parts.append(tube(q - nn * 3.0 + [0, 3.4, 0], nn, 3.6, True, black))
    p, X, Y, tri = grid(h, 40, 44, -13.0); n = -h.frame(np.broadcast_to(np.linspace(-np.pi, np.pi, 81), X.shape), Y)[1]; f = np.minimum(-sdf(h.port, X, Y) - 1, cutline(X, Y) - 1)
    att, tr = clip(np.concatenate([p, n], -1).reshape(-1, 6), tri, f.ravel()); parts.append((att[:, :3], att[:, 3:], tr, np.tile(black * 1.4, (len(att), 1))))
    a, b = np.meshgrid(np.linspace(0, 2 * np.pi, 25), np.linspace(0, np.pi, 15)); u = np.stack([np.cos(a) * np.sin(b), np.cos(b), np.sin(a) * np.sin(b)], -1); k = np.arange(14)[:, None] * 25 + np.arange(24); k = k.ravel()
    mid = np.array([-np.interp(h.top + 120, h.y, h.M) / C + 4, -(h.top + 128), 0]); parts.append(((mid + u * [88, 104, 74]).reshape(-1, 3), u.reshape(-1, 3), np.r_[np.c_[k, k + 1, k + 26], np.c_[k, k + 26, k + 25]], np.tile(black * 1.2, (375, 1))))
    v, n, t, k = merge(parts); rest = (h.out(v), n / (np.linalg.norm(n, axis=1, keepdims=True) + 1e-12), t, np.c_[k, np.ones(len(k))])
    write(name, {"Shell": shell, "Parts": rest, "Visor": visor}); paint(name, d, ox, oy)
    # check: outline of the finished shell against the trace, both as seen in the picture
    y = np.linspace(h.top + 1, h.bot - 14, 200); a = np.linspace(-np.pi, np.pi, 1441); X = np.stack([(lambda q: -q[:, 0] * C - q[:, 2] * S)(h.point(a, np.full(1441, v_))) for v_ in y])
    sh = shell[0]; print("%-10s outline off by at most %.2f px; %d mm long, %d high, %d wide; %d triangles" % (name, max(abs(X.min(1) - np.interp(y, h.y, h.L)).max(), abs(X.max(1) - np.interp(y, h.y, h.R)).max()), *(np.ptp(sh, axis=0) * 1000), len(shell[2]) + len(visor[2]) + len(t)))
    return h

def paint(name, d, ox, oy):
    """Side view of the paint job; alpha is the roughness."""
    k = 2; W, H = TEX[0] * k, TEX[1] * k; f = lambda q: [((x - ox) / BOX[0] * W, (y - oy) / BOX[1] * H) for x, y in q]; rgb = ImageColor.getrgb; a = lambda r: int(r * 255)
    im = Image.new("RGBA", (W, H), rgb(d["base"]) + (a(d["rough"]),)); g = ImageDraw.Draw(im); e = W / BOX[0]
    for q in d["paint"]:
        c = rgb(q[0]) + (a(d["rough"]),)
        if len(q) == 2: g.polygon(f(q[1]), fill=c)
        else:
            r = q[1] * e / 2
            for x, y in f(spline(q[2], 2500)): g.ellipse((x - r, y - r, x + r, y + r), fill=c)
    for hgt, col, poly in d["relief"]:
        if col: g.polygon(f(poly), fill=rgb(col) + (a(.8),))
    t = d["trim"]; g.polygon(f(list(t) + [(t[-1][0] + 60, t[-1][1]), (t[-1][0] + 60, oy + BOX[1] + 9), (t[0][0] - 60, oy + BOX[1] + 9), (t[0][0] - 60, t[0][1])]), fill=(17, 17, 19, a(.6)))
    os.makedirs("assets/textures/helmets", exist_ok=True); im.resize(TEX, Image.LANCZOS).save("assets/textures/helmets/%s.png" % name, optimize=True)

def write(name, meshes):
    gl = {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": []}], "nodes": [], "meshes": [], "accessors": [], "bufferViews": [], "buffers": [{}]}; buf = bytearray()
    def acc(a, ty, ct, tgt=34962, mm=False):
        while len(buf) % 4: buf.append(0)
        gl["bufferViews"].append({"buffer": 0, "byteOffset": len(buf), "byteLength": a.nbytes, "target": tgt}); buf.extend(a.tobytes()); q = {"bufferView": len(gl["bufferViews"]) - 1, "componentType": ct, "count": a.size if ty == "SCALAR" else len(a), "type": ty}
        if mm: q.update(min=a.min(0).tolist(), max=a.max(0).tolist())
        gl["accessors"].append(q); return len(gl["accessors"]) - 1
    F = np.float32
    for i, (k, (v, n, t, x)) in enumerate(meshes.items()):
        t = wind(v, n, t); at = {"POSITION": acc(v.astype(F), "VEC3", 5126, mm=True), "NORMAL": acc(n.astype(F), "VEC3", 5126), ("TEXCOORD_0" if x.shape[1] == 2 else "COLOR_0"): acc(x.astype(F), "VEC2" if x.shape[1] == 2 else "VEC4", 5126)}
        gl["meshes"].append({"name": k, "primitives": [{"attributes": at, "indices": acc(t.astype(np.uint32).ravel(), "SCALAR", 5125, 34963)}]}); gl["nodes"].append({"name": k, "mesh": i}); gl["scenes"][0]["nodes"].append(i)
    while len(buf) % 4: buf.append(0)
    gl["buffers"][0]["byteLength"] = len(buf); js = json.dumps(gl).encode(); js += b" " * (-len(js) % 4); os.makedirs("assets/models/helmets", exist_ok=True)
    open("assets/models/helmets/%s.glb" % name, "wb").write(struct.pack("<III", 0x46546c67, 2, 28 + len(js) + len(buf)) + struct.pack("<II", len(js), 0x4e4f534a) + js + struct.pack("<II", len(buf), 0x4e4942) + bytes(buf))

if __name__ == "__main__":
    for name in SHAPES: build(name)
