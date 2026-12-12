#!/usr/bin/env bash
# Screenshot regression: capture the 6 screens (needs xvfb) and compare them with tests/baselines/.
#   tools/shot_regression.sh            capture into build/shots, diff, exit 1 on a regression
# Report + diff images: build/shot-diff/ (see tools/shot_diff.py). Also run by tools/run_tests.sh as `shot_regression`.
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf build/shots build/shot-diff
tools/capture_baselines.sh build/shots
python3 tools/shot_diff.py build/shots --out build/shot-diff
