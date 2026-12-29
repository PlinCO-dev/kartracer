"""Finishes the sculpted driver: shoulders, back, neck brace, joint loops, skin weights and a texture atlas.

    blender --background --factory-startup --python tools/fix_driver_anatomy.py

Reads   tools/source/driver_sculpt.glb  (tools/driver.py), assets/kart.glb (the seat), assets/driver_fit.json
Writes  assets/models/driver_rigged.glb and tools/build/suit_bake.npz, which tools/make_suit_textures.py paints from

The pose itself (helmet 25 mm lower and 15 mm forward, tucked pelvis, rounded chest, 20 degree elbow flare,
50/50 forearm twist) lives in kart/driver_rig.gd. tools/rest_pose.gd hands it to the sculpt, so mesh and rig
always agree. Body space below is the rig's: x forward, y up, z to the driver's right, metres.
Written for Blender 5.3; uses nothing older than 4.2.
"""
import json, math, os, sys
import bmesh, bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SRC = os.path.join(HERE, "source", "driver_sculpt.glb")
OUT = os.path.join(ROOT, "assets", "models", "driver_rigged.glb")
BAKE = os.path.join(HERE, "build", "suit_bake.npz")

BRACE_THICK = 0.045        # foam neck brace
BRACE_WIDE = 0.052
SEAT_GAP = 0.004, 0.018    # suit to seat shell, at the pelvis and at the shell's rim: room to lean
ATLAS_MARGIN = 0.006

fit = json.load(open(os.path.join(ROOT, "assets", "driver_fit.json")))
V = lambda *a: np.array(a, np.float64)


def quat(q):
    x, y, z, w = q
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


AT = {b["name"]: V(*b["rest"][:3]) for b in fit["bones"]}
R = {b["name"]: quat(b["rest"][3:]) for b in fit["bones"]}
P = lambda n, *o: AT[n] + R[n] @ V(*o)
to_b = lambda a: np.stack([a[..., 0], -a[..., 2], a[..., 1]], -1)       # body space to Blender
to_g = lambda a: np.stack([a[..., 0], a[..., 2], -a[..., 1]], -1)


def sm(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def unit(a):
    return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-12)


def capsule(p, a, b, ra, rb):
    d = b - a
    t = np.clip(((p - a) @ d) / (d @ d), 0, 1)
    return np.linalg.norm(p - a - t[:, None] * d, axis=1) - (ra + (rb - ra) * t)


# ---------------------------------------------------------------- mesh helpers
def coords(me):
    a = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("co", a)
    return to_g(a.reshape(-1, 3))


def set_coords(me, p):
    me.vertices.foreach_set("co", to_b(p).ravel())
    me.update()


def normals(me):
    a = np.empty(len(me.vertices) * 3)
    me.vertex_normals.foreach_get("vector", a)
    return to_g(a.reshape(-1, 3))


def edges(me):
    a = np.empty(len(me.edges) * 2, np.int64)
    me.edges.foreach_get("vertices", a)
    a = a.reshape(-1, 2)
    return np.r_[a[:, 0], a[:, 1]], np.r_[a[:, 1], a[:, 0]]


class Surface:
    """Averages over neighbours, the building block for every relaxation here."""
    def __init__(self, me):
        self.n = len(me.vertices)
        self.a, self.b = edges(me)
        self.deg = np.maximum(np.bincount(self.a, minlength=self.n), 1)[:, None]

    def mean(self, x):
        return np.stack([np.bincount(self.a, x[self.b, k], self.n) for k in range(x.shape[1])], 1) / self.deg

    def diffuse(self, x, reach, rounds):
        """Heat flow: solves (1 + reach * L) y = x. reach may differ from vertex to vertex."""
        reach = np.broadcast_to(np.asarray(reach, float), (self.n,))[:, None]
        y = x.copy()
        for _ in range(rounds):
            y = (x + reach * self.mean(y)) / (1 + reach)
        return y


def tree(me, m=Matrix()):
    me.calc_loop_triangles()
    return BVHTree.FromPolygons([m @ v.co for v in me.vertices], [t.vertices[:] for t in me.loop_triangles])


def ray(t, p, d, far=1.0):
    hit = t.ray_cast(Vector(to_b(p)), Vector(to_b(d)), far)
    return None if hit[0] is None else hit[3]


def evaluated(ob):
    """Positions after the object's modifiers."""
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    e = ob.evaluated_get(dg)
    me = bpy.data.meshes.new_from_object(e, depsgraph=dg)
    return me


# ---------------------------------------------------------------- load
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC, bone_heuristic="BLENDER", merge_vertices=False)
for a in [o for o in bpy.data.objects if o.type == "ARMATURE"]:
    for b in a.pose.bones:
        b.custom_shape = None
for o in [o for o in bpy.data.objects if o.name.startswith("Icosphere")]:
    bpy.data.objects.remove(o)
driver = [o for o in bpy.data.objects if o.type == "ARMATURE" and "Hips" in o.data.bones][0]
suit = bpy.data.objects["Suit"]
keep = set(bpy.data.objects)

bpy.ops.import_scene.gltf(filepath=os.path.join(ROOT, "assets", "kart.glb"))
sv, st = [], []
for o in [o for o in bpy.data.objects if o not in keep]:
    if o.type == "MESH" and o.data.materials:
        for f in o.data.polygons:
            if o.data.materials[f.material_index].name.startswith("seat"):
                st.append(tuple(range(len(sv), len(sv) + len(f.vertices))))
                sv += [o.matrix_world @ o.data.vertices[i].co for i in f.vertices]
seat = BVHTree.FromPolygons(sv, st)
for o in [o for o in bpy.data.objects if o not in keep]:
    bpy.data.objects.remove(o)

# Forearm swell travels as shape keys. They are lifted off here and laid back on the finished mesh.
old_p = coords(suit.data)
old_keys = {}
for k in suit.data.shape_keys.key_blocks[1:]:
    a = np.empty(len(old_p) * 3)
    k.data.foreach_get("co", a)
    old_keys[k.name] = to_g(a.reshape(-1, 3)) - old_p
suit.shape_key_clear()

# ---------------------------------------------------------------- 1. supporting edge loops at the joints
gname = {g.index: g.name for g in suit.vertex_groups}


def weights(ob, names):
    w = np.zeros((len(ob.data.vertices), len(names)))
    col = {g.index: names.index(g.name) for g in ob.vertex_groups if g.name in names}
    for v in ob.data.vertices:
        for g in v.groups:
            if g.group in col:
                w[v.index, col[g.group]] = g.weight
    return w


NAMES = [b["name"] for b in fit["bones"]]
before = len(suit.data.polygons)
bm = bmesh.new()
bm.from_mesh(suit.data)
dl = bm.verts.layers.deform.verify()


def loops(joint, planes, groups, reach):
    ids = {i for i, n in gname.items() if n in groups}
    c = Vector(to_b(joint))
    for at, no in planes:
        faces = [f for f in bm.faces if all((v.co - c).length < reach and sum(w for g, w in v[dl].items() if g in ids) > .5 for v in f.verts)]
        geom = list({v for f in faces for v in f.verts}) + list({e for f in faces for e in f.edges}) + faces
        bmesh.ops.bisect_plane(bm, geom=geom, dist=.0024, plane_co=Vector(to_b(at)), plane_no=Vector(to_b(no)))


for s in "LR":
    sh, el, ha = AT["UpperArm" + s], AT["ForeArm" + s], AT["Hand" + s]
    hp, kn, ft = AT["Thigh" + s], AT["Shank" + s], AT["Foot" + s]
    ua, fa, th, sk = unit(el - sh), unit(ha - el), unit(kn - hp), unit(ft - kn)
    arm = {"UpperArm" + s, "ForeArm" + s, "ForearmTwist" + s, "Clavicle" + s}
    leg = {"Thigh" + s, "Shank" + s}
    loops(el, [(el - ua * d, ua) for d in (.044, .029, .015)] + [(el, unit(ua + fa))] + [(el + fa * d, fa) for d in (.015, .029, .044)], arm, .10)
    loops(sh, [(sh + ua * d, ua) for d in (.0, .024, .048, .072)], arm, .13)
    loops(hp, [(hp + th * d, th) for d in (.045, .068, .092, .118)], leg | {"Hips"}, .17)
    loops(kn, [(kn - th * d, th) for d in (.050, .030)] + [(kn, unit(th + sk))] + [(kn + sk * d, sk) for d in (.030, .050)], leg, .12)
bmesh.ops.triangulate(bm, faces=bm.faces[:])
bmesh.ops.dissolve_degenerate(bm, dist=.0006, edges=bm.edges[:])
bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])
bm.to_mesh(suit.data)
bm.free()
me = suit.data
print("joint loops: %d -> %d triangles" % (before, len(me.polygons)))

# ---------------------------------------------------------------- 2. shoulders, ribcage and back
surf = Surface(me)
p = coords(me)
n = normals(me)
W = weights(suit, NAMES)
arms = sum(W[:, NAMES.index(k + s)] for k in ("ForeArm", "ForearmTwist", "Hand") for s in "LR")
legs = sum(W[:, NAMES.index(k + s)] for k in ("Thigh", "Shank", "Foot") for s in "LR")
upper = np.clip(1 - arms - legs, 0, 1)
push = np.zeros(len(p))
for s, sd in (("L", -1), ("R", 1)):
    acro = AT["UpperArm" + s] + V(-.004, .030, -sd * .006)
    # Trapezius: one slope from the side of the neck to the point of the shoulder, no step at the seam.
    trap = capsule(p, P("Neck", -.018, .022, sd * .034), acro, .050, .036)
    # Deltoid: a cap that carries the slope round and down into the upper arm.
    ax = AT["ForeArm" + s] - AT["UpperArm" + s]
    delt = capsule(p, AT["UpperArm" + s] + V(.002, -.004, sd * .010), AT["UpperArm" + s] + ax * .30 + V(0, 0, sd * .006), .0635, .0560)
    push = np.maximum(push, np.maximum(np.clip(-trap, 0, .022), np.clip(-delt, 0, .012)))
q = (p - AT["Thorax"]) @ R["Thorax"]
mid = np.exp(-(q[:, 2] / .11) ** 2)
hump = np.exp(-((q[:, 1] - .215) / .085) ** 2) * mid
push += .007 * hump * sm(.0, .6, -(n @ R["Thorax"][:, 0]))             # rounded upper back
push -= .009 * np.exp(-((q[:, 1] - .150) / .080) ** 2) * mid * sm(.2, .8, n @ R["Thorax"][:, 0])  # chest hollows with it
p = p + n * surf.diffuse((push * upper)[:, None], 4, 20)

# The back settles into the seat shell: follow it a few millimetres off, wherever it is behind the driver.
recline = unit(P("Lumbar", 0, .2, 0) - AT["Lumbar"])
back = unit(V(-recline[1], recline[0], 0))
face = sm(.15, .60, n @ back) * upper
gap = np.zeros(len(p))
room = SEAT_GAP[0] + (SEAT_GAP[1] - SEAT_GAP[0]) * sm(.16, .48, p[:, 1])
for i in np.nonzero(face > 0)[0]:
    g = ray(seat, p[i] - back * .06, back, .20)
    if g is not None:
        gap[i] = np.clip(g - .06 - room[i], -.03, .065)
before_gap = gap[(face > .9) & (gap != 0)]
p = p + back * surf.diffuse((gap * face)[:, None], 10, 60)
set_coords(me, p)

# Relax the torso and shoulders, then draw the mesh onto its own subdivision surface.
g = suit.vertex_groups.new(name="_relax")
m_ = np.clip(upper * 1.2, 0, 1) * (1 - .5 * sm(.3, .9, face))
for i, w in enumerate(m_):
    if w > .01:
        g.add([i], float(w), "REPLACE")
arm_mod = [m for m in suit.modifiers if m.type == "ARMATURE"]
for m in arm_mod:
    m.show_viewport = False
lap = suit.modifiers.new("Laplacian", "LAPLACIANSMOOTH")
lap.iterations, lap.lambda_factor, lap.lambda_border = 6, .6, 0.0
lap.use_volume_preserve, lap.vertex_group = True, "_relax"
set_coords(me, coords(evaluated(suit)))
suit.modifiers.remove(lap)
suit.vertex_groups.remove(suit.vertex_groups["_relax"])
sub = suit.modifiers.new("Subdivision", "SUBSURF")
sub.levels, sub.subdivision_type = 1, "CATMULL_CLARK"
fine = evaluated(suit)
suit.modifiers.remove(sub)
limit = tree(fine)
fn = normals(fine)
fine_kd = KDTree(len(fine.vertices))
for v in fine.vertices:
    fine_kd.insert(v.co, v.index)
fine_kd.balance()
p = coords(me)
nn = np.empty_like(p)
for i in range(len(p)):
    c = Vector(to_b(p[i]))
    hit = limit.find_nearest(c)[0]
    p[i] = to_g(np.array(hit))
    near = fine_kd.find_n(hit, 7)
    nn[i] = sum(fn[j] / (d + .002) for _, j, d in near)
set_coords(me, p)
nn = unit(nn)
print("back to seat: %.0f mm before" % (np.median(before_gap + room[(face > .9) & (gap != 0)]) * 1000), end=", ")
left = [ray(seat, p[i] - back * .06, back, .2) for i in np.nonzero(face > .9)[0]]
left = np.array([x - .06 for x in left if x is not None])
print("%.0f mm after (closest %.1f)" % (np.median(left) * 1000, left.min() * 1000))

# ---------------------------------------------------------------- 3. skin weights: heat flow, then four a vertex
h = np.median(np.linalg.norm(p[surf.a] - p[surf.b], axis=1))
spread = lambda mm: (mm / 1000 / h) ** 2
reach = np.full(len(p), spread(24))
reach = np.maximum(reach, upper * spread(46))                                        # spine, ribs and shoulder girdle
for s in "LR":
    for joint, mm, size in (("UpperArm", 58, .16), ("ForeArm", 26, .07), ("Thigh", 42, .13), ("Shank", 28, .08)):
        reach = np.maximum(reach, spread(mm) * np.exp(-(np.linalg.norm(p - AT[joint + s], axis=1) / size) ** 2))
    for joint in ("Hand", "Foot"):
        reach *= 1 - .8 * np.exp(-(np.linalg.norm(p - AT[joint + s], axis=1) / .06) ** 2)
for s in "LR":                                                                         # keep fore and twist as one while it flows
    i, j = NAMES.index("ForeArm" + s), NAMES.index("ForearmTwist" + s)
    W[:, i] += W[:, j]
    W[:, j] = 0
for _ in range(3):                                                                    # three short flows round off the kink one long one leaves
    W = surf.diffuse(W, reach * .5, 70)
for s, sd in (("L", -1), ("R", 1)):
    W[p[:, 2] * sd < -.045] *= np.array([0 if q.endswith(s) and not q.startswith("Clav") else 1 for q in NAMES])
    i, j = NAMES.index("ForeArm" + s), NAMES.index("ForearmTwist" + s)
    d = AT["Hand" + s] - AT["ForeArm" + s]
    t = (p - AT["ForeArm" + s]) @ d / (d @ d)
    k = sm(.10, .90, t)                                                               # no roll at the elbow, all of the twist bone at the cuff
    W[:, j], W[:, i] = W[:, i] * k, W[:, i] * (1 - k)
# Heat follows the cloth, so some of the arm runs down the flank. An arm that lifts must not drag the ribs along.
for s in "LR":
    c, u = NAMES.index("Clavicle" + s), NAMES.index("UpperArm" + s)
    far = sm(.060, .165, capsule(p, AT["UpperArm" + s], AT["ForeArm" + s], 0, 0))
    low = 1 - sm(.44, .60, p[:, 1])
    give = W[:, u] * far + W[:, c] * low
    W[:, u] *= 1 - far
    W[:, c] *= 1 - low
    W[:, NAMES.index("Thorax")] += give
W = surf.diffuse(W, np.minimum(reach, 12), 40)
# What the seat holds stays with the pelvis; the back starts to bend at the rim of the shell, as it does in life.
held = np.maximum(1 - sm(.17, .27, p[:, 1]), .88 * (1 - sm(.36, .66, p[:, 1])) * sm(-.4, .5, (p - AT["Lumbar"]) @ back / .10))
held = surf.diffuse((held * np.clip(W[:, [NAMES.index(k) for k in ("Hips", "Lumbar", "Thorax")]].sum(1), 0, 1))[:, None], 6, 30)[:, 0]
for k in ("Lumbar", "Thorax"):
    W[:, NAMES.index("Hips")] += W[:, NAMES.index(k)] * held
    W[:, NAMES.index(k)] *= 1 - held
order = np.argsort(-W, 1)
W[np.arange(len(W))[:, None], order[:, 4:]] = 0
W[W < .004] = 0
W /= W.sum(1, keepdims=True)
for g in list(suit.vertex_groups):
    suit.vertex_groups.remove(g)


def bind(ob, W):
    for j, name in enumerate(NAMES):
        g = ob.vertex_groups.new(name=name)
        for i in np.nonzero(W[:, j])[0]:
            g.add([int(i)], float(W[i, j]), "REPLACE")


bind(suit, W)
step = np.abs(W[surf.a] - W[surf.b]).sum(1) / np.maximum(np.linalg.norm(p[surf.a] - p[surf.b], axis=1), .004)
print("weights: sum error %.1e, at most %d bones, steepest change %.0f %% a centimetre" % (abs(W.sum(1) - 1).max(), (W > 0).sum(1).max(), np.percentile(step, 99.9) / 2))

# ---------------------------------------------------------------- 4. atlas
fields = np.zeros((len(p), 4))                    # distances to the old panel edges, centimetres
lv = np.empty(len(me.loops), np.int64)
me.loops.foreach_get("vertex_index", lv)
for k, layer in enumerate(me.uv_layers[:2]):
    a = np.empty(len(me.loops) * 2)
    layer.uv.foreach_get("vector", a)
    a = a.reshape(-1, 2)
    fields[lv, 2 * k], fields[lv, 2 * k + 1] = a[:, 0], 1 - a[:, 1]
while me.uv_layers:
    me.uv_layers.remove(me.uv_layers[0])
tri = np.empty(len(me.polygons) * 3, np.int64)
me.polygons.foreach_get("vertices", tri)
tri = tri.reshape(-1, 3)
fc = p[tri].mean(1)
FW = W[tri].mean(1)
part = np.zeros(len(tri), int)
val = lambda ks: sum(FW[:, NAMES.index(k)] for k in ks)
best = np.full(len(tri), .5)
for a, s in enumerate("LR"):
    sd = 1 if s == "R" else -1
    for b, (ks, j0, j1) in enumerate(((("UpperArm", "ForeArm", "ForearmTwist", "Hand"), "UpperArm", "ForeArm"), (("Thigh", "Shank", "Foot"), "Thigh", "Shank"))):
        w = val([k + s for k in ks])
        ax0 = unit(AT[j1 + s] - AT[j0 + s])
        end = AT[("Hand" if b == 0 else "Foot") + s]
        ax1 = unit(end - AT[j1 + s])
        t = sm(-.05, .05, (fc - AT[j1 + s]) @ unit(ax0 + ax1))[:, None]
        near = AT[j0 + s] + ((fc - AT[j0 + s]) @ ax0)[:, None] * ax0
        far = AT[j1 + s] + ((fc - AT[j1 + s]) @ ax1)[:, None] * ax1
        r = fc - (near * (1 - t) + far * t)
        side = r @ (unit(V(0, .55, sd)) if b == 0 else V(0, 0, sd)) > 0
        part = np.where(w > .5, 2 + a * 4 + b * 2 + side, part)
torso = part == 0
part[torso] = np.where((unit(np.cross(p[tri[:, 1]] - p[tri[:, 0]], p[tri[:, 2]] - p[tri[:, 0]])) @ -back)[torso] > 0, 0, 1)
# Tidy: each face joins the majority round it, then stray scraps join their neighbours.
ed = {}
for f, t in enumerate(tri):
    for i in range(3):
        ed.setdefault((min(t[i], t[i - 1]), max(t[i], t[i - 1])), []).append(f)
pairs = np.array([v for v in ed.values() if len(v) == 2])
for _ in range(25):
    c = np.zeros((len(tri), part.max() + 1))
    np.add.at(c, (pairs[:, 0], part[pairs[:, 1]]), 1)
    np.add.at(c, (pairs[:, 1], part[pairs[:, 0]]), 1)
    c[np.arange(len(tri)), part] += 1.1
    part = c.argmax(1)
for _ in range(6):
    lab = np.arange(len(tri))
    same = pairs[part[pairs[:, 0]] == part[pairs[:, 1]]]
    while True:
        lo = np.minimum(lab[same[:, 0]], lab[same[:, 1]])
        new = lab.copy()
        np.minimum.at(new, same[:, 0], lo)
        np.minimum.at(new, same[:, 1], lo)
        new = new[new]
        if (new == lab).all():
            break
        lab = new
    size = np.bincount(lab, minlength=len(tri))[lab]
    small = size < 400
    if not small.any():
        break
    for a, b in np.r_[pairs, pairs[:, ::-1]]:
        if small[a] and not small[b]:
            part[a] = part[b]
bm = bmesh.new()
bm.from_mesh(me)
bm.faces.ensure_lookup_table()
for e in bm.edges:
    e.seam = bool(len(e.link_faces) == 2 and part[e.link_faces[0].index] != part[e.link_faces[1].index])
bm.to_mesh(me)
bm.free()
me.uv_layers.new(name="UVMap")
bpy.ops.object.select_all(action="DESELECT")
suit.select_set(True)
bpy.context.view_layer.objects.active = suit
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.unwrap(method="ANGLE_BASED", margin=ATLAS_MARGIN)
bpy.ops.uv.select_all(action="SELECT")
bpy.ops.uv.average_islands_scale()
bpy.ops.uv.pack_islands(rotate=True, margin=ATLAS_MARGIN, margin_method="FRACTION", shape_method="CONCAVE")
bpy.ops.object.mode_set(mode="OBJECT")
me = suit.data
uv = np.empty(len(me.loops) * 2)
me.uv_layers[0].uv.foreach_get("vector", uv)
uv = uv.reshape(-1, 3, 2)
me.normals_split_custom_set_from_vertices([tuple(x) for x in to_b(nn)])
e1, e2 = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
area = e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0]
real = np.linalg.norm(np.cross(p[tri[:, 1]] - p[tri[:, 0]], p[tri[:, 2]] - p[tri[:, 0]]), axis=1)
print("atlas: %d panels, %.0f %% used, %.2f mm a texel at 2048, %d flipped" % (len(np.unique(part)), abs(area).sum() * 50, math.sqrt(real.sum() / abs(area).sum()) * 1000 / 2048, (area < 0).sum()))
os.makedirs(os.path.dirname(BAKE), exist_ok=True)
np.savez(BAKE, p=p, n=nn, tri=tri, uv=uv, fields=fields, w=W, names=np.array(NAMES), part=part)

# ---------------------------------------------------------------- 5. shape keys back on
kd = KDTree(len(old_p))
for i, c in enumerate(to_b(old_p)):
    kd.insert(c, i)
kd.balance()
near = [kd.find_n(c, 4) for c in to_b(p)]
suit.shape_key_add(name="Basis")
for name, d in old_keys.items():
    a = np.array([sum(d[i] / (r + 1e-4) for _, i, r in q) / sum(1 / (r + 1e-4) for _, i, r in q) for q in near])
    suit.shape_key_add(name=name).data.foreach_set("co", to_b(p + a).ravel())
suit.active_shape_key_index = 0
for m in suit.modifiers:
    m.show_viewport = True

# ---------------------------------------------------------------- 6. foam neck brace: a horseshoe on the shoulders, open at the throat
C = Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))
helmet = tree(bpy.data.objects["Helmet"].data, driver.matrix_world @ driver.data.bones["Head"].matrix_local @ C)
body = tree(me)
centre = P("Neck", .0, .05, 0) + V(.018, 0, 0)
OPEN = math.radians(33)                   # half the opening
NT, NS = 97, 28
theta = np.linspace(OPEN, 2 * math.pi - OPEN, NT)
rad = .098 + .012 * np.abs(np.sin(theta)) - .006 * sm(.2, 1, np.cos(theta))     # wider across the shoulders
out = np.stack([np.cos(theta), 0 * theta, np.sin(theta)], 1)
UP = V(0, 1, 0)


def height(r):
    y = np.full(NT, np.nan)
    for i in range(NT):
        q = centre + out[i] * r[i]
        g = ray(body, V(q[0], AT["Neck"][1] + .16, q[2]), -UP, .5)
        if g is not None:
            y[i] = AT["Neck"][1] + .16 - g
    return y


def blur(y, s):
    k = np.exp(-(np.arange(-3 * s, 3 * s + 1) / s) ** 2)
    k /= k.sum()
    return np.convolve(np.pad(y, 3 * s, mode="edge"), k, "valid")


inner, outer = height(rad - BRACE_WIDE * .45), height(rad + BRACE_WIDE * .45)
floor_ = np.nanmin(outer[np.abs(np.cos(theta)) < .3]) - .012
inner, outer = [np.maximum(np.nan_to_num(y, nan=floor_), floor_) for y in (inner, outer)]
inner = np.minimum(inner, outer + .034)
inner, outer = blur(inner, 5), blur(outer, 5)
base = (inner + outer) / 2
slope = (outer - inner) / (BRACE_WIDE * .9)
along_r = unit(out + UP * slope[:, None])
lift = unit(UP - out * slope[:, None])
f = np.linspace(0, 2 * math.pi, NS, endpoint=False)
sx, sy = np.cos(f), np.sin(f)
ex = 2 / 3.4                                  # a square with well rounded, bevelled corners
px, py = np.sign(sx) * np.abs(sx) ** ex, np.sign(sy) * np.abs(sy) ** ex
taper = np.sin(np.clip(np.minimum(np.arange(NT), NT - 1 - np.arange(NT)) / 5, 0, 1) * math.pi / 2) ** .5
taper = np.maximum(taper, .30)
ring = np.empty((NT, NS, 3))
for i in range(NT):
    c = centre * V(1, 0, 1) + out[i] * rad[i] + UP * base[i] + lift[i] * (BRACE_THICK / 2 - .004)
    ring[i] = c + np.outer(px * BRACE_WIDE / 2 * (.8 + .2 * taper[i]), along_r[i]) * (.45 + .55 * taper[i]) + np.outer(py * BRACE_THICK / 2 * taper[i], lift[i])
    ring[i] -= np.outer(np.full(NS, 0), UP)
tuck = np.zeros((NT, NS))                     # give way under the helmet's rim
for i in range(NT):
    for j in range(NS):
        g = ray(helmet, ring[i, j] - UP * .09, UP, .30)
        if g is not None and py[j] > -.5:
            tuck[i, j] = np.clip(.09 - g + .003, 0, .030) * (py[j] + 1) / 2
for j in range(NS):
    tuck[:, j] = np.maximum(tuck[:, j], blur(tuck[:, j], 2))
ring -= tuck[..., None] * UP
bv = ring.reshape(-1, 3)
faces = [(i * NS + j, i * NS + (j + 1) % NS, (i + 1) * NS + (j + 1) % NS, (i + 1) * NS + j) for i in range(NT - 1) for j in range(NS)]
caps = [len(bv), len(bv) + 1]
bv = np.r_[bv, ring[:1].mean(1) - unit(ring[1:2].mean(1) - ring[:1].mean(1)) * .004, ring[-1:].mean(1) - unit(ring[-2:-1].mean(1) - ring[-1:].mean(1)) * .004]
faces += [(caps[0], (j + 1) % NS, j) for j in range(NS)] + [(caps[1], (NT - 1) * NS + j, (NT - 1) * NS + (j + 1) % NS) for j in range(NS)]
bme = bpy.data.meshes.new("NeckBrace")
bme.from_pydata([tuple(x) for x in to_b(bv)], [], faces)
bmm = bmesh.new()
bmm.from_mesh(bme)
bmesh.ops.recalc_face_normals(bmm, faces=bmm.faces[:])
bmm.to_mesh(bme)
bmm.free()
bme.polygons.foreach_set("use_smooth", [True] * len(bme.polygons))
brace = bpy.data.objects.new("NeckBrace", bme)
suit.users_collection[0].objects.link(brace)
brace.data.materials.append(bpy.data.materials.new("brace"))
# First set: centimetres along and round the roll. Second: centimetres from the outer seam and from the nearer end.
run = np.r_[0, np.cumsum(np.linalg.norm(np.diff(ring.mean(1), axis=0), axis=1))] * 100
roll = f * (BRACE_WIDE + BRACE_THICK) / math.pi * 100
u1 = np.zeros((len(bv), 2))
u2 = np.zeros((len(bv), 2))
u1[:NT * NS] = np.stack([np.repeat(run, NS), np.tile(roll, NT)], 1)
u2[:NT * NS] = np.stack([np.tile(py * np.sign(px) * 2.0 + (px < .3) * 9, NT), np.repeat(np.minimum(run, run[-1] - run), NS)], 1)
bl = np.empty(len(bme.loops), np.int64)
bme.loops.foreach_get("vertex_index", bl)
for name, u in (("UVMap", u1), ("UVMap.001", u2)):
    x = u[bl].copy()
    if name == "UVMap":                         # the roll closes on itself
        ls = np.array([q.loop_start for q in bme.polygons] + [len(bl)])
        for a, b in zip(ls[:-1], ls[1:]):
            if np.ptp(x[a:b, 1]) > roll[-1] / 2:
                x[a:b, 1] = np.where(x[a:b, 1] < roll[-1] / 2, x[a:b, 1] + roll[1] * NS, x[a:b, 1])
    x[:, 1] = 1 - x[:, 1]
    bme.uv_layers.new(name=name).uv.foreach_set("vector", x.ravel())
kd = KDTree(len(p))
for i, c in enumerate(to_b(p)):
    kd.insert(c, i)
kd.balance()
BW = np.array([np.mean([W[i] for _, i, _ in kd.find_n(c, 60)], 0) for c in to_b(bv)])
bs = Surface(bme)
BW = bs.diffuse(BW, 60, 120)
BW[np.arange(len(BW))[:, None], np.argsort(-BW, 1)[:, 4:]] = 0
BW /= BW.sum(1, keepdims=True)
bind(brace, BW)
brace.parent = driver
brace.modifiers.new("Armature", "ARMATURE").object = driver
clear = [ray(helmet, c - UP * .09, UP, .3) for c in bv]
print("neck brace: %d triangles, %.0f mm thick, up to %.0f mm pressed in under the helmet" % (sum(len(q) - 2 for q in faces), BRACE_THICK * 1000, tuck.max() * 1000))

# ---------------------------------------------------------------- 7. export
os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_normals=True, export_tangents=True, export_texcoords=True,
                          export_skins=True, export_def_bones=False, export_all_influences=False, export_morph=True, export_morph_normal=False,
                          export_animations=False, export_materials="EXPORT", export_apply=False)
print("wrote %s, %.1f MB" % (os.path.relpath(OUT, ROOT), os.path.getsize(OUT) / 1e6))
