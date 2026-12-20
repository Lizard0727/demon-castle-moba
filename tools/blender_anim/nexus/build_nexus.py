# Build one NEXUS hero (real 3D model), animate idle/walk/attack/cast, render sheet frames + showcase stills,
# save the .blend.   usage: python build_nexus.py HERO OUTDIR [--quick] [--only idle,walk] [--stills-only] [--threads N]
# Then: pack.py OUTDIR/<id> ... (see make_nexus.sh)
import sys, os, json, importlib, time
import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import lib as L
import post

hid, outdir = sys.argv[1], sys.argv[2]
args = sys.argv[3:]
quick = "--quick" in args
stills_only = "--stills-only" in args
no_stills = "--no-stills" in args
only = None
threads = 2
if "--only" in args:
    only = args[args.index("--only") + 1].split(",")
if "--threads" in args:
    threads = int(args[args.index("--threads") + 1])
H = importlib.import_module(hid)
cfg = H.CFG
os.makedirs(outdir, exist_ok=True)
t0 = time.time()

sc = L.reset()
rig = L.Rig(hid, L.skeleton(cfg["height"], cfg["width"], cfg.get("extra_bones")), cfg.get("yaw_body", 20.0))
fx_objs = H.build(L, rig)
rig.bind()
L.lights(cfg["rim"], key=cfg.get("key", 3.2), rim=cfg.get("rim_k", 5.0))
L.render_settings(samples=8 if quick else cfg.get("samples", 16), threads=threads)
cam = L.game_camera(cfg["view"], cfg["height"])
from bpy_extras.object_utils import world_to_camera_view
bpy.context.view_layer.update()
feet = world_to_camera_view(sc, cam, Vector((0, 0, 0)))
top = world_to_camera_view(sc, cam, Vector((0, 0, cfg["height"])))
meta = {"hero": hid, "frame_px": [sc.render.resolution_x, sc.render.resolution_y],
        "feet_uv": [feet.x, feet.y], "top_uv": [top.x, top.y], "char_h": cfg["height"],
        "frame_world": [cfg["view"]["frame_w"], cfg["view"]["frame_h"]], "anims": {}}
print("built", hid, round(time.time() - t0, 1), "s", flush=True)

FX = {n: bpy.data.objects[n] for n in fx_objs}


def apply(pose, frame=None):
    rig.pose(pose)
    fx = pose.get("_fx", {})
    for n, ob in FX.items():
        p = fx.get(n)
        s = 0.0 if p is None else p.get("s", 1.0)
        ob.scale = (s, s, s) if not isinstance(s, tuple) else s
        ob.hide_render = s == 0 or (isinstance(s, tuple) and min(s) == 0)
        if p and "loc" in p:
            ob.location = p["loc"]
        if p and "rot" in p:
            ob.rotation_euler = [a * L.D2R for a in p["rot"]]
    em = pose.get("_em", {})
    for n in L.EMIT:
        L.set_emit(n, em.get(n, 1.0))
    if frame is not None:
        rig.key(frame)   # fx objects / emission are sheet-only accents: set per frame, not keyed
    bpy.context.view_layer.update()


rig.ob.animation_data_create()
fps = 24
timings = {}
if not stills_only:
    for an, spec in cfg["anims"].items():
        if only and an not in only:
            continue
        ta = time.time()
        n = spec["frames"]
        act = bpy.data.actions.new(f"{hid.upper()}_{an}")
        act.use_fake_user = True
        rig.ob.animation_data.action = act
        fdir = os.path.join(outdir, "frames", an)
        os.makedirs(fdir, exist_ok=True)
        for f in range(n):
            t = f / n if spec.get("loop") else f / max(n - 1, 1)
            apply(spec["fn"](t), f + 1)
            sc.frame_set(f + 1)
            p = os.path.join(fdir, f"{f:03d}.png")
            L.render_to(p)
            from PIL import Image
            post.glow(Image.open(p), cfg["energy"], k=cfg.get("glow", 1.0)).save(p)
        meta["anims"][an] = {k: v for k, v in spec.items() if k != "fn"}
        timings[an] = round(time.time() - ta, 1)
        print("rendered", an, n, timings[an], "s", flush=True)
    mp = os.path.join(outdir, "meta.json")
    if only and os.path.exists(mp):
        old = json.load(open(mp)); old["anims"].update(meta["anims"]); meta["anims"] = old["anims"]
    json.dump(meta, open(mp, "w"), indent=1)

# ---------------------------------------------------------------- stills (standing pose)
from PIL import Image
if not no_stills:
    ts = time.time()
    rig.ob.animation_data.action = None
    pose0 = cfg["anims"]["idle"]["fn"](0.0)
    if "showcase" in cfg:
        pose0 = cfg["showcase"](0.0)
    apply(pose0)
    for ob in FX.values():
        pass
    sdir = os.path.join(outdir, "stills"); os.makedirs(sdir, exist_ok=True)
    # sprite: same angle as the game camera, larger
    v = dict(cfg["view"]); v["res"] = 900
    L.game_camera(v, cfg["height"])
    sc.cycles.samples = 12 if quick else 32
    p = os.path.join(sdir, "sprite_raw.png"); L.render_to(p)
    im = post.glow(Image.open(p), cfg["energy"], k=cfg.get("glow", 0.9), radius=7)
    post.fit(im, 304, 396, pad=4).save(os.path.join(sdir, "sprite.png"))
    # concept: perspective full body
    Hh = cfg["height"]
    cc = cfg.get("concept_cam", {})
    cam2 = L.persp_camera("CAM_concept", cc.get("loc", (1.6, -6.2, 1.5)), cc.get("target", (0.15, 0, Hh * 0.5)),
                          lens=cc.get("lens", 50))
    sc.camera = cam2
    sc.render.resolution_x, sc.render.resolution_y = 960, 1280
    sc.cycles.samples = 16 if quick else 48
    p = os.path.join(sdir, "concept_raw.png"); L.render_to(p)
    im = post.glow(Image.open(p), cfg["energy"], k=cfg.get("glow", 0.9), radius=9)
    bpy.context.view_layer.update()
    fp = world_to_camera_view(sc, cam2, Vector((0, 0, 0)))
    bg = post.backdrop(960, 1280, cfg["energy"], centre=(0.5, 0.42), floor=(fp.x, 1 - fp.y + 0.005, 0.36, 0.045))
    bg = bg.convert("RGBA"); bg.alpha_composite(im)
    bg.convert("RGB").resize((480, 640), Image.LANCZOS).save(os.path.join(sdir, "concept.png"))
    # portrait: head and shoulders
    pc = cfg.get("portrait_cam", {})
    cam3 = L.persp_camera("CAM_portrait", pc.get("loc", (0.55, -2.6, Hh * 0.86)), pc.get("target", (0.0, 0, Hh * 0.82)),
                          lens=pc.get("lens", 60))
    sc.camera = cam3
    sc.render.resolution_x, sc.render.resolution_y = 512, 512
    p = os.path.join(sdir, "portrait_raw.png"); L.render_to(p)
    im = post.glow(Image.open(p), cfg["energy"], k=cfg.get("glow", 0.9), radius=6)
    bg = post.backdrop(512, 512, cfg["energy"], centre=(0.5, 0.4), k=0.75).convert("RGBA"); bg.alpha_composite(im)
    bg.convert("RGB").resize((256, 256), Image.LANCZOS).save(os.path.join(sdir, "portrait.png"))
    sc.camera = bpy.data.objects["CAM_game"] if "CAM_game" in bpy.data.objects else cam
    timings["stills"] = round(time.time() - ts, 1)
    print("stills", timings["stills"], "s", flush=True)

# ---------------------------------------------------------------- save blend
rig.ob.animation_data.action = bpy.data.actions.get(f"{hid.upper()}_idle")
sc.frame_start, sc.frame_end = 1, cfg["anims"]["idle"]["frames"]
sc.frame_set(1)
# restore the in-game camera settings in the saved file
L.game_camera(cfg["view"], cfg["height"])
sc.camera = [o for o in bpy.data.objects if o.name.startswith("CAM_game")][-1]
for n in list(bpy.data.objects):
    if n.name.startswith("CAM_game") and n != sc.camera:
        bpy.data.objects.remove(n)
if not only and not stills_only:   # a partial re-render must not overwrite the full .blend
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(outdir, f"{hid}_game.blend"))
json.dump(timings, open(os.path.join(outdir, "timings.json"), "w"))
print("done", hid, round(time.time() - t0, 1), "s", timings, flush=True)
