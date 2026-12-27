#!/usr/bin/env bash
# lint.py --measure (TD-332): the typed share, how the clean-up is cut and listed, one path, and other languages; then the
# line a passing run ends with. The design is docs/plans/2026-12-17-recommended-lint-set-and-baseline.md, §5 and §6.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"

# 5. the typed share asks as the tier does
repo '[lint.drop]' '"ANN201" = "a test"'; put src/a.py <<'P'
from typing import overload


@overload
def o(x: int) -> int: ...
@overload
def o(x: str) -> str: ...
def o(x: object) -> object:  # typed
    return x


class C:
    def __init__(self, a: int):  # typed: no `-> None` is asked
        self.a = a

    def m(self):  # noqa: ANN201 excused, and not typed
        def inner(y: int) -> int:  # typed
            return y
        return lambda q: inner(q)


class D:
    def __init__(self):  # not typed
        self.a = 1


async def wrapped(
    a: int,
    b,  # not typed
) -> None: ...


def one(x: int) -> int: return x  # typed
P
put tests/a.py <<< 'def f(x): return x'; put lib/none.py <<< 'X = 1'
j; got "5 stubs and lambdas are no functions, an excuse no hint, a drop no pass" 'py["typed_share"]' '{"typed": 4, "total": 7}'
conf 'exempt = ["src/**"]'; j; got "5b the exempt paths are the repo's" 'py["typed_share"]' '{"typed": 0, "total": 1}'
repo; put src/a.py <<< 'X = 1'; run --measure; says "typed share: no functions" && ok "5c no functions is no share" || bad "5c"
printf '# ruff: noqa\ndef f(x): return x\n' | put src/a.py; j; got "5d a file-wide excuse hides no missing hint" 'py["typed_share"]' '{"typed": 0, "total": 1}'

# 6. how the clean-up is cut
repo; faults src/big.py 100; faults src/mid.py 30; faults src/low.py 5; faults lib/x.py 50; printf 'x = None\nprint(x == None)\n' | put lib/y.py
run --baseline; sed -i 's/  # noqa.*//' "$R/lib/x.py"
j; got "6 bugs first, then 40 at a time from the file with the most left, filled from its folder and then the nearest" '[[e["tier"], e["priority"], e["paths"], e["count"]] for e in rec["entries"]]' \
'[["bug", "Medium", ["lib/y.py"], 1], ["dead", "Low", ["src/big.py"], 40], ["dead", "Low", ["src/big.py"], 40], ["dead", "Low", ["lib/x.py"], 40], ["dead", "Low", ["src/mid.py", "src/big.py"], 40], ["dead", "Low", ["lib/x.py", "src/big.py", "src/low.py"], 25]]'
got "6b each has a title" '[e["title"] for e in rec["entries"]][3:5]' '["Cure 40 dead or stale lines in one file of lib", "Cure 40 dead or stale lines in 2 files of src"]'
run --measure; says "  Medium: Cure 1 likely bug in one file of lib (lib/y.py)" && ok "6c the text lists them" || bad "6c"
repo 'tiers = "bug"'; printf 'import sys\nimport os\nprint(sys,os)\n' | put a.py; put b.py <<< 'print( 1 )'; j
got "6d a tier that is off and has faults is one entry, and is not recommended" '[rec["tiers"], [[e["tier"], e["paths"], e["count"]] for e in rec["entries"]]]' \
  '[["bug", "dead", "types", "complexity"], [["style", ["a.py"], 1], ["format", ["a.py", "b.py"], 2]]]'
for i in $(seq 1 25); do put "src/f$i.py" <<< 'import os'; done; run --measure; [ "$(grep -c '^  .*: .*[0-9]+[0-9]' <<< "$out")" = 20 ] && says "20 of 27: --files" && ok "6e twenty files in the text" || bad "6e"
run --measure --files; [ "$(grep -c '^  .*: .*[0-9]+[0-9]' <<< "$out")" = 27 ] && ok "6f and all with --files" || bad "6f"
out=$(cd "$R/src" && python3 "$LINT" --measure f1.py 2>&1); rc=$?; row F401 1 0 && says "only src/f1.py was counted" && ok "6g a path in the repo is counted alone" || bad "6g"
put lib/a.py <<< 'def f(x): return x'; conf; run --baseline; run --measure src; row dead 0 25 && row types 0 0 && says "typed share: no functions" && ok "6j its record and its typed share too" || bad "6j"
ln -s ../lib/real.txt "$R/src/link.py"; printf 'import os\n' | put lib/real.txt; run --measure src/link.py; row F401 1 0 && ok "6k a link is counted under its own name" || bad "6k"
rm "$R/src/link.py"; sed -i 's/  # noqa.*//' "$R"/src/f*.py; ln -s "$R" "$TMP/repo-link"; run --measure "$TMP/repo-link"; row F401 25 0 && ! says "was counted" && ok "6l and a link to the repo is the repo" || bad "6l"
out=$(cd "$TMP" && python3 "$LINT" --measure "$R" 2>&1); rc=$?; row F401 25 0 && ! says "was counted" && ok "6h and a repo's path is the repo" || bad "6h"
out=$(cd "$R/src" && python3 "$LINT" --measure 2>&1); rc=$?; row F401 25 0 && says "  b.py: " && ! says "was counted" && ok "6m with no path, a run in a folder of the repo counts the repo" || bad "6m"
run --measure nowhere; [ "$rc" = 2 ] && says "no such file or folder" && ok "6i a path there is not is refused" || bad "6i"

# 7. other languages, and none
repo; rm "$R/ruff.toml"; put web/a.js <<< 'let x = 1'; put web/b.ts <<< 'let x = 1'; j
got "7 a language the set has no file for is named, and one with no files left out" 'd["languages"]' '{"javascript": {"measured": false, "why": "the set 2026-12 has no file for it"}, "typescript": {"measured": false, "why": "the set 2026-12 has no file for it"}}'
got "7b with no code every tier is recommended" '[len(rec["tiers"]), rec["entries"], d["tools"]]' '[6, [], {}]'
conf 'skip = ["web/**"]'; run --measure; says "no code here that a set covers" && ok "7c a skipped one is not named" || bad "7c"
put src/a.py <<< 'X = 1'; out=$(PATH="$TMP/none:$(dirname "$(command -v git)")" "$(command -v python3)" "$LINT" --repo "$R" --measure 2>&1); rc=$?
if PATH="$(dirname "$(command -v git)")" command -v ruff >/dev/null; then ok "7d (ruff is beside git here: not tried)"; else [ "$rc" = 2 ] && says "ruff is not installed" && ok "7d with no ruff it says so, and measures nothing" || bad "7d"; fi

# 8. a run that passes ends with the number on record, and how it moved
last() { [ "$rc" = 0 ] && [ "$(tail -1 <<< "$out")" = "$2" ] && ok "$1" || bad "$1"; }
recorded; run; last "8 as many as the base" "recorded faults: 8 (as many as the base)"
sed -i 's/except Exception:/except ZeroDivisionError:/' "$R/src/a.py"; run; [ "$rc" = 1 ] && ! says "recorded faults:" && ok "8b a run that fails has no such line" || bad "8b"
back; swap src/a.py 'except Exception:  # noqa: BLE001  [cadence-baseline: BLE001]' 'except ZeroDivisionError:'; run; last "8c fewer" "recorded faults: 7 (1 fewer than the base)"
back; printf 'import os  # noqa: F401  [cadence-baseline: F401]\n' | put src/b.py; save x -m "Lint-change: a test"; run; last "8d more, where a trailer lets it" "recorded faults: 9 (1 more than the base)"
g checkout -q main; run; last "8e on the default branch there is no base" "recorded faults: 8"
g checkout -q topic; g reset -q --hard main; printf '[lint]\nset = 5\n' | put docs/cadence.toml; save bad; g update-ref refs/remotes/origin/main HEAD
conf; save y -m "Lint-change: a test"; run; last "8f nor one that can be read" "recorded faults: 8"
g checkout -q -- .; printf 'extend = "gone.toml"\n' | put ruff.toml; save bad; g update-ref refs/remotes/origin/main HEAD
own | put ruff.toml; save z -m "Lint-change: a test"; run; last "8g nor one whose ruff config cannot be read" "recorded faults: 8"

finish
