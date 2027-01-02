#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/check_secrets.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""Search commits for keys and passwords before they are pushed (TD-378, cadence.md §7.20).

    check_secrets.py [<revision>…]      by hand: the commits `git rev-list <revision>…` names (several, and
                                        `^<commit>` to leave out); with none, those of HEAD that
                                        origin/<default> lacks. `check_secrets.py HEAD` is the whole history.
                                        No time limit.
    check_secrets.py --pre-push <remote> --default <branch>
                                        the pre-push hook's call: git's ref lines on stdin, <branch> the repo's
                                        default branch. Scans, once for all refs, the commits the remote lacks
                                        (where no ref stands under refs/remotes/<remote>/, those no remote has).
                                        10 seconds in all, git's own calls included.
    check_secrets.py --ask              ask the person, once for the machine, about a scanner that is not
                                        installed: files or closes the question in this checkout, commits nothing.

The search is betterleaks' (https://github.com/betterleaks/betterleaks), with the settings in check_secrets.toml
beside this script. Every BETTERLEAKS_* variable is taken out of its environment, since they can change what is found
or send it to its provider. Its own output is thrown away; its JSON report alone is read, because its exit code is 1
for a finding and for most errors. No value it finds is ever printed.

Exit codes of a scan, the first that holds:
    3   the report lists a finding that is not accepted, whatever else it says: each one's rule, commit, place and
        id are printed. The hook refuses the push on this one alone.
    0   the scan was whole and found nothing, or nothing but accepted findings; or there was no commit to scan
    4   not scanned for secrets, with the reason: the scanner is missing, failed, or left no whole report, git
        failed, or the time ran out. The hook lets the push go.
From the hook every line goes to stderr, since a caller may read the push's stdout; by hand, to stdout.

Accepting a value that is no secret: end its line with `betterleaks:allow` and why, in the commit that adds it; or
ALLOW_SECRET=<id>[,<id>] for one run. An id is what the refusal prints: the SHA-256 of the value, or, for a rule that
goes by a file's name and reports no value, the file's blob id. Anything else in ALLOW_SECRET accepts nothing, and is
named by its place in the list, never repeated: it may be the secret itself.

`secret-scan = "off"` in the main checkout's docs/cadence.toml stops the hook's scan (§9.18.4). A run by hand scans
whatever it says.

What it does not see: binary files, images, most lock files, node_modules and vendored code (the scanner's own rules
pass over them), text typed only while a merge's conflict is resolved, and a tag's message. A repo in git's reftable
format cannot be read by the scanner.

--ask (docs/plans/2026-12-23-a-push-is-searched-for-secrets.md, section 3, in agent-cadence): what this machine asked
is in secrets-asked.json beside the roster, {"questions": [{"root", "id", "filed"}, …]}, the newest last. Exit 0: it
did what there was to do, or there was nothing; 4: it could not tell, or could not write, and says so.

The question is a board item, or, in a repo whose ledger declares `Ledgerboard: 4`, an entry of its own (TD-435), its id
from the counter. The same table holds for both but for this: an entry is ended (`ledger.py applied`, then `archive`)
only once the person has answered it, since no session takes an unanswered question off (cadence.md §2.4.7). Until then
it stays, the program found or not. *Not yet* is the ledger's own: it asks again on the entry, so --ask files no other.
The attention report's session-start line comes from the same plan() (ask_line()). Stdlib only.
"""

from __future__ import annotations

import argparse
import contextlib
import fcntl
import io
import json
import os
import re
import secrets
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from collections.abc import Callable, Iterator
from dataclasses import dataclass, field, replace
from datetime import date, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import cadence_config as C  # sibling SYNC script: the settings. The heavier siblings load where used

HERE = Path(__file__).resolve().parent
START = time.monotonic()   # the hook's 10 seconds run from here
SCANNER = "betterleaks"
SETTINGS = HERE / "check_secrets.toml"
INSTALL = ("install betterleaks 2.0.3 or a later 2.x on your PATH: "
           "https://github.com/betterleaks/betterleaks/releases")
HOOK_SECONDS = 10.0
CLEAN, FOUND, NOT_SCANNED = 0, 3, 4
SCHEMA = "1"
RULE = "cadence.md §7.20"
ID_RE = re.compile(r"[0-9a-f]{40}|[0-9a-f]{64}")


class NotScanned(Exception):
    """The commits were not searched: the reason, as the line prints it."""


# -- running git and the scanner -----------------------------------------------------------------------------

_running = False           # a command is under way: run() ends it before this script stops
_stopped: list[int] = []   # the signal that told this script to stop meanwhile


def _on_signal(sig: int, _frame: object) -> None:
    if not _running:
        raise SystemExit(128 + sig)
    _stopped.append(sig)


def _kill_group(p: subprocess.Popen) -> None:
    """End the command's whole process group. Both commands only read, so there is no lock for a gentler signal to
    let them take down (nudge_user_attention.py's run_graceful() is for a fetch, which holds some)."""
    with contextlib.suppress(ProcessLookupError, PermissionError):
        os.killpg(p.pid, signal.SIGKILL)


def run(cmd: list[str], deadline: float | None, *, stdin: str = "", cwd: str | None = None,
        env: dict[str, str] | None = None, keep: bool = True) -> tuple[int | None, str, str]:
    """(exit code, stdout, stderr) of one command in a process group of its own; None for the code when the
    deadline passed. Whatever ends the wait, a signal to this script among them, ends the group. ``keep`` False throws
    the output away."""
    global _running
    out = subprocess.PIPE if keep else subprocess.DEVNULL
    p, feed = None, stdin or None
    _running = True   # before the start: a signal from here on waits for the loop, which knows what to end
    try:
        p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=out, stderr=out, cwd=cwd, env=env, text=True,
                             encoding="utf-8", errors="replace", start_new_session=True)
        while True:
            if _stopped:
                raise SystemExit(128 + _stopped[0])
            left = 0.2 if deadline is None else min(0.2, deadline - time.monotonic())
            if left <= 0:
                return None, "", ""
            try:
                got, err = p.communicate(feed, timeout=left)
            except subprocess.TimeoutExpired:
                feed = None   # communicate() takes its input once, and goes on sending it
                continue
            return p.returncode, got or "", err or ""
    finally:
        if p is not None:
            _kill_group(p)
            p.wait()
        _running = False


def git(deadline: float | None, *args: str, stdin: str = "", ok: tuple[int, ...] = (0,)) -> tuple[int, str]:
    """(exit code, stdout) of one git call here; NotScanned when it did not end in time or in a code of ``ok``."""
    try:
        rc, out, err = run(["git", *args], deadline, stdin=stdin)
    except OSError as e:
        raise NotScanned(f"git could not be run: {e.strerror or e}") from None
    if rc is None:
        raise NotScanned(f"the time ran out ({HOOK_SECONDS:g} seconds) in git {args[0]}")
    if rc not in ok:
        why = next((x.strip() for x in err.splitlines() if x.strip()), f"exit {rc}")
        raise NotScanned(f"git {args[0]} failed: {_shown(why)}")
    return rc, out


# -- the scan ------------------------------------------------------------------------------------------------

@dataclass(frozen=True)
class Finding:
    rule: str
    commit: str
    where: str
    id: str | None   # what ALLOW_SECRET takes; None when the report gives nothing to name it by


@dataclass
class Report:
    findings: list[Finding] = field(default_factory=list)
    whole: bool = False
    why: str = ""   # why it is not whole


def _shown(text: str) -> str:
    """Text from a report or from git, with what a terminal would act on made plain."""
    return "".join(c if c.isprintable() else "?" for c in text)


def _finding(raw: object) -> Finding:
    """One finding of the report. Whatever is missing from it, it still counts as one."""
    def table(d: object, key: str) -> dict:
        got = d.get(key) if isinstance(d, dict) else None
        return got if isinstance(got, dict) else {}
    match, attr, loc = table(raw, "match"), table(raw, "attributes"), table(raw, "location")
    commit = str(attr.get("git.sha") or "")
    if attr.get("resource") == "git.commit_message":
        where = "the commit message"
    else:
        where = str(loc.get("path") or "a file it does not name")
        if loc.get("start_line"):
            where += f":{loc['start_line']}"
    named = (str(x).lower() for x in (match.get("fingerprint"), attr.get("git.blob_sha"), commit) if x)
    rule = raw.get("rule_id") if isinstance(raw, dict) else None
    return Finding(_shown(str(rule or "a rule it does not name")), _shown(commit[:12] or "it does not name"),
                   _shown(where), next((x for x in named if ID_RE.fullmatch(x)), None))


def read_report(path: Path) -> Report:
    """The scanner's report: its findings, whatever else it says, and whether it is a whole one of the version read."""
    try:
        doc = json.loads(path.read_text(encoding="utf-8", errors="replace"))
    except FileNotFoundError:
        return Report(why="it left no report")
    except (OSError, ValueError) as e:
        return Report(why=f"its report cannot be read ({type(e).__name__})")
    if not isinstance(doc, dict):
        return Report(why="its report is not one this script reads")
    listed = doc.get("findings")
    out = Report([_finding(f) for f in listed] if isinstance(listed, list) else [])
    scan = doc.get("scan")
    state = scan.get("state") if isinstance(scan, dict) else None
    if doc.get("schema_version") != SCHEMA:
        out.why = f"its report is of version {_shown(str(doc.get('schema_version')))}, and this script reads {SCHEMA}"
    elif state != "complete":
        out.why = f"its report is not whole (state: {_shown(str(state))})"
    elif not isinstance(listed, list):
        out.why = "its report has no list of findings"
    else:
        out.whole = True
    return out


def accepted() -> tuple[set[str], list[str]]:
    """(the ids ALLOW_SECRET accepts, a line for each entry of it that is none). An entry is named by its place: it
    may be the secret itself."""
    ids, bad = set(), []
    given = [x.strip() for x in os.environ.get("ALLOW_SECRET", "").split(",")]
    given = given if any(given) else []
    for n, x in enumerate(given, 1):
        if ID_RE.fullmatch(x.lower()):
            ids.add(x.lower())
        else:
            bad.append(f"ALLOW_SECRET: entry {n} of {len(given)} is no id (40 or 64 hex digits), so it accepts nothing")
    return ids, bad


def scan(commits: list[str], deadline: float | None, allowed: set[str]) -> list[Finding]:
    """The findings in ``commits`` that are not accepted. NotScanned when that cannot be said."""
    exe = shutil.which(SCANNER)
    if exe is None:
        raise NotScanned(f"{SCANNER} is not installed")
    rc, out = git(deadline, "rev-parse", "--show-toplevel", ok=(0, 128))
    top = out.rstrip("\n") if rc == 0 and out.strip() else None   # a bare repo has none: run where we are
    env = {k: v for k, v in os.environ.items() if not k.startswith("BETTERLEAKS_")}
    with tempfile.TemporaryDirectory(prefix="check-secrets-") as tmp:
        listed, report = Path(tmp, "commits"), Path(tmp, "report.json")
        listed.write_text("".join(f"{c}\n" for c in commits), encoding="utf-8")
        try:
            code, _, _ = run([exe, "git", "--redact", "--no-banner", "-s", "--allow-external-objects",
                              "--include=commit-messages", "--git-max-blob-mib=2048",
                              "--allow-signature=betterleaks:allow", "-c", str(SETTINGS),
                              f"--commit-list-file={listed}", "-o", str(report), "."],
                             deadline, cwd=top, env=env, keep=False)
        except OSError as e:
            raise NotScanned(f"{SCANNER} could not be run: {e.strerror or e}") from None
        got = read_report(report)
    left = [f for f in got.findings if f.id is None or f.id not in allowed]
    if left:   # whatever else the report says, and however the scanner ended
        return left
    if code is None:
        raise NotScanned(f"the time ran out ({HOOK_SECONDS:g} seconds)")
    if not got.whole:
        raise NotScanned(f"{SCANNER} ended with exit {code}, and {got.why}")
    if code != 0 and not got.findings:
        raise NotScanned(f"{SCANNER} ended with exit {code}, and its report lists nothing")
    return []


# -- what it says --------------------------------------------------------------------------------------------

def self_command() -> str:
    """This script as the repo runs it: the launcher's word in a pinned repo (TD-164), else its path."""
    me = HERE / Path(__file__).name
    if C.pinned():
        return C.script_command(me.name)
    with contextlib.suppress(ValueError, OSError):
        return shlex.quote(str(me.relative_to(Path.cwd())))
    return shlex.quote(str(me))


def refusal(found: list[Finding], *, hook: bool, again: str) -> list[str]:
    """Section 4's first text, a line for each finding first. ``again`` is the command ALLOW_SECRET goes before."""
    lines = [f"  {f.rule} in commit {f.commit}, {f.where}, id {f.id or 'none (it cannot be accepted)'}" for f in found]
    lines += [f"pre-push: BLOCKED — a secret is in the commits you are pushing ({RULE})." if hook
              else f"check_secrets: a secret is in these commits ({RULE}).",
              "  cure: take it out of the commit that adds it (amend it, or rebase); a later commit that deletes it "
              "still pushes it.",
              "  not a secret? end its line with `betterleaks:allow` and why, in the commit that adds it. Where the "
              "file takes no comment,",
              f"  or that commit must stay: ALLOW_SECRET=<id>[,<id>] {again}, and say so in the pull request."]
    if not hook:
        lines.append("  if it was ever pushed, tell the person, who replaces it at its provider.")
    return lines


def not_scanned(why: str, *, hook: bool, command: str) -> list[str]:
    first = f"{INSTALL}; then " if why == f"{SCANNER} is not installed" else ""
    if hook:
        return [f"pre-push: not scanned for secrets: {why}. The push goes on.",
                f"  cure: {first}run `{command}` before you open or merge the pull request ({RULE})."]
    return [f"check_secrets: not scanned for secrets: {why}.",
            f"  cure: {first}run `{command}` again; if it still cannot scan, say *not scanned for secrets* in the "
            f"pull request ({RULE})."]


# -- by hand ---------------------------------------------------------------------------------------------------

def by_hand(revisions: list[str]) -> int:
    command = " ".join([self_command(), *map(shlex.quote, revisions)])
    allowed, bad = accepted()
    for ln in bad:
        print(f"check_secrets: {ln}")
    try:
        if not revisions:
            import nudge_user_attention as N  # sibling SYNC script: the default-branch rule (§9)
            git(None, "rev-parse", "--git-dir")   # not a repo is said as that, not as a branch with no commits
            base = f"refs/remotes/origin/{N.default_branch(Path.cwd())}"
            rc, _ = git(None, "rev-parse", "--verify", "-q", f"{base}^{{commit}}", ok=(0, 1))
            revisions = ["HEAD", *([f"^{base.removeprefix('refs/remotes/')}"] if rc == 0 else [])]
        commits = git(None, "rev-list", "--stdin", stdin="".join(f"{r}\n" for r in revisions))[1].split()
        if not commits:
            print(f"check_secrets: nothing scanned: no commit in {' '.join(revisions)}")
            return CLEAN
        found = scan(commits, None, allowed)
    except NotScanned as e:
        print("\n".join(not_scanned(str(e), hook=False, command=command)))
        return NOT_SCANNED
    if found:
        print("\n".join(refusal(found, hook=False, again=command)))
        return FOUND
    print(f"check_secrets: no secret found in {len(commits)} commit{'' if len(commits) == 1 else 's'}")
    return CLEAN


# -- from the hook ----------------------------------------------------------------------------------------------

@dataclass(frozen=True)
class Ref:
    local: str
    remote: str | None   # what the remote's ref stood at; None for a new one


def pushed_refs(text: str) -> list[Ref]:
    """Git's pre-push lines, `<local ref> <local sha> <remote ref> <remote sha>`, less the deletions. The local ref is
    as the person typed it, spaces and all (`HEAD^{/fix the bug}`), so a line is read from its end. A line break typed
    in it cuts the line in two, so a line that does not end as git's do is the start of the next one (TD-446)."""
    out = []
    started = False   # text no line has ended yet
    for ln in text.split("\n"):
        part = ln.rsplit(" ", 3)
        if len(part) != 4 or not (ID_RE.fullmatch(part[1]) and ID_RE.fullmatch(part[3])):
            started = started or bool(ln.strip())
            continue
        started = False
        local, remote = part[1], part[3]
        if local.strip("0"):
            out.append(Ref(local, remote if remote.strip("0") else None))
    if started:
        raise NotScanned("git's ref lines could not be read")
    return out


def no_commits(refs: list[Ref], deadline: float) -> list[str]:
    """The pushed objects that lead to no commit: a tag of a file or a tree, which git's list of commits leaves out."""
    local = list(dict.fromkeys(r.local for r in refs))
    out = git(deadline, "cat-file", "--batch-check", stdin="".join(f"{x}^{{commit}}\n" for x in local))[1]
    return [x for x, ln in zip(local, out.splitlines(), strict=True) if ln.split()[1:2] != ["commit"]]


def scan_off(root: Path) -> bool:
    """Whether the main checkout at ``root`` sets `secret-scan = "off"`. A file that cannot be read, or any other
    value, scans: its own `cadence_config.py --check` names the fault."""
    try:
        table = C.load(str(root / C.REPO_FILE))
        value, _ = C.resolve("secret-scan", [(C.REPO_FILE, table or {})])
    except C.ConfigError:
        return False
    return isinstance(value, str) and value.strip().lower() == "off"


def second_look(refs: list[Ref], remote: str, default: str, deadline: float) -> str:
    """The command that scans this push's commits once the remote has them: the pushed commits, less what each ref
    stood at on the remote and what the remote's default branch stands at here, those of them this clone holds."""
    local = list(dict.fromkeys(r.local for r in refs))
    old = list(dict.fromkeys(r.remote for r in refs if r.remote))
    try:
        asked = [*old, f"refs/remotes/{remote}/{default}"]
        out = git(deadline, "cat-file", "--batch-check", stdin="".join(f"{x}^{{commit}}\n" for x in asked))[1]
        held = [ln.split()[0] for ln in out.splitlines() if ln.split()[1:2] == ["commit"]]
    except NotScanned:
        held = []   # git is what failed: the pushed commits alone, which only scans more
    return " ".join([self_command(), *local, *(f"^{x}" for x in dict.fromkeys(held))])


def pre_push(remote: str, default: str) -> int:
    deadline = START + HOOK_SECONDS

    def say(lines: list[str]) -> None:
        print("\n".join(lines), file=sys.stderr)
    command = f"{self_command()} <the commits you pushed>"
    try:
        refs = pushed_refs(sys.stdin.read())
        if not refs:
            return CLEAN
        command = " ".join([self_command(), *dict.fromkeys(r.local for r in refs)])
        common = git(deadline, "rev-parse", "--path-format=absolute", "--git-common-dir")[1].rstrip("\n")
        if scan_off(Path(common).parent):
            return CLEAN
        command = second_look(refs, remote, default, deadline)
        known = git(deadline, "for-each-ref", "--count=1", f"refs/remotes/{remote}/")[1].strip()
        lacks = f"--remotes={remote}" if known else "--remotes"
        commits = git(deadline, "rev-list", "--stdin", "--not", lacks,
                      stdin="".join(f"{r.local}\n" for r in refs))[1].split()
        other = no_commits(refs, deadline)
        if not commits and not other:
            return CLEAN
        allowed, bad = accepted()
        if bad:
            say([f"pre-push: {ln}" for ln in bad])
        found = scan(commits, deadline, allowed) if commits else []
        if other and not found:
            raise NotScanned(f"{', '.join(x[:12] for x in other)} is no commit, and only commits are searched")
    except NotScanned as e:
        say(not_scanned(str(e), hook=True, command=command))
        return NOT_SCANNED
    if found:
        say(refusal(found, hook=True, again="git push …"))
        return FOUND
    return CLEAN


# -- the question, once for a machine ---------------------------------------------------------------------------

ASK_AGAIN_DAYS = 30
ASK_DUE_DAYS = 7
OFF_ANSWER = "Turn the search off for this repo"
INSTALL_ANSWER, LATER_ANSWER = "I'll install it", "Not yet"
QUESTION = "Will you install the free program that searches each push for keys and passwords on this computer?"
ANSWERS = (f"{INSTALL_ANSWER} — you install one program, and a session closes this once it is found",
           f"{OFF_ANSWER} — a session turns it off here, and other repos on that computer are asked about in 30 days",
           f"{LATER_ANSWER} — nobody does anything, pushes go on unsearched, and you are asked again in 30 days")
STUB = Path("docs/user_attention.md")   # a v3 board's stub, or a v2 board
LEDGER = "docs/ledger"
MOVED_TO_RE = re.compile(r"moved to (\S+)")   # why ledgerboard's take_board() closes an item it files as an entry
# the entry's words, in a repo whose ledger holds what needs the person; its question is item_detail()'s
ENTRY_TITLE = "Pushes from one computer go out without being searched for keys and passwords"
ENTRY_WHY = ("A key or a password pushed from the computer the question names leaves it unseen: the program that searches each "
             "push for one is not installed there. Whether to install it, or to do without, is the person's to say.")
ENTRY_FIX = (f'On *{OFF_ANSWER}*: write `secret-scan = "off"`, with the person\'s reason, in `docs/cadence.toml`, and archive '
             f"this entry in the same pull request. On *{INSTALL_ANSWER}* there is nothing to build: once the program is found "
             "on that computer, the line at a session's start there says to run `check_secrets.py --ask`, which ends this entry.")
ENTRY_DONE = ("The program is found on that computer, or this repo's `docs/cadence.toml` sets the search off, and this entry "
              "is archived.")


class CannotTell(Exception):
    """A record, a board or a ledger that is there and cannot be read: what, and why."""

    def __init__(self, what: object, why: object) -> None:
        super().__init__(f"`{what}` cannot be read: {why}")


@dataclass(frozen=True)
class Asked:
    """One question this machine asked: the main checkout it was filed for, the item's or the entry's id, the day."""
    root: str
    id: str
    filed: date


@dataclass(frozen=True)
class Entry:
    """A question on a ledger entry, with the names plan() reads a board item by: ``decided`` the answer that stands
    and its day, ``closed`` the day it was archived and why, each None where there is none. ``gated``: it still waits
    on the person's gate. ``put_off``: their *Not yet* came after that answer, so the entry asks again itself."""
    id: str
    decided: tuple[str, date] | None
    closed: tuple[date | None, str] | None
    gated: bool
    put_off: bool


@dataclass
class Plan:
    """What --ask has to do in a checkout: the questions to close, whether to file one, and why, or why nothing.
    ``moved``: this checkout's ledger holds what needs the person, so the question is an entry and no board item."""
    why: str
    close: list[str] = field(default_factory=list)
    file: bool = False
    moved: bool = False


def asked_path() -> Path:
    return Path(C.machine_path()).parent / "secrets-asked.json"


def read_asked() -> list[Asked]:
    """The machine's record, oldest first; [] when there is none."""
    path = asked_path()
    try:
        doc = json.loads(path.read_text(encoding="utf-8"))
        return [Asked(str(q["root"]), str(q["id"]), date.fromisoformat(q["filed"])) for q in doc["questions"]]
    except FileNotFoundError:
        return []
    except (OSError, ValueError, KeyError, TypeError) as e:
        raise CannotTell(path, f"{type(e).__name__}: {e}") from None


def find_item(q: Asked):  # noqa: ANN201  # ledgerboard's BoardItem, an Entry, or None: that package loads only here
    """The question's item on its repo's board or archive, or its entry on the ledger or its archive, at
    origin/<default> as last fetched, then in the main checkout's working tree; None when it is in neither, or the repo
    is gone from the disk. An item that a repo's move filed as an entry is that entry."""
    root = Path(q.root)
    if not root.is_dir():
        return None
    if _is_entry(q.id):
        return find_entry(root, q.id)
    item = _find_on_board(root, q)
    went = MOVED_TO_RE.fullmatch(item.closed[1] or "") if item is not None and item.closed is not None else None
    return (went and _is_entry(went[1]) and find_entry(root, went[1])) or item


def _is_entry(qid: str) -> bool:
    import entry_id as I  # sibling SYNC script: the form of an entry's id
    return I.shaped(qid) is not None


def _disk_io(root: Path):  # noqa: ANN202  # ledger.py's (ls, read), over the files under root
    import ledger as L  # sibling SYNC script: the ledger's reader
    ls, read = L.fs_io()
    return (lambda p: ls(str(root / p))), (lambda p: read(str(root / p)))


def find_entry(root: Path, tid: str) -> Entry | None:
    """Entry ``tid`` of the repo at ``root``, at origin/<default> as last fetched, else in its working tree; None when
    neither has it."""
    import gate_sweep as G  # sibling SYNC script: a tree read at origin, and a file there and unreadable told apart
    try:
        io, _where = G.tree_io(root)
    except (G.Unreadable, OSError) as e:
        raise CannotTell(f"{root.name}'s ledger", e) from None
    return entry_in(io, root, tid) or entry_in(_disk_io(root), root, tid)


def entry_in(io, root: Path, tid: str) -> Entry | None:  # noqa: ANN001  # as _disk_io() gives it
    """Entry ``tid`` in the tree ``io`` reads of the repo at ``root``; None when its ledger has none."""
    import gate_sweep as G  # sibling SYNC script: a file there and unreadable told from one that is not there
    import ledgerboard as LB  # sibling SYNC package: the formats
    try:
        readme = G.N.checked(G.read(io, f"{LEDGER}/{LB.LEDGER_README}", root.name) or "", f"{root.name}'s ledger")
        path = LB.entry_path(LEDGER, tid, io[0])
        text = None if path is None else G.read(io, path, root.name)
        if path is None or text is None:
            return None
        with LB.prefixed(LB.prefixes(readme)):
            return _entry(text, Path(path), LB.ledger_not_answers(readme))
    except (G.Unreadable, G.N.FormatTooNew, LB.Refused, OSError) as e:
        raise CannotTell(f"{root.name}'s ledger", e) from None


def _entry(text: str, path: Path, not_answers: list[str] | None) -> Entry:
    """An entry's text read. Its answer is the last one its Log records since the question was last asked, an answer
    that took the gate off with it among them; *Not clear*, and a text the ledger lists as no answer, are none."""
    import ledgerboard as LB  # sibling SYNC package: the formats
    log = LB.log_lines(text)
    gate, said, put_off = None, None, False
    for rec in log:
        if rec["kind"] in ("gate-added", "asked-again"):
            gate, said, put_off = rec["gate"], None, False
        elif rec["kind"] in ("answered", "kept-waiting"):
            put_off = rec["kind"] == "kept-waiting"
        elif rec["kind"] == "gate-lifted" and rec["via"] == "answer":
            said = (rec["label"], date.fromisoformat(rec["date"]))
    if said is None and gate is not None and (got := LB.answer_standing(text, gate, not_answers)) is not None \
            and not LB._answers_nothing(got["words"], not_answers):
        said = (got["words"], date.fromisoformat(got["date"]))
    ended = None
    if path.parent.name == LB.LEDGER_ARCHIVE:
        rec = next((x for x in reversed(log) if x["kind"] == "archived"), None)
        ended = (date.fromisoformat(rec["date"]), rec["text"]) if rec else (None, "")
    gates = LB.parse_gates(LB.entries(text)[0]["blocked_raw"], moved=True)
    return Entry(path.stem, said, ended, bool(gates["decisions"]), put_off)


def _find_on_board(root: Path, q: Asked):  # noqa: ANN202  # ledgerboard's BoardItem, or None
    import gate_sweep as G  # sibling SYNC script: a board read at origin, and one there and unreadable told apart
    boards = []
    try:
        got, _where = G.board_of(root)
        if got is not None:
            boards.append(G.N.checked(got[2], f"{root.name}'s board"))
    except (G.Unreadable, G.N.FormatTooNew, OSError) as e:
        raise CannotTell(f"{root.name}'s board", e) from None
    if not (boards and _on(boards[0], q.id)):
        boards.append(local_board(root))
    for b in boards:
        item = _on(b, q.id) if b is not None else None
        if item is not None:
            return item
    for b in boards:   # a file of its id that the reader could make nothing of is there, and not absent
        for path, why in (b.problems if b is not None else []):
            if q.id in path:
                raise CannotTell(f"{root.name}'s board", f"{path}: {why}")
    return None


def _on(board, item_id: str):  # noqa: ANN001, ANN202  # ledgerboard's Board and BoardItem, as find_item()
    return next((it for it in [*board.items, *board.closed] if it.id == item_id), None)


def local_board(root: Path):  # noqa: ANN201  # ledgerboard's Board, or None, as find_item()
    """The board on disk under ``root``, or None when there is none."""
    import nudge_user_attention as N  # sibling SYNC script: the board's reader
    path = root / STUB
    if not N.board_exists(path):
        return None
    try:
        board = N.checked(N.load_local(path), path)
    except (OSError, N.FormatTooNew) as e:
        raise CannotTell(path, e) from None
    if board.form is None:
        raise CannotTell(path, "; ".join(why for _, why in board.problems) or "no board could be read there")
    return board


def _old(day: date | None, today: date) -> bool:
    return day is not None and (today - day).days >= ASK_AGAIN_DAYS


def _answer(item) -> str | None:  # noqa: ANN001  # as find_item() gives it
    """Which of the question's answers the item or the entry carries, None when it has none, "" for other words."""
    if item.decided is None:
        return None
    said = item.decided[0].strip().replace("\u2019", "'").lower()
    return next((a for a in (INSTALL_ANSWER, OFF_ANSWER, LATER_ANSWER) if said.startswith(a.lower())), "")


def plan(top: Path, main_root: Path, today: date) -> Plan:
    """The first row of the design's table (section 3) that holds in the checkout at ``top``, whose main checkout is
    ``main_root``. Reads alone; CannotTell when a record or a board it needs cannot be read."""
    import ledger_next_id as I  # sibling SYNC script: whether this is a cloud session or a container
    import nudge_user_attention as N  # sibling SYNC script: the board's reader
    if not N.board_exists(top / STUB) and not N.declares_moved(top / LEDGER):
        return Plan("this repo has no board")
    if I.cloud_or_container():
        return Plan("this is a cloud session or a container")
    off, here = scan_off(main_root), shutil.which(SCANNER) is not None
    listed = read_asked()
    if off or here:
        items = [(q, it) for q in listed if q.root == str(main_root)
                 and (it := find_item(q)) is not None and it.closed is None]
        items = [(it.id, it) for _, it in items]
        why = f"this repo sets the search off ({C.REPO_FILE})" if off else f"{SCANNER} is installed"
        waits = [i for i, it in items if isinstance(it, Entry) and it.decided is None]
        settled = [i for i, it in items if i not in waits and (off or _answer(it) != OFF_ANSWER)]
        if waits:
            why += f"; {', '.join(waits)} stays until the person answers it"
        return _closing(top, settled, Plan(why)) if settled else Plan(why)
    if not listed:
        return _filing(top, Plan(f"{SCANNER} is not installed, and nobody was asked on this machine", file=True))
    return _by_newest(listed[-1], top, main_root, today)


def _by_newest(newest: Asked, top: Path, main_root: Path, today: date) -> Plan:
    """plan()'s rows for a machine without the scanner that has asked before: they turn on the last question."""
    item = find_item(newest)
    name = Path(newest.root).name
    if item is None:
        if _old(newest.filed, today):
            return _filing(top, Plan(f"the question filed in {name} on {newest.filed} is on no board or ledger", file=True))
        return Plan(f"it was asked in {name} on {newest.filed}, in a pull request not merged yet")
    answered = item.decided[1] if item.decided else None
    if item.closed is not None:
        if _old(answered or item.closed[0] or newest.filed, today):
            return _filing(top, Plan(f"the last answer, in {name}, is {ASK_AGAIN_DAYS} days old or more", file=True))
        return Plan(f"it was asked in {name}, and closed less than {ASK_AGAIN_DAYS} days ago")
    if _old(answered, today) and not (isinstance(item, Entry) and item.put_off):
        said = f"the answer given in {name} on {answered} is {ASK_AGAIN_DAYS} days old or more"
        if newest.root != str(main_root):
            return _filing(top, Plan(said, file=True))
        if _answer(item) in (INSTALL_ANSWER, LATER_ANSWER):
            return _filing(top, _closing(top, [item.id], Plan(said, file=True)))
    return Plan(f"the question is on {name}'s {'ledger' if isinstance(item, Entry) else 'board'} ({item.id})")


def _closing(top: Path, ids: list[str], p: Plan) -> Plan:
    """``p`` with those of ``ids`` this checkout has not closed already, its pull request not merged yet."""
    p.close = [i for i in ids if (it := _in_checkout(top, i)) is None or it.closed is None]
    p.moved = any(_is_entry(i) for i in p.close)
    return p


def _in_checkout(top: Path, qid: str):  # noqa: ANN202  # as find_item()
    """The question ``qid`` on the board or the ledger of the checkout at ``top``, or None when it has none."""
    if _is_entry(qid):
        return entry_in(_disk_io(top), top, qid)
    board = local_board(top)
    return None if board is None else _on(board, qid)


def _filing(top: Path, p: Plan) -> Plan:
    """``p``, once this checkout's board is one the writer can write, or its ledger where that holds what needs the
    person (TD-394, TD-435)."""
    import board_edit as B  # sibling SYNC script: the board's writer
    import ledger as L  # sibling SYNC script: the ledger's reader
    p.moved = L.N.declares_moved(top / LEDGER)
    try:
        if p.moved:
            L.LBL.Ledger.open(str(top / LEDGER))
        else:
            B.LBB.load_v3(str(top / STUB))
    except (B.Refused, L.LBL.Unusable, OSError) as e:
        raise CannotTell(top / (LEDGER if p.moved else STUB), e) from None
    return p


def ask_line() -> str | None:
    """The session-start line (nudge_user_attention.py --due-only) for the checkout this runs in: said when --ask has
    something to do there, or cannot tell. None otherwise, and outside a repo."""
    import nudge_user_attention as N  # sibling SYNC script: the main checkout's root
    main_root, top = N.current_repo(), _top()
    if main_root is None or top is None:
        return None
    run_it = f"`{self_command()} --ask`"
    try:
        p = plan(top, main_root, date.today())  # noqa: DTZ011  # the person's own day, as every board date (TD-15)
    except CannotTell as e:
        return f"⚠ not known whether the person was asked about {SCANNER} on this machine: {e}"
    if p.file:
        return (f"⚠ pushes here are not searched for secrets: {SCANNER} is not installed on this machine. Run {run_it} "
                f"to ask the person, and carry the {'ledger entry' if p.moved else 'board item'} in your pull request ({RULE}).")
    if p.close:
        return (f"ℹ the question about {SCANNER} on this repo's {'ledger' if p.moved else 'board'} is settled. Run {run_it} to close it, and carry "
                f"the edit in your pull request ({RULE}).")
    return None


def missing_line(roots: list[Path]) -> str | None:
    """The full attention report's line: the scanner is missing, and a repo of the roster does not set the scan off."""
    if shutil.which(SCANNER) is not None or not any(r.is_dir() and not scan_off(r) for r in roots):
        return None
    return f"⚠ pushes from this machine are not searched for secrets: {INSTALL} ({RULE})"


def _top() -> Path | None:
    top = C.repo_root(".")   # not git() here, which reads a byte of the path that is not UTF-8 as another character (TD-551)
    return Path(top) if top else None


def item_detail(not_yet: str = "it closes this") -> dict[str, str]:
    """The item's detail block, and the words of the entry's question, ``not_yet`` what a session does with that answer
    there. It names the machine by its host-alias alone: a board may be public (§9.18.6)."""
    try:
        alias, _ = C.resolve("host-alias", C.sources(None))
    except C.ConfigError as e:
        print(f"check_secrets: host-alias not read: {e}", file=sys.stderr)
        alias = None
    who = (f"The computer is the one you named {alias}." if alias else
           "The computer has no name set for this (host-alias in its own cadence settings file), so it cannot be named "
           "here; it is the one the session that wrote this ran on.")
    return {"context": f"{who} Each push from a repo here can be searched for keys and passwords before it leaves the "
                       "computer, by a free program that is not installed there. Until it is, each push from that "
                       "computer goes on and says it was not searched. You are asked once for the computer, not once "
                       "for each repo. To install it: "
                       "put betterleaks 2.0.3 or a later 2.x on your PATH, from "
                       "https://github.com/betterleaks/betterleaks/releases",
            "question": QUESTION,
            "caveats": "What a session does with the answer. Install: it leaves this open, and a session on "
                       "that computer closes it once the program is found; after 30 days without it you are asked again. Turn the "
                       "search off: it writes secret-scan = \"off\", with your reason, in this repo's "
                       f"docs/cadence.toml and closes this, in one pull request. Not yet: {not_yet}.",
            "recommended": "Install it: it is one file, asks no provider about a key, and adds under a second to a push.",
            "otherwise": "With the search off or the program missing, a key pushed from that computer to a private repo "
                         "is found by nobody."}


def question_file() -> str:
    """The question as ``ledger.py new --question`` reads one. *Not yet* is offered on every entry, so it is not among
    the answers (cadence.md §3.3.9); one answer has to lift, and it is the one that leaves work on the entry."""
    d = item_detail(not_yet="nobody does anything, and you are asked again on the day it gives")
    install, off, _later = ANSWERS
    label, _, does = install.partition(" — ")
    return "\n\n".join((f"**Ask:** {QUESTION}", f"**Context:** {d['context']}", f"**Recommended:** {d['recommended']}",
                        f"**Caveats:** {d['caveats']} {d['otherwise']}", f"**Lifts:** {OFF_ANSWER}",
                        f"**Answers:** {label} (default) — {does} | {off}")) + "\n"


def _written_by(main: Callable[[list[str]], int], *args: str) -> str:
    """One write by a sibling writer's own main(), so that it meets every check a session's does: its stdout. OSError
    with its words when it refuses or fails."""
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        try:
            rc = main(list(args))
        except SystemExit as e:   # its usage error
            rc = e.code or 0
    if rc:
        raise OSError(err.getvalue().strip() or f"{args[0]}: exit {rc}")
    return out.getvalue()


def _board_edit(*args: str) -> None:
    import board_edit as B  # sibling SYNC script: the board's writer
    _written_by(B.main, *args)


def _whom(top: Path) -> list[str]:
    """``--person`` for the entry: of several names in the ledger's ``People:``, git's ``user.name`` here where it is
    one of them, else the first. Nothing for one name or none, which the writer takes or refuses itself."""
    import ledgerboard as LB  # sibling SYNC package: the formats
    people = LB.ledger_people((top / LEDGER / LB.LEDGER_README).read_text(encoding="utf-8")) or []
    if len(people) < 2:
        return []
    try:
        me = git(None, "-C", str(top), "config", "user.name", ok=(0, 1))[1].strip().lower()
    except NotScanned:
        me = ""
    return ["--person", next((p for p in people if p.lower() == me), people[0])]


def _file_entry(top: Path, today: date) -> Path:
    """The question filed as an entry of the ledger at ``top``: its file."""
    import ledger as L  # sibling SYNC script: the ledger's writer
    words = {"question": question_file(), "why": ENTRY_WHY, "fix": ENTRY_FIX, "done-when": ENTRY_DONE}
    with tempfile.TemporaryDirectory(prefix="secrets-ask-") as tmp:
        for name, text in words.items():
            Path(tmp, name).write_text(text, encoding="utf-8")
        said = _written_by(L.main, "new", "--ledger", str(top / LEDGER), "--title", ENTRY_TITLE, "--priority", "Low",
                           "--type", "debt", "--owner", "grinder", "--kind", "build",
                           "--due", str(today + timedelta(days=ASK_DUE_DAYS)), *_whom(top),
                           *(x for name in words for x in (f"--{name}", str(Path(tmp, name)))))
    return Path(said.strip().splitlines()[-1])


def _close_entry(top: Path, tid: str, why: str) -> None:
    """An answered question's entry ended: its gate taken off, where the answer left it on, and the entry archived. A
    run stopped between the two leaves an answered entry with no gate, which the next one archives."""
    import ledger as L  # sibling SYNC script: the ledger's writer
    import ledger_person as P  # sibling SYNC script: who the Log names as the session
    at = ("--ledger", str(top / LEDGER))
    entry = _in_checkout(top, tid)
    if isinstance(entry, Entry) and entry.gated:
        _written_by(L.main, "applied", tid, "--why", why, "--session", P.session_name(None) or "check_secrets.py", *at)
    _written_by(L.main, "archive", tid, "--why", why, "--as-is", *at)


@contextlib.contextmanager
def _locked(path: Path) -> Iterator[None]:
    """Hold the record's lock, a file beside it, since the record itself is replaced whole."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path.with_suffix(".lock"), "a", encoding="utf-8") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        yield


def _still_listed(listed: list[Asked]) -> list[Asked]:
    """The record less the questions read as closed; the newest stays always, and one that cannot be read stays."""
    out = []
    for q in listed[:-1]:
        try:
            item = find_item(q)
        except CannotTell:
            item = None
        if item is None or item.closed is None:
            out.append(q)
    return out + listed[-1:]


def _save(path: Path, asked: list[Asked]) -> None:
    path.write_text(json.dumps({"questions": [{"root": q.root, "id": q.id, "filed": str(q.filed)} for q in asked]},
                               indent=1) + "\n", encoding="utf-8")


def carry_out(p: Plan, top: Path, main_root: Path, today: date) -> Iterator[str]:
    """Write what ``p`` says, on this checkout's board or ledger and in the machine's record; what was done, a line
    each as it is done, so that a failure after a close does not hide the close. The new record is written beside the old one first and put in place last, so that a full disk or a refused
    item leaves no question unrecorded. An entry's id is known only once it is filed, so the record is written again
    with it, and the entry taken back where that fails."""
    board, record = str(top / STUB), asked_path()
    new = Asked(str(main_root), f"{today}-{secrets.token_hex(4)}", today)
    add = ["add", "--board", board, "--no-commit", "--id", new.id, "--today", str(today), "--kind", "decide",
           "--text", f"**{QUESTION}**", "--context", RULE, "--due", str(today + timedelta(days=ASK_DUE_DAYS)),
           *(x for a in ANSWERS for x in ("--answer", a)), "--default", "0", "--detail", json.dumps(item_detail())]
    if p.file and not p.moved:
        _board_edit(*add, "--plan")   # refused before anything is closed
    keep = _still_listed(read_asked() + [new] * p.file)
    tmp = record.with_suffix(".tmp")
    try:
        _save(tmp, keep)
        for i in p.close:
            if _is_entry(i):
                _close_entry(top, i, p.why)
            else:
                _board_edit("done", "--board", board, "--no-commit", "--id", i, "--today", str(today), "--why", p.why)
            yield f"closed {i}: {p.why}"
        if p.file and p.moved:
            path = _file_entry(top, today)
            try:
                _save(tmp, [*keep[:-1], replace(new, id=path.stem)])
                os.replace(tmp, record)
            except OSError:
                path.unlink()
                raise
            yield f"asked the person: {path.stem} is on this checkout's ledger, because {p.why}"
            return
        if p.file:
            _board_edit(*add)
        os.replace(tmp, record)
        if p.file:
            yield f"asked the person: {new.id} is on this checkout's board, because {p.why}"
    finally:
        tmp.unlink(missing_ok=True)


def _behind(top: Path, qid: str) -> bool:
    """Whether the checkout at ``top`` has not the question to close, or not the answer that its entry is ended on."""
    it = _in_checkout(top, qid)
    return it is None or (isinstance(it, Entry) and it.decided is None)


def ask() -> int:
    import nudge_user_attention as N  # sibling SYNC script: the main checkout's root
    main_root, top = N.current_repo(), _top()
    if main_root is None or top is None:
        print("check_secrets: --ask runs in a repo's checkout, and this is none", file=sys.stderr)
        return NOT_SCANNED
    today = date.today()  # noqa: DTZ011  # the person's own day, as every board date (TD-15)
    try:
        with _locked(asked_path()):
            p = plan(top, main_root, today)
            if not p.close and not p.file:
                print(f"check_secrets: nothing to ask or close: {p.why}")
                return 0
            where = "ledger" if p.moved else "board"
            if any(_behind(top, i) for i in p.close):
                print(f"check_secrets: {', '.join(p.close)} is to be closed ({p.why}), and is not on this checkout's "
                      f"{where} yet, or not its answer: merge the default branch into this branch, then run this again. Nothing was written.")
                return 0
            for ln in carry_out(p, top, main_root, today):
                print(f"check_secrets: {ln}")
    except CannotTell as e:
        print(f"check_secrets: not known whether the person was asked about {SCANNER} on this machine: {e}. "
              "Nothing was filed or closed.", file=sys.stderr)
        return NOT_SCANNED
    except OSError as e:
        print(f"check_secrets: could not write the question: {e}", file=sys.stderr)
        return NOT_SCANNED
    print(f"check_secrets: nothing is committed: carry the {where}'s change in your pull request ({RULE})")
    return 0


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("revisions", nargs="*", metavar="<revision>")
    ap.add_argument("--pre-push", metavar="<remote>", help="the hook's call: git's ref lines on stdin")
    ap.add_argument("--default", metavar="<branch>", default="main", help="with --pre-push: the repo's default branch")
    ap.add_argument("--ask", action="store_true", help="ask the person, once for the machine, about a missing scanner")
    a = ap.parse_args(argv)
    if (a.pre_push is not None) + a.ask + bool(a.revisions) > 1:
        ap.error("give revisions, --pre-push or --ask, one of them")
    if a.ask:
        return ask()
    for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP, signal.SIGQUIT):
        signal.signal(sig, _on_signal)
    return pre_push(a.pre_push, a.default) if a.pre_push is not None else by_hand(a.revisions)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
