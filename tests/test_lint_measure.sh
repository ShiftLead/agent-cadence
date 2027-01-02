#!/usr/bin/env bash
# lint.py --measure (TD-332): what it counts, new and recorded, by tier, rule and file, whatever the repo's own config
# hides; which of the repo's own rules the set would stop; and that it changes nothing. tests/test_lint_measure_list.sh
# holds the rest. The design is docs/plans/2026-12-17-recommended-lint-set-and-baseline.md, §2 and §5.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"

# 1. a repo with a baseline, then new faults: the known counts, in text and in JSON, and no file changed
repo; code
printf 'import os\nimport sys  # noqa: F401 loaded for its effect\nX = 1  # noqa: F401\n' | put src/b.py
run --baseline
cat >> "$R/src/a.py" <<'P'


def new(x, y: int) -> int:
    try:
        return x // y
    except Exception:
        return 0
P
printf 'import json\nimport abc\n' >> "$R/src/b.py"
printf 'def test_it(x): return x\n' | put tests/test_a.py
printf '[lint]\nselect = ["I001", "F401", "T201"]\n' | put ruff.toml
save x; state > "$TMP/before"; g status --porcelain > "$TMP/git"
run --measure; [ "$rc" = 0 ] && says "set 2026-12; ruff $VER" && ok "1 it measures, and faults fail nothing" || bad "1"
row bug 3 1 && row E402 2 0 && row BLE001 1 1 && row dead 2 1 && row F401 2 1 && ok "1b new and recorded, by tier and rule" || bad "1b"
row types 1 7 && row ANN001 1 4 && row ANN201 0 3 && ok "1c a marker of several codes counts each, and a reasoned excuse none" || bad "1c"
says "typed share: 1 of 5 functions (20%)" && ok "1d the typed share, the tests left out" || bad "1d"
says "src/a.py: bug 1+1, types 1+7" && ok "1e the files" || bad "1e"
says "ruff.toml: its \`select\` runs T201, which the set would stop: name in \`extend-select\`" && ok "1f a code the set would stop is named" || bad "1f"
j; [ "$rc" = 0 ] && ok "1g the JSON parses, and the remarks are beside it" || bad "1g"
got "1h its head" '[d["schema"], d["set"], list(d["tools"]), list(d["languages"]), list(d)]' '[1, "2026-12", ["ruff"], ["python"], ["schema", "set", "tools", "languages", "recommend"]]'
got "1i its tiers, in order" '[[t, v["new"], v["recorded"]] for t, v in py["tiers"].items()]' \
  '[["bug", 3, 1], ["dead", 2, 1], ["types", 1, 7], ["complexity", 0, 0], ["style", 1, 1], ["format", 3, 0]]'
got "1j its rules" '[py["tiers"]["dead"]["rules"], py["tiers"]["types"]["rules"]]' \
  '[{"F401": {"new": 2, "recorded": 1}}, {"ANN001": {"new": 1, "recorded": 4}, "ANN201": {"new": 0, "recorded": 3}}]'
got "1k its files, a row for each path and tier" '[r for r in py["files"] if r["path"] == "src/a.py"]' \
  '[{"path": "src/a.py", "tier": "bug", "new": 1, "recorded": 1}, {"path": "src/a.py", "tier": "types", "new": 1, "recorded": 7}, {"path": "src/a.py", "tier": "format", "new": 1, "recorded": 0}]'
got "1l its typed share, and nothing of a checker" '[py["typed_share"], "checker" in py, rec["type_checker"]]' '[{"typed": 1, "total": 5}, false, "off"]'
state | cmp -s - "$TMP/before" && [ "$(g status --porcelain)" = "$(cat "$TMP/git")" ] && ok "1m no file is changed, added or taken away" || bad "1m"

# 2. what the set would stop: an I001 in the repo's select, unless extend-select, a tier or a drop has it
repo 'tiers = "bug, dead"'; printf 'import sys\nimport os\n\nprint(sys, os)\n' | put src/a.py; printf '[lint]\nselect = ["I001"]\n' | put ruff.toml
j; got "2 style has a fault, so it is not recommended" 'rec["tiers"]' '["bug", "dead", "types", "complexity", "format"]'
says "ruff.toml: its \`select\` runs I001, which the set would stop" && ok "2b and the I001 of the select is named" || bad "2b"
run --baseline; [ "$rc" = 0 ] && says "its \`select\` runs I001, which the set would stop" && ok "2c --baseline names it too" || bad "2c"
printf '[lint]\nselect = ["I001"]\nextend-select = ["I001"]\n' | put ruff.toml; run --measure; ! says "would stop" && ok "2d not once extend-select has it" || bad "2d"
printf '[lint]\nselect = ["I"]\n' | put ruff.toml; conf 'tiers = "bug, style"'; j; ! says "would stop" && ok "2e nor where the tier is on" || bad "2e"
got "2f which stays recommended, though it has a fault" '"style" in rec["tiers"]' true
conf 'tiers = "bug"' '[lint.drop]' '"I001" = "a test"'; put src/s.py <<< 'X = "%s" % 1'; run --measure; row style 1 0 && ! says "I001" && ok "2h nor one the repo drops" || bad "2h"
printf 'force-exclude = true\nexclude = ["scripts"]\npreview = true\n[lint]\nselect = ["E226", "T201"]\nextend-select = ["E226"]\n' | put ruff.toml
run --measure; says "runs T201, which" && ! row T201 1 0 && ok "2i a preview rule in extend-select is kept, one outside the set is in no tier, and an exclude of this script's folder hides nothing" || bad "2i"
run --fix-stale; ! says "would stop" && ok "2j --fix-stale does not say it" || bad "2j"
rm "$R/ruff.toml"; conf; run --measure; says "no ruff config: with no \`select\`, ruff runs its defaults here, and the set would stop" && says "ASYNC " && ok "2g with no config, ruff's defaults, by family" || bad "2g"

# 3. a repo that has taken no set, or none, or names one
repo; rm "$R/docs/cadence.toml"; printf 'import os\n' | put src/a.py
j --no-checker; [ "$rc" = 0 ] && got "3 with no [lint] the newest set and its defaults" '[d["set"], py["tiers"]["dead"]["new"]]' '["2027-02", 1]' || bad "3"
printf '[lint]\nset = "none"\nnone-why = "a test"\nskip = ["src/**"]\n' | put docs/cadence.toml; put lib/a.py <<< 'import re'; j --no-checker
got "3b with set none too, its skip kept" '[r["path"] for r in py["files"]]' '["lib/a.py"]'
j --set 2026-12; [ "$rc" = 0 ] && ok "3c --set names the set" || bad "3c"
j --set 1999-01; [ "$rc" = 2 ] && [ ! -s "$TMP/out" ] && says "no lint set '1999-01'" && says "not measured" && ok "3d one there is not is refused, and prints no JSON" || bad "3d"
run --files; [ "$rc" = 2 ] && says "go with --measure" && ok "3e its options need it" || bad "3e"
conf 'tier = "bug"'; j; [ "$rc" = 2 ] && says "unknown key 'tier'" && ok "3f a [lint] that cannot be read is not guessed at" || bad "3f"

# 4. what the repo's own config hides
repo; faults src/a.py 2; printf '[lint.per-file-ignores]\n"src/a.py" = ["F401"]\n[lint.extend-per-file-ignores]\n"src/b.py" = ["F401"]\n' | put ruff.toml
faults src/b.py 3; printf 'src/c.py\n' | put .gitignore; put src/c.py <<< 'X = 1'; mkdir "$R/sub"; printf 'line-length = 90\n' | put sub/ruff.toml; g add -Af; run --measure
[ "$rc" = 0 ] && row F401 2 0 && says "turns off F401 in src/a.py; counted here" && says "turns off F401 in src/b.py; not counted" && ok "4 what per-file-ignores hides is counted, what the extended form hides is named" || bad "4"
says "sub/ruff.toml: a second ruff config" && says "src/c.py: git tracks it" && ok "4b a second config and a hidden file are named" || bad "4b"
printf '[per-file-ignores]\n"src/a.py" = ["F401"]\n' | put ruff.toml; run --measure; row F401 5 0 && ok "4c nor does the old top-level form hide any" || bad "4c"
put src/bad.py <<< 'def f(:'; run --measure; [ "$rc" = 0 ] && row bug "[1-9]" 0 && row invalid-syntax "[1-9]" 0 && says "src/bad.py: it cannot be parsed, so its functions are not in the typed share" && ok "4d a file no rule can read counts as a likely bug, and the typed share says it is left out" || bad "4d"
repo; put src/b.py <<< 'import os'; printf '# coding: latin-1\nX = "\xe9"\n' | put src/a.py; ln -s nowhere.py "$R/src/link.py"; put src/n.ipynb <<< '{}'; run --measure
[ "$rc" = 0 ] && row E902 2 0 && row F401 1 0 && says "src/a.py: it cannot be parsed" && says "1 notebook(s) not read" && ok "4e nor does one ruff cannot open stop the count" || bad "4e"
put docs/lint-baseline.json <<< "{\"tools\": {\"ruff\": \"$VER\"}}"; run --fix-stale; [ "$rc" = 0 ] && says "warning: src/a.py, src/link.py: cannot be read" && ok "4g --fix-stale names what it could not read" || bad "4g"
conf 'tiers = "all"'; run --baseline; run; [ "$rc" = 1 ] && [ "$(grep -c '^src/a.py:.*E902' <<< "$out")" = 1 ] && ok "4f a run with the format tier on reports it once" || bad "4f"

# 8. TD-551: a path that is not UTF-8, which no lint tool can name: nothing is counted, and every run says so and fails
odd=$'\xff'; typed='def f(a: int) -> int:\n    return a\n'
repo; printf "$typed" | put src/a.py; run --measure; [ "$rc" = 0 ] && says "typed share: 1 of 1" && ok "8 the same file in a plain repo is counted" || bad "8"
mv "$R" "$TMP/odd$odd"; R="$TMP/odd$odd"
for a in "--measure" "--measure src" "" "--baseline" "--next" "--args"; do
  out=$(PYTHONIOENCODING=utf-8:strict python3 "$LINT" --repo "$R" $a 2>&1); rc=$?
  [ "$rc" = 2 ] && says "this path is not UTF-8" && ! says "typed share" && ! says Traceback && ok "8a a repo's own path, '$a'" || bad "8a '$a'"
done
repo; printf "$typed" | put "src$odd/a.py"; for a in "--measure" ""; do run $a; [ "$rc" = 2 ] && says "/a.py: this path is not UTF-8" && ok "8b a folder's in a plain repo, '$a'" || bad "8b '$a'"; done
repo; printf "$typed" | put $'src\xef\xbf\xbd/a.py'; run --measure; [ "$rc" = 0 ] && says "typed share: 1 of 1" && ok "8c a name that holds U+FFFD itself is UTF-8, and is read" || bad "8c"

finish
