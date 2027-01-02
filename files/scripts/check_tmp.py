#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/check_tmp.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""Is a temp filesystem this session uses about to run out? (TD-154, cadence.md §3.9.5, §3.9.6)

    check_tmp.py --hook      SessionStart (cadence_hooks.sh): one line for each temp filesystem
                             that is WARN_PERCENT or more used — of its inodes or its space
    check_tmp.py --report    /attention: a line for each always, and past WARN_PERCENT the largest
                             top-level directories by inode count, with the cleanups for the
                             person to run

Every session on a machine shares its temp space: Claude Code writes each command's output
file and each session's scratchpad there, and test runners their run directories. On 2026-10-26
one machine's /tmp (a tmpfs) ran out of inodes with 7.8 GB of space free: `df -h` looked healthy,
every session could no longer start a command, and the cause was found by hand. The fill took
weeks, so a line at session start names it days early. Inodes and space are both read, because
either one running out stops every session.

Two directories are read (TD-423): /tmp, which every command on the machine shares, and the session's
own, the one Claude Code uses: $CLAUDE_CODE_TMPDIR, else $TMPDIR, else /tmp. ShiftLead gives each
session one of its own, under /tmp or on another disk. Where both are on one filesystem it has one
line, which names /tmp. Past CRITICAL_PERCENT the line says sessions are about to fail. --report's
walk counts entries under each top-level directory of each directory whose filesystem is past
WARN_PERCENT, one pass, stopped at WALK_BUDGET seconds (a count cut short says so).
$AGENT_CADENCE_SHARED_TMP names a directory to read in place of /tmp: the tests set it, so that none
reads or reaps the live one.

Past WARN_PERCENT both modes reap the running user's own known leftovers (TD-223), in each directory
whose filesystem is past it, once every line of figures is printed: an entry directly
under the temp directory (never the directory itself) owned by this user, unchanged for REAP_AGE
seconds (a day) — nothing in its tree newer, since a live tree is written at depth — and named as
tempfile and mktemp name directories (``tmp`` + 8, ``tmp.`` + 10) or ``precheck-*`` (precheck.py's clean
worktrees), and ``pytest-*`` under the user's own ``pytest-of-<user>/``, read-only directories made
writable first. Two more shapes are reaped where the inodes were found going (TD-296): a Claude Code
session folder, ``claude-<uid>/<project>/<session uuid>/`` (scratchpads and command output files),
nothing in it changed for SESSION_AGE seconds (3 days: a resumed session expects its scratchpad), and,
in each ShiftLead seat's own temp dir (``<name>-<uid>/<seat>/``, owned by this user), that seat's
``pytest-of-<user>/pytest-*`` and Claude Code session folders, by the same rules. The session's own
directory is never reaped from /tmp, however old, nor is one that holds it. All of it within
REAP_BUDGET seconds a run, listing and removing together and both directories sharing it, an entry in progress finished (--report,
which the person runs by hand, gets WALK_BUDGET; the rest next time). Nothing is reaped when the
directory is ``/``, the home directory or above it, or inside ``~/.claude`` or any other login's folder of a coding
tool (transcripts are kept; session_homes.py finds them, TD-512, and is asked only now). Where the machine's
tool-homes.json cannot be read whole it goes by the other folders, and says so.
It says what it removed and the entries it freed. Nothing else is removed: the directory is shared,
and every other file may be another session's, so the rest stays a printed cleanup for the person.
Always exits 0 — a detector, never a gate (cadence §7). Stdlib only.
"""

from __future__ import annotations

import argparse
import fnmatch
import math
import os
import re
import shlex
import shutil
import stat
import sys
import time
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Callable, Iterator

WARN_PERCENT = 80
CRITICAL_PERCENT = 95
WALK_BUDGET = 10.0   # seconds for --report's walk
TOP = 5              # directories --report names
REAP_AGE = 86400     # seconds an entry is left unchanged before it is reaped (TD-223)
REAP_PATTERNS = ("tmp*", "precheck-*")   # top-level names reaped; and pytest-* under pytest-of-<user>/
# tmp* is only the names tempfile (tmp + 8 of [a-z0-9_]) and mktemp (tmp. + 10 alphanumerics) make
TMP_NAME_RE = re.compile(r"tmp(?:[a-z0-9_]{8}|\.[A-Za-z0-9]{10})")
REAP_BUDGET = 2.0    # seconds of reaping a run spends (the hook runs under a bound); the rest is next time
SESSION_AGE = 3 * 86400   # a Claude Code session folder's age before it is reaped: a resumed session expects it (TD-296)
LEFT = " (left for next time)"   # said after an entry the budget ran out before
SESSION_RE = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")   # its name, a session id


def shared_dir() -> str:
    """The temp directory every command on the machine shares (TD-423). The variable is the tests' seam."""
    return os.environ.get("AGENT_CADENCE_SHARED_TMP", "").strip() or "/tmp"


def tmp_dir() -> str:
    """The session's own temp directory: the one Claude Code uses."""
    for var in ("CLAUDE_CODE_TMPDIR", "TMPDIR"):
        v = os.environ.get(var, "").strip()
        if v:
            return v
    return "/tmp"


def usage(path: str) -> dict | None:
    """Inode and space use of the filesystem holding ``path`` (df's arithmetic, rounded up as df
    rounds), or None when
    it cannot be read. A filesystem that reports no inode count (f_files 0) has no inode limit."""
    try:
        st = os.statvfs(path)
    except OSError:
        return None
    used_b = st.f_blocks - st.f_bfree
    space = math.ceil(100 * used_b / (used_b + st.f_bavail)) if used_b + st.f_bavail else 0
    used_i = st.f_files - st.f_ffree
    inodes = math.ceil(100 * used_i / st.f_files) if st.f_files else 0
    return {"inodes": inodes, "used_i": used_i, "files": st.f_files,
            "space": space, "used_b": used_b * st.f_frsize, "size_b": (used_b + st.f_bavail) * st.f_frsize}


def device(path: str) -> int | None:
    """Which filesystem holds ``path``, or None when it cannot be read."""
    try:
        return os.stat(path).st_dev
    except OSError:
        return None


def filesystems(shared: str, own: str) -> list[tuple[list[str], dict | None]]:
    """(its directories, its use) for each filesystem the two directories are on, ``shared``'s first and
    named by it (TD-423). One directory under two names counts once; a use of None could not be read."""
    if os.path.realpath(shared) == os.path.realpath(own):
        return [([shared], usage(shared))]
    if (dev := device(shared)) is not None and dev == device(own):
        return [([shared, own], usage(shared))]
    return [([shared], usage(shared)), ([own], usage(own))]


def _gb(n: float) -> str:
    return f"{n / 1e9:.1f} GB"


def line(path: str, u: dict) -> str:
    worst = max(u["inodes"], u["space"])
    figures = (f"{u['inodes']:.0f}% of its inodes ({u['used_i']:,} of {u['files']:,}) and "
               f"{u['space']:.0f}% of its space ({_gb(u['used_b'])} of {_gb(u['size_b'])})"
               if u["files"] else f"{u['space']:.0f}% of its space ({_gb(u['used_b'])} of {_gb(u['size_b'])}); no inode limit")
    if worst >= CRITICAL_PERCENT:
        return (f"✖ {path} is past {CRITICAL_PERCENT}% — {figures}: sessions on this machine are about to fail "
                "(a command's output file cannot be created). Tell the person now; `/attention` names what fills it (TD-154)")
    if worst >= WARN_PERCENT:
        return (f"⚠ {path} is past {WARN_PERCENT}% — {figures}. Every session on this machine shares it; "
                "tell the person — `/attention` names what fills it (TD-154)")
    return f"{path}: {figures} — fine (warns at {WARN_PERCENT}%)"


def largest(path: str, budget: float | None = None) -> tuple[list[tuple[int, str]], bool]:
    """(entries, top-level name) for each top-level directory, most first, and whether the walk
    finished inside the budget. Symlinks are not followed; unreadable directories count as read."""
    deadline = time.monotonic() + (WALK_BUDGET if budget is None else budget)
    counts: list[tuple[int, str]] = []
    done = True
    try:
        tops = list(os.scandir(path))
    except OSError:
        return [], True
    for top in tops:
        if not top.is_dir(follow_symlinks=False):
            continue
        n, stack = 1, [top.path]
        while stack:
            if time.monotonic() > deadline:
                done = False
                break
            d = stack.pop()
            try:
                with os.scandir(d) as it:
                    for e in it:
                        n += 1
                        if e.is_dir(follow_symlinks=False):
                            stack.append(e.path)
            except OSError:
                pass
        counts.append((n, top.name))
        if not done:
            break
    counts.sort(reverse=True)
    return counts, done


def force_rmtree(path: str) -> bool:
    """Remove ``path`` whole, a read-only directory under it made writable first (a module cache, a
    chmod'd fixture — what ``shutil.rmtree(ignore_errors=True)`` gives up on, TD-223). True when it
    is gone. A symlink is removed, never followed."""
    if os.path.islink(path) or not os.path.isdir(path):
        try:
            os.unlink(path)
        except FileNotFoundError:
            pass
        except OSError:
            return False
        return True
    for d, dirs, _ in os.walk(path):
        for name in [d, *(os.path.join(d, x) for x in dirs)]:
            try:
                st = os.lstat(name)
                if stat.S_ISDIR(st.st_mode) and (st.st_mode & 0o700) != 0o700:
                    os.chmod(name, st.st_mode | 0o700)
            except OSError:
                pass
    shutil.rmtree(path, ignore_errors=True)
    return not os.path.lexists(path)


def _entries(path: str) -> int:
    n, stack = 1, [path]
    while stack:
        try:
            with os.scandir(stack.pop()) as it:
                for e in it:
                    n += 1
                    if e.is_dir(follow_symlinks=False):
                        stack.append(e.path)
        except OSError:
            pass
    return n


def _named(name: str, pats: tuple[str, ...]) -> bool:
    return any(TMP_NAME_RE.fullmatch(name) if p == "tmp*" else fnmatch.fnmatchcase(name, p) for p in pats)


def _idle(path: str, cutoff: float, deadline: float) -> bool:
    """Is nothing in the tree at ``path`` (itself included, symlinks not followed) newer than ``cutoff``?
    A live tree is written at depth, where its top's mtime does not move, so every entry is read; a walk
    that cannot finish by ``deadline`` answers no, so a tree too big to judge is kept."""
    stack = [path]
    while stack:
        if time.monotonic() > deadline:
            return False
        d = stack.pop()
        try:
            if os.lstat(d).st_mtime > cutoff:
                return False
            with os.scandir(d) as it:
                for e in it:
                    if e.stat(follow_symlinks=False).st_mtime > cutoff:
                        return False
                    if e.is_dir(follow_symlinks=False):
                        stack.append(e.path)
        except OSError:
            pass
    return True


def login_folders() -> tuple[list[str], list[str]]:
    """The folder of every login of a coding tool, and why some may be missing. Imported here: a run that cleans nothing
    does not need it."""
    here = os.path.dirname(os.path.abspath(__file__))
    if here not in sys.path:
        sys.path.insert(0, here)
    try:
        import agent_sessions as A
    except ImportError as e:
        return [os.path.join(os.path.expanduser("~"), ".claude")], [f"the list of them could not be made ({e})"]
    return [str(h.path) for tool in A.BACKENDS for h in A.named_homes(tool).homes], A.file_faults()


def _safe_root(path: str) -> bool:
    """Not ``/``, not the home directory or one above it, and not ``~/.claude``, another login's folder or inside one (its
    transcripts are kept, TD-296, TD-512): a TMPDIR pointed there is no temp dir."""
    real = os.path.realpath(path)
    home = os.path.realpath(os.path.expanduser("~"))
    if real == "/" or (home + "/").startswith(real.rstrip("/") + "/"):
        return False
    return not any((real + "/").startswith(os.path.realpath(keep).rstrip("/") + "/") for keep in login_folders()[0])


def _own_dir(path: str, uid: int) -> bool:
    """A real directory (never a symlink) owned by ``uid``: the only kind the reaper reads into."""
    try:
        st = os.lstat(path)
    except OSError:
        return False
    return stat.S_ISDIR(st.st_mode) and st.st_uid == uid


def _subdirs(path: str, uid: int) -> list[str]:
    try:
        with os.scandir(path) as it:
            return sorted(e.path for e in it if _own_dir(e.path, uid))
    except OSError:
        return []


class _Reaper:
    """One look for leftovers: whose they must be, the moment they are judged at, when to stop looking, what to keep."""

    def __init__(self, now: float | None, budget: float, keep: tuple[str, ...]) -> None:
        self.now = time.time() if now is None else now
        self.deadline = time.monotonic() + budget
        self.uid = os.getuid()
        self.user = os.environ.get("USER") or os.environ.get("LOGNAME") or ""
        self.kept = [os.path.realpath(k) + "/" for k in keep]
        self.found: list[str] = []

    def _leftover(self, e: os.DirEntry[str], age: float) -> bool:
        """Whether an entry of a right name is this user's, holds nothing to keep and has been idle `age` seconds."""
        if e.is_symlink() or any(k.startswith(os.path.realpath(e.path) + "/") for k in self.kept):
            return False
        return e.stat(follow_symlinks=False).st_uid == self.uid and _idle(e.path, self.now - age, self.deadline)

    def scan(self, d: str, named: Callable[[str], object], age: float = REAP_AGE) -> None:
        """Take in the leftovers directly under `d` whose name `named` accepts; one that cannot be read ends the look there."""
        try:
            with os.scandir(d) as it:
                for e in it:
                    if named(e.name) and self._leftover(e, age):
                        self.found.append(e.path)
        except OSError:
            pass

    def leftovers(self, root: str, nested: bool) -> None:
        """pytest's run dirs under `root`, and (nested) Claude Code's session folders; a symlink or another's is not read."""
        if self.user and _own_dir(mine := os.path.join(root, f"pytest-of-{self.user}"), self.uid):
            self.scan(mine, lambda name: _named(name, ("pytest-*",)))
        if nested and _own_dir(cc := os.path.join(root, f"claude-{self.uid}"), self.uid):
            for project in _subdirs(cc, self.uid):
                self.scan(project, SESSION_RE.fullmatch, SESSION_AGE)

    def seats(self, path: str) -> list[str]:
        """Each ShiftLead seat's own temp dir, <path>/<name>-<uid>/<seat>/ (TD-296)."""
        groups = [g for g in _subdirs(path, self.uid)
                  if (name := os.path.basename(g)).endswith(f"-{self.uid}") and name != f"claude-{self.uid}"]
        return [seat for g in groups for seat in _subdirs(g, self.uid)]


def reapable(path: str, patterns: tuple[str, ...] = REAP_PATTERNS, now: float | None = None,
             budget: float = REAP_BUDGET, nested: bool | None = None, keep: tuple[str, ...] = ()) -> list[str]:
    """The user's own known leftovers in the temp directory ``path`` (TD-223): entries directly under it
    named by ``patterns`` (``tmp*`` only as tempfile and mktemp name them), and ``pytest-*`` under this
    user's own ``pytest-of-<user>/``, owned by this user, nothing in them changed for REAP_AGE seconds.
    With ``nested`` (the default for the default patterns; precheck.py's own reap passes its one name and
    gets no more), TD-296's shapes too: Claude Code session folders ``claude-<uid>/<project>/<uuid>/``
    idle SESSION_AGE seconds, and in each seat dir ``<name>-<uid>/<seat>/`` its ``pytest-of-<user>/pytest-*``
    and session folders. Never ``path`` itself, never another user's, never a symlink or anything under
    one, never a directory that is or holds one of ``keep``, and nothing when ``path`` is ``/`` or the home directory or above it."""
    nested = patterns == REAP_PATTERNS if nested is None else nested
    if not _safe_root(path):
        return []
    look = _Reaper(now, budget, keep)
    look.scan(path, lambda name: _named(name, patterns))
    look.leftovers(path, nested)
    if nested:
        for seat in look.seats(path):
            look.leftovers(seat, nested)
    return sorted(look.found)


def reap(path: str, patterns: tuple[str, ...] = REAP_PATTERNS,
         budget: float = REAP_BUDGET, keep: tuple[str, ...] = ()) -> tuple[list[str], int, list[str]]:
    """Remove ``reapable(path)`` within ``budget`` seconds, listing and removing together (the hook runs
    under a 3 s bound; an entry in progress is finished, so one large tree can run over): (removed, entries freed, not removed — each one that failed, then any left when
    the budget ran out)."""
    removed, freed, failed = [], 0, []
    deadline = time.monotonic() + budget
    todo = reapable(path, patterns, budget=budget, keep=keep)
    for i, e in enumerate(todo):
        if time.monotonic() > deadline:
            failed += [x + LEFT for x in todo[i:]]
            break
        n = _entries(e) if os.path.isdir(e) else 1
        if force_rmtree(e):
            removed.append(e)
            freed += n
        else:
            failed.append(e)
    return removed, freed, failed


def shares(dirs: list[str], budget: float) -> Iterator[tuple[str, float]]:
    """Each directory with the seconds it may take: an equal share of what is left of the one ``budget``, so
    the first cannot starve the next, and the last gets all the others did not use."""
    deadline = time.monotonic() + budget
    for i, d in enumerate(dirs):
        yield d, max(0.0, deadline - time.monotonic()) / (len(dirs) - i)


def reap_all(dirs: list[str], budget: float, keep: tuple[str, ...]) -> tuple[list[str], int, list[str]]:
    """``reap`` over each directory, inside one ``budget``. A leftover two walks find (one directory can be
    under the other) is told once, as the later walk left it. ``keep`` goes to every walk."""
    removed: list[str] = []
    freed, failed = 0, {}   # failed: its real path, and how it is told
    for d, share in shares(dirs, budget):
        gone, n, left = reap(d, budget=share, keep=keep)
        removed += gone
        freed += n
        failed |= {os.path.realpath(x.removesuffix(LEFT)): x for x in left}
    return removed, freed, [x for real, x in failed.items() if os.path.lexists(real)]


def reaped_line(removed: list[str], freed: int, failed: list[str]) -> str | None:
    if not removed and not failed:
        return None
    out = (f"  reaped {len(removed)} of your own leftovers unchanged for a day (session folders: 3 days), {freed:,} entries: "
           + ", ".join(os.path.basename(r) for r in removed[:5]) + (" …" if len(removed) > 5 else "")) if removed else "  reaped nothing"
    return out + (f"; could not remove {', '.join(failed[:3])}" if failed else "") + " (TD-223)"


def cleanups(path: str) -> list[str]:
    user = os.environ.get("USER") or os.environ.get("LOGNAME") or "$USER"
    q = shlex.quote
    return [
        f"pytest's run directories, when no test run is going:  rm -rf {q(f'{path}/pytest-of-{user}')}",
        # -mindepth 1: never the temp directory itself, whose own name may match tmp*
        f"your leaked tempfile directories, unchanged (by directory mtime) for a day or more:  "
        f"find {q(path)} -mindepth 1 -maxdepth 1 -type d -user {q(user)} -name 'tmp*' -mmin +1440 -exec rm -rf {{}} +",
    ]


def report_largest(dirs: list[str]) -> None:
    """--report past the threshold: the largest directories in each of ``dirs``, then the cleanups for the person."""
    for path, share in shares(dirs, WALK_BUDGET):
        counts, done = largest(path, share)
        if counts:
            print(f"  the largest directories in {path}, by entries" + ("" if done else f" (the walk stopped at {share:.0f}s: counts are at least these, and later directories were not read)") + ":")
            for n, name in counts[:TOP]:
                print(f"    {n:>10,}  {path}/{name}")
    print("  cleanups for the person to run (never run by a session — the files may be other sessions'; "
          "the user's own aged tmp*, precheck-*, pytest-* and Claude Code session folders are reaped above):")
    for path in dirs:
        for c in cleanups(path):
            print(f"    {c}")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    mode = ap.add_mutually_exclusive_group(required=True)
    mode.add_argument("--hook", action="store_true", help="SessionStart: a line for each temp filesystem past the threshold")
    mode.add_argument("--report", action="store_true", help="/attention: a line for each always, and the largest directories past the threshold")
    a = ap.parse_args(argv)
    over: list[str] = []
    both = (shared_dir(), tmp_dir())
    for dirs, u in filesystems(*both):
        if u is None:
            if a.report:
                print(f"{dirs[0]}: cannot read its filesystem's use — not checked")
            continue
        past = max(u["inodes"], u["space"]) >= WARN_PERCENT
        if past:
            over += dirs
        if past or a.report:
            print(line(dirs[0], u), flush=True)   # each before any reap, so a hook cut short by its bound still said it
    if not over:
        return 0
    # the session's own directory first: it is the small one, and leaves the shared one the rest of the time
    said = reaped_line(*reap_all(over[::-1], WALK_BUDGET if a.report else REAP_BUDGET, keep=both))
    if said:
        print(said)
    if why := login_folders()[1]:
        print(f"  nothing is removed inside a coding tool's login folder, and not every one is known here: {'; '.join(why)} (TD-512)")
    if a.report:
        report_largest(over)
    return 0


if __name__ == "__main__":
    sys.exit(main())
