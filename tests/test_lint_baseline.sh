#!/usr/bin/env bash
# lint.py --baseline and --fix-stale (TD-331): what they write on a line and in docs/lint-baseline.json, what they
# refuse, and that what they leave passes. The design is docs/plans/2026-12-17-recommended-lint-set-and-baseline.md, §3.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"

# 1. each fault is excused on its line and marked; an author's reason stays; RUF100 is never recorded
repo; put src/a.py <<'P'
import os
import sys  # noqa: E501


def f(x):  # why
    try:
        return 1 // x
    except Exception:  # noqa: E701 old reason
        return 0


Y = 1  # noqa: F401 gone
P
run
says "docs/lint-baseline.json: there is none" && says "lint.py --baseline" && [ "$rc" = 1 ] && ok "1 with no record the run fails and names --baseline" || bad "1"
run --baseline
[ "$rc" = 0 ] && says "recorded faults: 5 (ANN001 1, ANN201 1, BLE001 1, F401 2)" && says "Lint-change: <why>" && ok "1b it says what it recorded, and the trailer" || bad "1b"
is src/a.py 'import os  # noqa: F401  [cadence-baseline: F401]
import sys  # noqa: E501, F401  [cadence-baseline: F401]


def f(x):  # why  # noqa: ANN001, ANN201  [cadence-baseline: ANN001, ANN201]
    try:
        return 1 // x
    except Exception:  # noqa: BLE001 old reason [cadence-baseline: BLE001]
        return 0


Y = 1' "1c the excuses, the author's reason kept, and the stale excuse gone"
is docs/lint-baseline.json "{
  \"tools\": {
    \"ruff\": \"$VER\"
  }
}" "1d the record names the version of ruff"
passes "1e what it left passes"
g add -A; g commit -qm x; run --baseline; [ -z "$(g status --porcelain)" ] && says "added: none" && ok "1f run again it changes nothing" || bad "1f"
sed -i 's/^Y = 1$/Y = 1\nimport json/' "$R/src/a.py"
fails "1g a new fault fails" "json"
run --fix-stale; [ "$rc" = 0 ] && ! g diff --quiet && ! grep -q "json.*noqa" "$R/src/a.py" && ok "1h --fix-stale records no fault" || bad "1h"

# 2. stale markers: an excuse whose fault is gone, a dropped code, a tier off, a path newly exempt
repo; put src/a.py <<'P'
def f(x):
    try:
        return 1 // x
    except Exception:
        return 0
P
run --baseline; save x; cp "$R/src/a.py" "$TMP/recorded.py"
stale() {   # stale NAME CODE: fails naming the code until --fix-stale, then passes with no marker of it
  fails "2 $1: it fails, naming it and the cure" "$2" "RUF100 — " "lint.py --fix-stale"
  run --fix-stale; ! grep "cadence-baseline" "$R/src/a.py" | grep -q "$2" && ok "2 $1: --fix-stale takes the marker away" || bad "2 $1: fix-stale"
  passes "2 $1: and it passes"
}
sed -i 's/except Exception:/except ZeroDivisionError:/' "$R/src/a.py"; stale "a cured fault" BLE001
cp "$TMP/recorded.py" "$R/src/a.py"; conf '[lint.drop]' '"BLE001" = "a test"'; stale "a dropped code" BLE001
cp "$TMP/recorded.py" "$R/src/a.py"; conf '[lint.drop]' '"BLE001 @ src/**" = "a test"'; stale "a code dropped in a glob" BLE001
cp "$TMP/recorded.py" "$R/src/a.py"; conf 'tiers = "bug"'; stale "a tier turned off" ANN001
grep -q 'BLE001  \[cadence-baseline: BLE001\]' "$R/src/a.py" && ok "2b the other tier's marker stays" || { out=$(cat "$R/src/a.py"); bad "2b"; }
cp "$TMP/recorded.py" "$R/src/a.py"; printf '[lint]\nextend-select = ["ANN001", "ANN201"]\n' | put ruff.toml
passes "2c a tier turned off whose codes extend-select names keeps its markers"
rm "$R/ruff.toml"; conf 'exempt = ["src/**"]'; stale "a path newly exempt" ANN001
conf; printf 'X = 1  # noqa: BLE001 mine  [cadence-baseline: ANN001]\n' | put src/a.py
fails "2d a marker whose noqa does not list its code fails" "ANN001"
printf 'print(1)  # noqa: T201  [cadence-baseline: T201]\n' | put src/a.py; printf '[lint]\nextend-select = ["T201"]\n' | put ruff.toml
fails "2e so does one for a rule only the repo asks for" "holds nothing" "T201"
printf 'print(1)\n' | put src/a.py; run --baseline; ! grep -q noqa "$R/src/a.py" && ok "2f which --baseline never records" || bad "2f"
rm "$R/ruff.toml"; printf 'import os  # noqa: F401, RUF100  [cadence-baseline: F401]\n' | put src/a.py
fails "2g a RUF100 beside a marker, which would hide its going stale, fails" "RUF100"
printf 'S = "# noqa: F401  [cadence-baseline: F401]"\n# prose of [cadence-baseline: …]\n' | put src/a.py
passes "2h a marker in a string, or one with no code, is text"

# 3. a blanket noqa takes the codes reported on its line, or goes
repo 'tiers = "bug, dead"'; printf 'import os  # noqa\nX = 1  # noqa\nimport sys  # noqa because\nimport re  # noqa F401\n' | put src/a.py
run --baseline
is src/a.py 'import os  # noqa: F401  [cadence-baseline: F401]
X = 1
import sys  # noqa: E402, F401 because [cadence-baseline: E402, F401]
import re  # noqa: E402, F401  [cadence-baseline: E402, F401]' "3 a bare noqa is rewritten to its codes, without PGH004"
passes "3b and passes"

# 4. the format: a wrapped signature stays formatted and recorded
repo 'tiers = "all"'; put src/a.py <<'P'
def a_function_with_a_long_name(argument_one, argument_two, argument_three, argument_4=1):
    return argument_one, argument_two, argument_three, argument_4


def g(x): return x
P
run --baseline; [ "$rc" = 2 ] && says "run \`ruff format\` first" && says "nothing was written" && ok "4 with the format tier on, an unformatted file is refused" || bad "4"
(cd "$R" && ruff format -q src); run --baseline
[ "$rc" = 0 ] && (cd "$R" && ruff format -q --check src) && grep -q "argument_two,  # noqa: ANN001  \[cadence" "$R/src/a.py" && ok "4b recorded, each argument on its line, and still formatted" || { out="$out$(cat "$R/src/a.py")"; bad "4b"; }
passes "4c and passes"
repo; printf 'def a_function_with_a_long_name(argument_one, argument_two, argument_three, argument_4=1): return 1\n' | put src/a.py
run --baseline; grep -q '^def .*: return 1  # noqa' "$R/src/a.py" && ok "4d a file that was not formatted is not formatted" || bad "4d"
(cd "$R" && ruff format -q src); run; [ "$rc" = 1 ] && run --baseline && passes "4e formatted after its baseline, it passes once --baseline has run again"

# 5. what cannot be recorded is refused, and nothing is written
repo; put src/b.py <<< 'import os'
for t in 'def f(:|parse' '# ruff: noqa|src/a.py:1' '# flake8: noqa|src/a.py:1'; do
  put src/a.py <<< "${t%|*}"; run --baseline
  [ "$rc" = 2 ] && says "${t#*|}" && says "nothing was written" && [ "$(cat "$R/src/b.py")" = 'import os' ] && [ ! -e "$R/docs/lint-baseline.json" ] && ok "5 '${t%|*}' is refused, and nothing is written" || bad "5 $t"
done
rm "$R/src/a.py"; fake 'case "$*" in "format --no-cache"*) for f in "$@"; do :; done; echo "import os" > "$f"; exit 0;; esac'   # a formatter that undoes each excuse
out=$(PATH="$TMP/bin:$PATH" python3 "$LINT" --repo "$R" --baseline 2>&1); rc=$?
[ "$rc" = 2 ] && says "did not settle after 5 passes" && says "src/b.py" && [ "$(cat "$R/src/b.py")" = 'import os' ] && ok "5b what does not settle is put back, and named" || bad "5b"
fake 'case "$*" in "format --no-cache"*) for f in "$@"; do :; done; echo junk >> "$f"; echo boom >&2; exit 3;; esac'
out=$(PATH="$TMP/bin:$PATH" python3 "$LINT" --repo "$R" --baseline 2>&1); rc=$?
[ "$rc" = 2 ] && says "ruff format failed (exit 3): boom" && [ "$(cat "$R/src/b.py")" = 'import os' ] && ok "5c nor does a failure half-way leave anything written" || { out="$out$(cat "$R/src/b.py")"; bad "5c"; }
printf 'import os  # noqa: F401:why\nimport re  # noqa: F401.\n' | put src/b.py; run --baseline
grep -qx 'import os  # noqa: F401 why \[cadence-baseline: F401\]' "$R/src/b.py" && passes "5d an excuse ruff cannot read is written as it can" || { out="$out$(cat "$R/src/b.py")"; bad "5d"; }
ln -s b.py "$R/src/link.py"; echo 'import json' >> "$R/src/b.py"; run --baseline; [ "$rc" = 0 ] && says "F401 3" && [ "$(grep -c 'json.*cadence' "$R/src/b.py")" = 1 ] && [ -L "$R/src/link.py" ] && ok "5e a file and a link to it are written once" || bad "5e"
rm "$R/src/link.py"; printf 'try:\n    X = 1\nexcept Exception:  # noqa: E701 S3Client is loaded late\n    X = 2\n' | put src/b.py; run --baseline
grep -q '# noqa: BLE001 - S3Client is loaded late \[cadence-baseline: BLE001\]' "$R/src/b.py" && passes "5f a reason that opens like a code is kept whole, where ruff cannot take it for one" || { out="$out$(cat "$R/src/b.py")"; bad "5f"; }

# 6. bytes: line ends, a byte order mark and a continued line
repo 'tiers = "bug, dead"'; printf '\xef\xbb\xbfimport os\r\nX = "\xc3\xa9"\r\n' | put src/a.py; run --baseline
[ "$(od -c "$R/src/a.py")" = "$(printf '\xef\xbb\xbfimport os  # noqa: F401  [cadence-baseline: F401]\r\nX = "\xc3\xa9"\r\n' | od -c)" ] && ok "6 line ends and a byte order mark are kept" || bad "6"
printf '# coding: latin-1\nX = "\xe9"\n' | put src/a.py; run --baseline; [ "$rc" = 2 ] && says "src/a.py: ruff cannot read it" && ok "6a a file ruff cannot decode is refused" || bad "6a"
printf 'def f() -> int:\n    s = """\n    # noqa\n    """ + \\\n        "b"\n    return 1\n' | put src/a.py; run --baseline
grep -q '"b"  # noqa: F841  \[cadence-baseline: F841\]' "$R/src/a.py" && passes "6b a statement over several lines is excused where ruff reads it" || { out=$(cat "$R/src/a.py"); bad "6b"; }

# 7. the versions
repo; put src/a.py <<< 'X = 1'; run --baseline; other
[ "$rc" = 0 ] && says "note: this is ruff 0.99.0, and this repo's record was made with ruff $VER" && ok "7 another ruff over a clean tree passes, with a note" || bad "7"
put src/a.py <<< 'import os'; other
[ "$rc" = 1 ] && head -1 <<< "$out" | grep -q "this is ruff 0.99.0, and this repo's record was made with ruff $VER.*pip install 'ruff==$VER'" && ok "7b a fault fails, both versions and the install line named first" || bad "7b"
other --fix-stale; [ "$rc" = 2 ] && says "ruff==$VER" && ok "7c --fix-stale refuses under another version" || bad "7c"
other --baseline; [ "$rc" = 0 ] && grep -q 0.99.0 "$R/docs/lint-baseline.json" && ok "7d --baseline moves to it" || bad "7d"
for t in '{"tools": {"ruff": 1}}' 'x' '[]'; do put docs/lint-baseline.json <<< "$t"; run; [ "$rc" = 2 ] && says "docs/lint-baseline.json cannot be read" && ok "7e a record of $t stops the run" || bad "7e $t"; done

# 8. a repo with no code, then its first
repo; rm "$R/ruff.toml"; run --baseline; is docs/lint-baseline.json '{
  "tools": {}
}' "8 with no Python the record names no tool"
passes "8b and passes"; put src/a.py <<< 'X = 1'
fails "8c the first file fails, naming --fix-stale" "names no version of ruff" "lint.py --fix-stale"
run --fix-stale; passes "8d which adds the version"
rm "$R/docs/lint-baseline.json"; run --fix-stale; [ "$rc" = 2 ] && says "lint.py --baseline" && ok "8e with no record at all --fix-stale names --baseline" || bad "8e"
printf '[lint]\nset = "none"\nnone-why = "a test"\n' | put docs/cadence.toml; run --baseline; [ "$rc" = 0 ] && says "takes no lint set: a test" && [ ! -e "$R/docs/lint-baseline.json" ] && ok "8f a repo that takes no set records nothing" || bad "8f"
repo 'tiers = "bug"'; printf 'import os  # noqa: T201 mine\nX = 1  # noqa: F401 mine\n' | put src/a.py; cp "$R/src/a.py" "$TMP/a.py"; run --baseline
cmp -s "$R/src/a.py" "$TMP/a.py" && ok "8g with the dead tier off an author's excuses are left as they are" || { out=$(cat "$R/src/a.py"); bad "8g"; }

# 9. an excuse is read as ruff reads it: each form, with F401 on the line, excused or not
repo; i=0; forms=()
while IFS= read -r c; do i=$((i+1)); c=$(printf %b "$c"); forms[i]=$c; printf 'import os  %s\n' "$c" > "$R/f$i.py"; done <<'F'
# noqa
#noqa
# NOQA
#  noqa:F401
# noqa :F401
# noqa: f401
# noqa: F401F841
# noqa: E501 F401
# noqa: reason
# noqa reason
# noqa: E501 reason F401
# noqax
# noqa, F401
# noqa(F401)
# noqa: E501 # noqa: F401
# hi noqa: F401
# hi #noqa: F401
# noqa: F401:why
# noqa: F401why
# noqa: E501;F401
# noqa: F401, E711`
# noqa: F401 E711.
# noqa: F401, E711x why
# noqa: F401, S3Client is slow
# noqa: E711, F401E501
# noqa: E501E711
# noqa: F401, E711 `
# noqa- see # noqa: F401
# noqa- see # noqa
# noqax # noqa: F401
# noqa, F401 # noqa: F401 why
# noqa(F401)# noqa: F401
# noqa. # noqa: F401  [cadence-baseline: F401]
# noqa: why # noqa: F401
# noqa: E501 # noqa- # noqa: F401
# noqa: F401 # noqa- see
# hi noqa- # noqa: F401
# noqa\x1c
#\x1cnoqa
#\x1fnoqa # noqa: F401
# noqa\x1d: F401
# noqa:\x1eF401
# noqa: E501\x1fF401
# noqa: F401\x1c
#\xc2\xa0noqa\xc2\x85:\xe3\x80\x80F401
F
(cd "$R" && ruff check --isolated --no-cache -q --select F401 --output-format json f*.py) > "$TMP/said.json"
out=$(python3 - "$DC/files/scripts" "$R" "$TMP/said.json" "$i" <<'P'
import json, os, sys
sys.path.insert(0, sys.argv[1])
import lint
failing = {os.path.basename(d["filename"]) for d in json.load(open(sys.argv[3]))}
wrong = []
for n in range(1, int(sys.argv[4]) + 1):
    _, before, comment = next(lint.comments(open(f"{sys.argv[2]}/f{n}.py").read()))
    e = lint.Excuse.read(before, comment)
    if (e.blanket or "F401" in e.codes) == (f"f{n}.py" in failing):
        wrong.append(comment)
print(wrong or "OK")
P
); rc=$?; [ "$out" = OK ] && ok "9 $i forms of an excuse are read as ruff reads them" || bad "9"

# 10. a stale code of an excuse that excuses more than its line goes, and the comment with it when none is left (TD-391)
repo 'tiers = "bug, dead"'; save x
wide() {   # wide NAME TEXT WANTED RECORDED: --baseline makes WANTED of it, and --fix-stale does where nothing is to be recorded
  printf '{"tools": {"ruff": "%s"}}\n' "$VER" | put docs/lint-baseline.json; printf "$2" | put src/a.py
  run --baseline; [ "$rc" = 0 ] && [ "$(cat "$R/src/a.py"; echo .)" = "$(printf "$4"; echo .)" ] && passes "10 $1: --baseline" || { out="$out$(cat "$R/src/a.py")"; bad "10 $1: --baseline"; }
  printf "$2" | put src/a.py; run; says RUF100 || bad "10 $1: it is not stale to begin with"
  run --fix-stale; [ "$rc" = 0 ] && [ "$(cat "$R/src/a.py"; echo .)" = "$(printf "$3"; echo .)" ] && ok "10 $1: --fix-stale" || { out="$out$(cat "$R/src/a.py")"; bad "10 $1: --fix-stale"; }
}
same() { wide "$1" "$2" "$3" "$3"; }
F401='  # noqa: F401  [cadence-baseline: F401]'
for c in '# ruff: noqa: F811' '# flake8: noqa: F811' '# ruff: file-ignore[F811]' '# ruff: disable[F811]' '# ruff: ignore[F811]' '# ruff: noqa: F811 because' '# ruff: noqa: F811 F811'; do
  same "$c" "$c\nX = 1\n" 'X = 1\n'
done
wide "the file's own fault is recorded" '# ruff: noqa: F811\nimport os\n' 'import os\n' "import os$F401\n"
same "the code that holds stays" '# ruff: noqa: F811, F401 why\nimport os\n' '# ruff: noqa: F401 why\nimport os\n'
same "in brackets too" '# ruff: file-ignore[F811, F401] why\nimport os\n' '# ruff: file-ignore[F401] why\nimport os\n'
same "an author's code that is not asked for stays" '# ruff: noqa: F811, T201\nX = 1\n' '# ruff: noqa: T201\nX = 1\n'
same "a disable and its enable go together" 'X = 1\n# ruff: disable[F811]\nY = 1\n# ruff: enable[F811]\n' 'X = 1\nY = 1\n'
same "and are cut alike" '# ruff: disable[F811, F401]\nimport os\n# ruff: enable[F811, F401]\nimport re  # noqa: F401 why\n' '# ruff: disable[F401]\nimport os\n# ruff: enable[F401]\nimport re  # noqa: F401 why\n'
same "at the end of a line" 'X = "\xc3\xa9"  # ruff: ignore[F811]\n' 'X = "\xc3\xa9"\n'
same "a comment beside it stays" '# Say it. # ruff: noqa: F811 # And this.\nX = 1\n' '# Say it. # And this.\nX = 1\n'
same "a stale excuse of the line beside it goes" 'X = 1  # noqa: F811  # ruff: ignore[F401]\nY = 1  # ruff: ignore[F401]  # noqa: F811\n' 'X = 1\nY = 1\n'
same "one that holds stays as it is" 'import os  # NOQA:F401 why  # ruff: ignore[F811]\n' 'import os  # NOQA:F401 why\n'
wide "a fault on its own line" 'import os  # ruff: ignore[F811]\n' 'import os\n' "import os$F401\n"
same "a comma after the last code" 'import os  # ruff: ignore[F811, F401,]\nX = 1  # ruff: ignore[F811,]\n' 'import os  # ruff: ignore[F401]\nX = 1\n'
same "beside an item that names no rule, which stays" 'X = 1  # ruff: ignore[F401:, F811] why\n' 'X = 1  # ruff: ignore[F401:] why\n'
same "two of them on a line" '# ruff: file-ignore[F811]  # ruff: noqa: F841\nX = 1\n' 'X = 1\n'
same "a code named twice that holds stays" '# ruff: noqa: F401, F401\nimport os\n' '# ruff: noqa: F401\nimport os\n'
same "line ends are kept" 'X = 1\r\n# ruff: noqa: F811\r\nY = 1\r\n' 'X = 1\r\nY = 1\r\n'
printf '# ruff: noqa: F811\nimport os  # noqa: F401  [cadence-baseline: F401]\n' | put src/a.py; save x
run --next; [ "$rc" = 0 ] && says "F401" && ok "10b --next reads the record beside one" || bad "10b"
printf 'import os  # noqa  # ruff: ignore[F811]\n' | put src/a.py; run --fix-stale; is src/a.py 'import os  # noqa' "10c --fix-stale leaves a bare noqa beside one"
out=$(python3 - "$DC/files/scripts" <<'P'
import sys
sys.path.insert(0, sys.argv[1])
import lint
tool = lint.Ruff("/", {"rule": {}}, {"drops": [], "tiers": []})
tool.wide_stale = {("src/a.py", 1): [(0, {"E501"})]}
try:
    print("left as", tool.narrow_wide(("src/a.py", 1), "# ruff: noqa: F811"))
except lint.CannotRun as e:
    print(e.args, vars(e))
P
); rc=$?; says 'src/a.py:1: `# ruff: noqa: F811` excuses more than its line, and is stale for E501: take that out of the comment by hand' && ok "10e one it cannot cut is refused, with its cure" || bad "10e"
conf 'tiers = "bug"'; printf '# ruff: noqa: F811\nimport os\n' | put src/a.py; run --fix-stale
is src/a.py '# ruff: noqa: F811
import os' "10d with the dead tier off it is its author's"

printf 'try:\n    X = 1\nexcept Exception:  # noqa: BLE001  [cadence-baseline: BLE001]  # ruff: ignore[F811]\n    X = 2\n' | put src/a.py; cp "$R/src/a.py" "$TMP/a.py"; run --fix-stale
cmp -s "$R/src/a.py" "$TMP/a.py" && ok "10f beside a marker too" || { out="$out$(cat "$R/src/a.py")"; bad "10f"; }

for c in 'ruff: noqa' 'flake8: noqa'; do   # at the end of a line of code ruff obeys neither (TD-443)
  repo 'tiers = "bug, dead"'; put src/a.py <<< "import os  # $c"; run --baseline
  is src/a.py "import os  # $c$F401" "10g the fault beside a # $c that excuses nothing is recorded"; passes "10g and passes"
done

# with preview on a stale one may be written by its rule's name, and goes by that (TD-505)
repo 'tiers = "bug, dead"'; own 'preview = true' | put ruff.toml; save x
for c in file-ignore disable ignore; do same "by name, $c" "# ruff: $c[redefined-while-unused]\nX = 1\n" 'X = 1\n'; done
same "a name goes and a code stays" '# ruff: file-ignore[redefined-while-unused, F401] why\nimport os\n' '# ruff: file-ignore[F401] why\nimport os\n'
same "a code goes and a name stays" '# ruff: file-ignore[F811, unused-import] why\nimport os\n' '# ruff: file-ignore[unused-import] why\nimport os\n'
same "a name goes from a disable and its enable" '# ruff: disable[redefined-while-unused, unused-import]\nimport os\n# ruff: enable[redefined-while-unused, unused-import]\n' '# ruff: disable[unused-import]\nimport os\n# ruff: enable[unused-import]\n'
same "a rule by its name and its code is named once" '# ruff: file-ignore[unused-import, F401]\nimport os\n' '# ruff: file-ignore[F401]\nimport os\n'
same "a name written twice stays once" '# ruff: file-ignore[unused-import, unused-import]\nimport os\n' '# ruff: file-ignore[unused-import]\nimport os\n'
printf '# ruff: file-ignore[redefined-while-unused]\nX = 1\n' | put src/a.py; run; says '(unused: `redefined-while-unused`)' && ok "10i the fault names it as it is written" || bad "10i"

repo 'tiers = "bug, dead"'; run --baseline; put src/a.py <<< $'# ruff: noqa: F401F811\nimport os'; run --fix-stale
is src/a.py $'# ruff: noqa: F401\nimport os' "10h of two codes joined to one another the stale one alone goes (TD-463)"

# 11. an excuse a comment only quotes keeps its words: ruff reads it, so the line is named, and nothing is written (TD-388)
repo 'tiers = "bug, dead"'; save x
quotes() {   # quotes NAME TEXT [LINES]: neither command writes, and each names the lines
  local how; printf '{"tools": {"ruff": "%s"}}\n' "$VER" | put docs/lint-baseline.json; put src/a.py <<< "$2"
  for how in --baseline --fix-stale; do
    run $how; [ "$rc" = 2 ] && says "${3:-src/a.py:1}: the comment quotes an excuse" && says "without its \`#\`" && says "nothing was written" && [ "$(cat "$R/src/a.py")" = "$2" ] && ok "11 $1: $how" || { out="$out$(cat "$R/src/a.py")"; bad "11 $1: $how"; }
  done
}
quotes "two forms" 'X = 1  # the forms `# noqa F401` and then `# noqa: F401:why`'
quotes "a line of its own" '# Write `# noqa F401`, never that.'
quotes "in the midst of quoted code" '# From `import os  # noqa: F401 why` to this.'
quotes "in double backticks" '# From ``import os  # noqa: F401 why`` to this.'
quotes "in double quotes" 'X = 1  # not "# noqa: F401 why"'
quotes "in single quotes" "X = 1  # don't write '# noqa: F401 why'"
quotes "in single quotes, in the midst" "X = 1  # don't write 'import os  # noqa: F401 why' here"
quotes "in typographic quotes" 'X = 1  # not “# noqa: F401 why”, nor'
quotes "in backticks closed on the next line" '# From `import os  # noqa: F401 why
# and more` to this.'
quotes "in backticks opened on the line before" '# From `x = 1
# import os  # noqa: F401 why` to this.' src/a.py:2
quotes "a marker alone" 'X = 1  # as in `[cadence-baseline: F401]`'
quotes "one of more than its line" '# As in `# ruff: noqa: F811 why`.'
quotes "every line is named at once" '# Write `# noqa F401`.
X = 1
# Or `# noqa F841`.' 'src/a.py:1, src/a.py:3'
for c in '`# noqa: F401` here' '`# noqa: F401, E711` here' '`# noqa` here' '`# noqa F401` here' '`[cadence-baseline: …]` here'; do   # ruff cannot read the first three, which void what is written after them; the fourth hides the fault
  put src/a.py <<< "import os  # as in $c"; run --baseline
  [ "$rc" = 2 ] && says "src/a.py:1: the comment quotes an excuse" && ok "11b a fault beside $c is named" || bad "11b $c"
done
put src/a.py <<< '# as in `# ruff: noqa `'; run --baseline   # it hides every fault of the file, so there is nothing to record (TD-463)
[ "$rc" = 2 ] && says "src/a.py:1: the comment quotes an excuse of every rule in the file" && says "quote it without its \`#\`" && ok "11f so is one over the whole file" || bad "11f"
printf '# as in `# ruff: noqa`\nX = 1\n' | put src/a.py; run --baseline; passes "11g and one ruff does not obey stops nothing"
printf '# as in `# ruff: noqa: F401 `\nimport os\nX = 1\n' | put src/a.py; run --baseline; [ "$rc" = 0 ] && ok "11h nor does one of a single rule, which leaves the others to record" || bad "11h"
printf 'X = 1  # the forms `noqa F401` and then `noqa: F401:why`\nY = 1  # as in `cadence-baseline: F401`\n' | put src/a.py; cp "$R/src/a.py" "$TMP/a.py"; run --baseline
cmp -s "$R/src/a.py" "$TMP/a.py" && passes "11c quoted without its #, as the cure says, it is left and passes" || bad "11c"
printf "X = 1  # don't # noqa: F401 it's\nY = 1  # the \`Y\` # noqa: F401 a \`Z\`\nZ = 1  # users' 'own' 5\" # noqa: F401 users' files\nA = 1  # the '90s # noqa: F401 old\n" | put src/a.py; run --fix-stale
is src/a.py "X = 1  # don't
Y = 1  # the \`Y\`
Z = 1  # users' 'own' 5\"
A = 1  # the '90s" "11d an apostrophe or a quoted word ahead of a real excuse is no quote of it"
printf 'X = 1  # `# noqa: F401`\nimport os  # noqa: F811\n' | put src/a.py; run --fix-stale
is src/a.py 'X = 1  # `# noqa: F401`
import os' "11e a quote nothing is to be done about stops nothing"
printf 'X = 1  # `# noqa: F401, E711`\nimport os  # noqa: F811\n' | put src/a.py; run --fix-stale
is src/a.py 'X = 1  # `# noqa: F401, E711`
import os' "11i nor does a quote of two codes (TD-474)"

# 11j. an excuse of several codes that is meant (TD-474)
put src/a.py <<< 'import os  # noqa: F401, E711. A plugin reads it'; run --baseline
is src/a.py 'import os  # noqa: F401 A plugin reads it [cadence-baseline: F401]' "11j one that ruff cannot read for its last code is written as it can"
put src/a.py <<< 'import os  # noqa: F401F811 why'; run --fix-stale
is src/a.py 'import os  # noqa: F401 why' "11k of two codes joined to one another the stale one alone goes"

# 11l. one ruff cannot read voids those after it, so an excuse goes ahead of it, and leaves the author's words when it goes (TD-483)
for c in '# noqa- see # noqa: F401' '# noqax' '# Why. # noqa, F401 # noqa' '# noqa,' '# Why. # noqa'$'\x1c'; do   # the last two, less their last character, would excuse every rule
  ahead=${c%%# noqa*}; ahead=${ahead:+${ahead% }  }; void="# noqa${c#*# noqa}"
  put src/a.py <<< "import os  $c"; run --baseline
  is src/a.py "import os  $ahead# noqa: F401 $void [cadence-baseline: F401]" "11l the fault beside $c is recorded ahead of what voids it"; passes "11l1 and passes"
  sed -i 's/import os/X = 1/' "$R/src/a.py"; run --fix-stale; is src/a.py "X = 1  $ahead$void" "11l2 and once cured leaves $c"
done
put src/a.py <<< 'import os  # noqa- see # noqa: F401  [cadence-baseline: F401]'; run --baseline
is src/a.py 'import os  # noqa: F401 # noqa- see # noqa: F401 [cadence-baseline: F401]' "11m a marker behind one, which records nothing there, is written anew"

printf 'import os  # noqa: \xc2\x85\xe3\x80\x80F4F\n' | put src/a.py; run --baseline
is src/a.py 'import os  # noqa: F401 - F4F [cadence-baseline: F401]' "11n any space ruff knows ahead of a reason that opens like a code goes"

# 11o. an excuse that lay idle behind the one that goes does not come to life (TD-498). ruff obeys only the first `noqa` of a
# comment, and some forms only where they open it. One run settles every form, each in a file of its own, and ruff itself then
# has to see a fault put on each line, or on the next one.
repo 'tiers = "bug, dead"'; save x; names=(); wants=()
idle() {   # idle NAME LINE AFTER [NEXT]: the stale excuse of LINE goes and leaves AFTER; NEXT is a line below it
  put "src/i${#names[@]}.py" <<< "$2${4:+$'\n'$4}"; names+=("$1"); wants+=("$3${3:+${4:+$'\n'}}${4:-}")
}
settled() {   # every file as it is wanted, and a new fault in each seen
  local i; run --fix-stale; [ "$rc" = 0 ] && ok "11o --fix-stale settles ${#names[@]} forms at once" || bad "11o --fix-stale"
  for i in "${!names[@]}"; do is "src/i$i.py" "${wants[i]}" "11o ${names[i]}"; done
  sed -i 's/^X = 1/import os/' "$R"/src/i*.py
  out=$(cd "$R" && ruff check --isolated --no-cache -q --select F401 --output-format concise src)
  for i in "${!names[@]}"; do says "src/i$i.py:" && ok "11o ${names[i]}: a new fault is seen" || bad "11o ${names[i]}: a new fault is hidden"; done
}
forms=('why # noqa' 'F401. # noqa' 'F401. # noqa: F401' '# noqa')
for i in "${!forms[@]}"; do put "src/i$i.py" <<< "import os  # noqa: ${forms[i]}"; done
run --baseline; passes "11o --baseline makes each of ${#forms[@]} faults pass"; sed -i 's/import os/X = 1/' "$R"/src/i*.py
for i in "${!forms[@]}"; do idle "once '# noqa: ${forms[i]}' is cured nothing is left" "$(cat "$R/src/i$i.py")" 'X = 1'; done
idle "every one behind it goes" 'X = 1  # noqa: F841 # noqa: F401 a # noqa' 'X = 1'
idle "a bare one goes with one behind it" 'X = 1  # noqa # noqa: F401 why' 'X = 1'
idle "a comment behind both stays" 'X = 1  # Say. # noqa: F841 # noqa # And this.' 'X = 1  # Say.  # And this.'
idle "one that is quoted keeps its words" 'X = 1  # noqa: F841 # as in `# noqa: F401 why` here' 'X = 1  # as in `noqa: F401 why` here'
idle "one that a void one holds idle stays" 'X = 1  # noqa: F841 # noqa- see # noqa: F401' 'X = 1  # noqa- see # noqa: F401'
for c in 'ruff: disable[F401]' 'ruff: file-ignore[F401]' 'ruff: ignore[F401] why'; do
  idle "a '# $c' that a noqa held idle goes" "# noqa: F841 # $c" '' 'X = 1'
done
for c in 'ruff: noqa: F841 # ruff: noqa' 'ruff: noqa: F841 # flake8: noqa: F401' 'ruff: file-ignore[F841] # ruff: file-ignore[F401]' 'ruff: disable[F841] # ruff: disable[F401]' 'ruff: ignore[F841] # ruff: ignore[F401]'; do
  idle "of '# $c' neither is left" "# $c" '' 'X = 1'
done
idle "one that excuses nothing where it stands is left" 'X = 1  # noqa: F841 # ruff: noqa: F401' 'X = 1  # ruff: noqa: F401'
idle "a control character that ruff takes for no space stays" $'X = 1  # noqa\x1c # ruff: ignore[F841]' $'X = 1  # noqa\x1c'
idle "and ahead of the one that goes" $'# ruff: noqa\x1c # noqa: F841' $'# ruff: noqa\x1c' 'X = 1'
idle "nor a control character ahead of two that go" $'# ruff: noqa\x1c # noqa: F841 # noqa' $'# ruff: noqa\x1c' 'X = 1'
settled
put src/i0.py <<< $'# noqa: F841 # ruff: noqa: F401 why\nimport os'; rm "$R"/src/i[1-9]*.py; run --fix-stale
is src/i0.py $'# ruff: noqa: F401 why\nimport os' "11p one that held before stays"; passes "11p and passes"
counted() {   # counted NAME TEXT SAID: --fix-stale takes this away from excuses with no marker
  put src/i0.py <<< "$2"; run --fix-stale; says "with no marker: $3" && ok "11q $1" || bad "11q $1"
}
counted "what the idle ones named is said" $'X = 1  # noqa: F841 # noqa: F401 a # noqa\nX = 1  # noqa # noqa: F401 why' "F401 2, F841 1, a bare \`noqa\` 2, at src/i0.py:1, src/i0.py:2"
counted "one of the same code as the excuse ahead of it too" 'X = 1  # noqa: F401 # noqa: F401 words' "F401 2, at"
counted "each of two of the same code" 'X = 1  # noqa: F841 # noqa: F401 # noqa: F401' "F401 2, F841 1, at"
counted "and behind a marker" 'X = 1  # noqa: F401  [cadence-baseline: F401] # noqa: F401 words' "F401 1, at"
counted "behind one of the whole file" $'# ruff: noqa: F811 # flake8: noqa: F401 why\nX = 1' "F401 1, F811 1, at"
counted "with a stale one of the line beside them" $'# ruff: noqa: F811 # flake8: noqa: F401 # noqa: F841\nX = 1' "F401 1, F811 1, F841 1, at"
counted "and an enable, which excuses nothing, is not" $'# noqa: F841 # ruff: enable[F401]\nX = 1' "F841 1, at"

# 11r. what lay idle and is quoted cannot go where it would open the comment: less its `#` it would be code (TD-498)
for line in 'X = 1  # noqa: F841 see `# noqa: F401 here`' '# noqa: F841 see `# noqa: F401 y`' 'X = 1  # noqa see `# noqa: F401 here`'; do
  put src/i0.py <<< "$line"$'\ny = [ 1,2 ]'; cp "$R/src/i0.py" "$TMP/a.py"
  for how in --baseline --fix-stale; do
    run $how; [ "$rc" = 2 ] && says "src/i0.py:1: the comment quotes an excuse" && says "nothing was written" && cmp -s "$R/src/i0.py" "$TMP/a.py" && ok "11r $how refuses $line" || { out="$out$(cat "$R/src/i0.py")"; bad "11r $how $line"; }
  done
done

put src/i0.py <<< $'X = 1  # noqa: F841 see `# noqa: F401 here`\nY = 1\nZ = 1  # noqa: F841 see `# noqa: F401 here`'; run --fix-stale
says "src/i0.py:1, src/i0.py:3: the comment quotes an excuse" && ok "11r every such line is named at once" || bad "11r every line"
put src/i0.py <<< $'# ruff: noqa\x1c [cadence-baseline: F401]\nX = 1'; run --fix-stale; says "taken away: none" && grep -q $'^# ruff: noqa\x1c$' "$R/src/i0.py" && ok "11r2 a comment ruff does not obey stays where its marker goes" || bad "11r2"

# 11s. nor does a comment that hides the order of the imports come to life
for c in 'isort: skip_file' 'isort:skip_file' 'isort: off' 'ruff: isort: skip_file' 'ruff: isort: off'; do
  put "src/s$((++i)).py" <<< "# noqa: F841 # $c"$'\nimport sys\nimport os'
done
rm "$R/src/i0.py"; run --baseline; sed -i 's/  # noqa: F401.*//' "$R"/src/s*.py
out=$(cd "$R" && ruff check --isolated --no-cache -q --select I001 --output-format concise src; grep -r isort src)
[ "$(grep -c I001 <<< "$out")" = 5 ] && ! says "isort: " && ok "11s of five forms" || bad "11s"

# 12. what goes from an excuse with no marker is said (TD-388)
repo 'tiers = "bug, dead"'; run --baseline; save x
put src/a.py <<'P'
# ruff: noqa: F811
import os  # noqa: F401, E711 mine
X = 1  # noqa: F841 why
Y = 1  # noqa
Z = 1  # noqa: F401  [cadence-baseline: F401]
P
cp "$R/src/a.py" "$TMP/a.py"; run --fix-stale
[ "$rc" = 0 ] && says "  taken away: F401 1" && says "  taken away from excuses with no marker: E711 1, F811 1, F841 1, a bare \`noqa\` 1, at src/a.py:1, src/a.py:2, src/a.py:3, src/a.py:4" && ok "12 --fix-stale counts it apart" || bad "12"
run --fix-stale; says "taken away: none" && ! says "no marker" && ok "12b and says nothing of it where there is none" || bad "12b"
cp "$TMP/a.py" "$R/src/a.py"; run --baseline; says "with no marker: E711 1, F811 1, F841 1, a bare \`noqa\` 1, at src/a.py:1, src/a.py:2, src/a.py:3, src/a.py:4" && ok "12c so does --baseline" || bad "12c"
printf 'import os  # noqa\n# ruff: disable[F811]\nX = 1\n# ruff: enable[F811]\n' | put src/a.py; run --baseline
says "with no marker: F811 1, at src/a.py:2" && ok "12d a bare one that gets its codes is not taken, and a pair counts once" || bad "12d"
printf 'import os  # noqa\nX = 1  # noqa: F841\n' | put src/a.py; run --fix-stale
says "with no marker: F841 1, at src/a.py:2" && ok "12e nor is a bare one that holds" || bad "12e"
for i in 1 2 3 4 5 6 7; do echo 'X = 1  # noqa: F841'; done | put src/a.py; run --fix-stale
says "F841 7, at src/a.py:1, src/a.py:2, src/a.py:3, src/a.py:4, src/a.py:5, src/a.py:6, src/a.py:7" && ok "12f every line is named, however many" || bad "12f"

# 12g. a code of an excuse that ruff cannot read goes unobeyed, and is said all the same (TD-484)
unsaid() {   # unsaid NAME LINE AFTER SAID [COMMAND]: the line becomes AFTER, and what went from it is SAID, or nothing where that is empty
  put src/a.py <<< "$2"; run "${5:---baseline}"
  is src/a.py "$3" "12g $1: the line"
  if [ -n "$4" ]; then says "with no marker: $4, at src/a.py:1"; else ! says "no marker"; fi && ok "12g $1: what is said" || bad "12g $1: what is said"
}
unsaid "the first of two codes" 'import os  # noqa: T201, F401. debug' 'import os  # noqa: F401 debug [cadence-baseline: F401]' "T201 1"
unsaid "each once, and by name" 'import os  # noqa: T201, E711, T201. debug' 'import os  # noqa: F401 debug [cadence-baseline: F401]' "E711 1, T201 1"
unsaid "one that the new excuse names is not lost" 'import os  # noqa: F401. debug' 'import os  # noqa: F401 debug [cadence-baseline: F401]' ""
unsaid "one that stays in the reason is not lost" 'import os  # noqa: S3Client is slow' 'import os  # noqa: F401 - S3Client is slow [cadence-baseline: F401]' ""
unsaid "after a bare one too" 'import os  # noqa T201 debug' 'import os  # noqa: F401 debug [cadence-baseline: F401]' "T201 1"
unsaid "where the whole excuse goes, what its void marker names too" 'X = 1  # noqa: T201, F401. debug [cadence-baseline: F401]' 'X = 1' "F401 1, T201 1" --fix-stale
unsaid "where a bare one goes whole" 'X = 1  # noqa T201 debug' 'X = 1' "T201 1, a bare \`noqa\` 1" --fix-stale
unsaid "one named in the excuse and its reason counts once" 'import os  # noqa: F841 [cadence-baseline: F401] F841' 'import os  # noqa: F401  [cadence-baseline: F401]' "F841 1"

# 13. a marker beside a bare excuse records nothing: it goes alone where the bare one still holds, and nothing else is said to go (TD-506)
# PGH004, which wants no bare excuse at all, is dropped here, so that a line of one can pass.
repo 'tiers = "bug, dead"' '[lint.drop]' '"PGH004" = "a test"'; run --baseline; save x
alone() {   # alone NAME LINE AFTER: the marker of LINE goes, which leaves AFTER, whose fault ruff still excuses
  put src/a.py <<< "$2"; fails "13 $1: it fails" "RUF100 — " "lint.py --fix-stale"
  run --fix-stale; [ "$rc" = 0 ] && ! says "no marker" && ok "13 $1: no excuse is said to go" || bad "13 $1: what is said"
  is src/a.py "$3" "13 $1: the line"; passes "13 $1: and it passes"
}
M='[cadence-baseline: F401]'
alone "the marker goes and the bare noqa stays" "import os  # noqa $M" 'import os  # noqa'
alone "its reason stays, a code in it too" "import os  # noqa T201 debug $M" 'import os  # noqa T201 debug'
alone "a comment on each side stays" "import os  # Why. # noqa  $M # And this." 'import os  # Why. # noqa # And this.'
alone "a marker ahead of it goes" "import os  # Why. $M # noqa" 'import os  # Why. # noqa'
alone "a colon behind the marker does not void it" "import os  # noqa $M: why" 'import os  # noqa - : why'
alone "nor make a code of its reason" "import os  # noqa $M: E711" 'import os  # noqa - : E711'
unsaid "one that excuses nothing goes whole with its marker" "X = 1  # noqa $M" 'X = 1' "a bare \`noqa\` 1" --fix-stale
unsaid "--baseline still gives a bare one its codes" "import os  # noqa $M" "import os  # noqa: F401  $M" ""
unsaid "a marker ahead of an excuse with codes goes, where it was refused" "import os  # ruff: disable[F401] $M # noqa: E501" 'import os  # ruff: disable[F401]  # noqa: E501' "" --fix-stale
alone "a colon after a space does not void it" "import os  # noqa $M : why" 'import os  # noqa - : why'
alone "a broken marker ahead takes nothing with it" "import os  # the [cadence-baseline tag # noqa $M" 'import os  # the [cadence-baseline tag # noqa'
unsaid "an excuse that the marker held idle goes, and is said" "import os  #$M ruff: ignore[E501] # noqa" 'import os  # noqa' "E501 1" --fix-stale
unsaid "words ahead that are like a marker stay" 'import os  # see [cadence-baseline] docs # noqa: F401, F841 why' 'import os  # see [cadence-baseline] docs  # noqa: F401 why' "F841 1" --fix-stale
unsaid "and a marker they quote" "import os  # write \`$M\` after # noqa: F401, F841 why" "import os  # write \`$M\` after  # noqa: F401 why $M" "F841 1" --fix-stale
put src/a.py <<< "import os  # write \`$M\` after # noqa"; cp "$R/src/a.py" "$TMP/a.py"; run --fix-stale
[ "$rc" = 2 ] && says "src/a.py:1: the comment quotes an excuse" && cmp -s "$R/src/a.py" "$TMP/a.py" && ok "13 a quoted marker ahead of a bare one is refused, and named" || bad "13 a quoted marker ahead of a bare one"
conf 'tiers = "bug"'
unsaid "with \`dead\` off --baseline takes a bare one that excuses nothing" 'X = 1  # noqa' 'X = 1' "a bare \`noqa\` 1"

finish
