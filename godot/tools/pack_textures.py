#!/usr/bin/env python3
"""Turn raw PBR maps into the textures the Godot shaders read.

    python tools/pack_textures.py [--raw DIR] [--out DIR]

raw_textures/<material>/ holds albedo, normal (DirectX), AO, roughness and metallic maps.
assets/textures/<material>/ receives <material>_albedo.png, _normal.png (OpenGL) and _orm.png
(R = ambient occlusion, G = roughness, B = metallic).
A core material without a raw folder gets a procedural placeholder.
"""
import argparse
import re
import subprocess
import sys
from pathlib import Path

try:
    import numpy as np
    from PIL import Image
except ImportError:
    subprocess.check_call([sys.executable, "-m", "pip", "install", "pillow", "numpy"])
    import numpy as np
    from PIL import Image

ROOT = Path(__file__).resolve().parents[1]  # the folder with project.godot, so res://
MAX_SIZE = 4096
PLACEHOLDER = 1024
CORE = ("concrete", "hdpe_plastic", "kart_tire", "galvanized_steel")
EXTENSIONS = {".png", ".jpg", ".jpeg", ".tga", ".tif", ".tiff", ".bmp", ".webp"}
# Checked in this order against the file name without the material's own name.
KINDS = (
    ("normal", {"normal", "normals", "nrm", "nor", "norm", "normaldx", "normalgl", "n"}),
    ("ao", {"ao", "ambientocclusion", "occlusion", "ambient", "occ"}),
    ("roughness", {"roughness", "rough", "rgh", "r"}),
    ("metallic", {"metallic", "metalness", "metal", "mtl", "m"}),
    ("albedo", {"albedo", "basecolor", "base", "diffuse", "diff", "color", "colour", "col", "d"}),
)


# --- reading -------------------------------------------------------------------------------------

def words(stem, material):
    """'Concrete_NormalDX-4K' of material 'concrete' -> {'normaldx', '4k', 'normal', 'dx'}"""
    rest = re.sub(re.escape(material), " ", stem, flags=re.I)
    parts = [p for p in re.split(r"[^A-Za-z0-9]+", rest) if p]
    out = {p.lower() for p in parts}
    for p in parts:
        out |= {w.lower() for w in re.findall(r"[A-Z]+(?![a-z])|[A-Z]?[a-z]+|\d+", p)}
    return out


def find_maps(folder):
    found = {}
    for path in sorted(folder.iterdir()):
        if path.suffix.lower() not in EXTENSIONS:
            continue
        tokens = words(path.stem, folder.name)
        for kind, names in KINDS:
            if tokens & names:
                opengl = kind == "normal" and bool(tokens & {"gl", "opengl", "normalgl"})
                # Of two normal maps, the DirectX one is the expected input.
                if kind not in found or (found[kind][1] and not opengl):
                    found[kind] = (path, opengl)
                break
        else:
            print(f"  warning: {path.name}: kind of map not recognised, skipped")
    return found


def fit(size):
    """At most MAX_SIZE on the longer edge, never enlarged, proportions kept."""
    scale = min(1.0, MAX_SIZE / max(size))
    return max(1, round(size[0] * scale)), max(1, round(size[1] * scale))


def to_8bit(image):
    """Pillow clips 16-bit greyscale when it converts, so scale it here."""
    if image.mode.startswith("I"):
        a = np.asarray(image).astype(np.float64)
        image = Image.fromarray(np.clip(a / 257.0 + 0.5, 0, 255).astype(np.uint8))
    elif image.mode == "F":
        a = np.asarray(image)
        image = Image.fromarray(np.clip(a * 255.0 + 0.5, 0, 255).astype(np.uint8))
    return image


def load(path, mode):
    with Image.open(path) as image:
        image = to_8bit(image).convert(mode)
    size = fit(image.size)
    return image if image.size == size else image.resize(size, Image.Resampling.LANCZOS)


def read_material(folder):
    maps = {}
    for kind, (path, opengl) in find_maps(folder).items():
        maps[kind] = load(path, "RGB" if kind in ("albedo", "normal") else "L")
        if kind == "normal" and opengl:
            print(f"  note: {path.name} is already OpenGL, green channel kept")
            maps["normal_is_opengl"] = True
    return maps


# --- writing -------------------------------------------------------------------------------------

def write_material(name, maps, out_root):
    out = out_root / name
    out.mkdir(parents=True, exist_ok=True)
    images = [m for m in maps.values() if isinstance(m, Image.Image)]
    size = max((m.size for m in images), key=lambda s: s[0] * s[1])
    for kind in ("albedo", "normal", "ao", "roughness", "metallic"):
        if kind not in maps:
            print(f"  note: {name} has no {kind} map, default used")

    albedo = maps.get("albedo") or Image.new("RGB", size, (128, 128, 128))
    albedo.save(out / f"{name}_albedo.png")

    normal = np.array(maps.get("normal") or Image.new("RGB", size, (128, 127, 255)))
    if not maps.get("normal_is_opengl"):
        normal[..., 1] = 255 - normal[..., 1]
    Image.fromarray(normal).save(out / f"{name}_normal.png")

    grey = [maps[k] for k in ("ao", "roughness", "metallic") if k in maps]
    orm_size = max((m.size for m in grey), key=lambda s: s[0] * s[1], default=size)
    channels = []
    for kind, default in (("ao", 255), ("roughness", 128), ("metallic", 0)):
        m = maps.get(kind) or Image.new("L", orm_size, default)
        channels.append(m if m.size == orm_size else m.resize(orm_size, Image.Resampling.LANCZOS))
    Image.merge("RGB", channels).save(out / f"{name}_orm.png")
    print(f"  {name}: {size[0]}x{size[1]}")


# --- placeholders --------------------------------------------------------------------------------

def noise(rng, exponent, low=1.0, high=1e9, stretch=(1.0, 1.0)):
    """Noise that tiles, mean 0 and deviation 1. Frequencies are in cycles per tile."""
    n = PLACEHOLDER
    fy = np.fft.fftfreq(n)[:, None] * n * stretch[1]
    fx = np.fft.rfftfreq(n)[None, :] * n * stretch[0]
    f = np.hypot(fx, fy)
    f[0, 0] = 1.0
    gain = f ** -exponent * (f >= low) * (f <= high)
    gain[0, 0] = 0.0
    a = np.fft.irfft2(np.fft.rfft2(rng.standard_normal((n, n))) * gain, s=(n, n))
    return a / a.std()


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def directx_normal(height, strength):
    """Height in pixels to a DirectX normal map, like a downloaded one: green points down."""
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 0.5 * strength
    down = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * 0.5 * strength
    n = np.stack([-dx, -down, np.ones_like(dx)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return Image.fromarray(np.round(n * 127.5 + 127.5).astype(np.uint8))


def grey(a):
    return Image.fromarray(np.round(np.clip(a, 0, 1) * 255).astype(np.uint8))


def tinted(value, colour):
    a = np.clip(value[..., None] * np.array(colour), 0, 1)
    return Image.fromarray(np.round(a * 255).astype(np.uint8))


def placeholder(name):
    rng = np.random.default_rng(sum(name.encode()))  # the same picture on every run
    n = PLACEHOLDER
    y, x = np.mgrid[0:n, 0:n] / n
    flat = np.zeros((n, n))
    if name == "concrete":
        clouds, grain = noise(rng, 1.6, 2, 60), noise(rng, 0.4, 60)
        pits = step(2.5, 3.3, noise(rng, 0.6, 30, 200))
        height = 0.9 * noise(rng, 1.2, 8) + 0.25 * grain - 5.0 * pits
        value = 0.56 + 0.035 * clouds + 0.018 * grain - 0.18 * pits
        rough, ao, metal, colour = 0.42 + 0.04 * clouds + 0.3 * pits, 1 - 0.5 * pits, flat, (1.0, 0.985, 0.955)
        strength = 0.10
    elif name == "hdpe_plastic":
        pebble = np.tanh(noise(rng, 0.0, 50, 95) * 1.3)
        height = pebble
        value = 0.86 + 0.012 * noise(rng, 1.5, 2, 40) + 0.012 * pebble
        rough, ao, metal, colour = 0.38 - 0.04 * pebble, 0.96 + 0.04 * pebble, flat, (1.0, 1.0, 1.0)
        strength = 0.35
    elif name == "kart_tire":
        # Slicks: circumferential wear along u, small rubber pick-up, no tread.
        wear = noise(rng, 0.9, 4, stretch=(6.0, 1.0))
        crumbs = step(2.0, 3.0, noise(rng, 0.5, 40, 220))
        height = 0.5 * wear + 0.35 * noise(rng, 0.3, 90) + 2.5 * crumbs
        value = 0.085 + 0.008 * wear + 0.02 * crumbs
        rough, ao, metal, colour = 0.80 + 0.03 * wear + 0.08 * crumbs, 1 - 0.08 * crumbs, flat, (1.0, 0.99, 0.98)
        strength = 0.22
    else:
        # Zinc spangle: flat crystals, found as the nearest of scattered points on a torus.
        count = 260
        points, shade = rng.random((count, 2)), rng.random(count)
        best, cell = np.full((n, n), 9.0), np.zeros((n, n), int)
        for i, (px, py) in enumerate(points):
            ddx, ddy = np.abs(x - px), np.abs(y - py)
            d = np.minimum(ddx, 1 - ddx) ** 2 + np.minimum(ddy, 1 - ddy) ** 2
            closer = d < best
            best[closer], cell[closer] = d[closer], i
        spangle, fine = shade[cell], noise(rng, 0.5, 40)
        height = 0.25 * noise(rng, 1.3, 4) + 0.05 * fine
        value = 0.62 + 0.13 * spangle + 0.01 * fine
        rough, ao, metal, colour = 0.34 + 0.16 * spangle + 0.01 * fine, flat + 1, flat + 1, (0.97, 0.99, 1.0)
        strength = 0.12
    return {
        "albedo": tinted(value, colour), "normal": directx_normal(height, strength),
        "ao": grey(ao), "roughness": grey(rough), "metallic": grey(metal),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--raw", type=Path, default=ROOT / "raw_textures")
    parser.add_argument("--out", type=Path, default=ROOT / "assets" / "textures")
    args = parser.parse_args()

    done = set()
    if args.raw.is_dir():
        (args.raw / ".gdignore").touch()  # keeps Godot from importing the sources as well
        for folder in sorted(p for p in args.raw.iterdir() if p.is_dir()):
            maps = read_material(folder)
            if not any(isinstance(m, Image.Image) for m in maps.values()):
                print(f"  warning: {folder.name}: no maps found")
                continue
            write_material(folder.name, maps, args.out)
            done.add(folder.name)
    else:
        print(f"{args.raw} not found")
    for name in CORE:
        if name not in done:
            print(f"  {name}: no raw maps, generating a placeholder")
            write_material(name, placeholder(name), args.out)
    print(f"textures in {args.out}")


if __name__ == "__main__":
    main()
