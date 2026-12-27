#!/usr/bin/env bash
# lint.py --measure and --next over JavaScript and TypeScript (TD-334): what is counted and when ESLint may run, the line for the repo's
# own compiler, and the clean-up's pieces. The design is docs/plans/2026-12-24-javascript-and-typescript-lint.md, §5 and §6. Offline, as
# test_lint_js.sh is.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"
. "$DC/tests/fixtures/lint_eslint.sh"
export ESLINT_LOG="$TMP/log"

# 1. without --repo-config no code of the repo's is run
old 'tiers = "bug, dead, types, complexity"'; rm -f "$ESLINT_LOG"; cx three >> "$R/web/src/a.ts"; { cx four; echo 'nowhere();'; } | put web/src/b.js; state > "$TMP/before"; j
[ "$rc" = 0 ] && [ ! -e "$ESLINT_LOG" ] && ok "1 --measure runs no ESLint" || bad "1"
got "1a both languages are not measured, and why names the flag" '[[k, v["measured"], "--repo-config" in v["why"]] for k, v in d["languages"].items()]' '[["javascript", false, true], ["typescript", false, true]]'
got "1b and no tier is recommended for finding nothing" 'rec["tiers"]' '["bug", "dead", "types", "complexity"]'
j --repo-config; JS='d["languages"]["javascript"]'; TS='d["languages"]["typescript"]'
got "1c with it each is, by its files' endings" "[[t, v[\"new\"], v[\"recorded\"]] for l in ($JS, $TS) for t, v in l[\"tiers\"].items()]" \
  '[["bug", 1, 0], ["dead", 0, 0], ["complexity", 1, 0], ["style", 0, 0], ["bug", 0, 0], ["dead", 0, 0], ["complexity", 1, 2], ["style", 0, 0]]'
got "1d its files, and ESLint's version" "[$TS[\"files\"], list(d[\"tools\"]), d[\"schema\"]]" '[[{"path": "web/src/a.ts", "tier": "complexity", "new": 1, "recorded": 2}], ["eslint"], 1]'
got "1e the tiers that find nothing" 'rec["tiers"]' '["bug", "dead", "types", "complexity", "style", "format"]'
got "1f the pieces" '[[e["tier"], e["count"], e["paths"]] for e in rec["entries"]]' '[["bug", 1, ["web/src/b.js"]], ["complexity", 4, ["web/src/a.ts", "web/src/b.js"]]]'
run --measure --repo-config; says "typescript " && row complexity 1 2 && row no-undef 1 0 && ! says "typed share" && ok "1g and in text" || bad "1g"
state | cmp -s - "$TMP/before" && ok "1h no file is changed" || bad "1h"
cx five | put top.js; j --repo-config; says "1 JavaScript and TypeScript file(s) not read: 1 outside web" || bad "1i"; got "1i a file ESLint did not read" 'rec["tiers"]' '["bug", "dead", "types", "complexity"]'
rm "$R/top.js"; own | put ruff.toml; put src/a.py <<< '"""A module."""'; rm "$R/web/node_modules"; j --repo-config
got "1j with no ESLint installed the rest is measured" "[d[\"languages\"][\"python\"][\"measured\"], $JS[\"measured\"], \"after the install\" in $JS[\"why\"]]" '[true, false, true]'
g rm -q --cached web/eslint.config.mjs; rm "$R/web/eslint.config.mjs"; j --repo-config; got "1k with no config" "$JS[\"why\"]" '"git tracks no ESLint config; an `eslint.config.mjs` turns it on"'
j --set 2027-01; got "1l under a set with no file for it" "[$JS[\"why\"], \"style\" in rec[\"tiers\"]]" '["the set 2027-01 has no file for it", true]'

# 2. the repo's own compiler
js; echo 'export const x = 1;' | put web/src/a.ts; echo '{"include": ["src"]}' | put web/tsconfig.json; printf '{ // these\n "files": [], "references": [{"path": "./web"},] }' | put tsconfig.json; g add -A; run --measure
says 'web/tsconfig.json: `lint.py` checks no types here. In `precheck`, after the install: `(cd web && npx --no -- tsc --noEmit)`' && ok "2 a tsconfig.json has its tsc line" || bad "2"
says 'after the install: `npx --no -- tsc -b`; it only names other projects, so `-b` builds those, and writes its output' && ok "2a one that only names others has the -b form" || bad "2a"
conf 'skip = ["web", "tsconfig.json"]'; run --measure; ! says "tsc" && ok "2b and one in skip none" || bad "2b"

# 3. the clean-up: a piece holds one tool's faults, ruff's of a step first
js 'tiers = "all"'; own | put ruff.toml; put src/a.py <<< $'"""A module."""\n\nimport os'; { cx one; echo 'const unused = 1;'; } | put web/src/a.js; cx two | put web/src/b.ts; run --baseline; [ "$rc" = 0 ] || bad "3 --baseline"; main; rm -f "$ESLINT_LOG"
run --next --check; [ "$rc" = 1 ] && says "recorded faults: 4" && [ ! -e "$ESLINT_LOG" ] && ok "3 --check counts them, and runs no ESLint" || bad "3"
run --next; [ "$rc" = 0 ] && says "recorded faults: 4 (dead 2, complexity 2)" && says "the next piece, dead: Cure 1 dead or stale line in one file of src" && says "src/a.py: F401 1" && ! says "no-unused-vars" && ok "3a ruff's come first, alone" || bad "3a"
put src/a.py <<< '"""A module."""'; run --fix-stale; run --next
says "the next piece, dead: Cure 1 dead or stale line in one file of src" || says "in one file of web/src" && says "\`web/src/a.js\`: no-unused-vars on line 14" && says "Take away the name that nothing uses. Cure: delete it" && ok "3b then ESLint's, with their lines and cure" || bad "3b"
says "recorded in docs/lint-suppressions.json" && says '`// eslint-disable-next-line <rule> -- <why>` above it' && says "cured ones out of the record" && ! says "type hints" && ok "3c and the entry's words are ESLint's" || bad "3c"
cx one | put web/src/a.js; run --next; [ "$rc" = 2 ] && says "docs/lint-suppressions.json holds faults that are cured" && ok "3d a cured one stops it" || bad "3d"
run --fix-stale; run --next; says "the next piece, complexity: Cure 2 functions that do too much in 2 files of" && says "web/src/a.js" && says "\`web/src/b.ts\`: complexity on line 1" && ok "3e both languages are in one piece" || bad "3e"
rm "$R/web/node_modules"; run --next --check; [ "$rc" = 1 ] && says "recorded faults: 2" && ok "3f --check needs no install" || bad "3f"
finish
