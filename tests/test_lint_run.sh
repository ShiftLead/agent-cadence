#!/usr/bin/env bash
# lint.py over fixture repos, with the real ruff (TD-330; the design is
# docs/plans/2026-12-17-recommended-lint-set-and-baseline.md, §2 to §4): what fails and is taught, what an excuse, a
# drop, `exempt` and `skip` pass, and how far a repo's own ruff config decides. Offline.
# SKIPs loudly-but-green when ruff is absent, red wherever CI is set, as tests/test_lint.sh does.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LINT="$DC/files/scripts/lint.py"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
if ! command -v ruff >/dev/null 2>&1; then
  echo "SKIP: ruff not installed — lint.py was not run (TD-330)."; echo; echo "0 passed, 0 failed (1 skipped)"
  [ -n "${CI:-}" ] && exit 1
  exit 0
fi
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); echo "    rc=$rc"; sed 's/^/    /' <<< "$out"; }

n=0; VER=$(ruff --version | grep -oE '[0-9.]+' | head -1)
unset CADENCE_PR_BASE CADENCE_PR_HEAD CADENCE_PRECHECK_NOTE   # the precheck that runs this suite names its own
repo() { n=$((n+1)); R="$TMP/r$n"; mkdir -p "$R/docs" "$R/src"; git init -q "$R"; conf "$@"
         printf '{"tools": {"ruff": "%s"}}\n' "$VER" > "$R/docs/lint-baseline.json"; }   # a new fixture repo
conf() { { echo '[lint]'; echo 'set = "2026-12"'; printf '%s\n' "$@"; } > "$R/docs/cadence.toml"; }
put()  { mkdir -p "$(dirname "$R/$1")"; cat > "$R/$1"; }
run()  { git -C "$R" add -A; out=$(python3 "$LINT" --repo "$R" "$@" 2>&1); rc=$?; }
says() { grep -qF -- "$1" <<< "$out"; }
passes() { run; [ "$rc" = 0 ] && says "lint.py: passed" && ok "$1" || bad "$1"; }
fails()  { run; local w m="$1"; shift; for w in "$@"; do says "$w" || { bad "$m (no '$w')"; return; }; done; [ "$rc" = 1 ] && ok "$m" || bad "$m"; }

blind() { put src/a.py <<'E'
def f(x: int) -> int:
    try:
        return 1 // x
    except Exception:
        return 0
E
}
call() { put "$1" <<'E'
def g() -> list[int]:
    return [1]


def f(x: list[int] = g()) -> list[int]:
    return x
E
}
paths() { { echo 'def f(x: int) -> int:'; for i in $(seq 1 "$2"); do printf '    if x == %s:\n        x += 1\n' "$i"; done; echo '    return x'; } | put "$1"; }

# 1. a fault fails with ruff's line, then its lead and cure, taught once; an excuse passes
repo; blind
fails "1 a BLE001 fails with its lead and cure" "src/a.py:4:12: BLE001 " \
  "BLE001 — Catch the exceptions you expect, and let the rest rise." "  cure: name them" "  excuse when: "
put src/b.py < "$R/src/a.py"; run
[ "$(grep -c '^BLE001 — ' <<< "$out")" = 1 ] && [ "$(grep -c '^src/.*: BLE001 ' <<< "$out")" = 2 ] && ok "1b two faults of a rule, taught once" || bad "1b"
rm "$R/src/b.py"; sed -i 's/except Exception:/except Exception:  # noqa: BLE001 a test/' "$R/src/a.py"
passes "1c an excuse with its reason passes"

# 2. the repo's own ignores may not silence a rule that is on, in either form ruff reads, or by a family
for t in '[lint.per-file-ignores]|"src/*" = ["BLE001"]' '[per-file-ignores]|"src/*" = ["BLE"]' '[lint.extend-per-file-ignores]|"src/*" = ["ALL"]'; do
  repo; blind; tr '|' '\n' <<< "$t" | put ruff.toml
  fails "2 ruff.toml's $t fails" "ruff.toml:2: " "turns off" 'in `[lint.drop]`'
done
rm "$R/ruff.toml"; conf '[lint.drop]' '"BLE001 @ src/**" = "a test"'
passes "2b moved to a drop with a glob, it passes"
repo; put src/a.py <<< 'X = 1'; printf '[lint.per-file-ignores]\n"src/*" = ["RUF100"]\n' | put ruff.toml
fails "2c a per-file ignore of RUF100 fails" "turns off RUF100"
printf '[lint.per-file-ignores]\n"src/*" = ["I001", "T201"]\n' | put ruff.toml; conf 'tiers = "bug"'
passes "2d one naming only codes that are not on is the repo's own"
printf '[lint]\nignore = ["B008"]\n' | put ruff.toml; call src/a.py
fails "2e an ignore does not apply here, and the disagreement is said" "B008 " "warning: ruff.toml: \`lint.ignore\` names B008"

# 3. drops against extend-select
repo '[lint.drop]' '"B008" = "a test"'; call src/a.py; printf '[lint]\nextend-select = ["B"]\n' | put ruff.toml
passes "3 an extend-select of B does not bring back a dropped B008"
printf 'extend-select = ["B008"]\n' | put ruff.toml
passes "3b nor does one that names B008 itself"
conf '[lint.drop]' '"B008 @ src/**" = "a test"'; call lib/a.py
fails "3c a drop with a glob leaves the rule on elsewhere" "lib/a.py:5:22: B008"
says "src/a.py" && bad "3d the glob's own file still reports" || ok "3d and off in the glob's files"

# 4. the set's settings win over the repo's
for t in '[mccabe]' '[lint.mccabe]'; do
  repo; paths src/a.py 11; printf '%s\nmax-complexity = 50\n' "$t" | put ruff.toml
  fails "4 the repo's own $t max-complexity does not move the limit of 10" "too complex (12 > 10)"
done
repo; put src/a.py <<< 'def f(x, y): return x'; printf '[lint.flake8-annotations]\nignore-fully-untyped = true\n' | put ruff.toml
fails "4b nor does ignore-fully-untyped quiet a missing hint" "src/a.py:1:7: ANN001" "ANN001 — Give every argument its type."

# 5. excuses for rules this run does not ask about
repo 'tiers = "bug, dead"'; put src/a.py <<'E'
import sys  # noqa: F401, T201 a test

print(sys.path)  # noqa: T201, I001 a test
E
fails "5 the stale half of an excuse is reported, the half for a code outside the set is not" '(unused: `F401`)'
says "T201\`" && bad "5b a non-enabled code is still named" || ok "5b the non-enabled code is left out of the message"
sed -i 's/F401, //' "$R/src/a.py"
passes "5c an excuse for a code outside the set, or of a tier that is off, passes"

# 6. `style` off, and what extend-select keeps of it
repo; printf 'import sys\nimport os\n\nprint(os, sys)\n' | put src/a.py; conf 'tiers = "bug, dead"'
passes "6 with style off an unsorted import passes"
printf '[lint]\nextend-select = ["I001"]\n' | put ruff.toml
fails "6b named in extend-select it still fails, and is taught" "src/a.py:1:1: I001" "I001 — Let ruff sort the imports."
printf '[lint]\nextend-select = ["T201"]\n' | put ruff.toml
fails "6c a code outside the set is the repo's own, and ruff explains it" "T201 — not a rule of the set" "ruff rule T201"

# 7. a stale marker fails whatever the tiers; an author's stale excuse is `dead`'s
repo 'tiers = "bug"'; printf 'X = 1  # noqa: BLE001  [cadence-baseline: BLE001]\n' | put src/a.py
fails "7 a stale marker is reported with dead off" "src/a.py:1:8: RUF100"
printf 'X = 1  # noqa: BLE001 a test\nY = "[cadence-baseline: BLE001]"  # noqa: BLE001 a test\n' | put src/a.py
passes "7b an author's stale excuse is not, nor is a marker in a string"
conf 'tiers = "bug, dead"'
fails "7c with dead on it is" "RUF100 — "

# 8. one config a repo
repo; put src/a.py <<< 'X = 1'; put pkg/ruff.toml <<< 'line-length = 100'; put lib/pyproject.toml <<< '[project]'
fails "8 a second ruff config below the root fails by name" "pkg/ruff.toml: a second ruff config" "root of the repo"
says "lib/pyproject.toml" && bad "8b a pyproject with no [tool.ruff] is named" || ok "8b a pyproject.toml with no [tool.ruff] is none"
conf 'skip = ["pkg/**"]'
passes "8c in skip it is not read"
put lib/pyproject.toml <<< '[tool.ruff]'
fails "8d a pyproject.toml with [tool.ruff] is one" "lib/pyproject.toml: a second"

# 9. exempt and skip
repo; put tests/a.py <<< 'def f(x): return x'; paths tests/b.py 11; put src/test_x.py <<< 'def f(x): return x'
passes "9 tests need no hints and have no limit of complexity"
put vendor/v.py <<< 'import os'
fails "9b vendored code is read" "vendor/v.py:1:8: F401"
conf 'skip = ["vendor/{v,w}.py"]'
passes "9c until skip names it, a glob with a comma in it too"
conf 'skip = ["vendor/**"]' 'exempt = []'
fails "9d with nothing exempt a test's hints are asked for" "tests/a.py:1:7: ANN001"

# 9e to 9m. ruff's `*` crosses `/`, so a glob covers the folders below too, and --help says so (TD-386)
nested() { repo "$@"; put tests/s1.py <<< 'import os'; put tests/sub/b.py <<< 'import os'; put other/s2.py <<< 'import os'; }
only() { run; local got; got=$(grep -oE '^[^ :]+\.py:1:8: F401' <<< "$out" | cut -d: -f1 | sort | paste -sd' ')
         [ "$rc" = 1 ] && [ "$got" = "$2" ] && ok "$1" || bad "$1 (F401 in: $got)"; }   # the files still read
nested 'skip = ["tests/s*.py"]'
only "9e a skip of tests/s*.py covers tests/sub/b.py too" "other/s2.py"
nested '[lint.drop]' '"F401 @ tests/s*.py" = "a test"'
only "9f and so does a drop" "other/s2.py"
nested 'skip = ["s*.py"]'
only "9g a skip with no / covers that name in any folder" "tests/sub/b.py"
nested 'skip = ["tests/{s1,s2}.py"]'
only "9h one that names its files keeps to its folder" "other/s2.py tests/sub/b.py"
repo 'exempt = ["tests/s*.py"]'; put tests/sub/b.py <<< 'def f(x): return x'
passes "9i exempt reads its globs alike"
nested '[lint.drop]' '"F401 @ s*.py" = "a test"' '"F401 @ tests" = "a test"'
only "9j a drop with no / covers that name in any folder, and no folder" "tests/sub/b.py"
nested '[lint.drop]' '"F401 @ tests/{s1,s2}.py" = "a test"'
only "9k a drop that names its files keeps to its folder" "other/s2.py tests/sub/b.py"
nested 'skip = ["sub"]'
only "9l a skip of a bare folder name covers that folder at any depth" "other/s2.py tests/s1.py"
out=$(python3 "$LINT" --help | tr '\n' ' '); rc=$?
says '`*` crosses `/`: `tests/*.py` covers `tests/sub/b.py` too' && says 'covers a file of that name in any folder; in `skip` alone it covers a folder' &&
  says 'one folder alone, name them: `tests/{a,b}.py`' && ok "9m --help says it" || bad "9m"

# 10. the config's extend chain, as ruff settles it
repo 'tiers = "bug, dead"'; printf 'import sys\nimport os\n\nprint(os, sys)\n' | put src/a.py
mkdir -p "$R/conf"; printf '[lint]\nextend-select = ["I001"]\n' > "$TMP/base.toml"
printf 'extend = "%s"\n' "$TMP/base.toml" | put ruff.toml
fails "10 an extended file's extend-select counts" "I001"
printf 'extend = "%s"\n[lint]\nselect = ["F"]\n' "$TMP/base.toml" | put ruff.toml
passes "10b unless a select of the file's own starts afresh, as in ruff"
printf 'extend = "gone.toml"\n' | put ruff.toml; run
[ "$rc" = 2 ] && says "gone.toml: no such file" && ok "10c one it cannot follow stops the run by name" || bad "10c"
printf '[lint]\nextend-select = "I001"\n' | put ruff.toml; run
[ "$rc" = 2 ] && says "\`lint.extend-select\` is not a list of codes" && ok "10d a key of a shape it does not know too" || bad "10d"
rm "$R/ruff.toml"; printf 'line-length = 10\n[lint.per-file-ignores]\n"*" = ["ALL"]\n' > "$TMP/ruff.toml"
printf 'import os\n' | put src/a.py
fails "10e with no config at the root, one above the repo decides nothing" "F401"
rm "$TMP/ruff.toml"
repo 'tiers = "style"'; printf 'from typing import Union\n\nX = Union[int, str]\n' | put src/a.py
printf '[project]\nname = "x"\nversion = "1"\nrequires-python = ">=3.9"\n' | put pyproject.toml
passes "10f requires-python is read where there is no ruff config"
sed -i 's/3\.9/3.12/' "$R/pyproject.toml"
fails "10g and a newer one asks for the newer form" "UP007"

# 11. the format, and syntax errors
repo 'tiers = "all"'; put src/a.py <<< 'X = {1:2}'; printf '```python\nx = {1:2}\n```\n' | put README.md
fails "11 an unformatted file fails when the format is on" "src/a.py:1:" "unformatted" "unformatted — Format the file"
says "README.md" && bad "11b a Markdown file is formatted" || ok "11b Markdown is left out"
put src/a.py <<< 'def f(:'
fails "11c a syntax error fails, taught, and once" "invalid-syntax — Make the file one that Python can parse."
says "unformatted" && bad "11d also as unformatted" || ok "11d not also as unformatted"

[ "$(grep -c '^src/a.py:.*invalid-syntax' <<< "$out")" = "$(cd "$R" && ruff check --isolated -q --output-format concise src/a.py | grep -c '^src/a.py')" ] \
  && ok "11e each syntax error is listed once" || bad "11e"

# 12. what cannot be checked is never a pass
repo; put src/a.py <<< 'X = 1'; echo 'precheck = "true"' > "$R/docs/cadence.toml"; run
[ "$rc" = 2 ] && says "no \`[lint] set\`" && says "Take a recommended lint set" && ok "12 no set fails and says how to take one" || bad "12"
printf '[lint]\nset = "none"\nnone-why = "flake8 does it"\n' > "$R/docs/cadence.toml"; run
[ "$rc" = 0 ] && says "takes no lint set: flake8 does it" && ok "12b set = none passes and prints its reason" || bad "12b"
conf 'tiers = "bugs"'; run
[ "$rc" = 2 ] && says "tiers must be" && ok "12c a [lint] it cannot read is not guessed at" || bad "12c"
conf; mkdir -p "$TMP/bin"
fake() { printf '#!/usr/bin/env bash\n%s\nexec %s "$@"\n' "$1" "$(command -v ruff)" > "$TMP/bin/ruff"; chmod +x "$TMP/bin/ruff"; out=$(PATH="$TMP/bin:$PATH" python3 "$LINT" --repo "$R" 2>&1); rc=$?; }
fake '[ "$1" = --version ] && { echo "ruff 0.15.99"; exit 0; }'
[ "$rc" = 2 ] && says "ruff 0.15.99 is older than 0.16.3" && says "pip install" && ok "12d an older ruff fails with the line that installs it" || bad "12d"
fake 'for a in "$@"; do case "$a" in --show-settings) echo "ruff failed: rules have been removed and cannot be selected: - B008" >&2; exit 2;; esac; done'
[ "$rc" = 2 ] && says "B008: ruff " && says "a new generation of the set" && ! says "B007" && ok "12e a code ruff no longer has: one line naming it" || bad "12e"
fake 'case "$*" in *"--show-settings"*) '"$(command -v ruff)"' "$@" | grep -v "(B008)"; exit 0;; esac'
[ "$rc" = 2 ] && says "B008: ruff " && ! says "B007" && ok "12i a code moved back to preview, which ruff leaves out with a warning" || bad "12i"
fake 'case "$*" in *"--show-settings"*) echo "odd" >&2; exit 2;; esac'
[ "$rc" = 2 ] && says "ruff refused the set's codes: odd" && ok "12j a refusal that names no code is said" || bad "12j"
fake '[ "$1" = --version ] && { echo "ruff 0.100.0"; exit 0; }'
[ "$rc" = 0 ] && ok "12k versions are compared as numbers" || bad "12k"
fake 'case "$*" in *"output-format json"*) echo "boom" >&2; exit 2;; esac'
[ "$rc" = 2 ] && says "ruff check failed (exit 2): boom" && ok "12f a ruff that fails is said, not passed" || bad "12f"
mkdir -p "$TMP/noruff"; for t in git python3; do ln -sf "$(command -v $t)" "$TMP/noruff/$t"; done
out=$(PATH="$TMP/noruff" python3 "$LINT" --repo "$R" 2>&1); rc=$?
[ "$rc" = 2 ] && says "ruff is not installed" && says "pip install" && ok "12g no ruff: fails with the install line" || bad "12g"
git -C "$R" rm -rqf --cached src; mv "$R/src" "$TMP/gone"
out=$(PATH="$TMP/noruff" python3 "$LINT" --repo "$R" 2>&1); rc=$?
[ "$rc" = 0 ] && says "no Python files here" && ok "12h with no Python file ruff is not needed, and that is said" || bad "12h"

# 13. it writes nothing; its own variables do not divert it; notebooks are said; --args is what runs
repo; blind; printf '{"cells": [], "metadata": {}, "nbformat": 4, "nbformat_minor": 5}\n' | put n.ipynb
export RUFF_OUTPUT_FILE="$TMP/diverted"
fails "13 RUFF_OUTPUT_FILE does not divert the answer" "BLE001" "1 notebook(s) not read"
unset RUFF_OUTPUT_FILE
[ -z "$(git -C "$R" status --porcelain --ignored | grep -v '^A ')" ] && ok "13b nothing is written to the repo" || { out=$(git -C "$R" status --porcelain --ignored); bad "13b"; }
run --args; cmd=$out
out=$(cd "$R" && eval "$cmd --no-cache --output-format concise" 2>&1); rc=$?
[ "$rc" = 1 ] && says "src/a.py:4:12: BLE001" && ok "13c --args prints a command that runs the set" || bad "13c"

# 14. a config that fixes: the files stay as they are and the fault is reported (PR 414's review)
for t in 'fix = true' 'fix-only = true'; do
  repo; put src/a.py <<< 'import os'; put ruff.toml <<< "$t"
  fails "14 $t in the config: the fault is reported" "src/a.py:1:8: F401"
  [ "$(cat "$R/src/a.py")" = 'import os' ] && ok "14b $t: the file is left alone" || bad "14b $t"
  run --args; cmd=$out; out=$(cd "$R" && eval "$cmd --no-cache" 2>&1); rc=$?
  [ "$rc" = 1 ] && [ "$(cat "$R/src/a.py")" = 'import os' ] && ok "14c $t: nor does what --args prints" || bad "14c $t"
done

# 15. which codes are on, and what each layer of a config settles
repo 'tiers = "bug"'; put src/a.py <<< 'X = 1'
printf '[lint]\nextend-select = ["I001"]\n[lint.per-file-ignores]\n"src/*" = ["I001"]\n' | put ruff.toml
fails "15 a per-file ignore of a code extend-select turns on fails" "turns off I001"
conf 'tiers = "bug"' '[lint.drop]' '"B008" = "a test"'
printf '[lint]\nextend-select = ["B"]\n[lint.per-file-ignores]\n"src/*" = ["B008"]\n' | put ruff.toml
passes "15b one of a dropped code is the repo's own"
conf
printf '[lint]\nignore = ["B007"]\n[lint.per-file-ignores]\n"src/*" = ["B008"]\n' > "$TMP/base.toml"
printf 'extend = "%s"\n' "$TMP/base.toml" | put ruff.toml
fails "15c an extended file's per-file ignore counts" "turns off B008" "names B007"
printf 'extend = "%s"\n[lint]\nselect = ["F"]\n[lint.per-file-ignores]\n"src/*" = ["T201"]\n' "$TMP/base.toml" | put ruff.toml
passes "15d the file's own replaces it"
says "B007" && bad "15e an ignore its select reset is named" || ok "15e and its select resets the ignore"
put ruff.toml <<< 'extend = "$HOME/x.toml"'; run
[ "$rc" = 2 ] && says "cannot be followed" && ok "15f an extend with a variable stops the run" || bad "15f"
mkdir -p "$HOME"; echo 'lint.extend-select = ["T201"]' > "$HOME/x.toml"; put ruff.toml <<< 'extend = "~/x.toml"'; put src/a.py <<< 'print(1)'
fails "15g an extend from the home directory is followed" "T201"
repo; put src/a.py <<< 'X = 1'; put ruff.toml <<< 'line-length = 99'; put .ruff.toml <<< 'line-length = 98'
fails "15h two configs at the root: the one ruff does not read is named" "ruff.toml: a second ruff config (ruff reads .ruff.toml"

# 16. an excuse's kinds, and files no one named
repo 'tiers = "bug"'; put src/a.py <<< 'X = 1  # noqa: BLE001 a test'; printf '[lint]\nextend-select = ["RUF100"]\n' | put ruff.toml
fails "16 a repo that asks for RUF100 itself gets every stale excuse" "RUF100"
repo; put src/a.py <<< 'import os  # noqa: F401, F401 a test'
fails "16b a code written twice in an excuse is still reported" "duplicated"
repo; put src/a.py <<< 'X = 1'; printf 'exclude = ["*"]\n' | put ruff.toml
passes "16c a config that leaves out every file"
says "warning: ruff found no file to read" && ok "16d and that is said" || bad "16d"
repo; printf 'import os\n' | put tool.script; printf 'extend-include = ["*.script"]\n[extension]\nscript = "python"\n' | put ruff.toml
fails "16e a script the config names is read, with no .py file here" "tool.script:1:8: F401"
repo; echo 'import os' > "$R/new.py"; out=$(python3 "$LINT" --repo "$R" 2>&1); rc=$?
[ "$rc" = 1 ] && says "new.py:1:8: F401" && ok "16f a file git does not track yet is read" || bad "16f"
repo 'skip = ["nb/**"]'; put src/a.py <<< 'X = 1'; put nb/n.ipynb <<< '{}'
passes "16g a notebook in skip"; says "notebook" && bad "16h it is named" || ok "16h is not named"
repo; put src/a.py <<< 'X = 1'; printf '[project]\nname = "x"\nversion = "1"\nrequires-python = ">=3.6"\n' | put pyproject.toml
passes "16i a Python older than ruff knows is read as the oldest it does"

echo; echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
