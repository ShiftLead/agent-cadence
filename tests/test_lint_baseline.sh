#!/usr/bin/env bash
# lint.py --baseline and --fix-stale (TD-331): what they write on a line and in docs/lint-baseline.json, what they
# refuse, and that what they leave passes. The design is docs/plans/2026-12-17-recommended-lint-set-and-baseline.md, §3.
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
repo; run --baseline; is docs/lint-baseline.json '{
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
while IFS= read -r c; do i=$((i+1)); forms[i]=$c; printf 'import os  %s\n' "$c" > "$R/f$i.py"; done <<'F'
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

finish
