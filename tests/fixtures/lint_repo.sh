# Sourced by the tests/test_lint_*.sh of the record, the pull request and the measure (TD-331, TD-332): a fixture repo with a branch off its
# origin's main, lint.py run on it with the real ruff, and how each says pass or fail. Offline. No test by itself.
set -u
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LINT="$DC/files/scripts/lint.py"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset CADENCE_PR_BASE CADENCE_PR_HEAD CADENCE_PRECHECK_NOTE   # the precheck that runs this suite names its own
mkdir -p "$HOME"
needs() {   # needs TOOL TD — without it the whole file is a SKIP, which fails under CI
  command -v "$1" >/dev/null 2>&1 && return
  echo "SKIP: $1 not installed — nothing here was checked ($2)."; echo; echo "0 passed, 0 failed (1 skipped)"
  [ -n "${CI:-}" ] && exit 1
  exit 0
}
needs ruff TD-331
PASS=0; FAIL=0; n=0; VER=$(ruff --version | grep -oE '[0-9.]+' | head -1)
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); echo "    rc=$rc"; sed 's/^/    /' <<< "$out"; }
put()  { mkdir -p "$(dirname "$R/$1")"; cat > "$R/$1"; }
conf() { { echo '[lint]'; echo 'set = "2026-12"'; printf '%s\n' "$@"; } | put docs/cadence.toml; }
own()  { printf 'lint.ignore = ["RUF100"]\n'; [ $# = 0 ] || printf '%s\n' "$@"; }   # own [LINE…] — a ruff config that leaves RUF100 to lint.py (TD-335)
repo() { n=$((n+1)); R="$TMP/r$n"; git init -q -b main "$R"; conf "$@"; own | put ruff.toml; }   # a new fixture repo, nothing committed
g()    { git -C "$R" "$@"; }
save() { g add -A; g commit -qm "$@"; }                                     # save MSG [-m TRAILER]
main() { save "main"; g update-ref refs/remotes/origin/main HEAD; g checkout -q -B topic; }   # what is there is origin's main
run()  { out=$(python3 "$LINT" --repo "$R" "$@" 2>&1); rc=$?; }
says() { grep -qF -- "$1" <<< "$out"; }
passes() { run; [ "$rc" = 0 ] && says "lint.py: passed" && ok "$1" || bad "$1"; }
fails()  { run; local w m="$1"; shift; for w in "$@"; do says "$w" || { bad "$m (no '$w')"; return; }; done; [ "$rc" = 1 ] && ok "$m" || bad "$m"; }
is()   { [ "$(cat "$R/$1")" = "$2" ] && ok "$3" || { out=$(cat "$R/$1"); bad "$3"; }; }   # is FILE TEXT NAME
fake() { mkdir -p "$TMP/bin"; printf '#!/usr/bin/env bash\n%s\nexec %s "$@"\n' "$1" "$(command -v ruff)" > "$TMP/bin/ruff"; chmod +x "$TMP/bin/ruff"; }
other() { fake '[ "$1" = --version ] && { echo "ruff 0.99.0"; exit 0; }'; out=$(PATH="$TMP/bin:$PATH" python3 "$LINT" --repo "$R" "$@" 2>&1); rc=$?; }
finish() { echo; echo "$PASS passed, $FAIL failed"; [ "$FAIL" -eq 0 ]; }

# a repo whose origin's main holds this code, its faults recorded, and a branch off it
code() { put src/a.py <<'P'
"""A module."""


class C:
    def m(self, x):
        return x


def f(
    a,
    b,
):
    """Say it."""
    # a comment
    return a + b


def one(x): return x


def g(x: int) -> int:
    try:
        return 1 // x
    except Exception:
        return 0
P
}
recorded() { repo "$@"; code; run --baseline; main; }   # a repo whose main holds the code above, recorded
back() { g checkout -q -- .; g clean -fdq; }
swap() { python3 - "$R/$1" "$2" "$3" <<'P'
import sys
p, a, b = sys.argv[1:]
s = open(p).read(); a, b = a.encode().decode("unicode_escape"), b.encode().decode("unicode_escape")
assert s.count(a) == 1, (s.count(a), a, s)
open(p, "w").write(s.replace(a, b))
P
}

# lint.py --measure (TD-332): run it for its JSON, and look into that or into the text's table
j() { python3 "$LINT" --repo "$R" --measure --json "$@" 2>"$TMP/err" > "$TMP/out"; rc=$?; out="$(cat "$TMP/out" "$TMP/err")"; }
# got NAME EXPR WANTED: a Python expression over the JSON, `py` its python part, `rec` what it recommends
got() { local v; v=$(python3 - "$TMP/out" "$2" 2>&1 <<'P'
import json, sys
d = json.load(open(sys.argv[1])); py = d["languages"].get("python"); rec = d["recommend"]
print(json.dumps(eval(sys.argv[2])))
P
); [ "$v" = "$3" ] && ok "$1" || { out="$v"; bad "$1 (wanted $3)"; }; }
state() { (cd "$R" && find . -type f -print0 | sort -z | xargs -0 sha256sum; find . | sort); }
row() { grep -qE "^ *$1 +$2 +$3\$" <<< "$out"; }   # row NAME NEW RECORDED: a line of the text's table
faults() { local i; for i in $(seq 1 "$2"); do echo "import m$i"; done | put "$1"; }   # so many F401
