#!/usr/bin/env bash
# The type checker in lint.py --measure, --next and --args (TD-333; see test_lint_types.sh). Offline.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"
. "$DC/tests/fixtures/lint_types.sh"

# 1. a repo with a record: the counts, and the record as it was
typed; swap src/a.py '"x"\n' '1\n'; printf '\n\ndef h(x: int) -> str:\n    return x\n' >> "$R/src/a.py"; state > "$TMP/before"
run --measure; [ "$rc" = 0 ] && row checker 1 1 && says "reportReturnType" && says "basedpyright 1.40.2" && ok "1 new and recorded, by rule" || bad "1"
state | cmp -s - "$TMP/before" && ok "1a the record holds a cured error still, and nothing else changed" || bad "1a"
j; got "1b in the JSON" 'py["checker"]' '{"new": 1, "recorded": 1, "rules": {"reportOptionalMemberAccess": {"new": 0, "recorded": 1}, "reportReturnType": {"new": 1, "recorded": 0}}}'
got "1c its files and its tool" '[[r for r in py["files"] if r["tier"] == "checker"], list(d["tools"]), d["schema"]]' '[[{"path": "src/a.py", "tier": "checker", "new": 1, "recorded": 1}], ["ruff", "basedpyright"], 1]'
got "1d its step, after the hints" '[rec["type_checker"], [(e["tier"], e["title"], e["priority"]) for e in rec["entries"] if e["tier"] == "checker"]]' '["on", [["checker", "Cure 2 type errors in one file of src", "Low"]]]'
j --no-checker; got "1e --no-checker leaves it out, and still advises" '["checker" in py, list(d["tools"]), rec["type_checker"]]' '[false, ["ruff"], "on"]'
j --set 2026-12; got "1f a set with no checker counts none, and advises none" '["checker" in py, rec["type_checker"]]' '[false, "off"]'

# 2. a repo that has taken nothing: no file written, none of its Python run, and the count --baseline then records
repo; rm -r "$R/docs"; python
put pkg/__init__.py <<< $'def f(x: int) -> int:\n    return x'; put src/lib/__init__.py <<< $'def g(x: int) -> int:\n    return x'
put tests/test_a.py <<< $'from lib import g\nfrom pkg import f\n\nf("x")\ng("y")\n'
site="$R/.venv/lib/python3.12/site-packages"; mkdir -p "$R/.venv/bin" "$site"; echo .venv > "$R/.gitignore"; echo 'V: int = 1' > "$site/onlyvenv.py"
printf '#!/bin/sh\necho ran >> "%s/ran"\nexec "%s" "$@"\n' "$TMP" "$(command -v python3)" > "$R/.venv/bin/python"; chmod +x "$R/.venv/bin/python"
state > "$TMP/before"; j; got "2 it counts what is there" 'py["checker"]' '{"new": 2, "recorded": 0, "rules": {"reportArgumentType": {"new": 2, "recorded": 0}}}'
state | cmp -s - "$TMP/before" && [ ! -e "$TMP/ran" ] && ok "2a and writes nothing, and does not run the repo's own Python" || bad "2a"
conf; run --baseline; [ "$rc" = 0 ] && says "recorded faults: 2 (reportArgumentType 2)" && ok "2b which is what --baseline records" || bad "2b"

# 3. a module that only the repo's .venv has
put tests/test_b.py <<< $'import onlyvenv\n\nx: str = onlyvenv.V'; rm -f "$TMP/ran"
run --measure; says "1 import(s) were not found" && says "does not have onlyvenv (tests/test_b.py:1)" && says "\`--repo-config\` reads the repo's own" && [ ! -e "$TMP/ran" ] && ok "3 it is named, and not counted" || bad "3"
if [ -n "${LINT_TYPES_REAL:-}" ]; then   # the real one asks that Python where its packages are, so it must be a real environment
  rm -rf "$R/.venv"; python3 -m venv --without-pip "$R/.venv"; site=$(echo "$R"/.venv/lib/python3*/site-packages); echo 'V: int = 1' > "$site/onlyvenv.py"
fi
run --measure --repo-config; row reportAssignmentType 1 0 && ! says "not found" && ok "3a --repo-config finds it" || bad "3a"

# 4. what cannot run, or be judged by, is left out with a remark
typed; cfg ', "reportMissingImports": false'; run --measure; [ "$rc" = 0 ] && says "the type checker was left out: pyrightconfig.json: take \`reportMissingImports\` out" && ! says "checker  " && ok "4 a config with a line too many" || bad "4"
back; mkdir -p "$TMP/old"; printf '#!/bin/sh\necho "basedpyright 1.2.3"\n' > "$TMP/old/basedpyright"; chmod +x "$TMP/old/basedpyright"
PATH="$TMP/old:$PATH" run --measure; [ "$rc" = 0 ] && says "the type checker was left out: basedpyright 1.2.3 is older" && ok "4a one too old" || bad "4a"

# 5. off below 80% of functions with every hint, and offered
repo; rm -r "$R/docs"; python; printf 'def f(x: int) -> int:\n    return x\n\n\ndef g(x):\n    return x\n' | put a.py; put b.py <<< 'X: int = "a"'
j; got "5 below 80% it is off, its errors one entry" '[rec["type_checker"], rec["entries"][-3 if len(rec["entries"]) > 3 else 0]["tier"], [e["title"] for e in rec["entries"] if e["tier"] == "checker"]]' '["off", "types", ["Turn the type checker on, and record its 1 type error"]]'
says "the type checker is offered, and off: fewer than 80%" && ok "5a and says why" || bad "5a"
for i in 1 2 3; do printf '\n\ndef h%s(x: int) -> int:\n    return x\n' "$i" >> "$R/a.py"; done; j; got "5b at 80% it is on" '[py["typed_share"], rec["type_checker"]]' '[{"typed": 4, "total": 5}, "on"]'
repo; python; printf 'def g(x):\n    return x\n' | put a.py; run --baseline; j; got "5c and where it is on already it stays" '[py["typed_share"], rec["type_checker"]]' '[{"typed": 0, "total": 1}, "on"]'

# 6. the clean-up
typed; run --next; [ "$rc" = 0 ] && says "recorded faults: 2 (checker 2)" && says "the next piece, checker: Cure 2 type errors in one file of src" && says "reportOptionalMemberAccess on line 5; reportReturnType on line 9" \
  && says "write \`# pyright: ignore[<rule>] <why>\` there" && says "Handle the case where the value is \`None\`" && ok "6 --next cuts the piece, its lines from a run" || bad "6"
export BASEDPYRIGHT_LOG="$TMP/log"; run --next --check; [ "$rc" = 1 ] && says "recorded faults: 2" && says "Cure 2 type errors in one file of src" && [ ! -e "$TMP/log" ] && ok "6a --check reads the record alone" || bad "6a"; unset BASEDPYRIGHT_LOG
swap src/a.py '"x"\n' '1\n'; run --next; [ "$rc" = 2 ] && says "holds errors that are cured" && says "lint.py --fix-stale" && ok "6b a cured one stops it" || bad "6b"
back; put src/n.py <<< 'import nothere'; run --next; [ "$rc" = 2 ] && says "does not have nothere (src/n.py:1)" && ok "6c so does an import that is not found" || bad "6c"
back; sed -i 's/^type-checker.*/type-checker = "off"/' "$R/docs/cadence.toml"; run --next; [ "$rc" = 2 ] && says "the type checker is off, so none of this record is in force" && ok "6d and a record with the checker off" || bad "6d"

# 7. --args
back; run --args; [ "$rc" = 0 ] && says "basedpyright --baselinefile docs/lint-types.json --baselinemode=lock --threads" && says " src/a.py" && ok "7 --args prints its command, which leaves the record alone" || bad "7"
finish
