#!/usr/bin/env bash
# lint.py and the type checker (TD-333): its record, what fails and is taught, a renamed file, and the tool itself. Beside this one,
# test_lint_types_config.sh, _pr.sh and _measure.sh hold the rest. The design is
# docs/plans/2026-12-17-recommended-lint-set-and-baseline.md, §3, §4 and §7. Offline: basedpyright's answers are the real one's, captured
# (tests/fixtures/checker); tests/tools/test_lint_types_real.sh runs these same cases on the real one.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"
. "$DC/tests/fixtures/lint_types.sh"

# 1. the baseline writes the config and the record, and what it leaves passes
repo; python; two; run
[ "$rc" = 1 ] && says 'there is no config for the type checker: `lint.py --baseline` writes pyrightconfig.json' && says "names no version" || says "docs/lint-baseline.json: there is none" && ok "1 with no config it fails, and names --baseline" || bad "1"
run --baseline
[ "$rc" = 0 ] && says "recorded faults: 2 (reportOptionalMemberAccess 1, reportReturnType 1)" && says "wrote pyrightconfig.json" && ok "1a the errors are recorded, and it says it wrote a config" || bad "1a"
is pyrightconfig.json '{
  "typeCheckingMode": "basic",
  "reportIgnoreCommentWithoutRule": "error",
  "reportUnnecessaryTypeIgnoreComment": "error"
}' "1b the config, its Python left to requires-python"
[ "$(rules)" = "$BOTH" ] && grep -q '"basedpyright": "1.40.2"' "$R/docs/lint-baseline.json" && ok "1c the record, and the version that made it" || bad "1c"
passes "1d what it left passes"; says "basedpyright 1.40.2" && says "recorded faults: 2" && ok "1e the closing line counts them" || bad "1e"
main; run --baseline; [ -z "$(g status --porcelain)" ] && ok "1f run again it changes nothing" || bad "1f"
repo; two; run --baseline
[ "$rc" = 0 ] && says "its \`pythonVersion\` is $(python3 -c 'import sys; print("%d.%d" % sys.version_info[:2])'), that of " && grep -q pythonVersion "$R/pyrightconfig.json" && ok "1g with no requires-python the interpreter's version is written, and said" || bad "1g"
repo; run --baseline; [ "$rc" = 0 ] && [ -s "$R/pyrightconfig.json" ] && [ ! -e "$R/docs/lint-types.json" ] && ok "1h with no Python the config is written, and no record" || bad "1h"
repo; python; put a.py <<< $'async def h() -> int:\n    return 1\n\n\ndef f() -> int:\n    return await h()'; run --baseline
[ "$rc" = 0 ] && [ "$(rules)" = "{'./a.py': [None]}" ] && says "no-rule 1" && ok "1i an error with no rule is recorded too" || bad "1i"
passes "1j and is excused"

# 2. a new error fails and is taught; a cured one fails until its record is gone
typed; printf '\n\ndef h(x: int) -> str:\n    return x\n\n\nh("a")\n[] + 1\n' >> "$R/src/a.py"
fails "2 a new error fails, and the recorded ones do not" 'src/a.py:13:12: reportReturnType' 'reportReturnType — Return what' 'src/a.py:16:3: reportArgumentType' 'was not looked at'
[ "$(grep -c '^report.* — ' <<< "$out")" = 3 ] && ! says "src/a.py:5:" && says "reportOperatorIssue, reportUnusedExpression — Make the type hint" && ok "2a rules with one text between them are taught once" || bad "2a"
run --fix-stale; [ "$rc" = 2 ] && says "cure the new type errors first" && [ "$(rules)" = "$BOTH" ] && ok "2b --fix-stale records no new one, and says to cure it first" || bad "2b"
back; put src/w.py <<< $'X = 1  # noqa: F401  [cadence-baseline: F401]\nY: int = "a"'; was=$(cat "$R/src/w.py"); run --fix-stale
[ "$rc" = 2 ] && says "cure the new type errors first" && says "nothing was written" && [ "$(cat "$R/src/w.py")" = "$was" ] && ok "2i refused, it leaves ruff's stale marker as it was too" || bad "2i"
back; swap src/a.py '"x"\n' '1\n'
for ci in "" true; do
  out=$(env -u CI ${ci:+CI=$ci} python3 "$LINT" --repo "$R" 2>&1); rc=$?
  [ "$rc" = 1 ] && says "docs/lint-types.json holds errors that are cured, or in a file no longer checked: reportReturnType 1" && says 'Run `lint.py --fix-stale`' && [ "$(rules)" = "$BOTH" ] \
    && ok "2c a cured error left in the record fails, CI ${ci:-unset}, and the record is as it was" || bad "2c CI=${ci:-unset}"
done
run --fix-stale; [ "$rc" = 0 ] && says "taken away: reportReturnType 1" && [ "$(rules)" = "{'./src/a.py': ['reportOptionalMemberAccess']}" ] && ok "2d --fix-stale takes it away" || bad "2d"
passes "2e and then it passes"; says "recorded faults: 1 (1 fewer than the base)" && ok "2f the line counts one fewer" || bad "2f"
put src/a.py <<< 'X = 1'; run --fix-stale; [ ! -e "$R/docs/lint-types.json" ] && ok "2g with the last one cured there is no record" || bad "2g"; passes "2h and it passes"

# 3. a renamed file
typed; g mv src/a.py src/b.py; fails "3 a renamed file fails" "src/b.py: it was src/a.py, and the 2 type errors recorded there" 'Run `lint.py --fix-renames`'
! says "src/b.py:5" && ok "3a its old errors are not shown as new" || bad "3a"
run --fix-renames; [ "$rc" = 0 ] && says "src/a.py -> src/b.py: 2 recorded" && passes "3b then its errors are excused under the new name" || bad "3b"
run --fix-renames; [ "$rc" = 0 ] && says "0 renamed file(s)" && passes "3c run again it changes nothing"
save "renamed"; g mv src/b.py src/c.py; fails "3d renamed again in the same pull request, it fails by the name on record" "src/c.py: it was src/b.py, and the 2 type errors recorded there"
run --fix-renames; [ "$rc" = 0 ] && says "src/b.py -> src/c.py: 2 recorded" && passes "3e and is followed again" || bad "3e"
repo; python; two; put src/z.py <<< $'import json\n\n\ndef names(path: str) -> list[int]:\n    return json.dumps(path)'; run --baseline; main; g mv src/a.py src/b.py; g mv src/z.py src/y.py
run --fix-renames; [ "$rc" = 0 ] && says "2 renamed file(s) followed" && passes "3f two renamed files are followed in one run" || bad "3f"
save "renamed"; g mv src/b.py src/c.py; g mv src/y.py src/x.py; run --fix-renames; says "src/b.py -> src/c.py: 2 recorded" && says "src/y.py -> src/x.py: 1 recorded" && passes "3g and both again, each with its own errors" || bad "3g"

# 4. off again: the whole record is stale, and the checker is not run
typed; sed -i 's/^type-checker.*/type-checker = "off"/' "$R/docs/cadence.toml"; mkdir -p "$TMP/none"; printf '#!/bin/sh\nexit 9\n' > "$TMP/none/basedpyright"; chmod +x "$TMP/none/basedpyright"
was=$PATH; PATH="$TMP/none:$PATH"
fails "4 turned off, its record is stale and the change needs the trailer" "the type checker is off, so none of this record is in force" "turns the type checker off"
run --fix-stale; [ "$rc" = 0 ] && [ ! -e "$R/docs/lint-types.json" ] && ! grep -q basedpyright "$R/docs/lint-baseline.json" && ok "4a --fix-stale deletes it, and runs no checker" || bad "4a"
PATH=$was

# 5. the tool: missing, too old, or another than the record's
typed; tool() { mkdir -p "$TMP/old"; printf '#!/bin/sh\necho "basedpyright %s"\n' "$1" > "$TMP/old/basedpyright"; chmod +x "$TMP/old/basedpyright"; }
tool 1.2.3; PATH="$TMP/old:$PATH" unchecked "5 one too old" "basedpyright 1.2.3 is older than 1.40.2" "pip install 'basedpyright>=1.40.2'"
mkdir "$TMP/only"; ln -s "$(command -v ruff)" "$TMP/only/ruff"; out=$(PATH="$TMP/only:/usr/bin:/bin" python3 "$LINT" --repo "$R" 2>&1); rc=$?
[ "$rc" = 2 ] && says "basedpyright is not installed, or not on PATH: pip install" && ok "5a one missing" || bad "5a"
sed -i 's/1\.40\.2/1.40.9/' "$R/docs/lint-baseline.json"; run --fix-stale; [ "$rc" = 2 ] && says "made with basedpyright 1.40.9" && ok "5b --fix-stale refuses under another version" || bad "5b"
run; says "docs/lint-baseline.json: basedpyright moves from 1.40.2 to 1.40.9" && says "this is basedpyright 1.40.2, and this repo's record was made with basedpyright 1.40.9" && ok "5c and a run that fails says so first" || bad "5c"
typed; python3 - "$R/docs/lint-baseline.json" <<< 'import json, sys; p = sys.argv[1]; d = json.load(open(p)); del d["tools"]["basedpyright"]; json.dump(d, open(p, "w"))'
fails "5d a record that names no version of it" "names no version of basedpyright"
run --fix-stale; [ "$rc" = 0 ] && passes "5e which --fix-stale adds" || bad "5e"
put docs/lint-types.json <<< '{"files": 3}'; unchecked "5f a record that cannot be read" "docs/lint-types.json cannot be read"
finish
