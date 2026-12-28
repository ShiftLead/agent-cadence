#!/usr/bin/env bash
# This repo's own code passes the lint set it takes (TD-336, cadence.md §4.12.13): lint.py over this checkout, compared
# with its merge-base with origin's default branch (the precheck itself takes the base the pull request names). Then what docs/cadence.toml's [lint] and ruff.toml ask for, tried on a
# fixture that holds the same files. With no ruff (lint_repo.sh) or no basedpyright it is a SKIP, which fails under CI.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"
if ! command -v basedpyright >/dev/null 2>&1; then   # docs/cadence.toml has the type checker on (TD-448)
  echo "SKIP: basedpyright not installed — nothing here was checked (TD-448)."; echo; echo "0 passed, 0 failed (1 skipped)"
  [ -n "${CI:-}" ] && exit 1
  exit 0
fi

out=$(python3 "$LINT" --repo "$DC" 2>&1); rc=$?
[ "$rc" = 0 ] && says "lint.py: passed (set " && ok "1 this checkout passes its lint set" || bad "1 this checkout passes its lint set"

ours() {   # ours [SED] — this repo's settings over other code, its ruff.toml edited first
  repo
  mkdir -p "$R/docs"
  cp "$DC/ruff.toml" "$DC/pyrightconfig.json" "$R/"; cp "$DC/docs/cadence.toml" "$DC/docs/lint-baseline.json" "$R/docs/"
  [ $# = 0 ] || sed -i "$1" "$R/ruff.toml"
  printf '"""Clean."""\n' | put files/scripts/a.py
  main
}
UNSORTED=$'"""A module."""\nimport sys\nimport os\n\nprint(os, sys)\n'
ours; passes "2 a clean file passes under this repo's settings"
put files/scripts/a.py <<< "$UNSORTED"; fails "2a an unsorted import fails, though the style tier is off" "files/scripts/a.py:2" "I001"
ours; put launcher/b.py <<< "$UNSORTED"; fails "2b so it does in the launcher" "launcher/b.py:2" "I001"
ours; put files/scripts/a.py <<< $'"""A module."""\nl = 1\n'; fails "2c and a rule of E7 the set does not hold" "E741"
ours; put files/scripts/a.py <<< $'"""A module."""\n\n\ndef f(x):\n    return x\n'; fails "2d a new function gives its type hints" "ANN001" "ANN201"
ours; put files/scripts/a.py <<< $'"""A module."""\n\n\ndef f(x: str) -> int:\n    """Say it."""\n    return x'
fails "2e a new type error fails" "files/scripts/a.py:6" "reportReturnType"
ours; put launcher/b.py <<< $'"""A module."""\nimport a\n\nprint(a)'; passes "2f the launcher's import of a script is found, as it is at run time"
ours '/^extend-exclude/d'; for d in files/scripts tests; do put "$d/ledgerboard/c.py" <<< "$UNSORTED"; done
passes "2g the vendored package and its fixtures are not read, by [lint]'s skip alone"
ours; for d in files/scripts tests; do put "$d/ledgerboard/c.py" <<< "$UNSORTED"; done
out=$(cd "$R" && ruff check --no-cache . 2>&1); rc=$?
[ "$rc" = 0 ] && ok "2h nor by a plain ruff check, which could rewrite them, by ruff.toml" || bad "2h"
out=$(python3 - "$DC" 2>&1 <<'P'
import sys, tomllib
from pathlib import Path
root = Path(sys.argv[1])
conf, ruff = (tomllib.loads((root / f).read_text()) for f in ("docs/cadence.toml", "ruff.toml"))
if not conf["precheck"].startswith("python3 files/scripts/lint.py && "):
    print("precheck does not run lint.py first")
if conf["lint"]["skip"] != [f"{d}/**" for d in ruff["extend-exclude"]]:
    print("[lint] skip and ruff.toml's extend-exclude name different folders")
P
); rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && ok "3 the precheck runs lint.py, and the two lists of vendored folders agree" || bad "3"
finish
