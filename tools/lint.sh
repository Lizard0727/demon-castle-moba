#!/usr/bin/env bash
# GDScript lint (gdtoolkit). Style findings are reported but do NOT fail; a file that gdtoolkit cannot parse DOES fail,
# unless it is listed in tools/lint_parse_allowlist.txt (valid Godot syntax that gdtoolkit does not support yet).
#
# Install (no venv needed; use `--user` or a venv if you prefer):   pip install -r tools/requirements-dev.txt
# Usage:  tools/lint.sh [--strict] [paths...]      default paths: src tests tools
#   --strict   also exit 1 when style problems are found (not used in CI; there is a baseline, see docs/dev-workflow.md)
# Config: .gdlintrc at the repo root. Report: build/lint/gdlint.txt (+ build/lint/summary.txt).
# Exit: 0 ok, 1 parse error (or style problems with --strict), 2 gdtoolkit missing.
set -uo pipefail
cd "$(dirname "$0")/.."

strict=0
paths=()
for a in "$@"; do
  case "$a" in
    --strict) strict=1 ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) paths+=("$a") ;;
  esac
done
[ ${#paths[@]} -eq 0 ] && paths=(src tests tools)

PY="${PYTHON:-python3}"
if ! command -v gdlint >/dev/null 2>&1 || ! "$PY" -c 'import gdtoolkit' 2>/dev/null; then
  echo "gdtoolkit not found. Install it with:  pip install -r tools/requirements-dev.txt   (then re-run; needs gdlint on PATH)" >&2
  exit 2
fi
echo "using $(gdlint --version 2>&1 | head -1) (gdtoolkit)"

mkdir -p build/lint
report=build/lint/gdlint.txt
files=$(find "${paths[@]}" -name '*.gd' -not -path '*/.godot/*' -not -path '*/addons/*' | sort)
nfiles=$(echo "$files" | grep -c . || true)

# ---- 1. parse check (fails the run) ------------------------------------------------------------------------------
allow=$(grep -v '^[[:space:]]*#' tools/lint_parse_allowlist.txt 2>/dev/null | awk 'NF{print $1}')
parse_out=$(ALLOW="$allow" "$PY" - $files <<'PYEOF'
import os, sys
from gdtoolkit.parser import parser
allow = set(os.environ.get("ALLOW", "").split())
bad, skipped, stale = [], [], []
for f in sys.argv[1:]:
    try:
        parser.parse(open(f, encoding="utf-8").read(), gather_metadata=False)
        if f in allow:
            stale.append(f)
    except Exception as e:  # lark / gdtoolkit raise several exception types
        line = next((l for l in str(e).splitlines() if "Unexpected" in l or "line" in l), str(e).splitlines()[0] if str(e) else repr(e))
        (skipped if f in allow else bad).append("%s: %s" % (f, line.strip()))
for s in skipped: print("ALLOWED " + s)
for s in stale: print("STALE " + s)
for b in bad: print("PARSEERROR " + b)
PYEOF
)
echo "$parse_out" | grep '^ALLOWED' | sed 's/^ALLOWED /  parse skipped (allowlisted, gdtoolkit limitation): /'
echo "$parse_out" | grep '^STALE' | sed 's/^STALE /  note: allowlist entry now parses fine, remove it from tools\/lint_parse_allowlist.txt: /'
parse_errors=$(echo "$parse_out" | grep -c '^PARSEERROR' || true)
if [ "$parse_errors" -gt 0 ]; then
  echo "$parse_out" | grep '^PARSEERROR' | sed 's/^PARSEERROR /PARSE ERROR: /'
fi

# ---- 2. style lint (advisory) ------------------------------------------------------------------------------------
lint_files=$(echo "$files" | grep -vxF -f <(echo "$allow") || true)
# shellcheck disable=SC2086
gdlint $lint_files > "$report" 2>&1
style=$(grep -c ': Error: ' "$report" || true)
{
  echo "files checked: $nfiles (parse errors: $parse_errors), style problems: $style"
  grep -o '([a-z-]*)$' "$report" | sort | uniq -c | sort -rn
} | tee build/lint/summary.txt
echo "full report: $report"

if [ "$parse_errors" -gt 0 ]; then
  echo "FAIL: $parse_errors file(s) do not parse. If the syntax is valid Godot, add the file to tools/lint_parse_allowlist.txt with a reason." >&2
  exit 1
fi
if [ "$strict" -eq 1 ] && [ "$style" -gt 0 ]; then
  echo "FAIL (--strict): $style style problem(s)" >&2
  exit 1
fi
echo "OK (style problems are advisory)"
exit 0
