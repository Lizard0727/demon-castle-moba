#!/usr/bin/env bash
# Report-only formatting check (gdformat --check from gdtoolkit). NEVER rewrites files and exits 0 whatever it finds
# (unless gdtoolkit is missing: exit 2). Formatting is applied later in one dedicated commit (`gdformat src tests tools`),
# so that it does not collide with feature work; until then this only tells you how far the tree is from gdformat style.
# Install: pip install -r tools/requirements-dev.txt      Usage: tools/format_check.sh [paths...]   (default: src tests tools)
set -uo pipefail
cd "$(dirname "$0")/.."
paths=("$@"); [ ${#paths[@]} -eq 0 ] && paths=(src tests tools)
if ! command -v gdformat >/dev/null 2>&1; then
  echo "gdformat not found. Install it with:  pip install -r tools/requirements-dev.txt" >&2
  exit 2
fi
mkdir -p build/lint
gdformat --check "${paths[@]}" > build/lint/gdformat.txt 2>&1
rc=$?
grep -E 'would be (reformatted|left)|would reformat' build/lint/gdformat.txt | grep -v '^would reformat' || true
echo "files that would be reformatted: $(grep -c '^would reformat' build/lint/gdformat.txt || true)  (list: build/lint/gdformat.txt)"
if grep -q 'Unexpected token' build/lint/gdformat.txt; then
  echo "note: some files could not be parsed by gdformat (see the report; same gdtoolkit limitation as tools/lint.sh)"
fi
[ $rc -eq 0 ] && echo "formatting clean" || echo "report only: not failing (formatting is applied in a dedicated commit)"
exit 0
