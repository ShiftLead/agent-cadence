#!/usr/bin/env bash
# What a pull request may not do with JavaScript and TypeScript (TD-334): lint.py against the merge-base. The design is
# docs/plans/2026-12-24-javascript-and-typescript-lint.md, §3 and §4. Offline, as test_lint_js.sh is.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"
. "$DC/tests/fixtures/lint_eslint.sh"

# 1. moved code is recorded again with no trailer; more of it is not
old; g mv web/src/a.ts web/src/b.ts; fails "1 a renamed file fails, naming --baseline" "web/src/b.ts:1:8: complexity" "no more of complexity than the merge-base recorded" '`lint.py --baseline` records it again, with no trailer'
run --baseline; [ "$rc" = 0 ] && passes "1a after which it passes"; says "recorded faults: 2 (as many as the base)" && ok "1b with as many on record" || bad "1b"
old; cx one | put web/src/a.ts; cx two | put web/src/b.ts; fails "1c so with a function moved to another file" "web/src/b.ts:1:8: complexity" "records it again, with no trailer"
run --baseline; [ "$rc" = 0 ] && passes "1d and after --baseline it passes"
old; cx fresh | put web/src/b.ts; fails "1e a new one is not called moved" "web/src/b.ts:1:8: complexity"; ! says "records it again" && ok "1f (not said)" || bad "1f"
run --baseline; fails "1g a record that grows fails without the trailer" "complexity: 3 recorded here, and 2 at the merge-base; among web/src/b.ts"
save x -m "Lint-change: a test"; export CADENCE_PRECHECK_NOTE="$TMP/note"; passes "1h and passes with it"; [ "$(cat "$TMP/note")" = "lint-change +1 -0 fn 0" ] && ok "1i the status shows the count" || bad "1i"; unset CADENCE_PRECHECK_NOTE
old; g checkout -q main; put docs/lint-suppressions.json <<< '{'; save bad; g update-ref refs/remotes/origin/main HEAD; g checkout -q -B topic; put docs/lint-suppressions.json <<< "$TWO"
fails "1j a merge-base's record that cannot be read counts as empty, and is said" "the merge-base's docs/lint-suppressions.json cannot be read"

# 2. the config taken away
old; rm -r "$R/web/eslint.config.mjs"; run --fix-stale; fails "2 the config taken away needs the trailer" "web/eslint.config.mjs: the merge-base has this ESLint config, and there is none in its folder or above it now"
save x -m "Lint-change: a test"; passes "2a and passes with it"
old; mkdir -p "$R/web/src"; g mv web/eslint.config.mjs web/src/eslint.config.mjs; fails "2b so does one moved to a folder below" "web/eslint.config.mjs: the merge-base has this ESLint config"
old; g mv web/eslint.config.mjs eslint.config.mjs; ln -s "$MODULES" "$R/node_modules"; passes "2c one moved above does not"
js; echo 'export const x = 1;' | put web/src/a.js; sed -i 's/2027-02/2027-01/' "$R/docs/cadence.toml"; run --baseline; main; rm "$R/web/eslint.config.mjs"; passes "2d nor under a set with no file for JavaScript"
old; conf 'skip = ["web"]'; run --fix-stale; fails "2e one that skip now covers does" "skip gains" "web/eslint.config.mjs: the merge-base has this ESLint config"

# 3. a comment to ESLint gives its reason
js; { echo '// eslint-disable-next-line complexity'; cx one; } | put web/src/old.js; run --baseline; main; passes "3 what the merge-base holds is not asked"
asks() { local name="$1" want="$2" text="$3"; printf '%s\n' "$text" | put web/src/n.js; run --baseline; run; if [ "$want" = pass ]; then [ "$rc" = 0 ]; else [ "$rc" = 1 ] && says "$want" && says "say why after \`--\`"; fi && ok "$name" || bad "$name"; }
C=$(cx one)
asks "3a a next-line with no reason" "it gives no reason after" "// eslint-disable-next-line complexity"$'\n'"$C"
asks "3b with one" pass "// eslint-disable-next-line complexity -- a flat list"$'\n'"$C"
asks "3c a whole file, with no rule" "it names no rule" '/* eslint-disable */'
asks "3d and with a reason alone" "it names no rule" '/* eslint-disable -- because */'
asks "3e a rule set in the file" "it gives no reason after" $'/* eslint no-empty: off */\nexport const x = 1;'
asks "3f with a reason" pass $'/* eslint no-empty: off -- a test */\nexport const x = 1;'
asks "3g a rule of the repo's own" "it gives no reason after" $'export const x = 1; // eslint-disable-line some/rule'
asks "3h one over several lines, reason and all" "it runs over several lines" $'/* eslint-disable\n   no-empty -- a test */\nexport const x = 1;'
asks "3i a reason of no words" "it gives no reason after" $'// eslint-disable-next-line no-empty -- .\nexport const x = 1;'
asks "3p a comma in place of a rule" "it names no rule" "// eslint-disable-next-line , -- why"$'\n'"$C"
out=$(cd "$DC/files/scripts" && python3 -c 'import lint; print(*(w for t in ("\f", "\u00a0", ",\f,") for _, _, w in lint.comment_faults(f"/* eslint-disable {t} -- why */")), sep="|")'); rc=$?
[ "$out" = "it names no rule|it names no rule|it names no rule" ] && ok "3r any other blank in place of a rule" || bad "3r"
asks "3q one behind a string that holds another" "it names no rule" $'export const s = "// eslint-disable-line a -- b"; /* eslint-disable */'
asks "3j eslint-enable, a global and a word that only opens so" pass $'/* eslint-enable */\n/* global zzz */\nzzz();\n// eslint-disabled things\nexport const x = 1;'
rm "$R/web/src/n.js"; { echo 'export const top = 1;'; echo; sed 's/^/  /' "$R/web/src/old.js"; } | put web/src/new.js; g rm -q --cached web/src/old.js; rm "$R/web/src/old.js"
passes "3k a line that was moved and indented is not asked"
{ cat "$R/web/src/new.js"; echo '// eslint-disable-next-line complexity'; cx two; } > "$TMP/n"; cp "$TMP/n" "$R/web/src/new.js"; run
[ "$rc" = 1 ] && [ "$(grep -c 'it gives no reason after' <<< "$out")" = 1 ] && ok "3l one line taken away stands for one added, not for two" || bad "3l"
save x -m "Lint-change: a test"; fails "3m and no trailer lets it through" "it gives no reason after"
js; printf '/* eslint-disable\n   no-empty -- old */\nexport const x = 1;\n' | put web/src/a.js; run --baseline; main; echo 'export const y = 1;' >> "$R/web/src/a.js"; passes "3n an old one over several lines is not asked"
swap web/src/a.js 'no-empty' 'no-undef'; fails "3o until a line of it changes" "web/src/a.js:1: \`/* eslint-disable\`: it runs over several lines"
finish
