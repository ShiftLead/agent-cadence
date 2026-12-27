#!/usr/bin/env bash
# TD-361: a PR that changes only the ledger or the board is prechecked by the tests tests/ledger_readers.txt
# lists, not by the whole suite. This keeps that list right (its head says what a text search cannot see, and
# how to trace), and checks that docs/cadence.toml gives the shorter command to such a PR and to no other.
# Offline; reads only this repo's tests and its docs/cadence.toml.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg"; mkdir -p "$HOME"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

# check <tests dir> <list>: a line for each unlisted test that may read the ledger or the board
check() {
    python3 - "$1" "$2" <<'PY'
import re, sys
from pathlib import Path
tests, text = Path(sys.argv[1]), Path(sys.argv[2]).read_text(encoding="utf-8")
listed = {x.strip() for x in text.splitlines() if x.strip() and not x.startswith("#")}
known = {m[1]: int(m[2]) for m in re.finditer(r"^# root: (\S+) (\d+) \S", text, re.M)}
for f in sorted(tests.glob("*.sh")):
    if f.name in listed or f.name == "test_ledger_readers.sh":   # its fixtures below hold every form searched for
        continue
    src = f.read_text(encoding="utf-8")
    # the names the test gives this checkout's root: DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    roots = re.findall(r'^\s*(\w+)="?\$\(cd "\$\(dirname "(?:\$\{BASH_SOURCE\[0\]\}|\$0)"\)/\.\."', src, re.M)
    names = "|".join(roots) or "(?!)"   # none: a pattern that matches nothing
    var = rf"\$(?:\{{(?:{names})\}}|(?:{names})\b)"
    lines = [(n, x) for n, x in enumerate(src.splitlines(), 1) if not x.lstrip().startswith("#")]
    # live: docs/ledger, the board or docs/ itself, under the root or, after a cd there (the test's own, or the same line's), bare.
    # bare: the root alone, its .git, or a path held in a variable or a glob; or the root found another way
    moved = re.search(rf"^cd \"?{var}\"?(?:\s|$)", src, re.M)
    other = r"BASH_SOURCE|dirname \"?\$0|rev-parse --show-toplevel"
    live = [n for n, x in lines if re.search(var + r"\"?/docs(?:/ledger|/user_attention|/?(?:[^\w/.-]|$)|/[$*])", x)
            or (moved or re.search(rf"\bcd \"?{var}\"?(?:\s|$)", x)) and re.search(r"(?<![\w/.-])(?:\./)?docs/(?:ledger|user_attention)", x)]
    bare = [n for n, x in lines if n not in live and re.search(var + r"(?!\"?/(?!\.git\b)\.?\w)", x)
            or n not in live and re.search(other, x) and not re.match(rf"\s*(?:{names})=", x)]
    if live:
        print(f"{f.name}:{live[0]}: reads docs/ledger or the board")
    if len(bare) != known.get(f.name, 0):
        print(f"{f.name}: {len(bare)} line(s) use the checkout's root whole or find it another way, the list knows {known.get(f.name, 0)}: {bare}")
for name in sorted(set(known) - {f.name for f in tests.glob("*.sh")} | set(known) & listed):
    print(f"{name}: its `# root:` line is stale")
PY
}
out=$(check "$DC/tests" "$DC/tests/ledger_readers.txt")
[ -z "$out" ] && ok "every test that may read this repo's ledger or board is in tests/ledger_readers.txt" \
    || bad "tests/ledger_readers.txt (its head says what to do): $out"

# the search itself: each way in is caught in an unlisted test, and what stays out of docs/ is not
T="$TMP/t"; mkdir -p "$T"
root='DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"'
i=0
for l in 'cat "$DC/docs/ledger/README.md"' 'cat "$DC"/docs/user_attention/*' 'ls ${DC}/docs/ledger' 'cp -r "$DC/docs" x' 'cd "$DC" && ls docs' \
         'git -C "$DC" show HEAD:docs/ledger/README.md' 'cat "$DC/$LEDGER"' 'cp -r "$DC/." x' 'python3 x.py "$DC"' 'ls "$DC"/*' \
         'git --git-dir="$DC/.git" show HEAD:docs/ledger/README.md' 'cat "$(dirname "${BASH_SOURCE[0]}")/../docs/ledger/README.md"' \
         $'cd "$DC" || exit 1\ncat docs/ledger/README.md' '( cd "$DC" && grep x files docs/ledger/rank.yml )'; do
    i=$((i+1)); printf '%s\n%s\n' "$root" "$l" > "$T/in$i.sh"
done
printf '%s\n' "$root" '# cat "$DC/docs/ledger"' 'S="$DC/files/scripts"; cat "$DC/files/docs/ledger/README.md" "$DC/docs/cadence.toml" "$DC/docs/plans/x.md" "$DC"/tests/*.sh "$DCX"' > "$T/clean.sh"
printf 'R=$(dirname "$0")/..; cat "$R/docs/ledger/rank.yml"\n' > "$T/odd.sh"
: > "$TMP/list"; out=$(check "$T" "$TMP/list"); miss=""
for ((k = 1; k <= i; k++)); do grep -q "^in$k\.sh:" <<< "$out" || miss="$miss in$k"; done
[ -z "$miss" ] && grep -q "^in$i.sh:2: reads" <<< "$out" && grep -q '^odd.sh:' <<< "$out" && ! grep -q '^clean' <<< "$out" \
    && ok "the search catches $i ways to reach docs/ and an unknown root, and passes a test that reads elsewhere" || bad "search: missed$miss: $out"
printf 'in1.sh\n# root: in5.sh 1 why\n# root: in9.sh 2 why\n# root: gone.sh 1 why\n' > "$TMP/list"; out=$(check "$T" "$TMP/list")
! grep -q '^in[15]\.sh' <<< "$out" && grep -q '^in9.sh: 1 line(s) .* knows 2' <<< "$out" && grep -q '^gone.sh: .*stale' <<< "$out" \
    && ok "a listed test and a known use pass; a changed count and a stale line do not" || bad "known: $out"

# docs/cadence.toml: which PRs get the shorter command, what it runs, and that it takes no slot
out=$(python3 - "$DC/files/scripts" "$DC" <<'PY' 2>&1
import sys
sys.path.insert(0, sys.argv[1])
import cadence_config as C, precheck as P
files = C.sources(sys.argv[2])
full, entries = str(C.resolve("precheck", files)[0]), C.precheck_paths(files)
own = ["docs/ledger/TD-001.md", "docs/ledger/archive/TD-002.md", "docs/ledger/rank.yml", "docs/user_attention.md",
       "docs/user_attention/README.md", "docs/user_attention/archive/2026-01/x.md"]
hit = P.narrow(entries, own)
if not hit:
    sys.exit("a ledger and board PR runs the full precheck")
if hit[0] != ["docs/ledger/*", "docs/user_attention.md", "docs/user_attention/*"]:
    print(f"the globs changed ({hit[0]}): look for the new path in check() above and in tests/trace_ledger_readers.py too, trace again, then correct this line")
for other in ("docs/cadence.toml", "docs/plans/x.md", "tests/ledger_readers.txt", "files/docs/ledger/README.md", "docs/user_attention_x.py"):
    if P.narrow(entries, [*own, other]):
        print(f"{other} does not bring the full precheck")
parts, last = hit[1].split(" && "), full.split(" && ")[-1]
if parts != ["python3 files/scripts/ledger.py --check", "CI=true ./run_tests.sh --only tests/ledger_readers.txt", last] or "--publish-check" not in last:
    print(f"the command is not the ledger check, the listed tests and precheck's own publish gate: {hit[1]}")
if (C.resolve("precheck-paths-suite", files)[0] or "off") != "off":
    print("the shorter command waits for a suite slot")
PY
)
[ -z "$out" ] && ok "docs/cadence.toml: a ledger- or board-only PR runs the ledger check, the listed tests and the publish gate, with no slot; any other file brings the full precheck" || bad "toml: $out"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
