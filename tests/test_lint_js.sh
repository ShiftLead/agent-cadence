#!/usr/bin/env bash
# lint.py over JavaScript and TypeScript (TD-334): its record, and both languages beside each other. test_lint_js_read.sh holds what is
# read and by what, test_lint_js_pr.sh what a pull request may not do, test_lint_js_measure.sh the measure and the clean-up, and
# test_lint_globs.sh the globs. The design is docs/plans/2026-12-24-javascript-and-typescript-lint.md, §1 to §3. Offline: ESLint's
# answers are the real one's, captured (tests/fixtures/eslint); tests/tools/test_lint_eslint_real.sh runs these cases on the real 9 and 10.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"
. "$DC/tests/fixtures/lint_eslint.sh"

# 1. a new fault fails and is taught, an old one is on record, and a count cannot tell which of three is new
js; cx one two | put web/src/a.ts; run
[ "$rc" = 1 ] && says "web/src/a.ts:1:8: complexity" && says "complexity — Split the function" && says "cure: move one step" && says "docs/lint-baseline.json: there is none" && ok "1 a complex function in TypeScript fails with its lead and cure" || bad "1"
run --baseline; [ "$rc" = 0 ] && says "recorded faults: 2 (complexity 2)" && says "lint.py --next" && ok "1a --baseline records it" || bad "1a"
record "$TWO" "1b as a count for the file and rule"
is docs/lint-baseline.json $'{\n  "tools": {\n    "eslint": "'"$EVER"$'"\n  }\n}' "1c and ESLint's version, with no ruff where there is no Python"
passes "1d and the old ones pass"; says "eslint $EVER)" && says "recorded faults: 2" && ok "1e the closing line counts them" || bad "1e"
main; run --baseline; [ -z "$(g status --porcelain)" ] && ok "1f run again it changes nothing" || bad "1f"
{ cx zero; cat "$R/web/src/a.ts"; } > "$TMP/a.ts"; cp "$TMP/a.ts" "$R/web/src/a.ts"
fails "1g a third fails, and all three are shown" "web/src/a.ts:1:8: complexity" "web/src/a.ts:14:8: complexity" "web/src/a.ts:27:8: complexity" "3 of complexity here and 2 on record, so not all are new" "failed: 1 to cure"
back; cx three >> "$R/web/src/a.ts"; run; [ "$(grep -m1 '^web/src/a.ts:' <<< "$out" | cut -d: -f2)" = 27 ] && ok "1h the one on a line the pull request added comes first" || bad "1h"
run --fix-stale; record "$TWO" "1i --fix-stale never raises a count"
back; cx one | put web/src/a.ts
fails "2 a cured one fails while it is on record" "docs/lint-suppressions.json holds faults that are cured" "complexity 2 on record and 1 here" 'Run `lint.py --fix-stale`'
run --fix-stale; [ "$rc" = 0 ] && says "taken away: complexity 1" && passes "2a until --fix-stale" || bad "2a"
says "recorded faults: 1 (1 fewer than the base)" && ok "2b which the line counts" || bad "2b"
echo 'export const x = 1;' | put web/src/a.ts; run --fix-stale; none "2c with the last one cured there is no record"; passes "2d and it passes"

# 6. a file that does not parse
old; { cx one two; echo 'let = = 2'; } | put web/src/a.ts; cx one | put web/src/c.ts
fails "6 a file that does not parse fails" "web/src/a.ts:27" "syntax Parsing error" "syntax — Make the file one that ESLint can parse"
! says "holds faults that are cured" && ok "6a and its counts are not compared" || bad "6a"
run --baseline; [ "$rc" = 2 ] && says "ESLint cannot parse it, which cannot be recorded" && ok "6b --baseline refuses" || bad "6b"
cx fresh | put web/src/b.ts; fails "6d a new fault is not called moved while a file with recorded ones does not parse" "web/src/b.ts:1:8: complexity"; ! says "records it again" && ok "6e (not said)" || bad "6e"; rm "$R/web/src/b.ts"
run --fix-stale; [ "$rc" = 0 ] || bad "6c"; record "$TWO" "6c and --fix-stale leaves its counts"

# 8. a checkout reached through a link, and a link to a file
old; ln -s "$R" "$TMP/link"; real=$R; R="$TMP/link"; passes "8 through a symbolic link the result is the same"; R=$real; ln -s a.ts "$R/web/src/link.ts"; passes "8a a link to a file is not counted twice"

# 9. a set with no file for JavaScript, and what a set's file may say
old; sed -i 's/2027-02/2027-01/' "$R/docs/cadence.toml"; export ESLINT_LOG="$TMP/log"
fails "9 under a set with no JavaScript the record left is stale" "this set has no rules for JavaScript, so none of this record is in force"; run --fix-stale; [ "$rc" = 0 ] || bad "9a"; none "9a --fix-stale deletes it"; [ ! -e "$TMP/log" ] && ok "9b and ESLint is not run" || bad "9b"; unset ESLINT_LOG
out=$(cd "$DC/files/scripts" && python3 - "$TMP" 2>&1 <<'Q'
import os, sys, cadence_config as C
real = C.lint_generation
print(real("2027-02")["python"] == real("2027-01")["python"], C.lint_checker("2027-02"))
C.LINT_DIR = os.path.join(sys.argv[1], "sets"); os.mkdir(C.LINT_DIR)
for name, text in {"2026-01": "generation = \"2026-01\"", "2026-02": 'same-as = "2026-01"', "2026-03": 'same-as = "2026-02"', "2026-04": 'same-as = "2025-01"', "2026-05": 'same-as = "2026-01"\nx = 1'}.items():
    open(f"{C.LINT_DIR}/python-{name}.toml", "w").write(text)
for name in ("2026-02", "2026-03", "2026-04", "2026-05"):
    try: print(real(name))
    except C.ConfigError as e: print(e)
Q
); rc=0; says "True True" && says "{'python': {'generation': '2026-01'}}" && says "whose file has no rules and names 2026-01: name that one" && says "names 2025-01, which has no file" && says "python-2026-05.toml: \`same-as\` names a generation (YYYY-MM), and is the one key" && ok "9c a same-as file gives the rules of the one it names, and a chain, a gap and a second key are refused" || bad "9c"

# 10. both languages in one repo, and --args
js; own | put ruff.toml; cx one | put web/src/a.js; put src/a.py <<< 'import os'; run --baseline; [ "$rc" = 0 ] && says "recorded faults: 2 (F401 1, complexity 1)" && passes "10 one run records both languages" || bad "10"
says "ruff $VER, eslint $EVER" && says "recorded faults: 2" && ok "10a and counts them as one" || bad "10a"
run --args; [ "$rc" = 0 ] && says "ruff check" && [[ "$(tail -1 <<< "$out")" == "(cd web && node_modules/.bin/eslint "*"--rule '{\"complexity\": [\"error\", 10]}'"*" -- eslint.config.mjs src/a.js)" ]] && ok "10b --args prints ESLint's command after ruff's" || bad "10b"

# 11. a repo with JavaScript alone needs no ruff
old; mkdir -p "$TMP/only"; for t in python3 git node env; do command -v "$t" >/dev/null && ln -s "$(command -v "$t")" "$TMP/only/$t"; done
alone() { out=$(PATH="$TMP/only" python3 "$LINT" --repo "$R" "$@" 2>&1); rc=$?; }
alone; [ "$rc" = 0 ] && says "recorded faults: 2 (as many as the base)" && ok "11 with no ruff installed its pull request passes" || bad "11"
alone --baseline; [ "$rc" = 0 ] && [ -z "$(g status --porcelain)" ] && ok "11a and --baseline works" || bad "11a"
finish
