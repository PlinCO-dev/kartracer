#!/usr/bin/env python3
"""Tailors the racing suit: paints its 2048 px texture set from the finished driver mesh.

    python tools/make_suit_textures.py            (after tools/fix_driver_anatomy.py)

Reads   tools/build/suit_bake.npz, assets/driver_fit.json
Writes  assets/textures/driver_suit/suit_albedo.png   the livery, blue / white / yellow / black
                                    suit_normal.png   OpenGL (+Y): twill, ribs, seams, stitches, folds
                                    suit_orm.png      occlusion, roughness 0.78 to 0.88, metallic 0
                                    suit_mask.png     red: team colour, green: piping; rivals are re-dyed from it
                                    suit_weave_normal.png   tiling twill for close-ups

Every texel knows its place on the body, so patterns are drawn in centimetres on the driver, not in the
atlas, and run straight across the cuts between panels. Relief is one height map in millimetres; the
normal and occlusion maps both come from it.
"""
import json, os
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import ndimage as nd

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, "assets", "textures", "driver_suit")
N = 2048
BLUE, WHITE, YELLOW, BLACK, CHAR = [np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], np.float32) / 255 for h in ("1868de", "dcdcd6", "e8e41e", "1d1f24", "34373d")]

b = np.load(os.path.join(HERE, "build", "suit_bake.npz"))
fit = json.load(open(os.path.join(ROOT, "assets", "driver_fit.json")))
V = lambda *a: np.array(a, np.float32)


def quat(q):
    x, y, z, w = q
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]], np.float32)


AT = {q["name"]: V(*q["rest"][:3]) for q in fit["bones"]}
R = {q["name"]: quat(q["rest"][3:]) for q in fit["bones"]}
P = lambda n, *o: AT[n] + R[n] @ V(*o)
unit = lambda a: a / np.linalg.norm(a)


def sm(lo, hi, x):
    t = np.clip((x - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)


# ---- where each texel lies on the body
tri, uv = b["tri"], b["uv"] * N
uv = np.stack([uv[..., 0], N - uv[..., 1]], -1)                # image rows run down
face = np.full((N, N), -1, np.int32)
bary = np.zeros((N, N, 2), np.float32)
lo, hi = np.floor(uv.min(1) - 1).astype(int).clip(0), np.ceil(uv.max(1) + 1).astype(int).clip(max=N)
e1, e2 = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
det = e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0]
for f in np.nonzero(abs(det) > 1e-9)[0]:
    x, y = np.arange(lo[f, 0], hi[f, 0]) + .5 - uv[f, 0, 0], np.arange(lo[f, 1], hi[f, 1])[:, None] + .5 - uv[f, 0, 1]
    s = (x * e2[f, 1] - y * e2[f, 0]) / det[f]
    t = (y * e1[f, 0] - x * e1[f, 1]) / det[f]
    k = (s >= -.001) & (t >= -.001) & (s + t <= 1.001)
    sl = np.s_[lo[f, 1]:hi[f, 1], lo[f, 0]:hi[f, 0]]
    face[sl][k] = f
    bary[sl][k] = np.stack([s, t], -1)[k]
on = face >= 0
T = tri[face[on]]
w = np.concatenate([1 - bary[on].sum(1, keepdims=True), bary[on]], 1)
mix_ = lambda a: np.einsum("ij,ij...->i...", w, a[T].astype(np.float32))
p, n, F = mix_(b["p"]), mix_(b["n"]), mix_(b["fields"])
n /= np.linalg.norm(n, axis=1, keepdims=True)
names = list(b["names"])
W = {q: mix_(b["w"][:, i]) for i, q in enumerate(names)}
real = np.linalg.norm(np.cross(b["p"][tri[:, 1]] - b["p"][tri[:, 0]], b["p"][tri[:, 2]] - b["p"][tri[:, 0]]), axis=1)
size = np.zeros((N, N), np.float32)
size[on] = np.sqrt(real / np.maximum(abs(det), 1e-9))[face[on]] * 1000        # mm a texel
fill = nd.distance_transform_edt(~on, return_distances=False, return_indices=True)


def full(a):
    g = np.zeros((N, N) + a.shape[1:], np.float32)
    g[on] = a
    return g[fill[0], fill[1]]                                   # bleed past the panel edges, so mips stay clean


size = nd.uniform_filter(size[fill[0], fill[1]], 9)
cm = np.median(size[on]) / 10
print("%.1f million texels, %.2f mm each" % (on.sum() / 1e6, cm * 10))

rng = np.random.default_rng(51)
lattice = nd.gaussian_filter(rng.standard_normal((64, 64, 64)).astype(np.float32), 1.6, mode="wrap")
lattice /= abs(lattice).max()


def noise(freq, shift=0.0):
    q = ((p * freq * 8 + shift) % 64).T
    return nd.map_coordinates(lattice, q, order=1, mode="grid-wrap")




def true_cm(d):
    """Where a panel field runs flat its lines would swell; divide by the slope to get real distance back."""
    g = nd.gaussian_filter(full(np.clip(d, -6, 6)), 4)                      # irons out the steps of the coarse mesh too
    gy, gx = np.gradient(g)
    slope = nd.gaussian_filter(np.hypot(gx, gy) / (size / 10), 10)
    return np.where(abs(d) < 3, g[on], d) / np.clip(slope[on], .22, 1.6)


over = lambda d, soft=cm * .75: sm(-soft, soft, d)                       # 1 inside, one texel of edge
band = lambda d, half: over(half - abs(d))
bump = lambda d, wide: np.exp(-(d / wide) ** 2)

# ---- limbs and frames, centimetres from here on
TL, LL, NL = [(p - AT[q]) @ R[q] * 100 for q in ("Thorax", "Lumbar", "Neck")]
arm = sum(W[k + s] for k in ("UpperArm", "ForeArm", "ForearmTwist", "Hand") for s in "LR")
leg = sum(W[k + s] for k in ("Thigh", "Shank", "Foot") for s in "LR")
trunk = np.clip(1 - arm - leg, 0, 1)
front = n @ R["Thorax"][:, 0]
side = np.where(p[:, 2] > 0, 1.0, -1.0).astype(np.float32)
run = TL[:, 1] * trunk                                                   # distance along whatever the seam runs along
for s in "LR":
    for a, c, d, ks in (("UpperArm", "ForeArm", "Hand", ("UpperArm", "ForeArm", "ForearmTwist", "Hand")), ("Thigh", "Shank", "Foot", ("Thigh", "Shank", "Foot"))):
        u0, u1 = unit(AT[c + s] - AT[a + s]), unit(AT[d + s] - AT[c + s])
        t = (p - AT[c + s]) @ u0
        run = run + np.where(t < 0, t, (p - AT[c + s]) @ u1) * 100 * sum(W[k + s] for k in ks)

# ---- panels, as distances to their edges: positive inside
z = abs(TL[:, 2])
a0, a1 = np.array([31.0, 7.6]), np.array([14.5, 17.6])                    # raglan seam, neck to armpit (up, out)
d_ = (a1 - a0) / np.linalg.norm(a1 - a0)
raglan = (TL[:, 1] - a0[0]) * d_[1] - (z - a0[1]) * d_[0]
yoke = true_cm(F[:, 1])
high = TL[:, 1] - 13.5 - 3 * sm(-.2, .5, front) + 6 * arm
blue = true_cm(np.maximum(F[:, 0], np.minimum(raglan, high)))
white = np.minimum(np.maximum(yoke, -30), -blue - .0)
pipe = blue + .36                                                       # centre line of the piping, just outside the blue
belt = np.where(leg + arm < .5, 2.1 - abs(LL[:, 1] - 1.5), -9)
pads = np.where(leg > .4, F[:, 3], -9)

gus = np.full(len(p), -9.0, np.float32)                                    # stretch-knit panels
rib = np.zeros(len(p), np.float32)
for s, sd in (("L", -1), ("R", 1)):
    q = (p - (AT["UpperArm" + s] + R["Thorax"] @ V(-.062, -.082, -sd * .030))) @ R["Thorax"] * 100      # behind the armpit
    e = np.linalg.norm(q / V(5.5, 8.5, 5.0), axis=1)
    g = np.where(front < .25, (1 - e) * 5.0, -9)
    rib = np.where(g > gus, q[:, 1] + .25 * q[:, 2] * sd, rib)
    gus = np.maximum(gus, g)
    ax = unit(AT["Shank" + s] - AT["Thigh" + s])                                   # above the knee
    q = p - AT["Shank" + s]
    t = q @ ax * 100
    fr = R["Thigh" + s][:, 0]
    q = q - (q @ ax)[:, None] * ax
    ang = np.arctan2(q @ np.cross(ax, fr), q @ fr)
    g = np.where(W["Thigh" + s] > .35, np.minimum(3.3 - abs(t + 9.8), 5.4 - abs(ang) * 7.0), -9)
    rib = np.where(g > gus, t, rib)
    gus = np.maximum(gus, g)
g = np.where((front < 0) & (leg + arm < .5), np.minimum(5.2 - abs(LL[:, 1] - 9.8), 11 - abs(LL[:, 2])), -9)   # small of the back
rib = np.where(g > gus, LL[:, 1], rib)
gus = np.maximum(gus, g)
gus = np.where(abs(blue) > 50, gus, gus)

flap = np.where((front > 0) & (trunk > .6), 1.7 - abs(TL[:, 2] - .5), -9)         # storm flap over the zip
flap = np.minimum(flap, 27.5 - TL[:, 1])
strap = np.where((trunk > .5) & (np.hypot(NL[:, 0], NL[:, 2]) < 8.2), 1.6 - abs(NL[:, 1] - 4.6), -9)                      # collar strap and its tab
tab = np.minimum(np.where(front > 0, 3.4 - abs(NL[:, 2] - 2.4), -9), strap + .2)
buckle = np.minimum(np.where(front > 0, 4.2 - abs(LL[:, 2] - 2.0), -9), belt + .15)

# ---- colour
on_g, on_b, on_belt, on_pad = over(gus), over(blue), over(belt), over(pads)
col = np.repeat(BLACK[None], len(p), 0)


def paint(c, k):
    global col
    col = col + (c - col) * k[:, None]


paint(WHITE, over(white))
paint(BLUE, on_b)
piping = band(pipe, .24) * over(.6 + abs(white) * 0 + 9)
paint(BLACK * 1.25, over(flap) * over(-white))
paint(YELLOW, piping)
team = on_b.copy()
line = piping.copy()
for k, c in ((on_g, CHAR), (on_pad, BLACK * 1.35), (on_belt, BLACK * 1.5), (over(buckle), BLACK * 2.0), (over(strap), BLACK * 1.4), (over(tab), BLUE)):
    paint(c, k)
    team, line = team * (1 - k), line * (1 - k)
team = np.maximum(team, over(tab))
edge = band(buckle, .11)
paint(YELLOW, edge)
line, team = np.maximum(line, edge), team * (1 - edge)

# ---- lettering across the shoulders
try:
    font = ImageFont.truetype(os.path.join(ROOT, "assets", "saira-condensed-latin-900-normal.woff2"), 150)
    im = Image.new("L", (1100, 200))
    ImageDraw.Draw(im).text((550, 100), "KARTRACER", font=font, fill=255, anchor="mm")
    box = im.getbbox()
    word = np.asarray(im.crop(box), np.float32) / 255
    wide = 15.0
    tall = wide * word.shape[0] / word.shape[1]
    ix, iy = (TL[:, 2] / wide + .5) * word.shape[1], (.5 - (TL[:, 1] - 22.5) / tall) * word.shape[0]
    ink = nd.map_coordinates(word, [iy, ix], order=1, mode="constant") * (front < -.2) * over(white)
    paint(BLACK, ink)
except OSError as e:
    print("no lettering:", e)
    ink = np.zeros(len(p), np.float32)

# ---- relief, millimetres
H = np.zeros(len(p), np.float32)
warp = noise(1.1, 7)
H += 1.0 * noise(1.5, 3) + .45 * noise(4.0, 11)                           # cloth never lies quite flat


def rays(at, out, along, count, amp, reach, seed):
    """Tension folds: ridges fanning out from a point where the cloth is pulled in."""
    global H
    out, along = unit(out), unit(along - out * (along @ out))
    q = (p - at) * 100
    r = np.linalg.norm(q, axis=1)
    a = np.arctan2(q @ np.cross(out, along), q @ along)
    wave = np.cos(a * count + 4.5 * noise(1.6, seed) + .08 * r)
    ridge = (1 - 2 * abs(wave) ** .85) * (.55 + .9 * abs(noise(1.3, seed + 5)) ** .5)     # sharp valleys, round tops, some deeper
    H -= amp * ridge * sm(2.0, 7.0, r) * np.exp(-(r / reach) ** 2) * sm(-.35, .25, n @ out)


for s, sd in (("L", -1), ("R", 1)):
    sh, el, ha, hp, kn, ft = [AT[k + s] for k in ("UpperArm", "ForeArm", "Hand", "Thigh", "Shank", "Foot")]
    inn = unit(unit(sh - el) + unit(ha - el))
    rays(el + inn * .045, inn, ha - sh, 5, 1.8, 9, 21 + sd)                 # inner elbow
    rays(sh + R["Thorax"] @ V(-.075, -.045, -sd * .035), -R["Thorax"][:, 0], V(0, 1, 0), 4, 1.5, 11, 31 + sd)   # shoulder blade
    rays(sh + R["Thorax"] @ V(.055, -.060, -sd * .025), R["Thorax"][:, 0], V(0, 1, 0), 4, 1.4, 10, 41 + sd)      # front of the armpit
    crease = hp + V(.075, .085, 0)
    rays(crease, V(.2, 1, 0), V(0, 0, 1), 6, 2.0, 11, 51 + sd)                 # hip crease
    bent = unit(unit(hp - kn) + unit(ft - kn))
    rays(kn + bent * .055, bent, ft - hp, 6, 1.6, 9, 61 + sd)                 # back of the knee
    for c, ax, k, reach in ((el, unit(ha - sh), "arm", 6.0), (kn, unit(ft - hp), "leg", 7.5)):      # and creases across the bend
        q = (p - c) * 100
        H += .8 * np.sin((q @ ax) * 2.6 + 4 * warp) * np.exp(-(np.linalg.norm(q, axis=1) / reach) ** 2)
calm = 1 - .65 * np.maximum.reduce([on_g, on_belt, over(flap) * .6, on_pad * .8])
H *= calm

# Accordion knit: round ribs 7 mm apart, each with a fine cross-knit.
r_ = abs(np.sin(rib * np.pi / .72))
H += on_g * (1.15 * r_ ** .7 - .6)
pad_q = np.minimum(abs(np.sin((p[:, 0] + p[:, 1]) * 100 * np.pi / 2.0)), abs(np.sin((p[:, 0] - p[:, 1] + p[:, 2]) * 100 * np.pi / 2.0)))
H += on_pad * (1.6 + .7 * np.minimum(pad_q * 2.5, 1))
H += 1.3 * on_belt + .9 * over(buckle) + 1.1 * over(strap) + .9 * over(tab) + .8 * over(flap)
H += 1.1 * np.sqrt(np.clip(1 - (pipe / .26) ** 2, 0, 1)) * (1 - np.maximum(on_g, on_belt))                # piping is a cord

# Seams: a valley, slight puckering, and a twin row of stitches on each side.
plain = 1 - np.maximum(on_belt, over(strap)) * .9
thread = np.zeros(len(p), np.float32)
dash = lambda s, off=0.0: sm(.10, .24, abs((s / .52 + off) % 1 - .5) * -1 + .44)
knit = lambda s: s


def seam(d, rows, k=1.0, s=None):
    global H, thread
    s = run if s is None else s
    k = k * plain
    H -= .75 * bump(d, .13) * k
    H += .22 * np.sin(s * 2 * np.pi / 1.15 + 3 * warp) * bump(d, .8) * k
    for j, r in enumerate(rows):
        H -= .22 * bump(d - r, .16) * k
        thread = np.maximum(thread, bump(d - r, .062) * dash(s, .5 * (j % 2)) * k)


arc = run + .8 * TL[:, 2] * trunk
free = 1 - np.maximum(on_g, on_pad)
seam(blue, (.32, .62), free, arc)
seam(blue + .72, (-.30, -.60), free, arc)
only = over(-blue - .9) * free                                            # yoke edge, where no blue covers it
seam(np.where(abs(yoke) < 20, yoke, 20), (-.62, -.32, .32, .62), only * (trunk > .5), TL[:, 2] + .4 * TL[:, 0])
seam(gus, (-.62, -.32), 1.0, run + .9 * p[:, 2] * 100)
seam(pads, (-.32, .35), 1.0, (p[:, 0] + p[:, 2]) * 100)
seam(flap, (.30, .60), over(-white + 30), TL[:, 1])
plain = np.ones(len(p), np.float32)
seam(belt, (.30, .60), 1 - over(buckle), LL[:, 2] + LL[:, 0])
seam(buckle, (.32,), 1.0, LL[:, 2] + LL[:, 1])
seam(tab, (.30,), 1.0, NL[:, 2] + NL[:, 1])
seam(strap, (.28,), 1 - over(tab), NL[:, 2] + NL[:, 0])
H += .38 * thread

# ---- maps
yy, xx = np.mgrid[0:N, 0:N]
twill = np.where((xx + yy) % 5 < 2.5, 1.0, -1.0).astype(np.float32) * (.6 + .4 * np.where((xx - yy) % 8 < 4, 1, -1))
Hg = full(H)
knit_g = full(on_g)
Hw = Hg + .022 * twill * (1 - knit_g) + .10 * knit_g * np.sin(xx * np.pi / 2.5)
gy, gx = np.gradient(Hw)
gx, gy = gx / size, gy / size
nz = 1 / np.sqrt(1 + gx ** 2 + gy ** 2)
normal = np.stack([-gx * nz, gy * nz, nz], -1)                                      # +Y is up the picture, against the rows
cavity = nd.gaussian_filter(Hg, 7) - Hg
fine = nd.gaussian_filter(Hg, 2) - Hg
wide_ = nd.gaussian_filter(Hg, 22) - Hg
ao = np.clip(1 - .16 * np.clip(cavity, 0, 3) - .35 * np.clip(fine, 0, 1) - .06 * np.clip(wide_, 0, 4), .45, 1)

paint(np.array([.78, .78, .74], np.float32), thread * .55 * over(-white))
paint(np.array([.55, .55, .52], np.float32), thread * .35 * over(white))
grain = 1 + .05 * noise(9, 5) + .03 * noise(2.0, 17)
C = full(np.clip(col * grain[:, None], 0, 1)) * (1 - .10 * np.clip(cavity, 0, 2.0))[..., None] * (1 + .025 * twill * (1 - knit_g))[..., None]
rough = .845 - .030 * on_b + .012 * over(white) + .035 * on_g - .035 * on_belt - .015 * on_pad - .030 * piping - .045 * thread + .018 * noise(3.0, 23)
rough = np.clip(full(rough) + .006 * twill, .78, .88)

os.makedirs(OUT, exist_ok=True)
save = lambda a, name: Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8)).save(os.path.join(OUT, name), optimize=True)
save(C, "suit_albedo.png")
save(normal * .5 + .5, "suit_normal.png")
save(np.stack([ao, rough, np.zeros_like(ao)], -1), "suit_orm.png")
m = np.stack([full(team), full(line), np.zeros((N, N), np.float32)], -1)
save(m.reshape(N // 2, 2, N // 2, 2, 3).mean((1, 3)), "suit_mask.png")

# Tiling 2/2 twill, 16 yarns each way: about 1.1 mm a yarn at the scale the shader uses.
M = 512
y, x = np.mgrid[0:M, 0:M] / (M / 16)
up = ((np.floor(x) + np.floor(y)) % 4) < 2
bx, by = np.sin((x % 1) * np.pi), np.sin((y % 1) * np.pi)
h = np.where(up, by ** .6 * (.75 + .25 * np.sin(((x + np.floor(y)) % 2) / 2 * np.pi)), bx ** .6 * (.75 + .25 * np.sin(((y + np.floor(x)) % 2) / 2 * np.pi)) * .85)
h = nd.gaussian_filter(h, 1.2, mode="wrap") * 5
gx, gy = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / 2, (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / 2
nz = 1 / np.sqrt(1 + gx ** 2 + gy ** 2)
save(np.stack([-gx * nz, gy * nz, nz], -1) * .5 + .5, "suit_weave_normal.png")
g = rough[on]
print("roughness %.2f to %.2f, relief %.1f mm, occlusion from %.2f" % (g.min(), g.max(), np.ptp(H), ao.min()))
