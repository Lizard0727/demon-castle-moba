#!/usr/bin/env bash
# Capture the 6 regression screens (menu_main hud_classic hud_canyon hud_touch shop_panel ranked_draft) into a directory
# using Xvfb + the opengl3 driver, one godot process per screen (see tools/capture_baselines.gd for how it is made
# deterministic).
#   tools/capture_baselines.sh [out_dir]            default out_dir: build/shots
#   tools/capture_baselines.sh --update             write straight into tests/baselines/ (review the diff, then commit)
#   SCENES="hud_classic shop_panel" tools/capture_baselines.sh   only some screens
# Needs: xvfb-run, a Godot 4.7.x binary ($GODOT / `godot` on PATH / /tmp/godot-bin). Rendering is software (llvmpipe) on CI
# and on most dev boxes; baselines made on another GPU / driver / OS will differ by small anti-aliasing amounts,
# which is what the tolerance in tools/shot_diff.py is for.
set -euo pipefail
cd "$(dirname "$0")/.."
out="build/shots"
if [ "${1:-}" = "--update" ]; then out="tests/baselines"; elif [ -n "${1:-}" ]; then out="$1"; fi
GODOT="${GODOT:-$(command -v godot || command -v godot4 || ls /tmp/godot-bin/Godot_v4*_linux.x86_64 2>/dev/null | tail -1 || true)}"
[ -x "$GODOT" ] || { echo "godot not found: set GODOT=/path/to/godot" >&2; exit 2; }
command -v xvfb-run >/dev/null || { echo "xvfb-run not found (apt install xvfb)" >&2; exit 2; }
SCENES="${SCENES:-menu_main hud_classic hud_canyon hud_touch shop_panel ranked_draft}"
mkdir -p "$out"
# isolated user:// so a developer's real profile / settings never change the pictures
data="$(mktemp -d)"
trap 'rm -rf "$data"' EXIT
rc=0
for s in $SCENES; do
  # a fresh user dir per screen: scenes must not depend on each other
  rm -rf "$data"/*
  XDG_DATA_HOME="$data" XDG_CONFIG_HOME="$data/cfg" timeout 180 \
    xvfb-run -a -s "-screen 0 1280x720x24" \
    "$GODOT" --rendering-driver opengl3 --fixed-fps 60 --resolution 1280x720 --path . \
    --script res://tools/capture_baselines.gd -- --scene="$s" --out="$out" 2>&1 | grep -E "capture_baselines|SCRIPT ERROR|Parse Error" || rc=1
  [ -f "$out/$s.png" ] || { echo "FAILED to capture $s" >&2; rc=1; }
done
exit $rc
