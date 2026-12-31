#!/usr/bin/env bash
# TD-501: an open pull request that moves a file away, in a clone whose fetch fails and whose default branch is behind, so
# that its merge-base predates the file: no row that looks for such a file gives a plain n/a, and none passes on it. Then
# what is left alone: a merged one, a fetch that works, and a clone with no origin.
# Offline: temp git repos, HOME/XDG_CONFIG_HOME are temp; dates derive from the run date (TD-24).
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
export TZ=UTC PYTHONDONTWRITEBYTECODE=1
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset SHIFTLEAD_SESSION CADENCE_REPO_ROOT CADENCE_FORGE
python3 - "$DC/files/scripts" "$TMP" <<'PY'
import subprocess
import sys
from datetime import date, timedelta
from pathlib import Path

sys.path.insert(0, sys.argv[1])
import check_cadence as C
import ledgerboard as lb

root = Path(sys.argv[2]) / "r"
origin = f"{root}.git"
T = date.today()
ADDED, DUE = (T - timedelta(3)).isoformat(), (T + timedelta(9)).isoformat()
ITEM, OTHER = (f"{C.BOARD_DIR}/{lb.item_path(f'{ADDED}-0000000{x}')}" for x in "ab")
ENTRY = "docs/ledger/TD-002.md"
item = lb.item_file("rotate the key", DUE, ADDED, "aa", "h", "TD-1")
said = lb.edit_item(item, "reply", reply="not yet", by="Pat", today=T)
passed = failed = 0


def git(*a):
    return subprocess.run(["git", "-C", str(root), *a], check=True, capture_output=True, text=True).stdout.strip()


def commit(files):
    for name, text in files.items():
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_text(text)
    git("add", "-A")
    git("commit", "-qm", "x")
    return git("rev-parse", "HEAD")


def pr(listed, moves=(), files=None, state="open"):
    """A PR off the newer default branch that moves files away, listed as a code host lists a rename: new names alone."""
    git("switch", "-q", "-C", "topic", NEW)
    for a, b in moves:
        (root / b).parent.mkdir(parents=True, exist_ok=True)
        git("mv", a, b)
    sha = commit(files or {})
    return {"state": state, "head_sha": sha, "merge_sha": sha, "files": listed, "title": "TD-002: x", "number": 1,
            "ref": "#1", "created_at": f"{T}T00:00:00Z"}


def rowed(rule, p, url):
    """The row in a clone whose default branch is behind; ``url``: where origin is, or None for no origin."""
    git("config", "--remove-section", "remote.origin") if git("remote") else None
    if url:
        git("config", "remote.origin.url", url)
        git("config", "remote.origin.fetch", "+refs/heads/*:refs/remotes/origin/*")
    git("update-ref", "refs/remotes/origin/main", WAS)
    C._FETCHED, C._UNFETCHED = set(), {}
    return getattr(C, f"row_{rule}")(p, str(root))


def expect(name, rule, p, url, want, *has, no=()):
    global passed, failed
    got = rowed(rule, p, url)
    good = got["status"] == want and all(h in got["detail"] for h in has) and not any(n in got["detail"] for n in no)
    passed, failed = passed + good, failed + (not good)
    print(f"PASS: {name}" if good else f"FAIL: {name}: {got}")


root.mkdir()
git("init", "-q", "-b", "main")
git("init", "-q", "--bare", "-b", "main", origin)
WAS = commit({"docs/ledger/README.md": "# Ledger\n", C.BOARD_STUB: lb.board_stub("board", "user_attention"),
              "docs/cadence.toml": '[far-reaching]\npaths = ["rules/**"]\n',
              f"{C.BOARD_DIR}/README.md": "# board\n\nLedgerboard: 3\n\nPeople: Pat\n"})
NEW = commit({ITEM: item, OTHER: item.replace("rotate", "renew"), "rules/core.md": "a rule\n", C.LOG_SOURCES: "# none\n",
              ENTRY: f"## TD-002: two\n\n**Priority:** Low\n**Added:** {ADDED}\n**Status:** Open\n\n**Why:** y\n"})
git("push", "-q", origin, "main")
GONE = str(root.parent / "nowhere.git")
FAILED = "git fetch origin failed"

in_docs = pr(["docs/note.md"], [(ITEM, "docs/note.md")])
out = pr(["old/note.md"], [(ITEM, "old/note.md")])
code = pr(["x.py"], files={"x.py": "1\n"})

expect("a board item moved within docs/, the fetch failing: unknown, saying so", "board", in_docs, GONE, "unknown", FAILED, "run it again")
expect("... moved out of docs/: no plain n/a", "board", out, GONE, "na", "not checked", FAILED)
expect("... and where the fetch works, the row fails it", "board", out, origin, "fail", "deleted", no=(FAILED,))
both = pr(["docs/note.md", OTHER], [(ITEM, "docs/note.md")], {OTHER: said.replace("rotate", "renew")})
expect("one that changes another item too does not pass", "board", both, GONE, "unknown", FAILED)
expect("... which fails where the fetch works", "board", both, origin, "fail", "deleted")

moved = pr(["docs/note.md", "docs/s.toml"], [(ENTRY, "docs/note.md"), (C.LOG_SOURCES, "docs/s.toml")])
for rule in ("gates", "sources", "person"):
    expect(f"{rule}: an entry and the source list moved away, the fetch failing: unknown", rule, moved, GONE, "unknown", FAILED)
expect("ledger: it says the file may be missed", "ledger", moved, GONE, "fail", "touches neither ledger file", "may be missed", FAILED)
expect("ledger: with no entry named, n/a says so", "ledger", {**moved, "title": "x"}, GONE, "na", "may be missed", FAILED)
expect("ledger: ... and where the fetch works the row fails it", "ledger", {**moved, "title": "x"}, origin, "fail", "the ledger lost TD-002")
listed = pr(["docs/note.md", "docs/ledger/README.md"], [(ENTRY, "docs/note.md")], {"docs/ledger/README.md": "# Ledger\n\nMore.\n"})
expect("ledger: a pass says so too", "ledger", listed, GONE, "pass", "may be missed", FAILED)
expect("ledger: merged, no word of the fetch", "ledger", {**code, "title": "x", "state": "merged"}, GONE, "na", no=(FAILED,))
far = pr(["src/core.md"], [("rules/core.md", "src/core.md")])
expect("reach: a far-reaching file moved away, the fetch failing: unknown", "reach", far, GONE, "unknown", FAILED)

expect("reach: ... merged, its base being its own parent: a plain n/a", "reach", {**far, "state": "merged", "files": ["x.py"]}, GONE, "na", no=(FAILED,))
expect("reach: code alone, naming an entry, the fetch failing: unknown", "reach", code, GONE, "unknown", FAILED)
expect("reach: ... naming none: a plain n/a, since nothing is looked for", "reach", {**code, "title": "x"}, GONE, "na", no=(FAILED,))
expect("reach: ... the fetch working: a plain n/a", "reach", code, origin, "na", no=(FAILED,))

GATE = "**Blocked by:** decision (Pat)\n"
text = (root / ENTRY).read_text()
git("switch", "-q", "-C", "gated", NEW)
NEW = commit({ENTRY: text.replace("**Status:** Open\n", "**Status:** Open\n" + GATE)})
git("push", "-q", "-f", origin, "gated:main")
drops = pr([ENTRY], files={ENTRY: text})
expect("gates: a gate newer than the clone dropped, the fetch working: the row fails it", "gates", drops, origin, "fail", "drops decision (Pat)")
expect("gates: ... the fetch failing: unknown, never a pass", "gates", drops, GONE, "unknown", FAILED)
MOVED = "# Ledger\n\nLedgerboard: 4\nPeople: Pat\n"
git("switch", "-q", "-C", "old4", WAS)
WAS = commit({"docs/ledger/README.md": MOVED})
NEW = commit({ENTRY: text.replace("**Status:** Open\n", "**Status:** Open\n" + GATE) + "\n**Ask:** Shall we?\n\n**Answers:** Go | No\n"})
git("push", "-q", "-f", origin, "old4:main")
drops = pr([ENTRY], files={ENTRY: text})
expect("gates: the same in a moved repo, the fetch working: fail", "gates", drops, origin, "fail", "drops decision (Pat)")
expect("gates: ... the fetch failing: unknown, never a pass", "gates", drops, GONE, "unknown", FAILED)
plain = pr([ENTRY], files={ENTRY: (root / ENTRY).read_text() + "\nMore.\n"})
expect("gates: no origin to fetch from: judged by what the clone holds", "gates", {**plain, "head_sha": NEW}, None, "pass", no=(FAILED,))

git("switch", "-q", "-C", "far", WAS)
WAS = commit({ENTRY: text.replace("**Status:** Open\n", "**Status:** Open\n**Part of:** TD-001\n"), "rules/core.md": "a rule\n",
              "docs/reviews/TD-001.md": "# Review record: TD-001\n\n**Reach:** far-reaching — r\n**Go by:** Pat\n"})
NEW = commit({"y.py": "1\n"})
git("push", "-q", "-f", origin, "far:main")
by_pat = pr(["rules/core.md"], files={"rules/core.md": "another\n"})
expect("reach: a Go by a person, the fetch working: pass", "reach", by_pat, origin, "pass", "Go is by Pat")
expect("reach: ... the fetch failing: unknown, never a pass", "reach", by_pat, GONE, "unknown", FAILED)

for rule, was in (("board", "na"), ("gates", "na"), ("sources", "na"), ("person", "na")):
    expect(f"{rule}: code alone, the fetch failing: n/a, not held up, saying it was not checked", rule, code, GONE, was, "not checked", FAILED)
    expect(f"{rule}: ... the fetch working: a plain n/a", rule, code, origin, "na", no=("not checked",))
    expect(f"{rule}: ... no origin to fetch from: a plain n/a", rule, code, None, "na", no=("not checked",))
    expect(f"{rule}: ... merged: a plain n/a, since its base is its own parent", rule, {**code, "state": "merged"}, GONE, "na", no=("not checked",))
print(f"\n{passed} passed, {failed} failed")
sys.exit(bool(failed))
PY
