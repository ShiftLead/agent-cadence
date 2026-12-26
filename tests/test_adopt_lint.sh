#!/usr/bin/env bash
# `agent-cadence adopt` and the recommended lint set (TD-335, launcher/words.py): a repo with no code the set reads starts
# with its [lint] table live and an empty record; one with code has the table commented out, the measured tiers in it, and
# is told the counts and the next step; a docs/cadence.toml that exists gets none, and is told the table. Offline, with
# the real ruff: the "agent-cadence clone" is a clone of a bare origin built from this checkout, as in test_adopt.sh.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"
trap 'chmod -R u+w "$TMP" 2>/dev/null; rm -rf "$TMP"' EXIT   # the launcher's cached trees are read-only
export XDG_CACHE_HOME="$TMP/cache"
unset SHIFTLEAD_SESSION CADENCE_REPO_ROOT CADENCE_TEMP_ROOTS
ORIGIN="$TMP/origin.git"; CL="$TMP/dc-clone"
git init -q -b main "$TMP/build"
cp -r "$DC/launcher" "$DC/files" "$DC/sync.sh" "$TMP/build/"
git -C "$TMP/build" add -A && git -C "$TMP/build" commit -qm c1
git clone -q --bare "$TMP/build" "$ORIGIN"; git clone -q "$ORIGIN" "$CL"
adopt() { out=$(cd "$CL" && python3 "$DC/launcher/agent_cadence.py" -C "$CL" adopt "$R" 2>&1); rc=$?; }
new()   { n=$((n+1)); R="$TMP/r$n"; git init -q -b main "$R"; git -C "$R" config user.name t; }
toml()  { python3 -c 'import json, sys, tomllib; print(json.dumps(tomllib.load(open(sys.argv[1], "rb")).get("lint")))' "$R/docs/cadence.toml"; }
quiet() { ! says "The recommended lint rules"; }
LIVE='{"set": "2027-02", "tiers": "all", "type-checker": "on"}'
EMPTY=$'{\n  "tools": {}\n}'

# 1. no code: the table is live, the record is empty, and the cure of the repo's own RUF100 is said
new; adopt
[ "$rc" = 0 ] && [ "$(toml)" = "$LIVE" ] && ok "1 with no code the [lint] table is live" || bad "1"
is docs/lint-baseline.json "$EMPTY" "1a and the record is written, empty"
[ -s "$R/pyrightconfig.json" ] && says "wrote pyrightconfig.json, the type checker's config; its \`pythonVersion\` is " && ok "1a2 with the type checker's config, which it is told of" || bad "1a2"
says "seed  docs/lint-baseline.json" && says 'holds `lint.ignore = ["RUF100"]`' && says 'Write `precheck` there with the repo'"'"'s install and then `agent-cadence run lint.py &&` first' && ok "1b it is told what its ruff config needs, and its precheck" || bad "1b"
[ -z "$(git -C "$CL" status --porcelain --ignored)" ] && ok "1c nothing is left in the clone adopt runs from" || bad "1c"
newest=$(cd "$DC/files/scripts" && python3 -c 'import cadence_config as C; print(C.lint_generations()[-1])'); [ "$(python3 -c 'import sys, tomllib; print(tomllib.load(open(sys.argv[1], "rb"))["lint"]["set"])' "$DC/files/docs/cadence.toml")" = "$newest" ] \
  && ok "1d the seed names the newest set ($newest)" || bad "1d the seed's set is not the newest, $newest"
python3 "$DC/files/scripts/cadence_config.py" --check --repo "$R" >/dev/null 2>&1; rc=$?; [ "$rc" = 0 ] && ok "1e the settings pass their own check" || bad "1e"
main; run; [ "$rc" = 0 ] && ok "1f lint.py passes on it" || bad "1f"
. "$DC/tests/fixtures/lint_types.sh"   # basedpyright, for a repo that starts with it on
put src/a.py <<< '"""A module."""'; fails "1g its first Python file asks for --fix-stale" "names no version of ruff" "names no version of basedpyright" "lint.py --fix-stale"
run --fix-stale; passes "1h and then passes, with no trailer"
put src/a.py <<< $'"""A module."""\nimport os'; fails "1i its first fault fails" "F401"
put src/a.py <<< 'def f(x: int) -> int:  # noqa: C901 a reason
    return x'; run; [ "$rc" = 1 ] && ok "1j a stale excuse fails" || bad "1j"
before=$(cat "$R/docs/cadence.toml"); adopt; [ "$rc" = 0 ] && [ "$(cat "$R/docs/cadence.toml")" = "$before" ] && quiet && ok "1k adopted again, nothing changes and nothing is said of it" || bad "1k"

# 2. JavaScript alone: live too, and told that it is not covered
new; put web/a.js <<< 'let x = 1'; adopt
[ "$rc" = 0 ] && [ "$(toml)" = "$LIVE" ] && says "javascript: not measured: git tracks no ESLint config; an \`eslint.config.mjs\` turns it on" && ok "2 with JavaScript alone it is live, and told that ESLint will not run" || bad "2"
is docs/lint-baseline.json "$EMPTY" "2a with an empty record"

new; put web/a.js <<< 'let x = 1'; put web/eslint.config.mjs <<< 'export default [];'; put web/tsconfig.json <<< '{}'; g add -A; adopt
[ "$rc" = 0 ] && [ "$(toml)" = null ] && [ ! -e "$R/docs/lint-baseline.json" ] && says "lint.py --measure --repo-config" && ok "2b with an ESLint config it is commented out, and the command is told" || bad "2b"
says "run the repo's install, which brings its ESLint" && says "4. put the package's install and then" && says "(cd web && npx --no -- tsc --noEmit)" && ok "2c the steps put the install first, and the compiler's line is told" || bad "2c"

# 3. code: the table is commented out, its tiers those the measure recommends, and it can be taken as it says
new; code; put src/s.py <<< $'"""A module."""\n\nX = "%s" % 1'; put src/i.py <<< $'"""A module."""\n\nimport os'
printf 'line-length = 99\n[lint]\nselect = ["F"]\n[lint.per-file-ignores]\n"src/i.py" = ["F401"]\n' | put ruff.toml; export BASEDPYRIGHT_LOG="$TMP/log"; adopt; unset BASEDPYRIGHT_LOG
[ ! -e "$TMP/log" ] && ok "3g the measure runs no type checker, whose packages may not be installed" || bad "3g"
[ "$rc" = 0 ] && [ "$(toml)" = null ] && [ ! -e "$R/docs/lint-baseline.json" ] && ok "3 with code the table is not live, and no record is written" || bad "3"
grep -A3 '^# \[lint\]$' "$R/docs/cadence.toml" | cmp -s - <(printf '# [lint]\n# set = "2027-02"\n# tiers = "bug, dead, types, complexity"\n# type-checker = "off"\n') && ok "3a it is commented out, with the measured tiers" || bad "3a $(tail -12 "$R/docs/cadence.toml")"
says "python: what the set 2027-02 finds, by tier: bug 1, dead 1, types 7, complexity 0, style 1, format " && ok "3b the counts are told" || bad "3b"
says "turns off F401 in src/i.py" && says "turn each per-file ignore above into a drop" && says "3. agent-cadence run lint.py --baseline" && ok "3c and the per-file ignores to turn into drops, and the next step" || bad "3c"
before=$(cat "$R/docs/cadence.toml"); adopt; [ "$(cat "$R/docs/cadence.toml")" = "$before" ] && says "1. uncomment the [lint] table" && ! says "add this table" && ok "3f adopted again, it is still told to uncomment the table it has" || bad "3f"
main; sed -i '/^# \[lint\]$/,/^# type-checker/s/^# //' "$R/docs/cadence.toml"; printf '\n[lint.drop]\n"F401 @ src/i.py" = "a test"\n' >> "$R/docs/cadence.toml"; put ruff.toml <<< 'line-length = 99'; own | cat - "$R/ruff.toml" > "$TMP/c"; cp "$TMP/c" "$R/ruff.toml"
run --baseline; [ "$rc" = 0 ] && save x -m "Lint-change: a first record"; passes "3d the steps it gives take the set"
new; put src/a.py <<< '"""Clean."""'; own | put ruff.toml; adopt
grep -qx '# tiers = "bug, dead, types, complexity, style, format"' "$R/docs/cadence.toml" && grep -qx '# type-checker = "on"' "$R/docs/cadence.toml" && [ "$(toml)" = null ] && ok "3e a tier that finds nothing is among them, and the type checker is on where every function has its hints" || bad "3e"

# 4. what cannot be measured: the usual tiers, what stopped it, and the adoption goes on
new; code; put ruff.toml <<< 'line-length = '; adopt
[ "$rc" = 0 ] && [ "$(toml)" = null ] && grep -qx '# tiers = "bug, dead, types, complexity"' "$R/docs/cadence.toml" && says "could not be measured" && says "ruff.toml: " && [ -s "$AGENT_CADENCE_REG_DIR/repos.txt" ] \
  && ok "4 a ruff config that cannot be read stops nothing else, and is told" || bad "4"
fake '[ "$1" = --version ] && { echo "ruff 0.1.0"; exit 0; }'; new; code; PATH="$TMP/bin:$PATH" adopt
[ "$rc" = 0 ] && grep -qx '# tiers = "bug, dead, types, complexity"' "$R/docs/cadence.toml" && says "ruff 0.1.0 is older than" && says "pip install" && ok "4a so with a ruff too old, which gives the install line" || bad "4a"
out=$(cd "$DC" && python3 -c 'import sys; sys.path[:0] = ["launcher", "files/scripts"]; import lint, words; print(words.LINT_FALLBACK == ", ".join(lint.ALWAYS_ON))'); rc=$?
[ "$out" = True ] && ok "4b the usual tiers are lint.py's ALWAYS_ON" || bad "4b"

# 5. a docs/cadence.toml that exists is the repo's own
new; code; printf 'review-model = "haiku"\n' | put docs/cadence.toml; adopt
[ "$rc" = 0 ] && [ "$(toml)" = null ] && ! grep -q '\[lint\]' "$R/docs/cadence.toml" && ok "5 it gets no [lint], live or not" || bad "5"
says "add this table at the end of docs/cadence.toml" && says 'tiers = "bug, dead, types, complexity, style"' && says "by tier: bug 1" && ok "5a and is told the counts and the table" || bad "5a"
new; code; conf; adopt; [ "$rc" = 0 ] && quiet && [ ! -e "$R/docs/lint-baseline.json" ] && ok "5b one with a [lint] is asked nothing" || bad "5b"
out=$(cd "$DC" && python3 -c 'import sys; sys.path[:0] = ["launcher", "files/scripts"]; import lint, words
print(all(words.ESLINT_CONFIG_RE.fullmatch(p + n) for n in lint.ESLINT_CONFIGS for p in ("", "web/")), *(n for n in ("eslint.config.json", "my.eslint.config.js", "eslint.config.jsx", "eslintXconfig.js") if words.ESLINT_CONFIG_RE.fullmatch(n)))'); rc=$?
[ "$out" = True ] && ok "6 the launcher knows the ESLint configs lint.py reads" || bad "6"
finish
