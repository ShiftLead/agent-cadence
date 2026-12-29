#!/usr/bin/env bash
# This repo's own boundary (cadence.md §7.10.1, TD-373): its scripts are standard library only, so that a
# session can read, run and patch them on the spot (AGENTS.md, "Conventions this repo enforces on itself").
#
# Held here: the `*.py` files git tracks under files/scripts and launcher import nothing but the standard
# library and this repo's own modules, inside a function too.
# Not held: the Python inside a shell script; an import made by a call (`import_module("x")`, `__import__`,
# `exec`); and a package from outside that has the name of a module of ours.
#
# The standard library is that of the Python that runs the test. Offline: reads this repo's files.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

# check ROOT: one line for each import that breaks the rule, exit 1, and also when it could not look (said on stderr)
cat > "$TMP/check.py" <<'PY'
import ast, subprocess, sys
from pathlib import Path

RULE = "the scripts are standard library only (AGENTS.md, Conventions this repo enforces on itself)"
DIRS = ("files/scripts", "launcher")
root = Path(sys.argv[1])
files = []
for d in DIRS:
    out = subprocess.run(["git", "-C", str(root), "ls-files", "-z", "--", f"{d}/*.py"],
                         check=True, capture_output=True, text=True).stdout
    found = [f for f in out.split("\0") if f]
    if not found:
        sys.exit(f"no tracked *.py under {d}: nothing was checked")   # exit 1, on stderr
    files += found
# the repo's own modules: what lies directly in one of DIRS, a file or a package
own = {Path(f).relative_to(d).parts[0].removesuffix(".py") for f in files for d in DIRS if f.startswith(d + "/")}
bad = 0
for f in files:
    for node in ast.walk(ast.parse((root / f).read_text(encoding="utf-8"), f)):
        if isinstance(node, ast.Import):
            names = [a.name for a in node.names]
        elif isinstance(node, ast.ImportFrom) and not node.level:   # a level is `from . import x`: its own package
            names = [node.module or ""]
        else:
            continue
        for name in names:
            top = name.split(".")[0]
            if top not in sys.stdlib_module_names and top not in own:
                print(f"{f}:{node.lineno}: imports {name}: {RULE}")
                bad += 1
print(f"{len(files)} files read", file=sys.stderr)
sys.exit(1 if bad else 0)
PY

out=$(python3 "$TMP/check.py" "$DC" 2>"$TMP/err"); rc=$?
[ $rc -eq 0 ] && [ -z "$out" ] && ok "the scripts import the standard library and this repo's modules alone ($(cat "$TMP/err"))" \
  || bad "rc=$rc: $out $(cat "$TMP/err")"

# --- the check itself, on a copy of the same files with one line added ---------------------------
copy() { # a fresh copy of the tracked scripts in $TMP/c, tracked there
  rm -rf "$TMP/c"; mkdir -p "$TMP/c"
  (cd "$DC" && git ls-files -z -- 'files/scripts/*.py' 'launcher/*.py' | xargs -0 cp --parents -t "$TMP/c") \
    && git init -q "$TMP/c" && git -C "$TMP/c" add -A
}
breaks() { # $1 file, $2 the text appended, $3 the line of it that breaks the rule, $4 the module named
  copy || { bad "the copy could not be made"; return; }
  local at out rc
  at=$(( $(wc -l < "$TMP/c/$1") + $3 ))
  printf "$2" >> "$TMP/c/$1"
  out=$(python3 "$TMP/check.py" "$TMP/c" 2>"$TMP/err"); rc=$?
  [ $rc -eq 1 ] && [ "$out" = "$1:$at: imports $4: the scripts are standard library only (AGENTS.md, Conventions this repo enforces on itself)" ] \
    && ok "caught, with its file, line and rule: ${2//\\n/ / }" || bad "${2//\\n/ / }: rc=$rc, wanted $1:$at $4: $out $(cat "$TMP/err")"
}
breaks files/scripts/forge.py             'import yaml\n' 1 yaml
breaks files/scripts/ledgerboard/board.py 'from requests import get\n' 1 requests
breaks launcher/words.py                  'def f():\n    import yaml.nodes as n\n' 2 yaml.nodes
breaks launcher/agent_cadence.py          'def f():\n    from yaml.nodes import Node\n' 2 yaml.nodes
breaks files/scripts/lint.py              'import os, yaml\n' 1 yaml

copy && printf 'import os.path\nfrom xml.etree import ElementTree\nimport forge\nfrom ledgerboard import board\ndef f():\n    import agent_cadence\n' >> "$TMP/c/launcher/words.py"
printf 'from . import ledger\nfrom .ledger import x\n' >> "$TMP/c/files/scripts/ledgerboard/board.py"
out=$(python3 "$TMP/check.py" "$TMP/c" 2>"$TMP/err"); rc=$?
[ $rc -eq 0 ] && [ -z "$out" ] && ok "the standard library, a sibling, a package of ours and a relative import pass" || bad "clean imports: rc=$rc $out $(cat "$TMP/err")"

printf 'import yaml\n' > "$TMP/c/files/scripts/scratch.py"
python3 "$TMP/check.py" "$TMP/c" >/dev/null 2>&1 && ok "an untracked file is not read (a gate judges the index, §7.12)" || bad "an untracked file was read"

# a check that could not look is no pass
printf 'def (\n' >> "$TMP/c/launcher/words.py"
python3 "$TMP/check.py" "$TMP/c" >/dev/null 2>&1 && bad "a file that does not parse passed" || ok "a file that does not parse fails"
copy && git -C "$TMP/c" rm -rqf launcher
out=$(python3 "$TMP/check.py" "$TMP/c" 2>&1) && bad "no launcher files, and it passed" \
  || { [[ "$out" == *"no tracked *.py under launcher"* ]] && ok "a directory with nothing tracked fails, and says so" || bad "no launcher files: $out"; }

echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
