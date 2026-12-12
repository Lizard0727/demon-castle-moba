#!/usr/bin/env bash
# Run the headless Godot integration tests (tests/integration/*_test.gd). See tools/run_tests.py --help.
#   tools/run_tests.sh --fast            # skip long tests (what CI runs)
#   tools/run_tests.sh --only hud_test   # one test
#   tools/run_tests.sh --list
# Needs: python3, a Godot 4.7.x binary ($GODOT, `godot` on PATH, or /tmp/godot-bin/). Optional: xvfb-run.
set -euo pipefail
cd "$(dirname "$0")/.."
exec python3 tools/run_tests.py "$@"
