#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/suite_slot.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""suite_slot: at most N full test suites at a time on one machine (TD-305; shiftlead's design §6
*Suites at once*, TD-2511).

A run that is a suite takes a slot before it starts and holds it until it ends. The slots are files
`slot-0` .. `slot-<N-1>` in `~/.cache/agent-cadence/suites/` (`CADENCE_SUITE_DIR` names another); a run
takes the first it can `flock` without waiting, lowest first, and writes into it who holds it:
`{pid, start, sid, repo, what, since}`. The lock is the holder's own and never passed to what it runs,
so any end of the holder frees it, a kill included, and nothing is swept. A reader takes no lock: a
slot whose pid and start time are no live process's, or whose text is empty or half-written, is free.

N is the number in the directory's `limit` file (a whole number, 1 or more; an orchestrator such as
shiftlead's host agent writes it from its setting), else this machine's own: the smaller of half the
memory limit over 3 GB (SUITE_GB) and the cores over 4, rounded down, never below one, read from the
caller's own cgroup or the nearest ancestor that sets a limit, else the machine's.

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
look, which moves `seen`. A directory that cannot be made or locked is one warning line, and the run goes
on uncounted. Stdlib only, but for its sibling `cadence_config.py`, read for one machine setting.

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

    suite_slot.py status        the limit, where it came from, the holders and the waiters (--json)
"""

from __future__ import annotations

import fcntl
import json
import os
import sys
import time
from pathlib import Path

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
    """This machine's own N, and what it came from."""
    chain = _chain(_cgroup_of())
    mem = next((m for m in (_mem_limit(c) for c in chain) if m), None)
    where = "the cgroup's" if mem else "the machine's"
    mem = mem or _meminfo("MemTotal") or 0
    cores = _cpus(chain)
    n = max(1, min(int(mem / 2 / (SUITE_GB * GB)), int(cores // 4)))
    return n, f"half of {mem / GB:.0f} GB over {SUITE_GB:.0f} GB, {cores:g} cores over 4, {where}"


def limit(d: Path | None = None) -> tuple[int, str]:
    d = d or slot_dir()
    try:
        v = (d / "limit").read_text(encoding="utf-8").strip()
        if v.isdigit() and int(v) >= 1:
            return int(v), f"set ({d / 'limit'})"
    except OSError:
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
    since = w.get("since") if isinstance(w.get("since"), (int, float)) else now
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


class Slot:
    """A held slot: its open, locked file. Closing it (or the process ending) frees it."""

    def __init__(self, fd: int, n: int, path: Path, waited: float) -> None:
        self.fd, self.n, self.path, self.waited = fd, n, path, waited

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


def take(what: str, repo: str = "", sid: str | None = None, say=None, sleep=time.sleep,
         unattended: bool | None = None) -> Slot | None:
    """Wait for and take a slot; None when this run is nested or the directory cannot be used (said once).
    `say` prints a line (default: stderr). `unattended` says no person waits on this run (default: whether
    CADENCE_SUITE_UNATTENDED=1 is set), which puts it behind every person's run until it has waited the
    machine's suite-promote-after (TD-328)."""
    say = say or (lambda s: print(s, file=sys.stderr, flush=True))
    d = slot_dir()
    if nested(d):
        return None
    try:
        d.mkdir(parents=True, exist_ok=True)
        probe = os.open(d / ".probe", os.O_RDWR | os.O_CREAT, 0o644)   # can we make and lock a file here at all?
        try:
            fcntl.flock(probe, fcntl.LOCK_SH | fcntl.LOCK_NB)
        finally:
            os.close(probe)
    except OSError as e:
        say(f"suite slot: cannot use {d} ({e}) — this suite runs uncounted")
        return None
    sid = sid if sid is not None else (os.environ.get("CADENCE_SUITE_SID") or os.environ.get("SHIFTLEAD_SESSION") or "")
    unattended = unattended_env() if unattended is None else bool(unattended)
    after_m, warn = promote_after()
    if warn:
        say(warn)
    after_s = after_m * 60.0
    me = {"pid": os.getpid(), "start": proc_start(os.getpid()), "sid": sid, "repo": repo, "what": what,
          "unattended": unattended}
    wait_file = d / f"wait-{os.getpid()}"
    tmp = d / f".wait-{os.getpid()}.tmp"   # not matched by waiters()' wait-* glob
    t0 = time.time()
    said = -SAY_EVERY
    short: str | None = None

    def mark() -> None:
        """The wait file, whole: written before the first look, so runs arriving together are ordered,
        and at every look, which moves `seen`."""
        rec = {**me, "since": t0, "seen": time.time(), **({"short": short} if short else {})}
        try:
            tmp.write_text(json.dumps(rec), encoding="utf-8")
            os.replace(tmp, wait_file)   # whole, never half a record or the waiter twice
        except OSError:
            pass   # unseen by others, never a reason to stop waiting

    try:
        mark()
        while True:
            n, src = limit(d)
            now = time.time()
            mine = order_key({**me, "since": t0}, now, after_s)
            ahead = [w for w in waiters(d) if w.get("pid") != me["pid"] and seen_lately(w, now)
                     and order_key(w, now, after_s) < mine]
            hs = holders(d)
            held = {h["slot"] for h in hs}
            free = [i for i in range(n) if f"slot-{i}" not in held]
            high = [i for i in free if i > 0]
            refused = room(hs) if high else None   # one more suite past the first: does memory leave room?
            usable = (1 if 0 in free else 0) + (0 if refused else len(high))
            short = refused if refused and 0 not in free else None   # memory, not the order, keeps the slot
            if len(ahead) < usable:
                for i in range(n):
                    fd = _try(d, i)
                    if fd is None:
                        continue
                    # the record first, so a run taking the next slot in the same breath counts this one as young
                    os.ftruncate(fd, 0)
                    os.pwrite(fd, json.dumps({**me, "since": time.time()}).encode(), 0)
                    if i > 0:
                        short = room([h for h in holders(d) if h.get("pid") != me["pid"]])
                        if short:
                            os.ftruncate(fd, 0)
                            os.close(fd)
                            break
                    return Slot(fd, i, d / f"slot-{i}", time.time() - t0)
            mark()
            if time.time() - said >= SAY_EVERY:
                said = time.time()
                hs = holders(d)
                so_far = f", {int((time.time() - t0) // 60)}m so far" if time.time() - t0 >= 60 else ""
                mine_s = ", this run unattended" if unattended else ""
                behind = f", behind {len(ahead)} waiting ({'; '.join(_who(w) for w in ahead)})" if ahead else ""
                if short:
                    say(f"waiting for a suite slot: {short}{mine_s}{so_far}")
                else:
                    who = "; ".join(_who(h) for h in hs) or "none readable"
                    say(f"waiting for a suite slot, {len(hs)} of {n} held ({who}){behind}{mine_s}{so_far}")
            sleep(POLL)
    finally:
        wait_file.unlink(missing_ok=True)
        tmp.unlink(missing_ok=True)


def main(argv: list[str] | None = None) -> int:
    argv = sys.argv[1:] if argv is None else argv
    if argv and argv[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0
    if not argv or argv[0] != "status":
        print(__doc__.strip().splitlines()[-1].strip(), file=sys.stderr)
        return 2
    d = slot_dir()
    n, src = limit(d)
    hs, ws = (holders(d), waiters(d)) if d.is_dir() else ([], [])
    if "--json" in argv:
        print(json.dumps({"dir": str(d), "limit": n, "from": src, "holders": hs, "waiters": ws}))
        return 0
    print(f"suites at once: {n} ({src})")
    for h in hs:
        print(f"  {h['slot']}: {_who(h)} (pid {h['pid']})")
    for w in ws:
        short = f", {w['short']}" if w.get("short") else ""
        print(f"  waiting: {_who(w)} (pid {w['pid']}){short}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
