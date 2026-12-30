#!/usr/bin/env bash
# The SYNC, SEED and RETIRED rows of the table of file classes (docs/working-on-agent-cadence.md) must list exactly the files sync.sh installs.
#
# WHY THIS IS A TEST AND NOT A CONVENTION
# ---------------------------------------
# It had already drifted by five entries before anyone noticed — generate_workspace.sh,
# open_worktree.sh, reap_worktrees.sh, git-hooks/post-merge and the attention skill
# were all in SYNC_FILES and absent from the table — and it was found by a reviewer
# reading the table against sync.sh by hand, not by anything that runs. A table
# that lists what a tool installs is a claim about that tool, and cadence.md §7
# says a claim nothing checks is a claim that rots. Adding a SYNC file is exactly
# the moment the table goes stale, and exactly the moment nobody is thinking
# about the table.
#
# The table is prose for humans, so it may write `git-hooks/pre-push` and
# `check_anchor.py` rather than full `scripts/` paths: pinning the exact rendering
# would make the test a formatting police officer instead of a completeness check.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
# Isolation (TD-046): never read the real ~/.gitconfig or ~/.config — a global
# init.templateDir or core.hooksPath would otherwise leak into every fixture.
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME"
cd "$ROOT" || exit 1

PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

# The SYNC_FILES array as sync.sh actually defines it, read from the source of
# truth rather than restated here — a second hand-maintained list would have the
# same rot problem this test exists to catch.
mapfile -t sync_files < <(
    awk '/^SYNC_FILES=\(/{f=1; next} f && /^\)/{exit} f {gsub(/[" \t]/,""); if ($0 != "") print}' sync.sh
)

if [ "${#sync_files[@]}" -eq 0 ]; then
    bad "could not parse SYNC_FILES out of sync.sh — this test is not checking anything"
else
    ok "parsed ${#sync_files[@]} SYNC files from sync.sh"
fi

# Every row, both directions, exact tokens (TD-046). A row's files are its backticked tokens
# outside brackets: what stands in brackets describes a file, so a name in there lists nothing
# (TD-481). Outside them a file is named once. A token may drop a leading `scripts/` or
# `docs/` (the table is prose). Skills are named in "a + b + c skills" (one name covers its
# .claude and .agents pointers). RETIRED_FILES may be empty, and its row then lists no file.
cat > "$TMP/rows.py" <<'PY'
import re, sys

TABLE = "docs/working-on-agent-cadence.md"
SKILL = re.compile(r"\.(claude|agents)/skills/([^/]+)/SKILL\.md$")
SKILLS = re.compile(r"([\w-]+(?:\s*\+\s*[\w-]+)*)\s+skills?\b")


def blank(m):
    return " " * len(m.group(0))


def outside_brackets(cell):
    """The cell with every bracketed part blanked, nested ones too; every position is kept."""
    while True:
        out = re.sub(r"\([^()]*\)", blank, cell)
        if out == cell:
            return out
        cell = out


def forms(f):
    return {f} | {f[len(pre):] for pre in ("scripts/", "docs/") if f.startswith(pre)}


def problems(files, cell):
    """What is wrong with a row's cell, one line each; none when it lists exactly `files`."""
    listed = outside_brackets(cell)
    if "(" in listed or ")" in listed:
        return ["ERR a bracket without its pair, so what is listed cannot be told"]
    tokens = re.findall(r"`([^`]+)`", listed)
    sk = SKILLS.search(re.sub(r"`[^`]*`", "", listed))
    skills = re.split(r"\s*\+\s*", sk.group(1)) if sk else []
    missing, twice, used = [], [], set()
    for f in files:
        sm = SKILL.match(f)
        if sm:  # an .agents pointer (TD-127) also needs the row to say the set exists
            hit = [s for s in skills if s == sm.group(2)]
            if sm.group(1) == "agents" and ".agents/skills" not in cell:
                hit = []
        else:
            hit = [t for t in tokens if t in forms(f)]
        used.update(hit)
        if not hit:
            missing.append(f)
        elif len(hit) > 1:
            twice.append(f)
    extra = [t for t in tokens + skills if t not in used]
    return [f"{word} {' '.join(names)}" for word, names in
            (("MISSING", missing), ("TWICE", twice), ("EXTRA", extra)) if names]


def without(cell, f):
    """The cell with the one place that lists `f` taken out, and every description left."""
    listed = outside_brackets(cell)
    sm = SKILL.match(f)
    if sm:
        run = SKILLS.search(re.sub(r"`[^`]*`", blank, listed))
        name = re.escape(sm.group(2)) + r"(?![\w-])"
        at = re.search(rf"\s*\+\s*{name}|(?<![\w-]){name}\s*\+\s*", run.group(1)) if run else None
        start = run.start(1) if run else 0
    else:
        at = next((m for m in re.finditer(r"`([^`]+)`", listed) if m.group(1) in forms(f)), None)
        start = 0
    if at is None:
        return None
    return cell[:start + at.start()] + cell[start + at.end():]


def read(cls, arr):
    m = re.search(rf"^{arr}=\((.*?)^\)", open("sync.sh").read(), re.S | re.M)
    row = next((line for line in open(TABLE) if line.startswith(f"| {cls} |")), None)
    if m is None or row is None or len(row.split("|")) < 4:
        sys.exit(f"could not read {arr} from sync.sh or the | {cls} | row of {TABLE}")
    return re.findall(r'"([^"]+)"', m.group(1)), row.split("|")[3]


def each_removal(files, cell):
    """The files whose going missing from the row would not be reported as just that."""
    out = []
    for f in files:
        sm = SKILL.match(f)
        gone = [g for g in files if g == f or (sm and g.endswith(f"/skills/{sm.group(2)}/SKILL.md"))]
        less = without(cell, f)
        if less is None or problems(files, less) != ["MISSING " + " ".join(gone)]:
            out.append(f)
    return out


def main():
    mode, cls, arr = sys.argv[1:4]
    files, cell = read(cls, arr)
    if mode == "check":
        out = problems(files, cell)
    elif mode == "each":
        out = each_removal(files, cell)
    else:  # edit OLD NEW: the row with OLD, which it must hold once, put as NEW
        old, new = sys.argv[4:6]
        if cell.count(old) != 1:
            sys.exit(f"the {cls} row does not hold {old!r} once")
        out = problems(files, cell.replace(old, new))
    print("\n".join(out) or "OK")


if __name__ == "__main__":
    main()
PY
rows() { python3 "$TMP/rows.py" "$@" 2>&1; }

for pair in "SYNC SYNC_FILES" "RETIRED RETIRED_FILES" "SEED SEED_FILES"; do
    read -r cls arr <<< "$pair"
    out=$(rows check "$cls" "$arr")
    [ "$out" = OK ] && ok "the $cls row lists exactly sync.sh's $arr, each file once" \
        || bad "the $cls row and sync.sh's $arr differ (EXTRA: retired, the wrong class, or a description outside brackets): $out"
    out=$(rows each "$cls" "$arr")
    [ "$out" = OK ] && ok "taking any one file out of the $cls row is reported (TD-481)" \
        || bad "taking these out of the $cls row is not reported as that file missing: $out"
done

# The same by hand on the live row, so that no case rests on the reader's own idea of a listing.
edit() { # $1 what it shows, $2 the text of the SYNC row, $3 what replaces it, $4 what is reported
    local out
    out=$(rows edit SYNC SYNC_FILES "$2" "$3")
    [ "$out" = "$4" ] && ok "$1" || bad "$1: got: $out"
}
edit "a file that only a description names is missing (TD-481)" \
    '`docs/cadence.md`, ' '' "MISSING docs/cadence.md"
edit "a file that only a description inside a description names is missing" \
    '`docs/cadence.md`, ' '(a (`docs/cadence.md`) b), ' "MISSING docs/cadence.md"
edit "a skill taken out is missing, both its pointers" \
    ' + attention + ' ' + ' "MISSING .claude/skills/attention/SKILL.md .agents/skills/attention/SKILL.md"
edit "a file listed twice is reported, since one could go and nothing say so" \
    '`docs/cadence.md`, ' '`docs/cadence.md`, `cadence.md`, ' "TWICE docs/cadence.md"
edit "a listed file that sync.sh does not install is reported" \
    '`docs/cadence.md`, ' '`docs/cadence.md`, `gone.sh`, ' "EXTRA gone.sh"
edit "a bracket without its pair is reported" \
    '`docs/cadence.md`, ' '`docs/cadence.md` (, ' "ERR a bracket without its pair, so what is listed cannot be told"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
