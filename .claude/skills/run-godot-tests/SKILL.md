---
name: run-godot-tests
description: "Run this project's headless Godot integration tests (tests/integration/*_test.gd) with tools/run_tests.sh and read the pass/fail table and JUnit output. Use after changing GDScript, before committing, or when asked to run the tests / check for SCRIPT ERRORs."
argument-hint: "[--fast | --only <test> | --quick | --list]"
user-invocable: true
allowed-tools: Read, Grep, Glob, Bash(tools/run_tests.sh*), Bash(bash tools/run_tests.sh*), Bash(tools/lint.sh*), Bash(tools/format_check.sh*), Bash(git diff*)
---

# Run the Godot tests

The tests are plain `SceneTree` scripts (`extends SceneTree`) in `tests/integration/*_test.gd`. They print their own
result lines and call `quit(1)` on failure, but a `SCRIPT ERROR` inside a `--script` run does NOT change the exit
code, so never judge a run by the exit code alone. `tools/run_tests.sh` does the judging for you.

## Commands (from the repo root)

| Goal | Command | Time |
|---|---|---|
| Quick check while working | `tools/run_tests.sh --fast` | ~40 s |
| One test | `tools/run_tests.sh --only hud_test` (repeatable, `--only a,b`; `_test` / `.gd` optional) | seconds |
| Everything, long ones with shortened sims | `tools/run_tests.sh --quick` | ~3 min |
| Everything (before a release / balance work) | `tools/run_tests.sh` | ~10 min |
| What exists, timeouts, flags | `tools/run_tests.sh --list` | instant |

Useful flags: `-v` (print the tail of failing output), `--timeout kit_test=1200`, `--timeout-scale 2` (slow machine),
`--godot /path/to/godot` (otherwise `$GODOT`, `godot` on PATH, then `/tmp/godot-bin/Godot_v4*`), `--import` (fresh
clone: imports assets first). Do not run it in parallel with another run in the same checkout (net tests use local
ports and the tests share `user://`).

Always run through the wrapper with a `timeout` of its own if you wrap it yourself (the runner already enforces a
per-test timeout and kills the whole process tree).

## Reading the result

1. The stdout table: one row per test, `PASS | FAIL | TIMEOUT | SKIP`, time, number of checks, and for failures the reason
   (`exit code 1`, `N script error line(s), first: ...`, `test reports N failure(s); e.g. FAIL: ...`).
   Exit code 0 = no FAIL/TIMEOUT (SKIPs do not fail the run).
2. Full output of every test: `build/test-results/logs/<test>.log` (first line is the exact command). For a failure
   `Grep` it for `SCRIPT ERROR`, `FAIL`, `Parse Error`; the line after `SCRIPT ERROR` is the `at: res://file.gd:line`.
3. Machine readable: `build/test-results/junit.xml`, `summary.json`, `summary.md`.
4. Ignore `ERROR: N resources still in use at exit`, `ObjectDB instances were leaked`, `RID allocations ... leaked` -
   harmless exit noise that every headless run prints. Only `SCRIPT ERROR`, `Parse Error:` and `Compile Error:` count.

## What to do on a failure

- Is it yours? Other workers edit the same checkout; compare the failing file/line with `git diff --stat` before assuming.
  A `Parse Error` / `Compile Error: Failed to compile depended scripts` in one file fails every test that loads it.
- Re-run just that test with `--only <name> -v`. Fix the cause; never skip, loosen or delete a failing test to get green.
- `net_test` / `net_code_test` open localhost ports; `touch_test` needs `--touch` (the runner adds it).
- `shot_regression` (screenshot diff) is SKIPped without `xvfb-run` and by `--fast`; see `docs/dev-workflow.md`.

## Related

- `tools/lint.sh` (gdtoolkit; parse errors fail, style is advisory) and `tools/format_check.sh` (report only).
- Adding a test: drop `tests/integration/<name>_test.gd` that prints `N checks, M failures` (or `fails=M`) and calls
  `quit(1 if fails > 0 else 0)`; it is discovered automatically (default timeout 300 s). Register special args /
  timeouts / `long` in the `TESTS` table at the top of `tools/run_tests.py`.
