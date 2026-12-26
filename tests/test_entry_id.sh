#!/usr/bin/env bash
# TD-358: one place knows the form of an entry's id, files/scripts/entry_id.py.
#
# Held here: no Python string under files/scripts or launcher (docstrings aside, the vendored ledgerboard aside), and no
# line of a shell script or git hook there (comments aside), matches an id by a pattern of its own, spells one with a
# format, compares with the bare prefix or cuts an id's number out by its place; and what entry_id.py's own readers take.
# Not held: a pattern built from pieces in several strings; the Python inside a shell script, but for the same patterns.
# Offline: reads this repo's files.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 PYTHONDONTWRITEBYTECODE=1
mkdir -p "$HOME"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/check.py" <<'PY'
import ast, re, sys
from pathlib import Path

# `TD-` followed by what a regex, a format or a half-built id would put there; a shape for any prefix.
ID_PATTERN = re.compile(r"(?:(?<![A-Za-z<])|(?<=\\b))[Tt][Dd](?:\\?-\??(?=\\[dw]|\(|\[|\{|%|\||\$|\*|\.[*+?]|[0-9][*+])|-(?=$|['\"])|(?=\\d)|\[[-_]|\|(?=[A-Z(]))|\|TD\)"
                        r"|\[[Tt]{2}\]\[[Dd]{2}\]|\[(?:A-Z|A-Za-z)\](?:\{2,6\}|\+)-|\[a-z\]\{2,6\}-")
ENDS_IN_A_PREFIX = re.compile(r"[^A-Za-z][Tt][Dd]$")

def docstrings(tree):
    for node in ast.walk(tree):
        body = getattr(node, "body", None)
        if isinstance(node, (ast.Module, ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)) and body \
                and isinstance(body[0], ast.Expr) and isinstance(body[0].value, ast.Constant):
            yield id(body[0].value)

def cut(node):   # tid[3:], e["id"][3:]
    return isinstance(node, ast.Subscript) and re.search(r"\b\w*id\b", ast.unparse(node.value)) is not None and isinstance(node.slice, ast.Slice) and node.slice.upper is None \
        and isinstance(node.slice.lower, ast.Constant) and node.slice.lower.value == 3

def python_faults(text):
    tree = ast.parse(text)
    prose, out = set(docstrings(tree)), []
    for node in ast.walk(tree):
        if isinstance(node, ast.Constant) and isinstance(node.value, str) and id(node) not in prose:
            v = node.value
            if v == "TD" or ID_PATTERN.search(v) or ENDS_IN_A_PREFIX.search(v):
                out.append((node.lineno, v))
        inside = node.args[:1] if isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and node.func.id == "int" \
            else [node.value] if isinstance(node, ast.FormattedValue) else []
        out += [(node.lineno, "[3:]") for n in inside if cut(n)]
    return out

def shell_faults(text):
    return [(n, ln.strip()) for n, ln in enumerate(text.splitlines(), 1)
            if ID_PATTERN.search(re.sub(r"(?:^|(?<=\s))#.*$", "", ln))]

faults = [r're.compile(r"TD-\d+")', r're.fullmatch(r"(?i)TD-?(\d+)", t)', r're.compile(r"\bTD-0*(\d+)")', 'x.startswith("TD-")',
          r're.compile(r"[A-Z]{2,6}-\d+")', 'f"TD-{n:03d}"', 'f"{d}/TD-{n}.md"', 'p == "TD"', "int(tid[3:])", 'glob("TD-*.md")', r're.compile(r"TD-.+")', r're.compile(r"TD[-_]?\d+")',
          r're.compile(r"(?:TD|SL)-\d+")', r're.compile(r"(?:SL|TD)-\d+")', 'f"live-{tid[3:]}"']
fine = [r'"""`TD-\\d+` in a docstring."""', '"file it as TD-n"', '"agent-cadence#TD-129"', '"TD-NNN"', "int(line[3:])"]
missed = [f for f in faults if not python_faults(f)] + [f for f in fine if python_faults(f)] \
    + [s for s in ("grep -oE 'TD-[0-9]+' x", 'id="TD-$(n)"; grep "TD-\\d"', 'id="TD-$n"', 'f=docs/ledger/TD-${n}.md', "ls docs/ledger/TD-*.md",
                         "case $f in TD-*) ;; esac") if not shell_faults(s)] \
    + [s for s in ("# matches TD-[0-9]+", "echo done (TD-129)") if shell_faults(s)]
if missed:
    sys.exit(f"this test does not judge these as it says: {missed}")
root, found, read = Path(sys.argv[1]), [], 0
for d in ("files/scripts", "launcher"):
    for p in sorted((root / d).rglob("*")):
        rel = p.relative_to(root).as_posix()
        if not p.is_file() or "ledgerboard" in p.parts or "__pycache__" in p.parts or rel == "files/scripts/entry_id.py":
            continue
        text = p.read_text(encoding="utf-8", errors="replace")
        judge = python_faults if p.suffix == ".py" else shell_faults if text.startswith("#!") else None
        if judge:
            read += 1
            found += [f"{rel}:{n}: {what!r}" for n, what in judge(text)]
print("\n".join(found))
print(f"{read} files read", file=sys.stderr)
sys.exit(1 if found or read < 30 else 0)
PY
out=$(python3 "$TMP/check.py" "$DC" 2>"$TMP/err"); rc=$?
[ $rc -eq 0 ] && ok "no script knows the form of an id but entry_id.py ($(cat "$TMP/err"))" \
  || bad "an entry id's form belongs in files/scripts/entry_id.py (rc=$rc): $out $(cat "$TMP/err")"
mkdir -p "$TMP/t/files" && cp -r "$DC/files/scripts" "$TMP/t/files/" && cp -r "$DC/launcher" "$TMP/t/" \
  && printf '\nMINE = re.compile(r"TD-(\\d+)")\n' >> "$TMP/t/files/scripts/lift.py"
out=$(python3 "$TMP/check.py" "$TMP/t" 2>/dev/null); rc=$?
[ $rc -eq 1 ] && [ "$(grep -c . <<< "$out")" = 1 ] && grep -q "^files/scripts/lift.py:" <<< "$out" \
  && ok "a new pattern in a script is named by file and line" || bad "seeded pattern rc=$rc: $out"

out=$(PYTHONPATH="$DC/files/scripts" python3 - 2>&1 <<'PY'
import entry_id as I
SL = ("SL", "TD")
def refused(*a):
    try:
        return I.typed(*a)
    except ValueError as e:
        return str(e)
assert I.names("# L\n\nLedgerboard: 4\n\nPrefix: SHL, SL\n") == ("SHL", "SL", "TD") and I.names("") == I.names(None) == ("TD",)
assert I.typed("td-4", SL, {4: "SL-004"}) == I.typed("sl-4", SL, {4: "SL-004"}) .replace("SL-4", "SL-004") == "SL-004"
assert I.typed("TD-3", ("TD",), {3: "TD-003"}) == "TD-3"          # one prefix: as typed, as before
assert refused("XY-4", SL) == "XY is no prefix of this ledger, which has SL, TD"
assert [I.shaped(x) for x in ("TD-0", "4", "nope", "SL-4x", "SL4")] == [None] * 5 and I.shaped("4", bare=True) == "TD-4"
assert I.not_an_id("TD-000") == "an entry's id is TD-n, n from 1, not 'TD-000'"
text = "UTF-8, SHA-256, LB-4, sl-4, SL-4, TD-007, a/SL-5, repo#SL-6, own/repo#XY-7"
assert [m[0] for m in I.prose(SL).finditer(text)] == ["SL-4", "TD-007", "repo#SL-6", "own/repo#XY-7"]
assert [m[0] for m in I.prose(("TD",)).finditer(text)] == ["TD-007", "repo#SL-6", "own/repo#XY-7"]
assert [(m["name"], m["n"]) for m in I.word(SL).finditer("SL-004: x, UTF-8, TD-3")] == [("SL", "4"), ("TD", "3")]
assert [bool(I.named_in(4, SL).search(t)) for t in ("td4", "TD-004", "SL-4", "sl-4", "x#SL-4", "SL-40", "USL-4")] \
    == [True, True, True, False, False, False, False]
assert I.on_branch("td4-x", 4, SL) == (True, set()) and I.on_branch("sl-004-x", 4, SL) == (False, {"SL"})
assert I.on_branch("sl4-x", 4, SL) == (False, set()) and I.on_branch("sl-004-x", 4, ("TD",)) == (False, set())
assert I.file_names(4, SL) == ["SL-004.md", "SL-4.md", "TD-004.md", "TD-4.md"]
assert I.spelled("## SL-4: a\n<!-- ## SL-5: c -->\n", "## TD-3: b\n## TD-004: d\n") == {4: "SL-004", 3: "TD-003"}
PY
); rc=$?
[ $rc -eq 0 ] && ok "typed, prose, branch and file names are read as cadence.md §2.2 says" || bad "entry_id: $out"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
