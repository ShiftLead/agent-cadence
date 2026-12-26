#!/usr/bin/env bash
# lint.py over JavaScript and TypeScript (TD-334): which files, rules and options count, one ESLint config or none, and what cannot be
# checked. The design is docs/plans/2026-12-24-javascript-and-typescript-lint.md, §1 and §2. Offline, as test_lint_js.sh is.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"
. "$DC/tests/fixtures/lint_eslint.sh"

# 3. the languages: what the compiler says of a type is not asked, and the config's options and its own rules decide nothing
js; echo 'export const y: Foo = { a: 1 }; type T = { b: string }; export function f(a: T, b: number) { return y; }' | put 'web/src/[id].ts'
printf 'export function g(x) { return x != null; }\n' | put web/src/ok.js; run --baseline; none "3 a type's name is no no-undef, an unused argument there is not asked, x != null passes, and a name with brackets is read"
printf 'try { nowhere(); } catch {}\ndebugger;\nif (1 == nowhere.b) { nowhere(); }\nconst z = 1;\n' | put web/src/b.js
run; [ "$rc" = 1 ] && says "web/src/b.js:1:7: no-undef" && says "no-undef — Name the variable" && ok "3a an unknown name in a .js file is" || bad "3a"
says "web/src/b.js:1:26: no-empty" && ok "3b the config's allowEmptyCatch does not quiet no-empty" || bad "3b"
says "no-debugger — Correct the likely mistake" && says "https://eslint.org/docs/latest/rules/<rule>" && ok "3c a rule the config turns off is on, and shares a text" || bad "3c"
says "eqeqeq — Compare with" && says "no-unused-vars — Take away" && ok "3d a style and a dead one" || bad "3d"
conf '[lint.drop]' '"no-undef" = "a test"' '"no-debugger @ web/src/*.js" = "a test"' '"no-empty @ other/**" = "a test"'; run; ! says ": no-undef" && ! says "no-debugger" && says "no-empty" && ok "3e a drop, and one with a glob that covers it" || bad "3e"
conf 'tiers = "bug"'; run; says "no-undef" && ! says "no-empty" && ! says "eqeqeq" && ok "3f the tiers that are on" || bad "3f"
conf 'tiers = "types"'; run; says "JavaScript and TypeScript file(s) not read: no rule of the set for it is on" && ok "3g with none of its tiers on ESLint is not run" || bad "3g"
js '[lint.drop]' '"no-undef" = "a test"'; cx one | put web/tests/a.js; cx two | put web/src/a.test.ts; echo 'nowhere();' | put web/src/a.js; conf 'exempt = ["web/tests/**", "**/*.test.ts"]' '[lint.drop]' '"no-undef" = "a test"'
run --baseline; none "3h a dropped rule's faults and an exempt file's are in no record"; passes "3i and none is asked"

export ESLINT_USE_FLAT_CONFIG=false; js; cx one | put web/src/a.js; run --baseline; unset ESLINT_USE_FLAT_CONFIG; [ "$rc" = 0 ] && says "complexity 1" && ok "3j a variable that turns this kind of config off is not passed on" || bad "3j"
cx two | put web/lib/node_modules/x/i.js; g add -f web/lib; run; [ "$rc" = 0 ] && ! says "not read" && ok "3k a node_modules that git tracks is not read" || bad "3k"

# 4. the repo's own ESLint says the same before and after
js; { cx one; echo 'debugger;'; echo 'if (y) {}'; } | put web/src/a.js
own_run() { (cd "$R/web" && node_modules/.bin/eslint --format json .) | python3 -c 'import json, sys; print([[m["ruleId"], m["line"]] for r in json.load(sys.stdin) for m in r["messages"]])'; }
was=$(own_run); run --baseline; [ "$rc" = 0 ] && [ -s "$R/docs/lint-suppressions.json" ] && [ "$(own_run)" = "$was" ] && ok "4 the repo's own eslint gives one answer before and after --baseline ($was)" || bad "4"

# 5. what cannot be checked
old; was=$(cat "$R/docs/lint-suppressions.json" "$R/docs/lint-baseline.json"); same() { [ "$(cat "$R/docs/lint-suppressions.json" "$R/docs/lint-baseline.json")" = "$was" ]; }
put src/p.py <<< 'X = 1  # noqa: F401  [cadence-baseline: F401]'; py=$(cat "$R/src/p.py")
stays() { local w="$1" m="$2" how; unchecked "$m" "$w"; for how in --baseline --fix-stale; do run $how; [ "$rc" = 2 ] && says "nothing was written" && same && [ "$(cat "$R/src/p.py")" = "$py" ] && ok "$m: $how writes nothing, Python's neither" || bad "$m: $how"; done; }
own | put ruff.toml
echo 'import "./gone.mjs"; export default [];' | put web/eslint.config.mjs; stays "ESLint failed (exit 2)" "5 a config that does not load"; config
rm "$R/web/node_modules"; stays "run \`lint.py\` after the install" "5a no node_modules"; says "node_modules/.bin/eslint" && ok "5b which names what is missing" || bad "5b"
mkdir -p "$R/node_modules/.bin"; printf '#!/bin/sh\necho v9.1.0\n' > "$R/node_modules/.bin/eslint"; chmod +x "$R/node_modules/.bin/eslint"; stays "eslint 9.1.0 is older than 9.39.4" "5c one too old, found in the folder above"
printf '#!/bin/sh\n[ "$1" = --version ] && echo v9.39.9 || echo surely\n' > "$R/node_modules/.bin/eslint"; unchecked "5d an answer that is no JSON" "ESLint failed" "surely"
sed -i "s/$EVER/9.39.8/" "$R/docs/lint-baseline.json"; run --fix-stale; [ "$rc" = 2 ] && says "made with eslint 9.39.8" && says "npm install --save-dev --save-exact eslint@9.39.8" && ok "5e --fix-stale refuses under another version" || bad "5e"
js; echo 'export const x = 1;' | put web/src/a.js; repo_tools() { put docs/lint-baseline.json <<< '{"tools": {}}'; }; repo_tools; fails "5f a record that names no version of it" "names no version of eslint: \`lint.py --fix-stale\` adds it where the JavaScript here is new"
run --fix-stale; [ "$rc" = 0 ] && passes "5g which --fix-stale adds" || bad "5g"
put docs/lint-suppressions.json <<< $'<<<<<<< a'; unchecked "5h a record that cannot be read" "docs/lint-suppressions.json cannot be read" "or \`--baseline\` where this branch moved code"

# 7. one config, two, or none
js; cx one | put web/src/a.js; cx two | put top.js; cx three | put web/ignored/i.js; echo 'x' | put web/node.cts; run --baseline
passes "7 with one config the rest is counted as not read"; says "3 JavaScript and TypeScript file(s) not read: 1 outside web, its config's folder, 2 that web/eslint.config.mjs leaves out" && ok "7a and says why" || bad "7a"
config app; g add -A; fails "7b two configs fail by name" "app/eslint.config.mjs, web/eslint.config.mjs: more than one ESLint config" "Keep one ESLint config"
run --baseline; [ "$rc" = 2 ] && says "more than one ESLint config" && ok "7c --baseline refuses" || bad "7c"
conf 'skip = ["app"]'; passes "7d one of them in skip passes"
conf 'skip = ["app", "*.js", "*.cts", "*.mjs"]'; rm -rf "$R/web/node_modules" "$R/docs/lint-suppressions.json"; passes "7e with every file in skip ESLint is not looked for"
js; rm "$R/web/eslint.config.mjs"; cx one | put web/src/a.js; cx one | put b.ts; passes "7f with no config it passes"; says "2 JavaScript and TypeScript file(s) not read: git tracks no ESLint config; an \`eslint.config.mjs\` turns it on" && ok "7g and says how many were not read" || bad "7g"
old; rm "$R/web/eslint.config.mjs" "$R/web/node_modules"; fails "7h a record left with no config fails" "docs/lint-suppressions.json: ESLint is not run (git tracks no ESLint config" "none of this record is in force"
run --next; [ "$rc" = 2 ] && says "ESLint is not run here, so none of this record is in force" && ok "7m and --next cuts nothing from it" || bad "7m"
run --fix-stale; [ "$rc" = 0 ] || bad "7i"; none "7i --fix-stale deletes it with no ESLint installed"; ! grep -q eslint "$R/docs/lint-baseline.json" && ok "7j and the version" || bad "7j"
js 'skip = ["web/src/eslint.config.mjs"]'; cx one | put web/src/a.js; echo 'export default [{ ignores: ["**"] }];' | put web/src/eslint.config.mjs; g add -A; run --baseline
passes "7k a second config that skip leaves out alone decides nothing for the files beside it"; says "recorded faults: 1" && ok "7l which are read by the other" || bad "7l"
finish
