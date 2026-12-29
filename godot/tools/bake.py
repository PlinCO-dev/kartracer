#!/usr/bin/env python3
"""Offline light baker for the indoor hall. Reads assets/home12.json, writes everything that is
static so the game never has to compute it: barrier layout, floor lightmap with soft shadows,
rubber and dust map, light volume, reflection panorama and livery. Run: python3 godot/tools/bake.py"""
import json, math, os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage as nd
A = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets') + '/'
rng = np.random.default_rng(7)
t = json.load(open(A + 'home12.json')); N, hw = t['n'], t['half']
x, y, tx, ty = (np.array(t[k]) for k in ('x', 'y', 'tx', 'ty')); lo = np.array(t['line_o'])
PAD, H = 8.0, 6.6; b = t['box']; X0, Y0, X1, Y1 = b[0] - PAD, b[1] - PAD, b[2] + PAD, b[3] + PAD; W, D = X1 - X0, Y1 - Y0
PX = 0.07; w, h = int(W / PX), int(D / PX); px, py = W / w, D / h
gx, gy = np.meshgrid(X0 + (np.arange(w) + .5) * px, Y0 + (np.arange(h) + .5) * py)
def dist(p, q): return np.sqrt(((x - p) ** 2 + (y - q) ** 2).min())

# ---- barrier blocks, one interlocking HDPE unit each, alternating yellow and black
blocks, tyres = [], []
for sg in (-1, 1):
    off = hw + .24; P = np.stack([x - ty * sg * off, y + tx * sg * off], 1); seg = np.linalg.norm(np.roll(P, -1, 0) - P, axis=1); cum = np.r_[0, np.cumsum(seg)]; tot = cum[-1]
    n = max(6, round(tot / 1.15 / 2) * 2); st = tot / n; Q = np.stack([np.interp((np.arange(n + 1) * st) % tot, cum, np.r_[P[:, k], P[0, k]]) for k in (0, 1)], 1)
    for i in range(n):
        a, c = Q[i], Q[i + 1]; d = c - a; l = float(np.hypot(*d)); an = math.atan2(d[1], d[0]) + (math.pi if sg < 0 else 0); m = (a + c) / 2
        blocks.append([round(float(m[0]), 3), round(float(m[1]), 3), round(an + rng.uniform(-.012, .012), 4), round(max(.3, l * 1.005), 3), 2 if rng.random() < .012 else i % 2])
        # Kart slicks stand in rows behind the blocks, overlapping, two deep where there is room.
        nx, ny = -d[1] / (l or 1) * sg, d[0] / (l or 1) * sg
        for k in range(3):
            for deep in ((0, 1) if k != 1 else (0,)):
                q = a + d * ((k + .5 * deep + .25) / 3) + np.array([nx, ny]) * (.40 + .235 * deep)
                if dist(*q) > hw + .56 + .235 * deep: tyres.append([round(float(q[0]), 2), round(float(q[1]), 2), round(an + rng.uniform(-.16, .16), 3), round(float(rng.uniform(.86, 1.04)), 2)])

# ---- LED high-bays on a regular grid, so the floor shader can reflect them exactly
nx_, ny_ = max(2, round(W / 10.4)), max(2, round(D / 8.6)); sx, sy = W / nx_, D / ny_; LH = 5.9; hx, hy = 1.3, .2
lights = [(X0 + sx * (i + .5), Y0 + sy * (j + .5)) for i in range(nx_) for j in range(ny_)]
cols = [[round(X0 + sx * i, 2), round(Y0 + sy * j, 2)] for i in range(1, nx_) for j in range(1, ny_) if dist(X0 + sx * i, Y0 + sy * j) > hw + .85]
big = [c + [round(float(rng.uniform(0, 6)), 2)] for c in cols if hw + 1.75 < dist(*c) < hw + 6]      # tractor tyres round the columns nearest the track

# ---- barrier mask and colour, seen from above
S = 2; im = Image.new('RGBA', (w, h)); dr = ImageDraw.Draw(im); pal = [(236, 208, 24, 255), (26, 27, 30, 255), (176, 34, 42, 255)]
for bx, by, an, l, k in blocks:
    c, s = math.cos(an), math.sin(an); dr.polygon([((bx + u * c - v * s - X0) / px, (by + u * s + v * c - Y0) / py) for u, v in ((-l / 2, -.24), (l / 2, -.24), (l / 2, .24), (-l / 2, .24))], fill=pal[k])
for cx, cy in cols: dr.rectangle([(cx - .16 - X0) / px, (cy - .16 - Y0) / py, (cx + .16 - X0) / px, (cy + .16 - Y0) / py], fill=(232, 203, 16, 255))
mask = np.array(im)[..., 3] > 0

# ---- floor irradiance: every fixture, distance and cosine falloff, soft shadow from the 0.5 m walls
E = np.zeros((h, w), np.float32); vol = np.zeros((h, w), np.float32)
for lx, ly in lights:
    r = 15.0; i0, i1 = max(0, int((lx - r - X0) / px)), min(w, int((lx + r - X0) / px)); j0, j1 = max(0, int((ly - r - Y0) / py)), min(h, int((ly + r - Y0) / py)); sl = np.s_[j0:j1, i0:i1]
    dx, dy = lx - gx[sl], ly - gy[sl]; d2 = dx * dx + dy * dy + LH * LH; e = LH ** 5 / d2 ** 2.5 * np.clip(1.15 - np.sqrt(dx * dx + dy * dy) / r, 0, 1); vol[sl] += e
    vis = np.ones_like(e)
    for hgt in (.06, .14, .24, .34, .45):  # march towards the light up to barrier height
        k = hgt / LH; ii = np.clip(((gx[sl] + dx * k - X0) / px).astype(int), 0, w - 1); jj = np.clip(((gy[sl] + dy * k - Y0) / py).astype(int), 0, h - 1); vis = np.minimum(vis, 1 - mask[jj, ii] * .92)
    E[sl] += e * vis
near = np.exp(-nd.distance_transform_edt(~mask) * PX / .16); E = nd.gaussian_filter(E, 1.1); bounce = nd.gaussian_filter(vol, 40) * .16 + .1
L = (E + bounce) * (1 - .5 * near); norm = np.percentile(vol, 60) * 1.0; L /= norm; vol = nd.gaussian_filter(vol / norm, 8)
warm = np.array([1.0, .985, .955]); near2 = nd.gaussian_filter(np.array(im)[..., :3].astype(np.float32) * mask[..., None] / 255, (5, 5, 0)) * .55
rgb = np.clip((L[..., None] * warm + near2 * L[..., None]) / 2.0, 0, 1) ** (1 / 2.2)
Image.fromarray((rgb * 255).astype(np.uint8)).save(A + 'floor_light.png')
Image.fromarray((np.clip(vol / 2, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8)).resize((256, int(256 * D / W)), Image.LANCZOS).save(A + 'hall_light.png')
br = nd.gaussian_filter(np.array(im).astype(np.float32), (2, 2, 0)); Image.fromarray(br.clip(0, 255).astype(np.uint8)).resize((w // 2, h // 2), Image.BILINEAR).save(A + 'barrier_map.png')

# ---- rubber, dust, drag marks
idx = np.zeros((h, w), np.int32); best = np.full((h, w), 1e9, np.float32)
from scipy.spatial import cKDTree
tr = cKDTree(np.stack([x, y], 1)); q = np.stack([gx.ravel(), gy.ravel()], 1); d_, i_ = tr.query(q, distance_upper_bound=hw + 1.5); on = np.isfinite(d_); i2 = np.where(on, i_, 0)
n_ = (q[:, 1] - y[i2]) * tx[i2] - (q[:, 0] - x[i2]) * ty[i2]; lat = np.where(on, n_, 99).reshape(h, w); lin = np.where(on, lo[i2], 0).reshape(h, w); lin = nd.gaussian_filter1d(lin, 0.1, axis=0)
ln = np.exp(-((lat - lin) / 1.0) ** 2); inside = np.abs(lat) < hw
noise = lambda s: (lambda q: (q - q.min()) / (q.max() - q.min()))(nd.gaussian_filter(rng.standard_normal((h, w)), s))
rub = inside * (ln * .62 + .12) * (.7 + .5 * noise(6)); mk = Image.new('L', (w * 2, h * 2)); md = ImageDraw.Draw(mk); kap = np.abs(np.array(t['line_k']))
for _ in range(520):  # tyre marks: pairs that follow the traffic, heavier where karts slide
    i = int(rng.choice(N, p=(kap + .02) / (kap + .02).sum())) - 6; ln_ = int(rng.integers(8, 34)); o0 = rng.normal(0, .75); dr_ = rng.normal(0, .035); g = int(rng.integers(30, 120))
    for e in (-.55, .55):
        pts = []
        for k in range(ln_):
            j = (i + k) % N; o = np.clip(lo[j] + o0 + dr_ * k + e, -hw + .15, hw - .15); pts.append(((x[j] - ty[j] * o - X0) / px * 2, (y[j] + tx[j] * o - Y0) / py * 2))
        a = Image.new('L', mk.size) if False else None; md.line(pts, fill=g, width=int(rng.integers(2, 5)))
mk = np.array(mk.filter(ImageFilter.GaussianBlur(1.1)).resize((w, h), Image.LANCZOS)).astype(np.float32) / 255; rub = np.clip(rub + mk * inside, 0, 1)
edge = np.clip((np.abs(lat) - (hw - 1.5)) / 1.5, 0, 1) * inside; dust = np.clip(edge * (.5 + .9 * noise(9)) - ln * 1.4, 0, 1) + (~inside) * .55 * noise(12)
Image.fromarray(np.dstack([rub * 255, np.clip(dust, 0, 1) * 255, np.zeros_like(rub)]).astype(np.uint8)).save(A + 'floor_wear.png')

# ---- reflection panorama: the hall traced from kart height, high dynamic range
pw, ph = 768, 384; u, v = np.meshgrid((np.arange(pw) + .5) / pw, (np.arange(ph) + .5) / ph); th, fi = v * math.pi, (u - .5) * 2 * math.pi
dxx, dyy, dzz = np.sin(th) * np.sin(fi), np.cos(th), -np.sin(th) * np.cos(fi); env = np.zeros((ph, pw, 3), np.float32); up = dyy > .001
tt = np.where(up, (H - .5) / np.maximum(dyy, 1e-3), 0); cxp, czp = dxx * tt, dzz * tt; env[up] = (.018, .018, .022); wall = np.hypot(dxx, dzz) / np.maximum(np.abs(dyy), 1e-3) > 30 / 6; env[up & wall] = (.17, .045, .045); hh = dyy / np.maximum(np.hypot(dxx, dzz), 1e-3) * 22 + .5; env[(hh > 1.3) & (hh < 2.8)] = (.12, .12, .13)
lx_ = (cxp + sx / 2) % sx - sx / 2; lz_ = (czp + sy / 2) % sy - sy / 2; led = up & (np.abs(lx_) < hx) & (np.abs(lz_) < hy * 1.6) & (np.hypot(cxp, czp) < 34); env[led] = (17, 16.6, 16)
fl = ~up; ft = .5 / np.maximum(-dyy, 1e-3); env[fl] = np.array([.23, .215, .19]) ; band = (np.abs(dyy) < .055); env[band & (((u * 46).astype(int) % 2) == 0)] = (.42, .36, .04); env[band & (((u * 46).astype(int) % 2) == 1)] = (.03, .03, .033)
env = nd.gaussian_filter(env, (.7, .7, 0)); m = env.max(-1); ex = np.ceil(np.log2(np.maximum(m, 1e-9))); rgbe = np.zeros((ph, pw, 4), np.uint8); rgbe[..., :3] = np.clip(env / (2.0 ** ex)[..., None] * 256, 0, 255); rgbe[..., 3] = ex + 128
with open(A + 'hall_env.hdr', 'wb') as f: f.write(b'#?RADIANCE\nFORMAT=32-bit_rle_rgbe\n\n-Y %d +X %d\n' % (ph, pw)); f.write(rgbe.tobytes())

# ---- contact shadow under a kart (x right, y back)
sh = Image.new('L', (192, 256)); d = ImageDraw.Draw(sh); R = lambda a, b_, c, e, f: d.rectangle([96 + a * 80, 128 + b_ * 80, 96 + c * 80, 128 + e * 80], fill=f)
R(-.62, -1.05, .62, -.75, 150); R(-.5, -.75, .5, .85, 160); R(-.64, -.35, .64, .3, 170); sh = sh.filter(ImageFilter.GaussianBlur(11)); d = ImageDraw.Draw(sh); s2 = Image.new('L', sh.size); d = ImageDraw.Draw(s2)
for a in (-1, 1): R(a * .52 - .07, -.7, a * .52 + .07, -.5, 235); R(a * .56 - .11, .35, a * .56 + .11, .57, 235)
s2 = s2.filter(ImageFilter.GaussianBlur(4)); a = np.maximum(np.array(sh), np.array(s2)); Image.fromarray(np.dstack([a * 0, a * 0, a * 0, a]).astype(np.uint8)).save(A + 'kart_shadow.png')

# ---- livery atlas. Own graphics in the reference palette: gloss black, carbon, electric blue, yellow pinstripe.
Z = 2048; lv = Image.new('RGB', (Z, Z), (12, 13, 15)); d = ImageDraw.Draw(lv); BL, YE, WH, BK = (24, 104, 222), (232, 228, 30), (240, 240, 236), (12, 13, 15)
cb = np.indices((Z, Z)); weave = (((cb[0] // 5 + cb[1] // 5) % 4) < 2) * 14 + 20; carbon = Image.fromarray(np.dstack([weave, weave, weave + 2]).astype(np.uint8))
from PIL import ImageFont
F = lambda s: ImageFont.truetype(FONT, s) if FONT else ImageFont.load_default(s)
FONT = next((p for p in ('/usr/share/fonts/truetype/dejavu/DejaVuSansCondensed-BoldOblique.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', '/usr/share/fonts/truetype/liberation/LiberationSans-BoldItalic.ttf') if os.path.exists(p)), None)
def reg(X, Y, w_, h_):
    def P(pts): return [(X + a * w_, Y + b_ * h_) for a, b_ in pts]
    def poly(pts, c, ol=None, wd=9):
        if c == 'carbon': m_ = Image.new('L', (Z, Z)); ImageDraw.Draw(m_).polygon(P(pts), fill=255); lv.paste(carbon, (0, 0), m_)
        elif c: d.polygon(P(pts), fill=c)
        if ol: q_ = P(pts); d.line(q_ + q_[:2], fill=ol, width=wd, joint='curve')
    def line(pts, c, wd): d.line(P(pts), fill=c, width=wd, joint='curve')
    def text(s, at, size, c, rot=0, flip=False):
        f = F(size); bb = f.getbbox(s); q_ = Image.new('L', (bb[2] + 8, bb[3] + 8)); ImageDraw.Draw(q_).text((4, 4), s, font=f, fill=255); q_ = q_.rotate(rot, expand=True); q_ = q_.transpose(Image.FLIP_LEFT_RIGHT) if flip else q_; p = P([at])[0]; lv.paste(Image.new('RGB', q_.size, c), (int(p[0] - q_.width / 2), int(p[1] - q_.height / 2)), q_)
    return poly, line, text
both = lambda f: [f(lambda a: a), f(lambda a: 1 - a)]
# steering panel: v runs from the floor end to the wheel end
poly, line, text = reg(0, 0, 1024, 1024); both(lambda m: (poly([(m(.0), 0), (m(.2), .0), (m(.3), .5), (m(.16), 1), (m(0), 1)], 'carbon'), poly([(m(.5), .80), (m(.12), .74), (m(.10), 1), (m(.5), 1)], BL), line([(m(.5), .80), (m(.12), .74), (m(.02), .70)], YE, 12), poly([(m(.5), .16), (m(.36), .40), (m(.40), .62), (m(.33), .66), (m(.27), .40), (m(.44), .10), (m(.5), .08)], BL), line([(m(.5), .20), (m(.37), .41), (m(.42), .66), (m(.5), .68)], YE, 10), line([(m(.24), .02), (m(.22), .34), (m(.04), .5)], YE, 9), poly([(m(.20), .36), (m(.03), .52), (m(.03), .40), (m(.19), .16)], BL)))
text('KR', (.5, .9), 120, WH, 180)
# nose: u across the kart, v from the underside up and over
poly, line, text = reg(0, 1024, 2048, 512); poly([(0, 0), (1, 0), (1, 1), (0, 1)], BK); both(lambda m: (poly([(m(0), .15), (m(.10), .15), (m(.16), 1), (m(0), 1)], 'carbon'), poly([(m(.05), .2), (m(.11), .2), (m(.17), 1), (m(.09), 1)], BL), poly([(m(.13), .18), (m(.33), .18), (m(.40), .40), (m(.24), .36)], YE), poly([(m(.30), .5), (m(.40), .52), (m(.42), .86), (m(.35), .72)], YE), poly([(m(.22), .60), (m(.31), .72), (m(.33), 1), (m(.23), 1)], BL), line([(m(.17), 1), (m(.22), .55), (m(.31), .70), (m(.345), 1)], YE, 9), line([(m(.02), .9), (m(.05), .3)], YE, 9)))
text('KARTRACER', (.5, .30), 88, WH, 180, False); d.rectangle([0, 1024, 2048, 1024 + 60], fill=BK)
# pod face: u from the back to the front, v from the bottom up
poly, line, text = reg(1024, 0, 1024, 512); poly([(0, 0), (1, 0), (1, 1), (0, 1)], BK); poly([(0, .05), (.34, .05), (.27, .66), (0, .74)], BL); poly([(.42, .1), (.95, .1), (.95, .45), (.5, .55)], 'carbon'); line([(0, .80), (.30, .70), (.38, .02)], YE, 11); line([(.30, .70), (.96, .60)], YE, 9); line([(.42, .12), (.98, .10)], YE, 8); poly([(.0, .86), (.6, .80), (.98, .84), (.98, .88), (0, .95)], YE)
text('51', (.17, .38), 210, WH, 180, True); text('KARTRACER', (.68, .32), 84, WH, 180, True)
# the other side, so that lettering reads properly on both: u from the back to the front, v from the bottom up
poly, line, text = reg(1024, 1536, 1024, 512); poly([(0, 0), (1, 0), (1, 1), (0, 1)], BK); poly([(0, .05), (.34, .05), (.27, .66), (0, .74)], BL); poly([(.42, .1), (.95, .1), (.95, .45), (.5, .55)], 'carbon'); line([(0, .80), (.30, .70), (.38, .02)], YE, 11); line([(.30, .70), (.96, .60)], YE, 9); line([(.42, .12), (.98, .10)], YE, 8); poly([(.0, .86), (.6, .80), (.98, .84), (.98, .88), (0, .95)], YE)
text('51', (.17, .38), 210, WH, 180); text('KARTRACER', (.68, .32), 84, WH, 180)
# rear plate, battery lid, plain swatch
poly, line, text = reg(1024, 512, 512, 512); poly([(0, 0), (1, 0), (1, 1), (0, 1)], BL); poly([(0, .84), (1, .84), (1, 1), (0, 1)], YE); text('51', (.5, .46), 250, WH, 180)
poly, line, text = reg(1536, 512, 512, 512); poly([(0, 0), (1, 0), (1, 1), (0, 1)], BK); poly([(0, .78), (1, .78), (1, 1), (0, 1)], BL); line([(.05, .7), (.3, .62), (.95, .72)], YE, 8); text('SWITCH OFF', (.5, .30), 62, WH, 0); text('BEFORE SWAP', (.5, .42), 54, YE, 0)
poly, line, text = reg(900, 1900, 124, 148); poly([(0, 0), (1, 0), (1, 1), (0, 1)], (235, 235, 230)); lv.save(A + 'livery.png')
# Glove prints: race number for the back of the hand, monogram for the cuff. White on black, used as a mask.
gp = Image.new('L', (512, 256), 0)
for i_, (s_, z_) in enumerate((('51', 190), ('KR', 170))): f_ = ImageFont.truetype(FONT, z_); b_ = f_.getbbox(s_); ImageDraw.Draw(gp).text((128 + 256 * i_ - (b_[0] + b_[2]) / 2, 128 - (b_[1] + b_[3]) / 2), s_, font=f_, fill=255)
gp.save(A + 'glove_print.png')
# glass-fibre weave of the seat, as a normal map
q = 256; yy, xx = np.mgrid[0:q, 0:q]; hgt = np.sin(xx / q * 2 * math.pi * 16) * .5 + .12 * np.sin(yy / q * 2 * math.pi * 32); gx_, gy_ = np.gradient(hgt, axis=1), np.gradient(hgt, axis=0); nn = np.dstack([-gx_ * 2.2, gy_ * 2.2, np.ones_like(hgt)]); nn /= np.linalg.norm(nn, axis=2, keepdims=True); Image.fromarray(((nn * .5 + .5) * 255).astype(np.uint8)).save(A + 'seat_n.png')
json.dump({'rect': [X0, Y0, W, D], 'h': H, 'led_h': LH, 'grid': [nx_, ny_], 'led': [hx, hy], 'blocks': blocks, 'tyres': tyres, 'columns': cols, 'big': big}, open(A + 'hall.json', 'w'))
print('hall %.0f x %.0f m, %d fixtures, %d blocks, %d tyres, %d columns, map %dx%d' % (W, D, len(lights), len(blocks), len(tyres), len(cols), w, h), FONT)
