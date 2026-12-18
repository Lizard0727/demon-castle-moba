# Loads every hero rig config from heroes/<id>.py (each module defines CFG).
# Coordinates are sprite image pixels. See README.md for the fields.
import os, sys, glob, importlib.util
HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
HEROES = {}
for _p in sorted(glob.glob(os.path.join(HERE, "heroes", "*.py"))):
    _n = os.path.splitext(os.path.basename(_p))[0]
    if _n.startswith("_"):
        continue
    _spec = importlib.util.spec_from_file_location("hero_" + _n, _p)
    _m = importlib.util.module_from_spec(_spec)
    try:
        _spec.loader.exec_module(_m)
        HEROES[_m.CFG["id"]] = _m.CFG
    except Exception as _e:  # one broken file must not stop the other heroes
        print("heroes: skipped %s (%s)" % (_n, _e), file=sys.stderr)
