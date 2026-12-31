#!/usr/bin/env bash
# lint.py in a repo whose own ruff runs RUF100 (TD-335): ruff has it on by default, and would call unused the excuse of
# each rule it does not run itself, so its `ruff check --fix` would delete the record. The design is
# docs/plans/2026-12-17-recommended-lint-set-and-baseline.md, §2. Offline, with the real ruff.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"
theirs() { (cd "$R" && ruff check --no-cache --fix . >/dev/null 2>&1); }   # the repo's own `ruff check --fix`
marks()  { grep -rhoF -- "cadence-baseline" "$R/src" | wc -l; }

# 1. a repo with faults: --baseline refuses until RUF100 is ignored, and then the repo's own --fix takes no marker away
each() {   # each NAME CURE FILE CURED [CONFIG]: CURE is in the words, CURED is what FILE then holds
  local name="$1" cure="$2" file="$3" cured="$4"
  repo; rm "$R/ruff.toml"; [ $# = 4 ] || put "$file" <<< "$5"; code; state > "$TMP/before"
  run --measure; [ "$rc" = 0 ] && says "before the first excuse or \`--baseline\`: " && says "$cure" && ok "1 $name: --measure says the cure" || bad "1 $name, --measure"
  run --baseline; [ "$rc" = 2 ] && says "$cure" && says "nothing was written" && state | cmp -s - "$TMP/before" && ok "1 $name: --baseline refuses, and writes nothing" || bad "1 $name, --baseline"
  put "$file" <<< "$cured"; run --baseline; main; passes "1 $name: cured, it records and passes"
  ! says "\`ignore\` names" && ok "1 $name: the ignore it asked for gets no warning" || bad "1 $name, a warning"
  local n; n=$(marks); theirs; [ "$n" -gt 0 ] && [ "$(marks)" = "$n" ] && ok "1 $name: the repo's own --fix takes no marker away" || bad "1 $name, --fix"
}
each "a select of RUF" 'ruff.toml: it runs RUF100, so its `ruff check --fix` would delete the excuses of rules it does not run itself: add "RUF100" to its `lint.ignore`' \
  ruff.toml $'[lint]\nselect = ["RUF"]\nignore = ["RUF100"]' $'[lint]\nselect = ["RUF"]'
each "no select, in pyproject.toml" 'add "RUF100" to its `tool.ruff.lint.ignore`' \
  pyproject.toml $'[tool.ruff]\nline-length = 100\nlint.ignore = ["RUF100"]' $'[tool.ruff]\nline-length = 100'
each "an old top-level ignore" 'add "RUF100" to its `ignore`' ruff.toml 'ignore = ["E501", "RUF100"]' 'ignore = ["E501"]'
each "both forms of ignore, of which ruff reads one" 'add "RUF100" to its `lint.ignore`' ruff.toml $'ignore = ["E501"]\n[lint]\nignore = ["E402", "RUF100"]' $'ignore = ["E501"]\n[lint]\nignore = ["E402"]'
each "no ruff config" 'no ruff config, and ruff'"'"'s defaults run RUF100, so its `ruff check --fix` would delete the excuses of rules it does not run itself: write a `ruff.toml` at the root that holds `lint.ignore = ["RUF100"]`' \
  ruff.toml 'lint.ignore = ["RUF100"]'

# 2. a repo with no code: --baseline has nothing to lose; its first excuse fails the run until the cure
repo; rm "$R/ruff.toml"; run --measure; [ "$rc" = 0 ] && says "no code here that a set covers" && says 'holds `lint.ignore = ["RUF100"]`' && ok "2 with no code --measure says it too" || bad "2"
out=$(PATH="$TMP/none:$(dirname "$(command -v git)")" "$(command -v python3)" "$LINT" --repo "$R" --measure 2>&1); rc=$?
if PATH="$(dirname "$(command -v git)")" command -v ruff >/dev/null; then ok "2a (ruff is beside git here: not tried)"; else
  [ "$rc" = 0 ] && says "before the first Python file: ruff is not installed" && ok "2a with no ruff either, it says how to install it" || bad "2a"; fi
run --baseline; [ "$rc" = 0 ] && ok "2b --baseline does not refuse" || bad "2b"
main; put src/a.py <<< 'X = 1'; run --fix-stale; passes "2c a clean file passes"
paths() { { echo 'def f(x: int) -> int:  # noqa: C901 a table, read top to bottom'; for i in $(seq 1 11); do printf '    if x == %s:\n        return %s\n' "$i" "$i"; done; echo '    return 0'; } | put src/b.py; }
paths; fails "2d the first excuse with a reason fails, and is told the cure" "src/b.py:1 (C901): excused here, and unused to this repo's own ruff" 'lint.ignore = ["RUF100"]' "Have this repo's own ruff leave"
own | put ruff.toml; passes "2e cured, it passes"
theirs; grep -q 'noqa: C901 a table' "$R/src/b.py" && ok "2f and the repo's own --fix takes no such excuse away" || bad "2f"

# 3. what is asked of the repo's own ruff: a rule it checks more loosely, a stale excuse, a rule that is off here
printf 'fix = true\n[lint]\nselect = ["C901", "RUF100"]\nmccabe.max-complexity = 50\n' | put ruff.toml; state > "$TMP/before"
fails "3 a rule it checks more loosely fails too" "src/b.py:1 (C901)"
state | cmp -s - "$TMP/before" && ok "3a a config's fix = true changes no file in the asking" || bad "3a"
printf '[lint]\nselect = ["C901", "RUF100"]\n' | put ruff.toml; passes "3b one it checks alike passes"
put src/b.py <<< 'X = 1  # noqa: C901 a reason'; run; [ "$rc" = 1 ] && says "src/b.py:1:8: RUF100" && ! says "excused here" && ok "3c an excuse both call unused is stale, and no more" || bad "3c"
put src/b.py <<< 'print(1)  # noqa: T201 a reason'; passes "3d one for a rule outside the set is its author's"
conf 'tiers = "bug"'; put src/b.py <<< 'import os  # noqa: F401 a reason'; save x; g update-ref refs/remotes/origin/main HEAD; passes "3e and so is one for a tier that is off"
conf; printf '[lint]\nselect = ["C901", "RUF100"]\n' | put ruff.toml
conf 'tiers = "bug"'; put src/b.py <<< $'try:\n    X = 1\nexcept Exception:  # noqa\n    X = 2'; save x; g update-ref refs/remotes/origin/main HEAD
fails "3f a bare noqa in use here fails too, with the dead tier off" "src/b.py:3 (every rule): excused here"

conf; printf 'preview = true\n[lint]\nselect = ["F", "RUF100"]\n' | put ruff.toml; printf 'try:\n    X = 1\nexcept Exception:  # ruff: ignore[blind-except] why\n    X = 2\n' | put src/b.py; save x -m "Lint-change: a test"
fails "3g one that names its rule in words is named by its code (TD-505)" "src/b.py:3 (BLE001): excused here"
printf '# ruff: file-ignore[unused-import]\nX = 1\n' | put src/b.py; run
[ "$rc" = 1 ] && says "src/b.py:1:1: RUF100" && ! says "excused here" && ok "3h and one by name that both call unused is stale, and no more" || bad "3h"

# 4. the Python version is the one the repo's own ruff takes, from the pyproject.toml beside its config
alias() { put src/b.py <<< $'from typing import TypeAlias\n\nX: TypeAlias = int  # noqa: UP040 a reason'; printf '[project]\nname = "x"\nversion = "1"\nrequires-python = "%s"\n' "$1" | put pyproject.toml; }
repo; alias '>=3.12'; printf '[lint]\nselect = ["UP", "RUF100"]\n' | put ruff.toml; run --baseline; [ "$rc" = 0 ] || bad "4 --baseline"
main; passes "4 an excuse the repo's own ruff needs for its Python version is no false alarm"
repo; rm "$R/ruff.toml"; alias '>=3.6'; run --measure; says '`lint.ignore = ["RUF100"]` and `target-version = "py37"`' && ok "4a below the oldest Python ruff knows, the config to write names the version" || bad "4a"

repo 'tiers = "all"'; own 'include = ["*.py"]' | put ruff.toml; run --measure; [ "$rc" = 0 ] && says "no code here that a set covers" && ok "4b a ruff config with no Python beside it is measured, the format too" || bad "4b"
run --baseline; [ "$rc" = 0 ] && ok "4c and --baseline writes its record" || bad "4c"

repo; run --baseline; paths; printf 'lint.exclude = ["src/b.py"]\nlint.select = ["F", "RUF100"]\n' | put ruff.toml; main
passes "4d a file the repo's own lint.exclude names is not asked about"

# 5. a record already there is not kept either, where nothing new would be written
recorded; rm "$R/ruff.toml"; run --baseline; [ "$rc" = 2 ] && says "nothing was written" && ok "5 --baseline refuses over a record it would not change" || bad "5"
finish
