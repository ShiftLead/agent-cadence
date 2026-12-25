# Sourced after lint_repo.sh by the tests/test_lint_types*.sh (TD-333): a fixture repo with the type checker on, and basedpyright on PATH.
# That is checker/basedpyright, which replays the real one's answers, unless LINT_TYPES_REAL names a real one to run in its place.
CHECKER="$DC/tests/fixtures/checker"
if [ -n "${LINT_TYPES_REAL:-}" ] && [ -z "${BASEDPYRIGHT_REAL:-}" ]; then CHECKER="$(dirname "$LINT_TYPES_REAL")"; fi
mkdir -p "$TMP/checker"; ln -s "$CHECKER/basedpyright" "$TMP/checker/basedpyright"
export PATH="$TMP/checker:$PATH"
[ -n "${LINT_TYPES_REAL:-}" ] || unset BASEDPYRIGHT_REAL
conf() { { echo '[lint]'; echo 'set = "2027-01"'; echo 'tiers = "bug, dead"'; echo 'type-checker = "on"'; printf '%s\n' "$@"; } | put docs/cadence.toml; }
G='"typeCheckingMode": "basic", "reportIgnoreCommentWithoutRule": "error", "reportUnnecessaryTypeIgnoreComment": "error"'
cfg() { put pyrightconfig.json <<< "{$G$1}"; }              # cfg [, "KEY": VALUE]
python() { put pyproject.toml <<< $'[project]\nname = "x"\nrequires-python = ">=3.9"'; }
two() { put src/a.py <<'P'                                  # two type errors, each of its own rule
import re


def f(x: str) -> int:
    return re.match("a", x).start()


def g() -> int:
    return "x"
P
}
typed() { repo "$@"; python; two; run --baseline; main; }   # a repo whose main has those two on record
rules() { python3 -c 'import json, sys; print({p: [e.get("code") for e in v] for p, v in json.load(open(sys.argv[1]))["files"].items()})' "$R/docs/lint-types.json" 2>/dev/null || echo none; }
unchecked() { local m="$1" w; run; shift; for w in "$@"; do says "$w" || { bad "$m (no '$w')"; return; }; done; [ "$rc" = 2 ] && says "lint.py: not checked" && ok "$m" || bad "$m"; }
BOTH="{'./src/a.py': ['reportOptionalMemberAccess', 'reportReturnType']}"
