#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/suite_slot.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""suite_slot: at most N full test suites at a time on one machine (TD-305; shiftlead's design §6
*Suites at once*, TD-2511).

A run that is a suite takes a slot before it starts and holds it until it ends. The slots are files
`slot-0` .. `slot-<N-1>` in `~/.cache/agent-cadence/suites/` (`CADENCE_SUITE_DIR` names another); a run
takes the first it can `flock` without waiting, lowest first, and writes into it who holds it:
`{pid, start, sid, repo, what, since}`. The lock is the holder's own and never passed to what it runs,
so any end of the holder frees it, a kill included, and no slot is swept. A reader takes no lock: a
slot whose pid and start time are no live process's, or whose text is empty or half-written, is free.

N is the number in the directory's `limit` file (a whole number, 1 or more), else the caller's default: the
smaller of half the memory limit over 3 GB (SUITE_GB) and the cores over 4, rounded down, never below one,
read from the caller's own cgroup or the nearest ancestor that sets a limit, else the machine's. The file
holds what an orchestrator such as shiftlead's host agent writes: its setting, or its own default when
nobody set one. It does not say which, so `status` names the file and shows the caller's default beside it
(TD-363). The two may differ, since an orchestrator may run in another cgroup: ask the writer why.

`slot-0` is always taken when free, so one suite always runs. A higher slot is kept only if, at the
take, memory leaves room: the caller's cgroup and each ancestor with a limit, and the machine's
available memory, must leave SUITE_GB + 1 GB, plus SUITE_GB for each other holder of under five minutes
that shares that limit (its suite has not taken its memory yet). One check, not a watch.

A run inside a holder takes none: the holder exports `CADENCE_SUITE_SLOT=<n>:<pid>:<start>`, and a run
that finds it, while that slot's file still names that live process, is nested.

With no slot free a run looks again every 5 s, says so at once and each minute (*waiting for a suite
slot, 2 of 2 held (shiftlead PR 5021, 4m; another-repo main, 1m, unattended), 3m so far*), and keeps a
`wait-<pid>` file naming itself, read only while its pid lives: `{pid, start, sid, repo, what, since,
unattended, seen}`, `since` the start of the wait, `seen` its last look, and while a slot was free but
memory refused it, `"short"`: what is short, in words (*short of memory, 2.1 GB free of 4 needed*); with
every slot held it has no `short` (TD-308, read by another repo: shiftlead's Hosts card and `ao doctor`).
It is written before the first look and rewritten whole (a `.wait-<pid>.tmp` renamed over it) at every
look, which moves `seen`. The run removes it when its wait ends, but not when SIGTERM, SIGHUP or SIGKILL ends
the run and nothing in it catches that, so each `take()` first sweeps the directory, once (TD-536): a
`wait-*` or `.wait-*.tmp` goes when its process is not live, or it holds no readable record, and it was last
written over 15 s ago. The age spares a waiter this process cannot see (another pid namespace), but not one
there that is stopped, or whose older pin writes its file only when its reason changes: that file goes, and
comes back when the waiter next writes it. `status` removes nothing. A directory that cannot be made or
locked is one warning line, and the run goes on uncounted. Stdlib only, but for its sibling `cadence_config.py`, read for one machine setting.

Waiters take slots in one order (TD-328), each run's key `(not urgent, since, pid)`: a run is urgent when
it is interactive — a person waits on it, which is every run unless `CADENCE_SUITE_UNATTENDED=1` is in its
environment or its caller passed `take(unattended=True)` — or when it is unattended and has waited at
least `suite-promote-after` minutes (the machine's cadence.toml, cadence.md §9.18; 20 when unset). A run
tries a free slot only while fewer live waiters are ahead of it than slots are free, a free slot past the
first counting only while `room()` allows one more suite, so with two slots free the first two in the
order take them. The lock still decides who holds a slot; the order says only who tries, and a slot may
stand free for up to one look while the first in line has not looked yet. A waiter not seen for three
looks (15 s, a stopped process) is passed over, as a dead one is, and takes its place again when it looks
again; a wait file with no `unattended` or `seen` (an older pin's) reads as interactive and always seen.

Each run leaves one JSON line in `use.jsonl` beside the slots when it ends (TD-360), which changes nothing
about which run goes when. The path is resolved when the run begins to wait, so a holder may point HOME or
CADENCE_SUITE_DIR elsewhere afterwards. A field the holder cannot know is null:
    at          when it ended, seconds since 1970
    worker      the worker's host, only on a run sent to one (suite_worker.py, TD-401)
    repo, what  as in the slot's record; `cmd` the `[cmd <12 hex>]` mark of the command (precheck.py); `commit`
    scope       `full`, or `docs-only` for a [precheck-paths] command
    ended       `passed`, `failed`, `bound` (at CADENCE_SUITE_MAX), `stopped` (by a signal), or `not-run`: it
                ran nothing after its wait (the PR had changed, or no clean worktree could be made)
    waited_s    seconds waited for the slot; null for a run that takes none
    ran_s       seconds run; null when it never ran, as are the four after it
                (one stopped as its command is started counts as run, 0.0 at the least, with null for what was not measured yet)
    cpu_s       CPU seconds: the cgroup's `cpu.stat` where the run has a cgroup of its own (one that held no
                other process when it began), else the rusage of the children, with the holder's own where the
                holder is the suite. rusage misses a process that outlives the run or is never waited for, such
                as a tmux server; a precheck ended by a kill takes the last sample of its processes' times if more.
                A small process of ours takes the samples: a cgroup's figures count it, the others do not
    peak_mem    bytes: the cgroup's `memory.peak` where it is the run's own, else the most that the run's
                processes held together (PSS), sampled at least every 5 s, so a shorter peak can be missed
    mem_by      `cgroup` or `pss`. A cgroup's figure counts file cache, PSS does not
    others      how many other slots were held when it began to run
    limit       N
    unattended  whether no person waited on it
    cores       how many cores it could use: its CPU affinity and its cgroups' quotas, not what was idle
precheck.py runs its command as a child and says how it ended. A holder that called `take()` is itself the
suite: it calls `slot.ended("passed")` (or another word above) once its workers have ended, which writes the
line and keeps the slot; one that said nothing leaves a line with `ended` null at `release()` or at its exit.
A run inside a holder leaves none, nor does a pass taken over from an earlier head, a run killed outright or
stopped while it writes its line, or a holder that called `take()` and is ended by a signal it does not catch: no handler is installed in it. The
file keeps the newest 5000 lines. A line that cannot be measured or written stops nothing.

    suite_slot.py status        the limit, where it came from, the holders and the waiters (--json, where `from` is
                                where the limit came from and `caller_default` what a run from this shell gets with no file)
    suite_slot.py usage         per repo and command: the runs, and the median and 90th percentile of the wait,
                                the run time, the cores used and the peak memory, each over the lines that have it (--json)
"""

from __future__ import annotations

import atexit
import contextlib
import fcntl
import json
import math
import os
import resource
import select
import subprocess
import sys
import time
from collections.abc import Callable
from pathlib import Path
from typing import Any, Protocol, TypeVar

_T = TypeVar("_T")

SUITE_GB = 3.0          # what one full suite is reckoned to take, in GB
SPARE_GB = 1.0          # kept free beside the suite itself
YOUNG = 300.0           # a holder younger than this has not yet taken its suite's memory
POLL = 5.0              # seconds between looks while waiting
SAY_EVERY = 60.0        # a waiting line each minute
STALE = 3 * POLL        # a waiter not seen this long is passed over (TD-328)
PROMOTE_AFTER = 20      # minutes before an unattended waiter goes in line as a person's run would (TD-328)
PROMOTE_KEY = "suite-promote-after"
ENV_UNATTENDED = "CADENCE_SUITE_UNATTENDED"
CG = Path("/sys/fs/cgroup")
GB = 1024 ** 3
ENV_SLOT = "CADENCE_SUITE_SLOT"
USE_FILE = "use.jsonl"  # one line a run (TD-360); never a name `slot-*` or `wait-*` matches
USE_LINES = 5000        # the newest kept, about 2 MB
USE_LOCK_S = 2.0        # the longest a run waits for another's write of its line
SAMPLE = 5.0            # seconds between looks at a run's processes; the first few come sooner
ENDS = ("passed", "failed", "bound", "stopped", "not-run")


def slot_dir() -> Path:
    d = os.environ.get("CADENCE_SUITE_DIR")
    return Path(d).expanduser() if d else Path.home() / ".cache" / "agent-cadence" / "suites"


def proc_start(pid: int) -> int | None:
    """Field 22 of /proc/<pid>/stat: with the pid it names one process, never a reused pid."""
    try:
        stat = Path(f"/proc/{pid}/stat").read_text(encoding="utf-8")
        return int(stat.rsplit(")", 1)[1].split()[19])
    except (OSError, ValueError, IndexError):
        return None


def live(pid: object, start: object) -> bool:
    return isinstance(pid, int) and pid > 0 and isinstance(start, int) and proc_start(pid) == start


def _read(p: Path) -> dict | None:
    """A slot's or a wait file's record, or None for one empty, half-written or not a live process's."""
    try:
        rec = json.loads(p.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    return rec if isinstance(rec, dict) and live(rec.get("pid"), rec.get("start")) else None


# --- cgroups: the caller's own and its ancestors, as /sys/fs/cgroup paths (cgroup v2 only) ---

def _cgroup_of(pid: int | str = "self") -> Path | None:
    try:
        for line in Path(f"/proc/{pid}/cgroup").read_text(encoding="utf-8").splitlines():
            if line.startswith("0::"):
                return CG / line[3:].lstrip("/")
    except OSError:
        pass
    return None


def _chain(cg: Path | None) -> list[Path]:
    """The cgroup and each ancestor below the root, innermost first."""
    out: list[Path] = []
    while cg is not None and cg != CG and CG in cg.parents:
        out.append(cg)
        cg = cg.parent
    return out


def _num(p: Path) -> int | None:
    try:
        v = p.read_text(encoding="utf-8").split()[0]
    except (OSError, IndexError):
        return None
    return int(v) if v.isdigit() else None


def _mem_limit(cg: Path) -> int | None:
    return _num(cg / "memory.max")


def _cg_free(cg: Path, limit: int) -> int:
    """Free under a limit: the limit less what it holds and cannot freely reclaim (inactive file pages)."""
    cur = _num(cg / "memory.current") or 0
    inactive = 0
    try:
        for line in (cg / "memory.stat").read_text(encoding="utf-8").splitlines():
            k, _, v = line.partition(" ")
            if k == "inactive_file" and v.strip().isdigit():
                inactive = int(v)
    except OSError:
        pass
    return limit - max(0, cur - inactive)


def _meminfo(key: str) -> int | None:
    try:
        for line in Path("/proc/meminfo").read_text(encoding="utf-8").splitlines():
            if line.startswith(key + ":"):
                return int(line.split()[1]) * 1024
    except (OSError, ValueError, IndexError):
        pass
    return None


def _cpus(chain: list[Path]) -> float:
    for cg in chain:
        try:
            q, period = (cg / "cpu.max").read_text(encoding="utf-8").split()[:2]
            if q != "max":
                return int(q) / int(period)
        except (OSError, ValueError):
            continue
    return float(os.cpu_count() or 1)


def default_limit() -> tuple[int, str]:
    """The N a run started by this caller gets with no `limit` file, and its working: it reads the caller's own cgroup."""
    chain = _chain(_cgroup_of())
    mem = next((m for m in (_mem_limit(c) for c in chain) if m), None)
    where = "the cgroup's" if mem else "the machine's"
    mem = mem or _meminfo("MemTotal") or 0
    cores = _cpus(chain)
    n = max(1, min(int(mem / 2 / (SUITE_GB * GB)), int(cores // 4)))
    return n, f"half of {mem / GB:.0f} GB over {SUITE_GB:.0f} GB, {cores:g} cores over 4, {where}"


def _from_file(d: Path) -> str:
    return f"from {d / 'limit'}"


def limit(d: Path | None = None) -> tuple[int, str]:
    """N, and where it came from: the `limit` file, which does not say whether a person chose its number, else the default."""
    d = d or slot_dir()
    try:
        v = (d / "limit").read_text(encoding="utf-8").strip()
        if v.isdigit() and int(v) >= 1:
            return int(v), _from_file(d)
    except (OSError, ValueError):   # ValueError: not UTF-8, or a digit int() refuses, such as "²" (TD-411)
        pass
    return default_limit()


def holders(d: Path | None = None) -> list[dict]:
    d = d or slot_dir()
    out = []
    for p in sorted(d.glob("slot-*")):
        rec = _read(p)
        if rec:
            out.append({**rec, "slot": p.name})
    return out


def waiters(d: Path | None = None) -> list[dict]:
    d = d or slot_dir()
    return [r for r in (_read(p) for p in sorted(d.glob("wait-*"))) if r]


def sweep_waits(d: Path) -> None:
    """Remove the wait files that runs killed in line left behind (TD-536). Neither test is enough alone: a stopped
    waiter's file is old, and a waiter in another pid namespace reads as dead."""
    for p in [*d.glob("wait-*"), *d.glob(".wait-*.tmp")]:
        if _read(p) is not None:
            continue
        with contextlib.suppress(OSError):   # another run swept it first, or it cannot be removed: never a reason to stop
            if time.time() - p.stat().st_mtime > STALE:   # read last: a new run may just have been given the dead one's pid
                p.unlink()


def _mins(since: object) -> str:
    return f"{int(max(0, time.time() - since) // 60)}m" if isinstance(since, (int, float)) else "?"


def _who(h: dict) -> str:
    return (f"{h.get('repo') or '?'} {h.get('what') or '?'}, {_mins(h.get('since'))}"
            + (", unattended" if h.get("unattended") is True else ""))


def promote_after() -> tuple[int, str | None]:
    """The machine's `suite-promote-after`, in minutes (cadence.md §9.18), else PROMOTE_AFTER; and a warning
    when the setting could not be read. Read through the sibling cadence_config.py, never a second parser."""
    here = str(Path(__file__).resolve().parent)
    added = here not in sys.path   # a caller that loads this file by path (spec_from_file_location) has no sibling import
    if added:
        sys.path.insert(0, here)
    try:
        import cadence_config as C
        v, _ = C.resolve(PROMOTE_KEY, C.sources(None))
    except Exception as e:   # noqa: BLE001 — a setting that cannot be read never stops a suite
        return PROMOTE_AFTER, f"suite slot: {PROMOTE_KEY} not read ({e}) — {PROMOTE_AFTER} minutes"
    finally:
        if added and here in sys.path:   # only for the import: the caller's own modules keep their names
            sys.path.remove(here)
    return (v if isinstance(v, int) and v >= 1 else PROMOTE_AFTER), None


def unattended_env() -> bool:
    return os.environ.get(ENV_UNATTENDED, "").strip() == "1"


def order_key(w: dict, now: float, after_s: float) -> tuple:
    """(not urgent, since, pid): a person's run first, an unattended one once it has waited after_s."""
    since = s if isinstance(s := w.get("since"), (int, float)) else now
    urgent = w.get("unattended") is not True or now - since >= after_s
    return (not urgent, since, w.get("pid") or 0)


def seen_lately(w: dict, now: float) -> bool:
    """A waiter whose last look is past STALE stops counting; one with no `seen` (an older pin's) always counts."""
    seen = w.get("seen")
    return not isinstance(seen, (int, float)) or now - seen <= STALE


def room(others: list[dict]) -> str | None:
    """None when memory leaves room for one more suite; else what is short, in words."""
    me = _cgroup_of()
    young = [h for h in others if isinstance(h.get("since"), (int, float)) and time.time() - h["since"] < YOUNG]
    young_cg = [(h, set(_chain(_cgroup_of(h["pid"])))) for h in young]
    avail = _meminfo("MemAvailable")
    if avail is not None:
        need = (SUITE_GB + SPARE_GB + SUITE_GB * len(young)) * GB
        if avail < need:
            return f"short of memory, {avail / GB:.1f} GB free of {need / GB:.0f} needed"
    for cg in _chain(me):
        lim = _mem_limit(cg)
        if not lim:
            continue
        sharing = sum(1 for _, chain in young_cg if cg in chain)
        need = (SUITE_GB + SPARE_GB + SUITE_GB * sharing) * GB
        free = _cg_free(cg, lim)
        if free < need:
            return f"short of memory, {free / GB:.1f} GB free of {need / GB:.0f} needed under {cg.name}"
    return None


# --- what a run used (TD-360): one line in USE_FILE, and never in the run's way ---

def _procs() -> dict[int, tuple[int, int, int, int]]:
    """Every process: pid -> (parent, session, start, CPU ticks with those of the children it waited for)."""
    out = {}
    for e in os.listdir("/proc"):
        if e.isdigit():
            try:
                with open(f"/proc/{e}/stat", encoding="utf-8", errors="replace") as fh:
                    f = fh.read().rsplit(")", 1)[1].split()
                out[int(e)] = (int(f[1]), int(f[3]), int(f[19]), sum(map(int, f[11:15])))
            except (OSError, ValueError, IndexError):
                pass   # it ended meanwhile
    return out


def _tree(root: int, procs: dict[int, tuple[int, int, int, int]], seen: set[tuple[int, int]]) -> set[int]:
    """The live pids of a run: `root`, its session's and all below them, and those seen in it before (`seen`,
    by pid and start), so one whose parent ended still counts."""
    kids: dict[int, list[int]] = {}
    for pid, (parent, *_) in procs.items():
        kids.setdefault(parent, []).append(pid)
    todo = [p for p, (_, sess, start, _) in procs.items() if p == root or sess == root or (p, start) in seen]
    out: set[int] = set()
    while todo:
        p = todo.pop()
        if p not in out:
            out.add(p)
            todo += kids.get(p, [])
    return out


def _pss(pid: int) -> int | None:
    try:
        with open(f"/proc/{pid}/smaps_rollup", encoding="utf-8") as fh:
            for line in fh:
                if line.startswith("Pss:"):
                    return int(line.split()[1]) * 1024
    except (OSError, ValueError, IndexError):
        pass   # it ended meanwhile, or is not ours to read
    return None


def _cpu_stat(cg: Path) -> float | None:
    """The cgroup's CPU seconds so far."""
    try:
        for line in (cg / "cpu.stat").read_text(encoding="utf-8").splitlines():
            if line.startswith("usage_usec "):
                return int(line.split()[1]) / 1e6
    except (OSError, ValueError):
        pass
    return None


def _own_cgroup() -> Path | None:
    """This process's cgroup when nothing but it and what it started is in it, else None."""
    cg = _cgroup_of()
    try:
        pids = {int(x) for x in (cg / "cgroup.procs").read_text(encoding="utf-8").split()} if cg else set()
        if not cg or not pids or any(p.is_dir() for p in cg.iterdir()):
            return None
    except (OSError, ValueError):
        return None
    procs = _procs()
    mine = _tree(os.getpid(), procs, set())
    return None if any(p == 0 or (p in procs and p not in mine) for p in pids) else cg   # 0: outside our pid namespace


def _cores() -> float:
    return min([float(len(os.sched_getaffinity(0))), *(_cpus([c]) for c in _chain(_cgroup_of()))])


def _rusage(own: bool) -> float:
    rs = [resource.getrusage(resource.RUSAGE_CHILDREN)] + ([resource.getrusage(resource.RUSAGE_SELF)] if own else [])
    return sum(r.ru_utime + r.ru_stime for r in rs)


def _try_(fn: Callable[[], _T]) -> _T | None:
    """fn(), or None when it cannot say: a figure that cannot be had is null."""
    try:
        return fn()
    except Exception:   # noqa: BLE001 — the record never stops a run
        return None


def _append(path: Path, rec: dict) -> None:
    """Add one line under a lock, so runs ending together each keep theirs, and keep the newest USE_LINES."""
    path.parent.mkdir(parents=True, exist_ok=True)
    fd = os.open(path.parent / ".use.lock", os.O_RDWR | os.O_CREAT, 0o644)
    try:
        end = time.monotonic() + USE_LOCK_S
        while True:
            try:
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() >= end:
                    raise
                time.sleep(0.02)
        had = path.read_bytes() if path.exists() else b""
        new = json.dumps(rec).encode() + b"\n"
        lines = had.splitlines(keepends=True)
        if lines and not had.endswith(b"\n"):   # a line cut short by a full disk is closed first
            lines[-1] += b"\n"
        if len(lines) >= USE_LINES:
            tmp = path.parent / ".use.tmp"
            tmp.write_bytes(b"".join(lines[len(lines) - USE_LINES + 1:]) + new)
            os.replace(tmp, path)
        else:
            with open(path, "ab") as f:
                f.write((b"\n" if had and not had.endswith(b"\n") else b"") + new)
    finally:
        os.close(fd)


class Use:
    """One run's line (the module's docstring). `start()` just before its command is started, and `unstart()` when
    that fails; `begin()` once it runs (alone, where no command is started), `end(how)` when it stops (the first
    call counts), `finish(how)` writes the line, once. None of them raises an error of its own."""

    def __init__(self, what: str, repo: str = "", unattended: bool | None = None, commit: str | None = None,
                 cmd: str | None = None, scope: str | None = None) -> None:
        self.pid = os.getpid()
        self.path = _try_(lambda: slot_dir() / USE_FILE)   # now: the holder may move HOME later
        self.on = self.path is not None and not _try_(nested)
        self.rec: dict = dict.fromkeys(("at", "repo", "what", "cmd", "scope", "commit", "ended", "waited_s", "ran_s", "cpu_s",
                                        "peak_mem", "mem_by", "others", "limit", "unattended", "cores"))
        self.rec.update(repo=repo or None, what=what, cmd=cmd, scope=scope, commit=commit,
                        unattended=unattended_env() if unattended is None else unattended)
        self.root = self.skip = 0
        self.t0: float | None = None
        # all set here: a signal's exception may leave begin() at any line, and end() still has to answer
        self.cpu0: float | None = None
        self.cg: Path | None = None
        self.cg0: tuple[float | None, int | None] = (None, None)
        self.pipe = -1   # what the sampler has seen, read at the end
        self.over = self.written = False
        self.peak = self.ticks = 0
        self.seen: set[tuple[int, int]] = set()

    @property
    def slots(self) -> Path:
        """The folder the record is in, with the slots; asked only where the record is on, which is where it was found."""
        if self.path is None:
            raise RuntimeError("no slot folder was found")
        return self.path.parent

    def start(self) -> None:
        """The run is about to start: what can be noted without its process, so a stop before begin() finds it (TD-413)."""
        if self.on:
            _try_(self._start)

    def _start(self) -> None:
        self.rec["others"] = _try_(lambda: sum(1 for h in holders(self.slots) if h.get("pid") != self.pid))
        self.rec["limit"] = _try_(lambda: limit(self.slots)[0])
        self.rec["cores"] = _try_(_cores)
        self.t0 = time.monotonic()   # last: a stop above comes before any command

    def unstart(self) -> None:
        """The command could not be started: nothing ran."""
        self.t0 = self.rec["others"] = self.rec["cores"] = None

    def begin(self, child: int | None = None) -> None:
        """The run starts: `child` is its process, or None when this process is the suite."""
        if self.on:
            _try_(lambda: self._begin(child))

    def _begin(self, child: int | None) -> None:
        self.root = child or self.pid
        if self.t0 is None:
            self._start()
        self.cg = _try_(_own_cgroup)
        if child is not None and self.cg != _try_(lambda: _cgroup_of(child)):   # a child in a scope of its own: ours is not the run's
            self.cg = None
        self.cg0 = (_cpu_stat(self.cg), _num(self.cg / "memory.peak")) if self.cg else (None, None)
        _try_(self._sampler)   # after the cgroup is judged: the sampler is in it, and is not the run's
        self.cpu0 = _try_(lambda: _rusage(child is None))

    def look(self) -> None:
        """One sample of the run's processes: their PSS together, and their CPU."""
        with contextlib.suppress(Exception):
            procs = _procs()
            pids = _tree(self.root, procs, self.seen) - {self.skip}
            self.seen = {(p, procs[p][2]) for p in pids}
            self.ticks = max(self.ticks, sum(procs[p][3] for p in pids))
            self.peak = max(self.peak, sum(_pss(p) or 0 for p in pids))

    def _sampler(self) -> None:
        """Start the process that looks at the run while it runs (watch()). Not a thread: one makes a fork of the
        suite warn from Python 3.12 on, and hooks around the fork would swallow a signal's exception. It is no child
        of ours either, so a suite that waits for any child never meets it. It ends when our end of the pipe closes."""
        self.pipe, w = os.pipe()
        try:
            os.set_blocking(self.pipe, False)
            subprocess.run([sys.executable, "-I", os.path.abspath(__file__), "_watch", str(self.root), str(w)], pass_fds=(w,),
                           cwd="/", stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                           timeout=10, check=False)
        finally:
            os.close(w)

    def _seen_by_sampler(self) -> None:
        """Take in the most the sampler saw, and let it end."""
        fd, self.pipe = self.pipe, -1
        if fd < 0:
            return
        try:
            data = b""
            with contextlib.suppress(BlockingIOError):
                while b := os.read(fd, 65536):
                    data += b
            for line in data.splitlines():
                peak, ticks = map(int, line.split())
                self.peak, self.ticks = max(self.peak, peak), max(self.ticks, ticks)
        finally:
            os.close(fd)

    def end(self, how: str | None = None) -> None:
        if self.over or os.getpid() != self.pid:
            return
        self.over = True
        self.rec["at"] = round(time.time(), 1)
        self.rec["ended"] = how if how in ENDS else None
        _try_(lambda: self._measure(how))

    def _measure(self, how: str | None) -> None:
        if self.rec["limit"] is None and self.on:
            self.rec["limit"] = _try_(lambda: limit(self.slots)[0])
        if self.t0 is None:
            return
        self.rec["ran_s"] = round(time.monotonic() - self.t0, 1)
        _try_(self._seen_by_sampler)
        cpu0 = self.cpu0
        cpu = None if cpu0 is None else _try_(lambda: _rusage(self.root == self.pid) - cpu0)
        if self.ticks and self.root != self.pid and how in ("bound", "stopped"):   # what a kill ended was never waited for by its parent
            cpu = max(cpu or 0.0, self.ticks / os.sysconf("SC_CLK_TCK"))
        peak, by = self.peak or None, "pss" if self.peak else None
        if self.cg:
            c, m = _cpu_stat(self.cg), _num(self.cg / "memory.peak")
            if c is not None and self.cg0[0] is not None:
                cpu = c - self.cg0[0]
            if m is not None and self.cg0[1] is not None and m > self.cg0[1]:   # else the peak was before this run
                peak, by = m, "cgroup"
        self.rec.update(cpu_s=None if cpu is None else round(cpu, 1), peak_mem=peak, mem_by=by)

    def finish(self, how: str | None = None) -> None:
        if not self.on or self.path is None or self.written or os.getpid() != self.pid:   # a fork of the holder writes nothing
            return
        self.written = True
        try:
            self.end(how)
            _append(self.path, self.rec)
        except Exception as e:   # noqa: BLE001 — the record never stops a run
            with contextlib.suppress(Exception):
                print(f"suite slot: what this run used is not recorded ({e})", file=sys.stderr, flush=True)


def watch(root: int, fd: int) -> None:
    """The sampler: a process of its own, in its own session, that looks at `root`'s run and writes `<peak> <ticks>`
    to `fd` as they grow, until the run's root ends or the pipe's reader is gone."""
    if os.fork():
        os._exit(0)   # our starter waits for this one alone
    os.setsid()
    u = Use("")
    u.root, u.skip = root, os.getpid()
    start, gap, told = proc_start(root), SAMPLE / 32, (0, 0)
    os.set_blocking(fd, False)
    gone = select.poll()
    gone.register(fd, 0)   # POLLERR alone: no reader is left
    while not gone.poll(gap * 1000) and start is not None and proc_start(root) == start:
        u.look()
        if u.peak > told[0] * 1.01 or u.ticks > told[1] * 1.01:   # few lines, however long the run: the pipe never fills
            told = (u.peak, u.ticks)
            with contextlib.suppress(BlockingIOError):
                os.write(fd, b"%d %d\n" % told)
        gap = min(SAMPLE, gap * 2)


def read_use(d: Path | None = None) -> list[dict]:
    """The lines of USE_FILE, oldest first; one that cannot be read is passed over."""
    try:
        text = ((d or slot_dir()) / USE_FILE).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return []
    recs = (_try_(lambda ln=ln: json.loads(ln)) for ln in text.splitlines())
    return [r for r in recs if isinstance(r, dict)]


def usage(recs: list[dict]) -> list[dict]:
    """Per repo and command (the `[cmd …]` mark, else what ran): the runs, how they ended, and `[median, 90th
    percentile]` (nearest rank) of each figure over the lines that have it, null where none has."""
    def num(v: object) -> bool:
        return isinstance(v, (int, float)) and not isinstance(v, bool)

    def two(vals: list) -> list | None:
        v = sorted(x for x in vals if num(x))
        if not v:
            return None
        mid = (v[(len(v) - 1) // 2] + v[len(v) // 2]) / 2
        return [round(mid, 2), round(v[math.ceil(0.9 * len(v)) - 1], 2)]
    groups: dict[tuple[str, str], list[dict]] = {}
    for r in recs:
        groups.setdefault((str(r.get("repo") or "?"), str(r.get("cmd") or r.get("what") or "?")), []).append(r)
    out = []
    for (repo, command), rs in sorted(groups.items()):
        ended: dict[str, int] = {}
        for r in rs:
            k = str(r.get("ended") or "unsaid")
            ended[k] = ended.get(k, 0) + 1
        out.append({"repo": repo, "command": command, "scope": rs[-1].get("scope"), "runs": len(rs), "ended": ended,
                    "waited_s": two([r.get("waited_s") for r in rs]), "ran_s": two([r.get("ran_s") for r in rs]),
                    "cores_used": two([r["cpu_s"] / r["ran_s"] for r in rs
                                       if num(r.get("cpu_s")) and num(r.get("ran_s")) and r["ran_s"] > 0]),
                    "peak_mem": two([r.get("peak_mem") for r in rs])})
    return out


class Slot:
    """A held slot: its open, locked file. Closing it (or the process ending) frees it. `use` is the run's line
    when the holder is itself the suite; precheck.py keeps its own."""

    def __init__(self, fd: int, n: int, path: Path, waited: float, use: Use | None = None) -> None:
        self.fd, self.n, self.path, self.waited, self.use = fd, n, path, waited, use

    def ended(self, how: str) -> None:
        """The suite this process is has ended, `how` one of ENDS: its line is written now (TD-360) and the slot
        stays held. Call it once its workers have ended, or their CPU is not counted."""
        if self.use is not None:
            self.use.finish(how)

    def env(self) -> dict[str, str]:
        return {ENV_SLOT: f"{self.n}:{os.getpid()}:{proc_start(os.getpid())}"}

    def release(self) -> None:
        if self.fd >= 0:
            try:
                os.ftruncate(self.fd, 0)
            except OSError:
                pass
            os.close(self.fd)
            self.fd = -1
        if self.use is not None:
            self.use.finish()   # nothing when ended() was called


def nested(d: Path | None = None) -> bool:
    """True when this run is inside a holder that still holds its slot (CADENCE_SUITE_SLOT)."""
    v = os.environ.get(ENV_SLOT, "")
    try:
        n, pid, start = v.split(":")
        rec = _read((d or slot_dir()) / f"slot-{int(n)}")
        return bool(rec) and rec.get("pid") == int(pid) and rec.get("start") == int(start)
    except ValueError:
        return False


def _try(d: Path, n: int) -> int | None:
    p = d / f"slot-{n}"
    fd = os.open(p, os.O_RDWR | os.O_CREAT, 0o644)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        os.close(fd)
        return None
    return fd


class Elsewhere(Protocol):
    """A caller's other machines (suite_worker.Pool): false when it has none."""

    def __bool__(self) -> bool: ...
    def hosts(self) -> list[str]: ...
    def take(self, d: Path, rec: dict, wanted: set[str], seen: Callable[[], object]) -> Any: ...   # noqa: ANN401 a suite_worker.Held, whose module imports this one


def _usable_dir(d: Path) -> OSError | None:
    """Make the slot directory; why no file can be made and locked there, or None."""
    try:
        d.mkdir(parents=True, exist_ok=True)
        probe = os.open(d / ".probe", os.O_RDWR | os.O_CREAT, 0o644)
        try:
            fcntl.flock(probe, fcntl.LOCK_SH | fcntl.LOCK_NB)
        finally:
            os.close(probe)
    except OSError as e:
        return e
    return None


class _Wait:
    """One run's wait for a slot of `d`: its place in line, the file that shows it there, and its looks for a free slot."""

    def __init__(self, d: Path, me: dict, use: Use, after_s: float, since: float | None) -> None:
        self.d, self.me, self.use, self.after_s = d, me, use, after_s
        self.t0 = time.time()
        self.place = self.t0 if since is None else since
        self.pool: Elsewhere | None = None
        self.said = -SAY_EVERY
        self.short: str | None = None   # what memory lacks, where that and not the order keeps the slot
        self.file = d / f"wait-{os.getpid()}"
        self.tmp = d / f".wait-{os.getpid()}.tmp"   # not matched by waiters()' wait-* glob

    def waited(self) -> float:
        return time.time() - self.t0

    def note_wait(self) -> None:
        self.use.rec["waited_s"] = round(self.waited(), 1)

    def mark(self) -> None:
        """The wait file, whole: written before the first look, so runs arriving together are ordered,
        and at every look, which moves `seen`."""
        rec = {**self.me, "since": self.place, "seen": time.time(), **({"short": self.short} if self.short else {}),
               **({"workers": self.pool.hosts()} if self.pool else {})}
        try:
            self.tmp.write_text(json.dumps(rec), encoding="utf-8")
            os.replace(self.tmp, self.file)   # whole, never half a record or the waiter twice
        except OSError:
            pass   # unseen by others, never a reason to stop waiting

    def unmark(self) -> None:
        self.file.unlink(missing_ok=True)
        self.tmp.unlink(missing_ok=True)

    def ahead(self) -> list[dict]:
        """The waiters ahead of this run."""
        now = time.time()
        mine = order_key({**self.me, "since": self.place}, now, self.after_s)
        return [w for w in waiters(self.d)
                if w.get("pid") != self.me["pid"] and seen_lately(w, now) and order_key(w, now, self.after_s) < mine]

    def elsewhere(self, ahead: list[dict]) -> Any:   # noqa: ANN401 what `pool` hands over, or None
        """A slot of another machine that no waiter of `ahead` still asks, or None."""
        if not self.pool:
            return None
        far = self.pool.take(self.d, self.me, {h for w in ahead for h in w.get("workers") or []}, self.mark)
        if far is not None:
            far.waited, far.since = self.waited(), self.place
            self.use.rec["waited_s"] = round(far.waited, 1)
        return far

    def here(self, n: int, ahead: int) -> tuple[int, int] | None:
        """(the open file, the number) of a slot of this machine's `n`, held for this run; None when its turn has not come."""
        hs = holders(self.d)
        held = {h["slot"] for h in hs}
        free = [i for i in range(n) if f"slot-{i}" not in held]
        high = [i for i in free if i > 0]
        refused = room(hs) if high else None   # one more suite past the first: does memory leave room?
        usable = (1 if 0 in free else 0) + (0 if refused else len(high))
        self.short = refused if refused and 0 not in free else None   # memory, not the order, keeps the slot
        return self._lock(n) if ahead < usable else None

    def _lock(self, n: int) -> tuple[int, int] | None:
        for i in range(n):
            fd = _try(self.d, i)
            if fd is None:
                continue
            # the record first, so a run taking the next slot in the same breath counts this one as young
            os.ftruncate(fd, 0)
            os.pwrite(fd, json.dumps({**self.me, "since": time.time()}).encode(), 0)
            if i > 0:
                self.short = room([h for h in holders(self.d) if h.get("pid") != self.me["pid"]])
                if self.short:
                    os.ftruncate(fd, 0)
                    os.close(fd)
                    return None
            return fd, i
        return None

    def tell(self, say: Callable[[str], object], n: int, ahead: list[dict]) -> None:
        """Say what the run waits for, once in SAY_EVERY."""
        if time.time() - self.said < SAY_EVERY:
            return
        self.said = time.time()
        hs = holders(self.d)
        so_far = f", {int(self.waited() // 60)}m so far" if self.waited() >= 60 else ""
        mine_s = ", this run unattended" if self.me["unattended"] else ""
        if self.short:
            say(f"waiting for a suite slot: {self.short}{mine_s}{so_far}")
            return
        behind = f", behind {len(ahead)} waiting ({'; '.join(_who(w) for w in ahead)})" if ahead else ""
        who = "; ".join(_who(h) for h in hs) or "none readable"
        say(f"waiting for a suite slot, {len(hs)} of {n} held ({who}){behind}{mine_s}{so_far}")


def _await_slot(wait: _Wait, say: Callable[[str], object], sleep: Callable[[float], object], own: bool) -> Any:   # noqa: ANN401 as take()
    """Look until a slot is this run's: a Slot, or what the pool hands over. `own`: this process is the suite."""
    while True:
        n, _ = limit(wait.d)
        ahead = wait.ahead()
        if wait.pool:
            far = wait.elsewhere(ahead)
            if far is not None:
                return far
            ahead = wait.ahead()   # a look at a worker takes seconds
        got = wait.here(n, len(ahead))
        if got:
            fd, i = got
            wait.note_wait()
            if own:
                wait.use.begin()
                atexit.register(wait.use.finish)
            return Slot(fd, i, wait.d / f"slot-{i}", wait.waited(), wait.use if own else None)
        wait.mark()
        wait.tell(say, n, ahead)
        sleep(POLL)


def take(what: str, repo: str = "", sid: str | None = None, say: Callable[[str], object] | None = None,
         sleep: Callable[[float], object] = time.sleep, unattended: bool | None = None, use: Use | None = None,
         pool: Elsewhere | None = None, since: float | None = None) -> Any:   # noqa: ANN401 a Slot, None, or what `pool` hands over
    """Wait for and take a slot; None when this run is nested or the directory cannot be used (said once).
    `say` prints a line (default: stderr). `unattended` says no person waits on this run (default: whether
    CADENCE_SUITE_UNATTENDED=1 is set), which puts it behind every person's run until it has waited the
    machine's suite-promote-after (TD-328). `use` is the line of a caller that runs its suite as a child and
    writes the line itself; without one this process is the suite, and its line is written by `ended()`,
    `release()` or its exit (TD-360). `pool` is a caller's other machines (suite_worker.Pool, TD-401): asked at each look,
    before this machine's own slots, for a machine no earlier waiter still asks; what it hands over is returned in a Slot's place.
    `since` keeps the place in line of a run that lost its worker."""
    say = say or (lambda s: print(s, file=sys.stderr, flush=True))
    d = slot_dir()
    if nested(d):
        return None
    unusable = _usable_dir(d)
    if unusable:
        say(f"suite slot: cannot use {d} ({unusable}) — this suite runs uncounted")
        return None
    sid = sid if sid is not None else (os.environ.get("CADENCE_SUITE_SID") or os.environ.get("SHIFTLEAD_SESSION") or "")
    unattended = unattended_env() if unattended is None else bool(unattended)
    after_m, warn = promote_after()
    if warn:
        say(warn)
    me = {"pid": os.getpid(), "start": proc_start(os.getpid()), "sid": sid, "repo": repo, "what": what,
          "unattended": unattended}
    wait = _Wait(d, me, use or Use(what, repo, unattended), after_m * 60.0, since)
    wait.pool = pool
    sweep_waits(d)
    try:
        wait.mark()
        return _await_slot(wait, say, sleep, own=use is None)
    except (KeyboardInterrupt, SystemExit):   # stopped in line: a wait, and no run
        wait.note_wait()
        wait.use.finish("stopped")
        raise
    finally:
        wait.unmark()


def print_usage(rows: list[dict], path: Path) -> None:
    if not rows:
        print(f"no runs recorded in {path}")
        return

    def cell(v: list | None, show: Callable[[float], str]) -> str:
        return " / ".join(show(x) for x in v) if v else "-"

    def secs(x: float) -> str:
        return f"{x:.0f}s" if x < 100 else f"{x / 60:.1f}m"
    table = [("repo", "command", "runs", "wait", "run time", "cores used", "peak memory", "ended")]
    for r in rows:
        table.append((r["repo"], r["command"] + (f" {r['scope']}" if r["scope"] else ""), str(r["runs"]),
                      cell(r["waited_s"], secs), cell(r["ran_s"], secs), cell(r["cores_used"], lambda x: f"{x:.1f}"),
                      cell(r["peak_mem"], lambda x: f"{x / GB:.2f} GB"),
                      ", ".join(f"{n} {k}" for k, n in sorted(r["ended"].items()))))
    wide = [max(len(row[i]) for row in table) for i in range(len(table[0]))]
    print(f"each figure: median / 90th percentile ({path})")
    for row in table:
        print("  ".join(c.ljust(w) for c, w in zip(row, wide, strict=True)).rstrip())


def main(argv: list[str] | None = None) -> int:
    argv = sys.argv[1:] if argv is None else argv
    if len(argv) == 3 and argv[0] == "_watch":   # started by Use, never by hand
        with contextlib.suppress(BrokenPipeError):
            watch(int(argv[1]), int(argv[2]))
        return 0
    if argv and argv[0] in ("-h", "--help"):
        print((__doc__ or "").strip())   # none under python3 -OO
        return 0
    if not argv or argv[0] not in ("status", "usage"):
        print("usage: suite_slot.py status|usage [--json]   (--help says more)", file=sys.stderr)
        return 2
    d = slot_dir()
    if argv[0] == "usage":
        rows = usage(read_use(d))
        if "--json" in argv:
            print(json.dumps(rows))
            return 0
        print_usage(rows, d / USE_FILE)
        return 0
    n, src = limit(d)
    own, working = default_limit()
    hs, ws = (holders(d), waiters(d)) if d.is_dir() else ([], [])
    if "--json" in argv:
        print(json.dumps({"dir": str(d), "limit": n, "from": src, "caller_default": own, "holders": hs, "waiters": ws}))
        return 0
    if src == _from_file(d):
        print(f"suites at once: {n}, {src} (its writer says why: on a ShiftLead machine, `ao doctor`)")
        print(f"with no file, a run started here would allow {own}: {working}")
    else:
        print(f"suites at once: {n} ({src})")
    for h in hs:
        print(f"  {h['slot']}: {_who(h)} (pid {h['pid']})")
    for w in ws:
        short = f", {w['short']}" if w.get("short") else ""
        print(f"  waiting: {_who(w)} (pid {w['pid']}){short}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
