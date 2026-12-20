# NEXUS heroes (aegis / rift / echo): real low-poly 3D models built from primitives in bpy.
# Shared helpers: materials, meshes, rig (objects parented rigidly to bones), posing, camera, render.
import math
import bpy
import bmesh
from mathutils import Vector, Matrix, Quaternion, Euler

D2R = math.pi / 180.0
WX = Vector((1, 0, 0)); WY = Vector((0, 1, 0)); WZ = Vector((0, 0, 1))


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    for name in ["COL_CHARACTERS", "COL_WEAPONS", "COL_VFX", "COL_LIGHTING", "COL_CAMERAS"]:
        c = bpy.data.collections.new(name)
        sc.collection.children.link(c)
    return sc


def col(name):
    return bpy.data.collections[name]


# ---------------------------------------------------------------- materials
MATS = {}
EMIT = {}   # name -> (node socket, base strength)
ALPHA = {}  # holo name -> (mix factor socket, base alpha)


def _new(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    MATS[name] = m
    return m, nt, out


def metal(name, rgb, metallic=0.55, rough=0.38, spec=0.5):
    m, nt, out = _new(name)
    b = nt.nodes.new("ShaderNodeBsdfPrincipled")
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Metallic"].default_value = metallic
    b.inputs["Roughness"].default_value = rough
    try:
        b.inputs["Specular IOR Level"].default_value = spec
    except Exception:
        pass
    nt.links.new(b.outputs[0], out.inputs["Surface"])
    m.diffuse_color = (*rgb, 1)
    return m


def emit(name, rgb, strength=3.0):
    m, nt, out = _new(name)
    e = nt.nodes.new("ShaderNodeEmission")
    e.inputs["Color"].default_value = (*rgb, 1)
    e.inputs["Strength"].default_value = strength
    nt.links.new(e.outputs[0], out.inputs["Surface"])
    EMIT[name] = (e.inputs["Strength"], strength)
    return m


def holo(name, rgb, alpha=0.45, strength=2.0):
    """translucent emissive (visor, rings, holo panels). alpha animatable via EMIT strength only."""
    m, nt, out = _new(name)
    e = nt.nodes.new("ShaderNodeEmission")
    e.inputs["Color"].default_value = (*rgb, 1)
    e.inputs["Strength"].default_value = strength
    tr = nt.nodes.new("ShaderNodeBsdfTransparent")
    mix = nt.nodes.new("ShaderNodeMixShader")
    mix.inputs[0].default_value = alpha
    nt.links.new(tr.outputs[0], mix.inputs[1]); nt.links.new(e.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs["Surface"])
    EMIT[name] = (e.inputs["Strength"], strength)
    ALPHA[name] = (mix.inputs[0], alpha)
    m.blend_method = "BLEND" if hasattr(m, "blend_method") else None
    return m


def set_emit(name, k, frame=None):
    sock, base = EMIT[name]
    sock.default_value = base * k
    if name in ALPHA:   # holo parts fade out instead of turning black
        asock, abase = ALPHA[name]
        asock.default_value = abase * min(max(k, 0.0), 1.0)
    if frame is not None:
        sock.keyframe_insert("default_value", frame=frame)


# ---------------------------------------------------------------- meshes
def _mesh_from_bm(bm, name):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    return me


def box(sx, sy, sz, top=(1.0, 1.0), shift=(0.0, 0.0), name="box"):
    """box centred on origin; the top face (z+) is scaled by top and moved by shift (x, y)."""
    bm = bmesh.new()
    hx, hy, hz = sx / 2, sy / 2, sz / 2
    vs = []
    for z, (kx, ky), (dx, dy) in ((-hz, (1, 1), (0, 0)), (hz, top, shift)):
        for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            vs.append(bm.verts.new((x * hx * kx + dx, y * hy * ky + dy, z)))
    f = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
    for q in f:
        bm.faces.new([vs[i] for i in q])
    return _mesh_from_bm(bm, name)


def prism(n, r, h, r2=None, name="prism", rot=0.0):
    """n-sided prism / frustum along Z, centred."""
    r2 = r if r2 is None else r2
    bm = bmesh.new()
    bot, top = [], []
    for i in range(n):
        a = rot + i * math.tau / n
        bot.append(bm.verts.new((r * math.cos(a), r * math.sin(a), -h / 2)))
        top.append(bm.verts.new((r2 * math.cos(a), r2 * math.sin(a), h / 2)))
    bm.faces.new(list(reversed(bot))); bm.faces.new(top)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([bot[i], bot[j], top[j], top[i]])
    return _mesh_from_bm(bm, name)


def ico(r, sub=1, name="ico"):
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=r)
    return _mesh_from_bm(bm, name)


def uvs(r, seg=12, ring=8, name="sph"):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=ring, radius=r)
    return _mesh_from_bm(bm, name)


def plate(pts, thick, name="plate", bevel_in=0.0):
    """polygon pts [(x, z)] in the XZ plane, extruded along Y (centred). bevel_in shrinks the front face."""
    bm = bmesh.new()
    cx = sum(p[0] for p in pts) / len(pts); cz = sum(p[1] for p in pts) / len(pts)
    front, back = [], []
    for x, z in pts:
        fx = x + (cx - x) * bevel_in; fz = z + (cz - z) * bevel_in
        front.append(bm.verts.new((fx, -thick / 2, fz)))
        back.append(bm.verts.new((x, thick / 2, z)))
    bm.faces.new(front); bm.faces.new(list(reversed(back)))
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([front[j], front[i], back[i], back[j]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _mesh_from_bm(bm, name)


def frame_ring(outer, inner, thick, name="ring"):
    """flat ring between two closed polylines [(x, z)] of the same length, extruded along Y."""
    bm = bmesh.new()
    n = len(outer)
    of = [bm.verts.new((x, -thick / 2, z)) for x, z in outer]
    ob = [bm.verts.new((x, thick / 2, z)) for x, z in outer]
    inf = [bm.verts.new((x, -thick / 2, z)) for x, z in inner]
    inb = [bm.verts.new((x, thick / 2, z)) for x, z in inner]
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([of[i], of[j], inf[j], inf[i]])
        bm.faces.new([ob[j], ob[i], inb[i], inb[j]])
        bm.faces.new([of[j], of[i], ob[i], ob[j]])
        bm.faces.new([inf[i], inf[j], inb[j], inb[i]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return _mesh_from_bm(bm, name)


def torus(R, r, seg=24, rs=6, name="torus"):
    bm = bmesh.new()
    rows = []
    for i in range(seg):
        a = i * math.tau / seg
        row = []
        for k in range(rs):
            b = k * math.tau / rs
            rr = R + r * math.cos(b)
            row.append(bm.verts.new((rr * math.cos(a), rr * math.sin(a), r * math.sin(b))))
        rows.append(row)
    for i in range(seg):
        for k in range(rs):
            a, b = rows[i][k], rows[(i + 1) % seg][k]
            c, d = rows[(i + 1) % seg][(k + 1) % rs], rows[i][(k + 1) % rs]
            bm.faces.new([a, b, c, d])
    return _mesh_from_bm(bm, name)


def arc_band(r0, r1, a0, a1, seg=16, thick=0.01, name="arc"):
    """flat crescent band in the XZ plane between radii r0 (inner) and r1 (outer), angles in degrees.
    The band tapers to a point at both ends (slash trail)."""
    outer, inner = [], []
    for i in range(seg + 1):
        u = i / seg
        a = (a0 + (a1 - a0) * u) * D2R
        w = math.sin(u * math.pi) ** 0.7
        ro = r0 + (r1 - r0) * w
        outer.append((ro * math.cos(a), ro * math.sin(a)))
        inner.append((r0 * math.cos(a), r0 * math.sin(a)))
    pts = outer + list(reversed(inner[1:-1]))
    return plate(pts, thick, name)


def hexgrid_disc(R, cell, thick=0.01, name="hexgrid"):
    """hexagon outlines inside radius R in the XY plane (ground decal / dome panels)."""
    bm = bmesh.new()
    w = cell * math.sqrt(3)
    rows = int(R / (cell * 1.5)) + 2
    for j in range(-rows, rows + 1):
        for i in range(-rows, rows + 1):
            cx = i * w + (j % 2) * w / 2; cy = j * cell * 1.5
            if math.hypot(cx, cy) > R - cell * 0.6:
                continue
            o = [bm.verts.new((cx + cell * 0.93 * math.cos(k * math.pi / 3 + math.pi / 6),
                               cy + cell * 0.93 * math.sin(k * math.pi / 3 + math.pi / 6), 0)) for k in range(6)]
            n = [bm.verts.new((cx + cell * 0.78 * math.cos(k * math.pi / 3 + math.pi / 6),
                               cy + cell * 0.78 * math.sin(k * math.pi / 3 + math.pi / 6), 0)) for k in range(6)]
            for k in range(6):
                m = (k + 1) % 6
                bm.faces.new([o[k], o[m], n[m], n[k]])
    return _mesh_from_bm(bm, name)


# ---------------------------------------------------------------- objects
PARTS = []   # (object, bone)


def obj(name, mesh, mat, loc=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1), bone=None, bevel=0.0,
        collection="COL_CHARACTERS", smooth=False):
    mesh.name = name
    if mat is not None:
        mesh.materials.append(mat)
    for p in mesh.polygons:
        p.use_smooth = smooth
    ob = bpy.data.objects.new(name, mesh)
    col(collection).objects.link(ob)
    ob.location = loc
    ob.rotation_euler = Euler([a * D2R for a in rot], "XYZ")
    ob.scale = scale
    if bevel > 0:
        m = ob.modifiers.new("bevel", "BEVEL")
        m.width = bevel; m.segments = 1; m.limit_method = "ANGLE"
    PARTS.append((ob, bone))
    return ob


def mirror_x(v):
    return (-v[0], v[1], v[2])


# ---------------------------------------------------------------- rig
def skeleton(h=2.2, w=1.0, extra=None):
    """humanoid bone layout (z up, character faces -Y, _l on +X). Returns {name: (head, tail, parent)}."""
    s = h / 2.2
    W = w * s

    def P(x, y, z):
        return (x * W, y * s, z * s)
    B = {
        "root": (P(0, 0, 0), P(0, 0.25, 0), None),
        "hips": (P(0, 0, 1.0), P(0, 0, 1.16), "root"),
        "spine": (P(0, 0, 1.16), P(0, 0, 1.38), "hips"),
        "chest": (P(0, 0, 1.38), P(0, 0, 1.70), "spine"),
        "head": (P(0, 0, 1.74), P(0, 0, 2.08), "chest"),
    }
    for sd, k in (("l", 1), ("r", -1)):
        B["upperarm_" + sd] = (P(0.33 * k, 0, 1.64), P(0.40 * k, 0, 1.30), "chest")
        B["forearm_" + sd] = (P(0.40 * k, 0, 1.30), P(0.43 * k, -0.02, 0.98), "upperarm_" + sd)
        B["hand_" + sd] = (P(0.43 * k, -0.02, 0.98), P(0.44 * k, -0.03, 0.86), "forearm_" + sd)
        B["thigh_" + sd] = (P(0.14 * k, 0, 1.0), P(0.16 * k, -0.01, 0.56), "hips")
        B["shin_" + sd] = (P(0.16 * k, -0.01, 0.56), P(0.17 * k, 0.02, 0.11), "thigh_" + sd)
        B["foot_" + sd] = (P(0.17 * k, 0.02, 0.11), P(0.17 * k, -0.18, 0.04), "shin_" + sd)
    if extra:
        B.update(extra)
    return B


class Rig:
    def __init__(self, hid, bones, yaw_body=20.0):
        sc = bpy.context.scene
        self.bones = bones
        ad = bpy.data.armatures.new(hid + "_rig")
        self.ob = bpy.data.objects.new(hid.upper() + "_rig", ad)
        col("COL_CHARACTERS").objects.link(self.ob)
        bpy.context.view_layer.objects.active = self.ob
        bpy.ops.object.mode_set(mode="EDIT")
        for bn, (hd, tl, par) in bones.items():
            eb = ad.edit_bones.new(bn)
            eb.head = hd; eb.tail = tl
            eb.align_roll(Vector((0, -1, 0)) if abs(Vector(tl).z - Vector(hd).z) > 1e-4 else Vector((0, 0, 1)))
        for bn, (hd, tl, par) in bones.items():
            if par:
                ad.edit_bones[bn].parent = ad.edit_bones[par]
                ad.edit_bones[bn].use_connect = False
        bpy.ops.object.mode_set(mode="OBJECT")
        for pb in self.ob.pose.bones:
            pb.rotation_mode = "QUATERNION"
        self.yaw_body = yaw_body

    def bind(self):
        """parent every part rigidly to its bone, keeping its world transform."""
        rig = self.ob
        bpy.context.view_layer.update()
        for ob, bn in PARTS:
            if bn is None:
                bn = "root"
            mw = ob.matrix_world.copy()
            pb = rig.pose.bones[bn]
            ob.parent = rig
            ob.parent_type = "BONE"
            ob.parent_bone = bn
            tailm = rig.matrix_world @ pb.matrix @ Matrix.Translation((0, pb.bone.length, 0))
            ob.matrix_parent_inverse = tailm.inverted()
            ob.matrix_basis = mw
        rig.rotation_euler = (0, 0, self.yaw_body * D2R)
        bpy.context.view_layer.update()

    def pose(self, pose):
        """pose {bone: {"rx","ry","rz": deg about char axes (X right, Y back, Z up), "loc": (x,y,z), "s": k}}"""
        for pb in self.ob.pose.bones:
            p = pose.get(pb.name) or {}
            inv = pb.bone.matrix_local.to_3x3().inverted()
            q = Quaternion()
            if p.get("rx"):
                q = Quaternion(inv @ WX, p["rx"] * D2R) @ q
            if p.get("ry"):
                q = Quaternion(inv @ WY, p["ry"] * D2R) @ q
            if p.get("rz"):
                q = Quaternion(inv @ WZ, p["rz"] * D2R) @ q
            pb.rotation_quaternion = q
            pb.location = inv @ Vector(p.get("loc", (0, 0, 0)))
            s = p.get("s", 1.0)
            pb.scale = (s, s, s) if not isinstance(s, tuple) else s

    def key(self, frame):
        for pb in self.ob.pose.bones:
            pb.keyframe_insert("rotation_quaternion", frame=frame)
            pb.keyframe_insert("location", frame=frame)
            pb.keyframe_insert("scale", frame=frame)


# ---------------------------------------------------------------- pose maths
PI2 = math.tau
S = math.sin
C = math.cos


def ease(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


def seg(t, keys):
    if t <= keys[0][0]:
        return keys[0][1]
    for (t0, v0), (t1, v1) in zip(keys, keys[1:]):
        if t <= t1:
            u = ease((t - t0) / max(t1 - t0, 1e-6))
            if isinstance(v0, tuple):
                return tuple(a + (b - a) * u for a, b in zip(v0, v1))
            return v0 + (v1 - v0) * u
    return keys[-1][1]


def merge(*ps):
    out = {}
    for p in ps:
        for b, d in p.items():
            if b.startswith("_"):
                out.setdefault(b, {}).update(d)
                continue
            o = out.setdefault(b, {})
            for k, v in d.items():
                if k == "loc":
                    a = o.get("loc", (0, 0, 0))
                    o["loc"] = tuple(x + y for x, y in zip(a, v))
                elif k == "s":
                    o["s"] = o.get("s", 1.0) * v
                else:
                    o[k] = o.get(k, 0.0) + v
    return out


def idle_body(t, k=1.0):
    p = t * PI2
    return {
        "hips": {"loc": (0, 0, -0.014 * k * (0.5 - 0.5 * C(p)))},
        "spine": {"rx": 1.0 * k * S(p)},
        "chest": {"rx": 1.4 * k * S(p + 0.4), "ry": 0.7 * k * S(p)},
        "head": {"rx": -1.4 * k * S(p + 0.9), "ry": 1.0 * k * S(p + 1.5)},
        "thigh_l": {"rx": 1.2 * k * (0.5 - 0.5 * C(p))}, "thigh_r": {"rx": 1.2 * k * (0.5 - 0.5 * C(p))},
        "shin_l": {"rx": -2.4 * k * (0.5 - 0.5 * C(p))}, "shin_r": {"rx": -2.4 * k * (0.5 - 0.5 * C(p))},
        "foot_l": {"rx": 1.2 * k * (0.5 - 0.5 * C(p))}, "foot_r": {"rx": 1.2 * k * (0.5 - 0.5 * C(p))},
        "upperarm_l": {"ry": -1.5 * k * S(p + 0.5)}, "upperarm_r": {"ry": 1.5 * k * S(p + 0.5)},
    }


def walk_legs(p, amp=26.0, knee=44.0, bob=0.04, arms=16.0):
    """walk in place: legs swing forward/back (toward -Y is forward = negative rx for down bones)."""
    return {
        "hips": {"loc": (0, 0, -bob * (0.5 + 0.5 * C(2 * p))), "ry": 2.0 * S(p), "rz": 4 * S(p)},
        "thigh_l": {"rx": -amp * S(p)}, "thigh_r": {"rx": amp * S(p)},
        "shin_l": {"rx": knee * max(0.0, S(p + 1.3)) + 4},
        "shin_r": {"rx": knee * max(0.0, S(p + 1.3 + math.pi)) + 4},
        "foot_l": {"rx": -10 * S(p + 0.5)}, "foot_r": {"rx": 10 * S(p + 0.5)},
        "spine": {"rx": 4},
        "chest": {"rz": -6 * S(p), "ry": -1.0 * S(p)},
        "head": {"rz": 4 * S(p), "rx": -3},
        "upperarm_l": {"rx": arms * S(p)}, "upperarm_r": {"rx": -arms * S(p)},
        "forearm_l": {"rx": -12 - 6 * S(p)}, "forearm_r": {"rx": -12 + 6 * S(p)},
    }


def crouch(k):
    return {
        "hips": {"loc": (0, 0, -0.13 * k)},
        "thigh_l": {"rx": -32 * k, "ry": -5 * k}, "thigh_r": {"rx": -32 * k, "ry": 5 * k},
        "shin_l": {"rx": 58 * k}, "shin_r": {"rx": 58 * k},
        "foot_l": {"rx": -26 * k}, "foot_r": {"rx": -26 * k},
    }


# ---------------------------------------------------------------- scene, lights, camera
def lights(rim_rgb, key=3.2, rim=5.0, world=(0.05, 0.055, 0.07), world_k=1.0):
    sc = bpy.context.scene
    w = bpy.data.worlds.new("w")
    w.use_nodes = True
    bg = w.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (*world, 1)
    bg.inputs["Strength"].default_value = world_k
    sc.world = w

    def sun(name, energy, rot, rgb=(1, 1, 1), angle=6.0):
        ld = bpy.data.lights.new(name, "SUN"); ld.energy = energy; ld.color = rgb
        ld.angle = angle * D2R
        o = bpy.data.objects.new(name, ld); col("COL_LIGHTING").objects.link(o)
        o.rotation_euler = Euler([a * D2R for a in rot], "XYZ")
        return o
    sun("key", key, (50, 0, -35), (1.0, 0.97, 0.92))
    sun("fill", key * 0.35, (70, 0, 60), (0.75, 0.82, 1.0))
    sun("rim", rim, (-60, 0, 20), rim_rgb)        # from behind and above
    sun("rim2", rim * 0.6, (-75, 0, 160), rim_rgb)


def game_camera(view, char_h):
    sc = bpy.context.scene
    cd = bpy.data.cameras.new("cam"); cd.type = "ORTHO"
    FW, FH = view["frame_w"], view["frame_h"]
    cd.ortho_scale = max(FW, FH)
    cam = bpy.data.objects.new("CAM_game", cd); col("COL_CAMERAS").objects.link(cam)
    sc.camera = cam
    yaw = view["yaw"] * D2R; pitch = view["pitch"] * D2R
    target = Vector((view["cx"], 0, view["cz"]))
    dirv = Vector((-math.sin(yaw) * math.cos(pitch), -math.cos(yaw) * math.cos(pitch), math.sin(pitch)))
    cam.location = target + dirv * 20
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = (-dirv).to_track_quat("-Z", "Y")
    R = view["res"]
    sc.render.resolution_x = int(R * FW / max(FW, FH))
    sc.render.resolution_y = int(R * FH / max(FW, FH))
    return cam


def persp_camera(name, loc, target, lens=50, ortho=None):
    cd = bpy.data.cameras.new(name)
    if ortho:
        cd.type = "ORTHO"; cd.ortho_scale = ortho
    else:
        cd.lens = lens
    cam = bpy.data.objects.new(name, cd); col("COL_CAMERAS").objects.link(cam)
    cam.location = loc
    cam.rotation_mode = "QUATERNION"
    cam.rotation_quaternion = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y")
    return cam


def render_settings(samples=16, threads=2):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    try:
        sc.cycles.denoiser = "OPENIMAGEDENOISE"
    except Exception:
        pass
    sc.cycles.max_bounces = 3
    sc.cycles.diffuse_bounces = 1
    sc.cycles.glossy_bounces = 1
    sc.cycles.transmission_bounces = 1
    sc.cycles.transparent_max_bounces = 16
    sc.render.film_transparent = True
    sc.render.filter_size = 1.2
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sc.render.threads_mode = "FIXED"; sc.render.threads = threads
    sc.render.fps = 24


def render_to(path):
    sc = bpy.context.scene
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)


def along(name, mesh, mat, a, b, bone=None, bevel=0.0, collection="COL_CHARACTERS", u=0.5, smooth=False):
    """place a mesh built along local Z (centred) on the segment a->b (its centre at a + (b-a)*u)."""
    a = Vector(a); b = Vector(b)
    d = b - a
    q = d.normalized().to_track_quat("Z", "Y")
    ob = obj(name, mesh, mat, loc=tuple(a + d * u), bone=bone, bevel=bevel, collection=collection, smooth=smooth)
    ob.rotation_mode = "QUATERNION"
    ob.rotation_quaternion = q
    return ob


def lerp(a, b, u):
    return tuple(x + (y - x) * u for x, y in zip(a, b))


def add(a, b):
    return tuple(x + y for x, y in zip(a, b))


def scale_bone_parts(bone, pivot, k):
    """enlarge every part already bound for `bone` about pivot (bigger heads read better at 85 px)."""
    pv = Vector(pivot)
    for ob, bn in PARTS:
        if bn != bone:
            continue
        ob.location = pv + (Vector(ob.location) - pv) * k
        ob.scale = tuple(v * k for v in ob.scale)
