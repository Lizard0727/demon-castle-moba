# Dev workflow: tests, lint, screenshot regression, CI

Everything runs from the repo root and needs a Godot 4.7.x binary (`$GODOT`, `godot` on PATH, or `/tmp/godot-bin/` in the
sandbox) and `python3`. Lint needs `pip install -r tools/requirements-dev.txt` (gdtoolkit 4.x, numpy, pillow).

## 1. Integration tests

```bash
tools/run_tests.sh --fast          # skips the long tests, ~40 s, what CI runs
tools/run_tests.sh --only hud_test --only meta_test    # or --only hud_test,meta_test
tools/run_tests.sh --quick         # long tests too, with shortened simulations
tools/run_tests.sh                 # everything (~10 min)
tools/run_tests.sh --list          # tests, timeouts, flags
```

The runner (`tools/run_tests.py`) discovers `tests/integration/*_test.gd`, runs each as
`godot --headless --path . --script res://tests/integration/<name>.gd [-- args]` under a per-test timeout (the whole process
tree is killed), and judges it by: exit code 0, no `SCRIPT ERROR` / `Parse Error:` / `Compile Error:` in the output
(script errors do not change the exit code of `--script` runs), and the test's own result line (`N checks, M failures`,
`fails=M`, `(M failures)`, `M FAIL`). Exit-time noise (`resources still in use`, `ObjectDB instances were leaked`) is ignored.

Output: a table on stdout, `build/test-results/junit.xml`, `summary.md`, `summary.json`, and one log per test in
`build/test-results/logs/`. Exit code 1 if anything failed or timed out; skipped tests do not fail.

Options: `--timeout kit_test=1200`, `--timeout-scale 2` (slow machines), `--godot PATH`, `--import` (import assets first, for
fresh clones), `-v` (print failing output). Timeouts, long flags, quick arguments and the `touch_test --touch` argument live
in the `TESTS` table at the top of `tools/run_tests.py`; a new `*_test.gd` is picked up with defaults (300 s, headless).
Tests that need a display (currently only the pseudo-test `shot_regression`) run through `xvfb-run` and are SKIPped with a note
when it is missing. Claude: see `.claude/skills/run-godot-tests/SKILL.md`.

Do not run two runs in one checkout at the same time (net tests use localhost ports; tests share `user://`).

## 2. Lint and format (gdtoolkit)

```bash
pip install -r tools/requirements-dev.txt       # gdtoolkit is pinned there (4.8.0); no venv required
tools/lint.sh                  # parse check (fails) + gdlint style report (advisory)
tools/lint.sh --strict         # style problems fail too (not used in CI)
tools/format_check.sh          # gdformat --check, report only, always exit 0
```

`tools/lint.sh` first parses every `.gd` under `src/ tests/ tools/`; a file gdtoolkit cannot parse fails the run unless it is in
`tools/lint_parse_allowlist.txt`. Then it runs gdlint with `.gdlintrc` and writes `build/lint/gdlint.txt` + `summary.txt`.
Style findings never fail CI; the numbers below are the baseline so a rise is visible in the job summary.

**Tuning (gdtoolkit 4.5.0, HEAD at adoption, 114 files):** stock config reports 1745 problems: 1524 max-line-length (100),
149 class-definitions-order, 27 unused-argument, 14 function-variable-name, 11 max-returns, 5 max-public-methods,
5 max-file-lines, 3 no-elif-return, 2 function-argument-name, 2 expression-not-assigned, 2 class-variable-name, 1 duplicated-load.
`.gdlintrc` sets max-line-length to 140 and disables class-definitions-order, max-public-methods, max-file-lines,
max-returns, no-elif-return, no-else-return, function-arguments-number, leaving **265 advisory problems**: 217 lines over 140,
27 unused-argument, 14 function-variable-name (`P`, `R`, `T` constants-as-variables), 2 function-argument-name,
2 expression-not-assigned, 2 class-variable-name, 1 duplicated-load.

**gdtoolkit cannot parse a one-line lambda with an `if` statement body** (`connect(func(t): if t == "x": done = true)`),
which is valid Godot 4.7. Write such lambdas over several lines; the allowlist is empty now (meta_flow.gd was split earlier,
net_lobby_screen.gd and net_relay_test.gd in the P46 fix, which is what kept CI red from 12/14). gdtoolkit is pinned to 4.8.0 in
tools/requirements-dev.txt so a new release cannot change the parse result by itself; bump it on purpose and run tools/lint.sh.

**Formatting is not applied yet.** `gdformat --check` would reformat 105 of 114 files, so reformatting is deliberately left
for one dedicated, mechanical commit (`gdformat src tests tools`, then run the full tests) at a quiet moment, never mixed with feature
work. Until then `tools/format_check.sh` only reports.

## 3. Screenshot regression

Six deterministic 1280x720 frames: `menu_main`, `hud_classic` (classic map HUD), `hud_canyon`, `hud_touch` (touch HUD),
`shop_panel` (shop open in the match HUD), `ranked_draft` (ranked ban phase, human's turn). Baselines live in
`tests/baselines/*.png`.

```bash
tools/shot_regression.sh                    # capture to build/shots, diff against tests/baselines (needs xvfb-run)
tools/capture_baselines.sh [dir]            # capture only (default build/shots)
SCENES="hud_classic" tools/capture_baselines.sh    # a subset
tools/capture_baselines.sh --update         # re-record the baselines: review the images, then commit them
python3 tools/shot_diff.py build/shots      # compare only (numpy + Pillow)
```

How the frames are made reproducible (`tools/capture_baselines.gd`, one scene per Godot process, `--fixed-fps 60`): the global RNG is
seeded, every frame has `delta = 1/60`, a fixed number of frames is simulated, then `Engine.time_scale = 0` freezes tweens, animations
and particles before the grab; in HUD scenes only the player's hero is left running; `XDG_DATA_HOME` points to an empty temp dir so a
developer's profile and settings in `user://` cannot leak in; the ranked draft uses a fixed lobby seed and a profile built in code.
Same approach as the existing `--shots=` options of `touch_test`, `shop_panel_test` and `ranked_test` (those write evidence images
for people and are not deterministic enough to diff).

`tools/shot_diff.py` counts pixels whose largest channel difference exceeds `pixel_threshold` (default 8/255) and fails an image when
more than `max_diff_ratio` (default 0.2 %) differ, or when it is missing or the size changed. Optional per-image tolerance and
mask rectangles (`[x, y, w, h]`, ignored on both images) go in `tests/baselines/shot_diff.json`
(format: see the docstring of `tools/shot_diff.py`). It writes `build/shot-diff/<name>.diff.png` (baseline | new | difference),
`report.md`, `report.json`, `junit.xml`.

**Rendering variance:** the baselines were captured with Mesa llvmpipe (software GL) under Xvfb. A different Mesa version, GPU driver
or OS changes anti-aliasing, font hinting and blur by small amounts. That is why the comparison is tolerance based and why the CI
job is advisory (`continue-on-error`) and only runs on PRs / manual runs. If CI keeps reporting small diffs on a green change, re-record
the baselines from a CI run (download the `screenshot-diff` artifact, copy `build/shots/*.png` into `tests/baselines/`).
Re-record deliberately after an intended visual change, and say so in the commit message.

## 4. CI (`.github/workflows/ci.yml`)

On push / PR to `main` (and manually), no secrets:

1. `tests` job (ubuntu-24.04, ~5 min incl. Godot download, cached): install Python + gdtoolkit; download Godot 4.7.2
   from `godotengine/godot-builds` (cached); `tools/lint.sh` (parse errors fail); `tools/format_check.sh` (report); import the project;
   `tools/run_tests.sh --fast --timeout-scale 2`; `tools/run_tests.sh --quick --only smoke_test --only kit_test`; job summary;
   upload `build/test-results/` (JUnit, logs) and `build/lint/` as the `test-results` artifact.
2. `screenshots` job (PRs and manual runs, advisory): installs xvfb + Mesa, runs `tools/shot_regression.sh`, uploads
   `build/shots/` and `build/shot-diff/` as `screenshot-diff`.

The long tests (full `kit_test`, `ai_roles_test`, `map_test`, `net_test`, hero probes, full `smoke_test`) are not in CI; run
`tools/run_tests.sh` before releases and after balance / AI changes. The Android APK workflow (`android.yml`) is unchanged.
