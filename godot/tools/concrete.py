#!/usr/bin/env python3
"""Sealed concrete and moulded barrier faces, drawn at high resolution to match photographs of a real
indoor kart hall: warm beige slab, cloudy sealer, trowel scuffs, exposed grain and pores; HDPE with
smeared rubber. Everything here is generated, no photo pixels. Run: python3 godot/tools/concrete.py"""
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage as nd
A = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets') + '/'
rng = np.random.default_rng(12)

def cloud(n, lo, hi, p=1.0):
    """Tileable noise holding wavelengths from lo to hi pixels; p tilts it towards the long ones."""
    f = np.hypot(*np.meshgrid(np.fft.fftfreq(n), np.fft.fftfreq(n))); a = np.where((f > 1 / hi) & (f < 1 / lo), 1 / np.maximum(f, 1e-6) ** p, 0)
    z = np.fft.ifft2(np.fft.fft2(rng.standard_normal((n, n))) * a).real; return z / z.std()
def sm(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def strokes(n, count, length, width, spread=1.0):
    """Short curved scuffs, wrapped at the edges so the tile has no seam."""
    im = Image.new('L', (n, n)); d = ImageDraw.Draw(im); base = rng.uniform(0, 6.28, 9)
    for _ in range(count):
        x, y = rng.uniform(0, n, 2); a = rng.choice(base) + rng.normal(0, .25 * spread); c = rng.normal(0, .02); l = rng.uniform(.4, 1.6) * length; pts = []
        for k in range(7): pts.append((x, y)); x += np.cos(a) * l / 6; y += np.sin(a) * l / 6; a += c * l / 6
        g = int(rng.uniform(40, 255))
        for ox in (-n, 0, n):
            for oy in (-n, 0, n):
                if all(-l < px + ox < n + l and -l < py + oy < n + l for px, py in (pts[0], pts[-1])): d.line([(px + ox, py + oy) for px, py in pts], fill=g, width=int(rng.integers(1, width + 1)))
    return np.asarray(im, np.float32) / 255
def dots(n, count, r0, r1):
    im = np.zeros((n, n), np.float32)
    for _ in range(count):
        r = rng.uniform(r0, r1) * rng.uniform(.5, 1); x, y = rng.integers(0, n, 2); k = int(r + 2); yy, xx = np.mgrid[-k:k + 1, -k:k + 1]; m = np.clip(r + .5 - np.hypot(xx * rng.uniform(.7, 1.3), yy), 0, 1)
        iy, ix = np.ix_((np.arange(-k, k + 1) + y) % n, (np.arange(-k, k + 1) + x) % n); im[iy, ix] = np.maximum(im[iy, ix], m)
    return im
def normal(h, k):
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * k; gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * k; n = np.dstack([-gx, gy, np.ones_like(h)]); n /= np.linalg.norm(n, axis=2, keepdims=True); return ((n * .5 + .5) * 255).astype(np.uint8)

# ---- the slab: 2048 px over 4 m, 2 mm to the pixel
n = 2048; big = cloud(n, 160, 1400, 1.3); mid = cloud(n, 24, 220, 1.1); fine = cloud(n, 2, 7, .3); grain = cloud(n, 2, 4, 0)
base = np.array([171., 159., 140.]); warm = np.array([10., 2., -9.]); L = 1 + .030 * big + .020 * mid + .040 * fine
# Sealer worn through in patches: darker, browner, with a fairly crisp edge.
worn = sm(.75, 1.15, big + .35 * mid + .06 * fine) * .55; pale = sm(.9, 1.7, -big + .5 * cloud(n, 40, 300, 1))
grit = sm(.7, 1.9, grain + .45 * cloud(n, 60, 420, 1))                                                     # exposed sand, in drifts
sc = nd.gaussian_filter(strokes(n, 5200, 34, 1), .5, mode='wrap') * sm(-.4, 1.2, cloud(n, 80, 500, 1)); sw = nd.gaussian_filter(strokes(n, 130, 520, 9, .3), 5, mode='wrap')
pore = dots(n, 900, .6, 1.8) + dots(n, 26, 2, 5) * .8; fleck = dots(n, 420, .7, 2.2)
c = base[None, None] * L[..., None] + warm * (.10 * mid + .12 * big)[..., None]
c = c * (1 - .11 * worn[..., None] * np.array([.85, 1.0, 1.22])) + pale[..., None] * np.array([7, 8, 9])
c *= (1 - .20 * grit)[..., None]; c += (sc * 26)[..., None] + (sw * 5)[..., None] + (fleck * 20)[..., None]; c *= (1 - .62 * np.clip(pore, 0, 1))[..., None]
Image.fromarray(c.clip(0, 255).astype(np.uint8)).save(A + 'concrete.jpg', quality=90, subsampling=0)
Image.fromarray(normal(nd.gaussian_filter(.30 * fine + .35 * grain - 2.2 * np.clip(pore, 0, 1) + .5 * sc + .5 * mid, .6, mode='wrap'), .16)).save(A + 'concrete-n.jpg', quality=88)
# ---- close-up grain, 1024 px over 0.7 m, multiplied in near the camera
m = 1024; g = cloud(m, 2, 5, .2) * .5 + cloud(m, 5, 18, .6) * .6; d = 128 * (1 + .11 * g) * (1 - .55 * np.clip(dots(m, 700, .8, 2.6), 0, 1)) + dots(m, 500, 1, 3) * 26 + nd.gaussian_filter(strokes(m, 700, 40, 1), .5, mode='wrap') * 24
Image.fromarray(d.clip(0, 255).astype(np.uint8)).save(A + 'concrete-d.jpg', quality=88)

# ---- barrier faces, 1024 x 512 over one block: bump rubber smeared along the lower half, in the direction of travel
def face(col, rub, scuff, name, panel=False):
    h, w = 512, 1024; f = np.ones((h, w, 3), np.float32) * np.array(col, np.float32); yy, xx = np.mgrid[0:h, 0:w]; soft = nd.gaussian_filter(rng.standard_normal((h, w)), (14, 40)); soft /= soft.std()
    f *= (1 + .018 * soft + .010 * rng.standard_normal((h, w)))[..., None]; f *= (1 - .16 * sm(.80, 1, yy / h))[..., None]
    if panel: k = sm(0, 3, 330 - abs(xx - w * .52)) * sm(0, 3, 105 - abs(yy - h * .62)); f = f * (1 - k[..., None]) + np.array([24, 25, 28]) * k[..., None]
    sk = nd.gaussian_filter(rng.standard_normal((h, w)), (.9, 46)); sk /= sk.std(); br = nd.gaussian_filter(rng.standard_normal((h, w)), (26, 120)); br /= br.std()
    band = np.exp(-((yy - h * (.62 + .06 * np.sin(xx / 260 + rng.uniform(0, 6)))) / (h * .20)) ** 2) * sm(.02, .12, xx / w) * sm(.99, .86, xx / w)
    a = np.clip(sm(.1, 1.5, sk + .8 * br + 1.7 * band - .7) * band * 1.25, 0, 1) * scuff; f = f * (1 - a[..., None]) + np.array(rub, np.float32) * a[..., None]
    sk2 = nd.gaussian_filter(rng.standard_normal((h, w)), (.7, 60)); sk2 /= sk2.std(); f += (sm(1.9, 3.2, sk2) * 34)[..., None] * (.6 if sum(col) > 300 else 1)
    Image.fromarray(f.clip(0, 255).astype(np.uint8)).save(A + name, quality=90, subsampling=0)
face((233, 203, 18), (30, 28, 24), .92, 'barrier-yellow.jpg'); face((27, 28, 31), (58, 59, 62), .50, 'barrier-black.jpg'); face((233, 203, 18), (30, 28, 24), .7, 'barrier-panel.jpg', True)
print('concrete %d px over 4 m, three barrier faces' % n)
