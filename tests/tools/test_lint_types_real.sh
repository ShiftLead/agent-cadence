#!/usr/bin/env bash
# The cases of tests/test_lint_types*.sh, and the few of tests/test_adopt_lint.sh that run the type checker, on the real basedpyright, by hand: `./run_tests.sh tests/tools`, with it on PATH (TD-333). The
# default run reads only tests/*.sh, where its captured answers stand in for it.
#   test_lint_types_real.sh --capture    run them on it and write its answers anew, to tests/fixtures/checker/basedpyright_runs.json:
#                                        after a change of the cases, of what lint.py asks of it, or of its version
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LINT_TYPES_REAL=$(command -v basedpyright) || { echo "SKIP: basedpyright not installed: pip install basedpyright"; echo; echo "0 passed, 0 failed (1 skipped)"; exit "$([ -n "${CI:-}" ] && echo 1 || echo 0)"; }
export LINT_TYPES_REAL
if [ "${1:-}" = --capture ]; then
  export BASEDPYRIGHT_REAL="$LINT_TYPES_REAL"; rm -f "$DC/tests/fixtures/checker/basedpyright_runs.json"
fi
pass=0; fail=0; TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
for t in "$DC"/tests/test_lint_types*.sh "$DC/tests/test_adopt_lint.sh"; do bash "$t" > "$TMP/${t##*/}" 2>&1 & done
wait
for out in "$TMP"/*; do
  echo "== ${out##*/}"; grep -v '^PASS' "$out"
  read -r p _ f _ <<< "$(tail -1 "$out")"; pass=$((pass + ${p:-0})); fail=$((fail + ${f:-1}))
done
if [ -n "${BASEDPYRIGHT_REAL:-}" ]; then   # and the answers just written must serve the same cases with no real one
  unset BASEDPYRIGHT_REAL LINT_TYPES_REAL; mkdir "$TMP/again"
  for t in "$DC"/tests/test_lint_types*.sh "$DC/tests/test_adopt_lint.sh"; do bash "$t" > "$TMP/again/${t##*/}" 2>&1 & done
  wait
  for out in "$TMP"/again/*; do
    echo "== replayed: ${out##*/}"; grep -v '^PASS' "$out"
    read -r p _ f _ <<< "$(tail -1 "$out")"; pass=$((pass + ${p:-0})); fail=$((fail + ${f:-1}))
  done
fi
echo; echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
