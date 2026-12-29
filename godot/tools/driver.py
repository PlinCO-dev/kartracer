#!/usr/bin/env python3
"""Sculpts the driver. The body is one solid built from muscle and bone volumes, already sitting in
the driving position, so the skeleton only ever has to move it a little and nothing collapses at
the shoulders, elbows or hips. Hands are modelled closed round the rim. Output: tools/source/driver_sculpt.glb,
which tools/fix_driver_anatomy.py finishes in Blender as assets/models/driver_rigged.glb.
Body space: x forward, y up, z to the driver's right. Order: node tools/kart.mjs, godot -s tools/rest_pose.gd, python3 tools/driver.py"""
import json, os, struct
import numpy as np
from skimage import measure
from scipy import ndimage as nd
A = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets') + '/'
SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'source', 'driver_sculpt.glb')
fit = json.load(open(A + 'driver_fit.json')); B = {b['name']: b for b in fit['bones']}
V = lambda *a: np.array(a, np.float64)
def rot(q):
    x, y, z, w = q; return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])
AT = {n: V(*b['rest'][:3]) for n, b in B.items()}; R = {n: rot(b['rest'][3:]) for n, b in B.items()}
P = lambda n, *o: AT[n] + R[n] @ V(*o)

# ---- volumes
def seg(p, a, b): d = b - a; t = np.clip(((p - a) @ d) / (d @ d), 0, 1); return t, np.linalg.norm(p - a - t[..., None] * d, axis=-1)
def cone(p, a, b, ra, rb, bulge=0.0, at=.35, wide=.25):
    t, d = seg(p, a, b); return d - (ra + (rb - ra) * t + bulge * np.exp(-((t - at) / wide) ** 2))
def ell(p, c, r, m=np.eye(3)): q = ((p - c) @ m) / V(*r); k = np.linalg.norm(q, axis=-1); return (k - 1) * min(r) * .5 + (k - 1) * .5 * k / np.maximum(np.linalg.norm(q / V(*r), axis=-1), 1e-6) * 1.0
def su(a, b, k): h = np.clip(.5 + .5 * (b - a) / k, 0, 1); return b + (a - b) * h - k * h * (1 - h)
def sm(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
rng = np.random.default_rng(3); _n = nd.gaussian_filter(rng.standard_normal((64, 64, 64)).astype(np.float32), 1.6, mode='wrap'); _n /= np.abs(_n).max()
def noise(p, f): q = (p * f * 8) % 64; return nd.map_coordinates(_n, [q[..., 0].ravel(), q[..., 1].ravel(), q[..., 2].ravel()], order=1, mode='grid-wrap').reshape(p.shape[:-1])
def folds(p, a, b, joint, n, amp, freq, reach=.085):
    """Cloth gathers on the inside of a bent joint."""
    ax = (b - a) / np.linalg.norm(b - a); q = p - joint; m = np.exp(-(np.linalg.norm(q, axis=-1) / reach) ** 2) * (.35 + .65 * sm(-.03, .05, q @ n)); return amp * m * np.sin((q @ ax) * freq + 5 * noise(p, 2.2))

S = lambda s: 'R' if s > 0 else 'L'
def torso(p):
    T, L, H, Ne = 'Thorax', 'Lumbar', 'Hips', 'Neck'; l2 = fit['l2']; sh = fit['L']['sh']
    d = ell(p, P(T, .000, .115, 0), (.118, .185, .163), R[T])                               # rib cage
    d = su(d, ell(p, P(L, .008, .075, 0), (.116, .160, .158), R[L]), .07)                    # abdomen
    d = su(d, ell(p, P(H, -.005, .0, 0), (.118, .105, .168), R[H]), .06)                     # pelvis
    for s in (-1, 1):
        d = su(d, ell(p, P(T, .066, .165, s * .072), (.034, .080, .092), R[T]), .05)        # pectoral
        d = su(d, cone(p, P(Ne, -.008, .020, s * .022), P('UpperArm' + S(s), -.006, .006, -s * .014), .050, .052), .075)  # shoulder slope, neck to arm
        d = su(d, ell(p, P(H, -.055, -.045, s * .078), (.095, .085, .088), R[H]), .05)       # gluteal
    # A suit hangs in one smooth sheet over the back: broad across the shoulders, tapering up into the neck.
    d = su(d, ell(p, P(T, -.030, l2 - .085, 0), (.088, .135, .172), R[T]), .08)
    d = su(d, cone(p, P(T, -.026, l2 - .060, 0), P(Ne, .002, .110, 0), .080, .054), .070)      # nape and neck
    return d
def arm(p, s):
    n = S(s); a, e, w = AT['UpperArm' + n], AT['ForeArm' + n], AT['Hand' + n]; ua, fa = R['UpperArm' + n], R['ForeArm' + n]
    d = ell(p, a + ua @ V(.0, -.022, s * .008), (.062, .074, .060), ua)                      # deltoid
    d = su(d, cone(p, a, e, .054, .0435, .005, .42, .25), .03)
    d = su(d, ell(p, a + (e - a) * .52 + ua @ V(.013, 0, 0), (.04, .085, .042), ua), .03)    # biceps
    d = su(d, ell(p, a + (e - a) * .45 + ua @ V(-.018, 0, 0), (.038, .1, .042), ua), .03)    # triceps
    d = su(d, cone(p, e, w, .0430, .0360, .0040, .30, .22), .012)                            # forearm; sleeve runs smoothly round the elbow
    x = (w - a); x = x - (e - a) * ((x @ (e - a)) / ((e - a) @ (e - a))); x /= np.linalg.norm(x)
    return d + folds(p, a, e, e, x, .0022, 150) + folds(p, e, w, w + (e - w) * .22, x, .0022, 210, .05)
def leg(p, s):
    n = S(s); h, k, a = AT['Thigh' + n], AT['Shank' + n], AT['Foot' + n]; th, sk = R['Thigh' + n], R['Shank' + n]
    d = cone(p, h, k, .088, .0625, .008, .3, .3)
    d = su(d, ell(p, h + (k - h) * .42 + th @ V(.022, 0, 0), (.062, .15, .068), th), .04)    # quadriceps
    d = su(d, ell(p, h + (k - h) * .45 + th @ V(-.026, 0, 0), (.055, .15, .062), th), .04)   # hamstring
    d = su(d, ell(p, k + th @ V(.012, 0, 0), (.058, .064, .058), th), .025)                  # kneecap
    d = su(d, cone(p, k, a, .058, .0455, .0, .3, .2), .03)
    d = su(d, ell(p, k + (a - k) * .30 + sk @ V(-.022, 0, 0), (.048, .115, .054), sk), .035) # calf
    x = a - h; x = x - (k - h) * ((x @ (k - h)) / ((k - h) @ (k - h))); x /= np.linalg.norm(x)
    return d + folds(p, h, k, k, x, .0048, 150, .1) + folds(p, h, k, h + (k - h) * .1, V(0, 1, 0), .004, 120, .12) + folds(p, k, a, a + (k - a) * .16, V(1, 0, 0), .0032, 190, .06)
def body(p):
    d = torso(p) + .0035 * noise(p, 1.4) * sm(.0, .12, p[..., 1])
    y = (p - AT['Lumbar']) @ R['Lumbar'][:, 1]; d = d + .0035 * np.exp(-((y - .055) / .05) ** 2) * np.sin(y * 170 + 4 * noise(p, 1.6))
    for s in (-1, 1):
        a = arm(p, s); r = np.linalg.norm(p - AT['UpperArm' + S(s)], axis=-1); d = su(d, a, .003 + .045 * np.exp(-(r / .11) ** 2))
        l = leg(p, s); r = np.linalg.norm(p - AT['Thigh' + S(s)], axis=-1); d = su(d, l, .003 + .05 * np.exp(-(r / .14) ** 2))
    d = d - .0045; fl = .080 - p[..., 1] + .5 * np.maximum(p[..., 0] + .02, 0) * -1    # sat on: the seat pan flattens whatever would go through it
    return -su(-d, -fl, .02)

def march(f, lo, hi, h, cut=None):
    n = [int(np.ceil((b - a) / h)) + 1 for a, b in zip(lo, hi)]; g = np.empty(n, np.float32); y, z = np.meshgrid(lo[1] + np.arange(n[1]) * h, lo[2] + np.arange(n[2]) * h, indexing='ij')
    for i in range(n[0]): g[i] = f(np.stack([np.full_like(y, lo[0] + i * h), y, z], -1))
    v, t, _, _ = measure.marching_cubes(g, 0, spacing=(h, h, h)); v = v + V(*lo)
    e = 1e-3; nr = np.stack([f(v + V(*(e * (k == j) for k in range(3)))) - f(v - V(*(e * (k == j) for k in range(3)))) for j in range(3)], -1); nr /= np.maximum(np.linalg.norm(nr, axis=1, keepdims=True), 1e-9)
    c = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]]); fl = (c * nr[t].mean(1)).sum(1) < 0; t = t.copy(); t[fl] = t[fl][:, ::-1]
    if cut is not None: keep = cut(v[t].mean(1)); t = t[keep]; u, inv = np.unique(t, return_inverse=True); v, nr, t = v[u], nr[u], inv.reshape(-1, 3)
    return v, nr, t
def smooth(v, t, x, n):
    m = len(v); e = np.concatenate([t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]]); from_, to = np.r_[e[:, 0], e[:, 1]], np.r_[e[:, 1], e[:, 0]]; deg = np.bincount(from_, minlength=m)[:, None]
    for _ in range(n): x = .5 * x + .5 * np.stack([np.bincount(from_, x[to, k], m) for k in range(x.shape[1])], 1) / np.maximum(deg, 1)
    return x

# ---- body mesh. Sleeves stop inside the gloves, legs inside the boots, neck inside the collar.
v, n, t = march(body, (-.78, -.02, -.52), (.80, .84, .52), .0105)
def keep(c):
    k = np.ones(len(c), bool)
    for s in 'LR':
        w, e = AT['Hand' + s], AT['ForeArm' + s]; f_ = (w - e) / np.linalg.norm(w - e); s_ = (c - w) @ f_; k &= ~((s_ > -.090) & (s_ < .10) & (np.linalg.norm(c - w - s_[:, None] * f_, axis=1) < .062)); a, q = AT['Foot' + s], AT['Shank' + s]; k &= ~(((c - a) @ ((a - q) / np.linalg.norm(a - q)) > .0) & (np.linalg.norm(c - a, axis=1) < .14))
    q = (c - AT['Neck']) @ R['Neck']; k &= ~((q[:, 1] > .100) & (np.hypot(q[:, 0], q[:, 2]) < .115)); return k
t = t[keep(v[t].mean(1))]; u, inv = np.unique(t, return_inverse=True); v, n, t = v[u], n[u], inv.reshape(-1, 3)

# ---- skin weights: nearest bone and its neighbours, then relaxed over the surface
names = [b['name'] for b in fit['bones']]; ends = {'Hips': (P('Hips', 0, -.05, 0), P('Hips', 0, .04, 0), .12), 'Lumbar': (P('Lumbar', 0, .05, 0), P('Lumbar', 0, .10, 0), .11), 'Thorax': (P('Thorax', 0, .05, 0), P('Thorax', 0, .24, 0), .13), 'Neck': (P('Neck', 0, 0, 0), P('Neck', 0, .08, 0), .05), 'Head': (P('Head', 0, .06, 0), P('Head', 0, .1, 0), .03)}
for s, q in (('L', -1), ('R', 1)): ends.update({'Clavicle' + s: (P('Thorax', .0, fit['l2'], q * .05), AT['UpperArm' + s] + (AT['Clavicle' + s] - AT['UpperArm' + s]) * .25, .05), 'UpperArm' + s: (AT['UpperArm' + s], AT['ForeArm' + s], .052), 'ForeArm' + s: (AT['ForeArm' + s], AT['Hand' + s], .044), 'Hand' + s: (AT['Hand' + s], AT['Hand' + s] + V(.001, 0, 0), .0), 'Thigh' + s: (AT['Thigh' + s] + (AT['Shank' + s] - AT['Thigh' + s]) * .12, AT['Shank' + s], .078), 'Shank' + s: (AT['Shank' + s], AT['Foot' + s], .055), 'Foot' + s: (AT['Foot' + s], AT['Foot' + s] + V(.001, 0, 0), .0)})
for q_ in ('ForearmTwistL', 'ForearmTwistR'): ends[q_] = (V(0, 0, 0), V(.001, 0, 0), -9.0)
D = np.stack([seg(v, *map(np.asarray, ends[q][:2]))[1] - ends[q][2] for q in names], 1); dom = D.argmin(1); par = [names.index(b['parent']) if b['parent'] else -1 for b in fit['bones']]; adj = np.eye(len(names), dtype=bool)
for i, p_ in enumerate(par):
    if p_ >= 0: adj[i, p_] = adj[p_, i] = True
W = np.exp(-np.maximum(D - D[np.arange(len(v)), dom][:, None], 0) / .016) * adj[dom]; W /= W.sum(1, keepdims=True); W = smooth(v, t, W, 14)
for s_ in 'LR':  # the sleeve hands its roll over gradually: none at the elbow, all of the twist bone by the cuff
    i_, j_ = names.index('ForeArm' + s_), names.index('ForearmTwist' + s_); h_ = names.index('Hand' + s_); k_ = sm(.12, .92, seg(v, AT['ForeArm' + s_], AT['Hand' + s_])[0]); m_ = W[:, i_] + W[:, h_]; W[:, h_] = 0; W[:, j_] = m_ * k_; W[:, i_] = m_ * (1 - k_)
o = np.argsort(-W, 1)[:, :4]; ww = np.take_along_axis(W, o, 1); ww /= ww.sum(1, keepdims=True)

# ---- suit panels, stored as signed distances so that the shader draws crisp seams at any range
side = np.sign(v[:, 2]); F = np.full((len(v), 4), -.2)
part = np.array([0 if names[i] in ('Hips', 'Lumbar', 'Thorax', 'Neck', 'Head') or 'Clavicle' in names[i] else 1 if 'Arm' in names[i] or 'Hand' in names[i] else 2 for i in dom])
def outer(a, b, lift):
    ax = (b - a) / np.linalg.norm(b - a); q = v - a; q = q - (q @ ax)[:, None] * ax; w = V(0, lift, 1.0); w = w - (w @ ax) * ax; return q, w / np.linalg.norm(w)
f1 = np.zeros(len(v)); LS = ['UpperArmL', 'UpperArmR', 'ForeArmL', 'ForeArmR', 'ThighL', 'ThighR', 'ShankL', 'ShankR', 'Thorax', 'Lumbar', 'Hips', 'ClavicleL', 'ClavicleR']; FW = np.exp(-(DS := np.stack([D[:, names.index(q)] for q in LS], 1) - D.min(1, keepdims=True)) / .017); FW /= FW.sum(1, keepdims=True); FW = {q: FW[:, i] for i, q in enumerate(LS)}
for s, q in (('L', -1), ('R', 1)):
    for (a, b, lift, th) in ((AT['UpperArm' + s], AT['ForeArm' + s], .9, .012), (AT['ForeArm' + s], AT['Hand' + s], .9, .012), (AT['Thigh' + s], AT['Shank' + s], .5, .026), (AT['Shank' + s], AT['Foot' + s], .5, .02)):
        ax = (b - a) / np.linalg.norm(b - a); pr = v - a; tt = pr @ ax; pr = pr - tt[:, None] * ax; w = V(0, lift, q); w = w - (w @ ax) * ax; w /= np.linalg.norm(w); i_ = ({0: 'UpperArm', 1: 'ForeArm', 2: 'Thigh', 3: 'Shank'}[[(AT['UpperArm' + s] is a), (AT['ForeArm' + s] is a), (AT['Thigh' + s] is a), (AT['Shank' + s] is a)].index(True)] + s); f1 += FW[i_] * (pr @ w - th)
TL = (v - AT['Thorax']) @ R['Thorax']; LL = (v - AT['Lumbar']) @ R['Lumbar']; wt = 1 - sum(FW[k + s] for k in ('UpperArm', 'ForeArm', 'Thigh', 'Shank') for s in 'LR')
f1 += np.clip(wt, 0, 1) * (np.abs(TL[:, 2]) - .118 - .07 * sm(.02, .13, TL[:, 1])); f1 += sum(.045 * np.exp(-(np.linalg.norm(v - AT['ForeArm' + s_] - R['UpperArm' + s_] @ V(-.03, 0, 0), axis=1) / .05) ** 2) for s_ in 'LR'); F[:, 0] = f1                                   # blue: outer sleeves, flanks, outer legs
F[:, 1] = np.where(part < 2, TL[:, 1] - (.205 - .55 * np.abs(TL[:, 2]) * sm(-.06, .05, TL[:, 0])) - .5 * sum(FW[k_ + s_] for k_ in ('UpperArm', 'ForeArm') for s_ in 'LR'), -.2)                         # light yoke over the shoulders
F[:, 2] = np.where(part == 0, .019 - np.abs(LL[:, 1] - .015), -.2)                                                                                      # belt
F[:, 3] = np.maximum.reduce([.03 - np.linalg.norm(v - AT[k + s], axis=1) if k == 'Hand' else .048 - np.linalg.norm(v - (AT['Shank' + s] + R['Shank' + s] @ V(.05, 0, 0)), axis=1) for k in ('Hand', 'Shank') for s in 'LR'] + [np.where(part == 0, .0045 - np.abs(TL[:, 2]), -.2) * (TL[:, 0] > 0) - .2 * (TL[:, 0] <= 0)])  # knee pads, cuffs, zip

# ---- hands, in rim space at three o'clock: x away from the hub, y along the rim, z to the driver.
# The hand stands up along the rim, as in the reference photo: heel of the palm below the grip, fingers rising and wrapping
# round the far side, thumb hooked up the inside. The right index lies along the rim; the left one is closed.
# 24 bones a side: wrist, three for the thumb, and metacarpal, three phalanges and a pad per finger.
RIM_R, TUBE = .15, .0165; WR = V(.0320, -.0580, .0580); FORE = V(*fit['fore'][1]); BACK = -FORE   # BACK runs from the wrist up the arm
from scipy.spatial.transform import Rotation as Ro
def warp(p, sg=1): q = np.array(p, np.float64); q[..., 0] += sg * (np.sqrt(RIM_R ** 2 - np.clip(q[..., 1], -.022, .125) ** 2) - RIM_R); return q        # the rim is curved, so is the grasp; wrist and cuff stay straight
def torus(p): return np.hypot(np.hypot(p[..., 0] + RIM_R, p[..., 1]) - RIM_R, p[..., 2])
UPH = V(0, .81, -.586); UPH /= np.linalg.norm(UPH); THS = V(0, -UPH[2], UPH[1]); HR = np.stack([V(1, 0, 0), THS, UPH], 1)      # along the hand; towards the thumb side
OUT2 = V(1, 0, 0) - BACK[0] * BACK; OUT2 /= np.linalg.norm(OUT2); TOP2 = np.cross(BACK, OUT2); TOP2 *= np.sign(TOP2[1])        # the same two across the cuff
SPREAD = [.0315, .0100, -.0112, -.0305]; CUFF = .112
def make_hand(point):
    HB, HP, Hpar, caps = ['Wrist'], [WR], [-1], {'Wrist': (WR, WR + BACK * .05, .030)}
    def bone(n, at, par_): HB.append(n); HP.append(at); Hpar.append(HB.index(par_))
    TH = [V(.0215, -.0300, .0575), V(.0030, -.0010, .0445), V(-.0165, .0270, .0265), V(-.0250, .0530, .0135)]; TR = [.0150, .0136, .0126, .0108]
    for i, n_ in enumerate(('ThumbCMC', 'ThumbMCP', 'ThumbIP')): bone(n_, TH[i], 'Wrist' if i == 0 else HB[-1]); caps[n_] = (TH[i], TH[i + 1], TR[i])
    FQ = {}
    #        knuckle and joint angles round the tube, degrees, and how far each segment climbs the rim
    WRAP = {'Index': ([46, -6, -60, -104], [.0200, .0110, .0050]), 'Middle': ([21, -36, -92, -138], [.0195, .0100, .0040]), 'Ring': ([-9, -64, -116, -160], [.0180, .0090, .0040]), 'Little': ([-36, -86, -132, -172], [.0150, .0080, .0030])}
    if point: WRAP['Index'] = ([44, 26, 15, 8], [.0340, .0250, .0190])
    for (n_, r_), t_ in zip((('Index', .0108), ('Middle', .0112), ('Ring', .0108), ('Little', .0096)), SPREAD):
        an, cl = WRAP[n_]; y_ = .0100 + t_ * THS[1]; c_ = TUBE + r_ + .0006; q_ = []
        for k, a_ in enumerate(np.radians(an)): e_ = c_ + (.0045 if k == 0 else 0); q_.append(V(e_ * np.cos(a_), y_ + sum(cl[:k]), e_ * np.sin(a_)))
        FQ[n_] = (q_, r_); mc = WR + (q_[0] - WR) * .24 + V(.002, 0, 0) + THS * t_ * .35
        bone(n_ + 'Metacarpal', mc, 'Wrist'); caps[HB[-1]] = (mc, q_[0], .0125)
        for k, z_ in enumerate(('Proximal', 'Intermediate', 'Distal')): bone(n_ + z_, q_[k], HB[-1]); caps[HB[-1]] = (q_[k], q_[k + 1], r_)
        bone(n_ + 'Pad', q_[3], HB[-1]); caps[HB[-1]] = (q_[3], q_[3] + V(1e-4, 0, 0), r_ * .8)
    kc = np.mean([FQ[q][0][0] for q in FQ], 0); mid_ = WR * .42 + kc * .58
    def hand(p):
        raw = p; p = warp(p, -1); d = ell(p, mid_ + V(.0045, 0, 0), (.0135, .0430, .0440), HR); d = su(d, ell(p, WR + UPH * .026 + THS * .014 + V(-.008, 0, 0), (.0150, .0170, .0270), HR), .014); d = su(d, ell(p, WR + UPH * .026 - THS * .018 + V(.002, 0, 0), (.0140, .0170, .0290), HR), .014)   # palm, thenar and hypothenar pads
        d = su(d, ell(p, WR, (.0215, .0290, .0250), HR), .02); d = su(d, cone(p, WR, WR + BACK * .030, .0275, .0300), .016)
        f = None
        for n_, (q_, r_) in FQ.items():
            e = np.minimum.reduce([cone(p, q_[k], q_[k + 1], r_ * (1.07 - .06 * k), r_ * (1.01 - .06 * k), -.0006, .5, .3) for k in range(3)]); m_ = cone(p, caps[n_ + 'Metacarpal'][0] + V(.004, 0, 0), q_[0] + V(.0015, 0, 0), .0115, r_ * 1.12); e = su(e, m_, .006); f = e if f is None else su(f, e, .0020)
        d = su(d, f, .008); f = np.minimum.reduce([cone(p, TH[k], TH[k + 1], TR[k], TR[k + 1]) for k in range(3)]); d = su(d, f, .009)
        d = su(d, cone(p, TH[1] + V(.004, .004, -.002), FQ['Index'][0][0] + V(-.006, -.004, 0), .0085, .0085), .012)       # web between thumb and hand
        # Long gauntlet over the sleeve, gathered by elastic at the wrist.
        a_ = (p - WR) @ BACK; cu = -su(-cone(p, WR + BACK * .014, WR + BACK * CUFF, .0310, .0620), -(a_ - CUFF + .006), .005); cu = cu + .0008 * np.sin(a_ * 640) * np.exp(-((a_ - .016) / .012) ** 2) + .0018 * noise(p, 1.6) * sm(.02, .05, a_); d = su(d, cu, .008)
        return np.maximum(d - .0004, TUBE + .0006 - torus(raw))
    hv, hn, ht = march(hand, (-.06, -.21, -.055), (.20, .135, .215), .0036); hq = warp(hv, -1); along = (hq - WR) @ UPH; arm = (hq - WR) @ BACK
    HD = np.stack([seg(hq, *map(np.asarray, caps[q][:2]))[1] - caps[q][2] for q in HB], 1); HD[:, 0] = np.where(arm > .0, HD[:, 0] - .02, .05 - .9 * arm); hd_ = HD.argmin(1); hadj = np.eye(24, dtype=bool)
    for i, p_ in enumerate(Hpar):
        if p_ >= 0: hadj[i, p_] = hadj[p_, i] = True
    MC = [i for i, q in enumerate(HB) if 'Metacarpal' in q]
    for i in MC:
        for j in MC: hadj[i, j] = True
        hadj[i, 1] = hadj[1, i] = True
    HW = np.exp(-np.maximum(HD - HD[np.arange(len(hv)), hd_][:, None], 0) / .0045) * hadj[hd_]; HW /= HW.sum(1, keepdims=True); HW = smooth(hv, ht, HW, 6)
    # Panel fields: along the glove (fingers negative, cuff positive), across from the thumb-edge seam (outside positive),
    # the web panel, and across the back of the hand.
    k_ = sm(-.012, .012, arm); web = V(.006, .014, .036)
    HF = np.stack([-along * (1 - k_) + arm * k_, (hq[:, 0] - .0270 + .10 * np.maximum(along - .05, 0)) * (1 - k_) + ((hq - WR) @ OUT2 - .001) * k_, .0250 - np.linalg.norm((hq - web) * V(1, .8, 1), axis=1), (hq - mid_) @ THS], 1)
    # Tendons stand out on the back of the hand when it grips hard.
    ten = sum(np.exp(-(seg(hq, caps[n_ + 'Metacarpal'][0] + V(.012, 0, 0), FQ[n_][0][0] + V(.010, 0, 0))[1] / .0045) ** 2) for n_ in FQ); HM = hn * (.0014 * ten * sm(.036, .044, hq[:, 0]))[:, None]
    clear = float((torus(hv) - TUBE).min())
    return dict(v=hv, n=hn, t=ht, W=HW, F=HF, M=HM, names=HB, par=Hpar, at=[warp(q) for q in HP], clear=clear)
HANDS = {'R': make_hand(True), 'L': make_hand(False)}; HB, Hpar = HANDS['R']['names'], HANDS['R']['par']
OPEN = {'Proximal': -50, 'Intermediate': -46, 'Distal': -26, 'ThumbMCP': 46, 'ThumbIP': 30, 'ThumbCMC': 24}
json.dump({'bones': len(HB), 'names': HB, 'parents': Hpar, 'at': {k: [q.tolist() for q in h['at']] for k, h in HANDS.items()}, 'open': OPEN, 'clearance': min(h['clear'] for h in HANDS.values()), 'back': BACK.tolist(), 'wrist': WR.tolist()}, open(A + 'hand_fit.json', 'w')); print('hand: %d bones, clearance %s mm' % (len(HB), {k: round(h['clear'] * 1000, 2) for k, h in HANDS.items()}))

# ---- helmet, head-bone space
hc = V(.024, .086, 0)
def helmet(p):
    """Full-face shell: round crown, sides and nape drawn in below the ears, a chin bar pushed forward and a bottom edge
    that climbs from chin to nape."""
    q = p - hc; low = sm(-.005, -.125, q[..., 1]); b = np.where(q[..., 0] > 0, .149 - .010 * low, .153 - .046 * low); up = np.where(q[..., 1] > 0, .137, .172); w = .1285 - .017 * low
    k = (np.abs(q[..., 0] / b) ** 2.1 + np.abs(q[..., 1] / up) ** 2.1 + np.abs(q[..., 2] / w) ** 2.15) ** (1 / 2.12); d = (k - 1) * .127
    d = su(d, ell(p, hc + V(.074, -.080, 0), (.096, .048, .086)), .050)                       # chin bar
    port = vis(p); d = d - .0020 * sm(.0, .005, port) + .0022 * sm(.004, .0, np.abs(port + .004))  # visor stands proud inside a groove
    for s in (-1, 1): d = su(d, ell(p, hc + V(.018, .004, s * .124), (.019, .019, .009)), .005)      # visor pivots
    d = np.maximum(d, -ell(p, hc + V(.176, -.080, 0), (.016, .0065, .034)))                   # one mouth vent
    d = np.maximum(d, -cone(p, hc + V(-.012, -.05, 0), hc + V(-.012, -.22, 0), .086, .094)); return np.maximum(d, -(q[..., 1] + .126 + .20 * np.clip(q[..., 0], -.16, .045)))
def vis(p): q = p - hc; a = np.arctan2(np.abs(q[..., 2]) * 1.05, q[..., 0] + .02); y = q[..., 1] - .006 - .010 * sm(.5, 1.5, a); h = .050 - .020 * sm(.75, 1.6, a); return np.minimum(h - np.abs(y), (1.52 - a) * .12)
gv, gn, gt = march(helmet, (-.18, -.09, -.15), (.24, .26, .15), .0056); q = gv - hc; swoosh = .028 - np.abs(q[:, 1] - .055 - .42 * np.maximum(-q[:, 0], -.05) * .55 - .02); GF = np.stack([vis(gv), swoosh, .017 - np.abs(q[:, 2]) - .3 * (q[:, 1] < .05), -(q[:, 1] + .098 + .12 * np.clip(-q[:, 0], -.05, .2))], 1)

# ---- foam neck collar, head/neck between helmet and suit (neck-bone space), and boots (foot-bone space)
def collar(p): r = np.hypot(p[..., 0] * .97 - .002, p[..., 2]); y = p[..., 1] - .040 - .06 * np.clip(-p[..., 0], -.06, .1); return np.hypot(np.maximum(np.abs(r - .0790 + .20 * y) - .003, 0), np.maximum(np.abs(y) - .030, 0)) - .0085      # stand-up suit collar, narrowing towards the helmet
cv, cn, ct = march(collar, (-.13, -.03, -.13), (.14, .09, .13), .0062)
def boot(p):
    s = cone(p, V(-.035, -.045, 0), V(.075, -.049, 0), .034, .038); s = su(s, cone(p, V(.075, -.049, 0), V(.155, -.055, 0), .038, .030), .02); d = su(s, cone(p, V(-.004, -.03, 0), V(-.006, .075, 0), .043, .0485), .045); d = su(d, ell(p, V(.045, -.022, 0), (.06, .03, .032)), .03)
    d = np.maximum(d, -(p[..., 1] + .074)); d = su(d, np.maximum(np.maximum(-(p[..., 1] + .078), p[..., 1] + .062), s - .004), .003); d = np.maximum(d, p[..., 1] - .082); return d - .0022 * np.exp(-((p[..., 1] - .072) / .006) ** 2) - .0025 * sm(.004, .0, np.abs(np.abs(p[..., 0] * .5 + p[..., 1] - .012) - .012) - .004)
bv, bn, bt = march(boot, (-.10, -.09, -.07), (.21, .10, .07), .0055); BF = np.stack([-(bv[:, 1] + .062), .014 - np.abs(bv[:, 0] * .5 + bv[:, 1] - .012), np.where(bv[:, 1] > -.05, bv[:, 0] - .105, -.2), .006 - np.abs(bv[:, 1] - .072)], 1)

# ---- forearm muscle swell under load
fm = {}
for s_ in 'LR':
    e_, w_ = AT['ForeArm' + s_], AT['Hand' + s_]; tt, _ = seg(v, e_, w_); q_ = v - e_ - ((v - e_) @ (w_ - e_) / ((w_ - e_) @ (w_ - e_)))[:, None] * (w_ - e_); ang = np.arctan2(q_ @ R['ForeArm' + s_][:, 2], q_ @ R['ForeArm' + s_][:, 0]); fm[s_] = n * (W[:, names.index('ForeArm' + s_)] * (.0052 * np.exp(-((tt - .27) / .2) ** 2) + .0014 * np.exp(-((tt - .75) / .2) ** 2) * np.maximum(0, np.cos(ang * 3))))[:, None]

# ---- GLB
gl = {'asset': {'version': '2.0'}, 'scene': 0, 'scenes': [{'nodes': []}], 'nodes': [], 'meshes': [], 'materials': [], 'accessors': [], 'bufferViews': [], 'buffers': [{}]}; buf = bytearray()
def acc(a, ty, ct, tgt=34962, mm=False):
    while len(buf) % 4: buf.append(0)
    raw = a.tobytes(); gl['bufferViews'].append({'buffer': 0, 'byteOffset': len(buf), 'byteLength': len(raw), **({'target': tgt} if tgt else {})}); buf.extend(raw); e = {'bufferView': len(gl['bufferViews']) - 1, 'componentType': ct, 'count': len(a) if ty != 'SCALAR' else a.size, 'type': ty}
    if mm: e.update(min=a.min(0).tolist(), max=a.max(0).tolist())
    gl['accessors'].append(e); return len(gl['accessors']) - 1
def add(name, v, n, t, F, mat, skin=None, parent=None, jw=None, morph=None):
    # Panel distances travel in the two uv sets, in centimetres.
    f = np.clip(F * 100, -14, 14).astype(np.float32); at = {'POSITION': acc(v.astype(np.float32), 'VEC3', 5126, mm=True), 'NORMAL': acc(n.astype(np.float32), 'VEC3', 5126), 'TEXCOORD_0': acc(f[:, :2].copy(), 'VEC2', 5126), 'TEXCOORD_1': acc(f[:, 2:].copy(), 'VEC2', 5126)}
    if skin is not None: w4 = np.argsort(-jw, 1)[:, :4]; x4 = np.take_along_axis(jw, w4, 1); x4 = x4 / x4.sum(1, keepdims=True); at['JOINTS_0'] = acc(w4.astype(np.uint16), 'VEC4', 5123); at['WEIGHTS_0'] = acc(x4.astype(np.float32), 'VEC4', 5126)
    if mat not in [m['name'] for m in gl['materials']]: gl['materials'].append({'name': mat})
    mo = {'targets': [{'POSITION': acc(m_.astype(np.float32), 'VEC3', 5126, mm=True)} for m_ in morph.values()]} if morph else {}; gl['meshes'].append({'name': name, **({'extras': {'targetNames': list(morph)}, 'weights': [0.0] * len(morph)} if morph else {}), 'primitives': [{**mo, 'attributes': at, 'indices': acc(t.astype(np.uint32).ravel(), 'SCALAR', 5125, 34963), 'material': [m['name'] for m in gl['materials']].index(mat)}]}); gl['nodes'].append({'name': name, 'mesh': len(gl['meshes']) - 1, **({'skin': skin} if skin is not None else {})}); i = len(gl['nodes']) - 1; (gl['scenes'][0]['nodes'] if parent is None else gl['nodes'][parent].setdefault('children', [])).append(i); print('  %-8s %6d triangles' % (name, len(t)))
gl['nodes'].append({'name': 'Driver', 'children': []}); gl['scenes'][0]['nodes'].append(0); base = 1
for i, b in enumerate(fit['bones']):
    p_ = par[i]; m = R[names[p_]].T @ R[names[i]] if p_ >= 0 else R[names[i]]; pos = R[names[p_]].T @ (AT[names[i]] - AT[names[p_]]) if p_ >= 0 else AT[names[i]]; from scipy.spatial.transform import Rotation as Ro
    gl['nodes'].append({'name': names[i], 'translation': pos.tolist(), 'rotation': Ro.from_matrix(m).as_quat().tolist()}); gl['nodes'][base + p_ if p_ >= 0 else 0].setdefault('children', []).append(base + i)
ib = np.stack([np.block([[R[k].T, -(R[k].T @ AT[k])[:, None]], [np.zeros((1, 3)), np.ones((1, 1))]]).T for k in names]).astype(np.float32).reshape(-1, 16); gl['skins'] = [{'joints': [base + i for i in range(len(names))], 'skeleton': base, 'inverseBindMatrices': acc(ib, 'MAT4', 5126, None)}]
add('Suit', v, n, t, F, 'suit', 0, 0, W, {'GripL': fm['L'], 'GripR': fm['R']})
for sd, k in ((1, 'R'), (-1, 'L')):
    h_ = HANDS[k]; HPw = h_['at']; ht = h_['t']; m_ = V(sd, 1, 1); root_ = len(gl['nodes']); gl['nodes'].append({'name': 'HandRig' + k, 'children': []}); gl['scenes'][0]['nodes'].append(root_)
    for i, q in enumerate(HB):
        pt = HPw[i] - (HPw[Hpar[i]] if Hpar[i] >= 0 else 0); gl['nodes'].append({'name': q + k, 'translation': (pt * m_).tolist()}); gl['nodes'][root_ + 1 + Hpar[i] if Hpar[i] >= 0 else root_].setdefault('children', []).append(root_ + 1 + i)
    ib = np.stack([np.block([[np.eye(3), -(q * m_)[:, None]], [np.zeros((1, 3)), np.ones((1, 1))]]).T for q in HPw]).astype(np.float32).reshape(-1, 16); gl['skins'].append({'joints': [root_ + 1 + i for i in range(24)], 'skeleton': root_ + 1, 'inverseBindMatrices': acc(ib, 'MAT4', 5126, None)})
    add('Glove' + k, h_['v'] * m_, h_['n'] * m_, ht if sd > 0 else ht[:, ::-1], h_['F'], 'glove', len(gl['skins']) - 1, root_, h_['W'], {'Tendon': h_['M'] * m_})
add('Helmet', gv, gn, gt, GF, 'helmet'); add('Collar', cv, cn, ct, np.full((len(cv), 4), -.2), 'collar'); add('Boot', bv, bn, bt, BF, 'boot')
while len(buf) % 4: buf.append(0)
gl['buffers'][0]['byteLength'] = len(buf); js = json.dumps(gl).encode(); js += b' ' * (-len(js) % 4); open(SRC, 'wb').write(struct.pack('<III', 0x46546c67, 2, 28 + len(js) + len(buf)) + struct.pack('<II', len(js), 0x4e4f534a) + js + struct.pack('<II', len(buf), 0x4e4942) + bytes(buf)); print('weights, worst sum error %.1e' % abs(ww.sum(1) - 1).max(), 'bytes', len(buf))
