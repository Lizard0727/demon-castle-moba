# Shared pieces for the full roster (loaded by tools/fx-kit/recipes.py, which runs every file in this folder in order).
# Extra keys used below (src/gameplay/fx_kit.gd):
#   <key>.proj  flight look carried by the projectile (layers with local=True stay on it, the rest trail behind)
#   <key>.hit   impact / explosion of a projectile      <key>.end   where a projectile fizzles at max range
#   <key>.land  dash landing / grapple slam             <key>.trigger  a trap springing
#   <key>.再施放  unnamed recast                          "overlay": True  drawn on top of a hero's own special style


def beam(**k):
    d = dict(type="beam", width=0.8, life=0.35, colors=["$c", "$w"], scroll=8.0, y=0.9, erode=0.6)
    d.update(k)
    return d


def bolt(**k):
    d = dict(type="bolt", width=0.35, life=0.3, jag=0.5, segs=10, flicker=2, colors=["$l", "$w"], y=1.0)
    d.update(k)
    return d


def head(tex, size=0.7, colors=("$l", "$c"), blend="add", **k):
    """A sprite riding on a projectile (emits continuously, stays attached)."""
    d = dict(type="burst", tex=tex, blend=blend, local=True, amount=3, life=0.18, size=[size, size * 1.15], speed=[0, 0],
             colors=list(colors), scale="const", erode=0.2, fade=[0.1, 0.3], spin=[-200, 200], y=0.0)
    d.update(k)
    return d


def trail(tex, n=24, life=0.45, size=(0.3, 0.55), colors=("$l", "$c"), blend="add", **k):
    """Particles left behind a projectile."""
    d = dict(type="burst", tex=tex, blend=blend, amount=n, life=life, size=list(size), speed=[0.2, 0.8], spread=180,
             colors=list(colors), scale="shrink", erode=0.6, fade=[0.05, 0.5], y=0.0)
    d.update(k)
    return d


def motes(tex="glint", at="center", n=10, colors=("#ffffff", "$c"), size=(0.2, 0.4), life=0.6, **k):
    d = dict(type="burst", tex=tex, at=at, amount=n, colors=list(colors), size=list(size), life=life, emit="sphere",
             emit_rk=0.7, speed=[0.2, 0.8], dir=[0, 1, 0], spread=40, y=0.8, scale="pop", erode=0.0, fade=[0.0, 0.6])
    d.update(k)
    return d


# Shared per-target hit of every skill that has a recipe but no own ".hit": short streaks and a star, no glow dots.
S["_hit"] = [
    sparks(at="center", n=7, speed=(4, 8), dir=(0, 0.5, 1), spread=70, colors=("#ffffff", "$c"), size=(0.1, 0.18), life=0.25,
           y=1.0),
    puff("glint", at="center", n=1, colors=["#ffffff", "$l"], size=[0.7, 0.7], life=0.16, speed=[0, 0], y=1.0, scale="pop",
         erode=0.0, rot=True, spin=[0, 0]),
]

# The four heroes done first also get a flight look for their projectiles.
S["lila.Q.proj"] = [
    head("wisp", size=0.8, colors=["#e0c0ff", "#7a3ab0"], intensity=1.1),
    trail("wisp", n=30, life=0.55, size=(0.5, 0.9), colors=["#b070ff", "#2a0a40"], erode=0.8, intensity=0.8),
    trail("shard", n=10, life=0.4, size=(0.15, 0.3), colors=["#e8c8ff", "#9a50e0"], erode=0.3, hq=True),
]
S["lucan.Q.proj"] = [
    head("glint", size=0.55, colors=["#fff8e0", "#ffb040"], spin=[0, 0]),
    trail("spark", n=26, life=0.2, size=(0.1, 0.18), colors=["#fff0c0", "#ff9020"], align="velocity", erode=0.0, speed=[0, 0.2]),
    trail("smoke", n=10, life=0.6, size=(0.3, 0.6), colors=["#7a7060aa", "#2a2420aa"], blend="mix", scale="grow", erode=0.75,
          hq=True),
]
S["lucan.Q.hit"] = [
    puff("flame", at="center", n=8, colors=["#fff0c0", "#ff9020", "#80200000"], size=[0.8, 1.4], life=0.3, emit="sphere",
         emit_rk=0.3, speed=[2, 5], y=1.0, scale="pop", erode=0.55),
    sparks(at="center", n=16, speed=(5, 10), dir=(0, 0.6, 0), spread=90, colors=("#fff4d0", "#ffa030"), y=1.0),
    smoke(at="center", n=8, colors=["#6a6050", "#2a2420cc"], size=[0.9, 1.5], speed=[1, 3], life=0.9, y=0.9),
    puff("cards", at="center", n=4, blend="mix", colors=["#fff4e0", "#e0c090"], size=[0.35, 0.5], life=0.8, speed=[2, 4],
         dir=[0, 1, 0], spread=70, gravity=[0, -6, 0], spin=[-360, 360], scale="const", erode=0.5, y=1.0),
]

# Basic-attack impact on a hero (SkillVfx "spark", tinted by damage type): short streaks and a small star.
S["_impact"] = [
    sparks(at="center", n=7, speed=(3.5, 6.5), dir=(0, 0.6, 0), spread=110, colors=("#ffffff", "$c"), size=(0.08, 0.15), life=0.22,
           y=1.1),
    puff("glint", at="center", n=1, colors=["#ffffff", "$c"], size=[0.5, 0.5], life=0.12, speed=[0, 0], y=1.1, scale="pop",
         erode=0.0, spin=[0, 0], intensity=0.8),
]
S["_impact_big"] = [
    sparks(at="center", n=13, speed=(5, 9), dir=(0, 0.6, 0), spread=120, colors=("#ffffff", "$c"), size=(0.1, 0.18), life=0.28,
           y=1.1),
    puff("glint", at="center", n=1, colors=["#ffffff", "$c"], size=[0.8, 0.8], life=0.15, speed=[0, 0], y=1.1, scale="pop",
         erode=0.0, spin=[0, 0], intensity=0.9),
    puff("shard", at="center", n=3, colors=["#ffffff", "$c"], size=[0.15, 0.25], life=0.35, speed=[3, 5], dir=[0, 0.5, 0], spread=90,
         gravity=[0, -10, 0], y=1.1, scale="shrink", erode=0.3, hq=True),
]

# A summon appearing / leaving (arena.spawn_summon / remove_summon): a puff of smoke and dust in the hero's colour.
S["_summon"] = [
    smoke(at="center", n=8, colors=["$d", "#14121a99"], size=[0.7, 1.2], speed=[1, 2.5], dir=[0, 0.3, 0], spread=90, damping=[3, 4],
          life=0.7, y=0.5),
    sparks(at="center", n=6, speed=(2, 4), dir=(0, 1, 0), spread=60, colors=("$l", "$c"), size=(0.08, 0.14), life=0.3, y=0.4),
]
S["_unsummon"] = [
    smoke(at="center", n=6, colors=["$d", "#14121a88"], size=[0.6, 1.0], speed=[0.5, 1.5], dir=[0, 1, 0], spread=60, life=0.6, y=0.6),
]
