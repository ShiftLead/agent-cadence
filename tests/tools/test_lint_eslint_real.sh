#!/usr/bin/env bash
# The cases of tests/test_lint_js*.sh on the real ESLint 9 and 10, and the line lint.py prints for the repo's own compiler, by hand:
# `./run_tests.sh tests/tools` (TD-334). It installs both from npm in a folder of its own, so it needs node, npm and the network.
#   test_lint_eslint_real.sh --capture   run them on 9.39.4 and write its answers anew, to tests/fixtures/eslint/eslint_runs.json:
#                                        after a change of the cases, of what lint.py asks of ESLint, or of the set
# ESLINT_INSTALLS names a folder to keep the installs in, or to find them.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
command -v npm >/dev/null || { echo "SKIP: npm not installed"; echo; echo "0 passed, 0 failed (1 skipped)"; exit "$([ -n "${CI:-}" ] && echo 1 || echo 0)"; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
AT="${ESLINT_INSTALLS:-$TMP/installs}"; pass=0; fail=0
install() { [ -x "$AT/$1/node_modules/.bin/eslint" ] || { mkdir -p "$AT/$1" && echo '{"private": true}' > "$AT/$1/package.json" && npm install --prefix "$AT/$1" --ignore-scripts --no-audit --no-fund --silent "eslint@$2" typescript-eslint@"$3" typescript@5.9.3; }; }
install 9 9.39.4 8.58.0 & a=$!; install 10 10.17.0 8.77.0 & b=$!
wait $a && wait $b || { echo "FAIL: npm could not install ESLint"; echo; echo "0 passed, 1 failed"; exit 1; }
cases() { local t; mkdir -p "$TMP/$1"; for t in "$DC"/tests/test_lint_js*.sh; do bash "$t" > "$TMP/$1/${t##*/}" 2>&1 & done; wait; }
count() { local out p f; for out in "$TMP/$1"/*; do echo "== $1: ${out##*/}"; grep -v '^PASS' "$out"; read -r p _ f _ <<< "$(tail -1 "$out")"; pass=$((pass + ${p:-0})); fail=$((fail + ${f:-1})); done; }
if [ "${1:-}" = --capture ]; then
  rm -f "$DC/tests/fixtures/eslint/eslint_runs.json"
  ESLINT_CAPTURE=1 ESLINT_MODULES="$AT/9/node_modules" cases capture; count capture; cases replayed; count replayed   # its answers must serve with no real one
else
  for v in 9 10; do (ESLINT_MODULES="$AT/$v/node_modules" cases "eslint-$v") & done; wait
  count eslint-9; count eslint-10
fi

# the compiler's line, as --measure prints it: it fails on a type error, and its --noEmit form writes no file
. "$DC/tests/fixtures/lint_repo.sh"
line() { run --measure; bash -c "cd '$R' && $(sed -n 's/.*after the install: `\(.*\)`.*/\1/p' <<< "$out")" > "$TMP/tsc" 2>&1; rc=$?; out=$(cat "$TMP/tsc"); }
repo; echo node_modules | put .gitignore; mkdir -p "$R/web"; ln -s "$AT/9/node_modules" "$R/web/node_modules"; echo '{"include": ["src"]}' | put web/tsconfig.json
echo 'export const x: number = 1;' | put web/src/a.ts; g add -A; was=$(state); line; [ "$rc" = 0 ] && ok "the tsc line passes clean code" || bad "tsc clean"
echo 'export const x: number = "1";' | put web/src/a.ts; was=$(state); line; [ "$rc" != 0 ] && says "TS2322" && [ "$(state)" = "$was" ] && ok "fails on a type error, and writes no file" || bad "tsc error"
printf '{ // a solution\n  "files": [],\n  "references": [{"path": "./p"},]\n}\n' | put web/tsconfig.json; echo '{"compilerOptions": {"composite": true, "outDir": "out"}}' | put web/p/tsconfig.json; echo 'export const x: number = "1";' | put web/p/a.ts
g add -A; run --measure; says 'web/tsconfig.json: `lint.py` checks no types here. In `precheck`, after the install: `(cd web && npx --no -- tsc -b)`' && ok "one that only names other projects has the -b form" || bad "tsc -b"
bash -c "cd '$R/web' && npx --no -- tsc -b" > "$TMP/tsc" 2>&1; [ $? != 0 ] && grep -q TS2322 "$TMP/tsc" && ok "which fails on their type errors" || { out=$(cat "$TMP/tsc"); bad "tsc -b run"; }
pass=$((pass + PASS)); fail=$((fail + FAIL))
echo; echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
