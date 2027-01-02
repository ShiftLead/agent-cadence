#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/ledger_next_id.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""Hand out the next ledger id from the counter on origin (TD-124, cadence.md §2.10).

    ledger_next_id.py [--count n] [--by who] [--branch name] [--floor N] [--prs] [--ledger PATH] [--archive PATH] [--json]
    ledger_next_id.py --claim TD-N [--by who] [--branch name] [--json]
    ledger_next_id.py --show TD-N [--by who] [--json]

The counter is a branch on origin, ``cadence/ledger-ids``: never merged, never checked out, never a
local branch. Its tip's tree holds one file, ``LAST``, the last id given as a number. A take is one
commit whose parent is the tip it read, pushed with a plain (fast-forward) push: the server takes it
only if nobody moved the tip, so the branch is a lock with no server of ours. The design is
docs/plans/2026-10-22-ledger-ids.md in agent-cadence.

1. Probe ``git ls-remote --heads origin cadence/ledger-ids``: present, absent (the first take), or
   failed — the last goes to the fallback.
2. Fetch ``origin/<default>`` and, when present, the counter, in one ``git fetch``.
3. The next id is ledgerboard's ``next_id()`` and the ids its ``ids_held()`` reads (TD-217): one above the
   highest of ``LAST`` (absent, or not a number of at most 18 digits: ignored, a warning), the
   ids in the ledger and archive on ``origin/<default>`` (headings and table rows, read as numbers, so
   ``TD-28`` is 28; a v2 ledger's entry file names and its entries' headings, never a table row, TD-160, TD-509:
   ``ids_held()`` says which headings count — ``--ledger`` names either
   layout, and main is read in the one it has), and ``--floor``. The first take also reads the open PRs (``--prs`` forces it on
   a later one): before the counter exists, ids typed by hand into open PRs are the only ones it
   cannot otherwise see. A PR it could not read is named in ``unread``; the take still reserves.
4. Write the commit (``git commit-tree``, no checkout; author and committer fixed, so a clone with no
   git identity can write it) and push it with ``git push --porcelain``.
5. On any refusal, probe again rather than trust the reason's text. The tip moved: a race — back to
   1 after a short random wait, until 30 seconds have passed, then refuse (exit 2). The tip did not
   move: the refusal is the push's own (protected, permission, hook) — the fallback.

The fallback reads main, the counter if it could be fetched, and the open PRs; it pushes nothing and
exits 3 with ``why`` naming the cause. A ledger or archive on main that declares a newer major of
the format than the ``ledgerboard`` package reads (``Ledgerboard: N``) is not read: exit 2, no id (TD-133);
an open PR whose ledger does is named in ``unread`` — its ids are not seen. What it cannot see (an id given and not pushed, a PR opened
after the read) is left to the cadence check's ``ledger`` row, the backstop for every unreserved id.

``TD-n`` in this help is an id whatever its prefix (cadence.md §2.2, TD-358): the ids given are spelled with the current
prefix of ``origin/<default>``'s ledger, ``SL-043`` where its README says ``Prefix: SL``, and ``--claim`` and ``--show``
take either form.

The commit's subject is the id or the range (``TD-967..TD-968``) then ``[skip ci]``; its body says
``by`` (``--by``, verbatim; else the first 12 hex digits of the sha256 of the Claude Code session's own id,
``CLAUDE_CODE_SESSION_ID``, the id its transcript carries as ``sessionId``, else of ``git config user.email`` —
the same for every session on a machine — else unknown: TD-195, the counter is public with its repo, so a
take never writes the id or the address itself), ``branch`` (``--branch``, else the current
branch; left out when detached), ``take`` (a nonce, so no two takes are ever one commit) and ``host`` (left out in a cloud session or a container, and when the repo's ``docs/cadence.toml``
says ``ledger-ids-host = "off"``). The cadence check's ``ledger`` row and ``ledger.py --check --since`` decide on
them through ``judge()`` (TD-145), which is ledgerboard's ``judge_takes()`` (TD-188) over ``read_takes()``
(each commit read by its ``parse_take()``): a new id in a PR that no take gave fails; an entry's
``**Id take:**`` is judged alone where present (another id's take's nonce, or no take's, fails naming both
ids, never the nonce); a new id's entry without one fails (``id-no-take``, TD-188 step 4 — ``**Taken by:**``,
retired, is no longer read), each failure pointing at ``--show``; and one whose take's ``by`` is a bare session
id (a UUID) or an email address warns (TD-195). An id given twice passes with either take's nonce, and a range's
nonce with each of its ids. A take's ``branch`` is recorded and not judged. Origin is asked only when the edit adds an id. A reserved take prints the line to write in each entry's
header: ``**Id take:** <nonce>``.

``--claim TD-N`` takes exactly that id, for one the fallback printed and could not reserve: the same
push, refused with exit 2 when a take already gave TD-N (naming the take's by, date and short sha, never its
nonce) or main holds it. ``--show TD-N`` prints the ``**Id take:**`` line of the caller's own take of TD-N
(its ``by``: ``--by``, else the default) and refuses another's the same way (exit 2), so a session that lost
the line recovers it and a hand-off passes ``--by`` (TD-188). ``--without-take`` takes nothing: it lists the open
PRs whose new entries carry no ``**Id take:**`` (``#N: TD-a, TD-b`` a line; ``--json`` ``{prs, unread, notes}``),
which the gate fails — ``agent-cadence bump`` prints it on the bump that crosses TD-188 step 4. ``LAST`` becomes the
higher of N and the tip's, so a later take still goes above both.

Output: the ids, one a line, and on stderr the ``**Id take:**`` line when reserved; ``--json``:
``{ids, reserved, taken_by, id_take, why, unread, warnings}`` (``taken_by`` the take's ``by``, information only,
``id_take`` its nonce — the entry's ``**Id take:**``, TD-188 — both null when nothing was reserved). Exit 0 reserved
on the counter; 3 printed but not reserved (the fallback); 2 refused, nothing printed (a fetch of
``origin/<default>`` failed, or git cannot read its ledger, so main cannot be the floor; or 30 seconds of a moving tip) — with
``--json`` the object still prints, its ``ids`` empty and ``why`` saying why.

With ``review-outcomes = "on"`` (cadence §2.13, §9.18, TD-204) every hand-out of ids — exit 0 or 3,
``--json`` too, never ``--claim`` or exit 2 — ends with ``FILING_QUESTION``, which asks what let a defect
through (its pull request, its design, or unknown), as the last stderr line, and stdout stays the ids. Stdlib only.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import random
import socket
import subprocess
import sys
import time
import uuid
from collections.abc import Callable
from pathlib import Path, PurePosixPath

sys.path.insert(0, str(Path(__file__).resolve().parent))
import cadence_config as C  # sibling SYNC script: the one settings reader (§9.18)
import entry_id as I  # sibling SYNC script: the form of an entry's id (TD-358)
import forge as F  # sibling SYNC script: the forge's open PRs and their head refs
import ledger as L  # sibling SYNC script: the ledger paths and the format's readers

COUNTER = "cadence/ledger-ids"
COUNTER_REF = f"refs/heads/{COUNTER}"
TRACKING_REF = f"refs/remotes/origin/{COUNTER}"
PR_NS = "refs/cadence/pr"          # where the PR read fetches heads; deleted afterwards
RACE_SECONDS = float(os.environ.get("LEDGER_IDS_RACE_SECONDS", "30"))   # tests shorten it
PR_BUDGET = 30.0
PR_LIMIT = 100
MAX_COUNT = 10
IDENTITY = {"GIT_AUTHOR_NAME": "cadence", "GIT_AUTHOR_EMAIL": "cadence@noreply",
            "GIT_COMMITTER_NAME": "cadence", "GIT_COMMITTER_EMAIL": "cadence@noreply"}
_QUIET = {"GIT_TERMINAL_PROMPT": "0", "GIT_SSH_COMMAND": os.environ.get(
    "GIT_SSH_COMMAND", "ssh -o BatchMode=yes -o ConnectTimeout=10")}


def git(root: Path, *args: str, timeout: float = 60, env: dict | None = None,
        stdin: str | None = None) -> subprocess.CompletedProcess:
    """One git call; a timeout or a missing git reads as a failed call (rc 124), never raises."""
    try:
        return subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True,
                              timeout=max(timeout, 1), check=False, input=stdin,
                              env={**os.environ, **_QUIET, **(env or {})})
    except (OSError, subprocess.TimeoutExpired) as e:
        return subprocess.CompletedProcess(args, 124, "", str(e))


def ids_at(root: Path, ref: str, ledger: str, archive: str) -> set[int]:
    """Every id the ledger and archive at ``ref`` hold, in whichever layout ``ref`` has them
    (``ledger.layout_at()``): a v1 pair's headings and rows, or a v2 directory's (TD-160) entry file
    names and its entries' headings, never a table row (TD-509). LedgerUnread where git cannot list the ref, or lists a file of the ledger it
    cannot read: never a ledger with fewer ids (TD-489). The ids are ledgerboard's
    ``ids_held()`` of those files (TD-217); each text is first read through ``N.checked``, so a newer major of
    the format raises FormatTooNew here, as before."""
    under = os.path.commonpath([PurePosixPath(p).parent.as_posix() for p in (ledger, archive)])
    io = L.git_io(root, ref, "" if under in (".", "") else under)   # both paths listed, wherever they are
    if io is None:
        raise L.LedgerUnread(f"git cannot list {under} at {ref}")
    ls, read = io
    rel, arel = L.layout_at(ledger, archive, io)
    if lost := L.why_lost(rel, arel, io, ref):
        raise L.LedgerUnread(lost)
    names = ls(rel)
    files: dict[str, str] = {}
    if names is None:
        for p in (rel, arel or L.LB.archive_path(rel)):
            t = read(p)
            if t is not None:   # a newer major of the format is not read (TD-133): FormatTooNew
                files[p] = L.N.checked(t, f"{ref}:{p}")
        return L.LB.ids_held(files)
    text, arch = L.LB.load(rel, ls, read)
    files[rel] = L.N.checked(text, f"{ref}:{rel}")
    files[f"{rel}/archive"] = L.N.checked(arch, f"{ref}:{rel}/archive")
    sub = f"{rel.rstrip('/')}/{L.LB.LEDGER_ARCHIVE}"
    for d, ns in ((rel, names), (sub, ls(sub) or [])):
        files.update({f"{d.rstrip('/')}/{n}": "" for n in ns})   # an entry file's name is an id it holds
    return L.LB.ids_held(files)


def ledger_at(root: Path, ref: str, ledger: str, archive: str) -> tuple[str, str]:
    """The ledger's and the archive's text at ``ref``, in whichever layout it has them; ("", "") when it has none,
    or there is no such ref. LedgerUnread where git cannot list a ref that is there, or read a file of them it lists."""
    under = os.path.commonpath([PurePosixPath(p).parent.as_posix() for p in (ledger, archive)])
    io = L.git_io(root, ref, "" if under in (".", "") else under)
    if io is None:
        if L.has_ref(root, ref):
            raise L.LedgerUnread(f"git cannot list {under} at {ref}")
        return "", ""
    rel, arel = L.layout_at(ledger, archive, io)
    if lost := L.why_lost(rel, arel, io, ref):
        raise L.LedgerUnread(lost)
    text, arch = L.read_pair(rel, arel, io)
    return text or "", arch or ""


def tid(n: int, prefix: str = I.TD) -> str:
    """§2.2's width: three digits, more past 999."""
    return I.spell(n, prefix)


def take_prefix(t: dict | None, current: str) -> str:
    """The prefix an entry under ``t``'s ids is written with: its take's own, and with no take the ledger's current one."""
    return current if t is None else t.get("prefix", I.TD)


# -- the open PRs: one read, shared with check_cadence.py's ledger row -------------------------

def _forge_for(root: Path, say: Callable[[str], object]) -> F.GitHub | F.GitLab | None:
    """Origin's forge backend, or None, with the reason said."""
    kind, host = F.origin_forge(root)
    if kind in ("none", "other"):
        say("open PRs not read: " + ("origin names no forge" if kind == "none"
                                     else F.forge_unread_line(host or "?")))
        return None
    try:
        return F.backend(root, cwd=str(root))
    except F.ForgeUnreadable as e:
        say(f"open PRs not read: {e}")
        return None


class _Heads:
    """The ledgers of open PRs, read at their heads: each head fetched into PR_NS, and what was not read, by name."""

    def __init__(self, root: Path, be: F.GitHub | F.GitLab, ledger: str, archive: str, end: float) -> None:
        self.root, self.be, self.ledger, self.archive, self.end = root, be, ledger, archive, end
        self.default = L.N.default_branch(root)
        self.fetched: set[int] = set()
        self.deepened = False
        self.unread: list[str] = []

    def local(self, n: int) -> str:
        return f"{PR_NS}/{n}"

    def left(self) -> float:
        return self.end - time.monotonic()

    def _spec(self, n: int) -> str:
        return f"+{self.be.head_ref(n)}:{self.local(n)}"

    def _fetch(self, *args: str, timeout: float) -> bool:
        return git(self.root, "fetch", "--quiet", "--no-tags", *args, timeout=timeout).returncode == 0

    def fetch(self, nums: list[int]) -> None:
        if not nums:
            return
        if self._fetch("origin", *[self._spec(n) for n in nums], timeout=self.left()):
            self.fetched = set(nums)
            return
        for n in nums:   # one PR closed between the list and the fetch aborts the batch
            left = self.left()
            if left <= 0.5:
                break
            if self._fetch("origin", self._spec(n), timeout=left):
                self.fetched.add(n)

    def _ids(self, ref: str, newer: str, lost: str) -> set[int] | None:
        """The ids at `ref`; None where its ledger cannot be read, which `unread` then says in the words given."""
        try:
            return ids_at(self.root, ref, self.ledger, self.archive)
        except L.N.FormatTooNew:
            self.unread.append(newer)
        except L.LedgerUnread as e:
            self.unread.append(lost.format(e))
        return None

    def _merge_base(self, n: int) -> str | None:
        """The head's merge-base with origin's default branch, more history fetched once where a shallow clone lacks it."""
        main_ref = f"refs/remotes/origin/{self.default}"
        mb = git(self.root, "merge-base", self.local(n), main_ref)
        if mb.returncode != 0 and not self.deepened and self.left() > 1 and git(
                self.root, "rev-parse", "--is-shallow-repository").stdout.strip() == "true":
            self.deepened = True
            self._fetch("--unshallow", "origin", f"+refs/heads/{self.default}:{main_ref}",
                        *[self._spec(m) for m in sorted(self.fetched)], timeout=self.left())
            mb = git(self.root, "merge-base", self.local(n), main_ref)
        return mb.stdout.strip() if mb.returncode == 0 else None

    def read(self, n: int, base: bool) -> dict | None:
        """One PR's ``{head, base, sha}``; None when its head was not read."""
        ref = self.be.ref(n)
        if n not in self.fetched:
            self.unread.append(ref)
            return None
        head_ids = self._ids(self.local(n), f"{ref} (its ledger is in a newer format)", f"{ref} ({{}})")
        if head_ids is None:
            return None
        rec = {"head": head_ids, "base": None, "sha": git(self.root, "rev-parse", self.local(n)).stdout.strip()}
        if base:
            mb = self._merge_base(n)
            if mb is None:
                self.unread.append(f"{ref} (no merge-base with {self.default})")
            else:
                rec["base"] = self._ids(mb, f"{ref} (its merge-base's ledger is in a newer format)", f"{ref} (its merge-base: {{}})")
        return rec

    def drop(self, nums: list[int]) -> None:
        for n in nums:
            git(self.root, "update-ref", "-d", self.local(n))


def read_prs(root: Path, ledger: str, archive: str, budget: float = PR_BUDGET, base: bool = False,
             notes: list[str] | None = None, be: "F.GitHub | F.GitLab | None" = None) -> tuple[dict, list]:
    """({n: {"head": ids, "base": ids | None, "sha": head}}, unread) for the forge's open PRs. Each head is
    fetched by the forge's head_ref into PR_NS (one fetch, head by head if the batch fails), and
    its ledger and archive read whole. With base, the ids at each head's merge-base with
    origin/<default> too (more history fetched where a shallow clone lacks it); None where there is
    none. unread names what was not read: a PR whose head could not be fetched, one whose ledger git
    cannot read there or at the merge-base, one past the budget, a list cut at the limit, a list that could not be had. With no forge to ask (none,
    other, no CLI) the read is skipped and ``notes`` says so; nothing is unread. ``be`` is a
    caller's own forge backend (check_cadence.py's), asked as it is instead of origin's."""
    say = notes.append if notes is not None else (lambda _m: None)
    end = time.monotonic() + budget
    if be is None:
        be = _forge_for(root, say)
    if be is None:
        return {}, []
    gone = be.missing()
    if gone:
        say(f"open PRs not read: {gone}")
        return {}, []
    try:
        listed = be.open_prs(PR_LIMIT, max(end - time.monotonic(), 1))
    except (F.ForgeUnreadable, ValueError, TypeError) as e:
        return {}, [f"the open PR list ({e})"]
    heads = _Heads(root, be, ledger, archive, end)
    if len(listed) >= PR_LIMIT:
        heads.unread.append(f"the list (cut at {PR_LIMIT})")
    nums = [p["number"] for p in listed if p.get("number") is not None]
    try:
        heads.fetch(nums)
        read = {n: heads.read(n, base) for n in nums}
    finally:
        heads.drop(nums)
    return {n: rec for n, rec in read.items() if rec is not None}, heads.unread


# -- the take ------------------------------------------------------------------------------

def probe(root: Path) -> str | None:
    """The counter's sha on origin, "" when there is none, None when origin could not be asked."""
    r = git(root, "ls-remote", "--heads", "origin", COUNTER_REF, timeout=30)
    if r.returncode != 0:
        return None
    for line in r.stdout.splitlines():
        sha, _, ref = line.partition("\t")
        if ref.strip() == COUNTER_REF:
            return sha.strip()
    return ""


class Takes(dict):
    """id -> the first take that gave it (``read_takes()``'s map, as callers index it), and ``all``: every take
    the counter holds, in order, as ledgerboard's ``judge_takes()`` reads them (an id given twice is in both)."""

    def __init__(self) -> None:
        super().__init__()
        self.all: list[dict] = []


def read_takes(root: Path, ref: str = TRACKING_REF) -> Takes | None:
    """Every id the counter at ``ref`` gave, mapped to its take: ledgerboard's ``parse_take()`` of each
    commit (``ids`` and the body's ``by``, ``branch``, ``take``, ``host``, those it has; TD-188), with its
    ``sha`` and ``date``. The first take of an id wins the map; ``.all`` keeps every take. None when the
    log cannot be read; a commit that is not a take's (a hand-made LAST) gives nothing."""
    r = git(root, "log", "--reverse", "--format=%H%x00%cI%x00%s%x00%b%x1e", ref)
    if r.returncode != 0:
        return None
    takes = Takes()
    for rec in r.stdout.split("\x1e"):
        parts = rec.strip("\n").split("\x00", 3)
        if len(parts) != 4:
            continue
        sha, date, subject, body = parts
        t = L.LB.parse_take(subject, body)
        if t is None:
            continue
        t.update(sha=sha, date=date)
        takes.all.append(t)
        for n in t["ids"]:
            takes.setdefault(n, t)
    return takes


def counter_takes(root: Path) -> tuple[Takes | None, str]:
    """(the counter's takes, fetched from origin into its tracking ref, ""), empty when origin has no
    counter (a repo with none is judged by nothing), or (None, why) when they could not be had."""
    tip = probe(root)
    if tip is None:
        return None, "the ledger-id counter was not read (origin did not answer)"
    if not tip:
        return Takes(), ""
    r = git(root, "fetch", "-q", "--no-tags", "origin", f"+{COUNTER_REF}:{TRACKING_REF}")
    takes = read_takes(root, TRACKING_REF) if r.returncode == 0 else None
    if takes is None:
        return None, "the ledger-id counter was not fetched"
    if not takes:
        return None, "the ledger-id counter holds no take it can read, so no id was judged against it"
    return takes, ""


def default_by(root: Path) -> str:
    """TD-195: the take's ``by`` when no ``--by`` is given: the first 12 hex digits of the sha256 of the
    session's id, else of ``git config user.email``, else ``unknown``. One session's takes still share
    a ``by`` (``--show`` finds the caller's own take by it), and hashing an id again says locally
    whether a session made a take; the id and the address themselves never reach the counter."""
    for raw in (os.environ.get("CLAUDE_CODE_SESSION_ID", "").strip(),
                git(root, "config", "user.email").stdout.strip()):
        if raw:
            return hashlib.sha256(raw.encode()).hexdigest()[:12]
    return "unknown"


def judge(new: set[int], takes: dict[int, dict], texts: list[str], branch: str, default: str
          ) -> tuple[list[tuple[str, str]], list[tuple[str, str]]]:
    """New ids against the counter's takes, for the cadence check's ``ledger`` row and ``ledger.py --check
    --since`` alike (TD-145): ledgerboard's ``judge_takes()`` (TD-188), with the transition's
    ``Id take`` required (TD-188 step 4; ``Taken by`` is retired at ledgerboard v3.0, never read) — a new id's
    entry with none fails ``id-no-take``, one naming another id's take or no take fails ``id-take``, each
    pointing at ``--show``; ledgerboard's ``id-branch`` warning is retired here with it. ``texts`` are the
    ledger and archive holding the new entries, ``branch`` the one they are for, ``default`` the default
    branch; ``takes`` a ``read_takes()`` map (its ``.all``, else its distinct values). Returns (fails, warns),
    each a list of (kind, text)."""
    every = getattr(takes, "all", None) or list({id(t): t for t in takes.values()}.values())
    every = [t if t.get("ids") else {**t, "ids": [n for n, v in takes.items() if v is t]} for t in every]
    fails, warns = L.LB.judge_takes(new, every, texts, branch, default)
    show = " (a session that lost its line: `ledger_next_id.py --show TD-N`; cadence.md §2.10.3)"
    here = {"id-untaken": " (here: `ledger_next_id.py`, and `ledger_next_id.py --claim TD-N` for a printed one; cadence.md §2.10.2)",
            "id-no-take": show, "id-take": show}
    return [(k, t + here.get(k, "")) for k, t in fails], [(k, t) for k, t in warns if k != "id-branch"]


def without_take(root: Path, ledger: str, archive: str) -> tuple[dict[int, list[str]], list[str], list[str]]:
    """TD-188 step 4: the open PRs whose new entries carry no ``**Id take:**``, which the gate now fails —
    ``({pr: [ids]}, unread, notes)``. A PR's new ids are its head's less its merge-base's (``read_prs``);
    an entry is read from the head's ledger and archive. ``agent-cadence bump`` prints it on the bump
    that crosses this step, so the person sees which PRs need the line before they fail."""
    notes: list[str] = []
    prs, unread = read_prs(root, ledger, archive, base=True, notes=notes)
    out: dict[int, list[str]] = {}
    for n, rec in sorted(prs.items()):
        new = rec["head"] - (rec["base"] or set())
        if rec["base"] is None or not new:
            continue
        under = os.path.commonpath([PurePosixPath(x).parent.as_posix() for x in (ledger, archive)])
        io = L.git_io(root, rec["sha"], "" if under in (".", "") else under)
        if io is None:
            unread.append(f"#{n}")
            continue
        text, arch = L.read_pair(*L.layout_at(ledger, archive, io), io)
        spelled = I.spelled(text, arch)
        fields = {}
        for t in (text or "", arch or ""):
            for e in L.LB.entries(t):
                fields.setdefault(I.number(e["id"]), e["fields"])
        bare = [spelled[i] for i in sorted(new) if i in fields and not (fields[i].get("id take") or "").strip()]
        if bare:
            out[n] = bare
    return out, unread, notes


def read_last(root: Path, tip: str) -> str | None:
    """The counter's ``LAST`` at ``tip``, as text (None: absent); ledgerboard's ``next_id()`` reads it (TD-217)."""
    r = git(root, "show", f"{tip}:{L.LB.COUNTER_FILE}")
    return r.stdout if r.returncode == 0 else None


def next_number(last: str | None, known: set[int], floor: int | None, warnings: list | None = None) -> int:
    """ledgerboard's ``next_id()``: one above the highest of ``LAST``, the ids known and ``--floor`` (TD-217)."""
    n, warns = L.LB.next_id(last, known, floor)
    if warnings is not None:
        warnings.extend(warns)
    return n


def cloud_or_container() -> bool:
    """Whether this runs in a cloud session or a container, whose name says nothing of the person's machine
    (check_secrets.py asks too: neither is a machine the person installs a program on)."""
    return bool(os.environ.get("CLAUDE_CODE_REMOTE")) or any(
        os.path.exists(p) for p in ("/.dockerenv", "/run/.containerenv"))


def host_line(root: Path, warnings: list) -> str | None:
    if cloud_or_container():
        return None
    try:
        v, _ = C.resolve("ledger-ids-host", C.sources(str(root)))
    except C.ConfigError as e:
        warnings.append(f"host left out: {e}")
        return None
    if str(v or "").strip().lower() == "off":
        return None
    return socket.gethostname() or None


def message(ids: list[int], by: str, branch: str | None, host: str | None, nonce: str, prefix: str = I.TD) -> str:
    subject = tid(ids[0], prefix) if len(ids) == 1 else f"{tid(ids[0], prefix)}..{tid(ids[-1], prefix)}"
    # take: a nonce, so two takes from the same tip in the same second (fixed identity, same by,
    # branch and host) are never one commit — the second push would read "[up to date]" and exit 0
    body = ([f"by: {by}"] + ([f"branch: {branch}"] if branch else []) + ([f"host: {host}"] if host else [])
            + [f"take: {nonce}"])
    return f"{subject} [skip ci]\n\n" + "\n".join(body) + "\n"


def commit(root: Path, last: int, parent: str | None, msg: str) -> str | None:
    blob = git(root, "hash-object", "-w", "--stdin", stdin=f"{last}\n")
    if blob.returncode != 0:
        return None
    tree = git(root, "mktree", stdin=f"100644 blob {blob.stdout.strip()}\tLAST\n")
    if tree.returncode != 0:
        return None
    r = git(root, "commit-tree", tree.stdout.strip(), *(["-p", parent] if parent else []), "-F", "-",
            stdin=msg, env=IDENTITY)
    return r.stdout.strip() if r.returncode == 0 else None


def pushed(out: str) -> bool:
    """The push moved the counter: its porcelain line's flag is `*` (new) or ` ` (fast-forward),
    never `=` (up to date: somebody else's identical commit is already there)."""
    return any(COUNTER_REF in ln and ln[:1] in ("*", " ") for ln in out.splitlines())


def porcelain_line(out: str, err: str) -> str:
    """The push's own line for the counter (``!\t<src>:<dst>\t[rejected] (why)``), else its error."""
    for line in out.splitlines():
        if COUNTER_REF in line:
            return line.strip()
    lines = [ln.strip() for ln in (err or out).splitlines() if ln.strip()]
    return lines[-1] if lines else "push failed"


class _Take:
    """One hand-out of ids: what the caller asked for (`a`), and its result as it stands (`res`)."""

    def __init__(self, root: Path, a: argparse.Namespace) -> None:
        self.root, self.a = root, a
        self.warnings: list[str] = []
        self.res: dict = {"ids": [], "reserved": False, "taken_by": None, "id_take": None, "why": "", "unread": [],
                          "warnings": self.warnings,
                          "prefix": I.TD}   # of the ids: main() spells them with it, and prints no such field
        self.default = L.N.default_branch(root)
        self.main_ref = f"refs/remotes/origin/{self.default}"
        self.by = a.by or default_by(root)
        self.branch = getattr(a, "branch", None) or git(root, "branch", "--show-current").stdout.strip() or None
        self.claim: int | None = getattr(a, "claim", None)
        self.start = time.monotonic()
        self.written: set[str] = set()   # this run's own take commits: a push that timed out but landed

    def _refuse(self, why: str) -> tuple[int, dict]:
        self.res["why"] = why
        return 2, self.res

    def _taken(self, ids: list[int], nonce: str | None) -> tuple[int, dict]:
        self.res.update(ids=ids, reserved=True, taken_by=self.by, id_take=nonce, why="")
        return 0, self.res

    def _ids(self) -> set[int]:
        """The ids on the default branch, as last fetched."""
        return ids_at(self.root, self.main_ref, self.a.ledger, self.a.archive)

    def _ledger(self) -> tuple[str, str]:
        return ledger_at(self.root, self.main_ref, self.a.ledger, self.a.archive)

    def _pr_ids(self) -> set[int]:
        """The ids the open PRs hold; the result's `unread` names those not read."""
        prs, self.res["unread"] = read_prs(self.root, self.a.ledger, self.a.archive, notes=self.warnings)
        return {i for rec in prs.values() for i in rec["head"]}

    def _fetch(self, *more: str) -> str | None:
        """Fetch the default branch, and `more`; why that failed, or None."""
        r = git(self.root, "fetch", "--quiet", "--no-tags", "origin", f"+refs/heads/{self.default}:{self.main_ref}", *more)
        return f"could not fetch origin/{self.default}: {porcelain_line('', r.stderr)}" if r.returncode != 0 else None

    def _fallback(self, why: str, counter_fetched: bool) -> tuple[int, dict]:
        """Ids judged free with no counter to reserve them on: 3."""
        known = self._ids()
        self.res["prefix"] = I.names(self._ledger()[0])[0]
        last = read_last(self.root, TRACKING_REF) if counter_fetched else "0"   # not fetched: no LAST, no warning
        known |= self._pr_ids()
        first = self.claim or next_number(last, known, self.a.floor)
        self.res.update(ids=list(range(first, first + self.a.count)), reserved=False, why=why)
        return 3, self.res

    def _next_ids(self, tip: str, parent: str | None) -> list[int]:
        """The next free ids, above the counter, the default branch's and, on a first take or with --prs, the open PRs'."""
        known = self._ids()
        # no counter yet: the ledger, archive and --floor decide, with no warning
        last_text = read_last(self.root, parent or tip) if tip else "0"
        self.res["unread"] = []
        if not tip or self.a.prs:
            known |= self._pr_ids()
        first = next_number(last_text, known, self.a.floor, self.warnings)
        return list(range(first, first + self.a.count))

    def _settled_claim(self, claim: int, parent: str | None, listed: tuple[str, ...], spelled: dict[int, str]) -> tuple[int, dict] | None:
        """The end of a --claim that needs no take: refused, or given already by this run's own push. None when it is free."""
        claimed = self.a.claimed
        if why := I.unlisted(claimed, listed):
            return self._refuse(f"{claimed}: {why}")
        given = read_takes(self.root, parent) if parent else {}
        if given is None:
            return self._refuse(f"the counter's log could not be read, so {claimed} cannot be judged free")
        if claim in given:
            prefix = take_prefix(given[claim], listed[0])
            if given[claim]["sha"] in self.written:
                self.res["prefix"] = prefix
                return self._taken([claim], given[claim].get("take"))
            # named by its by, date and short sha, never its nonce (TD-188)
            return self._refuse(f"{tid(claim, prefix)} was already handed out to {L.LB._take_named(given[claim])}")
        if claim in self._ids():
            return self._refuse(f"{spelled.get(claim, tid(claim, listed[0]))} is already on origin/{self.default}")
        return None

    def _push(self, ids: list[int], last: int, tip: str, parent: str | None) -> tuple[int, dict] | None:
        """Write the take and push it: the end of the run, or None when the counter moved and it is to be tried again."""
        nonce = uuid.uuid4().hex   # the take's nonce: the entry's **Id take:** (TD-188)
        msg = message(ids, self.by, self.branch, host_line(self.root, self.warnings), nonce, self.res["prefix"])
        sha = commit(self.root, last, parent, msg)
        if sha is None:
            self.res.update(ids=ids, why="could not write the counter's commit")
            return 3, self.res
        self.written.add(sha)
        # A push that timed out here but landed there reads as refused; the probe below then sees
        # the tip moved and retries — one id is burnt, never given twice.
        p = git(self.root, "push", "--porcelain", "origin", f"{sha}:{COUNTER_REF}")
        if p.returncode == 0 and pushed(p.stdout):
            git(self.root, "update-ref", TRACKING_REF, sha)
            return self._taken(ids, nonce)
        why = porcelain_line(p.stdout, p.stderr)
        now = probe(self.root)
        if now is None:
            return self._fallback(f"the push was refused and origin could not be asked again: {why}", bool(tip))
        if now == (parent or ""):
            return self._fallback(f"the push was refused with the counter unmoved: {why}", bool(tip))
        if time.monotonic() - self.start > RACE_SECONDS:
            self.res["ids"] = []
            return self._refuse(f"the counter kept moving for {RACE_SECONDS:g}s; nothing taken")
        time.sleep(random.uniform(0.05, 0.5))
        return None

    def attempt(self) -> tuple[int, dict] | None:
        """One try, from a fresh look at the counter: the end of the run, or None when the counter moved under it."""
        tip = probe(self.root)
        if tip is None:
            failed = self._fetch()
            return self._refuse(failed) if failed else self._fallback("origin could not be asked about the counter (ls-remote failed)", False)
        failed = self._fetch(*([f"+{COUNTER_REF}:{TRACKING_REF}"] if tip else []))
        if failed:
            if tip and probe(self.root) not in (None, tip) and time.monotonic() - self.start <= RACE_SECONDS:
                return None   # the counter moved (or went) between the probe and the fetch: probe again
            return self._refuse(failed)
        text, arch = self._ledger()
        listed = I.names(text)
        self.res["prefix"] = listed[0]   # what the default branch's ledger names its entries now (cadence.md §2.2)
        parent = (git(self.root, "rev-parse", "--verify", "-q", TRACKING_REF).stdout.strip() or None) if tip else None
        ids = self._next_ids(tip, parent)
        last = ids[-1]
        if self.claim:
            settled = self._settled_claim(self.claim, parent, listed, I.spelled(text, arch))
            if settled:
                return settled
            ids, last = [self.claim], max(self.claim, next_number(read_last(self.root, parent), set(), None) - 1 if parent else 0)
        return self._push(ids, last, tip, parent)


def take(root: Path, a: argparse.Namespace) -> tuple[int, dict]:
    run = _Take(root, a)
    while True:
        ended = run.attempt()
        if ended:
            return ended


# TD-204, TD-432: the one question review-outcomes asks of a new entry; parity (cadence.md §7.9): ShiftLead's
# `ao td reserve` finds it by its opening and reprints it, so keep `ledger_next_id: if this entry is a defect`.
# A home older than shiftlead#TD-4142 looks for the longer opening of the old wording, `…, did a design miss it?`,
# and shows no question until it has that build
FILING_QUESTION = ("ledger_next_id: if this entry is a defect, what let it through? `**Escaped from:** #<its pull request>`, "
                   "`TD-n` where the design was wrong, or `unknown` (cadence §2.13)")


def asks_outcomes(root: Path) -> bool:
    """Whether the repo at `root` sets review-outcomes on; a settings file that cannot be read
    asks nothing (its error is the settings reader's to report)."""
    try:
        v, _ = C.resolve("review-outcomes", C.sources(str(root)))
    except C.ConfigError:
        return False
    return v == "on"


def show(root: Path, typed: str, by: str | None, as_json: bool, listed: tuple[str, ...] = (I.TD,)) -> int:
    """``--show TD-N`` (TD-188): the ``**Id take:**`` line for the caller's own take of TD-N — a session that lost
    it recovers it. Another's take is refused, naming its by, date and short sha, never its nonce (``--by``
    names a deliberate hand-off). Exit 0 printed; 2 refused: no counter, no take gave TD-N, or not yours. ``typed`` is
    found by its number, and said as its take spells it; ``listed`` are the ledger's prefixes, and no other is taken."""
    n = I.number(typed)
    me = (by or "").strip() or default_by(root)
    takes, why = counter_takes(root)
    first = takes.get(n) if takes else None
    me_id = tid(n, take_prefix(first, listed[0]))
    res: dict = {"id": me_id, "id_take": None, "by": me, "why": ""}
    if bad := "" if first is not None and I.prefix(typed) == take_prefix(first, "") else I.unlisted(typed, listed):
        res["why"] = f"{typed}: {bad}"
    elif takes is None or not takes:
        res["why"] = why or "origin has no ledger-id counter"
    else:
        gave = [t for t in takes.all if n in t.get("ids", [])]
        own = [t for t in gave if (t.get("by") or "").strip() == me]
        mine = [t for t in own if t.get("take")]
        if mine:
            res["id_take"] = mine[0]["take"]
        elif not gave:
            res["why"] = f"no take gave {me_id}"
        elif own:
            res["why"] = f"your take of {me_id} ({L.LB._take_named(own[0])}) carries no nonce, so it has no Id take"
        else:
            res["why"] = (f"{me_id} was handed out to {'; '.join(map(L.LB._take_named, gave))}, not to {me}"
                          " — pass its by with --by to take a hand-off")
    if as_json:
        print(json.dumps(res, indent=1))
    elif res["id_take"]:
        print(f"**Id take:** {res['id_take']}")
    else:
        print(f"ledger_next_id: refused — {res['why']}", file=sys.stderr)
    return 0 if res["id_take"] else 2


def _parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--count", type=int, default=1, help=f"how many ids, 1 to {MAX_COUNT}")
    ap.add_argument("--by", help="who takes them (a front end passes its caller's name); default the "
                                       "sha256 of the Claude Code session's id, else of git config user.email, "
                                       "first 12 hex digits")
    ap.add_argument("--branch", help="the branch the ids are for, when not the current one")
    ap.add_argument("--floor", type=int, help="a front end's own last-given id: every id is above it")
    ap.add_argument("--prs", action="store_true", help="read the open PRs on a later take too")
    ap.add_argument("--ledger", default=L.LEDGER_REL)
    ap.add_argument("--archive", default=L.ARCHIVE_REL)
    ap.add_argument("--claim", metavar="TD-N",
                    help="take exactly this id (one the fallback printed), if no take gave it and main lacks it")
    ap.add_argument("--show", metavar="TD-N",
                    help="print the **Id take:** line of the take that gave TD-N, when it is your own (--by)")
    ap.add_argument("--without-take", action="store_true",
                    help="list the open PRs whose new entries carry no **Id take:** (TD-188 step 4), and take nothing")
    ap.add_argument("--json", action="store_true")
    return ap


def _takes_options(a: argparse.Namespace) -> bool:
    """Whether an option that only a take of new ids reads was given."""
    return a.count != 1 or a.floor is not None or a.prs


def _check_options(ap: argparse.ArgumentParser, a: argparse.Namespace) -> None:
    """End the run where the options do not go together; else put the id of --show or --claim in `a.claimed`, as shaped."""
    a.claimed = None
    if a.without_take:
        if a.show is not None or a.claim is not None or _takes_options(a) or a.branch or a.by:
            ap.error("--without-take reads the open PRs; it takes nothing, so no other option applies")
        return
    if a.show is not None:
        a.claimed = I.shaped(a.show, bare=True)
        if a.claimed is None:
            ap.error("--show is an id: TD-N")
        if a.claim is not None or _takes_options(a) or a.branch:
            ap.error("--show reads one take; --claim, --count, --floor, --prs and --branch do not apply")
        return
    if a.claim is not None:
        a.claimed = I.shaped(a.claim, bare=True)
        if a.claimed is None:
            ap.error("--claim is an id: TD-N")
        if _takes_options(a):
            ap.error("--claim takes one id; --count, --floor and --prs do not apply")
        a.claim = I.number(a.claimed)


def _check_numbers(ap: argparse.ArgumentParser, a: argparse.Namespace) -> None:
    if not 1 <= a.count <= MAX_COUNT:
        ap.error(f"--count is 1 to {MAX_COUNT}")
    if a.floor is not None and a.floor < 0:
        ap.error("--floor is a number of 0 or more")


def _without_take_cmd(root: Path, a: argparse.Namespace) -> int:
    prs, unread, notes = without_take(root, a.ledger, a.archive)
    if a.json:
        print(json.dumps({"prs": {f"#{n}": ids for n, ids in prs.items()},
                          "unread": unread, "notes": notes}, indent=1))
        return 0
    for n, ids in prs.items():
        print(f"#{n}: {', '.join(ids)}")
    for m in notes + ([f"open PRs not read: {', '.join(unread)}"] if unread else []):
        print(f"ledger_next_id: {m}", file=sys.stderr)
    return 0


def _show_cmd(root: Path, a: argparse.Namespace) -> int:
    try:
        text, _ = ledger_at(root, f"refs/remotes/origin/{L.N.default_branch(root)}", a.ledger, a.archive)
    except L.LedgerUnread as e:   # its prefixes are not known, so neither is whether the id is one of its
        print(f"ledger_next_id: refused — {e}", file=sys.stderr)
        return 2
    return show(root, a.claimed, a.by, a.json, I.names(text))


def _print_take(rc: int, res: dict, prefix: str) -> None:
    """A take's ids on stdout, and what to do with them, or why there are none, on stderr."""
    for n in res["ids"]:
        print(tid(n, prefix))
    said = []
    if res.get("id_take"):
        said.append(f"write `**Id take:** {res['id_take']}` in each entry's header (cadence.md §2.10.3)")
    elif res["reserved"]:
        said.append("this take carries no nonce, so no **Id take:** can name it and the gate will "
                    "fail the entry — take a new id (cadence.md §2.10.3)")
    said += res["warnings"]
    if res["unread"]:
        said.append("open PRs not read: " + ", ".join(res["unread"]))
    if rc == 3:
        said.append(f"NOT reserved — {res['why']}; once that is cured, reserve it with --claim (cadence.md §2.10.1)")
    elif rc == 2:
        said.append(f"refused — {res['why']}")
    for line in said:
        print(f"ledger_next_id: {line}", file=sys.stderr)


def _take_cmd(root: Path, a: argparse.Namespace) -> int:
    try:
        rc, res = take(root, a)
    except (L.N.FormatTooNew, L.LedgerUnread) as e:   # main's ledger: no id can be judged free (TD-133, TD-489)
        rc, res = 2, {"ids": [], "reserved": False, "taken_by": None, "id_take": None, "why": f"not read — {e}", "unread": [], "warnings": []}
    prefix = res.pop("prefix", I.TD)
    if rc == 2:
        res["ids"] = []
    res["warnings"] = list(dict.fromkeys(res["warnings"]))   # a retried pass repeats its warnings
    if a.json:
        print(json.dumps({**res, "ids": [tid(n, prefix) for n in res["ids"]]}, indent=1))
    else:
        _print_take(rc, res, prefix)
    if rc != 2 and a.claim is None and res["ids"] and asks_outcomes(root):
        print(FILING_QUESTION, file=sys.stderr)
    return rc


def main(argv: list[str] | None = None) -> int:
    ap = _parser()
    a = ap.parse_args(argv)
    _check_options(ap, a)
    _check_numbers(ap, a)
    top = git(Path.cwd(), "rev-parse", "--show-toplevel")
    if top.returncode != 0 or not top.stdout.strip():
        print("ledger_next_id: not inside a git work tree", file=sys.stderr)
        return 2
    root = Path(top.stdout.strip())
    if a.without_take:
        return _without_take_cmd(root, a)
    return _show_cmd(root, a) if a.show is not None else _take_cmd(root, a)


if __name__ == "__main__":
    sys.exit(main())
