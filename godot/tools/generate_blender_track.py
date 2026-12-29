"""Build the indoor circuit and export it to assets/models/track_layout.glb.

    node tools/track.mjs indoor350
    blender --background --python tools/generate_blender_track.py

The first writes the line that karts drive, and the rubbered groove is painted along it.

Written for and run with Blender 5.3.
Metres, Z up in here, +Y up in the exported file. The lap runs anticlockwise seen from above.
"""
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[1]  # res://
OUT = ROOT / "assets" / "models" / "track_layout.glb"

WIDTH = 6.5
SECTION = 0.75
LANE = 0.25            # spacing of floor vertices across the track, for the painted groove
KART_MARGIN = 0.75     # the line stays this far from the edge: half a kart
GROOVE_CORE, GROOVE_FADE = 0.45, 1.35
SHORTCUT = 0.015       # how much the line favours a short way over a gentle one

CURB_WIDTH, CURB_HEIGHT = 0.45, 0.035
CURB_RAMP = CURB_HEIGHT / math.tan(math.radians(20.0))
CURB_RADIUS = 12.0     # corners tighter than this get one
STRIPE = 0.5

BARRIER_OFFSET, BARRIER_STEP = 0.3, 2.0
LIGHT_HEIGHT, LIGHT_STEP = 6.5, 8.0

# The same corners the game's line solver uses. Its y runs south, Blender's north.
CIRCUIT = json.loads((ROOT / "tools" / "indoor350.json").read_text())
CORNERS = [(x, -y, radius) for x, y, radius in CIRCUIT["pts"]]
GAME_DATA = ROOT / "assets" / (CIRCUIT["id"] + ".json")


# --- centreline ----------------------------------------------------------------------------------

def build_curve():
    """Rounded polygon as a cyclic Bezier: straights are exact, arcs are within a millimetre."""
    knots = []  # position, handle in, handle out
    pts = [Vector((x, y, 0.0)) for x, y, _ in CORNERS]
    count = len(pts)
    for i, (p, (_, _, radius)) in enumerate(zip(pts, CORNERS)):
        a = (p - pts[i - 1]).normalized()
        b = (pts[(i + 1) % count] - p).normalized()
        turn = math.atan2(a.x * b.y - a.y * b.x, a.dot(b))
        cut = radius * math.tan(abs(turn) / 2)
        start = p - a * cut
        side = Vector((-a.y, a.x, 0.0)) * math.copysign(1.0, turn)
        centre = start + side * radius
        pieces = max(1, math.ceil(abs(turn) / math.radians(45.0)))
        handle = 4 / 3 * math.tan(abs(turn) / pieces / 4) * radius
        for k in range(pieces + 1):
            angle = turn * k / pieces
            c, s = math.cos(angle), math.sin(angle)
            r = start - centre
            pos = centre + Vector((c * r.x - s * r.y, s * r.x + c * r.y, 0.0))
            tan = Vector((c * a.x - s * a.y, s * a.x + c * a.y, 0.0))
            knots.append([pos, tan, handle if k else None, handle if k < pieces else None])
    for i, knot in enumerate(knots):  # handles along the straights
        after = knots[(i + 1) % len(knots)]
        if knot[3] is None:
            third = (after[0] - knot[0]).length / 3
            if (after[0] - knot[0]).dot(knot[1]) <= 0:
                raise ValueError("corners overlap: a straight has negative length")
            knot[3] = after[2] = third

    data = bpy.data.curves.new("TrackCentre", "CURVE")
    data.dimensions = "3D"
    spline = data.splines.new("BEZIER")
    spline.bezier_points.add(len(knots) - 1)
    for bp, (pos, tan, before, after) in zip(spline.bezier_points, knots):
        bp.handle_left_type = bp.handle_right_type = "FREE"
        bp.co, bp.handle_left, bp.handle_right = pos, pos - tan * before, pos + tan * after
    spline.use_cyclic_u = True
    obj = bpy.data.objects.new("TrackCentre", data)
    bpy.context.scene.collection.objects.link(obj)
    return spline


class Path2D:
    """A closed path sampled finely, with position, heading and curvature by distance."""

    def __init__(self, points, heading, curvature):
        gaps = np.linalg.norm(np.roll(points, -1, 0) - points, axis=1)
        self.s = np.concatenate([[0.0], np.cumsum(gaps)])
        self.length = float(self.s[-1])
        heading = np.unwrap(heading)
        turn = 2 * math.pi * round((heading[-1] - heading[0]) / (2 * math.pi))
        self.points = np.vstack([points, points[:1]])
        self.heading = np.append(heading, heading[0] + turn)
        self.curvature = np.append(curvature, curvature[0])

    def at(self, s):
        s = np.mod(s, self.length)
        pos = np.stack([np.interp(s, self.s, self.points[:, k]) for k in (0, 1)], -1)
        return pos, np.interp(s, self.s, self.heading), np.interp(s, self.s, self.curvature)

    def offset(self, side):
        """The parallel path this far to the left."""
        h = self.heading[:-1]
        normal = np.stack([-np.sin(h), np.cos(h)], -1)
        return Path2D(self.points[:-1] + normal * side, h, self.curvature[:-1])


def sample(spline):
    pts = spline.bezier_points
    pos, heading, curv = [], [], []
    for i, a in enumerate(pts):
        b = pts[(i + 1) % len(pts)]
        p = np.array([a.co, a.handle_right, b.handle_left, b.co])[:, :2].astype(float)
        steps = max(8, math.ceil(np.linalg.norm(p[3] - p[0]) / 0.05))
        t = (np.arange(steps) / steps)[:, None]
        u = 1 - t
        d1 = 3 * (u * u * (p[1] - p[0]) + 2 * u * t * (p[2] - p[1]) + t * t * (p[3] - p[2]))
        d2 = 6 * (u * (p[2] - 2 * p[1] + p[0]) + t * (p[3] - 2 * p[2] + p[1]))
        pos.append(u**3 * p[0] + 3 * u * u * t * p[1] + 3 * u * t * t * p[2] + t**3 * p[3])
        heading.append(np.arctan2(d1[:, 1], d1[:, 0]))
        curv.append((d1[:, 0] * d2[:, 1] - d1[:, 1] * d2[:, 0]) / np.linalg.norm(d1, axis=1) ** 3)
    return Path2D(np.vstack(pos), np.concatenate(heading), np.concatenate(curv))


def check_clearance(path):
    """Two parts of the lap must leave room for both barrier rows between them."""
    s = np.arange(0.0, path.length, 0.5)
    pos, _, _ = path.at(s)
    gap = np.linalg.norm(pos[:, None] - pos[None], axis=2)
    along = np.abs(s[:, None] - s[None])
    along = np.minimum(along, path.length - along)
    nearest = float(gap[along > 18.0].min())
    need = WIDTH + 2 * BARRIER_OFFSET + 0.55
    if nearest < need:
        raise ValueError(f"track passes {nearest:.2f} m from itself, needs {need:.2f}")
    return nearest


# --- racing line ---------------------------------------------------------------------------------

def driven_line(path, s):
    """The line the game's drivers follow, as metres left of the centreline."""
    game = json.loads(GAME_DATA.read_text())
    at = np.stack([game["x"], np.negative(game["y"])], -1)
    pos, _, _ = path.at(s)
    gap = np.linalg.norm(pos[:, None] - at[None], axis=2)
    if gap.min(axis=1).max() > 0.3:
        raise ValueError(f"{GAME_DATA.name} is of another circuit, run track.mjs again")
    order = np.argsort(gap, axis=1)[:, :2]  # between the two nearest samples
    near = np.take_along_axis(gap, order, 1)
    share = near[:, 1] / np.maximum(near.sum(axis=1), 1e-9)
    offset = -np.array(game["line_o"])
    return offset[order[:, 0]] * share + offset[order[:, 1]] * (1 - share)


def racing_line(path, s, shortcut=SHORTCUT):
    """Offset to the left at each section, for the path of least curvature inside the edges.

    Adding an offset d(s) to a centreline of curvature k gives a curvature near k + k*k*d + d''.
    Minimising its square swings the line out before a corner, in to the apex and out again. In a
    long corner the outside is as gentle as the apex, so a reward for the shorter way, k*d, decides.
    """
    n = len(s)
    ds = path.length / n
    k = path.at(s)[2]
    kernel = np.exp(-0.5 * (np.arange(-6, 7) * ds / 1.5) ** 2)
    k = np.convolve(np.pad(k, 6, "wrap"), kernel / kernel.sum(), "valid")
    eye = np.eye(n)
    bend = (np.roll(eye, 1, 1) + np.roll(eye, -1, 1) - 2 * eye) / ds**2 + np.diag(k * k)
    # A slight pull to the centre settles the line where the curvature says nothing.
    hess = bend.T @ bend + 1e-6 * eye
    limit = WIDTH / 2 - KART_MARGIN
    rho = 2e-3
    solve = np.linalg.inv(hess + rho * eye)
    pull = shortcut * k - bend.T @ k
    z = u = np.zeros(n)
    for _ in range(4000):  # ADMM: least squares with the edges as hard limits
        x = solve @ (rho * (z - u) + pull)
        z_new = np.clip(x + u, -limit, limit)
        u = u + x - z_new
        if np.abs(z_new - z).max() < 1e-6 and np.abs(x - z_new).max() < 1e-4:
            z = z_new
            break
        z = z_new
    return z, k


# --- meshes --------------------------------------------------------------------------------------

def make_object(name, verts, faces, uvs, smooth):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([tuple(map(float, v)) for v in verts], [], faces)
    layer = mesh.uv_layers.new(name="UVMap")
    layer.data.foreach_set("uv", np.asarray(uvs, dtype=np.float32).ravel())
    mesh.polygons.foreach_set("use_smooth", [smooth] * len(mesh.polygons))
    material = bpy.data.materials.new(name.removesuffix("-col"))
    mesh.materials.append(material)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def set_colours(mesh, domain, rgba):
    # Float colours are stored linear, so the shader reads back exactly what is painted.
    attr = mesh.color_attributes.new(name="Col", type="FLOAT_COLOR", domain=domain)
    attr.data.foreach_set("color", np.asarray(rgba, dtype=np.float32).ravel())
    mesh.color_attributes.active_color = attr
    mesh.color_attributes.render_color_index = mesh.color_attributes.find("Col")


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def build_floor(path):
    rows = round(path.length / SECTION)
    s = np.arange(rows) * path.length / rows
    lanes = round(WIDTH / LANE)
    across = np.linspace(-WIDTH / 2, WIDTH / 2, lanes + 1)
    pos, heading, _ = path.at(s)
    normal = np.stack([-np.sin(heading), np.cos(heading)], -1)
    xy = pos[:, None] + normal[:, None] * across[None, :, None]
    verts = np.concatenate([xy, np.zeros(xy.shape[:2] + (1,))], -1).reshape(-1, 3)

    faces, uvs, width = [], [], lanes + 1
    along = np.append(s, path.length)  # the last row meets the first: only its UV differs
    for i in range(rows):
        j = (i + 1) % rows
        for c in range(lanes):
            faces.append((i * width + c, j * width + c, j * width + c + 1, i * width + c + 1))
            u0, u1 = across[c] + WIDTH / 2, across[c + 1] + WIDTH / 2
            uvs += [(u0, along[i]), (u0, along[i + 1]), (u1, along[i + 1]), (u1, along[i])]

    # Anticlockwise from above: right edge is -WIDTH/2, so each face has to run right to left.
    obj = make_object("TrackFloor-col", verts, faces, uvs, True)
    line = driven_line(path, s) if GAME_DATA.exists() else racing_line(path, s)[0]
    groove = 1 - smoothstep(GROOVE_CORE, GROOVE_FADE, np.abs(across[None] - line[:, None]))
    groove *= smoothstep(0.0, 0.5, WIDTH / 2 - np.abs(across))[None]
    rgba = np.zeros((len(verts), 4))
    rgba[:, 0], rgba[:, 3] = groove.ravel(), 1.0
    set_colours(obj.data, "POINT", rgba)
    return obj, line, s


def corner_ranges(path):
    """(start, end, side) of each stretch that turns tighter than CURB_RADIUS."""
    s = np.arange(0.0, path.length, 0.05)
    k = path.at(s)[2]
    tight = np.where(np.abs(k) > 1 / CURB_RADIUS, np.sign(k), 0).astype(int)
    index = np.flatnonzero(tight)  # start in the middle of the longest straight, so no corner is cut
    gaps = np.diff(np.append(index, index[0] + len(tight)))
    first = int(index[gaps.argmax()] + gaps.max() // 2) % len(tight)
    tight = np.roll(tight, -first)
    out, begin = [], None
    for i in range(len(tight) + 1):
        now = tight[i] if i < len(tight) else 0
        if begin is not None and now != tight[begin]:
            span = [(begin + first) * 0.05, (i + first) * 0.05, int(tight[begin])]
            if out and out[-1][2] == span[2] and span[0] - out[-1][1] < 3.0:
                out[-1][1] = span[1]  # both halves of a hairpin
            else:
                out.append(span)
            begin = None
        if begin is None and now:
            begin = i
    return out


def build_curbs(path):
    # Across the curb from the track side: up a 20 degree face, flat, down a short bevel.
    profile = [(0.0, 0.0), (CURB_RAMP, CURB_HEIGHT), (CURB_WIDTH - 0.03, CURB_HEIGHT), (CURB_WIDTH, 0.0)]
    verts, faces, uvs, colours, ranges = [], [], [], [], corner_ranges(path)
    red, white = (0.60, 0.015, 0.012, 1.0), (0.80, 0.80, 0.78, 1.0)
    for start, end, side in ranges:
        # Stripes are measured on the curb itself, which is shorter than the centreline.
        fine = np.linspace(start - 1.0, end + 1.0, 800)
        pos, heading, _ = path.at(fine)
        normal = np.stack([-np.sin(heading), np.cos(heading)], -1) * side
        middle = pos + normal * (WIDTH / 2 - CURB_WIDTH / 2)
        run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(middle, axis=0), axis=1))])
        stripes = max(3, round(run[-1] / STRIPE))
        size = run[-1] / stripes
        cuts = sorted(set(np.arange(0, stripes * 2 + 1) * size / 2) | {CURB_RAMP, run[-1] - CURB_RAMP})
        at = np.interp(cuts, run, fine)
        pos, heading, _ = path.at(at)
        normal = np.stack([-np.sin(heading), np.cos(heading)], -1) * side
        base = len(verts)
        for i, cut in enumerate(cuts):
            ramp = min(1.0, cut / CURB_RAMP, (run[-1] - cut) / CURB_RAMP)
            for w, z in profile:
                p = pos[i] + normal[i] * (WIDTH / 2 - CURB_WIDTH + w)
                verts.append((p[0], p[1], z * max(0.0, ramp)))
        width = len(profile)
        for i in range(len(cuts) - 1):
            stripe = int((cuts[i] + cuts[i + 1]) / 2 / size)
            for c in range(width - 1):
                a, b = base + i * width + c, base + (i + 1) * width + c
                face = [(a, c, i), (b, c, i + 1), (b + 1, c + 1, i + 1), (a + 1, c + 1, i)]
                if side < 0:
                    face.reverse()
                faces.append(tuple(f[0] for f in face))
                uvs += [(profile[f[1]][0], cuts[f[2]]) for f in face]
                colours += [red if stripe % 2 == 0 else white] * 4
    obj = make_object("TrackCurbs-col", verts, faces, uvs, False)
    set_colours(obj.data, "CORNER", colours)
    return obj, ranges


def add_empty(name, x, y, z, heading, size):
    obj = bpy.data.objects.new(name, None)
    obj.empty_display_type, obj.empty_display_size = "ARROWS", size
    obj.location, obj.rotation_euler = (x, y, z), (0.0, 0.0, heading)
    bpy.context.scene.collection.objects.link(obj)


def place_barriers(path):
    """Local X runs along the border. An even number a side, so colours alternate all the way round."""
    number, steps = 0, []
    for side in (1, -1):
        border = path.offset(side * (WIDTH / 2 + BARRIER_OFFSET))
        count = 2 * round(border.length / BARRIER_STEP / 2)
        steps.append(border.length / count)
        pos, heading, _ = border.at(np.arange(count) * border.length / count)
        for (x, y), h in zip(pos, heading):
            number += 1
            add_empty(f"BarrierAnchor_{number:03d}", x, y, 0.0, h, 0.5)
    return number, steps


def place_lights(path):
    count = round(path.length / LIGHT_STEP)
    pos, heading, _ = path.at(np.arange(count) * path.length / count)
    for i, ((x, y), h) in enumerate(zip(pos, heading)):
        add_empty(f"LightAnchor_{i + 1:03d}", x, y, LIGHT_HEIGHT, h, 0.8)
    return count


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    path = sample(build_curve())
    nearest = check_clearance(path)
    floor, line, _ = build_floor(path)
    curbs, corners = build_curbs(path)
    barriers, steps = place_barriers(path)
    lights = place_lights(path)

    for obj in bpy.context.scene.objects:
        obj.select_set(obj.type != "CURVE")  # the centreline stays behind
    bpy.context.view_layer.objects.active = floor
    # Meshes only: baking an empty's transform would throw its position and direction away.
    with bpy.context.temp_override(selected_editable_objects=[floor, curbs], selected_objects=[floor, curbs]):
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    for obj in (floor, curbs):
        up = min(p.normal.z for p in obj.data.polygons)
        if up <= 0:
            raise ValueError(f"{obj.name} has a face pointing down ({up:.2f})")

    OUT.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(OUT), export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
        export_materials="PLACEHOLDER", export_vertex_color="ACTIVE", export_all_vertex_colors=False,
        export_active_vertex_color_when_no_material=True, export_animations=False,
    )
    print(f"lap {path.length:.1f} m, closest pass {nearest:.2f} m, tightest radius "
          f"{1 / np.abs(path.curvature).max():.2f} m, {len(floor.data.polygons)} floor quads")
    print(f"line from {line.min():+.2f} to {line.max():+.2f} m, {len(corners)} curbs, {barriers} barrier anchors "
          f"every {steps[0]:.3f} / {steps[1]:.3f} m, {lights} light anchors")
    print(f"{OUT} {OUT.stat().st_size} bytes")


try:
    main()
except Exception:
    import traceback
    traceback.print_exc()
    sys.exit(1)  # Blender itself would report success
