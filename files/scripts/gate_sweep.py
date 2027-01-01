#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/gate_sweep.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""The gate sweep: what nothing-waits-silently files, closes and lifts in this repo now, as a plan or, with
``--apply``, as PRs (TD-219; ledgerboard's target design §3.2, §1.2, §4.4).

    gate_sweep.py [--apply] [--json] [--timeout S] [--reask-days N] [--event-age-days N]

Every gate in ``**Blocked by:**`` has a way out (a decision is answered, an ``until`` date comes, an event's
check passes); the sweep is what notices one that is stuck. **What it decides is ledgerboard's ``sweep()``**,
a pure function; this script is the I/O around it:

- **What it reads.** This repo's ledger and archive, and every board on this machine's roster, each read
  whole through ledgerboard's ``load_board()`` (v3.0, TD-263: the directory ``docs/user_attention/`` where the
  tree holds one, else ``docs/user_attention.md`` — a v2 board and its archive, or a stub naming the
  directory; ``$AGENT_CADENCE_REG_DIR`` honoured) —
  each read from its clone's ``origin/<default>`` where that ref exists (what is merged, never a session's
  edit in progress), else its working tree. Nothing is fetched: a stale clone reads stale, and a board
  missing from a clone counts as not covering (§3.2). This repo's own board must be there: event items go
  on it (a moved repo, below, may have none). A clone whose origin is this repo's (another worktree) is read once, as this repo.
- **What it files, and when not** (cadence.md §2.14.4). An event check's error is an ``act`` item, never read as
  not yet; an event that can no longer happen (its PR closed unmerged) or still waits past the event age is a
  ``decide``; a decision whose person no board lists, and a lift that could not be written, are ``act`` items. A decision is
  deferred while its entry's Blocked by names a blocker in flight: an open entry here, another repo's id the roster
  reads open, or, for a part whose ``Part of`` parent carries the same gate, the parent's blocker. An item is filed
  only when none for that gate is open or decided, and none was answered, nor the gate kept waiting, within the
  re-ask window.
- **The event checks.** Each open ``event (<name>)`` gate's check runs through ``event_checks.py`` (its
  host rules and four outcomes), and its outcomes are ``sweep()``'s ``results``.
- **A ``host-log`` gate no host answers** (TD-230; ``unanswered()``): ``sweep()`` gets no outcome for it and
  so says nothing, and it would wait silently. Past the event age, with no item on any board read naming
  it (open, decided or closed — what a host that answered would have left), it gets one ``act`` item on
  this board, ``Context: TD-n event (<name>) unanswered``, filed once ever and closed by the sweep once
  this host answers, another item names the gate, or the gate is on no open entry.
- **A person's Go a design's review record lacks** (TD-344; ``unrecorded_gos()``): a Go pressed in a tool lifts
  the gates and writes nothing to ``docs/reviews/TD-n.md``, whose ``Go by:`` the cadence check's ``reach`` row
  reads. The answered end-of-rounds item on a board read says who gave it and when.
- **A moved repo**, one whose ledger declares ``Ledgerboard: 4`` (TD-396): what needs the person is on its entries and
  its board holds notes, so the sweep reads no other board, files no item, copies no question and closes none. It
  lifts as above, and finds besides:

  - **a gate a session has to see to**: an event whose check is broken, can no longer pass or has not passed in the
    event age (a ``host-log`` one no host answers among them), and a lift that could not be written. Each is one ``Kind:
    build`` entry that names the waiting entry and what was read; none while one filed about that gate is open, or
    while the entry waits on the person;
  - **a note 30 days old** on this repo's board, for its archive;
  - **an entry filed with no number yet** (``docs/ledger/unnumbered/``), to be given one;
  - **a person's Go** the review record lacks, read from the design entry's Log (``logged_gos()``).
- **What it prints.** The plan: each item to file (on which board, its kind, text and ``Context:``), each
  item to close (by board and item id), and each host lift (``until`` reached, an event passed, with its
  evidence), and each Go to record. ``--json``: ``{repo, source, boards: [{board, source}], unread, checks, to_file,
  to_close, lifts, records, records_unread, moved}``, ``moved`` whether the ledger declares ``Ledgerboard: 4``; there
  with ``builds`` (each entry to file: ``id`` the waiting one, ``gate``, ``wrong``, ``evidence``) and ``unnumbered`` (files).
  A board that is there and cannot be read (a git call failed or timed out) is left out and named under
  ``unread``, never read as absent; this repo's own ledger or board unreadable is no plan at all.

**Without --apply it writes nothing.** **With --apply** it makes the writes on this repo's forge (§4.4's host
column), from temporary worktrees at ``origin/<default>`` — the checkout it runs in is never touched:

- **All the lifts are one PR** (TD-384), an ``until``'s and an event's alike, in one commit on
  ``lifts/<YYYY-MM-DDTHHMMZ>``, the pass's UTC time, titled ``ledger: gate sweep <UTC date> — <n> gates lifted``; its
  body has a line for each, ``- lift: TD-n <gate> — <evidence, or date reached>``. A pass with none to write opens none.
  Each is written by ``ledger.py lift`` (the gate removed, the ``gate lifted`` Log line with the host's token,
  ``$CADENCE_HOST`` else the machine's ``host-alias`` else ``gate-sweep``, never the machine's own name, TD-240).
  Merge it by the merge check, which runs each event's check again and asks for no review where its review row
  passes (cadence.md §4.6.4).
- **One bad lift does not hold the others.** After each, ``ledger.py --check --since <the commit the tree was made
  at>`` reads the tree. A lift that the writer refuses, or after which that check gives an error it did not give before
  (a ``cross-repo`` one aside) or cannot run, is taken back out. An ``act`` item (``Context: TD-n <gate> lift``) asks
  about it with the refusal or the error, once: not when an item with that Context is on the board, open or closed, or
  in a sweep PR open or merged since (origin not fetched yet). Every later pass tries the lift again. In a
  moved repo an entry asks instead (below). (ledgerboard's
  Context reader names no ``until`` gate, so its sweep never closes such an item for an ``until``.)
- **A gate that an open PR already lifts is left alone**: a ``lifts/`` one's by the lines of its body, those since taken
  out of its commit among them, another's by its diff. Only this repo's own login's PRs count; where the forge does not
  name that login, a branch of this repo counts and a fork's does not. One whose changed files the forge does not list
  whole may hold any entry's, so its diff is read, and where the forge refuses that too the lift is left undone
  (TD-456). A closed PR holds nothing: the next pass lifts what ``origin/<default>`` still carries. To keep an entry waiting, give it a new gate.
- **Each Go to record is its own PR** (TD-344), on ``record/TD-n/go-<date>``: ``Go by:`` and ``Decided:`` in the
  design's review record, nothing else. Nothing while any open PR changes that record (one whose files are not listed
  whole is read by its diff, as above), or when a PR on that
  branch merged (origin not fetched yet) or was closed unmerged (someone's no: said, never reopened).
- **This repo's own board** gets the items to file and the closes as one sweep PR on ``sweep/<UTC date>``
  (each item due today, under the session ``$SHIFTLEAD_SESSION`` else ``gate-sweep``); while an earlier
  ``sweep/…`` PR is open, nothing more is filed.
- **Another roster repo's board** gets its items and closes as one PR in that repo (TD-229, as ``ledger.py
  set``'s notices do): a temporary worktree of its clone at its ``origin/<default>``, the branch
  ``notices/<this repo>-sweep-<UTC date>``, opened on that repo's forge and left for its review; each item's
  ``Context:`` (and every bare ``TD-n`` in its words) names ``<this repo>#TD-n``. Nothing while an earlier such
  PR from this repo is open there, and nothing on a board more visible than this repo (the items carry this
  repo's entries' words; each repo's visibility is read on its own forge, github.com or GitLab, as the event
  checks read it); each is said. That clone is not fetched either: its PR is built on its ``origin/<default>``
  as last fetched, and a stale one shows as a conflict on that PR.
- **In a moved repo** three more, none of them on another repo's board:

  - **the entries it files**, one PR on ``checks/<YYYY-MM-DDTHHMMZ>``, each id from the counter and each logged on the
    waiting entry (``check filed: …``). A waiting entry that no writer can write, or that has a fault the merge check
    would then fail, is left as it is and the new entry filed alone. What was read is quoted with
    no path of this machine in it. Nothing while an earlier such PR is open;
  - **the old notes**, one PR on ``sweep/<UTC date>``;
  - **the numbers**, one PR on ``cadence/numbers``, the same branch for every giver, ShiftLead's home among them: it is
    the lock that keeps one file to one number. It is pushed only where origin has no such branch, or over the one
    commit read there when that is ten minutes old and has no open PR. A file gone from ``origin/<default>`` by then
    ends the pass, the branch deleted. Nothing while that PR is open.

  The merge check passes the last two with no review (``person-write``); one PR's title names each note or file, so those past its length wait
  for the next pass. The first and the last fetch ``origin/<default>`` themselves.
- The PRs but the lifts', a moved repo's notes and its numbers are reviewed and merged like any (cadence.md §4). Findings reach the person as every board item
  does, through the session-start report. A push is never forced, but for the numbers' branch above: a branch left on origin with no PR is
  named, to delete; a PR the forge would not open has its pushed branch deleted again (the numbers' is left where that PR may have
  opened unheard, and the line says so). **What runs the sweep is the person's choice** (cadence.md §2.14.4): by hand,
  a session, or daily from the timer ``gate_sweep_timer.sh`` writes, which fetches first. The plan reads what is fetched: fetch first.

The re-ask window and the event age
are the consumer's numbers (``--reask-days``, ``--event-age-days``; default 30 each, §3.2). Today is the
UTC date for the ledger and this machine's local date for the boards (§3.1).

Exit 0 when the plan was made (whatever it holds) and every write asked for was made or rightly skipped;
1 when a write was not done (each says why: ``not done — …``); 2 when there is no plan (no ledger, no own
board in a repo that has not moved, a format ``sweep()`` refuses) or ``--apply`` cannot ask the forge. ``--json`` adds ``applied``, the
lines. Stdlib only.
"""

from __future__ import annotations

import argparse
import contextlib
import io as textio
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from collections.abc import Callable, Sequence
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import agent_sessions as A  # sibling SYNC script: whether an answer's day can be to a gate's (TD-338)
import cadence_config as C  # sibling SYNC script: the settings, host-alias among them (TD-240)
import entry_id as I  # sibling SYNC script: the form of an entry's id (TD-358)
import event_checks as E  # sibling SYNC script: the event runner
import forge as F  # sibling SYNC script: the one place a forge's CLI runs
import ledger as L  # sibling SYNC script: the ledger's readers and the roster
import ledger_person as P  # sibling SYNC script: the ids a write takes from the counter
import ledgerboard as LB  # sibling SYNC file: the formats and sweep(), defined once
import nudge_user_attention as N  # sibling SYNC script: the roster and default-branch readers
import review_stats as RS  # sibling SYNC script: the review record's reader
from ledgerboard import board as LBB  # the package's board writer
from ledgerboard import ledger as LBL  # and its ledger writer


class Unreadable(Exception):
    """A tree or file that is there and could not be read (a git call failed or timed out): never read as absent."""


def tree_io(root: Path) -> tuple[tuple[LB.Ls, LB.Read], str]:
    """((ls, read) over ``root``'s ``origin/<default>`` where it exists, else its working tree; its name).
    Unreadable when the ref exists and its tree cannot be listed: never a silent fall back to the work tree."""
    ref = f"origin/{N.default_branch(root)}"
    if L._git(root, "rev-parse", "--verify", "-q", ref) is not None:
        io = L.git_io(root, ref, "docs")
        if io is None:
            raise Unreadable(f"{root.name}: {ref}'s tree could not be listed")
        return io, ref
    fls, fread = L.fs_io()
    return ((lambda p: fls(str(root / p))), (lambda p: fread(str(root / p)))), "working tree"


def read(io: tuple[LB.Ls, LB.Read], path: str, where: str) -> str | None:
    """``path``'s text; None when the tree has no such file; Unreadable when it has and the read failed."""
    text = io[1](path)
    if text is None and Path(path).name in (io[0](str(Path(path).parent)) or []):
        raise Unreadable(f"{where}: {path} is there and could not be read")
    return text


def origin_url(root: Path) -> str:
    return (L._git(root, "remote", "get-url", "origin") or "").strip()


def board_at(io: tuple[LB.Ls, LB.Read], where: str) -> LB.Board | None:
    """The board in the tree ``io`` reads, whole, as ``load_board()`` gives it (v3.0, TD-263): at ``BOARD_DIR`` when
    the tree holds that directory, else at ``BOARD_V2_PATH`` (a v2 board and its archive, or a stub naming the
    directory); None when it has none. Unreadable when a file of it is there and cannot be read."""
    ls = io[0]
    path = LB.BOARD_DIR if ls(LB.BOARD_DIR) is not None else LB.BOARD_V2_PATH
    board = LB.load_board(path, ls, lambda p: read(io, p, where))
    return None if board.form is None else board


def board_of(root: Path) -> tuple[tuple | None, str]:
    """(``(origin_url, basename, Board)`` of the board at ``root``, as ``sweep()`` takes it, or None when it has
    none; where it was read). Unreadable when a file of the board is there and cannot be read."""
    io, source = tree_io(root)
    board = board_at(io, f"{root.name} ({source})")
    if board is None:
        return None, source
    return (origin_url(root), root.name, board), source


def ledger_texts(root: Path, io: tuple[LB.Ls, LB.Read]) -> tuple[str, str | None, str]:
    """(where, the ledger's text or None for no ledger, its archive's) of the repo ``io`` reads. Unreadable when a
    file of either is there and cannot be read: an entry file that failed is never a missing entry. ``ledger.lost_files()``
    walks the same directories for the cadence check, its ledger files alone: a folder added here is added there."""
    rel = L.ledger_at(root, io)
    if rel == L.LEDGER_REL:
        read(io, rel, root.name)
        read(io, L.ARCHIVE_REL, root.name)
        text, arch = L.read_pair(rel, L.ARCHIVE_REL, io)
        return rel, text, arch
    for d in (rel, f"{rel}/{LB.LEDGER_ARCHIVE}", f"{rel}/{LB.UNNUMBERED_DIR}"):
        for name in io[0](d) or []:
            if not name.endswith("/"):   # an ls lists a subdirectory with `/` (v3.0)
                read(io, f"{d}/{name}", root.name)
    text, arch = L.read_pair(rel, None, io)
    return rel, text, arch


def _own_files(top: Path, runner: E.Runner) -> tuple[tuple[LB.Ls, LB.Read], str, str, str, tuple | None]:
    """(the tree this repo is read from, that tree's name, its ledger's text, the ledger's archive, its board or None), with the host-log
    sources given to ``runner``. Raises LB.Refused where there is no plan to make."""
    try:
        io, source = tree_io(top)
        rel, text, arch = ledger_texts(top, io)
        # host-log (TD-230): the repo's sources from the same tree as the ledger, never the checkout's
        runner.log_sources = read(io, E.LOG_SOURCES, top.name) or ""
        own, _ = board_of(top)
    except Unreadable as e:
        raise LB.Refused(str(e)) from None
    if text is None:
        raise LB.Refused(f"no ledger at {rel} ({source})")
    if own is None and not L.is_moved(text):   # a moved repo files nothing on one, and may keep none
        raise LB.Refused(f"no board at {LB.BOARD_DIR}/ or {LB.BOARD_V2_PATH} ({source}): the sweep's event items go "
                         "on this repo's own board")
    return io, source, text, arch, own


def _roster_boards(roster: list[Path], seen: set[str]) -> tuple[list[tuple], list[dict], list[str]]:
    """(each board of the roster, where each was read, the ones that could not be read), one for each origin not in
    ``seen``: this repo's other worktrees, and a second clone of one repo, are read once."""
    boards: list[tuple] = []
    read_from: list[dict] = []
    unread: list[str] = []
    for root in roster:
        key = LB.origin_key(origin_url(root)) or str(root.resolve())
        if key in seen:
            continue
        try:
            b, src = board_of(root)
        except Unreadable as e:
            unread.append(str(e))   # left out, and said: it may hold the item that covers a gate
            continue
        if b is None:
            continue   # no board there: a later clone of the same origin may still have one
        seen.add(key)
        boards.append(b)
        read_from.append({"board": LB.origin_key(b[0]) or b[1], "source": src})
    return boards, read_from, unread


def _add_unanswered(out: dict, board: str, filing: list[dict], closing: list[str]) -> None:
    """Add unanswered()'s items to the plan ``out``, as writes on ``board``."""
    for it in filing:
        out["to_file"].setdefault(board, []).append(it)
    for k in closing:
        if k not in out["to_close"].setdefault(board, []):
            out["to_close"][board].append(k)


def plan(top: Path, roster: list[Path], runner: E.Runner, *, today_utc: date, today_local: date,
         reask_days: int = LB.SWEEP_REASK_DAYS, event_age_days: int = LB.SWEEP_EVENT_AGE_DAYS) -> dict:
    """The sweep's plan for the repo at ``top``: sweep()'s ``{to_file, to_close, lifts}`` (a moved ledger's with its
    ``builds`` and ``unnumbered``), with ``repo``,
    ``source``, ``boards`` (each board read, by its sweep name) and ``checks`` (each event gate's outcome).
    Raises LB.Refused when it cannot be made."""
    url = origin_url(top)
    repo = LB.origin_path(url) or top.name
    io, source, text, arch, own = _own_files(top, runner)
    moved = L.is_moved(text)
    names = I.names(text)
    I.speak(names)   # the boards' words may name an entry by this repo's own prefix: open until main() ends
    # a moved ledger's questions are on its entries: no other board is asked
    boards, read_from, unread = _roster_boards([] if moved else roster, {LB.origin_key(url) or str(top.resolve())})
    if own:
        boards.insert(0, own)
        read_from.insert(0, {"board": LB.origin_key(url) or top.name, "source": source})
    checks = [{**g, **runner.run(g)} for g in E.gates(text)]
    # no outcome (a host-log check this host does not answer): left out. In a moved repo what a check that did not pass
    # said goes on with it, for the entry that asks a session to see to it
    results = {(c["id"], c["name"]): (c["outcome"], c["evidence"] or (c["why"] if moved else None)) for c in checks
               if c["outcome"] is not None}
    # v3.5 (TD-295, ledgerboard TD-150): a decision whose entry names a blocker in flight is deferred, never
    # asked; another repo's id is read through the roster, as ledger.py's pickable() reads it
    out = LB.sweep([text, arch], boards, results, today_utc, today_local, reask_days=reask_days,
                   event_age_days=event_age_days, repo=repo, resolve=L.Roster().resolve)
    records_unread: list[str] = []

    def read_at(path: str) -> str | None:
        return read(io, path, top.name)
    if moved or own is None:   # with no board it is a moved one: refused above
        out["records"] = logged_gos([text, arch], repo, read_at, records_unread, names)
    else:
        _add_unanswered(out, LB._board_name(own), *unanswered(text, checks, boards, repo, today_utc, event_age_days))
        out["records"] = unrecorded_gos([text, arch], boards, repo, read_at, records_unread, names)
    return {"repo": repo, "source": source, "boards": read_from, "unread": unread, "records_unread": records_unread,
            "moved": moved,
            "checks": [{k: c[k] for k in ("id", "name", "outcome", "evidence", "why")} for c in checks], **out}


UNANSWERED = "unanswered"  # the warning item's Context qualifier: TD-n event (<name>) unanswered (TD-230 Fix 4)


def unanswered(text: str, checks: list[dict], boards: list, repo: str, today_utc: date,
               event_age_days: int) -> tuple[list[dict], list[str]]:
    """The host-side warning for a ``host-log`` gate no host has answered (TD-230 Fix 4; ledgerboard's
    ``docs/plans/TD-045-host-log.md``, *The builds*): ``(items to file, ids to close)`` on this repo's own board.

    ``sweep()`` gets no outcome for a gate no host answers, so it neither lifts it nor files anything, and
    such a gate waits silently (a source only an unselected profile declares passes ``validate --ledger``).
    One host cannot hear another, so *no host has ever answered* is read off the boards: a host that answers
    a gate past the event age lifts it (passed) or files an item about it (*Still waiting*, *Event check
    broken*, *can no longer happen*), and those items stay in the board's archive once closed. So a
    ``host-log`` gate this host gives no outcome, older than ``event_age_days`` (``gate_age()``), that no
    item on any board read names — open, decided or closed — gets one ``act`` item, ``Context: TD-n event
    (<name>) unanswered``, filed once: never again while one with that Context is on a board or in its
    archive. ``sweep()`` never closes it (its qualifier is not one sweep() reads); this does, once the gate
    is no longer an open entry's, this host answers it, or another item names it."""
    reads = LB._read_boards(boards, repo)
    texts = LB._entry_texts(text)
    silent: set[tuple[int, str]] = set()
    filing: list[dict] = []
    for c in checks:
        if not c["check"] or c["check"].get("type") != "host-log":
            continue
        tid, gate = c["id"], f"event ({c['name']})"
        num, key = LB._num(tid), LB._gate_key(gate)
        named = [r for r in reads if r["ctx"] is not None and r["ctx"][:2] == (num, key)]
        if c["outcome"] is not None or any(r["ctx"][2] != UNANSWERED for r in named):
            continue   # this host answers it, or some host did: the sweep's own items say the rest
        try:
            age = LB.gate_age(texts.get(tid, ""), gate)
        except LB.Refused:
            age = None
        if age is None or (today_utc - age).days <= event_age_days:
            continue
        if (num, key) in silent or named:   # a gate checked twice warns once; one item, ever (its own closed too)
            silent.add((num, key))
            continue
        silent.add((num, key))
        filing.append({"text": f"No host has answered {gate} on {tid} for more than {event_age_days} days: declare "
                               "its source on a host that sweeps this ledger (that host's host-log.toml), or "
                               "rewrite the gate.",
                       "context": f"{tid} {gate} {UNANSWERED}", "kind": "act", "answers": None, "default": None,
                       "detail": None, "lifts": None})
    closing = [r["item"].id for r in reads
               if r["own"] and r["state"] in ("open", "decided") and r["ctx"] is not None
               and r["ctx"][2] == UNANSWERED and r["ctx"][:2] not in silent
               # a work order (decided, not waiting-only) waits for whoever acts on it, as sweep()'s closes do
               and not (r["item"].decided and not LB.waiting_only(r["item"].decided[0]))]
    return filing, list(dict.fromkeys(closing))


ROUNDS_ANSWER = "one more round"   # the answer only a design's end-of-rounds item offers (cadence.md §4.8.19)


def _round_answers(boards: list, repo: str) -> dict[int, list[dict]]:
    """The answered end-of-rounds items on the boards, by the number of the design each is about."""
    answered: dict[int, list[dict]] = {}
    for r in LB._read_boards(boards, repo):
        it = r["item"]
        if (r["ctx"] is not None and it.kind == "decide" and it.decided and not r["ctx"][2]
                and r["ctx"][1].startswith("decision (")
                and ROUNDS_ANSWER in (a.lower() for a in LB._labels(it.answers or []))):
            answered.setdefault(r["ctx"][0], []).append(r)
    return answered


def _persons_go(reads: list[dict]) -> tuple[dict, str, date] | None:
    """(the item read, the person, its day) where the latest of a design's answered items is *Go*, by the gate's own
    person on that board's ``People:`` and not a delegate's; else None."""
    day = max(r["item"].decided[1] for r in reads)
    # two answers on one day: the Go is read as the later, since the others keep the gate and it is gone (below)
    r = next((r for r in reads if r["item"].decided[1] == day and r["item"].decided[0].strip().lower() == "go"), None)
    if r is None or r["item"].decided_delegate:
        return None
    by = (r["item"].decided_by or "").lower()
    person = next((p for p in r["people"] or [] if p.lower() == by), None)
    if person is None or r["ctx"][1] != LB._gate_key(f"decision ({person})"):
        return None
    return r, person, day


def _go_stands(body: str, person: str, day: date, rec: dict | None) -> bool:
    """Whether ``person``'s Go of ``day`` is what ended the design's wait, by its entry's Log, with no gate added and no
    review run since. Raises LB.Refused or ValueError on a Log or a date that cannot be read."""
    # a `gate lift skipped` line, which decide_lift() writes after the lift, is about a part's gate, not this one
    gates = [ln for ln in LB.log_lines(body) if ln["kind"] != "gate-lift-skipped"
             and LB._gate_key(ln.get("gate") or "").startswith("decision (")]
    last = gates[-1] if gates else {}
    if not (last.get("kind") == "gate-lifted" and LB._gate_key(last["gate"]) == LB._gate_key(f"decision ({person})")
            and not last.get("delegate")
            and (last.get("by") or "").lower() == person.lower() and (last.get("label") or "").strip().lower() == "go"):
        return False   # what ended the wait was not this Go: another answer, an override, a gate put back since
    # an earlier round of the gate ended on the answer's day or later: the answer may be that round's, unless
    # the last lift is the answer's own, on its day (the Log's UTC day may be the next one)
    if (any(ln["kind"] in ("gate-lifted", "gate-reassigned") and ln["date"] >= day.isoformat() for ln in gates[:-1])
            and date.fromisoformat(last["date"]) > day + timedelta(days=1)):
        return False
    since = [*(ln["date"] for ln in gates if ln["kind"] == "gate-added"),
             *(v["date"] for v in (rec["reviews"] if rec else []) if RS.DATE_RE.fullmatch(v["date"]))]
    return all(A._answers_gate_added(day, date.fromisoformat(d), []) for d in since)


def unrecorded_gos(texts: list[str | None], boards: list, repo: str,
                   read_at: Callable[[str], str | None],
                   unread: list[str], names: tuple[str, ...] = (I.TD,)) -> list[dict]:
    """Each design whose person's Go is on a board and not in its review record (TD-344): ``{id, path, person,
    date, item}``. A Go pressed in a tool lifts the gates in a PR that may touch no other file (cadence.md
    §4.6.2, §4.6.3), so the record is left ``pending`` and the ``reach`` row holds every far-reaching build.

    Only an **end-of-rounds item** counts, known by the answer only it offers (*One more round*): a Go that let
    the design start is not its Go. The design's latest answered one must be *Go*, by the gate's own person on
    that board's ``People:`` and never a delegate's; the entry must carry no decision any more (a Go not yet
    lifted, or a design held again, is still open), and the last its Log says of a decision must be that person's
    lift with *Go* (an item can read Go while *Back to Design* lifted the gate); and no gate added and no review
    run may be later than the answer: that is a new question. The record must be ``rounds`` with a line
    still ``pending``; what it already says otherwise is never changed. A record that cannot be read is named in
    ``unread``: one the reader refuses whole (a table's header with no closing pipe, TD-371) only where the Go would
    otherwise be recorded, since its reviews may be later than the Go."""
    bodies = {LB._num(tid): body for t in reversed(texts) if t for tid, body in LB._entry_texts(t).items()}
    out = []
    for num, reads in sorted(_round_answers(boards, repo).items()):
        go, body = _persons_go(reads), bodies.get(num)
        if go is None or body is None:
            continue
        r, person, day = go
        entry = LB.entries(body)[0]
        if re.search(r"\bdecision\s*\(", entry["blocked_raw"] or "", re.I):
            continue
        found = _pending_record(num, person, day, repo, read_at, unread, names)
        if found is None:
            continue
        path, rec, probs = found
        try:
            stands = _go_stands(body, person, day, rec)
        except (LB.Refused, ValueError):
            continue   # a Log or a date that cannot be read: not known to be this Go's
        if stands and _read_whole(rec, probs, unread):
            out.append({"id": entry["id"], "path": path, "person": person, "date": day.isoformat(), "item": r["item"].id})
    return out


def _pending_record(num: int, person: str, day: date, repo: str, read_at: Callable[[str], str | None],
                    unread: list[str], names: Sequence[str]) -> tuple[str, dict | None, list[str]] | None:
    """(its path, the record as ``review_stats`` reads it or None, why not) of entry ``num``'s review record, where
    ``person``'s Go of ``day`` can still be written into it: a ``rounds`` one with a line ``pending``. Else None."""
    try:
        path, text = next(((p, t) for p in (f"{RS.REVIEWS_DIR}/{x}" for x in I.file_names(num, names))
                           if (t := read_at(p)) is not None), (None, None))
    except Unreadable as e:
        unread.append(str(e))   # this record alone is left for the next sweep, and said
        return None
    if path is None or text is None or recorded(text, person, day) is None:
        return None
    rec, probs = RS.parse_record(text, path, repo, num)
    return None if rec is not None and rec["source"] != "rounds" else (path, rec, probs)


def _read_whole(rec: dict | None, probs: list[str], unread: list[str]) -> bool:
    """Whether a review record was read with all its reviews; one that was not is named in ``unread``, since a review
    not read may be later than the Go (TD-349, TD-371)."""
    lost = probs if rec is None else rec["dropped_reviews"]
    if rec is None or lost:
        unread.append("; ".join(lost))
        return False
    return True


def logged_gos(texts: list[str | None], repo: str, read_at: Callable[[str], str | None], unread: list[str],
               names: tuple[str, ...] = (I.TD,)) -> list[dict]:
    """``unrecorded_gos()`` in a moved repo (TD-396), where no board item holds an answer: the Go is the last line the
    entry's Log has about a decision, ``gate lifted: decision (<person>) — by <person>; answer "Go"``, never a
    delegate's, by a name the ledger's ``People:`` lists. The question that ended the rounds is known by the *One more
    round* among its answers, which stay on the entry, so a Go that let the design start is not one. A decision the
    entry still carries, or a review later than the Go, is a new question. ``item`` is None."""
    people = {p.lower(): p for p in LB.ledger_people(texts[0] or "") or []}
    out = []
    for body in {LB._num(tid): body for t in reversed(texts) if t for tid, body in LB._entry_texts(t).items()}.values():
        entry = LB.entries(body)[0]
        try:
            answers = LB._labels((LB.entry_answers(body) or {}).get("answers") or [])
            logged = [ln for ln in LB.log_lines(body, moved=True) if ln["kind"] != "gate-lift-skipped"
                      and LB._gate_key(ln.get("gate") or "").startswith("decision (")]
            last = logged[-1] if logged else {}
            person = people.get((last.get("by") or "").lower())
            if (ROUNDS_ANSWER not in (a.lower() for a in answers) or re.search(r"\bdecision\s*\(", entry["blocked_raw"] or "", re.I)
                    or person is None or last["kind"] != "gate-lifted" or last.get("delegate")
                    or LB._gate_key(last["gate"]) != LB._gate_key(f"decision ({person})")
                    or (last.get("label") or "").strip().lower() != "go"):
                continue
            day = date.fromisoformat(last["date"])
        except (LB.Refused, ValueError):
            continue   # answers, a Log or a date that cannot be read: not known to be this Go's
        found = _pending_record(LB._num(entry["id"]), person, day, repo, read_at, unread, names)
        if found is None:
            continue
        path, rec, probs = found
        # both dates are UTC days, and the lift is the Log's last word on the gate: only a review can be later
        if any(RS.DATE_RE.fullmatch(v["date"]) and v["date"] > last["date"] for v in (rec["reviews"] if rec else [])):
            continue
        if _read_whole(rec, probs, unread):
            out.append({"id": entry["id"], "path": path, "person": person, "date": day.isoformat(), "item": None})
    return sorted(out, key=lambda x: I.number(x["id"]))


def recorded(text: str, person: str, day: date) -> str | None:
    """The review record ``text`` with ``Go by: <person>`` and ``Decided: <day>`` in place of ``pending``; a missing
    ``Go by:`` goes after the header lines it follows in the form (``adr-template.md``). None when there is nothing
    to write, or when what the record says already is another's Go or another day's."""
    shut = RS.comments(text)   # as parse_record() reads them
    head = {m.group(1): m for m in RS.HEADER_RE.finditer(text) if not any(a <= m.start() < b for a, b in shut)}
    decided, go = head.get("Decided"), head.get("Go by")
    if decided is None:
        return None
    d, g = LB.first_word(decided.group(2)), LB.first_word(go.group(2)) if go else ""
    d_open, g_open = d in ("", "pending"), g in ("", "pending", "none")
    if not (d_open or g_open) or not (d_open or d == day.isoformat()) \
            or not (go is None or g_open or go.group(2).lower() == person.lower()):
        return None
    edits = [(decided.start(), decided.end(), f"**Decided:** {day.isoformat()}")] if d_open else []
    if go and g_open:
        edits.append((go.start(), go.end(), f"**Go by:** {person}"))
    elif not go:
        at = max(head[k].end() for k in ("Design", "Class", "Decided", "Source", "Reach", "Verdict") if k in head)
        edits.append((at, at, f"\n**Go by:** {person}"))
    for a, b, new in sorted(edits, reverse=True):
        text = text[:a] + new + text[b:]
    return text


# -- --apply: the writes (TD-219 slice 3; target design §4.4's host column) ------------------------------------

SWEEP_BRANCH = "sweep/"          # the board PR's branch: sweep/<UTC date>
LIFTS_BRANCH = "lifts/"          # a pass's lifts, one PR: lifts/<UTC time, YYYY-MM-DDTHHMMZ> (TD-384)
# a lift in that PR's body, read back so that a later pass leaves the gate alone; ShiftLead's home writes and reads the
# same line (parity-pairs.md)
LIFT_LINE_RE = re.compile(r"^- lift: (?P<id>\S+) (?P<gate>until \d{4}-\d{2}-\d{2}|event \([^()\n]*\)) — ", re.M)
RECORD_BRANCH = "record/"        # a Go's PR: record/TD-n/go-<the answer's date> (TD-344)
GIT_TIMEOUT = 60.0


def host_token() -> str:
    """Who lifts, in the Log: ``$CADENCE_HOST``, else the machine's ``host-alias``, else ``gate-sweep`` — never
    the machine's own name, which a lift publishes on its push (TD-240; cadence_config.host_name())."""
    return C.host_name() or "gate-sweep"


def _git(cwd: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True, timeout=GIT_TIMEOUT,
                          check=False)


class Scratch:
    """A temporary worktree of ``top`` at ``base`` on a new ``branch``, removed on leaving — whatever happened."""

    def __init__(self, top: Path, base: str, branch: str) -> None:
        self.top, self.base, self.branch = top, base, branch
        self.dir = Path(tempfile.mkdtemp(prefix="gate-sweep-"))
        self.made = False

    def __enter__(self) -> Path:
        if _git(self.top, "rev-parse", "--verify", "-q", f"refs/heads/{self.branch}").returncode == 0:
            self.__exit__()
            raise RuntimeError(f"a local branch {self.branch} exists — someone's work: left alone")
        r = _git(self.top, "worktree", "add", "-q", "-b", self.branch, str(self.dir), self.base)
        if r.returncode != 0:
            self.__exit__()
            raise RuntimeError(f"git worktree add {self.branch}: {(r.stderr or r.stdout).strip()}")
        self.made = True
        return self.dir

    def __exit__(self, *_: object) -> None:
        def quiet(*args: str) -> None:   # each step runs whatever the one before it did
            try:
                _git(self.top, *args)
            except (OSError, subprocess.SubprocessError):
                pass
        quiet("worktree", "remove", "--force", str(self.dir))
        shutil.rmtree(self.dir, ignore_errors=True)
        quiet("worktree", "prune")
        if self.made:   # pushed or not, the branch this made is the PR's, never a save-point
            quiet("branch", "-D", self.branch)


def _commit(wt: Path, subject: str) -> None:
    for args in (("add", "-A"), ("commit", "-q", "-m", subject)):
        r = _git(wt, *args)
        if r.returncode != 0:
            raise RuntimeError(f"git {args[0]}: {(r.stderr or r.stdout).strip()}")


def _ship(top: Path, wt: Path, be: F.GitHub | F.GitLab, branch: str, base: str, subject: str, body: str) -> str:
    """Commit everything in ``wt``, push ``branch``, open its PR; the PR's URL."""
    _commit(wt, subject)
    r = _git(wt, "push", "-q", "origin", f"HEAD:refs/heads/{branch}")
    if r.returncode != 0:   # most often a branch left on origin with no PR: this never forces over it
        raise RuntimeError(f"git push {branch}: {(r.stderr or r.stdout).strip()} — if origin holds {branch} with no "
                           f"PR on it, delete it there (git push origin --delete {branch}) and sweep again")
    try:
        return be.create_pr(branch, base, subject, body)
    except (F.ForgeUnreadable, RuntimeError, OSError, subprocess.SubprocessError) as e:   # no PR: take the pushed branch back, or the next sweep's push is refused
        gone = _git(wt, "push", "-q", "origin", "--delete", branch).returncode == 0
        raise F.ForgeUnreadable(f"{e} — the PR was not opened; {branch} "
                                + ("was deleted from origin again" if gone else
                                   f"is left on origin: delete it (git push origin --delete {branch})")) from None


def _closes(board: str, ids: list[str]) -> list[str]:
    """The ids among ``ids`` of an open item on the v3 board at ``board`` (a path), in ``ids``' order (v3.0:
    an item is named by its id, which no other close moves). LB.Refused when ``board`` is no v3 board: a v2
    one says to split it first (``board.py split``)."""
    open_ = {it.id for it in LBB.load_v3(board).items}
    return [i for i in ids if i in open_]


def _writable(path: str, name: str) -> None:
    """RuntimeError naming ``name``'s split when the board at ``path`` cannot take a v3.0 write (a v2 board: the
    writers refuse it, D12), else nothing: what a sweep skips is said, never a silent no-op."""
    why = LBB.v3_problem(LBB._load(path))
    if why:
        raise RuntimeError(f"{name}'s board cannot be written: {why}"
                           + (f" — {name} splits its board first, in its own v3.0 bump" if "v2" in why else ""))


OTHER_BRANCH = "notices/"        # a PR on another repo's board: notices/<this repo>-sweep-<UTC date> (TD-229)


def _other_board(top: Path, repo: str, board: str, root: str | None, items: list[dict], keys: list[str], *,
                 today_local: date, today_utc: date, by: str) -> str:
    """File ``items`` on, and close ``keys`` on, another roster repo's ``board`` by a PR in that repo (TD-229, as
    ``ledger.py set``'s notices do since TD-226): a temporary worktree of its clone at ``root``, at its
    ``origin/<default>``, pushed on ``notices/<this repo>-sweep-<UTC date>`` and opened on that repo's forge, left
    open for its review. Nothing while an earlier such PR from this repo is open there, and nothing written to a
    board more visible than this repo (an item carries this repo's entry's words). One line: what was done."""
    n = f"{len(items)} to file, {len(keys)} to close"
    if not root:
        return f"board {board}: not done — no clone of it on this machine's roster ({n})"
    root_p = Path(root)
    slug = re.sub(r"[^A-Za-z0-9._-]+", "-", repo).strip("-")
    prefix = f"{OTHER_BRANCH}{slug}-sweep-"
    try:
        # each repo asked on its own forge, by the slug that forge reads (event_checks.py's rule: github.com or GitLab)
        runner = E.Runner(top)
        vis = {}
        for who, at in (("mine", top), ("theirs", root_p)):
            be_x, s = runner._backend(at)
            vis[who] = (s, be_x.repo_info(s)["visibility"])
        (_, vm), (theirs, vt) = vis["mine"], vis["theirs"]
        if E.VISIBILITY[vt] > E.VISIBILITY[vm]:
            return (f"board {board}: not written — {theirs} is {vt}, more visible than this repo "
                    f"({vm}), and its items carry this repo's entries' words ({n})")
        be2 = F.backend(root_p, cwd=root_p)   # gh infers the repo from its directory: that repo's
        mark = re.compile(rf"{re.escape(prefix)}\d{{4}}-\d\d-\d\d$")   # never a set notices branch of a repo named <x>-sweep
        earlier = [q for q in be2.open_prs_files() if mark.match(str(q["head"] or ""))]
        if earlier:
            return (f"board {board}: an earlier sweep PR #{earlier[0]['number']} from this repo is open there — "
                    f"merge or close it, then sweep ({n} wait)")
        default = N.default_branch(root_p)
        branch = f"{prefix}{today_utc.isoformat()}"
        session = os.environ.get("SHIFTLEAD_SESSION", "").strip() or "gate-sweep"
        with Scratch(root_p, f"origin/{default}", branch) as wt:
            path = str(wt / LB.BOARD_V2_PATH)   # the stub names the directory; a v2 board is refused (split first)
            _writable(path, board)
            filed: list[str] = []   # the PR body's lines, in the words the board got
            names = I.here()   # this ledger's prefixes, as plan() spoke them
            for it in items:
                # sweep() writes the Context as <repo>#TD-n; a bare TD-n in the words would read as that repo's own
                it = L.qualify_item(it, repo.lower(), names)
                filed.append(f"- file: [{it['kind']}] {it['text']} — Context: {it['context']}")
                LBB.apply(LBB.plan_add(path, it["text"], due=today_local.isoformat(), context=it["context"],
                                       kind=it["kind"], answers=it["answers"], default=it["default"],
                                       detail=it["detail"], lifts=it["lifts"], session=session, host=by,
                                       today=today_local, tool="gate-sweep"))
            closed = 0
            for key in _closes(path, keys):
                LBB.apply(LBB.plan_edit(path, "done", key, today=today_local, tool="gate-sweep",
                                        why=f"the gate sweep of {repo}: its condition no longer holds"))
                closed += 1
            subject = f"board: {repo}'s gate sweep {today_utc.isoformat()} — {len(items)} filed, {closed} closed"
            body = "\n".join([f"The gate sweep of {repo} (agent-cadence#TD-219; ledgerboard's target design §3.2) found items "
                              "that belong on this repo's board, whose `People:` names the person (agent-cadence#TD-229).", ""]
                             + filed + [f"- close: {k}" for k in keys]
                             + ["", "Review it like any PR (cadence.md §4)."])
            url = _ship(root_p, wt, be2, branch, default, subject, body)
        return f"board {board}: opened {url}"
    except (RuntimeError, LB.Refused, F.ForgeUnreadable, KeyError, OSError, subprocess.SubprocessError) as e:
        return f"board {board}: not done — {e}"


def _diff(be: F.GitHub | F.GitLab, q: dict) -> str:
    """The diff of ``q``, one of open_prs_files(). ForgeUnreadable when it cannot be read, saying so too of a file list
    that was cut."""
    try:
        return be.pr_diff(q["number"])
    except F.ForgeUnreadable as e:
        if q["files_cut"]:
            raise F.ForgeUnreadable(f"{q['files_cut']}; nor could its diff: {e}") from e
        raise


def _changes(be: F.GitHub | F.GitLab, q: dict, path: str) -> bool:
    """Whether ``q``, one of open_prs_files(), changes ``path``: by its files, or by its diff where they were cut."""
    if path in q["files"] or not q["files_cut"]:
        return path in q["files"]
    return bool({f"--- a/{path}", f"+++ b/{path}", f"rename from {path}", f"rename to {path}"} & {ln.rstrip() for ln in _diff(be, q).splitlines()})


def _record_go(top: Path, x: dict, opened: list[dict], be: F.GitHub | F.GitLab, default: str) -> str:
    """Write one of ``unrecorded_gos()`` into its review record by a PR of its own. One line: what was done."""
    who = f"record {x['id']} Go by {x['person']}"
    branch = f"{RECORD_BRANCH}{x['id']}/go-{x['date']}"
    try:
        busy = (next((q for q in opened if q["head"] == branch), None)
                or next((q for q in opened if _changes(be, q, x["path"])), None))
        if busy:
            return f"{who}: PR #{busy['number']} is open and changes {x['path']} — nothing to do"
        past = be.prs_for_branch(branch, limit=5)
        for state, why in (("merged", f"merged and origin/{default} still lacks it — fetch, then sweep"),
                           ("closed", "was closed unmerged — not reopened")):
            if q := next((q for q in past if q["state"] == state), None):
                return f"{who}: its PR #{q['number']} {why}"
        with Scratch(top, f"origin/{default}", branch) as wt:
            f = wt / x["path"]
            new = recorded(f.read_text(encoding="utf-8"), x["person"], date.fromisoformat(x["date"]))
            if new is None:
                raise RuntimeError(f"{x['path']} has no pending line to write")
            f.write_text(new, encoding="utf-8")
            held, on = ("the board holds", f"board item {x['item']}") if x["item"] else ("its entry's Log holds", "its entry's Log")
            # no TD-n in the subject, as the sweep PR's (TD-276): this PR touches no ledger file
            url = _ship(top, wt, be, branch, default,
                        f"review record: {x['person']}'s Go of {x['date']}, as {held} it (gate sweep)",
                        f"{x['person']} answered Go on {x['id']}'s design on {x['date']} ({on}), and "
                        f"`{x['path']}` still said `pending`. This writes `Go by:` and `Decided:` there and nothing "
                        "else (agent-cadence#TD-344), so the `reach` row of the cadence check reads the Go; a build's open PR "
                        "needs a rebase onto it.\n\nA reviewer checks both lines against "
                        f"{'the board item' if x['item'] else on}.")
        return f"{who}: opened {url}"
    except (RuntimeError, F.ForgeUnreadable, OSError, ValueError, subprocess.SubprocessError) as e:
        return f"{who}: not done — {e}"


def lift_line(x: dict) -> str:
    """One of ``sweep()``'s lifts as a line of the lifts PR's body (LIFT_LINE_RE reads it): what lifted it is its
    evidence, or *date reached*."""
    return f"- lift: {x['id']} {x['gate']} — {x['evidence']}"


def _logged(diff: str, path: str, gate: str) -> bool:
    """Whether a unified ``diff`` adds, in the file ``path``, the Log line that lifts ``gate``."""
    at = None
    for line in diff.splitlines():
        if line.startswith("+++ "):
            at = line[4:].strip().removeprefix("b/")
        elif at == path and line.startswith("+") and f"gate lifted: {gate} " in line:
            return True
    return False


class Held:
    """Which open PR already lifts a gate, so that this pass leaves the gate alone: a ``lifts/`` one by the lines of
    its body, those a session has since taken out of its commit among them, and any other by its diff. Only this
    repo's own login's count, or anyone who can open a PR could keep an entry waiting; where that login cannot be
    read, a branch of this repo counts and a fork's does not."""

    def __init__(self, be: F.GitHub | F.GitLab, opened: list[dict]) -> None:
        rc, login, _ = be.whoami() if opened else (1, "", "")
        self.be, self.login = be, (login or "").strip().lower() if rc == 0 else ""
        self.prs = [q for q in opened if not q["cross_repo"]
                    and (not self.login or str(q["author"] or "").lower() == self.login)]
        self.diffs: dict[int, str] = {}

    def by(self, path: str, tid: str, gate: str) -> int | None:
        """The number of the PR that lifts ``gate`` of ``tid``, whose file is ``path``, or None. ForgeUnreadable when
        a PR that changes the file, or may since its files were cut (TD-456), cannot be read."""
        for q in self.prs:
            n = q["number"]
            if str(q["head"] or "").startswith(LIFTS_BRANCH):
                if any((m["id"], m["gate"]) == (tid, gate) for m in LIFT_LINE_RE.finditer(q["body"] or "")):
                    return n
            elif path in q["files"] or q["files_cut"]:
                if n not in self.diffs:
                    self.diffs[n] = _diff(self.be, q)
                if _logged(self.diffs[n], path, gate):
                    return n
        return None


def _ledger_py(wt: Path, *args: str) -> subprocess.CompletedProcess:
    """This script's sibling ``ledger.py`` over the ledger in the worktree ``wt``."""
    return subprocess.run([sys.executable, str(Path(__file__).with_name("ledger.py")), *args,
                           "--ledger", str(wt / L.LEDGER_DIR_REL)], cwd=wt, capture_output=True, text=True,
                          timeout=GIT_TIMEOUT, check=False)


def _said(r: subprocess.CompletedProcess) -> str:
    return " ".join((r.stderr or r.stdout).split()) or f"exit {r.returncode}"


def _check_errors(wt: Path, sha: str) -> dict[tuple, str]:
    """The errors of ``ledger.py --check --since sha`` on ``wt``, each by what it is about, to its words: the form whose errors the
    merge check's ledger row fails on, an old fault on an entry changed since ``sha`` among them. A ``cross-repo`` one
    is left out, as that row only notes it. RuntimeError when the check cannot run."""
    r = _ledger_py(wt, "--check", "--since", sha, "--json")
    try:
        flags = json.loads(r.stdout)["flags"] if r.returncode in (0, 1) else None
    except (ValueError, KeyError, TypeError):
        flags = None
    if flags is None:
        raise RuntimeError(f"ledger.py --check --since could not run: {_said(r)}")
    return {(f["id"], f["kind"], f["text"]): f["text"] for f in flags if f["level"] == "error" and f["kind"] != "cross-repo"}


def _write_lifts(wt: Path, lifts: list[dict], by: str) -> tuple[list[dict], list[tuple[dict, str]]]:
    """Write each of ``lifts`` into the ledger of the worktree ``wt``, in turn: ``(written, [(not written, why)])``.
    One that ``ledger.py lift`` refuses, or after which the check gives an error it did not give before or cannot run,
    is taken back out, and the rest go on. The good ones are left staged. RuntimeError when the check cannot run on the tree as it was made."""
    sha = _git(wt, "rev-parse", "HEAD").stdout.strip()
    errors = _check_errors(wt, sha)
    written: list[dict] = []
    refused: list[tuple[dict, str]] = []
    for x in lifts:
        try:
            r = _ledger_py(wt, "lift", x["id"], "--gate", x["gate"], "--by", by,
                           *(["--evidence", x["evidence"]] if x["kind"] == "event" else []))
            if r.returncode != 0:
                raise RuntimeError(f"ledger.py lift: {_said(r)}")
            now = _check_errors(wt, sha)
            new = [text for k, text in now.items() if k not in errors]
            if new:
                raise RuntimeError(f"ledger.py --check: {'; '.join(new)}")
        except (RuntimeError, OSError, subprocess.SubprocessError) as e:
            refused.append((x, str(e)))
            undo = (("checkout", "-q", "--", "."), ("clean", "-fdq"))   # back to the lifts staged so far
        else:
            errors = now
            written.append(x)
            undo = (("add", "-A"),)
        for args in undo:
            r = _git(wt, *args)
            if r.returncode != 0:
                raise RuntimeError(f"git {args[0]}: {_said(r)}")
    return written, refused


def _lift_item(x: dict, why: str) -> dict:
    """The ``act`` item that asks about a lift that could not be written, its words the refusal or the error where an
    item can carry them."""
    head = f"Lift of {x['gate']} on {x['id']} could not be written"
    it = {"text": f"{head}: {' '.join(why.split())[:400].rstrip(' .')}", "context": f"{x['id']} {x['gate']} lift",
          "kind": "act", "answers": None, "default": None, "detail": None, "lifts": None}
    day = date.today().isoformat()  # noqa: DTZ011 — any day: the item is composed only to see whether it can be
    try:
        LB.item_file(it["text"], day, day, None, None, it["context"], kind="act")
    except LB.Refused:   # words that read as a field of the item: one such would hold back every other item
        it["text"] = f"{head}: `gate_sweep.py --apply` says why"
    return it


def _apply_lifts(top: Path, lifts: list[dict], held: Held, *, rel: str, default: str, by: str,
                 now: datetime) -> tuple[list[str], list[tuple[dict, str]]]:
    """Write the plan's lifts as one PR, in one worktree and one commit on ``lifts/<the pass's time>``, but those an
    open PR already makes: (what was done, a line each; the lifts that could not be written, each with why)."""
    said: list[str] = []
    todo: list[dict] = []
    for x in lifts:
        tid, gate = x["id"], x["gate"]
        try:
            n = held.by(f"{rel}/{tid}.md" if rel == L.LEDGER_DIR_REL else rel, tid, gate)
        except (F.ForgeUnreadable, OSError, subprocess.SubprocessError) as e:
            said.append(f"lift {tid} {gate}: not done — {e}")
            continue
        if n is None:
            todo.append(x)
        else:
            said.append(f"lift {tid} {gate}: PR #{n} already lifts it — nothing to do")
    if not todo:
        return said, []
    refused: list[tuple[dict, str]] = []
    try:
        branch = LIFTS_BRANCH + now.strftime("%Y-%m-%dT%H%MZ")
        with Scratch(top, f"origin/{default}", branch) as wt:
            written, refused = _write_lifts(wt, todo, by)
            said += [f"lift {x['id']} {x['gate']}: not done — {why}" for x, why in refused]
            if written:
                url = _ship(top, wt, held.be, branch, default, LB.sweep_subject(now.date(), len(written)),
                            "\n".join(lift_line(x) for x in written))
                said += [f"lift {x['id']} {x['gate']}: in {url}" for x in written]
                said.append(f"lifts: opened {url} — merge it by the merge check (the cadence procedure's step 5, once its "
                            "precheck is green): it needs no review where its review row passes")
    except (RuntimeError, LB.Refused, F.ForgeUnreadable, OSError, subprocess.SubprocessError) as e:
        said.append(f"lifts: not done — {e}")
    return said, refused


def _ask_about(refused: list[tuple[dict, str]], io: tuple[LB.Ls, LB.Read], name: str, be: F.GitHub | F.GitLab, *,
               said: list[str]) -> list[dict]:
    """The items to file about the lifts that could not be written, one each and once: none while an item with that
    Context is on this repo's board, open or closed, or in a sweep PR open or merged since (origin not fetched yet).
    ``sweep()`` does not know of a refusal, so it cannot do this. A moved repo's are entries (``_file_checks()``)."""
    if not refused:
        return []
    board = board_at(io, name)
    asked = {" ".join(it.context.split()).rstrip(".").lower()
             for it in ([*board.items, *board.closed] if board else []) if it.context}
    out = []
    for x, why in refused:
        ctx = f"{x['id']} {x['gate']} lift"
        try:
            again = ctx.lower() in asked or any(
                str(q.get("head") or "").startswith(SWEEP_BRANCH) and q["state"] in ("open", "merged")
                and f"Context: {ctx}" in str(q.get("body") or "") for q in be.prs_naming(f"Context: {ctx}"))
        except (F.ForgeUnreadable, RuntimeError, OSError, subprocess.SubprocessError) as e:
            # the lifts PR may be open by now, and other writes wait: this item alone is left for the next pass
            said.append(f"lift {x['id']} {x['gate']}: not asked about, left for the next sweep — {e}")
            continue
        if again:
            said.append(f"lift {x['id']} {x['gate']}: asked about already")
        else:
            out.append(_lift_item(x, why))
    return out


# -- a moved repo's writes (TD-396; ledgerboard's SPEC *A moved ledger's sweep*) -------------------------------------

TOOL = "gate-sweep"
CHECKS_BRANCH = "checks/"        # the PR of the entries about checks a session has to see to: checks/<UTC time>
NUMBERS_BRANCH = "cadence/numbers"   # the lock and the PR of numbers given: one name in every repo, ShiftLead's home's too
NUMBERS_HELD = 600               # seconds a branch with no open PR holds the lock, from its commit
TITLE_MAX = 240                  # a forge refuses a longer PR title (GitHub 256, GitLab 255): the rest wait for the next pass
_SCRATCH_PATH_RE = re.compile(r"\S*/gate-sweep-[^/\s]+/")   # the temporary worktree's own path, in a refusal's words
# any path of this machine: absolute, under a ~, or in a file:// address. One with a space in a folder's name is taken to
# its last slash, and so are words between a path and a later slash: a lost word costs less than a path on origin
_MACHINE_PATH_RE = re.compile(r"""file://[^\s;,"'`()]*|(?<![\w/.~])(?:~[\w.-]*)?/(?=[^\s/])(?:[^\n:;,"'`()]*/)?[^\s:;,"'`()]*""")
EVIDENCE_MAX = 600   # characters of what was read that an entry quotes


def _fetch(top: Path, default: str) -> None:
    r = _git(top, "fetch", "-q", "--no-tags", "origin", f"+refs/heads/{default}:refs/remotes/origin/{default}")
    if r.returncode != 0:
        raise RuntimeError(f"could not fetch origin/{default}: {_said(r)}")


def _fit(action: str, args: Sequence[str]) -> list[str]:
    """As many of ``args``, from the first, as one PR title holds; one at the least."""
    n = len(args)
    while n > 1 and len(LB.person_subject(TOOL, action, args[:n])) > TITLE_MAX:
        n -= 1
    return list(args[:n])


def _open_ledger(wt: Path) -> L._Writer:
    """The moved ledger of the worktree ``wt``, to write; RuntimeError with what its reader said."""
    err = textio.StringIO()
    with contextlib.redirect_stderr(err):
        w = L._Writer.open("gate sweep", str(wt / L.LEDGER_DIR_REL))
    if isinstance(w, int):
        raise RuntimeError(" ".join(err.getvalue().split()))
    return w


def _ids(w: L._Writer, n: int) -> P.Takes:
    """``n`` ids taken from the counter, each with its take's nonce; RuntimeError where they were not."""
    err = textio.StringIO()
    with contextlib.redirect_stderr(err):
        got = P.real_ids(w, [], n)
    if isinstance(got, int):
        raise RuntimeError(" ".join(err.getvalue().split()))
    return got


def _close_notes(top: Path, p: dict, be: F.GitHub | F.GitLab, opened: list[dict], default: str, *, today_local: date,
                 now: datetime) -> list[str]:
    """Move the notes ``sweep()`` lists, 30 days old, to the board's archive, in one PR the merge check passes as the
    writer's own (``person_subject()``'s ``notes``)."""
    ids = [i for ks in p["to_close"].values() for i in ks]
    if not ids:
        return []
    earlier = next((q for q in opened if str(q["head"] or "").startswith(SWEEP_BRANCH) and not q["cross_repo"]), None)
    if earlier:
        return [f"board: an earlier sweep PR #{earlier['number']} is open — merge or close it, then sweep ({len(ids)} old note(s) wait)"]
    branch = f"{SWEEP_BRANCH}{now.date().isoformat()}"
    try:
        with Scratch(top, f"origin/{default}", branch) as wt:
            board = str(wt / LB.BOARD_V2_PATH)
            _writable(board, top.name)
            some = _fit("notes", _closes(board, ids))
            for i in some:
                LBB.apply(LBB.plan_edit(board, "done", i, why=f"the gate sweep: a note is archived after {LB.NOTE_DAYS} days",
                                        today=today_local, tool=TOOL))
            url = _ship(top, wt, be, branch, default, LB.person_subject(TOOL, "notes", some),
                        "\n".join([f"The gate sweep (agent-cadence#TD-396) moves each note added {LB.NOTE_DAYS} days ago or more to the "
                                   "board's archive.", "", *(f"- close: {i}" for i in some)]))
        rest = f"; {len(ids) - len(some)} more at the next sweep" if len(some) < len(ids) else ""
        return [f"board: opened {url} — {len(some)} old note(s) archived{rest}"]
    except (RuntimeError, LB.Refused, F.ForgeUnreadable, OSError, subprocess.SubprocessError) as e:
        return [f"board: not done — {e}"]


def _seen_to(led: LBL.Ledger, x: dict) -> str | None:
    """Why nothing is filed about the gate of ``x`` ({id, gate, wrong, evidence}) in ``led``, or None: the entry waits on
    it no more, or on the person, or an entry filed about it is open."""
    text, arch = led.texts()
    entry = LB._entry_texts(text).get(x["id"])
    if entry is None:
        return "it is open no longer"
    g = LB.parse_gates(LB.entries(entry)[0]["blocked_raw"], moved=True)
    if LB._gate_key(x["gate"]) not in map(LB._gate_key, LB.gate_items(g)):
        return "it no longer waits on it"
    if g["decisions"] or g["steps"]:
        return "it waits on the person"
    if standing := LB.open_check_entry((text, arch), entry, x["gate"]):
        return f"{standing} was filed about it and is open"
    # one filed alone, with no line on the waiting entry that names it (_check_entry()), whatever was wrong then
    titles = {w[0] for w in LB.CHECK_WRONG.values()}
    why = re.compile(rf"\*\*Why:\*\* {re.escape(x['id'])}\b.* waits on `{re.escape(x['gate'])}`, and ")
    alone = next((e["id"] for body in LB._entry_texts(text).values() for e in LB.entries(body)
                  if e["title"] in titles and why.search(body)), None)
    return f"{alone} was filed about it and is open" if alone else None


def _check_entry(led: LBL.Ledger, x: dict, tid: str, take: str | None, by: str, w: L._Writer) -> dict[str, str | None]:
    """The files that file entry ``tid`` about the gate of ``x`` and log it on the waiting entry. Where that line cannot
    be written (two Logs, say, which is why the lift was refused), or the merge check would then fail the waiting entry
    for a fault it has already (a check line that reads as none is one), the new entry is written alone."""
    kw = {"take": take, "resolve": w.roster.resolver, "today": w.today}
    entry = LBL._open_entry(led, x["id"])[1]
    try:
        LB.log_check_filed(entry, x["gate"], tid, by, w.today)
    except LB.Refused:
        pass
    else:
        changes = LBL.plan_check_build(led, x["id"], x["gate"], x["wrong"], by, tid, evidence=x["evidence"], **kw).changes
        flags = L._gate_flags(w.ledger, L._overlay(w.io, {Path(p): t for p, t in changes.items()}), w.ref, w.then, w.roster, False, w.today)
        if not any(f["id"] == x["id"] and f["level"] == "error" and f["kind"] != "cross-repo" for f in flags):
            return changes
    spec = LB.check_build(entry, x["gate"], x["wrong"], evidence=x["evidence"])
    owner = LBL._build_owner(led)
    return LBL.plan_new(led, tid, spec["title"], [("Priority", "Medium"), ("Type", "debt"), ("Kind", "build"),
                                                  *([("Owner", owner)] if owner else [])],
                        [("Why", spec["why"]), ("Fix", spec["fix"]), ("Done when", spec["done_when"])], **kw).changes


def _check_entries(w: L._Writer, todo: list[dict], ids: P.Takes, by: str) -> tuple[dict, list[tuple[str, dict]], list[tuple[dict, str]]]:
    """(the files that file an entry about each of ``todo`` under ``ids``, one after another; the ids used, each with
    its record; the records that could not be written, each with why)."""
    led = LBL.Ledger.open(str(w.ledger))
    changes: dict[str, str | None] = {}
    filed: list[tuple[str, dict]] = []
    refused: list[tuple[dict, str]] = []
    left = iter(ids)
    for x in todo:
        tid, take = next(left)
        try:
            got = _check_entry(led, x, tid, take, by, w)
        except (LB.Refused, LBL.Unusable) as e:
            refused.append((x, str(e)))
            continue
        led = led.overlay(got)
        changes.update(got)
        filed.append((tid, x))
    return changes, filed, refused


def _file_checks(top: Path, todo: list[dict], be: F.GitHub | F.GitLab, opened: list[dict], default: str, *, now: datetime,
                 by: str) -> list[str]:
    """File one ``Kind: build`` entry about each gate of ``todo`` ({id, gate, wrong, evidence}) that a session has to see
    to, in one PR that takes review like any. Nothing while an earlier such PR of this repo is open."""
    if not todo:
        return []
    earlier = next((q for q in opened if str(q["head"] or "").startswith(CHECKS_BRANCH) and not q["cross_repo"]), None)
    if earlier:
        return [f"checks: PR #{earlier['number']}, which files entries about them, is open — merge or close it, then sweep "
                f"({len(todo)} to file wait)"]
    said: list[str] = []
    branch = CHECKS_BRANCH + now.strftime("%Y-%m-%dT%H%MZ")
    try:
        _fetch(top, default)   # one filed and merged since would be filed again
        with Scratch(top, f"origin/{default}", branch) as wt:
            w = _open_ledger(wt)
            led, want = LBL.Ledger.open(str(w.ledger)), []
            for x in todo:
                why = _seen_to(led, x)
                if why is None:
                    want.append(x)
                else:
                    said.append(f"check {x['id']} {x['gate']}: no entry filed — {why}")
            # judged first under ids nobody has taken, so that one that cannot be written spends none
            _, filed, refused = _check_entries(w, want, P.provisional(w, len(want)), by)
            said += [f"check {x['id']} {x['gate']}: not done — {why}" for x, why in refused]
            if not filed:
                return said
            changes, filed, refused = _check_entries(w, [x for _, x in filed], _ids(w, len(filed)), by)
            said += [f"check {x['id']} {x['gate']}: not done — {why}" for x, why in refused]
            if not filed:
                return said
            LBL.write(changes)
            url = _ship(top, wt, be, branch, default,
                        f"ledger: {len(filed)} {'entry' if len(filed) == 1 else 'entries'} filed by the gate sweep of {now.date().isoformat()}",
                        "\n".join(["The gate sweep (agent-cadence#TD-396; ledgerboard's SPEC *A moved ledger's sweep*) found gates that a "
                                   "session has to see to, and files an entry about each.", "",
                                   *(f"- file: {tid} about {x['id']} {x['gate']} — {x['wrong']}" for tid, x in filed),
                                   "", "Review it like any PR (cadence.md §4)."]))
        said.append(f"checks: opened {url} — {len(filed)} filed")
    except (RuntimeError, LB.Refused, LBL.Unusable, F.ForgeUnreadable, OSError, subprocess.SubprocessError) as e:
        said.append(f"checks: not done — {e}")
    return said


def _numbers_tip(top: Path) -> str | None:
    """The commit origin's NUMBERS_BRANCH is at now, or None where there is no such branch."""
    r = _git(top, "ls-remote", "origin", f"refs/heads/{NUMBERS_BRANCH}")
    if r.returncode != 0:
        raise RuntimeError(f"origin could not be asked about {NUMBERS_BRANCH}: {_said(r)}")
    return r.stdout.split()[0] if r.stdout.strip() else None


def _unnumbered_at(top: Path, ref: str) -> list[str]:
    """The names of the files at ``ref`` that wait for a number, in name order; RuntimeError when it cannot be listed."""
    r = _git(top, "ls-tree", "--name-only", ref, f"{L.LEDGER_DIR_REL}/{LB.UNNUMBERED_DIR}/")
    if r.returncode != 0:
        raise RuntimeError(f"{ref} could not be listed: {_said(r)}")
    return sorted(n for x in r.stdout.splitlines() if LB.UNNUMBERED_FILE_RE.fullmatch(n := Path(x).name))


def _numbers_pr(be: F.GitHub | F.GitLab) -> dict | None:
    """The open PR from this repo's own NUMBERS_BRANCH, or None; asked by the branch, so no other PRs crowd it out."""
    return next((q for q in be.prs_for_branch(NUMBERS_BRANCH, limit=50) if q["state"] == "open" and not q["cross_repo"]), None)


def _opened_unheard(be: F.GitHub | F.GitLab) -> bool:
    """Whether the PR may have been opened although its answer was lost: its branch is then left, to be the PR's, or to
    be taken over once it is NUMBERS_HELD old."""
    try:
        return _numbers_pr(be) is not None
    except (F.ForgeUnreadable, OSError, subprocess.SubprocessError):
        return True


def _give_numbers(top: Path, be: F.GitHub | F.GitLab, default: str) -> list[str]:
    """Give each file of ``unnumbered/`` its number, all in one PR (ShiftLead's design 4.4b, *Giving the number*). Every
    giver, ShiftLead's home among them, takes one lock on origin, the PR's own branch: pushed only where it is not
    there, or in place of the one commit read there when that is NUMBERS_HELD old and has no open PR. So a file gets one
    number, whoever else reads the repo."""
    try:
        _fetch(top, default)
        files = _unnumbered_at(top, f"origin/{default}")
        if not files:
            return []
        held = _numbers_pr(be)
        if held:
            return [f"numbers: PR #{held['number']} gives numbers already — merge or close it, then sweep ({len(files)} file(s) wait)"]
        tip = _numbers_tip(top)
        if tip:
            r = _git(top, "fetch", "-q", "--no-tags", "--refmap=", "origin", f"refs/heads/{NUMBERS_BRANCH}")
            made = _git(top, "show", "-s", "--format=%ct", tip) if r.returncode == 0 else r
            if made.returncode != 0:
                raise RuntimeError(f"{NUMBERS_BRANCH} is on origin and could not be read: {_said(made)}")
            if time.time() - int(made.stdout) < NUMBERS_HELD:
                return [f"numbers: another giver holds {NUMBERS_BRANCH} — nothing to do"]
        return [_number_all(top, be, default, files, tip or "")]
    except (RuntimeError, ValueError, LB.Refused, LBL.Unusable, F.ForgeUnreadable, OSError, subprocess.SubprocessError) as e:
        return [f"numbers: not done — {e}"]


def _number_all(top: Path, be: F.GitHub | F.GitLab, default: str, files: list[str], lease: str) -> str:
    """Take the ids, write the numbers on ``origin/<default>`` as fetched, push them over ``lease`` ("": no branch) and
    open their PR. One line: what was done."""
    ref = f"refs/heads/{NUMBERS_BRANCH}"
    with Scratch(top, f"origin/{default}", f"gate-sweep-numbers-{os.getpid()}") as wt:   # its own name: the lock is origin's
        w = _open_ledger(wt)
        led = LBL.Ledger.open(str(w.ledger))
        stems = [n.removesuffix(".md") for n in files]
        some = _fit("number", [f"{t}={s}" for (t, _), s in zip(P.provisional(w, len(stems)), stems, strict=True)])
        stems = [a.partition("=")[2] for a in some]
        takes = _ids(w, len(stems))
        plan = LBL.plan_number(led, [(f"{s}.md", t, nonce) for s, (t, nonce) in zip(stems, takes, strict=True)],
                               also=_naming(wt, stems), resolve=w.roster.resolver, today=w.today)
        LBL.apply(plan)
        args = [f"{t}={s}" for s, (t, _) in zip(stems, takes, strict=True)]
        subject = LB.person_subject(TOOL, "number", args)
        _commit(wt, subject)
        sha = _git(wt, "rev-parse", "HEAD").stdout.strip()
        r = _git(wt, "push", "-q", f"--force-with-lease={ref}:{lease}", "origin", f"HEAD:{ref}")
        if r.returncode != 0 and (now := _numbers_tip(top)) != sha:   # refused, and not a push that landed unheard
            if now and now != lease:
                return f"numbers: another giver took {NUMBERS_BRANCH} first — nothing to do"
            raise RuntimeError(f"git push {NUMBERS_BRANCH}: {_said(r)}")
        url, left = None, False
        try:
            _fetch(top, default)
            gone = sorted(set(stems) - {n.removesuffix(".md") for n in _unnumbered_at(top, f"origin/{default}")})
            if gone:
                return f"numbers: {', '.join(gone)} got a number meanwhile — nothing to do, the next sweep starts afresh"
            url = be.create_pr(NUMBERS_BRANCH, default, subject, "\n".join(
                ["The gate sweep (agent-cadence#TD-396) gives each entry filed with no number its own, from the counter.", "",
                 *(f"- number: {LB.UNNUMBERED_DIR}/{s}.md is {t}" for s, (t, _) in zip(stems, takes, strict=True)), "",
                 "The merge check passes it with no review where it is exactly that write."]))
        except (RuntimeError, F.ForgeUnreadable, OSError, subprocess.SubprocessError) as e:
            left = _opened_unheard(be)
            if left:
                raise RuntimeError(f"{e} — {NUMBERS_BRANCH} is left on origin, since its PR may be open") from e
            raise
        finally:
            if url is None and not left:   # the lock is let go, naming the commit it was taken with
                _git(wt, "push", "-q", f"--force-with-lease={ref}:{sha}", "origin", f":{ref}")
    rest = f"; {len(files) - len(stems)} more at the next sweep" if len(stems) < len(files) else ""
    return (f"numbers: opened {url} — {', '.join(t for t, _ in takes)} given{rest}; merge it by the merge check: it needs no "
            "review where its review row passes")


def _naming(wt: Path, stems: list[str]) -> dict[str, str]:
    """The Markdown files outside the ledger that name one of the files about to move, each with its text: a link there
    follows the file."""
    r = _git(wt, "grep", "-lzF", *(x for s in stems for x in ("-e", f"{s}.md")), "--", "*.md", f":!{L.LEDGER_DIR_REL}")
    if r.returncode not in (0, 1):   # 1: none does
        raise RuntimeError(f"git grep: {_said(r)}")
    return {str(wt / f): LBL._read_raw(str(wt / f)) for f in r.stdout.split("\0") if f}


def _public(evidence: str | None) -> str | None:
    """What a check or a refusal said, as an entry on origin may quote it: no path of this machine in it."""
    if not evidence:
        return evidence
    return _MACHINE_PATH_RE.sub("(a path on the sweep's machine)", _SCRATCH_PATH_RE.sub("", evidence))[:EVIDENCE_MAX]


def _moved_writes(top: Path, p: dict, refused: list[tuple[dict, str]], be: F.GitHub | F.GitLab, opened: list[dict],
                  default: str, *, today_local: date, now: datetime, by: str) -> list[str]:
    """What a moved repo's sweep writes beside its lifts and its records: the old notes, the entries about the gates a
    session has to see to, each lift in ``refused`` among them, and the numbers. The notes go first, since the other two
    fetch. What was done, one line each."""
    todo = [{k: b[k] for k in ("id", "gate", "wrong", "evidence")} for b in p["builds"]]
    todo += [{"id": x["id"], "gate": x["gate"], "wrong": "unwritten", "evidence": why} for x, why in refused]
    todo = [{**x, "evidence": _public(x["evidence"])} for x in todo]
    return (_close_notes(top, p, be, opened, default, today_local=today_local, now=now)
            + _file_checks(top, todo, be, opened, default, now=now, by=by)
            + (_give_numbers(top, be, default) if p["unnumbered"] else []))


def _clones(p: dict, own: str) -> dict[str, str]:
    """The clone to write each other board of the plan from: the first on the roster of its origin with a board, as plan()."""
    roots: dict[str, str] = {}
    for root in N.read_registry() or []:
        k = LB.origin_key(origin_url(root))
        if k and k != own and k not in roots and k in {*p["to_file"], *p["to_close"]}:
            try:
                if board_of(root)[0] is not None:
                    roots[k] = str(root)
            except Unreadable:
                continue
    return roots


def _write_board(board: str, items: list[dict], keys: list[str], *, today_local: date, by: str) -> int:
    """File ``items`` on the board at the path ``board`` and close those of ``keys`` that are open; how many it closed."""
    session = os.environ.get("SHIFTLEAD_SESSION", "").strip() or "gate-sweep"
    for it in items:
        LBB.apply(LBB.plan_add(board, it["text"], due=today_local.isoformat(), context=it["context"],
                               kind=it["kind"], answers=it["answers"], default=it["default"],
                               detail=it["detail"], lifts=it["lifts"], session=session, host=by,
                               today=today_local, tool="gate-sweep"))
    closed = 0
    for key in _closes(board, keys):
        LBB.apply(LBB.plan_edit(board, "done", key, why="the gate sweep: its condition no longer holds",
                                today=today_local, tool="gate-sweep"))
        closed += 1
    return closed


def _own_board(top: Path, own: str, items: list[dict], keys: list[str], be: F.GitHub | F.GitLab, opened: list[dict],
               default: str, *, today_local: date, today_utc: date, by: str) -> str:
    """File ``items`` on, and close ``keys`` on, this repo's own board by one sweep PR. What was done, in one line."""
    earlier = [q for q in opened if str(q["head"] or "").startswith(SWEEP_BRANCH)]
    if earlier:
        return (f"board: an earlier sweep PR #{earlier[0]['number']} is open — merge or close it, then sweep "
                f"({len(items)} to file, {len(keys)} to close wait)")
    branch = f"{SWEEP_BRANCH}{today_utc.isoformat()}"
    try:
        with Scratch(top, f"origin/{default}", branch) as wt:
            board = str(wt / LB.BOARD_V2_PATH)   # the stub names the directory; a v2 board is refused (split first)
            _writable(board, own)
            closed = _write_board(board, items, keys, today_local=today_local, by=by)
            # No TD-n in the subject: the cadence check's ledger row reads one as work the PR does, and this PR
            # touches no ledger file (TD-276); the body names agent-cadence#TD-219 as the tool's origin,
            # never bare: the repo swept has a TD-219 of its own (cadence.md §2.2, TD-382).
            subject = f"board: gate sweep {today_utc.isoformat()} — {len(items)} filed, {closed} closed"
            body = "\n".join(["The gate sweep (agent-cadence#TD-219; ledgerboard's target design §3.2) on this repo's own board.", ""]
                             + [f"- file: [{it['kind']}] {it['text']} — Context: {it['context']}" for it in items]
                             + [f"- close: {k}" for k in keys])
            url = _ship(top, wt, be, branch, default, subject, body)
        return f"board: opened {url}"
    except (RuntimeError, LB.Refused, F.ForgeUnreadable, OSError, subprocess.SubprocessError) as e:
        return f"board: not done — {e}"


def apply(top: Path, p: dict, be: F.GitHub | F.GitLab, *, today_local: date, now: datetime, by: str) -> list[str]:
    """Make the plan's writes on this repo's forge (§4.4), ``now`` the pass's UTC time: its lifts as one PR (TD-384), each recorded Go as
    its own, and the items and closes on this repo's own board as one sweep PR; in a moved repo ``_moved_writes()`` in place of the last. What was done or skipped, one line each; RuntimeError /
    ForgeUnreadable stop only the PR they hit."""
    today_utc = now.date()
    if not (p["lifts"] or p["records"] or p.get("builds") or p.get("unnumbered") or any(p["to_file"].values()) or any(p["to_close"].values())):
        return []
    default = N.default_branch(top)
    opened = be.open_prs_files()
    said = [f"note: {q['files_cut']}; where a lift or a Go turns on it, its diff is read instead" for q in opened if q["files_cut"]]
    io, _ = tree_io(top)
    refused: list[tuple[dict, str]] = []
    if p["lifts"]:
        did, refused = _apply_lifts(top, p["lifts"], Held(be, opened), rel=L.ledger_at(top, io), default=default, by=by, now=now)
        said += did
    extra = [] if p["moved"] else _ask_about(refused, io, top.name, be, said=said)   # filed with the sweep's own items

    said += [_record_go(top, x, opened, be, default) for x in p["records"]]
    if p["moved"]:
        return said + _moved_writes(top, p, refused, be, opened, default, today_local=today_local, now=now, by=by)
    own = p["boards"][0]["board"]
    roots = _clones(p, own)
    for board in sorted({*p["to_file"], *p["to_close"]} - {own}):
        got, ks = list(p["to_file"].get(board, [])), list(p["to_close"].get(board, []))
        if got or ks:
            said.append(_other_board(top, p["repo"], board, roots.get(board), got, ks,
                                     today_local=today_local, today_utc=today_utc, by=by))
    items = list(p["to_file"].get(own, [])) + extra
    keys = list(p["to_close"].get(own, []))
    if items or keys:
        said.append(_own_board(top, own, items, keys, be, opened, default, today_local=today_local, today_utc=today_utc, by=by))
    return said


def _plan_reads(p: dict) -> list[str]:
    """What the plan was made from, a line each: the boards, what could not be read, the event checks."""
    return [*(f"board {b['board']} ({b['source']})" for b in p["boards"]),
            *(f"⚠ board not read: {u} — an item there is not seen, so the plan may file it again" for u in p["unread"]),
            *(f"⚠ review record not read: {u} — a Go it lacks waits for the next sweep" for u in p["records_unread"]),
            *(f"check {c['id']} event ({c['name']}): {c['outcome'] or 'no outcome'} — {c['evidence'] or c['why']}" for c in p["checks"])]


def _plan_writes(p: dict) -> list[str]:
    """What the plan would write, a line each."""
    return [*(f"file on {board}: [{it['kind']}] {it['text']} — Context: {it['context']}"
              for board, items in p["to_file"].items() for it in items),
            *(f"close on {board}: {k}" for board, keys in p["to_close"].items() for k in keys),
            *(f"lift {x['id']} {x['gate']} — {x['evidence']}" for x in p["lifts"]),
            *(f"record {x['id']} Go by {x['person']}, {x['date']} — in {x['path']}, from "
              + (f"board item {x['item']}" if x["item"] else "its entry's Log") for x in p["records"]),
            *(f"file an entry about {x['id']} {x['gate']}: {x['wrong']}" + (f" — {x['evidence']}" if x["evidence"] else "")
              for x in p.get("builds", [])),
            *(f"give a number to {f}" for f in p.get("unnumbered", []))]


@LB.prefixed(())   # what plan() reads of the ledger's prefixes ends with the run
def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--timeout", type=float, default=E.TIMEOUT, help="seconds per forge call of an event check")
    ap.add_argument("--reask-days", type=int, default=LB.SWEEP_REASK_DAYS)
    ap.add_argument("--event-age-days", type=int, default=LB.SWEEP_EVENT_AGE_DAYS)
    ap.add_argument("--apply", action="store_true", help="make the writes: one PR for all the lifts, one sweep "
                                                         "PR for this repo's own board; in a moved repo, one for the "
                                                         "entries it files and one for the numbers too")
    a = ap.parse_args(argv)
    top = L._toplevel()
    now = datetime.now(timezone.utc)
    today_utc, today_local = now.date(), date.today()  # noqa: DTZ011  # a board's date is the person's own
    try:
        p = plan(top, N.read_registry() or [], E.Runner(top, timeout=a.timeout),
                 today_utc=today_utc, today_local=today_local,
                 reask_days=a.reask_days, event_age_days=a.event_age_days)
    except LB.Refused as e:
        print(f"gate_sweep: no plan — {e}", file=sys.stderr)
        return 2
    done: list[str] | None = None
    if a.apply:
        try:
            done = apply(top, p, F.backend(top), today_local=today_local, now=now, by=host_token())
        except F.ForgeUnreadable as e:
            print(f"gate_sweep: --apply cannot ask the forge — {e}", file=sys.stderr)
            return 2
    if a.json:
        print(json.dumps({**p, **({"applied": done} if done is not None else {})}, indent=2, ensure_ascii=False,
                         default=str))
    else:
        print(f"gate sweep of {p['repo']} ({p['source']}; {len(p['boards'])} board(s) read) — "
              + ("applied" if a.apply else "a plan: nothing written"))
        nothing = not (p["to_file"] or p["to_close"] or p["lifts"] or p["records"] or p.get("builds") or p.get("unnumbered"))
        for ln in [*_plan_reads(p), *_plan_writes(p), *(["nothing to file, close, lift or record"] if nothing else []),
                   *(f"→ {d}" for d in done or [])]:
            print(f"  {ln}")
    return 1 if done and any(": not done — " in d for d in done) else 0


if __name__ == "__main__":
    sys.exit(main())
