#!/usr/bin/env python3
"""Run the headless Godot integration tests in tests/integration/ and report the results.

Usage (normally via tools/run_tests.sh):
    tools/run_tests.sh                  # every test (slow: ~10 min)
    tools/run_tests.sh --fast           # skip the long tests (CI default, ~1 min)
    tools/run_tests.sh --quick          # long tests too, but with reduced arguments (shorter sim time)
    tools/run_tests.sh --only hud_test --only meta_test   # (also: --only hud_test,meta_test; ".gd" / "_test" optional)
    tools/run_tests.sh --list           # show discovered tests, their timeouts and flags
    tools/run_tests.sh --timeout kit_test=900 --timeout-scale 2

How a test is judged (the tests print results in a few different ways, all are understood):
  * the process exit code must be 0 (a timeout is reported as TIMEOUT);
  * the output must not contain a line starting with `SCRIPT ERROR:` (engine format), nor `Parse Error:` /
    `Compile Error:` (engine-side script errors do not change the exit code of `--script` runs, so they are grepped;
    a test's own text such as "ok no SCRIPT ERROR (0)" does not count; harmless exit-time `ERROR: N resources still
    in use at exit` / `RID allocations ... leaked` noise is ignored);
  * a result line is parsed when present: `N checks, M failures`, `fails=M`, `failures=M`, `M FAIL`, `(M failures)`,
    `M failed`. M > 0 fails the test. Tests registered with `needs_result` must print one (a missing line means
    the test aborted before finishing).

Outputs: build/test-results/junit.xml (JUnit), summary.md, summary.json and one log per test in
build/test-results/logs/. Exit code 1 when anything failed, 0 otherwise (skipped tests do not fail the run).
"""
import argparse
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEST_DIR = os.path.join(ROOT, "tests", "integration")
OUT_DIR = os.path.join(ROOT, "build", "test-results")

# Per-test settings. Anything in tests/integration/*_test.gd that is not listed here still runs with the defaults
# (timeout 300 s, headless, no extra args), so a new test works without touching this file.
#   timeout     seconds before the process is killed (can be overridden with --timeout / --timeout-scale)
#   long        skipped by --fast
#   args        extra user args passed after `--`
#   quick_args  replaces `args` under --quick (shorter simulation)
#   display     needs a real (virtual) display: run through xvfb-run with the opengl3 driver, or SKIP when
#               xvfb-run is not installed
#   needs_result  the output must contain a parsable result line (see module doc)
#   cmd         run this command (list, run from the repo root) instead of a godot script
#   flaky       known to fail now and then on a busy machine: a FAIL is re-run once; a pass on the retry counts as PASS
#               but is marked "passed on retry" in the console, summary.md / summary.json and junit.xml. Disable: --no-retry
TESTS = {
    "smoke_test":        dict(timeout=300, long=True, quick_args=["--seconds=30"]),
    "kit_test":          dict(timeout=900, long=True, needs_result=True, quick_args=["--hero=aldric"]),
    "ai_roles_test":     dict(timeout=900, long=True, quick_args=["--seconds=175"]),
    "map_test":          dict(timeout=420, long=True, needs_result=True),
    "net_test":          dict(timeout=300, long=True, needs_result=True),
    "hero_probe_a_test": dict(timeout=300, long=True, args=["--seconds=90"], quick_args=["--seconds=20"]),
    "hero_probe_b_test": dict(timeout=300, long=True, args=["--seconds=60"], quick_args=["--seconds=20"]),
    "hero_probe_c_test": dict(timeout=300, long=True, args=["--seconds=90"], quick_args=["--seconds=20"]),
    "touch_test":        dict(timeout=300, args=["--touch"], needs_result=True),
    "hud_test":          dict(timeout=120, needs_result=True),
    "hud_layout_test":   dict(timeout=120, needs_result=True),
    "shop_panel_test":   dict(timeout=120, needs_result=True),
    "meta_test":         dict(timeout=120, needs_result=True),
    "hero_detail_test":  dict(timeout=180, needs_result=True),
    "ranked_test":       dict(timeout=120, needs_result=True),
    "overlay_test":      dict(timeout=180, needs_result=True),
    "net_code_test":     dict(timeout=180, needs_result=True),
    "update_test":       dict(timeout=180, needs_result=True),
    "mail_test":         dict(timeout=180, needs_result=True),
    "tower_test":        dict(timeout=180, needs_result=True),
    "anim_test":         dict(timeout=180, needs_result=True),
    "music_test":        dict(timeout=120),
    "structures_test":   dict(timeout=240, needs_result=True),
    "controls_feel_test": dict(timeout=240, needs_result=True),
    "combat_feel_test":  dict(timeout=240, needs_result=True),
    "party_test":        dict(timeout=300, needs_result=True),   # 组队 (needs node for the relay)
    "friends_test":      dict(timeout=300, needs_result=True),
    "bot_names_test":    dict(timeout=120, needs_result=True),
    "respawn_test":      dict(timeout=180, needs_result=True),   # respawn at the spawn point (host + client)
    # Known flaky on a loaded machine (QA-7 / R2-17). The swept projectile check (P46) removed the main cause; keep the
    # retry until CI has shown a few green runs in a row, then drop the flag.
    "hero_audit_test":   dict(timeout=300, flaky=True),
    "hero_probe_f_test": dict(timeout=300, flaky=True),
    "jin_freed_target_test": dict(timeout=180, needs_result=True),   # 烬 charge / grapple target freed mid-dash
    "scoreboard_test":   dict(timeout=120, needs_result=True),   # 战绩面板 columns, footer, team totals in the snapshot
    "terms_test":        dict(timeout=120, needs_result=True),   # docs/terms.md: no retired words in player-visible strings
}
# Pseudo-tests that are not godot scripts (they appear in --list / --only like the others).
EXTRA = {
    # Screenshot regression: needs a (virtual) display, so it is SKIPped without xvfb-run and by --fast.
    "shot_regression": dict(timeout=600, long=True, display=True,
                            cmd=["bash", "tools/shot_regression.sh"]),
    # Skill projectiles at a fixed 12 fps (big steps per frame): guards the swept hit check in skill_projectile.gd.
    # Before that fix orrin/maelis/morwen/tamsin Q flew through their targets here.
    "hero_audit_fps12": dict(timeout=300, needs_result=True,
                             cmd=["bash", "-c", '"$GODOT" --headless --fixed-fps 12 --path . '
                                                '--script res://tests/integration/hero_audit_test.gd']),
}
DEFAULTS = dict(timeout=300, long=False, args=[], quick_args=None, display=False, needs_result=False, cmd=None, flaky=False)

# Engine-format script errors start the line with "SCRIPT ERROR:" (also "USER SCRIPT ERROR:"). Anchored, so a test that
# prints its own text about script errors (ai_roles_test: "ok no SCRIPT ERROR (0)") is not judged as failing.
ERROR_RE = re.compile(r"^\s*(?:USER )?SCRIPT ERROR:|Parse Error:|Compile Error:")
RESULT_RES = [
    (re.compile(r"(\d+)\s+checks?,\s*(\d+)\s+(?:failures?|FAIL\w*|failed)"), 2),
    (re.compile(r"\bfails=(\d+)"), 1),
    (re.compile(r"\bfailures=(\d+)"), 1),
    (re.compile(r"\((\d+) failures?\)"), 1),
    (re.compile(r"(\d+)\s+FAIL\b"), 1),
]
CHECKS_RE = re.compile(r"(\d+)\s+checks?\b")
ANSI_RE = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")


def find_godot(explicit):
    cands = [explicit, os.environ.get("GODOT"), os.environ.get("GODOT_BIN"), shutil.which("godot"), shutil.which("godot4")]
    cands += sorted(glob.glob("/tmp/godot-bin/Godot_v4*_linux.x86_64"), reverse=True)
    cands += sorted(glob.glob(os.path.expanduser("~/godot*/Godot_v4*_linux*")), reverse=True)
    for c in cands:
        if c and os.path.isfile(c) and os.access(c, os.X_OK):
            return c
    return None


def spec_for(name):
    spec = dict(DEFAULTS)
    spec.update(TESTS.get(name, {}))
    spec.update(EXTRA.get(name, {}))
    spec["args"] = list(spec.get("args") or [])
    return spec


def discover():
    names = [os.path.basename(p)[:-3] for p in sorted(glob.glob(os.path.join(TEST_DIR, "*_test.gd")))]
    return names + [n for n in EXTRA if n not in names]


def norm(name):
    name = name.strip()
    if name.endswith(".gd"):
        name = name[:-3]
    return name if name in discover() or not (name + "_test") in discover() else name + "_test"


def judge(output, returncode, timed_out, needs_result):
    """Return (status, detail lines, failures-reported-by-test, checks) for one finished run."""
    text = ANSI_RE.sub("", output)
    problems = []
    checks = None
    reported = None
    err_lines = [l.strip() for l in text.splitlines() if ERROR_RE.search(l)]
    for line in text.splitlines():
        for rx, grp in RESULT_RES:
            m = rx.search(line)
            if m:
                n = int(m.group(grp))
                reported = n if reported is None else max(reported, n)
        m = CHECKS_RE.search(line)
        if m:
            checks = int(m.group(1))
    if timed_out:
        return "TIMEOUT", ["killed after the timeout"], reported, checks
    if returncode != 0:
        problems.append("exit code %d" % returncode)
    if err_lines:
        problems.append("%d script error line(s), first: %s" % (len(err_lines), err_lines[0][:200]))
    if reported:
        fails = [l.strip()[:200] for l in text.splitlines() if re.match(r"\s*(FAIL|\[FAIL\])\b", l)]
        problems.append("test reports %d failure(s)%s" % (reported, ("; e.g. " + fails[0]) if fails else ""))
    if reported is None and needs_result and not problems:
        problems.append("no result line found (test aborted early?)")
    return ("FAIL" if problems else "PASS"), problems, reported, checks


def run_one(name, spec, godot, quick, scale, timeout_over, xvfb, verbose):
    timeout = timeout_over.get(name, spec["timeout"]) * scale
    if spec["cmd"]:
        cmd = list(spec["cmd"])
        env_extra = {"GODOT": godot} if godot else {}
    else:
        args = spec["quick_args"] if (quick and spec["quick_args"] is not None) else spec["args"]
        gcmd = [godot, "--path", ROOT, "--script", "res://tests/integration/%s.gd" % name]
        if spec["display"]:
            gcmd[1:1] = ["--rendering-driver", "opengl3"]
        else:
            gcmd[1:1] = ["--headless"]
        if args:
            gcmd += ["--"] + args
        cmd = (["xvfb-run", "-a", "-s", "-screen 0 1280x720x24"] + gcmd) if spec["display"] else gcmd
        env_extra = {}
    env = dict(os.environ, **env_extra)
    t0 = time.time()
    timed_out = False
    try:
        # start_new_session so a timeout kills the whole tree (net tests spawn host/client processes)
        p = subprocess.Popen(cmd, cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                             text=True, errors="replace", start_new_session=True)
        try:
            out, _ = p.communicate(timeout=timeout)
            rc = p.returncode
        except subprocess.TimeoutExpired:
            timed_out = True
            try:
                os.killpg(p.pid, 9)
            except ProcessLookupError:
                pass
            out, _ = p.communicate()
            rc = -9
    except OSError as e:
        out, rc = "could not start: %s\n" % e, 127
    dt = time.time() - t0
    status, details, reported, checks = judge(out or "", rc, timed_out, spec["needs_result"])
    return dict(name=name, status=status, time=dt, details=details, checks=checks, output=out or "", timeout=timeout,
                cmd=" ".join(cmd))


def write_junit(results, path):
    suite = ET.Element("testsuite", name="demon-castle-moba.integration", tests=str(len(results)),
                       failures=str(sum(r["status"] in ("FAIL", "TIMEOUT") for r in results)), errors="0",
                       skipped=str(sum(r["status"] == "SKIP" for r in results)),
                       time="%.2f" % sum(r["time"] for r in results))
    for r in results:
        tc = ET.SubElement(suite, "testcase", classname="integration", name=r["name"], time="%.2f" % r["time"])
        if r["status"] == "SKIP":
            ET.SubElement(tc, "skipped", message=r["details"][0] if r["details"] else "skipped")
        elif r["status"] in ("FAIL", "TIMEOUT"):
            f = ET.SubElement(tc, "failure", message="; ".join(r["details"])[:500], type=r["status"])
            f.text = ANSI_RE.sub("", r["output"])[-4000:]
        if r.get("retried") and r["status"] == "PASS":
            ET.SubElement(tc, "properties").append(ET.Element("property", name="flaky", value="; ".join(r["details"])[:500]))
        so = ET.SubElement(tc, "system-out")
        so.text = re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f]", "", ANSI_RE.sub("", r["output"]))[-20000:]
    ET.ElementTree(suite).write(path, encoding="utf-8", xml_declaration=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--only", action="append", default=[], metavar="NAME", help="run only these tests (repeatable, comma separated)")
    ap.add_argument("--fast", action="store_true", help="skip the long tests")
    ap.add_argument("--quick", action="store_true", help="run long tests with reduced arguments (shorter sim time)")
    ap.add_argument("--list", action="store_true", help="list tests and exit")
    ap.add_argument("--import", dest="do_import", action="store_true", help="run `godot --headless --import` first (fresh clone / CI)")
    ap.add_argument("--timeout", action="append", default=[], metavar="NAME=SECS", help="override a test timeout (repeatable)")
    ap.add_argument("--timeout-scale", type=float, default=1.0, help="multiply every timeout (slow CI machines)")
    ap.add_argument("--godot", default=None, help="path to the godot binary (default: $GODOT, PATH, /tmp/godot-bin)")
    ap.add_argument("--out", default=OUT_DIR, help="results directory (default build/test-results)")
    ap.add_argument("-v", "--verbose", action="store_true", help="print the full output of failing tests")
    ap.add_argument("--no-retry", action="store_true", help="do not re-run tests marked flaky when they fail")
    a = ap.parse_args()

    names = discover()
    only = [norm(n) for chunk in a.only for n in chunk.split(",") if n.strip()]
    for n in only:
        if n not in names:
            print("unknown test '%s' (see --list)" % n, file=sys.stderr)
            return 2
    timeout_over = {}
    for t in a.timeout:
        k, _, v = t.partition("=")
        timeout_over[norm(k)] = float(v)
    have_xvfb = shutil.which("xvfb-run") is not None

    if a.list:
        print("%-20s %-8s %-6s %-8s %s" % ("test", "timeout", "long", "display", "args"))
        for n in names:
            s = spec_for(n)
            print("%-20s %-8s %-6s %-8s %s" % (n, "%ds" % timeout_over.get(n, s["timeout"]), "yes" if s["long"] else "", "xvfb" if s["display"] else "",
                                                 " ".join(s["args"]) + ((" | quick: " + " ".join(s["quick_args"])) if s["quick_args"] is not None else "")))
        return 0

    godot = find_godot(a.godot)
    if not godot:
        print("godot binary not found: set $GODOT or pass --godot", file=sys.stderr)
        return 2
    selected = only or names
    os.makedirs(os.path.join(a.out, "logs"), exist_ok=True)
    print("godot: %s  (%s)" % (godot, subprocess.run([godot, "--version"], capture_output=True, text=True).stdout.strip()))
    if a.do_import:
        print("importing project ...")
        subprocess.run([godot, "--headless", "--path", ROOT, "--import"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       timeout=900 * a.timeout_scale)

    results = []
    t_all = time.time()
    for n in selected:
        s = spec_for(n)
        if s["long"] and a.fast and not only:
            r = dict(name=n, status="SKIP", time=0.0, details=["long test (--fast)"], checks=None, output="")
        elif s["display"] and not have_xvfb:
            r = dict(name=n, status="SKIP", time=0.0, details=["needs a display and xvfb-run is not installed"], checks=None, output="")
        else:
            r = run_one(n, s, godot, a.quick, a.timeout_scale, timeout_over, have_xvfb, a.verbose)
            if r["status"] == "FAIL" and s["flaky"] and not a.no_retry:
                first = r
                print("%-22s FAIL (%.1fs), marked flaky: re-running once" % (n, first["time"]), flush=True)
                with open(os.path.join(a.out, "logs", n + ".try1.log"), "w", encoding="utf-8") as f:
                    f.write("$ " + first["cmd"] + "\n" + first["output"])
                r = run_one(n, s, godot, a.quick, a.timeout_scale, timeout_over, have_xvfb, a.verbose)
                r["time"] += first["time"]
                note = "first try failed (%s)" % ("; ".join(first["details"])[:120])
                r["retried"] = True
                if r["status"] == "PASS":
                    r["details"] = ["passed on retry; " + note + "; log: logs/%s.try1.log" % n]
                else:
                    r["details"] = r["details"] + ["failed twice"]
            print("%-22s %s (%.1fs)%s" % (n, r["status"], r["time"], " (on retry)" if r.get("retried") and r["status"] == "PASS" else ""),
                  flush=True)
            with open(os.path.join(a.out, "logs", n + ".log"), "w", encoding="utf-8") as f:
                f.write("$ " + r["cmd"] + "\n" + r["output"])
            if r["status"] in ("FAIL", "TIMEOUT"):
                for d in r["details"]:
                    print("      - " + d)
                if a.verbose:
                    print(ANSI_RE.sub("", r["output"])[-3000:])
        results.append(r)

    print("\n%-22s %-8s %8s %8s  %s" % ("test", "status", "time", "checks", "notes"))
    print("-" * 78)
    for r in results:
        print("%-22s %-8s %7.1fs %8s  %s" % (r["name"], r["status"], r["time"], r["checks"] if r["checks"] is not None else "-",
                                             "; ".join(r["details"])[:70]))
    bad = [r for r in results if r["status"] in ("FAIL", "TIMEOUT")]
    npass = sum(r["status"] == "PASS" for r in results)
    nskip = sum(r["status"] == "SKIP" for r in results)
    retried = [r["name"] for r in results if r.get("retried") and r["status"] == "PASS"]
    print("-" * 78)
    print("%d passed, %d failed, %d skipped in %.0fs   (logs + junit.xml: %s)" % (npass, len(bad), nskip, time.time() - t_all,
                                                                                  os.path.relpath(a.out, os.getcwd())))
    if retried:
        print("passed only on retry (flaky, see their notes): " + ", ".join(retried))
    write_junit(results, os.path.join(a.out, "junit.xml"))
    with open(os.path.join(a.out, "summary.md"), "w", encoding="utf-8") as f:   # CI appends this to the job summary
        f.write("| test | status | time | checks | notes |\n|---|---|---|---|---|\n")
        for r in results:
            st = r["status"] + (" (retry)" if r.get("retried") and r["status"] == "PASS" else "")
            f.write("| %s | %s | %.1fs | %s | %s |\n" % (r["name"], st, r["time"], r["checks"] if r["checks"] is not None else "-",
                                                      "; ".join(r["details"]).replace("|", "/")[:200]))
        if retried:
            f.write("\nPassed only on retry (flaky): %s\n" % ", ".join(retried))
    with open(os.path.join(a.out, "summary.json"), "w") as f:
        json.dump([{k: v for k, v in r.items() if k != "output"} for r in results], f, indent=1)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
