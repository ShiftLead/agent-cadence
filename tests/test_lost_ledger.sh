#!/usr/bin/env bash
# TD-479: the cadence check where git lists a ledger file and cannot read it, its object lost or damaged: that is not a
# ledger that is not there. The `ledger` and `sources` rows are unknown, for a one-file ledger and for a split one; so is
# the name a repo gives its entries (check_cadence.py ledger_names); the rank file is found by the listing (rank_file).
# So is the `gates` row, for a file of the ledger or of the board, in a repo that has moved and in one that has not (TD-488).
# So do the readers outside the check (TD-489): the ids a commit holds (ledger_next_id.py ids_at), `ledger.py --check --since`,
# the ledger writers' base, and `forge.py in-flight`. And ledger.py's git_io(), which they read through: one lost file never hides another beside it.
# And a file whose name is not UTF-8 is no lost one: each listing gives it the same name, and it is read by it (TD-555).
# So does the reader of another repo's ledger, for a blocker there (Roster._repo, TD-503).
# Offline: temp git repos, a stub forge, a temp HOME; no date is judged (TD-24).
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
import contextlib
import io
import os
import subprocess
import sys
from pathlib import Path

scripts, tmp = sys.argv[1:]
sys.path.insert(0, scripts)
import check_cadence as C
import ledger as L
import ledger_next_id as X

passed = failed = 0


def check(what, good, got=""):
    global passed, failed
    passed, failed = passed + bool(good), failed + (not good)
    print(f"{'PASS' if good else 'FAIL'}: {what}" + ("" if good else f": {got}"))


class Stub:
    cli, name = "gh", "github"

    def ref(self, n):
        return f"#{n}"

    def missing(self):
        return None


C.load_forge(tmp)   # imports forge.py; what forge it finds is replaced
C.FORGE = Stub()
REAL_PRS, REAL_TAKES = X.read_prs, X.counter_takes
X.read_prs = lambda *_a, **_k: ({}, [])   # no other open PR
X.counter_takes = lambda _r: ({}, "")   # and no counter


def git(*args, cwd=None):
    r = subprocess.run(["git", *args], cwd=cwd or os.getcwd(), capture_output=True, text=True, check=False)
    assert r.returncode == 0, (args, r.stderr)
    return r.stdout.strip()


def commit(changes, on=None):
    if on:
        git("checkout", "-q", "-f", "--detach", on)
    for path, text in changes.items():
        os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
        Path(path).write_text(text)
    git("add", "-A")
    git("commit", "-qm", "c")
    return git("rev-parse", "HEAD")


def repo(name, files):
    """A repo whose origin/main holds ``files``; the process then works in it."""
    root = os.path.join(tmp, name)
    git("init", "-q", "-b", "main", root, cwd=tmp)
    os.chdir(root)
    C._FETCHED, C._UNFETCHED = {root}, {}
    base = commit(files)
    git("update-ref", "refs/remotes/origin/main", base)
    return base


@contextlib.contextmanager
def broken(spec, damaged=False):
    """The loose object ``spec`` names taken out of the repo, or with ``damaged`` left there and no longer readable."""
    oid = git("rev-parse", spec)
    path = Path(f".git/objects/{oid[:2]}/{oid[2:]}")
    kept = path.with_suffix(".kept")
    path.rename(kept)
    if damaged:
        path.write_bytes(b"not an object")
    try:
        yield
    finally:
        path.unlink(missing_ok=True)
        kept.rename(path)


def pull(sha, title="tidy", state="open", files=None):
    files = files or git("diff", "--name-only", "origin/main", sha).splitlines()
    return {"number": 5, "ref": "#5", "url": "u", "state": state, "head_sha": sha, "merge_sha": sha, "files": files, "title": title}


def rowed(rule, p):
    (got,) = C._pr_rows(p, os.getcwd(), (rule,))   # which makes a row that trips unknown
    return got


def expect(what, rule, p, status, *words):
    got = rowed(rule, p)
    check(what, got["status"] == status and all(w in got["detail"] for w in words), got)


def entry(tid, more="", body=""):
    return (f"## {tid}: entry\n\n**Priority:** Medium\n**Type:** debt\n**Added:** 2026-01-01\n**Status:** Open\n{more}"
            f"**Location:** x\n\n**Why:** y\n{body}\n")


GATED = entry("TD-002", "**Blocked by:** event (paged)\n", '\n**Event (paged):** it pages.\ncheck: host-log pager "page"\n')
V1, ARCH, V2 = "docs/technical_debt.md", "docs/technical_debt_archive.md", "docs/ledger"

# --- 1. a one-file ledger
base = repo("onefile", {V1: "# ledger\n\nPrefix: SL\n\n" + entry("SL-001"), ARCH: "# archive\n", "docs/a.md": "a\n", "docs/z.md": "z\n"})
head = commit({V1: Path(V1).read_text() + GATED, ARCH: "# archive\n\nmore\n", "docs/a.md": "aa\n"})
p = pull(head)
expect("whole: the sources row fails a gate whose source nothing declares", "sources", p, "fail", "names source pager")
expect("whole: the ledger row has read the ledger", "ledger", p, "fail", "TD-002: its event (paged) gate")
for how in (False, True):
    said = "damaged" if how else "lost"
    with broken(f"{head}:{V1}", how):
        expect(f"the ledger {said} at the head: the sources row is unknown, naming it", "sources", p, "unknown", f"git cannot read {V1} at {head}")
        expect(f"the ledger {said} at the head: the ledger row too", "ledger", p, "unknown", f"git cannot read {V1} at {head}")
    with broken(f"{head}:docs/a.md", how):
        expect(f"another file of docs/ {said}: the ledger is read still", "sources", p, "fail", "names source pager")
with broken(f"{base}:{V1}"):
    expect("the ledger lost at the base: the ledger row is unknown", "ledger", p, "unknown", f"git cannot read {V1} at {base}")
with broken(f"{head}:{ARCH}"):
    expect("the archive lost: the ledger row is unknown", "ledger", p, "unknown", f"git cannot read {ARCH} at {head}")
with broken(f"{head}:docs"):
    for rule in ("sources", "ledger"):
        expect(f"docs/ itself lost: the {rule} row is unknown", rule, {**p, "files": [V1]}, "unknown", "git cannot")
ahead = commit({V1: Path(V1).read_text() + "\nOn main alone.\n"}, on=base)
git("update-ref", "refs/remotes/origin/main", ahead)
with broken(f"{ahead}:{V1}"):
    expect("the ledger lost on the default branch alone: whether a new id is there already is unknown", "ledger", p, "unknown",
           f"git cannot read {V1} at origin/main")
git("update-ref", "refs/remotes/origin/main", base)
git("checkout", "-q", "-f", "--detach", base)
git("rm", "-q", "-r", "docs")
none = commit({"b.md": "b\n"})
gone = pull(none, files=[V1, ARCH])
check("a ledger the head does not have is one that is not there, so what it held open is lost (TD-499)",
      rowed("ledger", gone)["status"] == "fail" and "the ledger lost SL-001:" in rowed("ledger", gone)["detail"]
      and rowed("sources", gone)["status"] == "pass", (rowed("ledger", gone), rowed("sources", gone)))

# the repo's own name for its entries
root = os.getcwd()
check("ledger_names: a whole ledger gives its prefix", C.ledger_names(root, head) == ("SL", "TD"), C.ledger_names(root, head))
check("a ref this clone does not have gives TD alone", C.ledger_names(root, "0" * 40) == ("TD",), C.ledger_names(root, "0" * 40))
with broken(f"{head}:{V1}"):
    try:
        got = C.ledger_names(root, head)
    except C.Unreadable as e:
        got = str(e)
    check("a ledger that is lost gives no name, and says so", got == f"git cannot read {V1} at {head}", got)
    real, C.pr_at = C.pr_at, lambda *_: (pull(head, "SL-001: work", files=["x.py"]), None)
    try:
        got = C.check_pr(5, root, ("ledger",))
    finally:
        C.pr_at = real
    check("so a PR whose title names an entry is unknown, not one that names none", got["verdict"] == "unknown"
          and "the repo's name for its entries was not read" in got["rows"][0]["detail"], got)
with broken(f"{base}:{V1}"):
    err, argv, real = io.StringIO(), sys.argv, C.select_prs
    sys.argv, C.select_prs = ["check_cadence.py", "--since", "7d"], lambda _a: []
    load, C.load_forge = C.load_forge, lambda _r: None
    try:
        with contextlib.redirect_stderr(err), contextlib.redirect_stdout(io.StringIO()):
            rc = C.main()
    finally:
        sys.argv, C.select_prs, C.load_forge = argv, real, load
    check("the week's check cannot check, exit 2", rc == 2 and f"git cannot read {V1}" in err.getvalue(), (rc, err.getvalue()))
check("rank_file: a one-file ledger's", C.rank_file(root, p) == "docs/technical_debt_rank.yml", C.rank_file(root, p))

# --- 2. a split ledger
base = repo("split", {f"{V2}/README.md": "# Ledger\n\nLedgerboard: 2\nPrefix: SL\n", f"{V2}/SL-001.md": entry("SL-001"),
                      f"{V2}/archive/SL-003.md": entry("SL-003"), "docs/z.md": "z\n"})
head, root = commit({f"{V2}/SL-001.md": entry("SL-001") + "\nMore.\n"}), os.getcwd()
p = pull(head)
expect("a split ledger, whole: the sources row passes", "sources", p, "pass")
for path in ("README.md", "SL-001.md", "archive/SL-003.md"):
    with broken(f"{head}:{V2}/{path}"):
        for rule in ("sources", "ledger"):
            expect(f"a split ledger's {path} lost: the {rule} row is unknown", rule, p, "unknown", f"git cannot read {V2}/{path} at {head}")
with broken(f"{head}:{V2}/README.md"):
    try:
        got = C.ledger_names(root, head)
    except C.Unreadable as e:
        got = str(e)
    check("its README.md lost: no name either", got == f"git cannot read {V2}/README.md at {head}", got)
with broken(f"{head}:{V2}"):
    check("rank_file: docs/ledger/ lost is a split ledger still", C.rank_file(root, p) == f"{V2}/rank.yml", C.rank_file(root, p))
elsewhere = {**p, "head_sha": "0" * 40}
got = C.pr_ids(elsewhere, root)
check("pr_ids: a commit this clone does not have is passed over, and the default branch's names stand", got == (("SL", "TD"), {1: "SL-001", 3: "SL-003"}), got)
new = f"{V2}/unnumbered/2026-01-01-0123abcd.md"
held = commit({new: "# no number yet\n"})
with broken(f"{held}:{new}"):
    expect("an entry with no number yet lost: the ledger row is unknown", "ledger", pull(held), "unknown", f"git cannot read {new} at {held}")

# --- 3. the gates row: a question for the person taken away, where a file that says so is lost
ASKS, ITEM = "**Blocked by:** decision (Pat)\n", "docs/user_attention/2026-01-01-0123abcd.md"
BOARD = {"docs/user_attention/README.md": "# Board\n\nPeople: Pat\n", ITEM: "- [ ] **2026-01-01** (session x) — A note\n  Kind: fyi\n"}
for name, path, top in (("a one-file ledger", V1, "# ledger\n\n"), ("a split ledger", f"{V2}/TD-001.md", "")):
    shared = {**BOARD, "docs/z.md": "z\n"} | ({ARCH: "# archive\n"} if top else {f"{V2}/README.md": "# Ledger\n\nLedgerboard: 2\n"})
    base = repo(f"gates-{len(top)}", {path: top + entry("TD-001", ASKS), **shared})
    head = commit({path: top + entry("TD-001")})
    p = pull(head)
    merged = {**p, "state": "merged"}
    expect(f"{name}, whole: the gates row fails a question taken away", "gates", p, "fail", "TD-001", "decision (Pat)")
    for how in (False, True):
        said = "damaged" if how else "lost"
        for end, sha in (("base", base), ("head", head)):
            with broken(f"{sha}:{path}", how):
                expect(f"{name} {said} at the {end}: the gates row is unknown, naming it", "gates", p, "unknown", f"git cannot read {path} at {sha}")
    with broken(f"{head}:{path}"):
        expect(f"{name} lost at the head of a merged pull request: unknown too", "gates", merged, "unknown", f"git cannot read {path} at {head}")
    for other in (ARCH if top else f"{V2}/README.md", *BOARD):   # the same object at both ends
        with broken(f"{head}:{other}"):
            expect(f"{name}, {other} lost: the gates row is unknown", "gates", p, "unknown", f"git cannot read {other} at ")
    with broken(f"{head}:docs/z.md"):
        expect(f"{name}, a file no gate is read from lost: the gates row judges as ever", "gates", p, "fail", "TD-001")
    git("checkout", "-q", "-f", "--detach", base)
    git("rm", "-q", path)
    away = commit({"b.md": "b\n"})
    got = rowed("gates", pull(away, files=[path]))
    check(f"{name}, the entry not there at the head: read as not there", got["status"] == "pass", got)

moved = "# Ledger\n\nLedgerboard: 4\nPeople: Pat\n"
base = repo("gates-moved", {f"{V2}/README.md": moved, f"{V2}/TD-001.md": entry("TD-001", ASKS)})
head = commit({f"{V2}/TD-001.md": entry("TD-001")})
p = pull(head)
expect("a moved repo, whole: the gates row fails a question taken away", "gates", p, "fail", "TD-001")
for sha in (base, head):
    for path in ("README.md", "TD-001.md"):
        with broken(f"{sha}:{V2}/{path}"):
            expect(f"a moved repo's {path} lost at the {'base' if sha == base else 'head'}: unknown", "gates", p, "unknown", f"git cannot read {V2}/{path} at ")
new = f"{V2}/unnumbered/2026-01-01-0123abcd.md"
filed = commit({new: "# no number yet\n"}, on=base)
for path in (f"{V2}/TD-001.md", new):   # one it is judged against, and its own
    with broken(f"{filed}:{path}"):
        got = C.classify_direct(os.getcwd(), filed, "bot: file", [new])
        check(f"a direct commit of an entry with no number yet, {path} lost: it fails, naming it", got[0] == "fail" and f"git cannot read {path} at " in got[1], got)

# the tree the verdicts read, walked whole
repo("tree", {"docs/a.md": "a\n", "docs/b.md": "b\n"})
git("update-index", "--add", "--cacheinfo", f"160000,{git('rev-parse', 'HEAD')},docs/theme")
git("commit", "-qm", "a submodule")
sha = git("rev-parse", "HEAD")
got = C._DocsTree(os.getcwd(), sha).items()
check("a submodule under docs/ is no file that is lost", got == [("docs/a.md", "a\n"), ("docs/b.md", "b\n")], got)
with broken(f"{sha}:docs/b.md"):
    try:
        got = C._DocsTree(os.getcwd(), sha).items()
    except C.Unreadable as e:
        got = str(e)
    check("a walk of the whole tree gives no lost file as one with no text", got == f"git cannot read docs/b.md at {sha}", got)

# --- 4. the readers outside the check (TD-489), over a real origin
import forge as F

X.read_prs, X.counter_takes = REAL_PRS, REAL_TAKES


class Hub(Stub):
    """A forge with one open pull request, #7, on the branch ``topic``."""

    def open_prs(self, *_a):
        return [{"number": 7}]

    def head_ref(self, _n):
        return "refs/heads/topic"

    def prs_naming(self, *_a):
        return []


def said(fn, *args):
    """(what fn gives, all it printed)"""
    out = io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
        got = fn(*args)
    return got, out.getvalue()


def with_origin(name, files, more):
    """(main's commit, its child ``more`` makes, which the branch topic holds) of a repo whose origin has both; HEAD is topic."""
    base = repo(name, files)
    git("checkout", "-q", "-b", "topic")
    topic = commit(more)
    git("init", "-q", "--bare", "-b", "main", f"{tmp}/{name}.git")
    git("remote", "add", "origin", f"{tmp}/{name}.git")
    git("push", "-q", "origin", "main", "topic")
    return base, topic


SHAPES = (("one-file", {V1: "# ledger\n\n" + entry("TD-001"), ARCH: "# archive\n\n" + entry("TD-003")},
           {V1: "# ledger\n\n" + entry("TD-001") + entry("TD-002")}, V1, ARCH),
          ("split", {f"{V2}/README.md": "# Ledger\n\nLedgerboard: 2\n", f"{V2}/TD-001.md": entry("TD-001"),
                     f"{V2}/archive/TD-003.md": entry("TD-003")},
           {f"{V2}/TD-001.md": entry("TD-001", body="\nMore.\n"), f"{V2}/TD-002.md": entry("TD-002")},
           f"{V2}/TD-001.md", f"{V2}/archive/TD-003.md"))
for shape, files, more, live, arch in SHAPES:
    base, topic = with_origin(f"readers-{shape}", files, more)
    root = Path.cwd()

    # the ids a commit holds
    def prs(root=root):
        return X.read_prs(root, V1, ARCH, base=True, be=Hub())

    got = prs()
    check(f"{shape}, whole: the open pull request's ids are read", got[1] == [] and got[0][7]["head"] == {1, 2, 3} and got[0][7]["base"] == {1, 3}, got)
    with broken(f"{topic}:{live}"):
        got = prs()
        check(f"{shape}, lost at a pull request's head: it is unread, not one with no ids", got == ({}, [f"#7 (git cannot read {live} at refs/cadence/pr/7)"]), got)
    with broken(f"{base}:{live}"):
        got = prs()
        check(f"{shape}, lost at its merge-base: unread, with no base", got[0][7]["base"] is None
              and got[1] == [f"#7 (its merge-base: git cannot read {live} at {base})"], got)
        rc, out = said(X.main, ["--by", "t"])
        check(f"{shape}, lost on the default branch: no id is handed out", rc == 2 and f"git cannot read {live} at refs/remotes/origin/main" in out
              and git("ls-remote", "origin", X.COUNTER_REF) == "", (rc, out))
        rc, out = said(X.main, ["--show", "SL-001"])
        check(f"{shape}, lost there: --show says so, not that the name is not the repo's", rc == 2 and f"git cannot read {live}" in out, (rc, out))
    try:
        got = X.ids_at(root, "0" * 40, V1, ARCH)
    except L.LedgerUnread as e:
        got = str(e)
    check(f"{shape}: a commit git cannot list is not one that holds no id", got == f"git cannot list docs at {'0' * 40}", got)

    # ledger.py --check --since
    since = (L.main, ["--check", "--since", "origin/main"])
    rc, out = said(*since)
    check(f"{shape}, whole: --check --since judges", "ledger check:" in out, (rc, out))
    for path in (live, arch):
        with broken(f"{base}:{path}"):
            rc, out = said(*since)
            check(f"{shape}, {path} lost at the ref: --check --since cannot check", rc == 2 and f"git cannot read {path} at origin/main" in out, (rc, out))
    git("checkout", "-q", "main")   # main moves on, so where the edit started is not the ref's tip
    ahead = commit({live: Path(live).read_text() + "\nOn main.\n", arch: Path(arch).read_text() + "\nOn main.\n"})
    git("update-ref", "refs/remotes/origin/main", ahead)
    git("checkout", "-q", "topic")
    with broken(f"{base}:{arch}"):
        rc, out = said(*since)
        check(f"{shape}, the archive lost where the edit started: --check --since cannot check", rc == 2
              and f"git cannot read {arch} at {base}, where this edit started" in out, (rc, out))
    git("update-ref", "refs/remotes/origin/main", base)

    # forge.py in-flight
    def flight(tid="TD-001", root=root):
        lines, rc = F.in_flight(root, tid, Hub())
        return rc, "\n".join(lines)

    rc, out = flight()
    check(f"{shape}, whole: in-flight gives the Status", rc == 0 and "Status on origin/main: Open" in out, (rc, out))
    for path in (live, arch):
        with broken(f"{base}:{path}"):
            rc, out = flight()
            check(f"{shape}, {path} lost: in-flight cannot tell, and names it", rc == 2
                  and f"Status: cannot see — git cannot read {path} at origin/main" in out, (rc, out))
    with broken(f"{base}:docs"):
        rc, out = flight()
        check(f"{shape}, docs/ lost: in-flight says git cannot list it", rc == 2 and "git cannot list docs/ at origin/main" in out, (rc, out))
        rc, out = said(X.main, ["--show", "SL-001"])
        check(f"{shape}, docs/ lost: --show says git cannot list it", rc == 2 and "git cannot list docs at refs/remotes/origin/main" in out, (rc, out))

# a branch that may name an entry by a name only its own ledger has
base, topic = with_origin("branch", {f"{V2}/README.md": "# Ledger\n\nLedgerboard: 4\nPrefix: SL\n", f"{V2}/SL-001.md": entry("SL-001")},
                          {f"{V2}/SL-002.md": entry("SL-002")})
git("push", "-q", "origin", "topic:fix-sl-2")
got = F.in_flight(Path.cwd(), "SL-002", Hub())
check("a branch whose ledger holds the entry is on it", got[1] == 1 and "branch origin/fix-sl-2" in got[0], got)
with broken(f"{topic}:{V2}/SL-002.md"):
    got = F.in_flight(Path.cwd(), "SL-002", Hub())
    check("that ledger lost: whether the branch is on it is not known", got[1] == 2 and any(
        x.startswith("branch origin/fix-sl-2: cannot see") for x in got[0]), got)

with broken(f"{topic}:docs"):
    got = F.in_flight(Path.cwd(), "SL-002", Hub())
    check("that branch's docs/ lost: not known either", got[1] == 2 and any(x.startswith("branch origin/fix-sl-2: cannot see") for x in got[0]), got)

# the writers' base: a write is refused, and nothing is written
_, files, more, live, arch = SHAPES[1]
base, topic = with_origin("writers", {**files, f"{V2}/rank.yml": "order: []\n"}, more)
note = (L.main, ["note", "TD-002", "a note"])
for path in (f"{V2}/README.md", live, arch, f"{V2}/rank.yml"):
    with broken(f"{base}:{path}"):
        rc, out = said(*note)
        check(f"the writers' base, {path} lost: the write is refused, naming it", rc == 2 and f"git cannot read {path} at origin/main" in out
              and git("status", "--porcelain") == "", (rc, out, git("status", "--porcelain")))
for what, spec in (("archive/, a directory of it,", f"{base}:{V2}/archive"), ("its commit", base)):
    why = "git cannot read the commit origin/main names" if spec == base else "cannot list origin/main"
    with broken(spec):
        rc, out = said(*note)
        check(f"the writers' base, {what} lost: the write is refused", rc == 2 and "nothing was written" in out and why in out
              and "a note" not in Path(f"{V2}/TD-002.md").read_text(), (rc, out))
with broken(f"{base}:{live}"):
    w = L._Writer("note", Path.cwd() / V2, L.fs_io(), Path.cwd(), V2, ("", ""))
    try:
        got = w.lb_ledgers()
    except L.LBL.Unusable as e:
        got = str(e)
    check("lb_ledgers: no base without the file that is lost", got == f"git cannot read {live} at origin/main; nothing was written", got)
rc, out = said(*note)
check("the base whole: the write is made", rc == 0 and "a note" in Path(f"{V2}/TD-002.md").read_text(), (rc, out))
git("checkout", "-q", "-f", "topic")
git("update-ref", "-d", "refs/remotes/origin/main")
rc, out = said(*note)
check("no default branch fetched: the write is made still", rc == 0, (rc, out))
git("remote", "remove", "origin")
got = F.in_flight(Path.cwd(), "TD-001", Hub())
check("no default branch at all: in-flight says there is no ledger there, not that git failed", got[1] == 2 and any("cannot see — no docs/" in x for x in got[0]), got)

# --- 5. another repo's ledger, read for a blocker there (TD-503)
others = {"one": ({V1: "# ledger\n\nPrefix: SL\n\n" + entry("SL-001"), ARCH: "# archive\n\n" + entry("SL-003")}, (V1, ARCH)),
          "two": ({f"{V2}/README.md": "# Ledger\n\nLedgerboard: 2\nPrefix: SL\n", f"{V2}/SL-001.md": entry("SL-001"),
                   f"{V2}/archive/SL-003.md": entry("SL-003")}, (f"{V2}/README.md", f"{V2}/SL-001.md", f"{V2}/archive/SL-003.md"))}
Path(os.environ["AGENT_CADENCE_REG_DIR"], "repos.txt").write_text("".join(f"{tmp}/{n}\n" for n in others))
for name, (files, paths) in others.items():
    repo(name, files)
    other = Path.cwd()
    repo(f"asks-{name}", {f"{V2}/README.md": "# Ledger\n\nLedgerboard: 2\n", f"{V2}/TD-001.md": entry("TD-001"),
                          f"{V2}/TD-002.md": entry("TD-002", f"**Blocked by:** {name}#SL-003\n")})
    asks = Path.cwd()
    gone = f"{name}#SL-009"

    def lost_there(path, where, item, other=other, asks=asks):
        """What the readers and ``set`` say of a blocker ``item`` while the other repo's ``path`` is lost."""
        st = L.Roster().state(other, item.partition("#")[2])
        check(f"{other.name}, {path} lost {where}: {item} is unresolved, not missing, and why is said", st["state"] == "unresolved"
              and not st["missing"] and f"cannot read {path} " in st["why"] and where in st["why"], st)
        os.chdir(asks)
        rc, out = said(L.main, ["set", "TD-001", "--blocked-by", item])
        check(f"{other.name}, {path} lost {where}: set writes the block, with a note", rc == 0 and "set: note — " in out
              and f"**Blocked by:** {item}\n" in Path(f"{V2}/TD-001.md").read_text(), (rc, out))
        git("checkout", "-q", "-f", "--", ".")
        check(f"{other.name}, {path} lost {where}: set does not say {item} is not there", " has no SL-" not in out
              and "is no prefix of" not in out and f"cannot read {path} " in out, (rc, out))

    rc, out = said(L.main, ["--check"])
    check(f"{name}, whole: a blocker archived there is read as archived", f"every blocker is archived ({name}#SL-003)" in out and "cannot resolve" not in out, (rc, out))
    rc, out = said(L.main, ["set", "TD-001", "--blocked-by", gone])
    check(f"{name}, whole: a blocker it does not have is refused as missing", rc == 1 and f"has no {gone[4:]} in its ledger" in out, (rc, out))
    for path in paths:
        os.chdir(other)
        with broken(f"HEAD:{path}"):
            os.chdir(asks)
            rc, out = said(L.main, ["--check"])
            check(f"{name}, {path} lost: --check says its ledger was not read", rc == 1 and f"⚠ TD-002: cannot resolve {name}#SL-003" in out
                  and f"git cannot read {path} at origin/main" in out and "has no SL-003" not in out, (rc, out))
            lost_there(path, "at origin/main", f"{name}#SL-003")
            if not path.endswith("README.md") and path != V1:
                got = L.Roster()._repo(other)["prefixes"]
                check(f"{name}, {path} lost: the name it gives its entries is known still", got == ("SL", "TD"), got)
            os.chdir(other)   # where broken() puts the object back
    git("update-ref", "-d", "refs/remotes/origin/main")   # never fetched: its working tree is read
    for path in paths:
        os.chdir(other)
        Path(path).rename(f"{path}.kept")
        Path(path).symlink_to("nowhere")   # listed, and no text to read, for root too
        lost_there(path, "in the working tree", f"{name}#SL-003")
        os.chdir(other)
        Path(f"{path}.kept").replace(path)
    os.chdir(asks)

repo("later", {f"{V2}/README.md": "# Ledger\n\nLedgerboard: 99\n", f"{V2}/TD-001.md": entry("TD-001")})
with broken(f"HEAD:{V2}/TD-001.md"):
    st = L.Roster().state(Path.cwd(), "TD-001")
    check("a newer format with a file lost: the format is the reason given", "99" in st["why"] and "cannot read" not in st["why"]
          and st["state"] == "unresolved" and not st["missing"], st)

# --- 6. git_io(): what one lost file does to the others of its directory
repo("dir", {f"d/{n}.md": f"{n}\r\n" for n in "abcde"} | {"d/empty.md": ""})
whole = {f"d/{n}.md": f"{n}\n" for n in "abcde"} | {"d/empty.md": ""}
for how in (False, True):
    for bad in (("b",), ("a", "c", "e")):
        with contextlib.ExitStack() as stack:
            for n in bad:
                stack.enter_context(broken(f"HEAD:d/{n}.md", how))
            want = {k: None if k[2:-3] in bad else v for k, v in whole.items()}
            for first in whole:   # whichever is asked for first
                read = L.git_io(Path.cwd(), "HEAD", "d")[1]
                got = {first: read(first)} | {k: read(k) for k in whole if k != first}
                if got != want:
                    break
            check(f"git_io: {', '.join(bad)} {'damaged' if how else 'lost'}, and the rest are read", got == want, (first, got))
asked, real = [], L._blob_texts
L._blob_texts = lambda _root, oids: asked.append(len(oids))   # git that does not end in time
read = L.git_io(Path.cwd(), "HEAD", "d")[1]
got = [read(k) for k in whole]
L._blob_texts = real
check("git_io: a git that does not answer is asked once, and no file is read", got == [None] * 6 and asked == [6], (got, asked))
oids = [git("rev-parse", f"HEAD:d/{n}.md") for n in "ab"]
run = subprocess.run
answer = run(["git", "cat-file", "--batch"], input="".join(f"{x}\n" for x in oids).encode(), capture_output=True, check=True).stdout
for cut in (1, 2, 4):   # the last newline, and into the text
    L.subprocess.run = lambda *_a, _n=cut, **_k: subprocess.CompletedProcess([], 128, answer[:-_n], b"")
    try:
        got = L._blob_texts(Path.cwd(), oids)
    finally:
        L.subprocess.run = run
    check(f"_blob_texts: an answer cut {cut} short gives the whole files alone", got == ["a\n"], got)

# --- 7. a file whose name is not UTF-8 (TD-555): it has one name in every listing, and is read by it
odd = os.fsdecode(b"caf\xe9.md")


def takes_odd():
    try:
        Path(tmp, odd).write_text("")
    except OSError:
        return False
    return odd in os.listdir(tmp)


def strictly(script, *args):
    """(the exit code, all it printed) of a script whose stdout refuses what is no UTF-8, as it does in most locales."""
    r = subprocess.run([sys.executable, f"{scripts}/{script}", *args], capture_output=True, check=False,
                       env={**os.environ, "PYTHONIOENCODING": "utf-8:strict", "CADENCE_FORGE": "none"})
    return r.returncode, (r.stdout + r.stderr).decode()


if takes_odd():
    repo("odd", {f"docs/{odd}": "a\n", f"docs/sub/{odd}": "b\n", "docs/c.md": "c\n"})
    want = {f"docs/{odd}": "a\n", f"docs/sub/{odd}": "b\n", "docs/c.md": "c\n"}
    try:
        got = dict(C._DocsTree(os.getcwd(), "HEAD").items())
    except C.Unreadable as e:
        got = ascii(e)
    check("a file under docs/ whose name is not UTF-8 is read through _DocsTree", got == want, ascii(got))
    ls, read = L.git_io(Path.cwd(), "HEAD", "docs")
    check("git_io names it as the file system does", ls("docs") == L.fs_io()[0]("docs") and read(f"docs/{odd}") == "a\n", ascii(ls("docs")))
    old = git("rev-parse", "HEAD")
    new = commit({f"docs/{odd}": "a, changed\n"})
    git("config", "core.quotePath", "false")
    got = C._unseen_change(os.getcwd(), old, new, C._DocsTree(os.getcwd(), new), [f"docs/{odd}"])
    check("a change of it is seen whole, under core.quotePath = false", got is None, ascii(got))
    Path("docs", odd).write_text("not committed\n")
    got = C._judge_worktree({}, os.getcwd(), os.getcwd(), "main")
    check("a worktree where it is changed is not clean, under core.quotePath = false", "1 modified/untracked file(s)" in got["detail"], got)

    # what names such a file on stdout: the byte is a ?, and the line is said
    named = f"{V2}/archive/{odd}"
    repo("odd-there", {f"{V2}/README.md": "# Ledger\n\nLedgerboard: 2\nPrefix: SL\n", f"{V2}/SL-001.md": entry("SL-001"), named: "x\n"})
    there = Path.cwd()
    Path(os.environ["AGENT_CADENCE_REG_DIR"], "repos.txt").write_text(f"{there}\n")
    repo("odd-asks", {f"{V2}/README.md": "# Ledger\n\nLedgerboard: 2\n",
                      f"{V2}/TD-001.md": entry("TD-001", "**Blocked by:** odd-there#SL-001\n")})
    asks = Path.cwd()
    os.chdir(there)
    with broken(f"HEAD:{named}"):
        got = strictly("forge.py", "in-flight", "SL-001")
        check("forge.py in-flight names a lost file of the ledger by such a name", got[0] == 2 and "git cannot read docs/ledger/archive/caf?.md at origin/main" in got[1], got)
        os.chdir(asks)
        got = strictly("ledger.py", "--check")
        check("ledger.py --check names it, lost in another repo", "git cannot read docs/ledger/archive/caf?.md at origin/main" in got[1] and "Traceback" not in got[1], got)
        os.chdir(there)
else:
    print("SKIP: this file system takes no file name that is not UTF-8")

print(f"test_lost_ledger.sh: {passed} passed, {failed} failed")
sys.exit(failed > 0)
PY
