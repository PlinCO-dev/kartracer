"""Builds the track marshal from the driver: the same body stood up, thinned out, with a head of its own.

    blender --background --factory-startup --python-exit-code 1 --python tools/make_marshal.py

Reads   assets/models/driver_rigged.glb, assets/driver_fit.json
Writes  assets/models/marshal.glb: Body (skinned), GloveL and GloveR (each round its own grip, y along the stick)
Space: x forward, y up, z to the marshal's right, metres, soles at 0. Every bone rests unturned except the arms,
which keep the bend they were sculpted with. UV is the suit's atlas; UV2.x runs along the limb or up the body,
for the reflective bands, and UV2.y says which part it is (see shaders/marshal.gdshader).
"""
import json, os, struct
import bmesh, bpy
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "models", "driver_rigged.glb")
OUT = os.path.join(ROOT, "assets", "models", "marshal.glb")
FACES = 13000, 2200              # suit, each glove
TORSO, ARM, LEG, BOOT, SKIN, CAP, GLASS, EAR, GLOVE = range(9)

raw = open(SRC, "rb").read()
jl = struct.unpack("<I", raw[12:16])[0]
J = json.loads(raw[20:20 + jl])
BIN = raw[28 + jl:]
KIND = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
WIDE = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def acc(i):
    a = J["accessors"][i]
    v = J["bufferViews"][a["bufferView"]]
    t, w = np.dtype(KIND[a["componentType"]]), WIDE[a["type"]]
    at = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    step = v.get("byteStride", 0) or t.itemsize * w
    rows = np.ndarray((a["count"], w), t, BIN, at, (step, t.itemsize)).copy()
    return rows / np.iinfo(t).max if a.get("normalized") else rows


def part(name):
    n = next(q for q in J["nodes"] if q.get("name") == name and "mesh" in q)
    p = J["meshes"][n["mesh"]]["primitives"][0]
    d = {k: acc(v) for k, v in p["attributes"].items()}
    d["F"] = acc(p["indices"]).reshape(-1, 3).astype(int)
    if "skin" in n:
        k = J["skins"][n["skin"]]
        d["names"] = [J["nodes"][q]["name"] for q in k["joints"]]
        d["bind"] = acc(k["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1).astype(float)
    return d


fit = json.load(open(os.path.join(ROOT, "assets", "driver_fit.json")))
hand = json.load(open(os.path.join(ROOT, "assets", "hand_fit.json")))


def quat(q):
    x, y, z, w = q
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def to_quat(m):
    w = np.sqrt(max(0, 1 + m[0, 0] + m[1, 1] + m[2, 2])) / 2
    x = np.copysign(np.sqrt(max(0, 1 + m[0, 0] - m[1, 1] - m[2, 2])) / 2, m[2, 1] - m[1, 2])
    y = np.copysign(np.sqrt(max(0, 1 - m[0, 0] + m[1, 1] - m[2, 2])) / 2, m[0, 2] - m[2, 0])
    z = np.copysign(np.sqrt(max(0, 1 - m[0, 0] - m[1, 1] + m[2, 2])) / 2, m[1, 0] - m[0, 1])
    return np.array([w, x, y, z])


def qmul(a, b):
    w, x, y, z = np.moveaxis(a, -1, 0)
    W, X, Y, Z = np.moveaxis(b, -1, 0)
    return np.stack([w * W - x * X - y * Y - z * Z, w * X + x * W + y * Z - z * Y,
                     w * Y - x * Z + y * W + z * X, w * Z + x * Y - y * X + z * W], -1)


# --- stand it up
NAMES = [b["name"] for b in fit["bones"]]
PAR = {b["name"]: b["parent"] for b in fit["bones"]}
AT0 = {b["name"]: np.array(b["rest"][:3]) for b in fit["bones"]}
R0 = {b["name"]: quat(b["rest"][3:]) for b in fit["bones"]}
boot = part("Boot")
SOLE = -boot["POSITION"][:, 1].min()
arm = lambda n: any(k in n for k in ("Clavicle", "Arm", "arm", "Hand"))
R1, AT1 = {}, {}
for b in fit["bones"]:
    n, p = b["name"], b["parent"]
    R1[n] = R0["Thorax"].T @ R0[n] if arm(n) else np.eye(3)
    AT1[n] = AT1[p] + R1[p] @ (R0[p].T @ (AT0[n] - AT0[p])) if p else np.array([0, SOLE + 0.4312 + 0.43296, 0])

suit = part("Suit")
# On the driver the stand-up collar is a piece of its own. Here it is sewn on, with the plain cloth of the chest.
col = part("Collar")
c = suit["POSITION"]
chest = np.argmin(np.linalg.norm(c - [c[:, 0][(c[:, 1] > AT0["Thorax"][1] + 0.12) & (np.abs(c[:, 2]) < 0.05)].max(), AT0["Thorax"][1] + 0.12, 0.05], axis=1))
col["TEXCOORD_0"] = np.repeat(suit["TEXCOORD_0"][chest][None], len(col["POSITION"]), 0)
suit["F"] = np.concatenate([suit["F"], col["F"] + len(c)])
for k in ("POSITION", "TEXCOORD_0", "JOINTS_0", "WEIGHTS_0"):
    suit[k] = np.concatenate([suit[k], col[k]])
real, dual = [], []
for n in suit["names"]:
    r = R1[n] @ R0[n].T
    t = AT1[n] - r @ AT0[n]
    q = to_quat(r)
    real.append(q)
    dual.append(0.5 * qmul(np.array([0, *t]), q))
real, dual = np.array(real), np.array(dual)
JO, W = suit["JOINTS_0"].astype(int), suit["WEIGHTS_0"].astype(float)
W /= W.sum(1, keepdims=True)
# Dual quaternions keep the seat and the knees full while the legs come round a right angle.
qr = real[JO]
flip = np.sign((qr * qr[:, :1]).sum(-1, keepdims=True))
flip[flip == 0] = 1
br = (qr * flip * W[..., None]).sum(1)
bd = (dual[JO] * flip * W[..., None]).sum(1)
ln = np.linalg.norm(br, axis=1, keepdims=True)
br, bd = br / ln, bd / ln
conj = br * [1, -1, -1, -1]
P = suit["POSITION"].astype(float)
pq = np.concatenate([np.zeros((len(P), 1)), P], 1)
P = (qmul(qmul(br, pq), conj) + 2 * qmul(bd, conj))[:, 1:]


def ease(P, F, mask, rounds):
    """Laplacian smoothing that treats the seams of the atlas as closed."""
    _, back = np.unique(np.round(suit["POSITION"], 5), axis=0, return_inverse=True)
    back = back.reshape(-1)
    m = back.max() + 1
    cnt = np.bincount(back, minlength=m)[:, None]
    X = np.stack([np.bincount(back, P[:, k], m) for k in range(3)], 1) / cnt
    K = (np.bincount(back, mask, m) / cnt[:, 0])[:, None]
    e = back[np.concatenate([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]])]
    e = np.unique(np.sort(e[e[:, 0] != e[:, 1]], 1), axis=0)
    deg = np.bincount(e.ravel(), minlength=m)[:, None]
    for i in range(rounds * 2):
        s = np.stack([np.bincount(e[:, 0], X[e[:, 1], k], m) + np.bincount(e[:, 1], X[e[:, 0], k], m) for k in range(3)], 1) / np.maximum(deg, 1)
        X += (s - X) * K * (0.6 if i % 2 == 0 else -0.62)
    return X[back]


wt = {n: (W * (JO == i)).sum(1) for i, n in enumerate(suit["names"])}
g = lambda *k: sum(wt[n] for n in wt if any(q in n for q in k))
mix = np.clip(g("Hips", "Lumbar") * g("Thigh") * 5, 0, 1) + np.clip(g("Thigh") * g("Shank") * 5, 0, 1)
near = np.clip(1 - np.abs(P[:, 1] - AT1["Hips"][1]) / 0.2, 0, 1) * (g("Clavicle", "Arm", "arm") < 0.2)
P = ease(P, suit["F"], np.clip(mix + near, 0, 1), 45)

# Trouser legs hang outside the boots.
low = np.clip((0.20 - P[:, 1]) / 0.05, 0, 1)
for side in "LR":
    c = AT1["Foot" + side][[0, 2]] + [-0.004, 0]
    m = wt["Shank" + side] + wt["Foot" + side] > 0.5
    v = P[m][:, [0, 2]] - c
    P[np.nonzero(m)[0][:, None], [0, 2]] += v / np.linalg.norm(v, axis=1, keepdims=True) * 0.014 * low[m][:, None]


def tag(V, w, F):
    """Part of every face, and for each of its corners how far along that part it is, for the bands."""
    q = lambda *k: sum(w[:, BONES.index(n)] for n in BONES if any(e in n for e in k))
    sc = np.stack([q("Hips", "Lumbar", "Thorax", "Neck", "Head"), q("Clavicle", "UpperArm", "ForeArm", "Forearm", "Hand"), q("Thigh", "Shank", "Foot")], 1)
    fp = sc[F].sum(1).argmax(1)
    al = np.repeat(V[F][:, :, 1:2], 3, 2)
    for side in "LR":
        up, fo = "UpperArm" + side, "ForeArm" + side
        a = ((V - AT1[up]) @ R1[up])[:, 1]
        b = ((V - AT1[fo]) @ R1[fo])[:, 1] - 0.32736
        m = (V[F].mean(1)[:, 2] > 0) == (side == "R")
        al[m, :, 1] = np.where(a > -0.32, a, b)[F][m]
    return fp, np.take_along_axis(al, fp[:, None, None].repeat(3, 1), 2)[:, :, 0]


# --- thin out in Blender
def thin(P, F, uv, ex, w, faces, sort=None):
    """Closes the seams, collapses edges, and hands back corners split only where the atlas is."""
    key, back = np.unique(np.round(P, 5), axis=0, return_inverse=True)
    back = back.reshape(-1)
    first = np.zeros(len(key), int)
    first[back[::-1]] = np.arange(len(P))[::-1]
    f = back[F]
    ok = (f[:, 0] != f[:, 1]) & (f[:, 1] != f[:, 2]) & (f[:, 0] != f[:, 2])
    me = bpy.data.meshes.new("m")
    me.from_pydata(key.tolist(), [], f[ok].tolist())
    for q, d in enumerate((uv, ex)):
        me.uv_layers.new(name="uv%d" % q).data.foreach_set("uv", d[F[ok]].astype(np.float32).ravel())
    ob = bpy.data.objects.new("m", me)
    bpy.context.collection.objects.link(ob)
    if w is not None:
        for k in range(w.shape[1]):
            vg = ob.vertex_groups.new(name=str(k))
            for i in np.nonzero(w[first, k] > 0.004)[0]:
                vg.add([int(i)], float(w[first[i], k]), "REPLACE")
    d = ob.modifiers.new("d", "DECIMATE")
    d.ratio = min(1.0, faces / len(f))
    d.use_collapse_triangulate = True
    ev = ob.evaluated_get(bpy.context.evaluated_depsgraph_get())
    m = bpy.data.meshes.new_from_object(ev, preserve_all_data_layers=True, depsgraph=bpy.context.evaluated_depsgraph_get())
    n = len(m.vertices)
    V = np.zeros(n * 3, np.float32)
    m.vertices.foreach_get("co", V)
    N = np.zeros(n * 3, np.float32)
    m.vertices.foreach_get("normal", N)
    lv = np.zeros(len(m.loops), np.int32)
    m.loops.foreach_get("vertex_index", lv)
    U = []
    for q in range(2):
        a = np.zeros(len(m.loops) * 2, np.float32)
        m.uv_layers[q].data.foreach_get("uv", a)
        U.append(a.reshape(-1, 2))
    ww = np.zeros((n, w.shape[1] if w is not None else 1), np.float32)
    if w is not None:
        for v in m.vertices:
            for e in v.groups:
                ww[v.index, e.group] = e.weight
    if sort:
        fp, al = sort(V.reshape(-1, 3), ww, lv.reshape(-1, 3))
        U[1] = np.stack([al.ravel(), np.repeat(fp, 3)], 1).astype(np.float32)
    k = np.concatenate([lv[:, None], np.round(U[0] * 4096), np.round(U[1] * 2000)], 1)
    _, a, b = np.unique(k, axis=0, return_index=True, return_inverse=True)
    return V.reshape(-1, 3)[lv[a]], N.reshape(-1, 3)[lv[a]], U[0][a], U[1][a], ww[lv[a]], b.reshape(-1, 3)


BONES = [n for n in NAMES]
full = np.zeros((len(P), len(BONES)))
for n in wt:
    full[:, BONES.index(n)] = wt[n]
pieces = [thin(P, suit["F"], suit["TEXCOORD_0"], np.zeros((len(P), 2)), full, FACES[0], tag)]


def rigid(V, F, bone, kind, val=0.0, uv=None):
    """A smooth-shaded piece carried by one bone. V is in the bone's space."""
    V = np.asarray(V, float)
    n = np.zeros_like(V)
    c = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    for k in range(3):
        np.add.at(n, F[:, k], c)
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    w = np.zeros((len(V), len(BONES)))
    w[:, BONES.index(bone)] = 1
    v = np.full(len(V), val) if np.isscalar(val) else val
    pieces.append((V @ R1[bone].T + AT1[bone], n @ R1[bone].T, uv if uv is not None else np.zeros((len(V), 2)), np.stack([v, np.full(len(V), kind)], 1), w, F))


for s in "LR":
    b = thin(boot["POSITION"], boot["F"], boot["TEXCOORD_0"], np.zeros((len(boot["POSITION"]), 2)), None, 1400)
    rigid(b[0], b[5], "Foot" + s, BOOT, b[0][:, 1])


# --- head: a radius for every direction, from ellipsoids melted together
def grid(nu, nv, closed=True):
    f = []
    for i in range(nv - 1):
        for j in range(nu if closed else nu - 1):
            a, b = i * nu + j, i * nu + (j + 1) % nu
            f += [[a, a + nu, b], [b, a + nu, b + nu]]
    return np.array(f)


HEAD = np.array([0.032, 0.092, 0.0])


def reach(d, c, r):
    c, r = np.array(c, float), np.array(r, float)
    a = ((d / r) ** 2).sum(-1)
    b = (d * c / r ** 2).sum(-1)
    q = (c ** 2 / r ** 2).sum() - 1
    disc = b * b - a * q
    return np.where(disc > 0, (b + np.sqrt(np.maximum(disc, 0))) / a, 0.0)


def skull(d):
    parts = [((-0.012, 0.018, 0), (0.094, 0.092, 0.074)),       # cranium
             ((0.022, 0.012, 0), (0.066, 0.074, 0.066)),        # forehead
             ((0.018, -0.052, 0), (0.068, 0.056, 0.055)),       # jaw
             ((0.062, -0.092, 0), (0.024, 0.018, 0.022)),       # chin
             ((0.060, -0.055, 0), (0.030, 0.022, 0.028)),       # mouth
             ((0.052, -0.022, 0.033), (0.026, 0.020, 0.024)), ((0.052, -0.022, -0.033), (0.026, 0.020, 0.024)),
             ((0.070, 0.010, 0), (0.021, 0.014, 0.050)),        # brow
             ((0.088, -0.026, 0), (0.023, 0.014, 0.014)), ((0.084, -0.010, 0), (0.014, 0.024, 0.008)),   # nose
             ((-0.004, -0.018, 0.074), (0.018, 0.030, 0.010)), ((-0.004, -0.018, -0.074), (0.018, 0.030, 0.010))]
    k = 210.0
    s = sum(np.exp(k * reach(d, c, r)) * (reach(d, c, r) > 0) for c, r in parts)
    return np.log(np.maximum(s, 1e-9)) / k


def turn(el, az):
    return np.stack([np.cos(el) * np.cos(az), np.sin(el), np.cos(el) * np.sin(az)], -1)


NU, NV = 56, 40
el = np.linspace(-1.35, 1.565, NV)
az = np.linspace(0, 2 * np.pi, NU, endpoint=False)
E, A = np.meshgrid(el, az, indexing="ij")
d = turn(E, A).reshape(-1, 3)
rad = skull(d)
hv = d * rad[:, None]
# Lips and a little stubble shade, for the shader.
rigid(hv + HEAD, grid(NU, NV), "Head", SKIN, np.where((np.abs(hv[:, 1] + 0.060) < 0.006) & (hv[:, 0] > 0.06) & (np.abs(hv[:, 2]) < 0.022), 1.0, 0.0))
# Neck
n = 24
rows = [(-0.13, 0.064), (-0.06, 0.058), (0.0, 0.055), (0.05, 0.054)]
a = np.linspace(0, 2 * np.pi, n, endpoint=False)
nv = np.concatenate([np.stack([np.cos(a) * r + 0.010 - 0.06 * max(0, y + 0.06), np.full(n, y), np.sin(a) * r * 0.95], 1) for y, r in rows])
rigid(nv, grid(n, len(rows)), "Head", SKIN)
# Cap: the skull again, a little further out, above a tilted line; then the peak.
low = 0.036
ce = np.linspace(0, 1, 16)
cv = []
for t in ce:
    for q in az:
        lo = np.arctan2(low + 0.006 * np.cos(q), 0.085)
        dd = turn(np.array(lo + (1.565 - lo) * t), np.array(q))
        cv.append(dd * (skull(dd[None])[0] + 0.007 + 0.010 * np.sin(np.pi * min(1, t * 1.15)) * (0.6 + 0.4 * np.cos(q))))
cv = np.array(cv)
rigid(cv + HEAD, grid(NU, 16), "Head", CAP, np.repeat(ce, NU))
m, rows = 22, 7
pk = []
for side in (0.0, -0.0035):
    for i in range(rows):
        for q in np.linspace(-1.12, 1.12, m):
            dd = turn(np.array(np.arctan2(low + 0.004, 0.09)), np.array(q))
            base = dd * (skull(dd[None])[0] + 0.006)
            out = np.array([np.cos(q * 0.45), 0, np.sin(q * 0.45)]) * 0.068 * np.cos(q * 1.36) ** 0.6 * i / (rows - 1)
            pk.append(base + out + [0, side - 0.018 * (i / (rows - 1)) ** 1.5 - 0.013 * (q / 1.1) ** 2 * i / (rows - 1), 0])
gf = grid(m, rows, False)
pf = np.concatenate([gf[:, ::-1], gf + m * rows])
pf = np.concatenate([pf, [[(rows - 1) * m + j, (2 * rows - 1) * m + j, (rows - 1) * m + j + 1] for j in range(m - 1)], [[(rows - 1) * m + j + 1, (2 * rows - 1) * m + j, (2 * rows - 1) * m + j + 1] for j in range(m - 1)]])
rigid(np.array(pk) + HEAD, pf, "Head", CAP, -1.0)
# Wrap-round sunglasses, and the arms back to the ears.
m, rows = 34, 7
gv = []
for i in range(rows):
    for q in np.linspace(-1.30, 1.30, m):
        nose = np.exp(-(q / 0.13) ** 2)
        hi, lo = 0.016 - 0.004 * abs(q), -0.022 + 0.014 * nose + 0.012 * max(0, abs(q) - 0.7) / 0.6
        y = hi + (lo - hi) * i / (rows - 1)
        x = 0.099 * np.cos(q * 0.92) + 0.002
        gv.append([x, y, 0.079 * np.sin(q * 0.98) / np.sin(1.27)])
gf = grid(m, rows, False)
rigid(np.array(gv) + HEAD, np.concatenate([gf, gf[:, ::-1]]), "Head", GLASS)


def ball(c, r, nu=20, nv=11, p=1.0):
    q = turn(*np.meshgrid(np.linspace(-1.57, 1.57, nv), np.linspace(0, 2 * np.pi, nu, endpoint=False), indexing="ij")).reshape(-1, 3)
    q = np.sign(q) * np.abs(q) ** p
    return q * r + c, grid(nu, nv)


for z in (1, -1):
    v, f = ball(np.array([-0.004, -0.016, 0.088 * z]), np.array([0.034, 0.042, 0.020]), p=0.75)
    rigid(v + HEAD, f, "Head", EAR)
bv = []
for q in np.linspace(-1.50, 1.50, 26):
    c = np.array([-0.004, 0.118 * np.cos(q) + 0.004, 0.103 * np.sin(q)])
    o = np.array([0, np.cos(q), np.sin(q)])
    for x, h in ((-0.011, 0), (0.011, 0), (0.011, 0.005), (-0.011, 0.005)):
        bv.append(c + o * h + [x, 0, 0])
rigid(np.array(bv) + HEAD, grid(4, 26), "Head", EAR, 1.0)


# --- write it
class Glb:
    def __init__(s):
        s.b, s.v, s.a = b"", [], []

    def add(s, x, kind, target=None):
        x = np.ascontiguousarray(x)
        s.b += b"\0" * (-len(s.b) % 4)
        s.v.append({"buffer": 0, "byteOffset": len(s.b), "byteLength": x.nbytes, **({"target": target} if target else {})})
        s.b += x.tobytes()
        c = {np.dtype(np.float32): 5126, np.dtype(np.uint16): 5123, np.dtype(np.uint32): 5125}[x.dtype]
        s.a.append({"bufferView": len(s.v) - 1, "componentType": c, "count": len(x) if kind != "SCALAR" else x.size, "type": kind})
        if kind == "VEC3":
            s.a[-1].update(min=x.min(0).tolist(), max=x.max(0).tolist())
        return len(s.a) - 1


o = Glb()


def tangents(V, N, U, F):
    e1, e2 = V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]
    u1, u2 = U[F[:, 1]] - U[F[:, 0]], U[F[:, 2]] - U[F[:, 0]]
    r = u1[:, 0] * u2[:, 1] - u2[:, 0] * u1[:, 1]
    r = np.where(np.abs(r) < 1e-12, 1, 1 / np.where(r == 0, 1, r))[:, None]
    t, b = np.zeros_like(V), np.zeros_like(V)
    for k in range(3):
        np.add.at(t, F[:, k], (e1 * u2[:, 1:] - e2 * u1[:, 1:]) * r)
        np.add.at(b, F[:, k], (e2 * u1[:, :1] - e1 * u2[:, :1]) * r)
    t -= N * (t * N).sum(1, keepdims=True)
    ln = np.linalg.norm(t, axis=1, keepdims=True)
    t = np.where(ln > 1e-9, t / np.maximum(ln, 1e-9), np.cross(N, [0.3, 0.5, 0.8]))
    t /= np.maximum(np.linalg.norm(t, axis=1, keepdims=True), 1e-9)
    return np.concatenate([t, np.where((np.cross(N, t) * b).sum(1) < 0, -1.0, 1.0)[:, None]], 1)


def prim(V, N, U, X, F, w=None):
    f32 = lambda q: q.astype(np.float32)
    at = {"POSITION": o.add(f32(V), "VEC3", 34962), "NORMAL": o.add(f32(N), "VEC3", 34962), "TANGENT": o.add(f32(tangents(V, N, U, F)), "VEC4", 34962),
          "TEXCOORD_0": o.add(f32(U), "VEC2", 34962), "TEXCOORD_1": o.add(f32(X), "VEC2", 34962)}
    if w is not None:
        top = np.argsort(-w, 1)[:, :4]
        v = np.take_along_axis(w, top, 1)
        v /= np.maximum(v.sum(1, keepdims=True), 1e-9)
        at["JOINTS_0"] = o.add(top.astype(np.uint16), "VEC4", 34962)
        at["WEIGHTS_0"] = o.add(f32(v), "VEC4", 34962)
    return {"attributes": at, "indices": o.add(F.astype(np.uint32).ravel(), "SCALAR", 34963), "material": 0}


V, N, U, X, WW, F, at = [], [], [], [], [], [], 0
for p in pieces:
    for l, q in zip((V, N, U, X, WW), p[:5]):
        l.append(q)
    F.append(p[5] + at)
    at += len(p[0])
V, N, U, X, WW, F = map(np.concatenate, (V, N, U, X, WW, F))
N = N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)
meshes = [{"name": "Body", "primitives": [prim(V, N, U, X, F, WW)]}]
count = [len(V), len(F)]
for s in "LR":
    gl = part("Glove" + s)
    # The fingers close round the rim in the rig's own rest pose; the stick is a touch thinner.
    par = {c: n for n in J["nodes"] for c in n.get("children", [])}
    num = {n.get("name"): i for i, n in enumerate(J["nodes"])}

    def world(name):
        m, i = np.eye(4), num[name]
        while i is not None and not J["nodes"][i]["name"].startswith("HandRig"):
            n = J["nodes"][i]
            l = np.eye(4)
            l[:3, :3] = quat(n.get("rotation", [0, 0, 0, 1])) * np.array(n.get("scale", [1, 1, 1]))
            l[:3, 3] = n.get("translation", [0, 0, 0])
            m = l @ m
            i = num[par[i]["name"]] if i in par else None
        return m

    M = np.stack([world(n) @ b for n, b in zip(gl["names"], gl["bind"])])
    gw = gl["WEIGHTS_0"] / gl["WEIGHTS_0"].sum(1, keepdims=True)
    h = np.concatenate([gl["POSITION"], np.ones((len(gw), 1))], 1)
    gl["POSITION"] = np.einsum("vj,vjab,vb->va", gw, M[gl["JOINTS_0"].astype(int)], h)[:, :3]
    print("glove", s, gl["POSITION"].min(0).round(3), gl["POSITION"].max(0).round(3), "moved", np.abs(gl["POSITION"] - h[:, :3]).max().round(4))
    # 0 on the hand, 1 on the cuff: the shader turns the cuff to follow the forearm.
    side = np.array([1 if s == "R" else -1, 1, 1])
    back = np.array(hand["back"]) * side
    cuff = np.clip(((gl["POSITION"] - np.array(hand["at"]["R"][0]) * side) @ (back / np.linalg.norm(back)) + 0.030) / 0.045, 0, 1)
    q = thin(gl["POSITION"].astype(float), gl["F"], gl["TEXCOORD_0"], np.stack([cuff, np.full(len(gl["POSITION"]), GLOVE)], 1), None, FACES[1])
    meshes.append({"name": "Glove" + s, "primitives": [prim(q[0], q[1], q[2], q[3], q[5])]})
    count += [len(q[0]), len(q[5])]
nodes, ibm = [], []
for n in BONES:
    p = PAR[n]
    r = R1[p].T @ R1[n] if p else R1[n]
    t = R1[p].T @ (AT1[n] - AT1[p]) if p else AT1[n]
    q = to_quat(r)
    nodes.append({"name": n, "translation": t.tolist(), "rotation": [q[1], q[2], q[3], q[0]], "children": [i for i, c in enumerate(BONES) if PAR[c] == n]})
    if not nodes[-1]["children"]:
        del nodes[-1]["children"]
    m = np.eye(4)
    m[:3, :3] = R1[n].T
    m[:3, 3] = -R1[n].T @ AT1[n]
    ibm.append(m.T.ravel())
k = len(BONES)
nodes += [{"name": "Body", "mesh": 0, "skin": 0}, {"name": "GloveL", "mesh": 1}, {"name": "GloveR", "mesh": 2}, {"name": "Marshal", "children": [0, k, k + 1, k + 2]}]
skin = {"joints": list(range(k)), "inverseBindMatrices": o.add(np.array(ibm, np.float32), "MAT4"), "skeleton": 0}
doc = {"asset": {"version": "2.0", "generator": "make_marshal.py"}, "scene": 0, "scenes": [{"nodes": [k + 3]}], "nodes": nodes, "meshes": meshes, "skins": [skin],
       "materials": [{"name": "marshal"}], "accessors": o.a, "bufferViews": o.v, "buffers": [{"byteLength": len(o.b)}]}
js = json.dumps(doc, separators=(",", ":")).encode()
js += b" " * (-len(js) % 4)
o.b += b"\0" * (-len(o.b) % 4)
with open(OUT, "wb") as f:
    f.write(struct.pack("<4sII", b"glTF", 2, 28 + len(js) + len(o.b)) + struct.pack("<I4s", len(js), b"JSON") + js + struct.pack("<I4s", len(o.b), b"BIN\0") + o.b)
print("marshal: body %d verts %d tris; gloves %s; tall %.2f m; %d KB" % (count[0], count[1], count[2:], V[:, 1].max(), os.path.getsize(OUT) // 1024))
