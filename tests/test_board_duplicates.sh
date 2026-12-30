#!/usr/bin/env bash
# TD-466: for each kind of duplicate the attention report names, doing what its line says settles it: the report then
# names no problem, and the cadence check's `board` row passes the change. The files and lines to take out are read off
# the printed line itself. Then what the row does not let go, or names with a ⚠.
# Offline: temp git repos; HOME/XDG_CONFIG_HOME are temp; dates derive from the run date (TD-24).
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
export TZ=UTC
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset SHIFTLEAD_SESSION CADENCE_REPO_ROOT
python3 - "$DC/files/scripts" "$TMP" <<'PY'
import re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from datetime import date, timedelta
from pathlib import Path
scripts, tmp = sys.argv[1], Path(sys.argv[2])
sys.path.insert(0, scripts)
import check_cadence as C
import ledgerboard as lb

T = date.today(); P = T - timedelta(3); F = T + timedelta(9); OLD = T - timedelta(45)
V2 = "# board\n\nPeople: Pat\n\n"
STUB, ARCH, D = C.BOARD_STUB, C.BOARD_V2_ARCHIVE, C.BOARD_DIR

def git(root, *a):
    return subprocess.run(["git", "-C", str(root), *a], check=True, capture_output=True, text=True).stdout.strip()

def write(root, files):
    for name, text in files.items():
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_text(text)

def repo(name, files):
    root = tmp / re.sub(r"\W+", "-", name); root.mkdir()
    git(root, "init", "-q", "-b", "main"); write(root, files)
    git(root, "add", "-A"); git(root, "commit", "-qm", "base")
    git(root, "update-ref", "refs/remotes/origin/main", "HEAD"); git(root, "switch", "-q", "-c", "topic")
    return root

def note_of(root):
    r = subprocess.run([sys.executable, f"{scripts}/nudge_user_attention.py", "--report", "--board", str(root / STUB)],
                       capture_output=True, text=True, check=False)
    if r.returncode:
        raise RuntimeError(f"the report failed: {r.stderr[-300:]}")
    return next((ln for ln in r.stdout.splitlines() if "board problem(s)" in ln), "")

def row(root, renames=False):
    """The row on HEAD; with ``renames``, its files as a code host lists them, a renamed one by its new name alone."""
    git(root, "add", "-A"); git(root, "commit", "-qm", "settle")
    sha = git(root, "rev-parse", "HEAD")
    files = git(root, "diff", "--name-only", "--no-renames", "origin/main..HEAD").split()
    if renames:
        whole, files = files, git(root, "diff", "--name-only", "--find-renames", "origin/main..HEAD").split()
        assert len(files) < len(whole), f"git sees no rename: {files}"
    r = C.row_board({"state": "open", "head_sha": sha, "merge_sha": None, "files": files}, str(root))
    return r["status"], r["detail"]

def follow(root, line, keep=0, noted=False):
    """Do what the printed line says, reading what to take out off it."""
    if "`git rm` every file named but the one read" in line:
        read, held = re.search(r"— (\S+): duplicate: \S+ is held by \d+ files \(([^)]*)\)", line).groups()
        git(root, "rm", "-q", *(f"{D}/{f}" for f in held.split(", ") if f != read))
    elif "keep one of the lines named" in line and "delete the others, each with its detail lines" in line:
        named = [x.rsplit(":", 1) for x in re.search(r"lines[^(]*\(([^)]*)\)", line)[1].split(", ")]
        kept, at = root / "docs" / named[keep][0], int(named[keep][1])
        notes = []
        for name, n in sorted((x for i, x in enumerate(named) if i != keep), key=lambda x: -int(x[1])):
            path = root / "docs" / name
            lines = path.read_text().splitlines(keepends=True)
            end = int(n)
            while end < len(lines) and lines[end].startswith("  "):
                end += 1
            if noted:
                notes = [f"  - **Other copy:** {lines[int(n) - 1].split('] ', 1)[1]}", *lines[int(n):end], *notes]
            del lines[int(n) - 1:end]
            path.write_text("".join(lines))
            at -= (end - int(n) + 1) if path == kept and int(n) < at else 0
        if notes:
            assert "note under it a copy that alone holds a reply or detail" in line, line
            lines = kept.read_text().splitlines(keepends=True)
            while at < len(lines) and lines[at].startswith("  "):
                at += 1
            kept.write_text("".join([*lines[:at], *notes, *lines[at:]]))
    else:
        raise RuntimeError(f"the line names no cure: {line!r}")

def settles(name, files, keep=0, needle="", noted=False):
    root = repo(name, files)
    line = note_of(root)
    follow(root, line, keep, noted)
    after, (st, why) = note_of(root), row(root)
    return not after and st == "pass" and needle in why, name, f"{line} | after: {after} | {st} {why}"

def judged(name, files, head, want, needle, renames=False):
    root = repo(name, files); git(root, "rm", "-rq", "docs"); write(root, head)
    st, why = row(root, renames)
    return st == want and needle in why, name, f"{st} {why}"

def git_cannot_compare():
    root = repo("git cannot compare", {**v3, a: done}); git(root, "rm", "-q", a)
    real = C.git
    def broken(args, **kw):
        return None if args[0] == "diff" and "--diff-filter=D" in args and kw.get("cwd") == str(root) else real(args, **kw)
    C.git = broken   # the other cases, in their own repos, read as before
    try:
        st, why = row(root)
    finally:
        C.git = real
    return st == "unknown" and "git cannot say" in why, "TD-475: where git cannot say what went, the row is unknown, never a pass", f"{st} {why}"

def unlisted(name, state, sha, want, needle, listed="docs/x.md"):
    """TD-485: a PR whose list names no file of the board, and whose commits cannot be compared; ``sha`` None: git fails to."""
    root = repo(f"unlisted {name}", v3)
    head, real = sha or git(root, "commit-tree", "-p", "HEAD", "-m", "x", "HEAD^{tree}"), C.git
    def broken(args, **kw):
        return None if args[0] == "diff" and kw.get("cwd") == str(root) else real(args, **kw)
    if sha is None:
        C.git = broken
    try:
        r = C.row_board({"state": state, "head_sha": head, "merge_sha": head, "files": [listed]}, str(root))
    finally:
        C.git = real
    return r["status"] == want and needle in r["detail"], f"TD-485: no file of the board listed, {name}: {want}", f"{r}"

def advice_only_for_duplicates():
    root = repo("other problem", {**v3, f"{D}/{iid}.md": "no item\n"})
    line = note_of(root)
    return "board problem(s)" in line and "a duplicate:" not in line, "a problem that is no duplicate gets no duplicate's cure", line

dated = f"- [ ] {P} (n/a) — a twin."
two_open = f"{dated} Due: {F}.\n  - **Context:** the same.\n{dated} Due: {P}.\n  - **Context:** the same.\n- [ ] {P} (n/a) — another.\n"
shut = f"- [x] {P} (n/a) — a twin. Closed: {T}\n"
iid = f"{P}-0000000a"
item = lb.item_file("rotate the key", F.isoformat(), P.isoformat(), "aa", "h", "TD-1")
done, before = (lb.edit_item(item, "done", today=d, why="x") for d in (T, OLD))
said = lb.edit_item(item, "reply", reply="not yet", by="Pat", today=T)
v3 = {STUB: lb.board_stub("board", "user_attention"), f"{D}/README.md": "# board\n\nLedgerboard: 3\n\nPeople: Pat\n"}
o, a, b = (f"{D}/{x}" for x in (lb.item_path(iid), lb.item_path(iid, T.isoformat()), lb.item_path(iid, OLD.isoformat())))
o2 = f"{D}/{lb.item_path(f'{P}-0000000b')}"   # another item's file
answer = f"{dated} Due: {F}. Decided: go (by Pat) ({T}).\n"
block = f"{dated} Due: {F}.\n  - **Context:** only here.\n"
reply = f"{dated} Due: {F}. — Sam, {T}: not yet.\n"
assert lb._parse_open(reply, warn=False)[0].replies, reply
plain, other = f"{dated} Due: {F}.\n", f"- [ ] {P} (n/a) — another.\n"
note = f"  - **Other copy:** {P} (n/a) — a twin. Due: {F}.\n  - **Context:** only here.\n"
undated_shut = "- [x] a twin.\n"
cases = [
    lambda: settles("one file: two open lines of one id, the first kept", {STUB: V2 + two_open}, 0, "1 open copy(ies)"),
    lambda: settles("one file: two open lines of one id, the second kept", {STUB: V2 + two_open}, 1, "differ from the one kept"),
    lambda: settles("one file: three open lines of one id", {STUB: V2 + dated + "\n" + two_open}, 1, "2 open copy(ies)"),
    lambda: settles("one file: two open lines with no date", {STUB: V2 + "- [ ] a twin.\n- [ ] a twin.\n"}, 0, "still refuses the head"),
    lambda: settles("one file: two closed lines of one id", {STUB: V2 + shut + shut}, 0, "1 closed copy(ies)"),
    lambda: settles("one file: a closed line on the board and in its archive", {STUB: V2 + shut, ARCH: "# archive\n\n" + shut}, 1, "1 closed copy(ies)"),
    lambda: settles("one file: two closed lines with no date", {STUB: V2 + undated_shut * 2}, 0, "still refuses the head"),
    lambda: settles("directory: an item open and archived", {**v3, o: item, a: done}),
    lambda: settles("directory: an item archived in two months", {**v3, a: done, b: before}),
    lambda: settles("directory: an item in all three", {**v3, o: item, a: done, b: before}),
    lambda: settles("directory: the open copy alone holds a reply, so the row names it", {**v3, o: said, a: done}, 0, "alone held a reply"),
    lambda: settles("directory: the open copy alone holds an answer", {**v3, o: lb.edit_item(item, "decide", answer="go", by="Pat", today=T), a: done}, 0, "alone held a Decided:"),
    lambda: settles("directory: the open copy alone holds detail", {**v3, o: item.rstrip("\n") + "\n\n- **Context:** more.\n", a: done}, 0, "alone held detail lines"),
    lambda: settles("one file: undated copies that differ in their Due:", {STUB: V2 + f"- [ ] a twin. Due: {F}.\n- [ ] a twin. Due: {P}.\n"}, 0, "still refuses the head"),
    lambda: settles("one file: one copy answered, the other with detail", {STUB: V2 + block + answer}, 1, "1 open copy(ies)", noted=True),
    lambda: settles("one file: one copy answered, the other replied to", {STUB: V2 + answer + reply}, 0, "1 open copy(ies)", noted=True),
    lambda: settles("one file: three copies, two noted under the answered one", {STUB: V2 + block + answer + reply}, 1, "2 open copy(ies)", noted=True),
    lambda: judged("a reply dropped and not noted fails", {STUB: V2 + answer + reply}, {STUB: V2 + answer}, "fail", "alone holds a reply"),
    lambda: judged("an answer noted and not kept fails", {STUB: V2 + answer + reply},
                   {STUB: V2 + reply + f"  - **Other copy:** {answer[6:]}"}, "fail", "alone holds a Decided:"),
    lambda: judged("a plain copy and one with detail beside the answered one, both noted", {STUB: V2 + answer + plain + block},
                   {STUB: V2 + answer + f"  - **Other copy:** {plain[6:]}" + note}, "pass", "2 open copy(ies)"),
    lambda: judged("the same, the one with detail noted alone", {STUB: V2 + answer + plain + block}, {STUB: V2 + answer + note}, "pass", "2 open copy(ies)"),
    lambda: judged("the same, the plain one noted alone, fails", {STUB: V2 + answer + plain + block},
                   {STUB: V2 + answer + f"  - **Other copy:** {plain[6:]}"}, "fail", "alone holds a detail block"),
    lambda: judged("a reply lost where the line kept has detail of its own fails", {STUB: V2 + block + reply}, {STUB: V2 + block}, "fail", "alone holds a reply"),
    lambda: judged("a note of another item fails", {STUB: V2 + block + answer + other}, {STUB: V2 + answer + note + f"  - **Other copy:** {other[6:]}" + other},
                   "fail", "a change no pre-split cleanup makes"),
    lambda: judged("one copy noted twice fails", {STUB: V2 + block + answer}, {STUB: V2 + answer + note * 2}, "fail", "a change no pre-split cleanup makes"),
    lambda: judged("a line held once that notes itself fails", {STUB: V2 + block + answer + other}, {STUB: V2 + answer + note + other + f"  - **Other copy:** {other[6:]}"},
                   "fail", "a change no pre-split cleanup makes"),
    lambda: judged("an open line taken out of the archive fails", {STUB: V2 + two_open, ARCH: "# archive\n\n" + dated + "\n"},
                   {STUB: V2 + dated + f" Due: {F}.\n  - **Context:** the same.\n- [ ] {P} (n/a) — another.\n", ARCH: "# archive\n\n"}, "fail",
                   "a change no pre-split cleanup makes"),
    lambda: judged("an exact copy of a line that carries a note is dropped", {STUB: V2 + (plain + note) * 2}, {STUB: V2 + plain + note}, "pass", "1 open copy(ies)"),
    lambda: judged("a note that says more than the copy fails", {STUB: V2 + block + answer}, {STUB: V2 + answer + note + "  - more.\n"},
                   "fail", "a change no pre-split cleanup makes"),
    lambda: judged("an open line in the archive keeps nothing", {STUB: V2 + dated + "\n" + "- [ ] a twin.\n" * 2, ARCH: "# archive\n\n" + dated + "\n"},
                   {STUB: V2 + "- [ ] a twin.\n", ARCH: "# archive\n\n" + dated + "\n"}, "fail", "a change no pre-split cleanup makes"),
    lambda: advice_only_for_duplicates(),
    lambda: judged("a dropped open line that alone holds an answer fails", {STUB: V2 + answer + dated + "\n"}, {STUB: V2 + dated + "\n"},
                   "fail", "alone holds a Decided:"),
    lambda: judged("both open lines dropped fails", {STUB: V2 + two_open}, {STUB: V2 + f"- [ ] {P} (n/a) — another.\n"}, "fail",
                   "a change no pre-split cleanup makes"),
    lambda: judged("an open line dropped for a closed one's sake fails", {STUB: V2 + dated + "\n" + shut * 2}, {STUB: V2 + shut}, "fail",
                   "a change no pre-split cleanup makes"),
    lambda: judged("an open line reworded beside the drop fails", {STUB: V2 + two_open},
                   {STUB: V2 + f"{dated} Due: {F}.\n  - **Context:** the same.\n- [ ] {P} (n/a) — another one.\n"}, "fail",
                   "a change no pre-split cleanup makes"),
    lambda: judged("a line with no date dropped where no copy is left fails", {STUB: V2 + "- [ ] a twin.\n- [ ] a twin.\n- [ ] alone.\n"},
                   {STUB: V2 + "- [ ] a twin.\n"}, "fail", "a change no pre-split cleanup makes"),
    lambda: judged("the copy that is read taken out fails", {**v3, a: done, b: before}, {**v3, b: before}, "fail", "an archived item changed"),
    lambda: judged("TD-475: an archived item no other file holds taken out fails", {**v3, a: done}, v3, "fail", "an archived item deleted"),
    lambda: judged("TD-475: ... and the row says to put the file back", {**v3, a: done}, v3, "fail", "put its file back as it was"),
    lambda: git_cannot_compare(),
    lambda: judged("TD-475: both files of an item held twice taken out fails", {**v3, o: item, a: done}, v3, "fail", "an archived item deleted"),
    lambda: judged("TD-475: every archived copy of an item taken out fails", {**v3, a: done, b: before}, v3, "fail", "an archived item deleted"),
    lambda: judged("TD-475: an archived item the change leaves alone is not read as deleted", {**v3, a: done, o2: item}, {**v3, a: done, o2: said}, "pass", "every changed"),
    lambda: judged("TD-475: an archived item gone, which the forge shows as renamed to a new one, fails", {**v3, a: done}, {**v3, o2: item}, "fail",
                   "an archived item deleted", renames=True),
    lambda: judged("TD-475: an extra copy gone, which the forge shows as renamed to a new item, passes", {**v3, o: item, a: done}, {**v3, a: done, o2: item},
                   "pass", "every changed", renames=True),
    lambda: judged("TD-485: an open item's file moved out of the board, which the forge lists by its new name alone, fails", {**v3, o: item},
                   {**v3, "old/note.md": item}, "fail", "deleted", renames=True),
    lambda: judged("TD-485: ... and an archived one's", {**v3, a: done}, {**v3, "old/note.md": done}, "fail", "an archived item deleted", renames=True),
    lambda: judged("TD-485: a file from elsewhere renamed is no change to the board", {**v3, "docs/x.md": done}, {**v3, "old/x.md": done}, "na",
                   "does not change the board", renames=True),
    lambda: unlisted("open, its commit not here", "open", "0" * 40, "unknown", "0000000 is not in this clone"),
    lambda: unlisted("open, its commit not here and nothing under docs/ listed", "open", "0" * 40, "na", "not checked: 0000000", "x.py"),
    lambda: unlisted("merged, its commit not here", "merged", "0" * 40, "na", "not checked: 0000000 is not in this clone"),
    lambda: unlisted("open, git failing to compare its commits", "open", None, "unknown", "git cannot say"),
]

def run(case):
    try:
        return case()
    except Exception as e:   # a case that broke is a failure, named
        return False, "a case raised", repr(e)
with ThreadPoolExecutor(4) as pool:
    got = list(pool.map(run, cases))
for good, name, detail in got:
    print(f"PASS: {name}" if good else f"FAIL: {name}: {detail}")
failed = sum(not g for g, *_ in got)
print(f"\n{len(got) - failed} passed, {failed} failed")
sys.exit(bool(failed))
PY
