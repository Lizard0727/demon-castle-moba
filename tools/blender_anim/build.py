# Build a 2.5D painted rig in Blender (bpy module), animate, render frames, save .blend.
# usage: python build.py HERO OUTDIR [anims comma list] [--quick]
import sys, os, math, json
import numpy as np
import bpy
from mathutils import Vector, Quaternion, Matrix
import cv2
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from heroes import HEROES
import anims as A

hid, outdir = sys.argv[1], sys.argv[2]
only = sys.argv[3].split(",") if len(sys.argv) > 3 and not sys.argv[3].startswith("--") else None
quick = "--quick" in sys.argv
norender = "--norender" in sys.argv  # keyframe actions and save the .blend only
cfg = HEROES[hid]
LAY = os.path.join(outdir, "layers")
HPX = cfg["height_px"]
CHAR_H = 2.1
S = CHAR_H / HPX
CX = cfg["bones"]["hips"][0][0]


def w2(x, y):
    return ((x - CX) * S, (HPX - y) * S)


bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

# ---------------------------------------------------------------- material
def make_mat(name, img_path):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(img_path)
    tex.interpolation = "Linear"
    tex.extension = "CLIP"
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    dot = nt.nodes.new("ShaderNodeVectorMath"); dot.operation = "DOT_PRODUCT"
    dot.inputs[1].default_value = Vector((-0.55, -0.55, 0.62)).normalized()
    nt.links.new(geo.outputs["Normal"], dot.inputs[0])
    clamp = nt.nodes.new("ShaderNodeMath"); clamp.operation = "MAXIMUM"; clamp.inputs[1].default_value = 0.0
    nt.links.new(dot.outputs["Value"], clamp.inputs[0])
    mad = nt.nodes.new("ShaderNodeMath"); mad.operation = "MULTIPLY_ADD"
    mad.inputs[1].default_value = 0.38; mad.inputs[2].default_value = 0.9
    nt.links.new(clamp.outputs[0], mad.inputs[0])
    # backfaces (inner side) darker
    bf = nt.nodes.new("ShaderNodeMath"); bf.operation = "MULTIPLY_ADD"
    bf.inputs[1].default_value = -0.45; bf.inputs[2].default_value = 1.0
    nt.links.new(geo.outputs["Backfacing"], bf.inputs[0])
    sh = nt.nodes.new("ShaderNodeMath"); sh.operation = "MULTIPLY"
    nt.links.new(mad.outputs[0], sh.inputs[0]); nt.links.new(bf.outputs[0], sh.inputs[1])
    mul = nt.nodes.new("ShaderNodeMixRGB"); mul.blend_type = "MULTIPLY"; mul.inputs[0].default_value = 1.0
    nt.links.new(tex.outputs["Color"], mul.inputs[1])
    comb = nt.nodes.new("ShaderNodeCombineColor")
    for i in range(3):
        nt.links.new(sh.outputs[0], comb.inputs[i])
    nt.links.new(comb.outputs[0], mul.inputs[2])
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(mul.outputs[0], em.inputs["Color"])
    tr = nt.nodes.new("ShaderNodeBsdfTransparent")
    mix = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(tex.outputs["Alpha"], mix.inputs[0])
    nt.links.new(tr.outputs[0], mix.inputs[1]); nt.links.new(em.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs["Surface"])
    return m


# ---------------------------------------------------------------- inflated layer mesh
STEP = 2


def seg_dist(px, py, a, b):
    a = np.array(a, float); b = np.array(b, float)
    ab = b - a
    t = ((px - a[0]) * ab[0] + (py - a[1]) * ab[1]) / max(ab @ ab, 1e-6)
    t = np.clip(t, 0, 1)
    qx = a[0] + t * ab[0]; qy = a[1] + t * ab[1]
    return np.hypot(px - qx, py - qy)


def build_layer(L):
    path = os.path.join(LAY, L["name"] + ".png")
    img = np.array(Image.open(path).convert("RGBA"))
    H, W = img.shape[:2]
    al = img[..., 3] > 10
    if not al.any():
        return None
    m8 = al.astype(np.uint8)
    dist = cv2.distanceTransform(m8, cv2.DIST_L2, 5)
    m_d = cv2.dilate(m8, np.ones((5, 5), np.uint8)) > 0
    gx = np.arange(0, W + 1, STEP); gy = np.arange(0, H + 1, STEP)
    nx, ny = len(gx), len(gy)
    # a vertex exists if any neighbouring pixel is in the (dilated) mask
    vmask = np.zeros((ny, nx), bool)
    for j, y in enumerate(gy):
        y0, y1 = max(y - STEP, 0), min(y + STEP, H)
        row = m_d[y0:y1]
        for i, x in enumerate(gx):
            x0, x1 = max(x - STEP, 0), min(x + STEP, W)
            vmask[j, i] = row[:, x0:x1].any()
    idx = -np.ones((ny, nx), int)
    verts, uvs, pix = [], [], []
    dsat = float(L.get("dsat", 22.0))
    thick = L["thick"]
    for j, y in enumerate(gy):
        for i, x in enumerate(gx):
            if not vmask[j, i]:
                continue
            d = dist[min(y, H - 1), min(x, W - 1)]
            dep = thick * math.sqrt(min(d / dsat, 1.0))
            X, Z = w2(x, y)
            idx[j, i] = len(verts)
            verts.append((X, -L["z"] - dep, Z))
            uvs.append((x / W, 1.0 - y / H)); pix.append((x, y, dep))
    nf = len(verts)
    # back side
    for k in range(nf):
        X, Y, Z = verts[k]
        dep = pix[k][2]
        verts.append((X, -L["z"] + dep * 0.55, Z))
        uvs.append(uvs[k]); pix.append(pix[k])
    faces = []
    for j in range(ny - 1):
        for i in range(nx - 1):
            a, b, c, d = idx[j, i], idx[j, i + 1], idx[j + 1, i + 1], idx[j + 1, i]
            if min(a, b, c, d) < 0:
                continue
            faces.append((a, d, c, b))           # front: normal toward -Y
            faces.append((a + nf, b + nf, c + nf, d + nf))
    me = bpy.data.meshes.new(L["name"])
    me.from_pydata(verts, [], faces)
    uvl = me.uv_layers.new(name="UV")
    for poly in me.polygons:
        for li in poly.loop_indices:
            uvl.data[li].uv = uvs[me.loops[li].vertex_index]
    for poly in me.polygons:
        poly.use_smooth = True
    me.materials.append(make_mat("m_" + L["name"], path))
    ob = bpy.data.objects.new(hid + "_" + L["name"], me)
    scene.collection.objects.link(ob)
    # weights
    P = np.array(pix)
    px, py = P[:, 0], P[:, 1]
    bones = L["bones"]
    pw = float(L.get("wpow", 6.0))
    sc = L.get("wscale", {})
    ws = []
    for bn in bones:
        hd, tl, _ = cfg["bones"][bn]
        dd = seg_dist(px, py, hd, tl)
        ws.append(sc.get(bn, 1.0) * (1.0 / (dd + 6.0)) ** pw)
    ws = np.array(ws)
    ws /= ws.sum(0, keepdims=True)
    for bi, bn in enumerate(bones):
        vg = ob.vertex_groups.new(name=bn)
        for k in range(len(verts)):
            if ws[bi, k] > 0.01:
                vg.add([k], float(ws[bi, k]), "REPLACE")
    return ob


# ---------------------------------------------------------------- armature
arm_data = bpy.data.armatures.new(hid + "_rig")
rig = bpy.data.objects.new(hid + "_rig", arm_data)
scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
for bn, (hd, tl, par) in cfg["bones"].items():
    eb = arm_data.edit_bones.new(bn)
    hx, hz = w2(*hd); tx, tz = w2(*tl)
    eb.head = (hx, 0, hz); eb.tail = (tx, 0, tz)
    eb.align_roll(Vector((0, -1, 0)))
for bn, (hd, tl, par) in cfg["bones"].items():
    if par:
        eb = arm_data.edit_bones[bn]
        eb.parent = arm_data.edit_bones[par]
        eb.use_connect = False
bpy.ops.object.mode_set(mode="OBJECT")

objs = []
for L in cfg["layers"]:
    ob = build_layer(L)
    if ob is None:
        continue
    ob.parent = rig
    mod = ob.modifiers.new("rig", "ARMATURE"); mod.object = rig
    objs.append(ob)

for pb in rig.pose.bones:
    pb.rotation_mode = "QUATERNION"

# ---------------------------------------------------------------- pose helpers (world-axis rotations)
WX = Vector((1, 0, 0)); WY = Vector((0, 1, 0)); WZ = Vector((0, 0, 1))


def set_pose(pose):
    """pose: {bone: {"fwd": deg toward camera (about world X), "roll": deg in screen plane CCW (about -Y),
                     "twist": deg about world Z, "loc": (x, y, z) world offset}}"""
    for pb in rig.pose.bones:
        pb.rotation_quaternion = Quaternion()
        pb.location = Vector()
    bpy.context.view_layer.update()
    for pb in rig.pose.bones:   # parents are listed before children in cfg order
        p = pose.get(pb.name)
        if not p:
            continue
        rest = pb.bone.matrix_local.to_3x3()
        inv = rest.inverted()
        q = Quaternion()
        # bone direction sign: for a bone pointing down, tip toward camera = rotation about -X
        d = (pb.bone.tail_local - pb.bone.head_local).normalized()
        if "fwd" in p and p["fwd"]:
            ax = WX if d.z > 0 else -WX
            q = Quaternion(inv @ ax, math.radians(p["fwd"])) @ q
        if "roll" in p and p["roll"]:
            q = Quaternion(inv @ (-WY), math.radians(p["roll"])) @ q
        if "twist" in p and p["twist"]:
            q = Quaternion(inv @ WZ, math.radians(p["twist"])) @ q
        pb.rotation_quaternion = q
        if "loc" in p:
            pb.location = inv @ Vector(p["loc"])


# local rotations compose with parents automatically (child rotations are relative)

# ---------------------------------------------------------------- camera / render
style = cfg["style"]
view = cfg.get("view") or A.VIEW[style]
cam_d = bpy.data.cameras.new("cam"); cam_d.type = "ORTHO"
FW = view["frame_w"]; FH = view["frame_h"]
cam_d.ortho_scale = max(FW, FH)
cam = bpy.data.objects.new("cam", cam_d); scene.collection.objects.link(cam)
scene.camera = cam
yaw = math.radians(view["yaw"]); pitch = math.radians(view["pitch"])
target = Vector((view["cx"], 0, view["cz"]))
dirv = Vector((-math.sin(yaw) * math.cos(pitch), -math.cos(yaw) * math.cos(pitch), math.sin(pitch)))
cam.location = target + dirv * 20
cam.rotation_mode = "QUATERNION"
cam.rotation_quaternion = (-dirv).to_track_quat("-Z", "Y")
RES = view["res"]
scene.render.resolution_x = int(RES * FW / max(FW, FH))
scene.render.resolution_y = int(RES * FH / max(FW, FH))
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 6 if quick else 20
scene.cycles.use_denoising = False
scene.cycles.max_bounces = 0
scene.cycles.transparent_max_bounces = 24
scene.render.film_transparent = True
scene.render.filter_size = 1.2
scene.view_settings.view_transform = "Standard"
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
scene.world = bpy.data.worlds.new("w")
scene.render.threads_mode = "FIXED"; scene.render.threads = 4

from bpy_extras.object_utils import world_to_camera_view
bpy.context.view_layer.update()
feet = world_to_camera_view(scene, cam, Vector((0, 0, 0)))
head_top = world_to_camera_view(scene, cam, Vector((0, 0, CHAR_H)))

meta = {"hero": hid, "frame_px": [scene.render.resolution_x, scene.render.resolution_y],
        "feet_uv": [feet.x, feet.y], "top_uv": [head_top.x, head_top.y],
        "char_h": CHAR_H, "frame_world": [FW, FH], "anims": {}}

# ---------------------------------------------------------------- animate + render
fps = 24
scene.render.fps = fps
rig.animation_data_create()
ANIM_SET = cfg.get("anims") or A.ANIMS[style]
for an, spec in ANIM_SET.items():
    if only and an not in only:
        continue
    n = spec["frames"]
    act = bpy.data.actions.new(f"{hid}_{an}")
    rig.animation_data.action = act
    fdir = os.path.join(outdir, "frames", an)
    os.makedirs(fdir, exist_ok=True)
    for f in range(n):
        t = f / n if spec.get("loop") else f / max(n - 1, 1)
        pose = spec["fn"](t, cfg)
        set_pose(pose)
        for pb in rig.pose.bones:
            pb.keyframe_insert("rotation_quaternion", frame=f + 1)
            pb.keyframe_insert("location", frame=f + 1)
        scene.frame_set(f + 1)
        if not norender:
            scene.render.filepath = os.path.join(fdir, f"{f:03d}.png")
            bpy.ops.render.render(write_still=True)
    act.use_fake_user = True
    meta["anims"][an] = {k: v for k, v in spec.items() if k != "fn"}
    print("rendered", an, n, flush=True)

set_pose({})
rig.animation_data.action = bpy.data.actions.get(f"{hid}_idle")  # opens on the idle loop
scene.frame_start, scene.frame_end = 1, ANIM_SET["idle"]["frames"]
mp = os.path.join(outdir, "meta.json")
if only and os.path.exists(mp):
    old = json.load(open(mp))
    old["anims"].update(meta["anims"]); meta["anims"] = old["anims"]
with open(os.path.join(outdir, "meta.json"), "w") as fh:
    json.dump(meta, fh, indent=1)
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(outdir, f"{hid}.blend"))
print("done", hid)
