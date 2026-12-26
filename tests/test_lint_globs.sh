#!/usr/bin/env bash
# The globs of `[lint]` as lint.py reads them for ESLint, over a table run against the real ruff (TD-334): in `skip`, and in `exempt` or a
# drop. The design is docs/plans/2026-12-24-javascript-and-typescript-lint.md, §1. Offline.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"
cat > "$TMP/table.py" <<'P'
import json, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, sys.argv[1])
import lint
root = os.path.realpath(sys.argv[2])
PATHS = ["a.py", "b.py", "sa.py", "tests/a.py", "tests/sub/b.py", "web/tests/a.py", "vendor/a.py", "web/vendor/x/a.py", "web/src/a.test.py", "web/src/[id].py",
         "web/a,b.py", "web/src/x/tests/c.py", "tests.py/z.py", "web/.hid/a.py", "web/a-b.py", "web/a b.py"]
GLOBS = ["tests/**", "tests/*.py", "tests/**/*.py", "tests/s*.py", "s*.py", "*.py", "**/a.py", "**/tests/**", "**/tests/*.py", "vendor", "./vendor", "vendor/", "/vendor", "web/vendor",
         "web/vendor/", "web/**/a.py", "web/**", "web/*", "web", "*/a.py", "?.py", "web?tests/a.py", "[ab].py", "[!a].py", "[^a].py", "[a-b].py", "[]a].py", "web/src/[[]id].py", "web/src/[id].py", "web/src/\\[id\\].py",
         "{a,b}.py", "{tests,vendor}/**", "web/{src,tests}/*.py", "tests/{a,b}.py", "web/a,b.py", "**", "*", "**/*.test.py", "a.py/", "./a.py", "web/../a.py", "**.py", "a**", "web/**/tests/**/c.py",
         "{**/tests,vendor}/a.py", "tests.py", "sub", "src/**", "nothing", "web//src/a.test.py", "a.p[xy]", ".hid", "web/a[ -]b.py", "{a,web/{tests,src}}/**", "**/", "**/**/b.py", "x/**", "[a-", "{a", "a}", "[&&a].py", "[a~-].py", ".", "./"]
for p in PATHS:
    os.makedirs(os.path.dirname(os.path.join(root, p)), exist_ok=True)
    open(os.path.join(root, p), "w").write("import os\n")
def ruff(*args):
    return subprocess.run(["ruff", "check", "--isolated", "--no-cache", *args], cwd=root, capture_output=True, text=True)
def skipped(glob):
    p = ruff("--config", "exclude = []", "--config", f"extend-exclude = {json.dumps([glob])}", "--force-exclude", "--show-files", "--", *PATHS)
    return None if p.returncode else set(PATHS) - {os.path.relpath(f, root) for f in p.stdout.splitlines() if f.startswith("/")}
def ignored(glob):
    p = ruff("--select", "F401", "--output-format", "json", "--config", f"lint.per-file-ignores = {{{json.dumps(glob)} = ['F401']}}", "--", *PATHS)
    return None if p.returncode == 2 else set(PATHS) - {os.path.relpath(d["filename"], root) for d in json.loads(p.stdout)}
def ours(glob, skip):
    try:
        g = lint.Globs([glob], skip)
    except lint.CannotRun:
        return None
    return {p for p in PATHS if g.cover(p)}
table = [(glob, skip) for glob in [*GLOBS, *(f"!{g}" for g in ("tests/**", "a.py", "web/*"))] for skip in (True, False)]
with ThreadPoolExecutor(4) as pool:
    told = list(pool.map(lambda t: (skipped if t[1] else ignored)(t[0]), table))
for (glob, skip), real in zip(table, told):
    mine = ours(glob, skip)
    if mine != real:
        print(f"{'skip' if skip else 'exempt'} {glob!r}: ruff {sorted(real) if real is not None else 'refuses it'}, lint.py {sorted(mine) if mine is not None else 'refuses it'}")
print("some covered:", sum(bool(r) and r != set(PATHS) for r in told) > 40)
P
out=$(python3 "$TMP/table.py" "$DC/files/scripts" "$TMP/tree" 2>&1); rc=$?
[ "$out" = "some covered: True" ] && ok "1 each glob covers the same files for lint.py as for ruff, in skip and in exempt" || bad "1"
finish
