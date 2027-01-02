#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/ledger.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""What in the TD ledger may be picked now, and what is blocked on what (TD-064).

    ledger.py --pickable [--ledger PATH] [--archive PATH] [--json]
    ledger.py --summary | --split
    ledger.py fmt [TD-n …] [--check]  |  migrate-body [TD-n …] [--check] [--moved-from [COMMIT]]
    ledger.py new --title T --priority P --why FILE|- [--ask FILE|- [--context FILE|-]] [--answers A] [--lifts L] [--fix FILE|-] [--done-when FILE|-] [--type …] [--id TD-n] …
    ledger.py set TD-n --FIELD VALUE … [--title T] [--ask FILE|-] [--context FILE|-] [--answers A] [--lifts L]  |  note TD-n "words"  |  edit TD-n --section NAME --from FILE|- | --remove
    ledger.py archive TD-n --why "…" [--what-was-done FILE|-] [--pr N] [--pointer "…"] [--as-is] [--superseded-by TD-n | --dropped]  |  reopen TD-n --why "…"
    ledger.py lift TD-n --gate "event (<name>)"|"until D" --by HOST [--evidence E]   (a host's lift, TD-219)
    ledger.py ask | step | answer | applied | found TD-n …  |  take-board …   (a repo at Ledgerboard: 4, TD-394)
    ledger.py prefix NAME   (SL: the repo's own name for its entries, SL-042 in place of TD-042, cadence.md §2.2)

``TD-n`` in this help is an entry's id whatever its prefix: in a repo with a name of its own an id is typed in either
form and any case, found by its number, and written as its entry spells it (TD-358).

An entry may carry one optional field after **Status:** (cadence.md §2.4):

    **Blocked by:** TD-047, TD-042
    **Blocked by:** TD-047, decision (person)

Comma-separated items: entry IDs, ``decision (<who>)`` (whose words are the body's **Ask:**; the old
pointer form, ``decision (<who>) — …``, is gone at ledgerboard v3.0), ``until YYYY-MM-DD`` and
``event (<name>)``. An ID may name another repo's entry
(TD-071), ``<repo>#TD-NNN`` — ``<repo>`` a roster path's basename, or ``owner/name`` (its origin)
when basenames collide:

    **Blocked by:** agent-cadence#TD-036, TD-120

It resolves through this machine's roster (cadence.md §9, ``$AGENT_CADENCE_REG_DIR`` honoured) to
that clone's ledger and archive, read from its ``origin/<default>`` when the ref exists, else its
working tree; it lifts as a local blocker does. Anything it cannot resolve keeps the block. **Pickable is derived, never written:** an entry is pickable when
every entry it is blocked by is archived ``Resolved`` (or ``Superseded`` by one that ends ``Resolved``; a
``Dropped`` one holds), it names no decision and no event, any ``until`` date has come (the UTC day), and no
open entry is ``Part of`` it (cadence.md §2.4.3).
So archiving a blocker makes its dependents pickable with no further edit. A written
``**Pickable:**`` line is only a field: it never overrides the derived one, and a disagreement is flagged.

An entry may also carry ``**Type:** debt | feature`` (cadence.md §2.11); no field reads as debt.
Within one Priority, debt is picked before features.

``--pickable`` prints the pick order — the rank (ledgerboard SPEC *The rank*, TD-119): entries fall into
cards (joined by Blocked by or Part of), cards go by key, and within a card an entry follows what it is blocked by
and its parts. An
entry's key is its line in the rank file beside the ledger (``docs/ledger/rank.yml``, or
a one-file ledger's ``docs/technical_debt_rank.yml``) when it has one, else Priority (High, Medium, Low, then anything else),
then Type (debt before feature), then id; a card's key is its best lined key, else its best one,
so a card the person placed keeps its place — then
the blocked entries with their blockers, then flags: a rank file line it cannot read, a blocker that names no
entry in the ledger or the archive, an item the field cannot read, a Type it does not know
(read as debt), and a block whose
blockers are all archived ``Resolved`` (pickable now; the field can go). Which entries a given picker
also excludes (a sibling's lease, a brief's own rules) is the picker's business, not this.
``--list`` prints every entry the filters keep, in the same order; ``--where`` terms are ANDed,
match the first word case-insensitively, and ``FIELD=`` keeps an entry without the field.
``type`` and ``priority`` match the derived value (no Type is debt). ``--counts`` counts per value.
What to *do* with a field (lanes, routing) is the orchestrator's, never this script's.

``--check`` prints only the flags and exits 1 when an error stands (TD-073) — every ⚠: an unknown
Type, a value outside a declared vocabulary (a declared Ask takes any words), a Blocked by item it cannot read or resolve, a
``Fields:`` line it cannot read. ℹ lines stay information. ``--check --since REF`` judges an edit,
not the ledger: an entry counts only when its header block differs from the one at REF (or is new),
and a ``Fields:`` flag only when the declaration changed, so a ledger that was never clean passes
and the edit that adds one more bad field does not. On a counted entry two more things are errors:
a written Pickable that disagrees with the derived one, and — when the ledger declares vocabularies
at all — a header field that is neither the cadence's nor declared. Standing flags are counted, not
printed. The ids the edit adds (in the ledger or archive, in neither at REF) are judged against the
counter's takes on origin, as the cadence check's ``ledger`` row judges them (TD-145, cadence.md §2.10.2):
ledgerboard's ``judge_takes()`` through ``ledger_next_id.judge()`` (TD-188): an id no take gave, an entry
with no ``**Id take:**``, and one that is another id's take's nonce or no take's are errors (``Taken by``,
retired, is not read); an id older than the counter and a counter origin did not give are ℹ lines. ``--json``: ``{"flags": [{"level": error|info, "id", "field", "kind", "text", "standing"}],
"errors": N}`` — key on ``kind`` and ``field``, never on the sentence. Kinds: fields-decl, below-header,
type, vocabulary, blocked-item, cross-repo, blocked-unknown, blockers-archived, pickable-disagrees,
undeclared-field, rank (a rank file line), prose-wait (TD-166: a header field that names an id after *waits on/for* or *blocked by*
while its Blocked by does not), no-ask (TD-122: an entry waiting on the person — Owner: person or a
decision holder's name, decision (<who>), an **Answers:** line — with no **Ask:** line in its body), no-gate (TD-264: an
open entry with an **Ask:** or an Owner who is the person, and no ``decision (<who>)`` in its Blocked by — an error
with ``--since`` (standing where REF flagged it or carried a decision), ℹ without, refused by ``new`` and ``set``), and the ids' id-untaken, id-take, id-before-counter,
id-no-take, id-by-unhashed, id-counter; with ``--since``, archive-loss (an id archived at REF that is now in
neither the ledger nor the archive, TD-179), archive-reopened (ℹ: one back in the ledger), open-loss (TD-499: an
entry open at REF that is now in neither, and that no entry new since has the title of) and, in a v2
ledger, not-canonical (TD-201: an entry file that differs from the merge-base's, or is new, and is not in
ledgerboard's canonical form — it names ``ledger.py fmt TD-n``, or the hand fix for one ``canonical()`` refuses), and left-behind (TD-457: the ledger declares
a newer format than at REF, and a repo on this machine's roster waits on it with a pin that does not read that format,
cadence.md §2.12.7). ``check_cadence.py``'s ``ledger`` row runs the same field check on a PR's ledger edit.

``--summary`` prints the summary table a v2 ledger does not store (TD-160): one row per entry in
pick order, its state derived (pickable, or what blocks it). ``--split`` migrates a v1 ledger to v2:
ledgerboard's ``split()`` writes ``docs/ledger/`` (``README.md``, one ``TD-NNN.md`` per entry,
``archive/``) beside the ledger, moves the rank file to ``docs/ledger/rank.yml``, and removes the two v1
files — refused, with nothing written, when ``docs/ledger/`` exists or the round trip would not hold.
Its links are rewritten for their new place (TD-176), entry anchors into the v1 files pointed at the
entries' files there and in the repo's other Markdown, and the archive's summary kept frozen (TD-185).
Commit the result as its own PR.

``fmt`` (TD-197) writes each entry of a v2 ledger — the ones named, else every one in the ledger and
its archive — in ledgerboard's canonical form (``canonical()``, SPEC *Ledger entries and their edits*):
the heading, the header block in its field order, the body byte for byte, LF line endings. An entry
``canonical()`` refuses is named with its hand fix and left alone. ``--check`` prints the entries that
would change and writes nothing. Exit 1 when an entry was refused, or under ``--check`` would change;
2 for a v1 ledger (split first), no ledger at all, an id in neither directory, or a ledger ``v2_problems()`` faults.

``migrate-body`` (TD-283) is ``fmt``'s twin over ledgerboard's ``plan_migrate_body()`` (v3.3, its TD-133): each
entry's body leads respelled so ``--check`` flags none of ``lead-form``, ``glued-lead`` or ``field-lines``
(``fence-open`` it does not rewrite: that is a hand fix). The same scope, ``--check`` and exits. Run it on a
repo's ledger, as its own PR, before the repo takes ledgerboard v4.0 or later, which reads a body strictly (cadence.md §2.12.5).

``new`` (TD-198) files one entry in a v2 ledger: ``docs/ledger/TD-NNN.md`` from ledgerboard's writer,
``plan_new()`` (TD-188), so canonical by construction — a flag per header field (``--priority``, ``--type``,
``--added`` (default today), ``--owner``, ``--kind``, ``--status`` (default Open), ``--blocked-by``,
``--part-of``, ``--location``; ``--field NAME=VALUE`` for a repo's own) and ``--why``, ``--fix``,
``--done-when`` each from a file or ``-`` for stdin. The id is a take from the counter
(``ledger_next_id.py``, ``--by`` passed through) and ``Id take`` its nonce; ``--id TD-n`` files under an
id already taken (written at §2.2's width, ``TD-3`` as ``TD-003``), ``Id take`` that take's nonce (a take
with none, made before the counter wrote one, is refused as the gate fails it) — judged as
the gate judges it, so in a repo whose counter has no take yet an id nobody took is not caught. It refuses the write on every flag the entry brings
that ``--check --since origin/<default>`` counts as an error (``cross-repo`` always a note), on a wait written in
prose (``prose-wait``), and on a ``<repo>#TD-n`` blocker whose roster repo was read and has no such entry
and no open PR there that adds it (TD-246: one that does is written, with a note naming the PR) —
all judged once before the take, under ``--id``'s id or, with none or one the ledger holds, a provisional one (TD-350), so a refusal spends no id, then again with the
id flags. Every one of those checks runs before the first refusal ends the run, so one run names every problem it
can read (TD-313); ledgerboard's own writer still stops at its first. ``--field "Id take=…"`` is refused: ``new`` writes it.
It prints the path and commits nothing. Exit 0 written; 1 refused; 2 a usage error, a v1 ledger (split first), no ledger at all, or no id taken (exit 3's unreserved id is printed with the ``--claim`` to run).

``set``, ``note`` and ``edit`` (TD-199) change one open entry through ledgerboard's writer (``plan_edit()``),
in canonical form: ``set`` takes ``new``'s field flags (an empty value removes the field, and ``--location``
takes no other: Location is a section, ``edit``'s), ``note`` appends
a dated line to the Log, ``edit`` replaces one section (or adds it where SPEC puts it). Each refuses
as ``new`` does — a flag the edit brings that the gate fails, a prose wait on the entry, a ``<repo>#TD-n``
blocker ``set`` adds whose roster repo lacks it, every refusal in one run (TD-313) — and an entry
``canonical()`` refuses, with its hand fix; an archived entry is not edited. A ``set`` whose Blocked by drops a ``decision (<person>)`` is that person's
lift (TD-218, ``_set_lift``): it takes ``--by <person>`` (and ``--answer``, default ``Go``), is refused from
any session but a person's own (``agent_sessions.person_session_refusal()``), logs ``gate lifted`` through
ledgerboard's ``lift_gate()``, and answers the covering board item (``board.py decide --board-only``) — or
logs why it could not; ``--why`` swaps the decision for another person's (a reassign) and ``--override WHY``
drops it with anyone's ``--by``, each with the board notices it owes (``_set_moved``) — on another roster repo's
board by a PR opened there and left for its review, its URL printed (TD-226). Exit 0 written; 1
refused; 2 a usage error, an unknown id, a v1 ledger, or no ledger at all; 4 a write failed.

``archive`` and ``reopen`` (TD-200) move one entry between the ledger and ``archive/``: ``edit_entry()``'s
archived or reopened form, ``relink()`` for the other directory, then ``git mv`` (a rename for a file git
does not track), the move and its edit staged. ``archive --what-was-done FILE|-`` writes the entry's *What was done*
section (cadence.md §2.8) and the Log line *what was done written* in the same write (TD-431), as ``found``'s does for a last
step (TD-548); beside ``--superseded-by`` it is for an entry part of which was built (TD-521).
A parent with an open part is refused; a link to the moved file from another file is named, never rewritten. ``renumber TD-old [TD-new]`` takes the new id from
the counter (``TD-new``: one a take gave, else ``--claim``ed) and writes through ledgerboard's ``plan_renumber()``
(TD-188): it moves the file, writes the take's nonce as ``Id take``, rewrites every Blocked by, Part of and
Log ``while`` naming it, its rank line and the ledger's links to it, and lists the references in prose — here,
and as ``<repo>#TD-old`` in the roster's other repos — for the session to judge; an archived entry is not
renumbered (exit 2), and a file ``canonical()`` refuses stops it before any take. Each refuses as ``new`` does, and
commits nothing.

**A moved repo** (TD-394) is one whose ledger declares ``Ledgerboard: 4``: what needs the person is on one ledger entry,
and the board holds notes alone. ``ask``, ``step``, ``answer``, ``applied`` and ``found`` write it, answer it and end it, and
``take-board`` moves a board's items over; each is ``ledger_person.py``'s, whose docstring says more, and each is refused,
naming the move, in a repo that has not moved. ``new`` there takes ``--question``, ``--step`` or ``--last-step`` with the entry,
and ``--unnumbered``. A question and an answer have one writer each there, so these are refused and name it: ``new`` with
``--ask``, ``--answers``, ``--lifts`` or a gate in ``--blocked-by``; ``set`` with those, with ``--context``, ``--by``, ``--answer``,
``--why`` or ``--override``, or a ``--blocked-by`` that adds or drops a person's gate; and ``edit`` on a section of what the
person is asked. ``set --due`` gives such a gate its day. ``archive`` is refused there over a person's gate whose answer
nobody has given, and gates the live checks that waited on the entry until the build is live (its ``Live ref:`` line).

``prefix NAME`` (TD-358) writes the ``Prefix:`` line of the ledger's README, and nothing else. It is refused (exit 1)
while the ledger here or at ``origin/<default>`` declares less than ``Ledgerboard: 4``, and it never changes that
version: the move is a pull request of its own, merged first. It warns, and writes, when another repo on the roster has
the name, and when one whose open entries wait on this repo's pins an agent-cadence that cannot read the new form.

The ledger is a v1 file or a v2 directory (ledgerboard SPEC *The ledger as a directory*, TD-160), and
every read goes through ledgerboard's ``load()``: here with the file system, at a revision (``--since``,
a roster repo's ``origin/<default>``) with ``git_io()`` — one ``ls-tree``, one ``cat-file --batch`` per
directory. A v2 ledger that ``v2_problems()`` faults is not read (exit 2). Defaults: ``docs/ledger/``
when that directory exists, else ``docs/technical_debt.md`` and ``docs/technical_debt_archive.md``, at
the top of the git work tree the command runs in; ``--archive`` applies to a v1 ledger only. Read-only but
for ``--split`` and the writers ``fmt``, ``new`` and ``renumber`` (which also take from the counter), ``set``, ``note``, ``edit``, ``archive``, ``reopen``, and offline except where ``--check --since``'s edit
adds an id: then it asks origin for the counter (``git ls-remote``, and a fetch of its tracking ref). Exit 0 (``--check``: 1 on an error);
2 when the ledger, or ``--since``'s ref or a file of the ledger there, cannot be read (nor does a writer write where
git cannot read its base's, TD-489) or the arguments are unusable, or the
ledger or archive declares a newer major of the format than the ``ledgerboard`` package reads
(``Ledgerboard: N``, TD-133) — then nothing was read. A cross-repo blocker whose ledger declares
one stays blocked, and says why; so does one in a repo this machine does not have. ``--check`` notes that either
was not checked, which is no error (TD-421, TD-455), and says the same of a superseded blocker whose chain ends at
one (TD-458). A detector,
never a gate (cadence.md §7): ``--check`` is what lets a caller choose to gate on it.

``--pickable``, ``--list``, ``--counts``, ``--fields`` and ``--summary`` are ledgerboard's reports
(``ledgerboard.ledger``'s ``run_report``, TD-216): this script finds the ledger and resolves the
``<repo>#TD-n`` ids the package names (its exit 3, ``needs:``) through the roster, as its ``--resolved``
file, until none is needed. Their ``--json`` is one line. ``--check`` stays this script's: its ``--since``
reads a git ref, and it adds the prose-wait, Ask, archive-loss, open-loss, canonical-form and id flags to the package's.
The reports, ``fmt``, ``set``, ``note``, ``edit``, ``archive``, ``reopen``, ``new`` and ``renumber`` (TD-188) exit by the
package's table: 0 ok, 1 refused, 2 usage or unreadable, 3 needs (an id the run could not resolve, or an archive's
cross-repo successor), 4 a write failed, every file restored. ``--check`` exits 1 when an error flag stands.

WHAT CADENCE.MD §2 LEAVES TO THIS HELP
A Blocked by item (§2.4.1, §2.4.2). The old decision form, ``decision (<who>) — …``, is an error and keeps the
block. An entry archived with a Status word ledgerboard does not know keeps it too, and so does a Superseded chain
that does not end in Resolved. ``new`` and ``set`` ask the other repo's forge, 30 s in all, whether
an open PR adds an entry its clone lacks; a forge they cannot read refuses the block.
Part of (§2.4.5). ``--check`` flags as errors one that names another repo's entry, a non-id or a second parent (no
parent is then read) and one that names no entry. One that names an archived entry is an ℹ. A cycle of Blocked by and
Part of edges (a parent waits on its part), and a parent whose Blocked by still names its own part or a part's part,
are ℹ on a standing ledger and errors on an entry the edit changed.
An Ask (§2.3.2). One that runs past its line is flagged ``field-lines`` and refused by the writers. Answers the gate
sweep could not offer are refused as ``answers-unusable``, an ℹ on a standing entry (§2.3.3). A decision with no Ask
is ``ask-missing``, and an Ask with no decision ``decision-missing``.
A wait on a person (§2.14.2). The base's entry is found by its number, not its spelling, so a rename that only pads
ids (TD-12 to TD-012) leaves a standing ``no-gate``, ``no-ask`` or ``prose-wait`` standing; ledgerboard's own flags,
``decision-missing`` and ``ask-missing`` among them, match by spelling.
A recorded answer (§2.4.8). The item's Context names the entry bare, or with the gate, or names its ``Part of``
parent and lists the entry in ``Parts:``. The board's date is the local day and the Log's the UTC day, so on a
machine west of UTC an answer dated the day before the ``gate added`` line counts too, unless the Log lifts or
reassigns that gate on the answer's day or later. The lift's Log line is followed by a note naming the answer.
The Log (§2.3, §2.14.3). ``set`` writes ``gate added`` for a gate it adds. ``new`` writes neither that line nor
``filed by`` yet, so the age of a gate it files counts from the Log's first line, else ``Added``.
The canonical form (§2.12.3): the heading, one blank line, the header block in the order Priority, Type, Added,
Owner, Kind, Status, Id take, Blocked by, Part of and then any other field in the file's order, one blank line, the
body as written; LF line endings and one trailing newline.
The archived form (§2.8). With no PR the parenthesis is left out of the ``**Resolved:**`` line, which is the body's only
one. Each relative link in the entry gains one ``../``, and ``reopen`` takes it off. ``archive-loss`` is judged on an
edit that touches the archive alone too, and ``--split``'s move loses nothing.
The body (§2.12.5). ``--check`` flags as ℹ ``lead-form`` (a lead not spelled ``**Name:**``), ``glued-lead`` (no blank
line above it), ``field-lines`` and ``fence-open`` (a code fence that never closes). ``migrate-body`` joins an Ask's
first paragraph to its lead's line and moves its later ones under a ``**Context:**`` lead.
``--split`` (§2.12.8) leaves a link that resolved nowhere before. A link into the v1 files is pointed at the entry's
file when its anchor is an entry heading's (``#td-21-…``, or a bare one inside the ledger), at the directory when it
has no anchor, and warned of otherwise. The archive's ``## Summary`` table is kept, frozen, as
``docs/ledger/archive/summary-at-split.md``; any other section that is not an entry refuses the split. The seed
preamble's v1 sentences are rewritten when the repo kept them word for word, and each other README line that names
the summary table or a v1 file is warned of.
"""

from __future__ import annotations

import argparse
import contextlib
import functools
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys
import tempfile
from collections import Counter
from collections.abc import Callable, Mapping, Sequence
from datetime import date, datetime, timedelta, timezone
from io import StringIO
from pathlib import Path, PurePosixPath
from typing import NamedTuple, NoReturn

sys.path.insert(0, str(Path(__file__).resolve().parent))
import entry_id as I  # sibling SYNC script: the form of an entry's id (TD-358)
import ledgerboard as LB  # sibling SYNC file: the ledger format, defined once (ShiftLead/ledgerboard)
import nudge_user_attention as N  # sibling SYNC script: the roster, origin and default-branch readers (§9) — the resolver only
import person_text as PT  # sibling SYNC script: text a person reads, checked at its writer (TD-268)
from ledgerboard import (  # noqa: F401 # re-exported: readers and tests reach them as ledger.<name>
    BLOCKED_RE,
    CADENCE_FIELDS,
    COMMENT_RE,
    EDIT_ERRORS,
    FIELD_RE,
    FIELDS_DECL_RE,
    HEADING_RE,
    ID_ITEM_RE,
    PRIORITIES,
    PRIORITY_RE,
    ROW_RE,
    SECTION_RE,
    TYPE_RE,
    TYPES,
    WORD_RE,
    XREPO_ITEM_RE,
    _num,
    declared,
    entries,
    field_key,
    first_word,
    header_block,
    parse_blocked,
)
from ledgerboard import heading_nums as _heading_nums
from ledgerboard import (
    ledger as LBL,  # the package's ledger writer (v2.4): every write goes through it (TD-216)
)

LEDGER_REL, ARCHIVE_REL = "docs/technical_debt.md", "docs/technical_debt_archive.md"
LEDGER_DIR_REL = "docs/ledger"  # a v2 ledger (TD-160): one TD-NNN.md per entry, read through LB.load()
ALIASES = ("type", "owner", "kind")  # --type X is --where type=X, and so on
NEEDS_ID_RE = re.compile(rf"[\w.-]+(?:/[\w.-]+)*#{I.ID}")   # an id run_report names after needs: (TD-216)
RESOLVED_RE = re.compile(r"^\*\*Resolved:\*\*\s*(\d{4}-\d{2}-\d{2})", re.M)   # an archived entry's date (TD-152)


GIT_TIMEOUT = float(os.environ.get("LEDGER_GIT_TIMEOUT", "10"))  # s per git call into another clone; tests shorten it


def _git(root: Path, *args: str, errors: str = "replace") -> str | None:
    """stdout of one git call in another clone, or None on any failure — a timeout included, so one
    hung roster repo leaves its items unresolved (blocked, flagged) instead of failing the run.
    ``errors``: how a byte that is no UTF-8 is read; ``surrogateescape`` keeps it, for a name given back to git."""
    try:
        r = subprocess.run(["git", "-C", str(root), *args], capture_output=True, timeout=GIT_TIMEOUT, check=False)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r.stdout.decode("utf-8", errors=errors) if r.returncode == 0 else None


def fs_io() -> tuple[LB.Ls, LB.Read]:
    """(ls, read) over the file system, as ``LB.load()`` and ``LB.load_board()`` take them: an ``ls`` lists a
    subdirectory with ``/`` (ledgerboard v3.0, TD-092's D6), so a v3 board's ``archive/`` is read."""
    def ls(path: str) -> list[str] | None:
        p = Path(path)
        return sorted(x.name + "/" if x.is_dir() else x.name for x in p.iterdir()) if p.is_dir() else None

    def read(path: str) -> str | None:
        try:
            return Path(path).read_text(encoding="utf-8", errors="replace")
        except OSError:
            return None
    return ls, read


def _read_once(io: tuple[LB.Ls, LB.Read]) -> tuple[LB.Ls, LB.Read]:
    """``io`` with each file read once: for readers that follow each other with no write between them (TD-353)."""
    kept: dict[str, str | None] = {}

    def read(path: str) -> str | None:
        if path not in kept:
            kept[path] = io[1](path)
        return kept[path]
    return io[0], read


def _blob_texts(root: Path, oids: list[str]) -> list[str | None] | None:
    """The text of each blob, in order, by one ``git cat-file --batch``: None for one the clone does not have. The list
    ends early at an object git stops on, a damaged one; None when git does not run or does not end in time."""
    try:
        data = subprocess.run(["git", "-C", str(root), "cat-file", "--batch"], capture_output=True,
                              input="".join(f"{x}\n" for x in oids).encode(), timeout=GIT_TIMEOUT, check=False).stdout
    except (OSError, subprocess.TimeoutExpired):
        return None
    out: list[str | None] = []
    at = 0
    for _ in oids:
        nl = data.find(b"\n", at)
        head = data[at:nl].split() if nl >= 0 else []
        if head[1:] == [b"missing"]:
            out.append(None)
            at = nl + 1
            continue
        end = nl + 1 + int(head[2]) if len(head) == 3 and head[1] == b"blob" else len(data)
        if end >= len(data):   # no answer, or one cut short: a whole one has a newline after it
            break
        out.append(data[nl + 1:end].decode("utf-8", errors="replace").replace("\r\n", "\n").replace("\r", "\n"))
        at = end + 1
    return out


def _read_beside(root: Path, blobs: Mapping[str, str], cache: dict[str, str | None], path: str) -> None:
    """Fill ``cache`` with the text of ``path``, one of ``blobs`` (path to git's id), and of the files beside it; None for
    one git cannot give."""
    d = path.rpartition("/")[0]
    want = [p for p in blobs if p.rpartition("/")[0] == d and p not in cache]
    while path not in cache:   # git stops at a damaged object: that one is unreadable, and those after it are asked again
        got = _blob_texts(root, [blobs[p] for p in want])
        if got is None:   # git did not answer: none of them is read, and none is waited for again
            cache.update(dict.fromkeys(want))
            break
        cache.update(zip(want, got, strict=False))
        if len(got) < len(want):
            cache[want[len(got)]] = None
        want = want[len(got) + 1:]


def git_io(root: Path, ref: str, under: str = "") -> tuple[LB.Ls, LB.Read] | None:
    """(ls, read) over the tree at ``ref`` in ``root`` (paths relative to its top), or None when the
    tree cannot be listed: one ``git ls-tree`` of ``under``, and a read fetches every blob of the read
    file's directory in one ``git cat-file --batch``. Newlines read as ``read_text()`` gives them. A name that is
    not UTF-8 keeps its bytes, as ``fs_io()`` and check_cadence.py's listings have it (TD-555)."""
    out = _git(root, "ls-tree", "-r", "-z", "--full-tree", ref, *([under] if under else []), errors="surrogateescape")
    if out is None:
        return None
    blobs: dict[str, str] = {}
    for rec in out.split("\0"):
        meta, tab, path = rec.partition("\t")
        if tab and meta.split()[1:2] == ["blob"]:
            blobs[path] = meta.split()[2]
    cache: dict[str, str | None] = {}

    def ls(path: str) -> list[str] | None:   # a subdirectory with `/` (ledgerboard v3.0, TD-092's D6)
        path = path.rstrip("/")
        pre = f"{path}/" if path else ""
        if path in blobs or not any(p.startswith(pre) for p in blobs):
            return None
        return sorted({p[len(pre):].split("/", 1)[0] + ("/" if "/" in p[len(pre):] else "")
                       for p in blobs if p.startswith(pre)})

    def read(path: str) -> str | None:
        if path not in blobs:
            return None
        if path not in cache:
            _read_beside(root, blobs, cache, path)
        return cache.get(path)
    return ls, read


def read_pair(ledger: str, archive: str | None, io: tuple[LB.Ls, LB.Read]) -> tuple[str | None, str]:
    """(ledger text, archive text) of a v1 file (its archive ``archive``, else the one beside it) or a
    v2 directory, through ``io``; the ledger's text is None when there is no ledger at all."""
    ls, read = io
    if ls(ledger) is not None:
        return LB.load(ledger, ls, read)
    text = read(ledger)
    return text, (read(archive or LB.archive_path(ledger)) or "") if text is not None else ""


def ledger_at(root: Path, io: tuple[LB.Ls, LB.Read]) -> str:
    """The ledger of the repo ``io`` reads, relative to its top: ``docs/ledger/`` when it is a directory, else v1's file."""
    return LEDGER_DIR_REL if io[0](LEDGER_DIR_REL) is not None else LEDGER_REL


def _listed(path: str, io: tuple[LB.Ls, LB.Read]) -> bool:
    """Whether the tree ``io`` reads lists a file at ``path``, by its directory's listing alone."""
    parent, _, name = path.rpartition("/")
    return name in (io[0](parent) or [])


def lost_files(ledger: str, archive: str | None, io: tuple[LB.Ls, LB.Read]) -> list[str]:
    """The files of the ledger ``read_pair()`` reads that the tree ``io`` reads lists and cannot give: each reads there
    as a file that is not there, so a caller that must tell the two apart asks here first (TD-479). The gate sweep has its
    own (``gate_sweep.ledger_texts()``), over every file of these directories, and the writers' base another
    (``_Writer.lb_ledgers()``, which reads ``rank.yml`` too): a folder added here is added in both."""
    ls, read = io
    if ls(ledger) is None:
        paths = [p for p in (ledger, archive or LB.archive_path(ledger)) if _listed(p, io)]
    else:
        dirs = (ledger, f"{ledger}/{LB.LEDGER_ARCHIVE}", f"{ledger}/{LB.UNNUMBERED_DIR}")
        paths = [f"{d}/{n}" for d in dirs for n in ls(d) or [] if n.endswith(".md")]
    return [p for p in paths if read(p) is None]


class LedgerUnread(ValueError):
    """A commit's ledger that git cannot list, or a file of it git lists and cannot read: never a ledger that is not there."""


def has_ref(root: Path, ref: str) -> bool:
    """Whether ``root`` has ``ref``, its commit readable or not: one that is there and lost is no ref that was never fetched."""
    return _git(root, "rev-parse", "--verify", "-q", ref) is not None


def why_lost(ledger: str, archive: str | None, io: tuple[LB.Ls, LB.Read], ref: str | None) -> str:
    """What every reader of a ledger at ``ref`` (None: the working tree) says of its ``lost_files()``, or "" where there
    are none."""
    lost = lost_files(ledger, archive, io)
    if not lost:
        return ""
    where = f"git cannot read {lost[0]} at {ref}" if ref else f"cannot read {lost[0]} in the working tree"
    return where + (f" (+{len(lost) - 1} more)" if lost[1:] else "")


def layout_at(rel: str, arel: str | None, io: tuple[LB.Ls, LB.Read]) -> tuple[str, str | None]:
    """(ledger, archive) as the tree ``io`` reads holds them: ``rel`` and ``arel`` when ``rel`` is there,
    else the other layout's beside it — a split came between (TD-160): a v1 file's ``ledger/``
    directory (its archive inside it, so None), or a directory's v1 file and archive. A file is there when the
    tree lists it, readable or not (TD-479)."""
    if io[0](rel) is not None or _listed(rel, io):
        return rel, arel
    here = PurePosixPath(rel).parent
    if rel.endswith(".md"):
        return (here / PurePosixPath(LEDGER_DIR_REL).name).as_posix(), None
    led, arch = ((here / PurePosixPath(n).name).as_posix() for n in (LEDGER_REL, ARCHIVE_REL))
    return led, arch


def v2_unread(ledger: str, io: tuple[LB.Ls, LB.Read]) -> str:
    """Why a v2 ledger may not be read as its files say (``LB.v2_problems()``), or "" (a v1 file: always "")."""
    return "; ".join(LB.v2_problems(ledger, *io))


def not_v2(ledger: Path) -> str:
    """Why a command that needs a v2 directory cannot use ``ledger``, which is not one: a v1 ledger there or
    beside it, to split first, or no ledger at all (TD-345) — then also whether git finds a work tree there,
    since ``_toplevel()`` falls back to the current directory without saying so."""
    v1 = ledger.with_name(Path(LEDGER_REL).name)
    if ledger.is_file() or v1.is_file():
        return f"{ledger} is not a v2 directory — a v1 ledger: `ledger.py --split` first (cadence.md §2.12.9)"
    where = f"{ledger} does not exist" if ledger == v1 else f"neither {ledger} nor {v1} exists"
    here = next((p for p in ledger.parents if p.is_dir()), Path())
    if _git(here, "rev-parse", "--show-toplevel") is None:
        where += f", and git finds no work tree at {here}"
    return f"no ledger found — {where}"


def _resolved_dates(arch: str | None) -> dict[int, str]:
    """Each archived entry's ``**Resolved:** YYYY-MM-DD`` date (TD-152), its body found as ledgerboard
    finds one (``HEADING_RE`` to the next ``SECTION_RE``); an entry with no such line is left out."""
    text = LB.COMMENT_RE.sub("", arch or "")
    out: dict[int, str] = {}
    for m in LB.HEADING_RE.finditer(text):
        nxt = LB.SECTION_RE.search(text, m.end())
        d = RESOLVED_RE.search(text, m.end(), nxt.start() if nxt else len(text))
        if d:
            out.setdefault(_num(m.group(1)), d.group(1))
    return out


def _archived_statuses(arch: str | None) -> dict[int, dict]:
    """Each archived entry's ``{status, successor}`` by number (TD-312): its Status as written, and the id after
    ``by`` in a Superseded one as ledgerboard's ``_archived_status()`` reads it (bare when in its own repo), so the
    ``Resolve`` answer carries what ledgerboard's ``_chain()`` reads in place of a closed-and-done archived."""
    succ = LB._archived_status(arch or "")
    out: dict[int, dict] = {}
    for e in LB.entries(arch or ""):
        n = _num(e["id"])
        out.setdefault(n, {"status": e["fields"].get("status") or "",
                           "successor": succ[n]["successor"] if n in succ else None})
    return out


class Roster:
    """Resolves ``<repo>#TD-NNN`` through this machine's roster; each repo is read once, and only when asked."""

    def __init__(self) -> None:
        self._roots: list[Path] | None = None
        self._no_file = False   # no roster file at all; set with _roots
        self._paths: dict[Path, tuple[str, str]] | None = None
        self._read: dict[Path, dict] = {}
        # each item resolve() could not look up for a cause that is not the ledger's -> why, as check()'s note says it:
        # no clone of its repo here (TD-421), or its ledger in a newer major than this one reads (TD-455)
        self.unchecked: dict[str, str] = {}
        # The one object to hand ledgerboard: its one_run() shares a judgement only between calls given the same
        # resolver object, and each `roster.resolve` is a new bound method (TD-353).
        self.resolver: LB.Resolve = self.resolve

    def _hits(self, repo: str) -> list[Path]:
        """The roster clones a ``<repo>`` names: none, one, or more where it is ambiguous."""
        if self._roots is None:
            reg = N.read_registry()
            self._roots, self._no_file = reg or [], reg is None
        if "/" in repo:   # an origin path: ledgerboard's origin_path(), an exact match before a suffix one (TD-217)
            want = repo.lower()
            if self._paths is None:   # each clone's origin read once: (its origin_key, its origin_path)
                urls = {r: (_git(r, "remote", "get-url", "origin") or "").strip() for r in self._roots}
                self._paths = {r: (LB.origin_key(u) or "", LB.origin_path(u) or "") for r, u in urls.items()}
            paths = self._paths
            return [r for r, (_, p) in paths.items() if p == want] or \
                [r for r, (_, p) in paths.items() if p.endswith("/" + want)] or \
                [r for r, (k, _) in paths.items() if k == want]   # host/owner/name, as the old URL suffix matched
        return [r for r in self._roots if r.name.lower() == repo.lower()]

    def _find(self, repo: str) -> tuple[Path | None, str]:
        hits = self._hits(repo)
        if not hits:
            return None, "no roster on this machine" if self._no_file else "not on this machine's roster"
        if len(hits) > 1:
            return None, (f"{len(hits)} roster repos are named {repo} — write owner/name")
        return hits[0], ""

    def root(self, repo: str) -> tuple[Path | None, str]:
        """(the roster clone a ``<repo>`` names, why not): an origin path matched exactly before a suffix,
        a bare name by basename — as an id's ``<repo>`` resolves (event_checks.py, TD-219)."""
        return self._find(repo)

    def _repo(self, root: Path) -> dict:
        if root not in self._read:
            branch = N.default_branch(root)
            ref = f"origin/{branch}"
            fetched = has_ref(root, ref)

            if fetched:   # a hung or failed git call: unreadable, the block stays
                listed = git_io(root, ref, "docs")
                io = listed or (lambda p: None, lambda p: None)
            else:
                fls, fread = fs_io()
                io = (lambda p: fls(str(root / p))), (lambda p: fread(str(root / p)))
            rel = ledger_at(root, io)
            arel = ARCHIVE_REL if rel == LEDGER_REL else None
            led, arch = read_pair(rel, arel, io)
            unlisted = f"git could not list {ref}" if fetched and listed is None else ""
            # whether it has a ledger, read or not: a tree git could not list may hold one (TD-457)
            there = bool(unlisted) or io[0](rel) is not None or PurePosixPath(rel).name in (io[0]("docs") or [])
            # The declared version first: a newer format's files may read as faulty to this one (TD-455). A directory
            # declares it in its README.md alone, so no text of a faulty entry file is taken for it.
            tops = {rel: led or "", ARCHIVE_REL: arch or ""} if rel == LEDGER_REL else \
                {rel: io[1](f"{rel}/{LB.LEDGER_README}") or ""}
            major = max(LB.format_major(t) for t in tops.values())
            named = None   # the text its names are read from: a lost file beside that text takes none of them away
            try:   # a ledger in a newer format is not read at all (TD-133): the block stays
                for where, text in tops.items():
                    N.checked(text, where)
                # a file that is there and lost is no file that is not there: what it held is not known (TD-503)
                newer = unlisted or why_lost(rel, arel, io, ref if fetched else None) or v2_unread(rel, io)
                named = led
            except N.FormatTooNew as e:
                newer = str(e)
            if newer:
                led, arch = None, None
            self._read[root] = {"source": ref if fetched else "working tree", "readable": led is not None, "rel": rel,
                                "there": there,
                                "prefixes": I.names(named), "text": led or "",
                                "newer": newer, "major": major, "live": _heading_nums(led), "archived": _heading_nums(arch),
                                "resolved": _resolved_dates(arch), "statuses": _archived_statuses(arch)}
        return self._read[root]

    def state(self, root: Path, tid: str, repo: str | None = None) -> dict:
        """{state: archived | open | unresolved, resolved: the archive's **Resolved:** date or None, and for an
        archived entry status (its Status as written) and successor (a Superseded one's id after ``by``, bare when
        in its own repo, else None) as ledgerboard's ``Resolve`` reads them (TD-312), source, prefixes: that ledger's
        (an id with another is unresolved and missing, whatever its number, TD-358),
        why, missing: the ledger and archive were read and neither has it (TD-153)} for ``tid`` in the ledger and archive of ``root`` (origin/<default> where fetched, else its
        working tree) — a board's own repo for a bare ``TD-NNN`` (TD-152), a roster repo for ``<repo>#``."""
        info = self._repo(root)
        out = {"state": "unresolved", "resolved": None, "source": info["source"], "why": "", "missing": False}
        n = _num(tid)
        if info["newer"]:
            out["why"] = f"{root} ({info['source']}): {info['newer']}"
        elif not info["readable"]:
            out["why"] = f"no readable {info['rel']} in {root} ({info['source']})"
        elif I.prefix(tid) not in info["prefixes"]:
            out.update(missing=True, why=f"{I.prefix(tid)} is no prefix of {repo or root.resolve().name}, which has "
                                         f"{', '.join(info['prefixes'])}")
        elif n in info["archived"]:   # its Status and successor, so a Dropped or unknown one holds (TD-312)
            out.update(state="archived", resolved=info["resolved"].get(n), **info["statuses"].get(n, {}))
        elif n in info["live"]:
            out["state"] = "open"
        else:
            out.update(missing=True,
                       why=f"{repo or root.resolve().name} has no {tid} in its ledger or archive ({info['source']})")
        return out

    def resolve(self, item: str) -> dict:
        """{item, repo, root, source, state: archived | open | unresolved, resolved, why} for one ``<repo>#TD-NNN``,
        and status and successor for an archived one (``state()``)."""
        m = XREPO_ITEM_RE.match(item)
        repo, tid = m.groups() if m else (None, None)
        out = {"item": item, "repo": repo, "root": None, "source": None, "state": "unresolved", "resolved": None,
               "why": ""}
        if repo is None or tid is None:
            out["why"] = f"{item!r} is not written as another repo's entry, `<repo>#TD-n`"
            return out
        root, why = self._find(repo)
        if root is None or not root.is_dir():   # not on this machine: a roster line whose clone is gone, too (TD-421)
            out["why"] = why or f"its clone {root} is not on this machine"
            out["absent"] = root is not None or not self._hits(repo)   # two of the name are here: the id's fault
            if out["absent"]:
                self.unchecked[item] = out["why"]
            return out
        st = self.state(root, tid, repo)
        major = self._repo(root)["major"]
        if major > LB.FORMAT_MAJOR:
            self.unchecked[item] = (f"its ledger declares Ledgerboard: {major}, newer than the {LB.FORMAT_MAJOR} this repo's "
                                    "agent-cadence reads; the cure is an `agent-cadence bump` in this repo (cadence.md §2.12.7)")
        out.update(root=str(root), source=st["source"], state=st["state"], why=st["why"], resolved=st["resolved"])
        out.update({k: st[k] for k in ("status", "successor") if k in st})
        return out


def _today(today: date | str | None) -> date | str:
    """The day ledgerboard's readers judge an ``until`` gate against: the caller's, else the UTC day, as the
    writers (``lift``, ``set``) and cadence.md §2.4 have it, whatever ``TZ`` is (TD-253; it was this machine's
    local date, so the readers and the home split between local and UTC midnight)."""
    return today if today is not None else datetime.now(timezone.utc).date()


def pickable(ledger: str, archive: str, roster: Roster | None = None, undeclared: bool = False,
             rank_text: str | None = None, today: date | str | None = None) -> dict:
    """ledgerboard's pickable, in rank order, with this machine's roster resolving ``<repo>#TD-NNN`` items."""
    return LB.pickable(ledger, archive, (roster or Roster()).resolver, undeclared, rank_text=rank_text,
                       today=_today(today))


# ledgerboard's flag for a superseded blocker whose chain ends at an id it could not read (its ``_ended()``)
CHAIN_STOPS_RE = re.compile(r": Blocked by (?P<blocker>\S+), superseded \((?P<path>[^)]+)\), whose chain cannot be "
                            r"followed to its end")


def check(ledger: str, archive: str, old: str | None = None, roster: Roster | None = None,
          rank_text: str | None = None, today: date | str | None = None) -> list[dict]:
    """ledgerboard's check (--check's flags, the rank file's too), with this machine's roster resolving cross-repo items.
    (v2.5 flags a field below an entry's header block, ``below-header``, where v2.4 raised; ledger.py's guard
    for v2.4 is gone, TD-222.)

    TD-421: a blocker in a repo this machine does not have is no fault of the ledger's, so its ``cross-repo`` flag is
    an ℹ note that it was not checked. TD-455: so is one whose repo is here with a ledger in a newer major than this
    ledgerboard reads, a fault of this repo's old pin. One whose repo is here and lacks the entry, has a ledger that
    cannot be read for any other cause, or shares its name with another stays an error.

    TD-458: a superseded blocker, this repo's or another's, whose chain stops at an entry not checked for either cause
    is the same note, of kind ``cross-repo`` too: nothing is there to decide. A chain that stops for any other cause
    keeps ledgerboard's flag."""
    roster = roster or Roster()
    recs = LB.check(ledger, archive, old, roster.resolver, rank_text=rank_text, today=_today(today))
    for r in recs:
        item, chain = "", ""
        if r["kind"] == "cross-repo":
            item = r["text"].split(": cannot resolve ", 1)[-1].split(" — ", 1)[0]
        elif r["kind"] in ("cross-superseded", "blocker-superseded") and (m := CHAIN_STOPS_RE.search(r["text"])):
            item, chain = m["path"].rsplit(" → ", 1)[-1], f"Blocked by {m['blocker']}, superseded ({m['path']}): "
        if item in roster.unchecked:
            r.update(level="info", kind="cross-repo",
                     text=f"ℹ {r['id']}: {chain}{item} is not checked — {roster.unchecked[item]}; the block stays")
    return recs


# TD-166: a wait on another entry belongs in Blocked by (cadence.md §2.4), where --pickable resolves it; one
# written in prose — a Status's "waits on TD-N", a Waits: line naming one — is read by nobody, so the
# entry keeps waiting once that entry is archived. Read through ledgerboard's header block (§2.12).
WAIT_PHRASE_RE = re.compile(r"\b(?:waits?|waiting)\s+(?:on|for)\b|\bblocked\s+by\b", re.I)
NO_WAIT_FIELDS = {"blocked by", "part of", "related", "location", "taken by", "added", "title"}


def _wait_key(repo: str | None, n: str) -> tuple[str, int]:
    return ((repo or "").lower(), int(n))


def _ref_key(ref: str) -> tuple[str, int]:
    """An id as written (``TD-12``, ``repo#TD-012``) read by its number, so a padding rename is the same id (TD-302)."""
    m = I.prose([I.prefix(ref.rpartition("#")[2])]).fullmatch(ref)
    return _wait_key(m["repo"], m["n"]) if m else (ref, -1)


@functools.lru_cache(maxsize=4)   # one write asks of the same archive four times over (TD-353)
def _held(text: str) -> frozenset[int]:
    """The ids ``text``'s headings give, as numbers (``LB.heading_nums()``)."""
    return frozenset(LB.heading_nums(text))


def prose_waits(ledger: str, archive: str = "") -> dict[str, list[tuple[str, str]]]:
    """id -> [(field, the id as written)] for each id an entry's header names as a wait — after *waits
    on/for* or *blocked by* in any field but Blocked by, up to the end of that clause — that its Blocked
    by does not name. A Waits: line's event may cite an entry for context; only the phrase makes it a wait. A bare id names an entry here or in the archive, or it is someone
    else's written without its repo (*shiftlead TD-1014*) and not read. Blocked by itself is never read here: TD-172's
    decision pointer (``decision (<who>) — …``) is gone at ledgerboard v3.0, an unreadable item ``--check`` faults."""
    known = _held(ledger) | _held(archive)
    id_re = I.prose(I.names(ledger))
    out: dict[str, list[tuple[str, str]]] = {}
    for e in LB.entries(ledger):
        ids, _, _ = LB.parse_blocked(e["fields"].get("blocked by") or "")
        named = {_wait_key(m["repo"], m["n"]) for i in ids if (m := id_re.fullmatch(i.strip()))}
        named.add(("", _num(e["id"])))
        for field, value in e["fields"].items():
            if field in NO_WAIT_FIELDS:
                continue
            spans = [re.split(r"[.;:](?:\s|$)|\(|\)", value[m.end():], maxsplit=1)[0] for m in WAIT_PHRASE_RE.finditer(value)]
            for span in spans:
                for m in id_re.finditer(span):
                    if m["repo"] is None and int(m["n"]) not in known:
                        continue
                    if _wait_key(m["repo"], m["n"]) not in named and (field, m[0]) not in out.get(e["id"], []):
                        out.setdefault(e["id"], []).append((field, m[0]))
    return out


def prose_wait_flags(ledger: str, archive: str, old: str | None = None) -> list[dict]:
    """--check's ℹ per prose wait (kind prose-wait); with ``old``, one already there at REF is standing."""
    then = {t: {(f, _ref_key(r)) for f, r in w} for t, w in prose_waits(old, archive).items()} \
        if old is not None else {}
    base = _base_ids(ledger, old)
    return [{"level": "info", "id": tid, "field": field, "kind": "prose-wait",
             "standing": (field, _ref_key(ref)) in then.get(base.get(tid, ""), set()),
             "text": (f"ℹ {tid}: its {field.capitalize()} field waits on {ref}, which its Blocked by does not name — "
                      "name it in Blocked by, where --pickable sees it archived (cadence.md §2.4)")}
            for tid, waits in prose_waits(ledger, archive).items() for field, ref in waits]


# TD-302: an entry is matched to its text at REF by its number, never its spelling, as ledgerboard's
# entry_path() finds TD-007.md for TD-7 — so a rename that only pads ids (TD-12 to TD-012) reads every entry as
# standing. Ids inside a body are read the same way when two bodies are compared (_same_body()).


def _base_ids(ledger: str, old: str | None) -> dict[str, str]:
    """id now -> its id in the ledger at REF: the same spelling where REF has it, else the one of the same number
    that is gone now (a rename). One still here is another entry, so a new TD-007 beside TD-7 has no base."""
    now, was = [e["id"] for e in LB.entries(ledger)], [e["id"] for e in LB.entries(old or "")]
    gone = {_num(t): t for t in was if t not in now}
    return {t: t if t in was else gone[_num(t)] for t in now if t in was or _num(t) in gone}


def _same_body(a: str | None, b: str | None, names: Sequence[str]) -> bool:
    """Two entry bodies are the same once each id in them, with one of the ledger's prefixes, is read by its number."""
    def norm(t: str) -> str:
        return I.word(names).sub(r"\g<name>-\g<n>", t)

    return a is not None and b is not None and norm(a) == norm(b)


# TD-122: an entry that waits on the person carries an **Ask:** line in its body, never its header
# (cadence.md §2.3.2, TD-121) — one with Owner: <person>, Blocked by: decision (<person>) or an
# **Answers:** line. A person is the word `person` or a name some entry's decision (<who>) names,
# here or in the archive: the ledger declares no list of people, and a lane (grinder) is never one.
ASK_RE = re.compile(r"^\*\*Ask:\*\*", re.M)
ANSWERS_RE = re.compile(r"^\*\*Answers:\*\*", re.M)


def declares_moved(arg: str | None) -> bool:
    """``is_moved()`` of the ledger a command is run on (``--ledger``, else the work tree's own), read from its README.md
    alone, before anything of it is judged; False where there is none to read, which the command then says itself."""
    return N.declares_moved(Path(arg) if arg else _toplevel() / LEDGER_DIR_REL)


def is_moved(ledger: str | None) -> bool:
    """Whether ``ledger`` is a moved repo's: it declares ``Ledgerboard: 4``, so what needs the person is on its entries
    alone (TD-394)."""
    return N.text_moved(ledger)


def _bodies(text: str) -> dict[str, str]:
    """id -> the entry's text below its heading, comments dropped (ledgerboard's entries() bounds)."""
    text = LB.COMMENT_RE.sub("", text or "")
    out = {}
    for m in LB.HEADING_RE.finditer(text):
        nxt = LB.SECTION_RE.search(text, m.end())
        out[m.group(1)] = text[m.end(): nxt.start() if nxt else len(text)]
    return out


def ask_missing(ledger: str, archive: str = "") -> dict[str, str]:
    """id -> why the entry waits on the person (``Owner: person``, ``decision (<who>)``, ``Answers:``), for
    each one with no ``**Ask:**`` line below its header block; the why ends ``; its Ask: is in the header``
    when that is where it is."""
    people = {"person"}
    for e in LB.entries(ledger) + LB.entries(archive):
        people.update(w.lower() for w in LB.parse_blocked(e["blocked_raw"] or "")[1])
    bodies = _bodies(ledger)
    out = {}
    for e in LB.entries(ledger):
        body = bodies.get(e["id"], "")
        owner = LB.first_word(e["fields"].get("owner"))
        who = LB.parse_blocked(e["blocked_raw"] or "")[1]
        why = (f"Owner: {owner}" if owner in people else f"decision ({who[0]})" if who
               else "Answers:" if ANSWERS_RE.search(body) or "answers" in e["fields"] else None)
        if why is None:
            continue
        head = re.split(r"\n[ \t\r]*\n", body.lstrip("\n"), maxsplit=1)
        if ASK_RE.search(head[1] if len(head) > 1 else ""):
            continue
        out[e["id"]] = why + ("; its Ask: is in the header" if "ask" in e["fields"] else "")
    return out


def ask_flags(ledger: str, archive: str, old: str | None = None) -> list[dict]:
    """ℹ per entry waiting on the person with no Ask: line (kind no-ask); with ``old``, one whose text is
    unchanged since REF is standing — the cadence check's ``ledger`` row warns on the rest, never fails."""
    if is_moved(ledger):   # ledgerboard's gate-no-sentence says it there (TD-394)
        return []
    then = _bodies(old) if old is not None else {}
    base = _base_ids(ledger, old)
    now = _bodies(ledger)
    gated = {e["id"] for e in LB.entries(ledger) if LB.parse_blocked(e["blocked_raw"] or "")[1]}
    return [{"level": "info", "id": tid, "field": "ask", "kind": "no-ask",
             "standing": _same_body(then.get(base.get(tid, "")), now.get(tid), I.names(ledger)),
             "text": f"ℹ {tid} waits on the person ({why}) with no **Ask:** line in its body — one question a cold reader "
                     "can decide from; in a split ledger: " + (f"`ledger.py edit {tid} --section Ask --from FILE`" if tid in gated
                     else f"`ledger.py set {tid} --blocked-by \"<its blockers>, decision (<person>)\" --ask FILE`, with its gate")
                     + " (cadence.md §2.3.2)"}
            for tid, why in ask_missing(ledger, archive).items()]


# TD-264 (rule 6): nothing that waits on the person is invisible. An open entry with an Owner who is a person
# (ask_missing()'s people) and no decision (<who>) gate is on no Queue: the gate sweep files a decide only for a
# gate, and Owner never blocks (cadence.md §2.14.2). An Ask with no gate is ledgerboard's half since v3.2 (its
# decision-missing note, TD-109 D4; TD-272): only this repo reads an Owner who is a person as a wait.
def ungated_waits(ledger: str, archive: str = "") -> dict[str, str]:
    """id -> why the open entry waits on the person (``Owner: <person>``), for each one whose Blocked by names
    no ``decision (<who>)``."""
    people = {"person"}
    for e in LB.entries(ledger) + LB.entries(archive):
        people.update(w.lower() for w in LB.parse_blocked(e["blocked_raw"] or "")[1])
    out = {}
    for e in LB.entries(ledger):
        if LB.parse_blocked(e["blocked_raw"] or "")[1]:
            continue
        owner = LB.first_word(e["fields"].get("owner"))
        if owner in people:
            out[e["id"]] = f"Owner: {owner}"
    return out


def ungated_flags(ledger: str, archive: str, old: str | None = None) -> list[dict]:
    """⚠ per open entry waiting on the person with no decision gate (kind no-gate). With ``old``, the flag is
    standing and ℹ where the ledger at REF flagged the entry too, or where the entry carried a decision gate
    there: only its person can drop one (TD-218), so a lift that leaves the wait is their answer, never the
    writer's slip. An edit is judged on the waits it makes unseen."""
    if is_moved(ledger):   # an Owner holds nothing there, a step does: ledgerboard's owner-no-step says it (TD-394)
        return []
    then = ungated_waits(old, archive) if old is not None else {}
    base = _base_ids(ledger, old)
    decided = {e["id"] for e in LB.entries(old)
               if LB.parse_blocked(e["blocked_raw"] or "")[1]} if old is not None else set()
    out = []
    for tid, why in ungated_waits(ledger, archive).items():
        standing = base.get(tid) in then or base.get(tid) in decided
        out.append({"level": "info" if standing else "error", "id": tid, "field": "blocked by", "kind": "no-gate",
                    "standing": standing,
                    "text": f"{'ℹ' if standing else '⚠'} {tid} waits on the person ({why}) but its Blocked by has no "
                            "decision (<person>) gate, so no Queue shows it — add the gate and its board item "
                            "(cadence.md §2.14.2), or give the work to a lane and drop the Ask"})
    return out


def canonical_flags(rel: str, now: tuple[LB.Ls, LB.Read], then: tuple[LB.Ls, LB.Read] | None) -> list[dict]:
    """TD-201: an error for each entry file of the v2 ledger ``rel`` that ``now`` holds and ``then`` (the
    ref the edit started at) does not hold the same — new, a file new in ``archive/`` included — and
    that is not in canonical form, naming the command that writes it; a file ``canonical()`` refuses is
    an error naming its hand fix. Changed means the file, not its header block, so a body edit is
    judged; an entry the edit did not touch never is. Line endings are not judged here: both readers
    give ``\\n`` (TD-187)."""
    recs = []
    for d in (rel, f"{rel}/{LB.LEDGER_ARCHIVE}"):
        for name in LB._entry_names(now[0](d) or []):
            p = f"{d}/{name}"
            text = now[1](p)
            if text is None or (then is not None and then[1](p) == text):
                continue
            tid = name[:-3]
            try:
                ok, why = LB.canonical(text) == text, ""
            except LB.Refused as e:
                ok, why = False, f"{e}; fix it by hand, then `ledger.py fmt {tid}`"
            if not ok:
                recs.append({"level": "error", "id": tid, "field": None, "kind": "not-canonical", "standing": False,
                             "text": f"⚠ {tid}: " + (why or f"{p} is not in canonical form — `ledger.py fmt {tid}` "
                                                     "writes it; a change made with `ledger.py set`, `note` or "
                                                     "`edit` is written so (cadence.md §2.12.3)")})
    return recs


def archive_loss_flags(ledger: str, archive: str, old_ledger: str | None, old_archive: str | None) -> list[dict]:
    """TD-179: the archive only grows (cadence.md §2.8.1). An id with a ``## TD-NNN:`` heading in the
    archive at REF and in neither the ledger nor the archive now is lost — an error (kind archive-loss),
    one flag naming every such id; an id gone from the archive into the ledger is reopened, ℹ
    (kind archive-reopened). Headings, not files, so a ``--split`` between REF and now loses nothing,
    and an emptied or deleted ``archive/TD-NNN.md`` is a loss like a heading cut from a v1 archive."""
    was = LB.heading_nums(old_archive)
    if not was:
        return []
    arch, live = LB.heading_nums(archive), LB.heading_nums(ledger)
    lost, back = sorted(was - arch - live), sorted((was - arch) & live)
    spelled = I.spelled(old_archive)

    def ids(ns: list[int]) -> str:
        return ", ".join(spelled[n] for n in ns)

    out = []
    if lost:
        out.append({"level": "error", "id": None, "field": None, "kind": "archive-loss", "standing": False,
                    "text": f"⚠ the archive lost {ids(lost)}: an archived entry is never removed, so restore "
                            "it from the ref the edit started at (cadence.md §2.8.1)"})
    if back:
        out.append({"level": "info", "id": None, "field": None, "kind": "archive-reopened", "standing": False,
                    "text": f"ℹ {ids(back)} left the archive for the ledger: reopened, not lost"})
    return out


OPEN_LOST = "⚠ the ledger lost "   # how open_loss_flags()'s error opens; check_cadence.py's row reads it


def open_loss_flags(ledger: str, archive: str, old_ledger: str | None, old_archive: str | None) -> list[dict]:
    """TD-499: an entry leaves the ledger only for the archive (cadence.md §2.8.1). Each one open at REF that is now in
    neither is lost: one error (kind open-loss) names them all, one with no number yet by its file. Read by number, not
    by file, so a ``--split`` loses nothing. A renumber, and a number given to an entry with none, leave no line that says
    so: each is known by the title it keeps, on an entry whose number REF does not hold, one such entry for each.
    Another entry written under the number of one that went is not told from an edit of it: that is review's."""
    held = LB.heading_nums(old_ledger) | LB.heading_nums(old_archive)
    here = LB.heading_nums(ledger) | LB.heading_nums(archive)
    if LB.format_major(ledger) == 1:   # a one-file archive may hold an entry as a row of its table alone
        here |= {_num(x["id"]) for x in LB.rows(archive)}
    files = {m["file"] for m in LB.UNNUMBERED_RE.finditer(ledger)}
    gone = [(e["id"], e["title"]) for e in LB.entries(old_ledger or "") if _num(e["id"]) not in here]
    gone += [(m["file"], m["title"].strip()) for m in LB.UNNUMBERED_RE.finditer(old_ledger or "") if m["file"] not in files]
    came = Counter(e["title"] for t in (ledger, archive) for e in LB.entries(t) if _num(e["id"]) not in held)
    lost = []
    for name, title in gone:
        if came[title] > 0:
            came[title] -= 1
        else:
            lost.append(name)
    if not lost:
        return []
    first = "" if all(I.shaped(n) for n in lost) else ", once it has a number"
    return [{"level": "error", "id": None, "field": None, "kind": "open-loss", "standing": False,
             "text": f"{OPEN_LOST}{', '.join(lost)}: an open entry is never deleted, so restore it from the ref the edit "
                     f"started at, and close it with `ledger.py archive`{first} (`--dropped` where it is not to be done); one "
                     "given another number keeps its title in that pull request (cadence.md §2.8.1)"}]


def _rel(ledger: Path) -> tuple[Path | None, str, str]:
    """(the work tree's top, ``ledger`` relative to it, why not)."""
    top = _git(ledger.parent, "rev-parse", "--show-toplevel")
    if top is None:
        return None, "", f"{ledger} is not in a git work tree"
    root = Path(top.strip())
    try:
        return root, ledger.resolve().relative_to(root.resolve()).as_posix(), ""
    except ValueError:
        return None, "", f"{ledger} is outside {root}"


def _at_ref(ledger: Path, ref: str, archive: Path | None = None) -> tuple[tuple[str, str] | None, str]:
    """((the ledger's text, its archive's) at ``ref``, why not) — a v1 file or a v2 directory, as it
    was at ref. A ledger that did not exist at ref is ("", "") — every entry is new; one with a file git
    cannot read is None, and why (TD-489)."""
    root, rel, why = _rel(ledger)
    if root is None:
        return None, why
    if _git(root, "rev-parse", "--verify", "-q", f"{ref}^{{commit}}") is None:
        return None, f"git cannot read the commit {ref} names in {root}" if has_ref(root, ref) else f"no commit {ref!r} in {root}"
    arel = None
    if archive is not None:
        _, arel, _ = _rel(archive)
    io = git_io(root, ref)
    if io is None:
        return None, f"cannot list {ref} in {root}"
    rel, arel = layout_at(rel, arel or None, io)
    if lost := why_lost(rel, arel, io, ref):
        return None, lost
    text, arch = read_pair(rel, arel, io)
    return (text or "", arch), ""


def id_flags(ledger: Path, archive: Path, text: str, arch: str, ref: str) -> list[dict]:
    """TD-145: the ids this edit adds — in the ledger or archive and in neither at ``ref`` — judged
    against the counter's takes on origin (``ledger_next_id.judge()``, the cadence check's ``ledger``
    row's own, ledgerboard's ``judge_takes()``, TD-188): an id nobody handed out, an entry with no
    ``**Id take:**``, or one of another id's take or of none, is an error. The one call here that asks origin, and only when the edit adds an id; a repo with no
    counter, or no ``origin`` remote, is judged by nothing, and a counter origin did not give is an ℹ line."""
    import ledger_next_id as X  # sibling SYNC script: the counter's reader (it imports this one)
    root, _, _ = _rel(ledger)
    if root is None:
        return []   # in no git work tree: no origin, so no counter to ask
    then, _ = _at_ref(ledger, ref, archive)
    before = LB.ids_held({f"{ref}:{ledger.name}#{i}": N.checked(t, f"{ref}:{ledger.name}")
                          for i, t in enumerate(then or ("", ""))})   # the package's id reader (TD-217)
    new = LB.ids_held({"ledger": text, "archive": arch}) - before
    if not new or _git(root, "remote", "get-url", "origin") is None:
        return []   # no origin remote: no counter to ask, so nothing to say
    takes, why = X.counter_takes(root)
    if why:
        return [{"level": "info", "id": None, "field": None, "kind": "id-counter", "text": f"ℹ {why}",
                 "standing": False}]
    if not takes:
        return []
    branch = (_git(root, "symbolic-ref", "-q", "--short", "HEAD") or "").strip()
    fails, warns = X.judge(new, takes, [text, arch], branch, N.default_branch(root))
    return [{"level": lvl, "id": None, "field": None, "kind": kind, "text": f"{mark} {t}", "standing": False}
            for lvl, mark, flags in (("error", "⚠", fails), ("info", "ℹ", warns)) for kind, t in flags]


def _toplevel() -> Path:
    r = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True,
                       timeout=10, check=False)
    return Path(r.stdout.strip()) if r.returncode == 0 and r.stdout.strip() else Path.cwd()


LINK_RE = re.compile(r"(\]\()([^)\s]+)((?:\s+\"[^\"\n]*\")?\))")   # an inline link, a title kept; not <…> or a reference definition
CODE_SPAN_RE = re.compile(r"`[^`\n]*`")
FENCE_RE = re.compile(r"^ {0,3}(`{3,}|~{3,})")   # a fenced code block's opening or closing line
OTHER_LINK_RE = re.compile(r"^ {0,3}\[[^\]\n]+\]:[ \t]*<?([^\s>]+)|href=[\"']([^\"']+)", re.MULTILINE)  # what relink() does not rewrite


def _code_spans(text: str) -> list[tuple[int, int]]:
    """Where ``text`` is code, not prose: each inline span and each fenced block (to the end when unclosed)."""
    spans = [m.span() for m in CODE_SPAN_RE.finditer(text)]
    at, opened = 0, None
    for line in text.splitlines(keepends=True):
        m = FENCE_RE.match(line)
        if m and opened is None:
            opened = (at, m.group(1))
        elif m and opened is not None and m.group(1)[0] == opened[1][0] and len(m.group(1)) >= len(opened[1]) \
                and not line[m.end():].strip():   # CommonMark: the same char, at least as many, no info string
            spans.append((opened[0], at + len(line)))
            opened = None
        at += len(line)
    if opened is not None:
        spans.append((opened[0], len(text)))
    return spans
FROZEN_SUMMARY = "summary-at-split.md"   # the archive's v1 `## Summary`, kept as it stood (TD-185)
# TD-183: the old seed preamble's v1 sentences (tests/fixtures/v1_ledger_seed/technical_debt.md, the seed until TD-299,
# whose own seed is files/docs/ledger/README.md), each with what --split writes in its place
# when a repo kept it word for word — a README that names a summary table and an archive file it no longer has
# misdirects the next session. tests/test_ledger_v2.sh holds them to the seed, so a seed edit changes both.
SEED_V1_TO_V2 = (
    ("Once this file is split into `docs/ledger/` (`scripts/ledger.py --split`), every entry is written with "
     "`scripts/ledger.py`",
     "Every entry is written with `scripts/ledger.py`"),
    ("**This file holds open work only.** The summary table below lists exactly the entries that have a body in "
     "this file — one row each, no history. When an entry is fully resolved, move the whole body to "
     "[`technical_debt_archive.md`](technical_debt_archive.md), delete its summary row, and replace **Fix** with the "
     "resolution date plus a pointer to whichever doc/code now carries the lasting content. An entry that is only "
     "*partly* resolved stays here, with what shipped and what remains spelled out in its **Status**.",
     "**This directory holds the ledger:** one `TD-NNN.md` per open entry, and `archive/` (made by the first archive) for "
     "the resolved ones. When an entry is fully resolved, `scripts/ledger.py archive TD-n` moves it there and replaces **Fix** with "
     "the resolution date plus a pointer to whichever doc/code now carries the lasting content; its `--what-was-done` writes "
     "the entry's **What was done**, at most 90 plain words for the person (`cadence.md` §2.8). An entry that is only "
     "*partly* resolved stays open, with what shipped and what remains spelled out in its **Status**."),
)


def _seed_to_v2(readme: str) -> str:
    """The README with each seed sentence it still holds verbatim rewritten for the v2 layout (TD-183)."""
    for v1, v2 in SEED_V1_TO_V2:
        readme = readme.replace(v1, v2)
    return readme


def _v1_notes(readme: str) -> list[str]:
    """ledgerboard's split_notes() on the README as written, less the notes on an inline link (``](target)``):
    relink() has rewritten each of those it could resolve and warned on the rest (TD-176). A reference
    definition or an HTML link relink() does not rewrite keeps its note."""
    out = []
    for n, line, why in LB.split_notes(readme):
        m = re.match(r"links (.+?) relatively", why)
        if m and f"]({m.group(1)}" in line:
            continue
        out.append(f"README.md:{n}: {why} — rewrite the line for the v2 layout")
    return out



def _dead_references(text: str, spans: Sequence[tuple[int, int]], src: Path, gone: Mapping[Path, Path]) -> list[str]:
    """A warning per reference definition or HTML link of ``text`` into a file in ``gone``: relink() rewrites neither."""
    out = []
    for m in OTHER_LINK_RE.finditer(text):   # a reference definition or an HTML link into the v1 files: named, not rewritten
        t = m.group(1) or m.group(2)
        if not any(a <= m.start() < b for a, b in spans) and not re.match(r"[A-Za-z][A-Za-z0-9+.-]*:|/", t) \
                and Path(os.path.normpath(src / t.partition("#")[0])) in gone and t.partition("#")[0]:
            out.append(f"{t}: a reference or HTML link into the v1 file this split removes — point it at the entry's file by hand")
    return out


def relink(text: str, src: Path, dst: Path, gone: dict[Path, Path], targets: dict[int, Path] | None = None,
           here: Path | None = None) -> tuple[str, list[str]]:
    """TD-176: ``text``'s relative inline links (``](path)``, ``](path "title")``), written from directory ``src``, rewritten to resolve from ``dst``
    (where the split moves it) — (the text, a warning per link left dead). A link inside a code span is
    prose about a link and is left (a fenced block too); so is one that resolved nowhere before (it was not this move's to
    break), a URL and a plain anchor. TD-185: a link into ``gone`` (each v1 file the split removes → the
    directory that replaces it) whose anchor is an entry heading's slug (``#td-21-…``) is pointed at that
    entry's file in ``targets``, as is a bare ``#td-…`` anchor when ``here`` names the v1 file the text
    came from; one with no anchor, at the directory. Any other anchor into ``gone`` is kept and warned.
    With ``src == dst`` (a file the split does not move) only links into ``gone`` change."""
    spans = _code_spans(text)
    warns = _dead_references(text, spans, src, gone)
    targets = targets or {}
    anchor = I.anchor({I.TD, *(I.prefix(p.stem) for p in targets.values())})
    def rel(to: Path, slash: bool) -> str:
        return Path(os.path.relpath(to, dst)).as_posix() + ("/" if slash else "")

    def fix(m: re.Match) -> str:
        target = m.group(2)
        path, hash_, frag = target.partition("#")
        if re.match(r"[A-Za-z][A-Za-z0-9+.-]*:", path) or path.startswith("/") \
                or any(a <= m.start() < b for a, b in spans):
            return m.group(0)
        old = here if not path else Path(os.path.normpath(src / path))
        if old is None or not old.exists():
            return m.group(0)
        if old in gone:
            a = anchor.match(frag)
            if a and int(a["n"]) in targets:
                return f"{m.group(1)}{rel(targets[int(a['n'])], False)}{m.group(3)}"
            if not hash_:
                return f"{m.group(1)}{rel(gone[old], True)}{m.group(3)}"
            if path:
                warns.append(f"{target}: the v1 file this split removes — point it at the entry's file by hand")
            return m.group(0)
        if not path or src == dst:
            return m.group(0)
        return f"{m.group(1)}{rel(old, path.endswith('/'))}{hash_}{frag}{m.group(3)}"

    return LINK_RE.sub(fix, text), warns


def _lift_summary(archive_text: str) -> tuple[str, str]:
    """TD-185: (the archive without its ``## Summary`` section, the section) — ledgerboard's ``split()``
    refuses one in the archive, and its table (a row per archived entry, often with where each one's
    lasting content went) is kept as a frozen file under ``archive/`` rather than lost."""
    parts = LB._sections(archive_text)
    for i, (tid, part) in enumerate(parts):
        if tid is None and part.partition("\n")[0].strip().lower() == "## summary":
            return "".join(p for j, (_, p) in enumerate(parts) if j != i), part
    return archive_text, ""


def _tracked_md(root: Path) -> list[Path]:
    r = subprocess.run(["git", "-C", str(root), "ls-files", "-z", "--", "*.md"], capture_output=True,
                       text=True, timeout=30, check=False)
    return [root / f for f in r.stdout.split("\0") if f] if r.returncode == 0 else []


def _frozen_summary(summary: str, archive: str) -> str:
    """The file that keeps ``summary``, the ``## Summary`` of the v1 archive named ``archive``."""
    heading, _, table = summary.partition("\n")
    return (
        f"# {archive}'s summary, frozen at the split\n\n"
        f"This table was the `{heading.strip()}` of `{archive}` when the ledger was split into this directory "
        f"(`ledger.py --split`, {datetime.now(timezone.utc).date().isoformat()}). It is not kept up to date: an entry "
        "archived since is not in it, and each entry's own file is the record.\n\n" + table.strip("\n") + "\n")


class _SplitLinks(NamedTuple):
    """What --split rewrites links by: the v2 directory, the two v1 files it replaces, and relink()'s ``gone`` and
    ``targets``."""
    out: Path
    lp: Path
    ap: Path
    gone: dict[Path, Path]
    targets: dict[int, Path]

    def in_ledger(self, out: Path, files: Mapping[str, str]) -> tuple[int, list[tuple[Path, str]]]:
        """(how many of the split's own ``files`` had a link rewritten, each one's path under ``out`` and its text)."""
        relinked, written = 0, []
        for rel, body in files.items():
            here = self.ap if rel.startswith(LB.LEDGER_ARCHIVE + "/") else self.lp
            new, warns = relink(body, here.parent, (self.out / rel).parent, self.gone, self.targets, here)
            relinked += new != body
            for w in warns:
                print(f"ledger: --split: {rel}: {w}", file=sys.stderr)
            if rel == "README.md":
                for w in _v1_notes(new):
                    print(f"ledger: --split: {w}", file=sys.stderr)
            written.append((out / rel, new))
        return relinked, written

    def elsewhere(self, root: Path) -> list[tuple[Path, str]]:
        """The repo's other tracked Markdown files with a link into the v1 files, each with its text repointed."""
        out = []
        for f in _tracked_md(root):
            if f.is_symlink() or not f.is_file():
                continue   # a link is read from where it is written; a symlink's target is checked as itself
            fr = Path(os.path.normpath(f.resolve()))
            if fr in self.gone:
                continue
            try:
                with open(f, encoding="utf-8", newline="") as fh:
                    body = fh.read()
            except (OSError, UnicodeDecodeError) as e:
                print(f"ledger: --split: {f.relative_to(root)}: not read ({e.__class__.__name__}) — check its links by hand", file=sys.stderr)
                continue
            new, warns = relink(body, fr.parent, fr.parent, self.gone, self.targets)
            for w in warns:
                print(f"ledger: --split: {f.relative_to(root)}: {w}", file=sys.stderr)
            if new != body and not os.access(f, os.W_OK):
                print(f"ledger: --split: {f.relative_to(root)}: not writable — repoint its links into the v1 files by hand", file=sys.stderr)
            elif new != body:
                out.append((f, new))
        return out


def _split_said(ledger: Path, archive: Path, out: Path, files: Mapping[str, str], relinked: int, elsewhere: list[str],
                moved: bool) -> None:
    """What --split did: ``moved``, the rank file too; ``elsewhere``, the other files whose links it repointed."""
    n_arch = sum(1 for k in files if LB.ENTRY_FILE_RE.match(PurePosixPath(k).name) and k.startswith(LB.LEDGER_ARCHIVE + "/"))
    n_open = sum(1 for k in files if LB.ENTRY_FILE_RE.match(k))
    print(f"ledger: split {ledger.name} into {out}/ — {n_open} open, {n_arch} archived"
          + (", the rank file moved in" if moved else "")
          + (f", the archive's summary kept as {LB.LEDGER_ARCHIVE}/{FROZEN_SUMMARY}" if f"{LB.LEDGER_ARCHIVE}/{FROZEN_SUMMARY}" in files else "")
          + (f", relative links rewritten in {relinked} file(s)" if relinked else "")
          + f"; {ledger.name} and {archive.name} removed. Commit it as its own PR.")
    if elsewhere:
        print(f"ledger: --split: links into the v1 files repointed in {len(elsewhere)} other file(s): "
              + ", ".join(elsewhere) + " — review them (a decided ADR may want its link left as written)")


def split(ledger: Path, archive: Path, v2: bool) -> int:
    """--split: write the v2 directory ``docs/ledger/`` beside a v1 ledger (``LB.split()``), move its rank
    file in, and remove the v1 ledger and archive. Nothing is written when anything would be refused.
    TD-185: the archive's ``## Summary``, if any, becomes ``archive/summary-at-split.md``, and the repo's
    other tracked Markdown files have their links into the v1 files pointed at the entries' files."""
    out = ledger.parent / Path(LEDGER_DIR_REL).name
    if v2:
        print(f"ledger: --split: {ledger} is a v2 directory already", file=sys.stderr)
        return 2
    if out.exists():
        print(f"ledger: --split: {out} exists — nothing was split", file=sys.stderr)
        return 2
    _, read = fs_io()
    text, arch = read(str(ledger)), read(str(archive)) or ""
    if text is None:
        print(f"ledger: --split: cannot read {ledger}", file=sys.stderr)
        return 2
    arch, summary = _lift_summary(arch)
    try:
        files = LB.split(text, arch)
    except LB.Refused as e:
        print(f"ledger: --split: {e}", file=sys.stderr)
        return 2
    if "README.md" in files:
        files["README.md"] = _seed_to_v2(files["README.md"])
    if summary:
        files[f"{LB.LEDGER_ARCHIVE}/{FROZEN_SUMMARY}"] = _frozen_summary(summary, archive.name)
    rank = Path(LB.rank_path(str(ledger)))
    # the round trip above compared the bytes; the links are rewritten for the files' new place after it
    lp, ap = Path(os.path.normpath(ledger.resolve())), Path(os.path.normpath(archive.resolve()))
    outr = out.resolve()
    gone = {lp: outr, ap: outr / LB.LEDGER_ARCHIVE}
    targets = {int(m.group(1)): outr / k for k in files
               if (m := LB.ENTRY_FILE_RE.match(PurePosixPath(k).name))}
    # every read and rewrite first, every write after: a file that cannot be read is skipped and named,
    # so nothing here can stop the split half done
    root = _toplevel()
    links = _SplitLinks(outr, lp, ap, gone, targets)
    relinked, written = links.in_ledger(out, files)
    elsewhere = links.elsewhere(root)
    written += elsewhere
    for path, text in written:
        path.parent.mkdir(parents=True, exist_ok=True)
        with open(path, "w", encoding="utf-8", newline="") as fh:
            fh.write(text)
    moved = rank.is_file()
    if moved:
        rank.rename(LB.rank_path(str(out)))
    for p in (ledger, archive):
        p.unlink(missing_ok=True)
    _split_said(ledger, archive, out, files, relinked, [str(f.relative_to(root)) for f, _ in elsewhere], moved)
    return 0


REWRITES = {   # a whole-ledger rewrite: (its ledgerboard plan, its info key, the past tense, the description)
    "fmt": ("plan_fmt", "formatted", "formatted", "write each entry of a v2 ledger in canonical form (ledgerboard SPEC)"),
    "migrate-body": ("plan_migrate_body", "migrated", "migrated",
                     "rewrite each entry of a v2 ledger so --check flags no lead-form, glued-lead or field-lines "
                     "(ledgerboard v3.3); run it before the repo takes ledgerboard v4.0 or later, which reads a body strictly"),
}


def _shaped(ap: argparse.ArgumentParser, value: str) -> str:
    """A typed id in capitals; a usage error for one that is not of an id's shape."""
    tid = I.shaped(value)
    if tid is None:
        ap.error(I.not_an_id(value))
    return tid


def fmt(argv: list[str], cmd: str = "fmt") -> int:
    """``ledger.py fmt``: put entries in canonical form (TD-197) through ledgerboard's ``plan_fmt()`` (TD-216);
    ``ledger.py migrate-body`` (TD-283): respell each entry's body leads through ``plan_migrate_body()`` (v3.3), so
    ``--check`` flags none of ``lead-form``, ``glued-lead``, ``field-lines`` — archived entries too. Either: every
    entry's write made both or neither; exit 1 an entry refused (or, ``--check``, one would change),
    2 unusable, 4 the write failed, every file restored."""
    plan_fn, key, done, desc = REWRITES[cmd]
    ap = argparse.ArgumentParser(prog=f"ledger.py {cmd}", description=desc)
    ap.add_argument("ids", nargs="*", metavar="TD-n", help="the entries to rewrite; default: every entry, open and archived")
    ap.add_argument("--check", action="store_true", help="print the entries that would change and exit 1; write nothing")
    ap.add_argument("--ledger", help="a v2 directory; default: docs/ledger/ at the work tree's top")
    import ledger_person as P  # sibling SYNC script: a repo's move (it imports this one)
    P.rewrite_flags(ap, cmd)
    a = ap.parse_args(argv)
    a.ids = [_shaped(ap, t) for t in a.ids]
    ledger = Path(a.ledger) if a.ledger else _toplevel() / LEDGER_DIR_REL
    io = fs_io()
    if io[0](str(ledger)) is None:
        print(f"ledger: {cmd}: {not_v2(ledger)}", file=sys.stderr)
        return 2
    why = v2_unread(str(ledger), io)
    if why:
        print(f"ledger: {cmd}: not read — {ledger}: {why}", file=sys.stderr)
        return 2
    try:
        plan = P.migrate_plan(str(ledger), a) if cmd == "migrate-body" else getattr(LBL, plan_fn)(LBL.Ledger.open(str(ledger)), a.ids)
    except LBL.Unusable as e:
        print(f"ledger: {cmd}: {e}", file=sys.stderr)
        return 2
    except LB.Refused as e:
        print(f"ledger: {cmd}: refused, nothing was written — {e}", file=sys.stderr)
        return 1
    except P.Said as e:
        return e.code
    for r in plan.info["refused"]:
        print(f"ledger: {cmd}: {r['path']}: refused, left alone — {r['why']}", file=sys.stderr)
    if not a.check:
        try:
            LBL.apply(plan)
        except OSError as e:
            print(f"ledger: {cmd}: the write failed, every file restored: {e}", file=sys.stderr)
            P.name_taken(cmd, plan.info.get("taken", []))
            return 4
    n, changed, refused = plan.info["entries"], plan.info[key], len(plan.info["refused"])
    for p in changed:
        print(f"{'would change' if a.check else done}: {p}")
    print(f"ledger {cmd}: {n} entr{'y' if n == 1 else 'ies'}, {len(changed)} "
          f"{'would change' if a.check else done}, {refused} refused")
    P.say_migrated(plan, a.check)
    return 1 if refused or (a.check and changed) else 0


# `new`'s header flags, in the canonical order (ledgerboard ENTRY_ORDER): (option dest, field name)
NEW_FIELDS = (("priority", "Priority"), ("type", "Type"), ("added", "Added"), ("owner", "Owner"), ("kind", "Kind"),
              ("status", "Status"), ("blocked_by", "Blocked by"), ("part_of", "Part of"), ("location", "Location"))


def _gate_flags(ledger: Path, io: tuple[LB.Ls, LB.Read], ref: str, then: tuple[str, str] | None,
                roster: Roster, ids: bool, today: str) -> list[dict]:
    """``--check --since ref``'s flags (and prose waits) on the ledger ``io`` reads; ``ids``: the id flags too."""
    text, arch = read_pair(str(ledger), None, io)
    old = then[0] if then else None
    recs = (check(text or "", arch, old, roster, io[1](LB.rank_path(str(ledger))), today)
            + prose_wait_flags(text or "", arch, old) + ungated_flags(text or "", arch, old))
    if then:
        recs += archive_loss_flags(text or "", arch, *then)
    if ids:
        recs += id_flags(ledger, ledger.with_name(Path(ARCHIVE_REL).name), text or "", arch, ref)
    return recs


def _introduced(before: list[dict], after: list[dict], tid: str) -> tuple[list[dict], list[dict]]:
    """(refusals, notes): the flags ``after`` holds that ``before`` does not — the ones this entry
    brings. Every error but ``cross-repo`` refuses, and so does a prose wait on the entry itself;
    ``cross-repo`` and the other ℹ lines are notes."""
    seen = {(r["kind"], r["text"]) for r in before}
    new = [r for r in after if (r["kind"], r["text"]) not in seen and not r.get("standing")]
    refuse = [r for r in new if (r["level"] == "error" and r["kind"] != "cross-repo")
              or (r["kind"] == "prose-wait" and r["id"] == tid)]
    return refuse, [r for r in new if r not in refuse]


XREPO_FORGE_TIMEOUT = 30.0   # the forge read, in all, per missing cross-repo blocker a writer is given (TD-246)


def adding_pr(root: Path, rel: str, tid: str, names: Sequence[str] = ()) -> tuple[str | None, str]:
    """(the open PR of the repo at ``root`` that adds entry ``tid``'s file under its split ledger ``rel``, as
    its forge writes a PR's ref, or None; why none, in a few words) — TD-246: one bounded forge read, in that
    clone, so ``gh`` asks that repo's forge. The file is known by its number, under ``tid``'s prefix or one of ``names``,
    that ledger's. A v1 ledger (one file) or an unreadable forge finds none, and a PR whose files could not all be
    read is named in the reason (TD-456)."""
    if not rel or rel.endswith(".md"):
        return None, f"its ledger is one file ({rel}), so no open PR is read for one entry"
    import forge as F  # sibling SYNC script, imported here: a writer reaches the forge only for this
    want = I.file_re(rel, _num(tid), {I.prefix(tid), *names})
    try:
        # one budget for the whole read: GitLab's open_prs_files() is a call per open MR
        be = F.backend(root, cwd=root, spent={"t": 0.0, "hit": False}, per_call=XREPO_FORGE_TIMEOUT,
                       total=XREPO_FORGE_TIMEOUT)
        prs = be.open_prs_files()
    except F.ForgeUnreadable as e:
        return None, f"its open PRs could not be read ({e})"
    except (AttributeError, TypeError, KeyError, ValueError) as e:   # an answer not shaped as a PR list
        return None, f"its open PRs could not be read ({type(e).__name__})"
    for p in prs:
        if any(want.fullmatch(f or "") for f in p.get("files") or []):
            return be.ref(p.get("number")), ""
    cut = [p["files_cut"] for p in prs if p.get("files_cut")]
    return None, "no open PR there adds it" + (f" among the files read, but {'; '.join(cut)}" if cut else "")


NEXT_IN_MOVE = ("declare `Ledgerboard: 4` in the ledger's README.md, run `ledger.py migrate-body` again, then `ledger.py "
                "take-board`")
HOW_TO_MOVE = ("A repo moves in one pull request of its own, after one before it that moves its agent-cadence pin "
               f"(cadence.md §3.3): `ledger.py migrate-body --moved-from`, then {NEXT_IN_MOVE}")


class _Writer:
    """One write command's ledger (TD-198, TD-199): the v2 directory, read as ``--check --since
    origin/<default>`` reads it, and the refusals every writer shares."""

    def __init__(self, cmd: str, ledger: Path, io: tuple[LB.Ls, LB.Read], root: Path, rel: str,
                 texts: tuple[str, str]) -> None:
        self.cmd, self.ledger, self.io, self.root, self.rel = cmd, ledger, io, root, rel
        self.ref = f"origin/{N.default_branch(root)}"
        # None: no such ref, so every entry counts as new; or, with why, one open() refuses to write against
        self.then, self.then_why = _at_ref(ledger, self.ref)
        self.text, self.arch = texts
        self.names = I.names(self.text)
        self.held = I.spelled(self.text, self.arch)
        I.speak(self.names)
        self.roster = Roster()
        # one day for each judgement, as text like the package's own: a run shares only what is asked the same (TD-353)
        self.today = str(_today(None))

    @classmethod
    def open(cls, cmd: str, arg: str | None) -> "_Writer | int":
        """The writer over ``arg`` (default docs/ledger/ at the work tree's top), or the exit code, said."""
        ledger = Path(arg) if arg else _toplevel() / LEDGER_DIR_REL
        io = fs_io()
        if io[0](str(ledger)) is None:
            return cls.say(cmd, not_v2(ledger), 2)
        once = _read_once(io)
        why = v2_unread(str(ledger), once)
        if why:
            return cls.say(cmd, f"not read — {ledger}: {why}", 2)
        root, rel, why = _rel(ledger)
        if root is None:
            return cls.say(cmd, why, 2)
        w = cls(cmd, ledger, io, root, rel, LB.load(str(ledger), *once))   # a directory, as the first check here found
        # a write judged against part of its base would pass what the gate refuses, an archived entry lost or a
        # person's gate dropped, so where the ref is there and its ledger cannot be read no write is made (TD-489)
        if w.then is None and has_ref(root, w.ref):
            return cls.say(cmd, f"{w.then_why}, so no write can be judged against it; nothing was written", 2)
        return w

    @staticmethod
    def say(cmd: str, text: str, code: int) -> int:
        print(f"ledger: {cmd}: {text}", file=sys.stderr)
        return code

    def moved(self) -> bool:
        return is_moved(self.text)

    def not_moved(self, what: str) -> int:
        """1, said: ``what`` is a moved repo's, and this one has not moved."""
        return self.say(self.cmd, f"refused — {what} is for a repo that keeps what needs the person on its ledger, one whose "
                                  f"{self.ledger / LB.LEDGER_README} declares `Ledgerboard: {LB.MOVED_MAJOR}`; nothing was "
                                  f"written. {HOW_TO_MOVE}", 1)

    def unanswered(self, tid: str) -> str | None:
        """Why the entry may not be archived, a person's gate standing on it unanswered (ledgerboard's own rule), or None."""
        return self._why(LB._held_by_person, tid)

    def covered_by(self, tid: str) -> str | None:
        """Why the entry takes no write to its gate, another's question covering it (ledgerboard's own rule), or None."""
        return self._why(LB._covered_held, tid)

    def _why(self, rule: Callable[[str, str], None], tid: str) -> str | None:
        try:
            rule(self.text, tid)
        except LB.Refused as e:
            return str(e)
        return None

    def gate_person(self, tid: str) -> str | None:
        """Whom the entry's one person's gate names, or None where it has none, or two."""
        g = LB.parse_gates(_blocked_raw(self, tid), moved=True)
        who = [*g["decisions"], *g["steps"]]
        return who[0] if len(who) == 1 else None

    def entry_id(self, tid: str) -> str | None:
        """The typed id ``tid`` as this ledger's entry spells it (TD-358), or None, said, for a prefix it never had."""
        try:
            return I.typed(tid, self.names, self.held)
        except ValueError as e:
            self.say(self.cmd, f"{tid}: {e}", 2)
            return None

    def lb_ledgers(self) -> "tuple[LBL.Ledger, LBL.Ledger | None]":
        """(the ledger as the package's writer reads it, the same at origin/<default> — the gate's base — or
        None where that ref holds no v2 ledger): this script keeps the git I/O, the package the edit (TD-216).
        Unusable where a file of the base is there and git cannot read it: never a base without that file (TD-489)."""
        led = LBL.Ledger.open(str(self.ledger))
        io = git_io(self.root, self.ref, self.rel)
        if io is None or io[0](self.rel) is None:
            return led, None
        files = {}
        for d in ("", LB.LEDGER_ARCHIVE, LB.UNNUMBERED_DIR):
            if d == LB.UNNUMBERED_DIR and not is_moved(files.get(os.path.join(str(self.ledger), LB.LEDGER_README))):
                continue   # below 4 it is nothing of the ledger's, as the package's open() has it
            sub = f"{self.rel}/{d}".rstrip("/")
            for n in io[0](sub) or []:
                if n.endswith("/"):   # a subdirectory
                    continue
                t = io[1](f"{sub}/{n}")
                if t is None:
                    raise LBL.Unusable(f"git cannot read {sub}/{n} at {self.ref}; nothing was written")
                files[os.path.join(str(self.ledger), d, n) if d else os.path.join(str(self.ledger), n)] = t
        return led, LBL.Ledger(str(self.ledger), files, True)

    def xrepo_refused(self, value: str | None, was: str = "") -> bool:
        """A ``<repo>#TD-n`` this Blocked by value adds (not in ``was``) whose roster repo was read and has
        no such entry (TD-153's missing) is refused, each one said, saying to fetch there — unless an open PR in
        that repo adds the entry's file (TD-246): then it is written with a note naming the PR. The block holds, since a
        missing entry never lifts, and ``--check`` flags it until the PR merges and the clone is fetched."""
        had, refused = set(parse_blocked(was)[0]), False
        for item in parse_blocked(value or "")[0]:
            m = XREPO_ITEM_RE.match(item.strip())
            if not m or item in had:
                continue
            repo_root, _ = self.roster._find(m.group(1))
            if repo_root is None:   # not read here, so not known to be missing
                continue
            st = self.roster.state(repo_root, m.group(2), m.group(1))
            if st["missing"]:
                pr, why = adding_pr(repo_root, (info := self.roster._repo(repo_root))["rel"], m.group(2), info["prefixes"])
                if pr:
                    self.say(self.cmd, f"note — Blocked by {item}: {st['why']}, but {m.group(1)}'s open PR {pr} "
                                       f"adds it; written, and the block holds until that PR merges there and "
                                       f"`git -C {repo_root} fetch` reads it (TD-246)", 0)
                    continue
                self.say(self.cmd, f"refused — Blocked by {item}: {st['why']}, and {why}; if it was filed "
                                   f"since, `git -C {repo_root} fetch` and run again (cadence.md §2.4.2)", 1)
                refused = True
        return refused

    def refused(self, tid: str, name: str, entry: str, with_ids: bool = True, notes: bool = True) -> bool:
        """Whether ``entry``, written as ``name``, brings a flag the gate fails (or a prose wait on itself);
        each refusal said, and with ``notes`` each new ℹ line."""
        return self.refused_changes(tid, {self.ledger / name: entry}, with_ids, notes)

    def refused_changes(self, tid: str, changes: Mapping[Path, str | None], with_ids: bool = True,
                        notes: bool = True, said: str = "") -> bool:
        """``refused()`` for several files at once, each written with its text or removed (None) — a move.
        ``said``: a refusal already printed, whose flags are not said again (TD-313)."""
        io = _read_once(self.io)
        before = _gate_flags(self.ledger, io, self.ref, self.then, self.roster, with_ids, self.today)
        after = _gate_flags(self.ledger, _overlay(io, changes), self.ref, self.then, self.roster, with_ids, self.today)
        refuse, info = _introduced(before, after, tid)
        refuse = [r for r in refuse if not said or r["text"].lstrip("⚠ℹ ") not in said]
        for r in info if notes else []:
            self.say(self.cmd, f"note — {r['text']}", 0)
        for r in refuse:
            self.say(self.cmd, f"refused — {r['text']}", 1)
        return bool(refuse)


def _gives_ours(w: _Writer, cmd: str) -> bool:
    """Whether the ids the counter gives now can be written here (TD-358): it spells them with the current prefix of
    ``origin/<default>``, which a branch cut before the repo took that name does not list. Said before an id is taken."""
    now = I.names(w.then[0])[0] if w.then else w.names[0]
    if now in w.names:
        return True
    w.say(cmd, f"{w.ref}'s ledger gives its ids as {now}-n, and the `Prefix:` line of {w.ledger / LB.LEDGER_README} does not "
               f"list {now}: merge {w.ref} into this branch first. No id was taken and nothing was written", 2)
    return False


def _one_of(values: Sequence[str]) -> str:
    return f"{', '.join(values[:-1])} or {values[-1]}"


# ledgerboard's own lists, so what --help says cannot drift from what the check takes (TD-350)
FIELD_VALUES = {"priority": _one_of([p.capitalize() for p in PRIORITIES]), "type": _one_of(TYPES)}


def _field_flags(ap: argparse.ArgumentParser, helps: Mapping[str, str]) -> None:
    helps = {**{dest: f"the {dest.capitalize()} field: {values}" for dest, values in FIELD_VALUES.items()}, **helps}
    for dest, name in NEW_FIELDS:
        ap.add_argument(f"--{dest.replace('_', '-')}", dest=dest, metavar=name.upper().replace(" ", "_"),
                        help=helps.get(dest, f"the {name} field"))
    ap.add_argument("--field", action="append", default=[], metavar="NAME=VALUE", help="a repo's own field; repeatable")


def _fields_given(ap: argparse.ArgumentParser, a: argparse.Namespace) -> list[tuple[str, str]]:
    """(name, value) for each field flag given, in NEW_FIELDS order, then the --field ones; a field
    named twice, in any spelling (``field_key``), is a usage error."""
    out = [(name, getattr(a, dest)) for dest, name in NEW_FIELDS if getattr(a, dest) is not None]
    for f in a.field:
        k, eq, v = f.partition("=")
        if not eq or not k.strip():
            ap.error(f"--field takes NAME=VALUE, not {f!r}")
        out.append((k.strip(), v))
    keys = [field_key(n) for n, _ in out]
    dup = sorted({k for k in keys if keys.count(k) > 1})
    if dup:
        ap.error(f"a field is given twice: {', '.join(dup)}")
    return out


def _field_value(fields: list[tuple[str, str]], key: str) -> str | None:
    """The value given for the field ``key`` (a ``field_key``), whatever its spelling, or None."""
    return next((v for n, v in fields if field_key(n) == key), None)


def _read_body(ap: argparse.ArgumentParser, flag: str, src: str) -> str:
    try:
        return sys.stdin.read() if src == "-" else Path(src).read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as e:
        ap.error(f"{flag}: cannot read {src} ({e.__class__.__name__})")


# the two rules a filing session meets first, said in --help (TD-313; cadence.md §2.3.1, ledgerboard's SPEC)
TITLE_HELP = ("the heading's title, in plain words: what is wrong or wanted, with no file path, code name, id or label, "
              "such as \"A stopped team's lanes gain work and nothing says so\"")
BOLD_HELP = ("no paragraph after its first may open in bold: `**Name:**` starts a section of its own, and any other bold "
             "opening is refused as a section's lead misspelled")


def question_refused(w: "_Writer", text: str) -> dict[str, str] | None:
    """The sections of a question file (TD-394), or None, said, where ledgerboard cannot read it or the rules for text a
    person reads refuse it. Its caveats and its Recommended are read as its context is."""
    try:
        got = LB.question_sections(text)
    except LB.Refused as e:
        w.say(w.cmd, f"refused, nothing was written — {e}", 1)
        return None
    return None if _person_text(w, w.cmd, **question_words(got)) else got


def question_words(got: dict[str, str]) -> dict[str, str | None]:
    """What ``person_text.problems()`` reads of a question file's sections."""
    return {"ask": got["ask"], "answers": got.get("answers"),
            "context": "\n\n".join(got[k] for k in ("context", "recommended", "caveats") if got.get(k)) or None}


def _given_take(w: "_Writer", typed: str) -> tuple[str, str | None] | int:
    """(an id taken from the counter already, at §2.2's width and with the prefix its take has; that take's nonce),
    or the exit code, said."""
    import ledger_next_id as X  # sibling SYNC script: the counter (it imports this one)
    n = I.number(typed)
    takes, why = X.counter_takes(w.root)
    if takes is None:
        return w.say(w.cmd, f"refused — {why}, so {I.spell(n, I.prefix(typed))}'s take cannot be named", 2)
    gave = takes.get(n)
    return X.tid(n, X.take_prefix(gave, w.names[0])), (gave or {}).get("take")


def _take_ids(w: "_Writer", count: int = 1, by: str | None = None) -> list[tuple[str, str | None]] | int:
    """``count`` new ids from the counter, each with its take's nonce, or 2, said: an id printed but not reserved is
    named with the command that reserves it."""
    cmd = [sys.executable, str(Path(__file__).with_name("ledger_next_id.py")), "--json", "--ledger", w.rel]
    r = subprocess.run(cmd + (["--count", str(count)] if count != 1 else []) + (["--by", by] if by else []), cwd=w.root,
                       capture_output=True, text=True, timeout=120, check=False)
    try:
        res = json.loads(r.stdout)
    except ValueError:
        res = {"ids": [], "why": (r.stderr.strip() or f"exit {r.returncode}")}
    if r.returncode == 3 and res.get("ids"):
        ids = res["ids"]
        one = len(ids) == 1
        claim = " and ".join(f"`ledger_next_id.py --claim {t}`" for t in ids)
        return w.say(w.cmd, f"{', '.join(ids)} {'was' if one else 'were'} printed but not reserved ({res.get('why')}) — nothing "
                            f"was written; reserve {'it' if one else 'them'} with {claim}, then run again with "
                            f"{' '.join(f'--id {t}' for t in ids)} (cadence.md §2.10.1)", 2)
    if r.returncode != 0 or not res.get("ids"):
        return w.say(w.cmd, f"no id was taken — {res.get('why')}", 2)
    return [(t, res.get("id_take")) for t in res["ids"]]


def _judged_text(tid: str, title: str, fields: list[tuple[str, str]], sections: list[tuple[str, str]]) -> str | None:
    """A new entry ``plan_new()`` refused, as text this script's own flags can still be read from (TD-313): a
    section that would not read back as given holds a stand-in, and Location, a section no flag reads, is left
    out. None where its title or a field is what cannot be written."""
    def reads(name: str, words: str) -> bool:
        try:
            return bool(LB.entry_text(tid, "x", [("Priority", "Low")], [(name, words)]))
        except LB.Refused:
            return False
    try:
        return LB.entry_text(tid, title, [(n, v) for n, v in fields if field_key(n) != "location"],
                             [(n, t if reads(n, t) else "refused above") for n, t in sections])
    except LB.Refused:
        return None


def _new_person_flags(ap: argparse.ArgumentParser) -> None:
    """``new``'s flags for a moved repo (TD-394): the entry filed with its question or its step, or with no number."""
    kinds = ap.add_mutually_exclusive_group()
    kinds.add_argument("--question", metavar="FILE", help="a repo at Ledgerboard: 4: file it with a question for the person, "
                       "read as `ledger.py ask --file` reads one; it needs its Fix and Done when, written for the answer")
    kinds.add_argument("--step", help="a repo at Ledgerboard: 4: file it with a step of the person's, one plain sentence, and "
                       "work left after it; it needs its Fix and Done when")
    kinds.add_argument("--last-step", help="a repo at Ledgerboard: 4: file work that is the person's alone, one plain sentence; it needs a "
                       "--title and a --why and no more, and their Done archives it")
    ap.add_argument("--look", action="store_true", help="with a step: a look, answered Works or Not right: <what>")
    ap.add_argument("--person", help="with a question or a step: who it is for; default: the one name the ledger's People: line lists")
    ap.add_argument("--due", metavar="YYYY-MM-DD", help="with a question or a step: the day it is wanted by")
    ap.add_argument("--doer", help="with a step: who could do it in the person's place, a repo or `team <team>`")
    ap.add_argument("--scope", help="with a question: the scope a delegate may answer it under")
    ap.add_argument("--unnumbered", action="store_true", help="a repo at Ledgerboard: 4: file it with no number, under unnumbered/, "
                    "where no id can be taken (a cloud session, a fork, a bot); ShiftLead's home or `gate_sweep.py --apply` gives it one")


def _new_person_refused(ap: argparse.ArgumentParser, a: argparse.Namespace, stepped: bool) -> int | None:
    """The exit code where ``new``'s flags do not go together, or do not go with the format of this repo's ledger
    (TD-394); None where they do."""
    given = [f for f, v in (("--question", a.question), ("--step", a.step), ("--last-step", a.last_step), ("--look", a.look or None),
                            ("--person", a.person), ("--due", a.due), ("--doer", a.doer), ("--scope", a.scope),
                            ("--unnumbered", a.unnumbered or None)) if v is not None]
    old = [f for f, v in (("--ask", a.ask), ("--answers", a.answers), ("--lifts", a.lifts),
                          ("--context", None if stepped else a.context)) if v is not None]
    if declares_moved(a.ledger):
        if old:
            return _Writer.say("new", f"refused — {', '.join(old)}: here a question is written whole by one writer, `ledger.py new "
                                      "--question FILE`, the file holding its **Ask:**, **Answers:**, **Lifts:** and "
                                      "**Context:**; nothing was written", 1)
    elif given and (w := _Writer.open("new", a.ledger)):
        return w if isinstance(w, int) else w.not_moved(", ".join(given))
    if (a.look or a.doer is not None) and not stepped:
        ap.error("--look and --doer are a step's: give --step or --last-step")
    if a.scope is not None and a.question is None:
        ap.error("--scope is a question's: give --question")
    if (a.due is not None or a.person is not None) and not stepped and a.question is None:
        ap.error("--due and --person go with --question, --step or --last-step")
    if a.unnumbered and (a.id or a.by):
        ap.error("--unnumbered takes no id, so no --id or --by goes with it")
    return None


def gate_by_hand(fields: Sequence[tuple[str, str]], asks: str, steps: str, was: str = "") -> list[str]:
    """What in header fields would write, in a moved repo, what a person's gate is made of, past its one writer (TD-394):
    a gate that Blocked by did not hold in ``was``, one of the gate's own fields, or a header Ask. The direct audit asks
    it of an entry with no number yet (``check_cadence.py``, TD-396)."""
    said = []
    then = LB.parse_gates(was, moved=True)
    now = LB.parse_gates(_field_value(list(fields), "blocked by") or "", moved=True)
    for kind, key, cmd in (("decision", "decisions", asks), ("step", "steps", steps)):
        had = {p.lower() for p in then[key]}
        said += [f"Blocked by gains {kind} ({p}): `ledger.py {cmd}` writes the gate and its words together" for p in now[key]
                 if p.lower() not in had]
    for name, _value in fields:
        key = field_key(name)
        if key == "ask":
            said.append(f"the Ask is `ledger.py {asks}`'s")
        elif key in dict(LB.GATE_SECTIONS):
            said.append(f"{name.strip()} is a section, not a header field: `ledger.py {steps if 'step' in key else asks}` writes it")
        elif key == "asks again":
            said.append("Asks again is the person's own Not yet: `ledger.py answer`")
        elif key in LB.GATE_FIELDS:
            said.append(f"{name.strip()} is a flag, --{key}, of `ledger.py {asks if key == 'scope' else steps}`"
                        + (f", `ledger.py {asks}` and `ledger.py set`" if key == "due" else ""))
    return said


def _gate_by_hand(w: _Writer, fields: Sequence[tuple[str, str]], asks: str, steps: str, was: str = "") -> int:
    """1, said, where ``gate_by_hand()`` finds something; 0 else."""
    said = gate_by_hand(fields, asks, steps, was)
    for s in said:
        w.say(w.cmd, f"refused — {s}; nothing was written", 1)
    return 1 if said else 0


def _write_unnumbered(w: _Writer, plan: "LBL.Plan") -> int:
    """An entry with no number, already judged, written (TD-394): 0, or 4."""
    for n in plan.info.get("notes", []):
        w.say("new", f"note — {n}", 0)
    try:
        written = LBL.apply(plan)
    except OSError as e:
        return w.say("new", f"the write failed: {e}", 4)
    print(*written, sep="\n")
    w.say("new", "it has no number yet, so nothing may name it and no session is offered it until it is given one", 0)
    return 0


def _new_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(prog="ledger.py new",
                                 description="file a new entry in a v2 ledger, in canonical form, its id from the counter")
    ap.add_argument("--title", required=True, help=TITLE_HELP)
    _field_flags(ap, {"added": "default: today", "status": "default: Open"})
    for s in ("why", "fix", "done-when"):
        ap.add_argument(f"--{s}", metavar="FILE", help=f"the {s.replace('-', ' ').capitalize()} section from a file, or - "
                        f"for stdin; {BOLD_HELP}")
    ap.add_argument("--ask", metavar="FILE", help="the Ask from a file, or - for stdin: one line, the question, written "
                    "with the entry beside its decision (<person>) gate, which --blocked-by gives (ledgerboard v3.2, TD-272)")
    ap.add_argument("--context", metavar="FILE", help="the Ask's context from a file, or - for stdin: its **Context:** "
                    "section, written right after the Ask (ledgerboard v3.3, TD-284); only with --ask, or a step")
    _new_person_flags(ap)
    _answer_flags(ap)
    ap.add_argument("--id", metavar="TD-n", help="file under an id already taken from the counter, instead of taking "
                    "one; the Id take line is written from that take, so never give it with --field")
    ap.add_argument("--by", help="the take's by (ledger_next_id.py --by), for a front end filing for its caller")
    ap.add_argument("--ledger", help="a v2 directory; default: docs/ledger/ at the work tree's top")
    return ap


def _new_flags_agree(ap: argparse.ArgumentParser, a: argparse.Namespace, stepped: bool) -> None:
    """A usage error where a flag ``new`` needs is not given, or one is given that goes with another."""
    if not a.priority and a.last_step is None:
        ap.error(f"--priority is required ({FIELD_VALUES['priority']})")
    if not a.why:
        ap.error("--why is required: the Why is the point of an entry (cadence.md §2.3)")
    if [a.why, a.ask, a.context, a.fix, a.done_when, a.question].count("-") > 1:
        ap.error("only one section can come from stdin")
    if a.context is not None and a.ask is None and not stepped:
        ap.error("--context is an Ask's context: give it with --ask")
    if a.id:
        a.id = _shaped(ap, a.id)


def _new_sections(ap: argparse.ArgumentParser, a: argparse.Namespace, stepped: bool,
                  answer_secs: Mapping[str, str]) -> tuple[list[tuple[str, str]], str | None]:
    """(the sections given, each a name and its text; a step's context, which the step's writer places beside it)."""
    sections = []
    step_context = None
    for name, src in (("Why", a.why), ("Ask", a.ask), ("Context", a.context), ("Answers", None), ("Lifts", None),
                      ("Fix", a.fix), ("Done when", a.done_when)):
        if name in answer_secs:
            sections.append((name, answer_secs[name]))
            continue
        body = _read_body(ap, f"--{name.lower().replace(' ', '-')}", src) if src is not None else ""
        if name == "Ask" and src is not None and not body.strip():
            ap.error("--ask is empty: an Ask with no words asks nothing")
        if name == "Context" and src is not None and not body.strip():
            ap.error("--context is empty: give the Ask's context, or leave --context out")
        if name == "Context" and stepped:   # the step's writer places it, beside its step
            step_context = body.strip() or None
            continue
        if body.strip():
            sections.append((name, body.strip()))
    if not sections or sections[0][0] != "Why":
        ap.error("--why is empty: the Why is the point of an entry (cadence.md §2.3)")
    return sections, step_context


class _NewEntry(NamedTuple):
    """One entry to be filed, as ``new`` was asked for it."""
    w: _Writer
    a: argparse.Namespace
    led: "LBL.Ledger"
    base: "LBL.Ledger | None"
    fields: list[tuple[str, str]]
    sections: list[tuple[str, str]]
    step: dict | None
    question: dict | None

    def plan(self, tid: str | None, take: str | None) -> "LBL.Plan":
        """The package writer's plan for the entry (TD-188): ``plan_new()`` writes the take's nonce as ``Id
        take``, and never ``Taken by`` (retired, step 4)."""
        plan = LBL.plan_new(self.led, tid, self.a.title, self.fields, self.sections, take=take, base=self.base,
                            resolve=self.w.roster.resolver, today=self.w.today, step=self.step, question=self.question,
                            person=self.a.person)
        if tid is not None and LB.canonical(_new_text(plan)) != _new_text(plan):
            raise LB.Refused("the entry would not be in canonical form")
        return plan


def _new_text(plan: "LBL.Plan") -> str:
    """The new entry's text, in ``plan_new()``'s plan."""
    return next(t for t in plan.changes.values() if t is not None)


def _new_refusals(w: _Writer, a: argparse.Namespace, fields: list[tuple[str, str]], sections: list[tuple[str, str]],
                  answers: str | None, step: dict | None, known: set[int]) -> list[int]:
    """The exit code of each refusal, said, that this script can tell before the package plans the entry."""
    codes = []
    if a.id and _num(a.id) in known:
        codes.append(w.say("new", f"{w.held[_num(a.id)]} is in the ledger or its archive already", 2))
    if _field_value(fields, "id take") is not None:
        codes.append(w.say("new", "refused — --field \"Id take=…\": new writes the Id take line itself, from the take "
                                  "that gave the id; leave it out (cadence.md §2.10.3)", 1))
    if _person_text(w, "new", title=a.title, ask=next((b for n, b in sections if n == "Ask"), None),
                    context=(step["context"] if step else None) or next((b for n, b in sections if n == "Context"), None),
                    answers=answers, step=step["sentence"] if step else None):
        codes.append(1)
    if w.xrepo_refused(_field_value(fields, "blocked by")):
        codes.append(1)
    return codes


def _new_judged(entry: _NewEntry, known: set[int], codes: list[int]) -> "LBL.Plan | int":
    """The entry's plan under --id's id where it is free, else a provisional one; or the exit code, said, where that is
    refused or ``codes``, the refusals so far, holds any."""
    w, a = entry.w, entry.a
    given = bool(a.id) and _num(a.id) not in known   # an id the ledger holds is another entry's: judge under a free one
    judge_id = I.spell(_num(a.id), I.prefix(a.id)) if given else I.spell(max(known, default=0) + 1, w.names[0])
    said, text, judged = "", None, len(codes)
    plan = None
    try:
        plan = entry.plan(None if a.unnumbered else judge_id, None)
        text = _new_text(plan)
    except LBL.Unusable as e:
        codes.append(w.say("new", str(e), 2))
    except LB.Refused as e:
        said = str(e)
        codes.append(w.say("new", f"refused — {said}", 1))
        text = _judged_text(judge_id, a.title, entry.fields, entry.sections)
    at = {w.ledger / f"{judge_id}.md": text} if plan is None or not a.unnumbered else {Path(p): t for p, t in plan.changes.items()}
    if text is not None and w.refused_changes(judge_id, at, with_ids=False, notes=False, said=said):  # notes once, below
        codes.append(1)
    if codes or plan is None:   # no plan: its refusal is among the codes
        under = f" ({judge_id} above is provisional)" if len(codes) > judged and not given and not a.unnumbered else ""
        return w.say("new", f"{'' if a.id or a.unnumbered else 'no id was taken and '}nothing was written{under}", max(codes))
    return plan


def _new_written(entry: _NewEntry) -> int:
    """The judged entry, written under --id's take or a new one."""
    w, a = entry.w, entry.a
    got = _given_take(w, a.id) if a.id else _take_ids(w, by=a.by)
    if isinstance(got, int):
        return got
    tid, take = got[0] if isinstance(got, list) else got
    plan = None
    try:
        plan = entry.plan(tid, take)
    except (LBL.Unusable, LB.Refused) as e:
        w.say("new", f"refused — {e}", 1)
    if plan is None or w.refused(tid, f"{tid}.md", _new_text(plan)):
        return w.say("new", f"{tid} is taken and nothing was written — fix the above, then run again with --id {tid}", 1)
    path = w.ledger / f"{tid}.md"
    if path.exists():
        return w.say("new", f"{path} exists — nothing was written", 2)
    try:
        LBL.apply(plan)
    except OSError as e:
        return w.say("new", f"the write failed: {e}", 4)
    print(path)
    return 0


def new(argv: list[str]) -> int:
    """``ledger.py new``: file one entry from flags, its id from the counter (TD-198). Every check that needs no
    id runs before any refusal ends the run, so one run names every problem it can read (TD-313)."""
    ap = _new_parser()
    a = ap.parse_args(argv)
    stepped = a.step is not None or a.last_step is not None
    if (code := _new_person_refused(ap, a, stepped)) is not None:
        return code
    _new_flags_agree(ap, a, stepped)
    answer_secs = _answer_sections(ap, a)
    question_text = _read_body(ap, "--question", a.question) if a.question is not None else None
    sections, step_context = _new_sections(ap, a, stepped, answer_secs)
    a.added = a.added if a.added is not None else datetime.now(timezone.utc).date().isoformat()
    a.status = a.status if a.status is not None else "Open"
    fields = _fields_given(ap, a)

    w = _Writer.open("new", a.ledger)
    if isinstance(w, int):
        return w
    if w.moved() and (code := _gate_by_hand(w, fields, "new --question FILE", "new --step or --last-step")):
        return code
    known = LB.heading_nums(w.text) | LB.heading_nums(w.arch)
    try:
        led, base = w.lb_ledgers()
    except LBL.Unusable as e:
        return w.say("new", str(e), 2)
    if (a.id and w.entry_id(a.id) is None) or (not a.unnumbered and not _gives_ours(w, "new")):
        return 2
    step = None if not stepped else {
        "sentence": a.step if a.last_step is None else a.last_step, "last": a.last_step is not None, "look": a.look,
        "context": step_context, "due": a.due, "doer": a.doer}
    question, codes = None, []
    # Everything but the take is judged first, under --id's id where it is free, else a provisional one, so a refusal spends no take; and every
    # check runs before any of them ends the run, so one run names every problem (TD-313).
    if question_text is not None:
        got = question_refused(w, question_text)
        if got is None:   # said, and the rest of the entry is judged without it
            codes.append(1)
        else:
            question = {"sections": got, "scope": a.scope, "due": a.due}
    codes += _new_refusals(w, a, fields, sections, answer_secs.get("Answers"), step, known)
    fields = [(n, v) for n, v in fields if field_key(n) != "id take"]   # new writes it itself: refused just above
    entry = _NewEntry(w, a, led, base, fields, sections, step, question)
    plan = _new_judged(entry, known, codes)
    if isinstance(plan, int):
        return plan
    return _write_unnumbered(w, plan) if a.unnumbered else _new_written(entry)


def _edit_refused_moved(cmd: str, a: argparse.Namespace) -> int:
    """In a moved repo (TD-394), 1, said, where ``set`` or ``edit`` is asked to write a question, a step or an answer,
    each of which has one writer there; 0 else."""
    ask, answer = f"`ledger.py ask {a.id} --file FILE`", f"`ledger.py answer {a.id} \"<label>\"`"
    if cmd == "set":
        words = [f for f, v in (("--ask", a.ask), ("--answers", a.answers), ("--lifts", a.lifts), ("--context", a.context))
                 if v is not None]
        roads = [f for f, v in (("--by", a.by), ("--answer", a.answer), ("--why", a.why), ("--override", a.override)) if v is not None]
        if words:
            return _Writer.say(cmd, f"refused — {', '.join(words)}: here a question is written whole by {ask}, the file holding "
                                    "its **Ask:**, **Answers:**, **Lifts:** and **Context:**, and a step by `ledger.py step`; "
                                    "nothing was written", 1)
        if a.override is not None or a.why is not None:
            return _Writer.say(cmd, f"refused — {', '.join(roads)}: no gate is overridden or handed to another person here. The "
                                    f"person answers it, or lifts the hold (`ledger.py answer {a.id} \"Lift the hold\"`), or says in their own words "
                                    "who should be asked, and the session that takes those words asks that person; nothing "
                                    "was written", 1)
        if roads:
            return _Writer.say(cmd, f"refused — {', '.join(roads)}: the person's answer is {answer}, from a session of their own; "
                                    "nothing was written", 1)
    elif cmd == "edit" and not a.remove and (key := LB._section_key(a.section)) != "covers" and key in dict(LB.GATE_SECTIONS):
        by = f"`ledger.py step {a.id}`" if "step" in key else f"{ask}, or a step's by `ledger.py step {a.id}`" if key == "context" else ask
        return _Writer.say(cmd, f"refused — {dict(LB.GATE_SECTIONS)[key]} is part of what the person is asked, which is written whole "
                                f"by {by}; nothing was written", 1)
    return 0


def _set_refused_moved(w: "_Writer", a: argparse.Namespace, given: list[tuple[str, str]]) -> int:
    """In a moved repo (TD-394), 1, said, where a ``set`` would put a person's gate on the entry or take one off, or
    give a day to an entry with none; 0 else."""
    was = _blocked_raw(w, a.id)
    if code := _gate_by_hand(w, given, f"ask {a.id} --file FILE", f"step {a.id}", was):
        return code
    then = LB.parse_gates(was, moved=True)
    if _field_value(given, "blocked by") is not None:
        now = LB.parse_gates(_field_value(given, "blocked by") or "", moved=True)
        gone = [f"{kind} ({p})" for kind, key in (("decision", "decisions"), ("step", "steps")) for p in then[key]
                if p.lower() not in {x.lower() for x in now[key]}]
        if gone:
            return w.say("set", f"refused — this Blocked by drops {', '.join(gone)}, which goes by the person's own `ledger.py "
                                f"answer {a.id} …`, by `ledger.py applied {a.id} --why …` once you have acted on their answer, or, a "
                                f"step you found done, by `ledger.py found {a.id} --why …`; keep it in --blocked-by. Nothing was written", 1)
    if a.due is None:
        return 0
    if not (then["decisions"] or then["steps"]):
        return w.say("set", f"refused — --due is the day an answer or a step is wanted by, and {a.id} waits on no person; nothing "
                            "was written", 1)
    if why := w.covered_by(a.id):
        return w.say("set", f"refused — {why}; nothing was written", 1)
    if a.due.strip() and not LB._real_day(a.due.strip()):
        return w.say("set", f"refused — --due is a date, YYYY-MM-DD, or empty, not {a.due!r}; nothing was written", 1)
    return 0


def _edit_parser(cmd: str) -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(prog=f"ledger.py {cmd}", description={
        "set": "set an open entry's header fields (an empty value removes one)",
        "note": "append a dated line (the UTC day) to an open entry's Log",
        "edit": "replace one section of an open entry (or add it where SPEC puts it)"}[cmd])
    ap.add_argument("id", metavar="TD-n")
    if cmd == "set":
        _field_flags(ap, {"location": "only an empty value, which removes a retired header Location: write the "
                                      "section with edit --section Location"})
        ap.add_argument("--title", help=f"{TITLE_HELP}; logged retitled: was \"<old>\" (ledgerboard v2.8, TD-265)")
        ap.add_argument("--by", help="who lifts the decision this Blocked by drops: that gate's person, from a "
                                     "session they started (never git's user.name)")
        ap.add_argument("--answer", help="the lifting answer (default Go): one of the covering board item's Lifts:")
        ap.add_argument("--why", help="a reassign's why (the Blocked by swaps one decision for another)")
        ap.add_argument("--override", metavar="WHY", help="lift the decision by override, --by anyone: its why")
        ap.add_argument("--ask", metavar="FILE", help="the entry's Ask section from a file, or - for stdin, written in "
                        "the same write as the decision (<person>) gate --blocked-by gives (ledgerboard v3.2, TD-272); "
                        "it rides on a field or --title, so an Ask already gated is rewritten with edit --section Ask")
        ap.add_argument("--context", metavar="FILE", help="the Ask's context from a file, or - for stdin: its **Context:** "
                        "section, right after the Ask (ledgerboard v3.3, TD-284); with --ask, or alone on an entry "
                        "that has an Ask")
        _answer_flags(ap)
        ap.add_argument("--due", metavar="YYYY-MM-DD", help="a repo at Ledgerboard: 4: the day the entry's question or step is "
                        "wanted by; an empty value takes it off")
    elif cmd == "note":
        ap.add_argument("words", help="the note, one line")
    else:
        ap.add_argument("--section", required=True, help="the section's name: Why, Fix, Done when, …")
        ap.add_argument("--from", dest="src", metavar="FILE", help=f"its new text from a file, or - for stdin; {BOLD_HELP}")
        ap.add_argument("--remove", action="store_true", help="remove the section, in place of --from: only one "
                        "named Title or as a header field (ledgerboard v2.8, TD-265), or the Ask, "
                        "Answers, Lifts or Context of an entry with no decision (v3.1, v3.6)")
    ap.add_argument("--ledger", help="a v2 directory; default: docs/ledger/ at the work tree's top")
    return ap


def _set_header(ap: argparse.ArgumentParser, a: argparse.Namespace, at: str) -> tuple[dict, list[tuple[str, str]]]:
    """(the fields and the title a ``set`` gives, as ``plan_edit()`` takes them; the field flags as given). ``at`` is the
    ``--ledger`` a command that an error names needs."""
    given = _fields_given(ap, a)
    kw: dict = {"fields": dict(given)}
    if a.due is not None:
        kw["fields"]["Due"] = a.due.strip()
    if (_field_value(given, "location") or "").strip():  # the writer would rewrite a header Location in place
        ap.error(f"Location is a section, not a header field: write it with `ledger.py edit {a.id} --section "
                 f"Location --from FILE{at}` (an empty --location removes a retired header field)")
    if a.title is not None:
        if not a.title.strip():
            ap.error("--title is empty: an entry keeps a title")
        if a.by is not None:
            ap.error("--title retitles, --by lifts a decision: give one")
        kw["title"] = a.title
    return kw, given


def _set_nothing(ap: argparse.ArgumentParser, a: argparse.Namespace, at: str) -> NoReturn:
    """The usage error of a ``set`` that gives nothing to set."""
    if a.ask is not None:  # the flag that was given, and the command that does it (TD-348)
        ap.error("--ask has no change to ride on: it is written beside another one. To rewrite the Ask of an entry "
                 f"that has its decision gate, run `ledger.py edit {a.id} --section Ask --from {shlex.quote(a.ask)}{at}`. "
                 "To add a gate with its Ask, give --blocked-by \"decision (<person>)\" too, after any "
                 "blockers it keeps")
    ap.error("give at least one field, --title, --context, --answers or --lifts, to set")


def _set_flags_agree(ap: argparse.ArgumentParser, a: argparse.Namespace, answer_secs: Mapping[str, str]) -> None:
    """A usage error where two flags of a ``set`` do not go together."""
    if answer_secs and a.by is not None:
        ap.error("--answers and --lifts write the entry's own answers, --by lifts a decision: give one")
    if a.ask == "-" and a.context == "-":
        ap.error("only one section can come from stdin")
    for flag, v in (("--answer", a.answer), ("--why", a.why), ("--override", a.override)):
        if v is not None and a.by is None:
            ap.error(f"{flag} is a gate route's: give --by, who answered")
    if a.override is not None and (a.answer is not None or a.why is not None):
        ap.error("--override is its own why: no --answer or --why with it")
    if a.why is not None and a.answer is not None:
        ap.error("--why is a reassign's and --answer a lift's: give one")


def _set_prose(ap: argparse.ArgumentParser, a: argparse.Namespace) -> dict[str, str]:
    """The Ask and the Context a ``set`` gives, read from their files."""
    kw = {}
    if a.ask is not None:
        if a.by is not None:
            ap.error("--ask writes a decision's Ask beside its gate, --by lifts one: give one")
        kw["ask"] = _read_body(ap, "--ask", a.ask).strip()
        if not kw["ask"]:
            ap.error("--ask is empty: an Ask with no words asks nothing")
    if a.context is not None:
        if a.by is not None:
            ap.error("--context writes an Ask's context, --by lifts a decision: give one")
        kw["context"] = _read_body(ap, "--context", a.context).strip()
        if not kw["context"]:
            ap.error("--context is empty: a section is never emptied by set")
    return kw


def _set_asked(ap: argparse.ArgumentParser, a: argparse.Namespace) -> tuple[dict, list[tuple[str, str]], dict[str, str]]:
    """(what a ``set`` is asked to write, as ``plan_edit()`` takes it; the field flags as given; its Answers and Lifts)."""
    at = f" --ledger {shlex.quote(a.ledger)}" if a.ledger else ""  # for a command an error names
    kw, given = _set_header(ap, a, at)
    answer_secs = _answer_sections(ap, a)
    if not kw["fields"] and a.title is None and a.context is None and not answer_secs:
        _set_nothing(ap, a, at)
    _set_flags_agree(ap, a, answer_secs)
    return {**kw, **_set_prose(ap, a)}, given, answer_secs


def _section_asked(ap: argparse.ArgumentParser, a: argparse.Namespace) -> dict:
    """What an ``edit`` is asked to write, as ``plan_edit()`` takes it."""
    if a.remove and a.src is not None:
        ap.error("--remove takes no --from: it removes the section")
    if a.remove:
        return {"section": a.section, "remove": True}
    if a.src is None:
        ap.error("give --from FILE|- with the section's text, or --remove")
    words = _read_body(ap, "--from", a.src).strip()
    if not words:
        ap.error("--from is empty: a section is never emptied by edit (--remove removes it)")
    return {"section": a.section, "words": words}


def _gate_refused_moved(w: _Writer, cmd: str, a: argparse.Namespace, given: list[tuple[str, str]]) -> int:
    """In a moved repo, 1, said, where a ``set`` or an ``edit --remove`` would change the gate that stands on the entry; 0
    else."""
    if cmd == "set":
        return _set_refused_moved(w, a, given)
    if cmd == "edit" and a.remove and w.gate_person(a.id) and (key := LB._section_key(a.section)) != "covers" \
            and key in dict(LB.GATE_SECTIONS):
        return w.say(cmd, f"refused — {dict(LB.GATE_SECTIONS)[key]} is part of what {w.gate_person(a.id)} is asked: `ledger.py ask` or "
                          f"`ledger.py step` writes {a.id}'s question or step again without it; nothing was written", 1)
    return 0


def _nothing_to_remove(w: _Writer, tid: str, name: str) -> int:
    """1, said, where the open entry has no section ``name`` for ``edit --remove`` to take off (TD-548), read as the writer
    reads it; 0 where it has one, and for what the writer itself refuses: no name, an archived entry, one it cannot read."""
    text, key, found = _entry_now(w, tid), LB._section_key(name), LB.entry_path(str(w.ledger), tid, w.io[0])
    if not text or not key or not found or Path(found).parent != w.ledger:
        return 0
    try:
        body = LB._entry_parts(text.replace("\r\n", "\n"))[2]
    except LB.Refused:
        return 0
    if any(lead is not None and LB._section_key(lead) == key for lead, _ in LB._entry_sections(body)):
        return 0
    return w.say("edit", f"refused — {tid} has no section named {name!r}, so there is nothing to remove; nothing was written", 1)


def _edit_written(w: _Writer, cmd: str, a: argparse.Namespace, kw: dict, given: list[tuple[str, str]],
                  answer_secs: dict[str, str]) -> int:
    """The edit ``kw`` holds, judged and written. ``answer_secs``: the Answers and Lifts a set gives, or the one section
    an edit gives."""
    kw["today"] = w.today  # v2.5 dates a gate a set adds
    if cmd == "set":
        prose = {"ask": kw.get("ask"), "context": kw.get("context"), "answers": answer_secs.get("Answers")}
    else:
        prose = {k: t for name, t in answer_secs.items() if (k := LB._section_key(name)) in ("ask", "context", "answers")}
    # a refusal here does not end the run: the write is still judged, and not made, so one run names every problem (TD-313)
    stop = _person_text(w, cmd, title=kw.get("title"), **prose)
    if cmd == "set":
        if w.xrepo_refused(_field_value(given, "blocked by"), _blocked_raw(w, a.id)):
            w.say(cmd, "nothing was written", 1)
            stop = True
        if a.by is not None:
            return _set_lift(w, a.id, kw["fields"], a.by, a.answer, a.why, a.override, judge=stop)
    code = _set_answers(w, a.id, kw, answer_secs, judge=stop) if cmd == "set" and answer_secs \
        else _lb_edit(w, cmd, a.id, kw, judge=stop)
    if code == 1:
        _say_answers_pair(w, a.id, answer_secs, a.ledger)
    return code


def edit(cmd: str, argv: list[str]) -> int:
    """``ledger.py set|note|edit TD-n …``: one edit of an open entry (TD-199), through ledgerboard's writer
    (``_lb_edit``, TD-216); a ``set`` that drops a ``decision (<person>)`` is the person's lift (``_set_lift``,
    TD-218)."""
    ap = _edit_parser(cmd)
    a = ap.parse_args(argv)
    a.id = _shaped(ap, a.id)
    if cmd == "edit":  # the writer drops ending colons and spaces: each check below reads the name it will write (TD-410)
        a.section = re.sub(r"[\s:]+\Z", "", a.section)
    if declares_moved(a.ledger) and (code := _edit_refused_moved(cmd, a)):
        return code
    given: list[tuple[str, str]] = []
    answer_secs: dict[str, str] = {}
    if cmd == "set":
        kw, given, answer_secs = _set_asked(ap, a)
    elif cmd == "note":
        kw = {"words": a.words}
    else:
        kw = _section_asked(ap, a)
        answer_secs = {a.section: kw["words"]} if "words" in kw else {}

    w = _Writer.open(cmd, a.ledger)
    if isinstance(w, int):
        return w
    if cmd == "set" and a.due is not None and not w.moved():
        return w.not_moved("--due")
    if (tid := w.entry_id(a.id)) is None:
        return 2
    a.id = tid
    if cmd == "edit" and a.remove and (code := _nothing_to_remove(w, tid, a.section)):
        return code
    if w.moved() and (code := _gate_refused_moved(w, cmd, a, given)):
        return code
    return _edit_written(w, cmd, a, kw, given, answer_secs)


def lift(argv: list[str]) -> int:
    """``ledger.py lift TD-n --gate "<gate>" --by <host> [--evidence <repo>#<n>|<repo>@<sha>]``: a host's lift
    (TD-219; ledgerboard's target design §4.2, §3.2): an ``event (<name>)`` whose check passed, with its evidence,
    or an ``until D`` that is reached, written by ledgerboard's ``plan_lift()`` (``lift_gate()``: the gate
    removed and a ``gate lifted`` Log line in its fixed shape). The gate sweep writes its lifts with it. A
    person's lift is ``set --by`` (TD-218) or the board's decide, never this: it takes no answer."""
    ap = argparse.ArgumentParser(prog="ledger.py lift", description="a host's lift of an event or until gate")
    ap.add_argument("id", metavar="TD-n")
    ap.add_argument("--gate", required=True, help='"event (<name>)" or "until YYYY-MM-DD"')
    ap.add_argument("--by", required=True, help="the host's token ([A-Za-z0-9_.@/-])")
    ap.add_argument("--evidence", help="an event's: <repo>#<n> (pr-merged) or <repo>@<sha>, where the check passed")
    ap.add_argument("--ledger", help="a v2 directory; default: docs/ledger/ at the work tree's top")
    a = ap.parse_args(argv)
    a.id = _shaped(ap, a.id)
    if a.gate.strip().lower().startswith("decision"):
        ap.error("a decision is lifted by its person: " + ("ledger.py answer" if declares_moved(a.ledger) else
                                                           "ledger.py set --by, or the board's decide"))
    w = _Writer.open("lift", a.ledger)
    if isinstance(w, int):
        return w
    if (tid := w.entry_id(a.id)) is None:
        return 2
    a.id = tid
    try:
        led, base = w.lb_ledgers()
        plan = LBL.plan_lift(led, a.id, a.gate, a.by, evidence=a.evidence, base=base, resolve=w.roster.resolver,
                             today=w.today)
    except LBL.Unusable as e:
        return w.say("lift", str(e), 2)
    except LB.Refused as e:
        return w.say("lift", f"refused, nothing written — {e}", 1)
    for n in plan.info.get("notes", []):
        w.say("lift", f"note — {n}", 0)
    try:
        LBL.apply(plan)
    except OSError as e:
        return w.say("lift", f"the write failed, every file restored: {e}", 4)
    print(LB.entry_path(str(w.ledger), a.id, w.io[0]))
    return 0


def _entry_now(w: "_Writer", tid: str) -> str | None:
    """The entry's text on disk, open or archived, or None for an unknown id: either is the writer's to refuse."""
    found = LB.entry_path(str(w.ledger), tid, w.io[0])
    return w.io[1](found) if found else None


def _blocked_raw(w: "_Writer", tid: str) -> str:
    """The open entry's Blocked by as written, or "" where there is none to read."""
    text = _entry_now(w, tid)
    return (LB.entries(text)[0]["blocked_raw"] or "") if text and LB.entries(text) else ""


def _answer_flags(ap: argparse.ArgumentParser) -> None:
    """``--answers`` and ``--lifts`` (TD-285, ledgerboard v3.3 SPEC *An entry's own answers*): the one-line
    ``**Answers:**`` and ``**Lifts:**`` sections the gate sweep offers on the entry's decide item."""
    ap.add_argument("--answers", metavar="'A | B (default) | C'", help="the entry's own answers, one line, each "
                    "'<label> — <who does what>': the gate sweep offers them in place of Go | Not yet (ledgerboard v3.3)")
    ap.add_argument("--lifts", metavar="'A | B'", help="which of --answers lift the gate, one line (none given: Go lifts)")


def _answer_sections(ap: argparse.ArgumentParser, a: argparse.Namespace) -> dict[str, str]:
    """{Answers, Lifts: the one line given}; an empty or multi-line value is a usage error."""
    out = {}
    for name, v in (("Answers", a.answers), ("Lifts", a.lifts)):
        if v is None:
            continue
        if not v.strip():
            ap.error(f"--{name.lower()} is empty: give the {name.lower()}, or leave --{name.lower()} out")
        if "\n" in v.strip():
            ap.error(f"--{name.lower()} is one line (ledgerboard v3.3: the field is one line)")
        out[name] = v.strip()
    return out


def _with_answers(w: _Writer, led: "LBL.Ledger", base: "LBL.Ledger | None", tid: str, kw: dict, secs: Mapping[str, str],
                  path: str) -> str:
    """The text of the entry at ``path`` with ``_set_answers()``'s whole edit made."""
    new = led.files[path]
    if kw.get("fields") or any(k in kw for k in ("title", "ask", "context")):
        new = _text_after(LBL.plan_edit(led, "set", tid, base=base, resolve=w.roster.resolver, **kw), path, new)
    fields = tuple(LB.declared(led.texts()[0])[0])
    for name in ("Lifts", "Answers"):  # each placed where the package puts a new section; Answers then reads first
        if name in secs:
            new = LB.edit_entry(new, "edit", section=name, words=secs[name], today=kw["today"],
                                declared_fields=fields)
    return new


def _set_answers(w: _Writer, tid: str, kw: dict, secs: dict[str, str], judge: bool = False) -> int:
    """``set … --answers A [--lifts L]`` (TD-285): the package's ``set`` (fields, title, Ask, Context) where any is
    given, then the entry's ``**Lifts:**`` and ``**Answers:**`` sections written by its ``edit_entry()``, and the
    whole judged once by its ``gate()`` — one write, since an Answers whose labels hold no Go is refused
    (``answers-unusable``) until its Lifts names one. 1 refused, 2 unusable, 4 the write failed. ``judge``: refused
    already, so judged for its other refusals and not written (TD-313)."""
    out, path = None, ""   # out: the whole edit, once made — what the gate and this script's own flags read
    try:
        led, base = w.lb_ledgers()
        path, archived = led.entry_file(tid)
        if archived:
            raise LBL.Unusable(f"{tid} is archived ({path}): it is edited only once reopened")
        text = led.files[path]
        out = _with_answers(w, led, base, tid, kw, secs, path)
        notes = LBL.gate(led, {path: out}, base=base, resolve=w.roster.resolver, today=kw["today"])
    except LBL.Unusable as e:
        return w.say("set", str(e), 2)
    except LB.Refused as e:
        w.say("set", f"refused — {e}", 1)
        if out is not None:
            w.refused_changes(tid, {Path(path): out}, notes=False, said=str(e))
        return w.say("set", f"nothing was written to {LB.entry_path(str(w.ledger), tid, w.io[0])}", 1)
    if out != text and w.refused_changes(tid, {Path(path): out}, notes=False):
        return w.say("set", f"nothing was written to {LB.entry_path(str(w.ledger), tid, w.io[0])}", 1)
    if judge:
        return 1
    for n in notes:
        w.say("set", f"note — {n}", 0)
    if out != text:
        try:
            LBL.apply(LBL.Plan("set", None, {path: out}, {"id": tid, "notes": notes}))
        except OSError as e:
            return w.say("set", f"the write failed, every file restored: {e}", 4)
    print(LB.entry_path(str(w.ledger), tid, w.io[0]))
    return 0


def _say_answers_pair(w: _Writer, tid: str, given: Mapping[str, str], ledger: str | None) -> None:
    """After a refused write that gave one of an entry's Answers and Lifts and not the other, where the two would not
    agree: the command that writes both (TD-359). They disagree when a label the Lifts names (``Go`` with no Lifts)
    is none of the answers' labels, in any case and spacing. A Lifts that adds a mark or a consequence to a label it
    shares with the answers (``Yes (default)``) is refused too, but is cured alone, so its label is read as theirs."""
    new = {k: LB.COMMENT_RE.sub("", v) for name, v in given.items() if (k := LB._section_key(name)) in LB.ANSWER_FIELDS}
    text = _entry_now(w, tid)
    if len(new) != 1 or text is None:
        return
    try:
        body = LB._entry_parts(LB.COMMENT_RE.sub("", text))[2]
    except LB.Refused:  # an entry no writer can change, both together or not: the refusal just printed says why
        return
    had = [(k, LB._answer_value(" ".join(sec.split()))) for lead, sec in LB._entry_sections(body)
           if lead is not None and (k := LB._section_key(lead)) in LB.ANSWER_FIELDS]
    if len(dict(had)) != len(had):  # a section twice: `set` with both is refused too, and says so
        return
    labels = {k: {" ".join(LB.split_answer(x)[0].split()).lower() for x in LB.parse_answers_value(v)}
              for k, v in {"lifts": "Go", **dict(had), **new}.items()}
    if labels["lifts"] - labels.get("answers", set()):
        at = f" --ledger {shlex.quote(ledger)}" if ledger else ""
        w.say(w.cmd, "the Answers and the Lifts change together: "
                     f"`ledger.py set {tid} --answers '…' --lifts '…'{at}` writes both at once", 1)


def _set_text(led: "LBL.Ledger", tid: str, kw: dict) -> dict[Path, str] | None:
    """A ``set`` that ``plan_edit()`` refused, as the {file: text} this script's own flags can still be read from
    (TD-313): its fields and its Ask. None for a gate route's, for a Blocked by that drops a decision with no --by
    (its Ask would read as having no gate, which the lift it needs does not), or where one of those is what cannot
    be written."""
    if kw.get("by") is not None:
        return None
    try:
        path, _ = led.entry_file(tid)
        out = led.files[path]
        value = _field_value(list((kw.get("fields") or {}).items()), "blocked by")
        if value is not None:
            kept = {" ".join(g.split()).lower() for g in LBL._decisions(value)}
            if any(" ".join(g.split()).lower() not in kept for g in LBL._decisions(LB.entries(out)[0]["blocked_raw"])):
                return None
        if kw.get("fields"):
            out = LB.edit_entry(out, "set", fields=kw["fields"], today=kw["today"])
        if kw.get("ask") is not None:
            out = LB.edit_entry(out, "edit", section="Ask", words=kw["ask"], today=kw["today"])
    except (LBL.Unusable, LB.Refused):
        return None
    return {Path(path): out}


def _text_after(plan: "LBL.Plan", path: str, was: str) -> str:
    """The text of the entry at ``path`` once ``plan`` is made: ``was`` where the plan leaves the file alone. Unusable where
    the plan removes the file, which no edit of an entry in its place does."""
    text = plan.changes.get(path, was)
    if text is None:
        raise LBL.Unusable(f"{path}: the edit would remove the file it is to change")
    return text


def _item_id(item: "LB.BoardItem") -> str:
    """The board item's id, by which the board writer finds it. Refused where it has none: a v2 board's item whose
    leading date is no day, on a board that writer does not write."""
    if item.id is None:
        raise LB.Refused(f"the board item {item.words[:80]!r} has no id, since its board is still v2 and the date it "
                         "opens with cannot be read: split the board first (board.py split)")
    return item.id


def _lb_plan(w: _Writer, cmd: str, tid: str, kw: dict, notes: bool = True) -> "LBL.Plan | int":
    """One edit planned by ledgerboard's ``plan_edit()`` (TD-216): the package reads, edits and gates against
    the ledger at origin/<default> (``check()``, with this machine's roster resolving cross-repo items); a
    ``set`` is judged here too, as ``new`` is (``refused_changes()``: the prose waits and id flags the package
    does not read), after a refusal of the package's too, so both are named at once (TD-313). The plan, or the
    exit code, said: 1 refused, 2 unusable."""
    try:
        led, base = w.lb_ledgers()
        plan = LBL.plan_edit(led, cmd, tid, base=base, resolve=w.roster.resolver, **kw)
    except LBL.Unusable as e:
        return w.say(cmd, str(e), 2)
    except LB.Refused as e:
        w.say(cmd, f"refused — {e}", 1)
        if cmd == "set" and (changes := _set_text(led, tid, kw)):
            w.refused_changes(tid, changes, notes=False, said=str(e))
        return w.say(cmd, f"nothing was written to {LB.entry_path(str(w.ledger), tid, w.io[0])}", 1)
    if cmd == "set" and plan.changes and w.refused_changes(
            tid, {Path(p): t for p, t in plan.changes.items()}, notes=False):
        return w.say(cmd, f"nothing was written to {LB.entry_path(str(w.ledger), tid, w.io[0])}", 1)
    for n in plan.info.get("notes", []) if notes else []:
        w.say(cmd, f"note — {n}", 0)
    return plan


def _lb_edit(w: _Writer, cmd: str, tid: str, kw: dict, judge: bool = False) -> int:
    """``set``/``note``/``edit`` through ``_lb_plan()``, then written; the date is the UTC day. Exit by the
    package's table: 1 refused, 2 unusable, 4 the write failed. ``judge`` as in ``_set_answers()``."""
    plan = _lb_plan(w, cmd, tid, kw, notes=not judge)
    if isinstance(plan, int):
        return plan
    if judge:
        return 1
    try:
        LBL.apply(plan)
    except OSError as e:
        return w.say(cmd, f"the write failed, every file restored: {e}", 4)
    print(LB.entry_path(str(w.ledger), tid, w.io[0]))
    return 0


def _person_text(w: "_Writer", cmd: str, *, title: str | None = None, ask: str | None = None,
                 context: str | None = None, answers: str | None = None, step: str | None = None) -> bool:
    """TD-268: the person-text rules on what this write gives a person to read (``person_text.py``): a title
    (rule 3), an Ask or a step (rule 1, its context rule 4 — the ``**Context:**`` section too, TD-284) and an Answers
    (rule 2), the people the board's ``People:`` names, or a moved repo's ledger's (TD-394). Every problem is printed;
    True when one refuses the write."""
    try:
        fls, fread = fs_io()
        people = LB.ledger_people(w.text) if w.moved() else \
            LB.board_people(_board_in(((lambda p: fls(str(w.root / p))), (lambda p: fread(str(w.root / p))))))
    except (OSError, ValueError, LB.Refused) as e:  # a board the reader refuses: no names, the rules still run
        print(f"ledger: {cmd}: note — the board's People: names were not read ({e}); a person's name does not "
              "count as who acts", file=sys.stderr)
        people = None
    people = [n for n in people or [] if n.strip()]  # a People: line with an empty name is the board's problem
    refused = False
    for what, got in PT.problems(people, title=title, ask=ask, context=context, answers=answers, step=step):
        refused = PT.report(f"ledger: {cmd}", what, got) or refused
    if refused:
        print(f"ledger: {cmd}: nothing was written — text a person reads is one plain sentence, an answer says who "
              "acts, a title is plain words (cadence.md §2.3.4)", file=sys.stderr)
    return refused


BOARD_REL = "docs/user_attention.md"  # a repo's board (§3.4): the stub naming its v3 directory, or a v2 board — a path
# passed to load_board() (and to board.py's writers), never read as text here (ledgerboard v3.0, TD-263)


def _board_in(io: tuple[LB.Ls, LB.Read]) -> LB.Board:
    """The board in the tree ``io`` reads, whole: at ``LB.BOARD_DIR`` where the tree holds that directory, else at
    ``BOARD_REL`` (a v2 board and its archive, or a stub naming the directory) — ``form`` None when there is none."""
    return LB.load_board(LB.BOARD_DIR if io[0](LB.BOARD_DIR) is not None else BOARD_REL, *io)


def _boards(w: _Writer) -> tuple[list[tuple], dict[str, str], str]:
    """What ``covers()`` reads for the ``set`` lift (TD-218; ledgerboard's target design §1.1): this repo's own
    board as the working tree holds it, then every other roster repo's board at its origin/<default>, in
    ``origin_key`` order — ``[(origin_url, basename, Board)]``, each read whole through ``load_board()`` (v3.0: a
    v3 directory, or a v2 board and its archive) — with {board name: the repo the ``; board <repo>`` Log text
    names, its lowercased ``origin_path`` else its basename} and this repo's."""
    def origin(root: Path) -> str:
        return (_git(root, "remote", "get-url", "origin") or "").strip()

    def named(url: str, root: Path) -> tuple[str, str]:
        return LB.origin_key(url) or root.name, LB.origin_path(url) or root.name

    fls, fread = fs_io()
    url = origin(w.root)
    own = (url, w.root.name, _board_in(((lambda p: fls(str(w.root / p))), (lambda p: fread(str(w.root / p))))))
    key, repo = named(url, w.root)
    names = {key: repo}
    others = []
    for root in N.read_registry() or []:
        if root.resolve() == w.root.resolve() or not root.is_dir():
            continue
        u = origin(root)
        io = git_io(root, f"origin/{N.default_branch(root)}", "docs")
        if io is None:
            continue
        board = _board_in(io)
        if board.form is None:
            continue
        k, r = named(u, root)
        if k in names:
            continue
        names[k] = r
        others.append((u, root.name, board))
    others.sort(key=lambda b: (0, LB.origin_key(b[0])) if LB.origin_key(b[0]) else (1, b[1].lower()))  # §3.2: no origin last
    return [own, *others], names, repo


class _Dropped(NamedTuple):
    """The one decision that a ``set --by`` takes off an entry's Blocked by, and the entry."""
    led: "LBL.Ledger"
    path: str
    text: str
    gate: str
    to: str | None   # the decision that takes its place, in a reassign


def _dropped_gate(w: _Writer, tid: str, fields: dict) -> _Dropped | int:
    """What ``fields`` drop from the open entry, or 2, said, where it is not one decision, swapped for one at most."""
    try:
        led, _ = w.lb_ledgers()
        path, archived = led.entry_file(tid)
    except LBL.Unusable as e:
        return w.say("set", str(e), 2)
    if archived:
        return w.say("set", f"{tid} is archived ({path}) — a gate is lifted only on an open entry", 2)
    text = led.files[path]
    was = LBL._decisions(LB.entries(text)[0]["blocked_raw"])
    value = _field_value(list(fields.items()), "blocked by")
    now = LBL._decisions(value) if value is not None else was
    norm = lambda g: " ".join(g.split()).lower()  # noqa: E731
    gone = [g for g in was if norm(g) not in {norm(x) for x in now}]
    added = [g for g in now if norm(g) not in {norm(x) for x in was}]
    if len(gone) != 1:
        return w.say("set", f"--by lifts one decision this Blocked by drops; it drops {len(gone)} "
                            f"({', '.join(was) or 'the entry has none'}) — lift them one at a time", 2)
    if len(added) > 1:
        return w.say("set", "a reassign replaces one decision by one other: set them one at a time", 2)
    return _Dropped(led, path, text, gone[0], added[0] if added else None)


def _route_refused(w: _Writer, to: str | None, why: str | None, override: str | None, refusal: str | None) -> int:
    """The exit code, said, where the gate route asked for is not this session's to take (``refusal``: it is not a
    person's own), or its flags do not go with it; 0 else."""
    if refusal and (to or override is not None or why is not None):  # a reassign or an override: the person's own
        return w.say("set", f"refused — {refusal}; nothing was written. A reassign or an override is made from the "
                            "person's own session (cadence.md §2.4.9)", 1)
    if to and override is not None:
        return w.say("set", "--override drops the decision; a Blocked by that swaps it for another is a reassign "
                            "(--why)", 2)
    if why is not None and not to and override is None:
        return w.say("set", "--why is a reassign's: a lift takes --answer, or --override with its why", 2)
    return 0


def _recorded_lift(w: _Writer, tid: str, was: _Dropped, person: str, by: str, label: str, refusal: str | None) -> str | int | None:
    """Where the session is not a person's own (``refusal``), the person's answer already recorded on the default branch,
    which is theirs, whoever applies it (TD-260), or 1, said, where there is none; None for a person's own session."""
    import agent_sessions  # the session adapter: what the board's record holds
    if refusal is None:
        return None
    text, gate = was.text, was.gate
    if by != person:
        return w.say("set", f"refused — {refusal}; a session applies only {person}'s own recorded answer "
                            f"(--by {person}); nothing was written (cadence.md §2.4.8)", 1)
    recorded = agent_sessions.recorded_answer(w.root, text, gate, label, w.ref)
    if recorded is None:
        return w.say("set", f"refused — {refusal}, and the board at {w.ref} records no answer {label!r} by "
                            f"{person} to {I.spell(_num(tid), I.prefix(tid))} {gate} (an open decide item whose Context names it, "
                            "Decided: by them since the gate was added; one dated the day before it counts only west of "
                            "UTC, and not where the Log ended an earlier round of the gate on that day or later); "
                            "nothing was written. Leave the lift to them (cadence.md §2.4.7, §2.4.8)", 1)
    return recorded


class _Covering(NamedTuple):
    """The board item a lift answers, or None; whether it is on this repo's own board; and the Log's suffix for it."""
    item: "LB.BoardItem | None"
    own: bool
    suffix: str | None


def _covering_item(w: _Writer, tid: str, text: str, gate: str, label: str) -> _Covering | int:
    """The item picked among those covering the gate, or 1, said, where ``label`` cannot answer it."""
    try:
        boards, names, repo = _boards(w)
        got = [(b, it) for b, it, st in LB.covers(text, gate, boards, repo) if st in ("open", "decided")]
    except LB.Refused as e:
        return w.say("set", f"refused — the board items for {gate}: {e}", 1)
    own = LB.origin_key(boards[0][0]) or boards[0][1]
    order = [LB.origin_key(b[0]) or b[1] for b in boards]
    me = _num(tid)

    def rank(t: tuple) -> tuple:
        b, it = t
        ref = LB._item_gate(it)[0] or ""
        direct = "#" not in ref and ID_ITEM_RE.match(ref) is not None and _num(ref) == me
        # ties: the item's id, ascending — its Added day first, so the oldest (v3.0, TD-098's F452)
        return (order.index(b) if b in order else len(order), not (b == own and direct), it.id or "")
    pick = min(got, key=rank) if got else None
    if pick is not None and pick[0] == own and "#" in (LB._item_gate(pick[1])[0] or ""):
        return w.say("set", f"refused — the covering item names this entry as another repo's "
                            f"({LB._item_gate(pick[1])[0]}), which the board writer will not answer here: "
                            f"write its Context as a bare {I.spell(_num(tid), I.prefix(tid))} first, "
                            f"then lift — nothing was written: {pick[1].id} {pick[1].words[:80]!r}", 1)
    said = {label}   # another repo's board has the entry's answers with their ids qualified (qualify_item()): either lifts
    if pick is not None and pick[0] != own:
        said.add(qualify(label, repo, w.names))
    if pick is not None and not any(LB._lifting(x, pick[1].lifts, pick[1].answers) for x in said):
        return w.say("set", f"refused — {label!r} does not lift the covering item (its Lifts: "
                            f"{', '.join(pick[1].lifts or ['Go'])}): {pick[1].id} {pick[1].words[:80]!r}", 1)
    suffix = ("no board item" if pick is None else None if pick[0] == own else f"board {names.get(pick[0], pick[0])}")
    return _Covering(pick[1] if pick else None, pick is not None and pick[0] == own, suffix)


def _put_back(path: str, text: str, boards: Mapping[str, str | None] | None = None) -> OSError | None:
    """The entry's file as it was before the gate route's write, and each board file of ``boards`` (None: it was not
    there); why that failed, or None."""
    from ledgerboard import board as LBB
    try:
        LBL.apply(LBL.Plan("set", None, {path: text}, {}))
        if boards is not None:
            LBB.write(boards)
    except OSError as e:
        return e
    return None


def _lift_note(w: _Writer, tid: str, recorded: str, path: str, text: str) -> int:
    """The Log's line naming the answer a lift carried out, beside the lift's own (TD-260): 0, or the exit code, said,
    with the entry put back to ``text``."""
    note = _lb_plan(w, "note", tid, {"words": f"lifted by a session on {recorded}",
                                     "today": w.today})
    try:
        if isinstance(note, int):
            raise OSError("the note was refused")
        LBL.apply(note)
    except OSError as e:
        if e2 := _put_back(path, text):
            return w.say("set", f"the Log note failed ({e}), and putting {path} back failed: {e2}", 4)
        return w.say("set", f"refused — the Log note naming the answer: {e}; {path} put back, nothing was "
                            "written", 1)
    return 0


def _lift_on_board(w: _Writer, item: "LB.BoardItem", label: str, by: str, was: _Dropped) -> int:
    """The board half of a lift already written to the ledger: ``item`` answered, or the entry put back."""
    from ledgerboard import board as LBB
    path, text, gate = was.path, was.text, was.gate
    board = str(w.root / BOARD_REL)
    try:
        bplan = LBB.plan_edit(board, "decide", _item_id(item), answer=label, by=by, board_only=True, ledger=str(w.ledger))
        written = LBB.apply(bplan)
    except (LB.Refused, LBL.Unusable, OSError) as e:
        if e2 := _put_back(path, text):
            return w.say("set", f"the board refused ({e}), and putting {path} back failed: {e2}", 4)
        return w.say("set", f"refused — the board half: {e}; {path} put back, nothing was written", 1)
    if "left_open" in bplan.info:   # v2.7: a shared item still asking about other parts — the board is not written
        w.say("set", f"note — the board item {item.id} is left open, unanswered: "
                     f"{', '.join(bplan.info['left_open'])} still carry {gate}; nothing was written to {board}", 0)
    print(path)
    for p in written:   # only what the board half wrote (ledgerboard TD-067 plan, *Consumers*)
        print(p)
    return 0


def _lift_written(w: _Writer, tid: str, was: _Dropped, cover: _Covering, kw: dict, plan: "LBL.Plan", recorded: str | None) -> int:
    """A judged lift written: the ledger, then the Log's note of the answer it carries out, then this repo's board."""
    item = cover.item if cover.own else None
    if item is not None:
        after = _parts_after(was.led, item, {was.path: _text_after(plan, was.path, was.text)})
        if not LB.closes(item, kw["answer"], after):   # it still asks about other parts: answered, left open
            again = _lb_plan(w, "set", tid, {**kw, "suffix": "shared board item left open"})
            if isinstance(again, int):
                return again
            plan = again
    try:
        LBL.apply(plan)
    except OSError as e:
        return w.say("set", f"the write failed, every file restored: {e}", 4)
    if recorded and (code := _lift_note(w, tid, recorded, was.path, was.text)):
        return code
    if item is None:
        print(was.path)
        return 0
    return _lift_on_board(w, item, kw["answer"], kw["by"], was)


def _set_lift(w: _Writer, tid: str, fields: dict, by: str, answer: str | None, why: str | None = None,
              override: str | None = None, judge: bool = False) -> int:
    """``set TD-n --blocked-by … --by <person> [--answer <label>]``: the person's lift of the one
    ``decision (<person>)`` the new Blocked by drops (ledgerboard's target design §1.1, §3.1; TD-218). Refused
    unless the running session is a person's own (``agent_sessions.person_session_refusal()``), or (TD-260) the
    lift carries out the gate's person's answer already recorded on the board at origin/<default>
    (``agent_sessions.recorded_answer()``; ``--by`` that person), and then a ``note`` beside the Log's lift line
    names the record; a reassign or an override has no such route. The covering
    board item is picked (``covers()``, open or decided: this repo's own board first — the item whose Context
    names the entry, else the lowest item id — then the other roster boards in ``origin_key`` order), the
    answer must be one of its ``Lifts:`` (``Go`` when it has none), and the Log's suffix follows from it:
    none, the item on this board answered by ``board.py decide --board-only`` (the same label and ``by``);
    ``shared board item left open`` when it still asks about other parts (v2.7: the board half then writes
    nothing — ``paths: []``, ``left_open`` — which is a success: only the ledger path is printed, and the item
    left open is said on stderr);
    ``board <repo>`` when it is another repo's (nothing written there: the gate sweep audits it);
    ``no board item`` when nothing covers. The ledger is written first and the board after it (the board
    writer reads the ledger as it stands to decide the close); a board refusal puts the entry back. Nothing
    is committed: the caller's PR carries both files, and takes ordinary review (it is no carve-out lift).
    A reassign (one decision swapped for another, ``--why``) and an override (``--override``) are
    ``_set_moved()``'s. ``judge`` as in ``_set_answers()``."""
    import agent_sessions  # the session adapter: who is running this
    label = " ".join((answer or "Go").split())
    was = _dropped_gate(w, tid, fields)
    if isinstance(was, int):
        return was
    refusal = agent_sessions.person_session_refusal()
    if code := _route_refused(w, was.to, why, override, refusal):
        return code
    if was.to or override is not None:
        return _set_moved(w, tid, fields, by, was.gate, was.to, why, override, was.led, was.path, was.text, judge)
    person = was.gate[len("decision ("):-1]
    by = person if " ".join(by.split()).lower() == person.lower() else by   # the Log and the board spell it as the gate does
    recorded = _recorded_lift(w, tid, was, person, by, label, refusal)
    if isinstance(recorded, int):
        return recorded
    cover = _covering_item(w, tid, was.text, was.gate, label)
    if isinstance(cover, int):
        return cover
    kw = {"fields": fields, "by": by, "answer": label, "suffix": cover.suffix}
    plan = _lb_plan(w, "set", tid, kw, notes=not judge)
    if isinstance(plan, int):
        return plan
    return 1 if judge else _lift_written(w, tid, was, cover, kw, plan, recorded)


def _person_board(boards: list[tuple], person: str) -> int | None:
    """The index in ``boards`` (``_boards()``'s order: this repo's, then the roster's by ``origin_key``) of
    *the person's board* (ledgerboard's target design §3.2): the first whose ``People:`` lists them, or None."""
    for i, b in enumerate(boards):
        if person.lower() in {x.lower() for x in LB.board_people(b[2]) or []}:   # the Board, never text (v3.0)
            return i
    return None


REASSIGN_DUE_DAYS = 7  # the new person's decide item is due a week out (the board's local day)


def _notice_boards(w: _Writer, boards: list[tuple], a: str, b: str | None) -> dict[str, int] | int:
    """{person: the index in ``boards`` of their board} for the two a reassign from ``a`` to ``b`` tells, or the one an
    override does; 1, said, where one has no board."""
    needs = [(b, "the new person's item")] if b else []
    needs.append((a, f"{a}'s notice"))
    where = {}
    for who, what in needs:
        i = _person_board(boards, who)
        if i is None:
            return w.say("set", f"refused — {who} has no board (no People: line names them on this repo's board or "
                                f"a roster board), so {what} has nowhere to go; nothing was written. Add them to a board's "
                                "People: line first (cadence.md §2.4.9)", 1)
        where[who] = i
    return where


def _covered_items(w: _Writer, led: "LBL.Ledger", text: str, gate: str, boards: list[tuple], repo: str,
                   me: str) -> tuple[list["LB.BoardItem"], dict[int, list]] | int:
    """(the items about the gate to close on this repo's board; {board index: those to close on another's}), or 1, said."""
    index = {LB.origin_key(bd[0]) or bd[1]: i for i, bd in enumerate(boards)}
    try:
        covered = [(index[bd], it) for bd, it, st in LB.covers(text, gate, boards, repo)
                   if st in ("open", "decided") and bd in index
                   and not _still_asked(led, it, me, gate)]   # a shared item still asks about others
    except LB.Refused as e:
        return w.say("set", f"refused — the board items for {gate}: {e}", 1)
    items = [it for i, it in covered if i == 0]
    closes: dict[int, list] = {}   # board index -> a's items to close there
    for i, it in covered:
        if i:
            closes.setdefault(i, []).append(it)
    return items, closes


def _roots_to_write(w: _Writer, boards: list[tuple], others: set[int], here: bool) -> dict[int, Path] | int:
    """{board index: the clone to open its PR from} for ``others``, the other repos' boards to be written; 1, said, where
    one of those, or this repo's where ``here``, is a v2 board or has no clone."""
    for i in sorted(others | ({0} if here else set())):   # each board this writes
        if boards[i][2].form != "dir":   # v3.0's writers refuse a v2 board (D12): said before anything is written
            return w.say("set", f"refused — {boards[i][1]}'s board is still v2 ({BOARD_REL}): {boards[i][1]} splits "
                                "it first (board.py split, in its v3.0 bump), then run set again; nothing was written", 1)
    roots = {}
    for i in sorted(others):
        root = _roster_root(boards[i][0], boards[i][1])
        if root is None:
            return w.say("set", f"refused — {boards[i][1]}'s board was read, but no roster clone of it was found to "
                                "open its PR from; nothing was written", 1)
        roots[i] = root
    return roots


def _notice_items(where: Mapping[str, int], me: str, text: str, was: str, to: str | None, by: str, said: str) -> dict[int, list[dict]]:
    """{board index: the items to file there, in order}: a reassign's ``decide`` for ``to``, and the ``fyi`` for ``was``."""
    day = datetime.now().astimezone().date()   # a board date is the person's local day
    adds: dict[int, list[dict]] = {}   # board index -> the items to file there, in order
    if to:
        ask = LB._entry_ask(text, LB.entries(text)[0]["title"])
        adds.setdefault(where[to], []).append(dict(
            text=ask, kind="decide", context=f"{me} decision ({to})",
            due=(day + timedelta(days=REASSIGN_DUE_DAYS)).isoformat(), answers=["Go", "Not yet"], default=0,
            detail={"context": [f"{me}'s decision moved from {was} to you, by {by}: {said}."], "question": ask,
                    "recommended": f"{me} becomes pickable", "otherwise": "it stays blocked"}))
        note = f"{me}'s decision moved from you to {to}, by {by}: {said}"
    else:
        note = f"{me}'s decision ({was}) was lifted by override, by {by}: {said}"
    adds.setdefault(where[was], []).append(dict(text=note, kind="fyi", context=me))
    return adds


def _move_written(w: _Writer, plan: "LBL.Plan", path: str, text: str, items: list["LB.BoardItem"], adds: list[dict],
                  done_why: str, notices: list[Callable[[], str]]) -> int:
    """A judged reassign or override written: the ledger, this repo's board (``items`` closed, ``adds`` filed), then the
    other repos' PRs, each opened by one of ``notices``; any refusal restores this repo's files."""
    from ledgerboard import board as LBB
    board = str(w.root / BOARD_REL)
    undo: dict[str, str | None] = {}   # each board file a write below changes, as it was (None: it was not there)

    def board_apply(bplan: "LBB.Plan") -> None:
        for f in bplan.changes:
            if f not in undo:
                undo[f] = LBB.fs_read(f) if os.path.exists(f) else None
        LBB.apply(bplan)
    opened: list[str] = []
    try:
        LBL.apply(plan)
        for it in items:   # by id: a close moves the item's file into archive/ (v3.0)
            board_apply(LBB.plan_edit(board, "done", _item_id(it), why=done_why))
        for spec in adds:
            board_apply(LBB.plan_add(board, spec.pop("text"), **spec))
        for notice in notices:
            opened.append(notice())
    except (LB.Refused, LBL.Unusable, OSError, RuntimeError, subprocess.SubprocessError) as e:
        left = (f"; close the PR already opened: {', '.join(opened)}" if opened else "")
        if e2 := _put_back(path, text, undo):
            return w.say("set", f"the board refused ({e}), and putting the files back failed: {e2}{left}", 4)
        return w.say("set", f"refused — the board: {e}; both files put back, nothing was written here{left}", 1)
    print(path)
    print(board)
    for url in opened:
        print(url)
    return 0


def _set_moved(w: _Writer, tid: str, fields: dict, by: str, gate: str, to: str | None, why: str | None,
               override: str | None, led: "LBL.Ledger", path: str, text: str, judge: bool = False) -> int:
    """A reassign (``decision (<a>)`` swapped for ``to``, with ``why``) or an override (``decision (<a>)``
    dropped, ``override`` its why, ``by`` anyone) through ``set`` — ledgerboard's ``reassign_gate()`` or
    ``lift_gate(override=)`` — and the board notices the consumer owes for it (target design §3.1, TD-218):
    a reassign is refused when the new person has no board, closes a's items about the gate as moved, files
    the new person's ``decide`` item and gives a an ``fyi``; an override is refused when a has no board to
    notify, and gives a an ``fyi`` (closing a's items about the gate, which the sweep would close once the
    gate is gone) — but never an item that still asks about another part carrying the gate (a shared parent
    snapshot), which stays open. A notice whose person's board is another roster repo's, and a's item about
    the gate on another roster repo's board, go there by a PR in that repo (TD-226, ``_notices_pr()``: a new
    item's ``Context:`` names ``<this repo>#TD-n``), opened and left for that repo's review, never merged from
    here. Ledger first, then this board, then the other repos' PRs; any refusal restores this repo's two
    files (a PR already opened is named, to close). ``judge`` as in ``_set_answers()``."""
    a = gate[len("decision ("):-1]
    b = to[len("decision ("):-1] if to else None
    me = I.spell(_num(tid), I.prefix(tid))
    try:
        boards, _, repo = _boards(w)
    except LB.Refused as e:
        return w.say("set", f"refused — the boards: {e}", 1)
    where = _notice_boards(w, boards, a, b)
    if isinstance(where, int):
        return where
    kw = {"fields": fields, "by": by, **({"why": why} if b else {"override": override})}
    plan = _lb_plan(w, "set", tid, kw, notes=not judge)
    if isinstance(plan, int):
        return plan
    covered = _covered_items(w, led, text, gate, boards, repo, me)
    if isinstance(covered, int):
        return covered
    items, closes = covered
    roots = _roots_to_write(w, boards, {i for i in where.values() if i} | set(closes), bool(items) or 0 in where.values())
    if isinstance(roots, int):
        return roots
    if judge:
        return 1
    said = " ".join(((why if b else override) or "").split())   # never empty: the plan above refuses either without its why
    adds = _notice_items(where, me, text, a, b, by, said)
    done_why = f"moved to decision ({b}) by {by}" if b else f"lifted by override by {by}"

    def notices_pr(i: int) -> str:
        return _notices_pr(roots[i], adds.get(i, []), closes.get(i, []), done_why, me, repo, gate, to, by, said, w.names)
    return _move_written(w, plan, path, text, items, adds.get(0, []), done_why, [functools.partial(notices_pr, i) for i in sorted(roots)])


def _roster_root(url: str, name: str) -> Path | None:
    """The roster clone ``_boards()`` read a board from: the one whose origin is ``url`` (by ``origin_key``),
    else, for a board with no readable origin, the one whose basename is ``name``."""
    key = LB.origin_key(url) if url else None
    for root in N.read_registry() or []:
        if not root.is_dir():
            continue
        u = (_git(root, "remote", "get-url", "origin") or "").strip()
        if (key and LB.origin_key(u) == key) or (not key and not LB.origin_key(u) and root.name == name):
            return root
    return None


def qualify(words: str, repo: str, listed: Sequence[str]) -> str:
    """``words`` of this repo's as another repo's board takes them: each bare id with a prefix ``listed`` (this
    ledger's), whichever entry it names, as ``<repo>#TD-n``, so that board does not read it as its own entry (§2.2,
    TD-420). Left as written: an id qualified already, and one inside a path or a name (``docs/plans/TD-109-x.md``,
    ``a/TD-109/b``, ``TD-109.md``), while one ending a sentence (``… TD-109.``) is bare (TD-274; ShiftLead's copy of
    the rule is its TD-1868)."""
    return re.sub(rf"(?<![#\w/.-]){I.bare(listed)}(?![\w/-]|\.\w)", lambda m: f"{repo}#{m.group(0)}", words)


def qualify_item(item: Mapping, repo: str, listed: Sequence[str]) -> dict:
    """An item to file on another repo's board, a copy with every word a person reads there through ``qualify()``:
    its text, its detail block, its answers and the ``lifts`` that name them. Its ``context`` is the writer's own to
    set: the sweep matches it against the entry's gate. Both writers use it: ``_notices_pr`` here and gate_sweep.py's
    ``_other_board``."""
    def fix(v: object) -> object:
        if isinstance(v, str):
            return qualify(v, repo, listed)
        if isinstance(v, (list, tuple)):
            return [fix(x) for x in v]
        return {k: fix(x) for k, x in v.items()} if isinstance(v, Mapping) else v
    return {k: fix(v) if k in ("text", "detail", "answers", "lifts") else v for k, v in item.items()}


def _notices_pr(root: Path, specs: list[dict], closes: list, done_why: str, me: str, repo: str, gate: str,
                to: str | None, by: str, said: str, listed: Sequence[str]) -> str:
    """File ``specs`` on another roster repo's board, and close ``closes`` there (items as read at its
    ``origin/<default>``), by a PR in that repo (TD-226): a temporary worktree at that ref (gate_sweep.py's
    ``Scratch``, its checkout never touched), each close a ``done`` (which keeps every line where it was), each
    item added with ``Context:`` (and every bare id in its words, of a prefix ``listed``) naming ``<repo>#TD-n``, pushed on
    ``notices/<repo>-<TD-n>-<new person | override>`` and opened on that repo's forge (``gh`` run there) —
    left open for its review, never merged from here. Its URL; RuntimeError (or the forge's) when it could not."""
    # sibling SYNC scripts, imported here: gate_sweep imports this module
    import forge as F
    import gate_sweep as G
    from ledgerboard import board as LBB
    xid = f"{repo}#{me}"
    default = N.default_branch(root)
    slug = lambda s: re.sub(r"[^A-Za-z0-9._-]+", "-", s).strip("-")   # noqa: E731
    branch = f"notices/{slug(repo)}-{me}-{slug(to[len('decision ('):-1]).lower() if to else 'override'}"
    try:
        be = F.backend(root, cwd=root)   # gh infers the repo from its directory: that repo's, never this one
    except F.ForgeUnreadable as e:
        raise RuntimeError(f"{root.name}'s forge: {e}") from None
    with G.Scratch(root, f"origin/{default}", branch) as wt:
        board = str(wt / BOARD_REL)
        for it in closes:
            LBB.apply(LBB.plan_edit(board, "done", it.id, why=done_why))
        filed: list[str] = []   # the PR body's lines, in the words the board got
        for spec in specs:
            s = qualify_item(spec, repo, listed)
            s["context"] = re.sub(rf"^{I.ID}", xid, s["context"])
            filed.append(f"- [{s['kind']}] {s['text']}")
            LBB.apply(LBB.plan_add(board, s.pop("text"), **s))
        what = f"moved to {to}" if to else "lifted by override"
        subject = f"board: {xid} {gate} {what} — the notices ({repo}'s ledger.py set)"
        body = (f"`ledger.py set` in {repo} changed {xid}'s `{gate}` ({what}, by {by}: {qualify(said, repo, listed)}), and the notices it owes "
                f"belong on this repo's board, whose `People:` names the person (agent-cadence#TD-226):\n\n"
                + "\n".join([*(f"- close: {it.id} {it.words[:80]}" for it in closes), *filed])
                + f"\n\nThis PR belongs with {repo}'s PR carrying that ledger change: merge it once that one is "
                  "merged, and close it if that one is closed. Review it like any PR (cadence.md §4).")
        try:
            return G._ship(root, wt, be, branch, default, subject, body)
        except (F.ForgeUnreadable, RuntimeError) as e:
            raise RuntimeError(str(e).replace(" and sweep again", f" in {root.name}, and run set again")) from None


def _still_asked(led: "LBL.Ledger", item: "LB.BoardItem", tid: str, gate: str) -> bool:
    """Whether a covering item still asks about another open entry: its Context entry or a ``Parts:`` id, other
    than ``tid``, that carries ``gate`` — a shared parent snapshot, left open when ``tid``'s gate moves."""
    key = " ".join(gate.split()).lower()
    return any(" ".join(g.split()).lower() == key
               for x, t in _parts_after(led, item, {}).items() if x != tid
               for g in LBL._decisions(LB.entries(t)[0]["blocked_raw"]))


def _parts_after(led: "LBL.Ledger", item: "LB.BoardItem", changed: Mapping[str, str]) -> dict[str, str]:
    """{TD-n: text} of the open entries a covering item asks about — its Context entry and its bare
    ``Parts:`` — as the lift leaves them (``changed``: path to its new text), for ``closes()``."""
    ref = LB._item_gate(item)[0] or ""
    out = {}
    for x in [ref, *item.parts]:
        if "#" in x or not ID_ITEM_RE.match(x):
            continue
        try:
            p, archived = led.entry_file(x)
        except LBL.Unusable:
            continue
        if not archived:
            t = changed.get(p, led.files[p])
            out[LB.entries(t)[0]["id"]] = t
    return out


def _overlay(io: tuple[LB.Ls, LB.Read], changes: Mapping[Path, str | None]) -> tuple[LB.Ls, LB.Read]:
    """``io`` with each path in ``changes`` holding its text, or gone for None (TD-200: a move is both)."""
    ls, read = io
    ch = {os.path.normpath(str(p)): t for p, t in changes.items()}

    def ls2(p: str) -> list[str] | None:
        d = os.path.normpath(p)
        mine = {os.path.basename(q): t for q, t in ch.items() if os.path.dirname(q) == d}
        names = ls(p)
        if not mine:
            return names
        kept = set(names or ()) | {n for n, t in mine.items() if t is not None}
        return sorted(kept - {n for n, t in mine.items() if t is None})

    def read2(p: str) -> str | None:
        q = os.path.normpath(p)
        return ch[q] if q in ch else read(p)
    return ls2, read2






def _links_to(root: Path, name: str) -> list[str]:
    """The lines under ``root`` holding a relative link to a file named ``name`` — dead once it moves."""
    return _grep(root, rf"\]\(([^)]*/)?{re.escape(name)}([#)\s]|$)")




def _entry_file(w: "_Writer", cmd: str, tid: str) -> tuple[Path | None, bool, str]:
    """(the entry's file, whether it is archived, its text); the file None (said, exit 2) when it is in neither."""
    found = LB.entry_path(str(w.ledger), tid, w.io[0])
    if found is None:
        w.say(cmd, f"{tid} is in neither {w.ledger} nor its archive", 2)
        return None, False, ""
    path = Path(found)
    with open(path, encoding="utf-8", newline="") as f:
        return path, path.parent.name == LB.LEDGER_ARCHIVE and path.parent != w.ledger, f.read()


DONE_SECTION = "What was done"   # an archived entry's summary for the person (cadence.md §2.8, TD-431)
DONE_WORDS = 90
DONE_LOG = "what was done written"   # ShiftLead reads a summary with no such Log line since the last reopen as out of date


def done_flag(ap: argparse.ArgumentParser, limits: str) -> None:
    """``--what-was-done``, which ``archive`` and ``found`` take; ``limits``: when the command refuses it."""
    ap.add_argument("--what-was-done", metavar="FILE", help=f"the entry's {DONE_SECTION} section from a file, or - for "
                    f"stdin, in place of one it holds: at most {DONE_WORDS} plain words for the person, saying what is "
                    "different now, then what they will notice, then a paragraph that opens Not done: where something "
                    f"asked for was not (cadence.md §2.8); {limits}")


def done_text(ap: argparse.ArgumentParser, src: str | None) -> str | None:
    """The words ``--what-was-done`` gives, read from ``src``, or None without it; a usage error (exit 2) where they
    cannot stand."""
    if src is None:
        return None
    text = _read_body(ap, "--what-was-done", src).strip()
    n = len(text.split())
    if not n:
        ap.error("--what-was-done is empty: say what is different now, or leave the option out; nothing was written")
    if n > DONE_WORDS:
        ap.error(f"--what-was-done is {n} words, and at most {DONE_WORDS} are kept (cadence.md §2.8); nothing was written")
    return text


def with_done(w: "_Writer", led: "LBL.Ledger", base: "LBL.Ledger | None", tid: str, text: str) -> "LBL.Ledger":
    """``led`` with ``text`` as the entry's *What was done* section and the Log line that dates it, each judged against
    ``base`` as ``edit`` and ``note`` are: ``plan_archive()`` takes what the ledger it is given holds as standing."""
    edited = LBL.plan_edit(led, "edit", tid, section=DONE_SECTION, words=text, base=base, resolve=w.roster.resolver, today=w.today)
    led = led.overlay(edited.changes)
    noted = LBL.plan_edit(led, "note", tid, words=DONE_LOG, base=base, resolve=w.roster.resolver, today=w.today)
    return led.overlay(noted.changes)


def _move_parser(cmd: str) -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(prog=f"ledger.py {cmd}", description={
        "archive": "archive an open entry: its archived form (cadence.md §2.8), then the file moved to archive/",
        "reopen": "reopen an archived entry: its Status reopened, then the file moved back"}[cmd])
    ap.add_argument("id", metavar="TD-n")
    ap.add_argument("--why", required=True, help="one line: what resolved it (archive) or why it is open again (reopen)")
    if cmd == "archive":
        ap.add_argument("--pr", type=int, help="the PR that resolved it, as the forge numbered it")
        ap.add_argument("--pointer", help="where the lasting content now lives (a doc, test or code)")
        ap.add_argument("--as-is", action="store_true", help="keep the Fix, with the Resolved line after it")
        done_flag(ap, "with --superseded-by only where part of the entry was built, its Not done: naming the entry that "
                      "holds the rest; not with --dropped")
        how = ap.add_mutually_exclusive_group()
        how.add_argument("--superseded-by", metavar="TD-n", help="archive as superseded by that entry, Why and Fix kept")
        how.add_argument("--dropped", action="store_true",
                         help="archive as Dropped: not done, and refused while an entry is Blocked by it")
    ap.add_argument("--ledger", help="a v2 directory; default: docs/ledger/ at the work tree's top")
    return ap


def _move_plan(w: _Writer, cmd: str, a: argparse.Namespace,
               done: str | None) -> "tuple[LBL.Ledger, LBL.Ledger | None, LBL.Plan] | int":
    """(the ledger, its base, the move's plan), or the exit code, said. ``done``: an archive's *What was done*."""
    try:
        led, base = w.lb_ledgers()
        if done is not None:
            led = with_done(w, led, base, a.id, done)
        if cmd == "archive":
            plan = LBL.plan_archive(led, a.id, a.why, pr=a.pr, pointer=a.pointer, as_is=a.as_is,
                                    superseded_by=a.superseded_by, dropped=a.dropped, base=base,
                                    resolve=w.roster.resolver, today=w.today)
        else:
            plan = LBL.plan_reopen(led, a.id, a.why, base=base, resolve=w.roster.resolver, today=w.today)
    except LBL.Unusable as e:
        return w.say(cmd, str(e), 2)
    except LBL.Needs as e:
        return w.say(cmd, f"needs: {e} — nothing was written", 3)
    except LB.Refused as e:
        w.say(cmd, f"refused — {e}", 1)
        if cmd == "archive" and w.moved() and w.unanswered(a.id) and not w.covered_by(a.id):
            w.say(cmd, f"end the gate first: `ledger.py found {a.id} --why …` for a step you found done, else the person's "
                       f"answer, which they give with `ledger.py answer {a.id} …` from a session of their own", 1)
        return w.say(cmd, f"nothing was written to {LB.entry_path(str(w.ledger), a.id, w.io[0])}", 1)
    return led, base, plan


def _move_notes(w: _Writer, cmd: str, plan: "LBL.Plan", was: str) -> None:
    """What a move made leaves the session to know or to judge; ``was`` is the moved file's name."""
    for rid in plan.info.get("rewired", []):
        w.say(cmd, f"note — {rid}'s Blocked by now names {plan.info['successor']}", 0)
    written = {Path(p).resolve().relative_to(w.root.resolve()).as_posix() for p in plan.changes}
    for ln in _links_to(w.root, was):
        if ln.split(":", 1)[0] not in written:
            w.say(cmd, f"check — a link to the moved file, left as it was: {ln[:200]}", 0)
    if cmd == "reopen":
        w.say(cmd, f"next: `ledger.py edit {plan.info['id']} --section Fix --from -` with what is left to do", 0)


def move(cmd: str, argv: list[str]) -> int:
    """``ledger.py archive|reopen TD-n``: the move through ledgerboard's ``plan_archive()``/``plan_reopen()``
    (TD-216): the entry's edit, its relative links rewritten for the other directory, every link to it in
    the ledger repointed, the gate against origin/<default>, the date the UTC day. This script keeps the
    git I/O: a tracked file's move and the ledger files it rewrote are staged. Commits nothing. Exit by the
    package's table: 1 refused, 2 unusable, 3 needs, 4 the write failed."""
    ap = _move_parser(cmd)
    a = ap.parse_args(argv)
    a.id = _shaped(ap, a.id)
    done = None
    if cmd == "archive":
        if a.what_was_done is not None and a.dropped:
            ap.error("--what-was-done says what was built under the entry: not with --dropped")
        done = done_text(ap, a.what_was_done)
    w = _Writer.open(cmd, a.ledger)
    if isinstance(w, int):
        return w
    if (tid := w.entry_id(a.id)) is None:
        return 2
    a.id = tid
    got = _move_plan(w, cmd, a, done)
    if isinstance(got, int):
        return got
    led, base, plan = got
    src, dst = Path(plan.info["moved"]["from"]), Path(plan.info["moved"]["to"])
    tid = plan.info["id"]
    import ledger_person as P  # sibling SYNC script (it imports this one)
    if cmd == "archive" and w.moved():
        plan.info["unlanded"] = P.unlanded(w, led, base, plan, tid)
    P.say_plan(w, plan)
    tracked = [Path(p) for p in plan.changes if _git(w.root, "ls-files", "--error-unmatch", "--", p) is not None]
    try:
        LBL.apply(plan)
    except OSError as e:
        return w.say(cmd, f"the write failed, every file restored: {e}", 4)
    if src in tracked:   # staged as git mv stages it: the removal and the new file, which git pairs as a rename
        tracked.append(dst)
    for p in tracked:
        _git(w.root, "add", "-A", "--", str(p))
    print(dst)
    _move_notes(w, cmd, plan, src.name)
    return 0


def _grep(root: Path, rx: str, icase: bool = False) -> list[str]:
    out = _git(root, "grep", "-n", "-I", "-E", *(["-i"] if icase else []), "-e", rx)
    return [ln for ln in (out or "").splitlines() if ln.strip()]


def _renumber_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(prog="ledger.py renumber",
                                 description="give an entry another id: the file, its heading, the fields that name it and the rank file")
    ap.add_argument("old", metavar="TD-old")
    ap.add_argument("new", metavar="TD-new", nargs="?",
                    help="an id already taken from the counter, or one to claim there; default: the counter's next")
    ap.add_argument("--by", help="the take's by (ledger_next_id.py --by), for a front end renumbering for its caller")
    ap.add_argument("--ledger", help="a v2 directory; default: docs/ledger/ at the work tree's top")
    return ap


def _renumber_plan(w: _Writer, led: "LBL.Ledger", base: "LBL.Ledger | None", old: str, tid: str,
                   take: str | None) -> "LBL.Plan | int":
    """The package writer's renumber (TD-188): the file, its heading, every Blocked by, Part of and Log
    ``while`` naming it, its rank line and the ledger's links to it; the take's nonce written as ``Id
    take``, and a ``Taken by`` the old id carried dropped (retired, step 4). The exit code (said) when refused."""
    try:
        p = LBL.plan_renumber(led, old, tid, take=take, base=base, resolve=w.roster.resolver,
                              today=w.today)
        dst = p.info["moved"]["to"]   # a Taken by the old id carried names another take: dropped
        text = _text_after(p, dst, "")
        if "taken by" in (LB.entries(text)[0]["fields"] if LB.entries(text) else {}):
            p.changes[dst] = LB.edit_entry(text, "set", fields={"Taken by": ""})
        return p
    except LBL.Unusable as e:
        return w.say("renumber", str(e), 2)
    except LB.Refused as e:
        return w.say("renumber", f"refused — {e}", 1)


def _changes_of(p: "LBL.Plan") -> dict[Path, str | None]:
    return {Path(f): t for f, t in p.changes.items()}


def _renumber_take(w: _Writer, a: argparse.Namespace) -> tuple[str, str | None] | int:
    """(the new id, its take's nonce): TD-new's take where the counter holds it, else one claimed or taken there; 2, said,
    where none was."""
    import ledger_next_id as X  # sibling SYNC script: the counter (it imports this one)
    takes, why = X.counter_takes(w.root)
    if a.new and takes and _num(a.new) in takes:
        gave = takes[_num(a.new)]
        return X.tid(_num(a.new), X.take_prefix(gave, w.names[0])), gave.get("take")
    cmd = [sys.executable, str(Path(__file__).with_name("ledger_next_id.py")), "--json", "--ledger", w.rel]
    cmd += (["--claim", a.new] if a.new else []) + (["--by", a.by] if a.by else [])
    r = subprocess.run(cmd, cwd=w.root, capture_output=True, text=True, timeout=120, check=False)
    try:
        res = json.loads(r.stdout)
    except ValueError:
        res = {"ids": [], "why": (r.stderr.strip() or f"exit {r.returncode}")}
    if r.returncode != 0 or not res.get("ids"):
        return w.say("renumber", f"no id was taken — {res.get('why') or why}; nothing was written", 2)
    return res["ids"][0], res.get("id_take")


def _renumber_mentions(w: _Writer, old: str) -> None:
    """Names each place that still says ``old`` in words no field holds."""
    # What no field holds is the session's to judge: prose here, and <repo>#old in the roster's other repos.
    for ln in _grep(w.root, I.grep(old, w.names)):
        w.say("renumber", f"check — names {old} in prose: {ln[:200]}", 0)
    me = w.root.resolve().name
    for other in N.read_registry() or []:
        if other.resolve() != w.root.resolve() and other.is_dir():
            for ln in _grep(other, I.grep(old, w.names, me), icase=True):
                w.say("renumber", f"check — {other.name} names {me}#{old}: {ln[:200]}", 0)


def _renumber_judged(w: _Writer, a: argparse.Namespace, plan: "Callable[[str, str | None], LBL.Plan | int]") -> int:
    """The exit code, said, where the renumber is refused under a provisional id, before any take; 0 else."""
    known = LB.heading_nums(w.text) | LB.heading_nums(w.arch)
    # Everything but the take is judged first, under a provisional id, so a refusal spends no take.
    provisional = I.spell(_num(a.new), I.prefix(a.new)) if a.new else I.spell(max(known, default=0) + 1, w.names[0])
    if a.new and _num(a.new) in known:
        return w.say("renumber", f"{a.new} is in the ledger or its archive already", 2)
    p = plan(provisional, None)
    if isinstance(p, int):
        return w.say("renumber", "no id was taken and nothing was written", p)
    if w.refused_changes(provisional, _changes_of(p), with_ids=False, notes=False):
        return w.say("renumber", "no id was taken and nothing was written", 1)
    return 0


def _renumber_written(w: _Writer, p: "LBL.Plan", old: str) -> int:
    """The judged renumber, written; then each place that names ``old`` in words."""
    src, dst = Path(p.info["moved"]["from"]), Path(p.info["moved"]["to"])
    tracked = _git(w.root, "ls-files", "--error-unmatch", "--", str(src)) is not None
    try:
        LBL.apply(p)
    except OSError as e:
        return w.say("renumber", f"the write failed, every file restored: {e}", 4)
    if tracked:   # the move and its edit staged as git mv stages them; the dependents' edits are left as set's are
        _git(w.root, "add", "-A", "--", str(src), str(dst))
    print(dst)
    for f in p.changes:
        if Path(f) not in (src, dst):
            print(f)
    _renumber_mentions(w, old)
    return 0


def renumber(argv: list[str]) -> int:
    """``ledger.py renumber TD-old [TD-new]``: the entry renamed, its new id from the counter, and every
    Blocked by and Part of naming it rewritten, as is its line in the rank file (TD-200). Commits nothing."""
    ap = _renumber_parser()
    a = ap.parse_args(argv)
    a.old, a.new = _shaped(ap, a.old), _shaped(ap, a.new) if a.new else None
    w = _Writer.open("renumber", a.ledger)
    if isinstance(w, int):
        return w
    if (tid := w.entry_id(a.old)) is None or (a.new and w.entry_id(a.new) is None) or not _gives_ours(w, "renumber"):
        return 2
    a.old = tid
    path, _, text = _entry_file(w, "renumber", a.old)
    if path is None:
        return 2
    old = LB.entries(text)[0]["id"] if LB.entries(text) else a.old
    try:
        led, base = w.lb_ledgers()
    except LBL.Unusable as e:
        return w.say("renumber", str(e), 2)

    def plan(tid: str, take: str | None) -> "LBL.Plan | int":
        return _renumber_plan(w, led, base, a.old, tid, take)

    if code := _renumber_judged(w, a, plan):
        return code
    got = _renumber_take(w, a)
    if isinstance(got, int):
        return got
    tid, take = got
    p = plan(tid, take)
    if isinstance(p, int) or w.refused_changes(tid, _changes_of(p)):
        return w.say("renumber", f"{tid} is taken and nothing was written — fix the above, then run again "
                                 f"with {old} {tid}", 1)
    return _renumber_written(w, p, old)


def _reads_major(root: Path) -> tuple[int | None, str]:
    """(the newest ledger format the agent-cadence that ``root`` runs can read, or None when this machine cannot tell;
    why it cannot): the pinned commit's package, from the launcher's cache (cadence.md §9.19), and in a repo with no pin
    its own. The pin and the package are read at ``origin/<default>``, as its ledger is."""
    ref = f"origin/{N.default_branch(root)}"
    at = ref if _git(root, "rev-parse", "--verify", "-q", ref) is not None else "HEAD"
    try:
        import tomllib
        pin = tomllib.loads(_git(root, "show", f"{at}:docs/cadence.toml") or "").get("agent-cadence")
    except ImportError:
        return None, "reading its docs/cadence.toml needs Python 3.11 or later"
    except ValueError as e:
        return None, f"its docs/cadence.toml is no TOML ({e})"
    why = "it names no ledger format that it reads"
    if pin is None:
        texts = [_git(root, "show", f"{at}:{d}scripts/ledgerboard/__init__.py") for d in ("files/", "")]
        why = "it has no pin, and no ledgerboard of its own"
    else:
        source, commit = (pin.get("source"), pin.get("ref")) if isinstance(pin, dict) else (None, None)
        if not (isinstance(commit, str) and re.fullmatch(r"[0-9a-f]{40}", commit) and isinstance(source, str)):
            return None, "its pin in docs/cadence.toml names no source and full commit"
        cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "agent-cadence"
        package = "files/scripts/ledgerboard/__init__.py"
        try:
            texts = [(cache / "trees" / commit / package).read_text(encoding="utf-8")]
        except OSError:   # no tree of it here: the source's own clone, where the cache has the commit
            bare = cache / "sources" / f"{hashlib.sha256(source.encode()).hexdigest()[:16]}.git"
            texts = [_git(bare, "show", f"{commit}:{package}")] if bare.is_dir() else []
            if not (cache / "trees" / commit).is_dir() and (
                    not bare.is_dir() or _git(bare, "cat-file", "-e", f"{commit}^{{commit}}") is None):
                how = f"`git --git-dir {bare} fetch origin '+refs/heads/*:refs/heads/*' '+refs/tags/*:refs/tags/*'`" if bare.is_dir() else \
                    "`agent-cadence path cadence.md` in an up-to-date checkout of it"
                why = (f"this machine has not fetched the commit it pins, {commit[:7]}: run {how} and check again, since "
                       "where that commit reads the format another bump cures nothing")
    m = next((m for t in texts if t and (m := re.search(r"^FORMAT_MAJOR = (\d+)", t, re.M))), None)
    return (int(m[1]), "") if m else (None, why)


def _is_repo(me: Path) -> Callable[[Path], bool]:
    """Whether a clone is one of the repo at ``me``: the same path, git directory (a worktree's clone) or origin."""
    @functools.cache   # asked of the same few clones for each blocker
    def marks(root: Path) -> tuple[str | None, str | None]:
        return (LB.origin_key((_git(root, "remote", "get-url", "origin") or "").strip()),
                _git(root, "rev-parse", "--path-format=absolute", "--git-common-dir"))
    return lambda root: root.resolve() == me.resolve() or any(a and a == b for a, b in zip(marks(me), marks(root), strict=True))


def _named(me: Path, roster: Roster) -> Callable[[str], bool]:
    """Whether a blocker's ``<repo>`` may name the repo at ``me``: a roster clone it names is one of it, or it names none
    there and is the repo's origin as host/owner/name, the end of that, or its main checkout's directory. A repo that is not on this
    roster, or is there twice, can be waited on all the same."""
    same = _is_repo(me)
    key = LB.origin_key((_git(me, "remote", "get-url", "origin") or "").strip()) or ""
    top = Path((_git(me, "rev-parse", "--path-format=absolute", "--git-common-dir") or "").strip())
    names = {me.resolve().name.lower(), top.parent.name.lower() if top.name == ".git" else ""}

    @functools.cache
    def named(repo: str) -> bool:
        if hits := [r for r in roster._hits(repo) if r.is_dir()]:   # a removed clone's line names nothing
            return any(map(same, hits))
        return repo.lower() in names or f"/{key}".endswith(f"/{repo.lower()}")
    return named


def _other_repos(me: Path) -> list[Path]:
    """The clones on this machine's roster that are there and are not of the repo at ``me``."""
    same = _is_repo(me)
    return [r for r in N.read_registry() or [] if r.is_dir() and not same(r)]


class Behind(NamedTuple):
    """A roster repo that a ledger format its agent-cadence does not read would leave behind (``left_behind()``)."""

    root: Path
    source: str        # where its ledger was read: origin/<default>, or its working tree
    waits: list[str]   # its open entries blocked by one of this repo's, as `TD-1 (this#TD-2)`
    unread: str        # why its ledger could not be read, so what waits is not known; "" where it was
    reads: int | None  # the newest format its agent-cadence reads, None where this machine cannot tell
    why: str           # why it cannot tell

    def what(self) -> str:
        """What is known of its waiting, to follow "its "."""
        if self.unread:
            return f"ledger cannot be read ({self.unread}), so whether it waits on this repo is not known"
        return f"open {', '.join(self.waits)} wait{'s' if len(self.waits) == 1 else ''} on this repo"


def left_behind(me: Path, roster: Roster, major: int) -> list[Behind]:
    """Each roster repo with an open entry blocked by an entry of the repo at ``me``, archived there or not, or with a
    ledger that cannot be read, whose agent-cadence does not read a ledger of format ``major`` (cadence.md §2.12.7)."""
    named = _named(me, roster)
    out = []
    for root in _other_repos(me):
        info = roster._repo(root)
        waits = []
        for e in LB.entries(info["text"]):
            for item in parse_blocked(e["fields"].get("blocked by") or "")[0]:
                m = XREPO_ITEM_RE.match(item.strip())
                if m and named(m.group(1)):
                    waits.append(f"{e['id']} ({item.strip()})")
        unread = (info["newer"] or f"no readable {info['rel']}") if info["there"] and not info["readable"] else ""
        if not waits and not unread:
            continue
        reads, why = _reads_major(root)
        if reads is None or reads < major:
            out.append(Behind(root, info["source"], waits, unread, reads, why))
    return out


LEFT_BEHIND = "⚠ left behind: "   # how each of left_behind_flags()'s errors opens; check_cadence.py's row reads it


def left_behind_flags(me: Path, now: tuple[str, str], then: tuple[str, str],
                      fetch: Callable[[Path], str | None] | None = None) -> list[dict]:
    """TD-457: where the ledger ``now`` (its text, its archive's) declares a newer format than ``then``, an error for
    each roster repo that would be left behind (cadence.md §2.12.7). A ledger that was not there then has not moved.
    ``fetch``, the merge check's, fetches a clone and says why it could not; without it each is read as last fetched."""
    major = max(map(LB.format_major, now))
    if not then[0].strip() or major <= max(map(LB.format_major, then)):
        return []

    def flag(level: str, text: str) -> dict:
        return {"level": level, "id": None, "field": None, "kind": "left-behind", "text": text, "standing": False}

    try:
        others = _other_repos(me)
    except (OSError, ValueError) as e:
        return [flag("error", f"{LEFT_BEHIND}this machine's roster cannot be read ({e}), so whether another repo is left "
                              "behind by this move is not known")]
    unfetched = {r: why for r in others if fetch and _git(r, "remote", "get-url", "origin") is not None
                 and (why := fetch(r))}
    out = [flag("info", f"ℹ {r.name} could not be fetched ({' '.join(why.split())}): judged as last read")
           for r, why in unfetched.items()]
    for b in left_behind(me, Roster(), major):
        pin = f"reads no ledger format past {b.reads}, and this ledger now declares {major}" if b.reads is not None else \
            f"cannot be read, so it counts as one that does not read `Ledgerboard: {major}` ({b.why})"
        stale = f" {b.root.name} is judged as last fetched: after a bump merged since, run `git -C {b.root} fetch origin` " \
            "and check again." if fetch is None and b.source != "working tree" else ""
        cure = "Merge" if b.reads is not None else "If that does not settle it, merge"
        out.append(flag("error", (
            f"{LEFT_BEHIND}{b.root.name} — its {b.what()}, and its agent-cadence {pin}. {cure} an `agent-cadence bump` of "
            f"{b.root.name}'s pin first (cadence.md §2.12.7).{stale} Then note on this move's entry: \"Left behind by "
            f"this move: {b.root.name} — <the entry that moves its pin, or none>\"")))
    return out


def _name_warnings(w: _Writer, name: str) -> list[str]:
    """What the roster's other repos make of this repo taking the name ``name`` (cadence.md §2.2): each that has the
    name too, and each that is left behind by a ledger that has a name (``left_behind()``)."""
    out = [f"{root.name} on this machine's roster has the name {name} too: a bare {name}-n does not say whose "
           "it is, and two repos of one name are told apart only by `<repo>#`"
           for root in _other_repos(w.root) if name in w.roster._repo(root)["prefixes"]]
    for b in left_behind(w.root, w.roster, NAMED_MAJOR):
        why = "cannot be read on this machine, so whether it reads" if b.reads is None else "does not read"
        out.append(f"{b.root.name}'s {b.what()}, and the agent-cadence it pins {why} a ledger with a name: until it is bumped the block holds, "
                   "whatever is archived here")
    return out


PERSON_COMMANDS = (["ask"], ["step"], ["answer"], ["applied"], ["found"], ["take-board"])   # ledger_person.COMMANDS' keys
NAMED_MAJOR = 4   # the ledger format that has a `Prefix:` line (ledgerboard SPEC *An entry's id*)


def _origin_too_old(w: _Writer) -> str:
    """Why ``origin/<default>``'s ledger, fetched now, cannot take a name yet, or "": with no origin, or no ledger there,
    there is nothing to move first."""
    if _git(w.root, "remote", "get-url", "origin") is None:
        return ""
    if _git(w.root, "fetch", "--quiet", "--no-tags", "origin", N.default_branch(w.root)) is None:
        w.say("prefix", f"note — origin could not be fetched, so {w.ref} is judged as it was last read", 0)
    w.then, why = _at_ref(w.ledger, w.ref)
    if w.then is None:
        return f"whether the ledger on origin's default branch declares `Ledgerboard: {NAMED_MAJOR}` cannot be read ({why})"
    if w.then[0].strip() and LB.format_major(w.then[0]) < NAMED_MAJOR:
        return (f"the ledger at {w.ref} does not declare `Ledgerboard: {NAMED_MAJOR}`: move it to {NAMED_MAJOR} by a pull "
                "request of its own, merge that, then name it")
    return ""


def prefix(argv: list[str]) -> int:
    """``ledger.py prefix NAME`` (TD-358, cadence.md §2.2): the ledger's ``Prefix:`` line through ledgerboard's
    ``plan_prefix()``, which refuses a ledger that does not declare ``Ledgerboard: 4``. This refuses too where
    ``origin/<default>``'s ledger declares less: the move to 4 is merged first, so that every branch and every reader
    has it before an id is spelled the new way. Commits nothing."""
    ap = argparse.ArgumentParser(prog="ledger.py prefix", description="give this repo's entries a short name in place of "
                                 "TD (cadence.md §2.2): new ids take it, and the ones there are keep theirs")
    ap.add_argument("name", metavar="NAME", help="two to six capital letters, SL for SL-042; the person chooses it")
    ap.add_argument("--ledger", help="a v2 directory; default: docs/ledger/ at the work tree's top")
    a = ap.parse_args(argv)
    w = _Writer.open("prefix", a.ledger)
    if isinstance(w, int):
        return w
    if why := _origin_too_old(w):
        return w.say("prefix", f"refused — {why}; nothing was written", 1)
    try:
        led, base = w.lb_ledgers()
        plan = LBL.plan_prefix(led, a.name, base=base, resolve=w.roster.resolver, today=w.today)
    except LBL.Unusable as e:
        return w.say("prefix", str(e), 2)
    except LB.Refused as e:
        return w.say("prefix", f"refused — {e}; nothing was written", 1)
    for n in plan.info.get("notes", []):
        w.say("prefix", f"note — {n}", 0)
    for n in _name_warnings(w, a.name):
        w.say("prefix", f"warning — {n}", 0)
    if not plan.changes:
        w.say("prefix", f"{a.name} is this ledger's name already; nothing to write", 0)
    try:
        LBL.apply(plan)
    except OSError as e:
        return w.say("prefix", f"the write failed, every file restored: {e}", 4)
    print(w.ledger / LB.LEDGER_README)
    return 0


# each writer's command, by its name; ledger_person.py's are PERSON_COMMANDS
COMMANDS: dict[str, Callable[[list[str]], int]] = {
    **{c: functools.partial(fmt, cmd=c) for c in REWRITES}, "new": new,
    **{c: functools.partial(edit, c) for c in ("set", "note", "edit")},
    **{c: functools.partial(move, c) for c in ("archive", "reopen")},
    "renumber": renumber, "lift": lift, "prefix": prefix}


def _report_parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--pickable", nargs="?", const=True, default=None, metavar="yes|no",
                    help="alone: print the pick order, the blocked entries and the flags; "
                         "with --list/--counts: keep only entries whose derived pickable is yes (or no)")
    ap.add_argument("--list", action="store_true", help="print every entry the filters keep, in pick order")
    ap.add_argument("--counts", metavar="FIELD[,FIELD]", help="count the kept entries per value of one or two fields")
    ap.add_argument("--fields", action="store_true", help="every field the entries carry, and each one's vocabulary")
    ap.add_argument("--check", action="store_true", help="print only the flags; exit 1 when an error (⚠) stands")
    ap.add_argument("--summary", action="store_true", help="the summary table, generated: one row per entry in pick order")
    ap.add_argument("--split", action="store_true", help="migrate a v1 ledger to a v2 directory, docs/ledger/ (TD-160)")
    ap.add_argument("--since", metavar="REF", help="with --check: count only entries whose header block differs "
                                                   "from the ledger at REF (e.g. origin/<default>), or is new")
    ap.add_argument("--where", action="append", default=[], metavar="FIELD=VALUE",
                    help="keep entries whose FIELD's first word is VALUE (FIELD= : absent or empty); repeatable")
    for name in ALIASES:
        ap.add_argument(f"--{name}", metavar=name.upper(), help=f"same as --where {name}=VALUE")
    ap.add_argument("--ledger", help="a v1 file or a v2 directory; default: docs/ledger/ at the work tree's top "
                                     "when it exists, else docs/technical_debt.md")
    ap.add_argument("--archive", help="a v1 ledger's archive; default: technical_debt_archive.md beside it")
    ap.add_argument("--json", action="store_true")
    return ap


def _mode(ap: argparse.ArgumentParser, a: argparse.Namespace) -> str:
    """The one thing the flags ask for; a usage error for none or two."""
    modes = [m for m in ("list", "counts", "fields", "check", "summary", "split") if getattr(a, m)]
    if a.pickable is not None and not modes:
        if a.pickable is not True:
            ap.error("--pickable yes|no filters --list or --counts; alone, --pickable takes no value")
        modes = ["pickable"]
    if len(modes) != 1:
        ap.error("give exactly one of --pickable, --list, --counts, --fields, --check, --summary, --split")
    return modes[0]


def _filters_usable(ap: argparse.ArgumentParser, a: argparse.Namespace, mode: str) -> None:
    """A usage error where a filter, or a value it takes, does not go with ``mode``."""
    if a.since is not None and mode != "check":
        ap.error("--since applies to --check only")
    want = None
    if mode in ("list", "counts") and a.pickable is not None:
        if a.pickable is True or a.pickable.lower() == "yes":
            want = True
        elif a.pickable.lower() == "no":
            want = False
        else:
            ap.error(f"--pickable takes yes or no, not {a.pickable!r}")
    where = []
    for term in a.where + [f"{n}={getattr(a, n)}" for n in ALIASES if getattr(a, n) is not None]:
        k, eq, v = term.partition("=")
        if not eq or not field_key(k):
            ap.error(f"--where takes FIELD=VALUE, not {term!r}")
        where.append((field_key(k), first_word(v)))
    if (where or want is not None) and mode not in ("list", "counts"):
        ap.error("filters apply to --list and --counts only")
    by = [field_key(x) for x in (a.counts or "").split(",") if x.strip()]
    if mode == "counts" and not 1 <= len(by) <= 2:
        ap.error("--counts takes one or two fields, comma-separated")


def _read_checked(ledger: Path, archive: Path, v2: bool, io: tuple[LB.Ls, LB.Read]) -> tuple[str, str] | int:
    """(the ledger's text, its archive's), or 2, said, where either is not to be read."""
    text, arch = read_pair(str(ledger), str(archive), io)
    if text is None:
        print(f"ledger: cannot read {ledger}", file=sys.stderr)
        return 2
    why = v2_unread(str(ledger), io)
    if why:
        print(f"ledger: not read — {ledger}: {why}", file=sys.stderr)
        return 2
    try:   # a newer major of the format: read nothing, and say so (TD-133)
        N.checked(text, ledger)
        N.checked(arch, ledger / LB.LEDGER_ARCHIVE if v2 else archive)
    except N.FormatTooNew as e:
        print(f"ledger: not read — {e}", file=sys.stderr)
        return 2
    return text, arch


def _since_texts(ledger: Path, since: str, archive: Path | None) -> tuple[str, str] | int:
    """The ledger's and its archive's texts at ``since``, or 2, said."""
    then, why = _at_ref(ledger, since, archive)
    if then is None:
        print(f"ledger: --since: {why}", file=sys.stderr)
        return 2
    try:
        N.checked(then[0], f"{since}:{ledger.name}")
    except N.FormatTooNew as e:
        print(f"ledger: --since: not read — {e}", file=sys.stderr)
        return 2
    return then


def _since_flags(ledger: Path, since: str, archive: Path, v2: bool, io: tuple[LB.Ls, LB.Read], now: tuple[str, str],
                 then: tuple[str, str]) -> list[dict] | int:
    """The flags of the edit since ``since`` that no reading of the ledger as it stands gives, or 2, said. ``now`` and
    ``then``: the ledger's text and its archive's, here and there."""
    text, arch = now
    # what the archive held where this edit started, not at REF's tip: an entry REF archived
    # after the branch left it is not this edit's loss (TD-179)
    root, _, _ = _rel(ledger)
    fork = _git(root, "merge-base", since, "HEAD") if root else None
    was, why = _at_ref(ledger, fork.strip(), None if v2 else archive) if fork else (then, "")
    if was is None:   # never judged against REF's tip in its place: that would name another edit's loss, or none
        print(f"ledger: --since: {why}, where this edit started", file=sys.stderr)
        return 2
    recs = archive_loss_flags(text, arch, *was) + open_loss_flags(text, arch, *was)   # no writer deletes one
    if v2 and root:   # judged against where the edit started, as the archive is (TD-201)
        at = (lambda p: io[0](str(root / p))), (lambda p: io[1](str(root / p)))
        start = git_io(root, (fork or since).strip())
        if start is not None:   # unlisted: not judged, rather than every entry judged new
            recs += canonical_flags(_rel(ledger)[1], at, start)
    if root:
        recs += left_behind_flags(root, (text, arch), then)   # not a writer's: none changes the format (TD-457)
    try:
        recs += id_flags(ledger, archive, text, arch, since)
    except N.FormatTooNew as e:
        print(f"ledger: --since: not read — {e}", file=sys.stderr)
        return 2
    return recs


def _check_mode(a: argparse.Namespace, ledger: Path, archive: Path, v2: bool, io: tuple[LB.Ls, LB.Read],
                text: str, arch: str) -> int:
    """``--check``, with ``--since`` or without."""
    rank_text = io[1](LB.rank_path(str(ledger)))  # None: no rank file, every entry's key is its implicit one
    old, since = None, []
    if a.since is not None:
        then = _since_texts(ledger, a.since, None if v2 else archive)
        if isinstance(then, int):
            return then
        old = then[0]
        since = _since_flags(ledger, a.since, archive, v2, io, (text, arch), then)
        if isinstance(since, int):
            return since
    recs = check(text, arch, old, rank_text=rank_text) + prose_wait_flags(text, arch, old) + ask_flags(text, arch, old)
    # TD-264: the bare run judges the ledger, not an edit — a wait left unseen before the rule is ℹ there, so
    # `adopt` (which runs it) never refuses a repo for one; --since, the writers and the ledger row refuse it
    recs += [r if a.since is not None else dict(r, level="info", text="ℹ" + r["text"][1:])
             for r in ungated_flags(text, arch, old)]
    recs += since
    errors = [r for r in recs if r["level"] == "error"]
    if a.json:
        print(json.dumps({"flags": recs, "errors": len(errors)}, indent=2, ensure_ascii=False))
        return 1 if errors else 0
    for r in recs:
        if not r["standing"]:
            print(r["text"])
    standing = sum(r["standing"] for r in recs)
    print(f"ledger check: {len(errors)} error(s)"
          + (f"; {standing} standing flag(s) on entries unchanged since {a.since}, not shown" if standing else ""))
    return 1 if errors else 0


def _default_ledger(io: tuple[LB.Ls, LB.Read]) -> Path:
    """The ledger at the work tree's top."""
    top = _toplevel()
    return top / ledger_at(top, (lambda p: io[0](str(top / p)), io[1]))


@LB.one_run()   # one command is one run: each text is parsed once, and each state of the ledger judged once (TD-353)
@LB.prefixed(())   # what a command reads of its ledger's prefixes (I.speak()) ends with it
def main(argv: list[str] | None = None) -> int:
    argv = sys.argv[1:] if argv is None else argv
    N.lossy_stdout()
    if argv and argv[0] in COMMANDS:
        return COMMANDS[argv[0]](argv[1:])
    if argv[:1] in PERSON_COMMANDS:
        import ledger_person as P  # sibling SYNC script: what needs the person, on its entry (it imports this one)
        return P.COMMANDS[argv[0]](argv[1:])
    ap = _report_parser()
    a = ap.parse_args(argv)
    mode = _mode(ap, a)
    _filters_usable(ap, a, mode)

    io = fs_io()
    ledger = Path(a.ledger) if a.ledger else _default_ledger(io)
    v2 = io[0](str(ledger)) is not None
    if v2 and a.archive:
        ap.error("--archive applies to a v1 ledger; a v2 directory holds its archive/")
    archive = Path(a.archive) if a.archive else ledger.with_name(Path(ARCHIVE_REL).name)
    if mode == "split":
        return split(ledger, archive, v2)
    got = _read_checked(ledger, archive, v2, io)
    if isinstance(got, int):
        return got
    text, arch = got
    I.speak(I.names(text))
    if mode == "check":
        return _check_mode(a, ledger, archive, v2, io, text, arch)
    return report(argv, ledger, None if v2 else archive)


def report(argv: list[str], ledger: Path, archive: Path | None, roster: Roster | None = None) -> int:
    """--pickable, --list, --counts, --fields, --summary: ledgerboard's ``run_report`` (TD-216), given the
    ledger's path and this machine's roster as its ``--resolved`` file (target design §1.1). The package names
    the ``<repo>#TD-n`` ids it needs (exit 3, ``needs:``), which are resolved and the report run again, until
    nothing is needed; only the last run's output is printed. The day is the UTC day (``_today``, TD-253)."""
    roster = roster or Roster()
    answers: dict[str, dict] = {}
    with tempfile.TemporaryDirectory(prefix="ledger-report-") as tmp:
        path = Path(tmp) / "resolved.json"
        for _ in range(64):   # each round resolves at least one new id, so a supersede chain ends
            path.write_text(json.dumps(answers), encoding="utf-8")
            out, err = StringIO(), StringIO()
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                rc = LBL.run_report([*argv, "--ledger", str(ledger), *(["--archive", str(archive)] if archive else []),
                                     "--resolved", str(path), "--today", str(_today(None))])
            seen = {k.lower() for k in answers}   # the package reads its keys case-insensitively
            new = [m.group(0) for m in NEEDS_ID_RE.finditer(out.getvalue() + err.getvalue())
                   if m.group(0).lower() not in seen] if rc == 3 else []
            if not new:
                break
            for item in new:
                answers[item] = roster.resolve(item)
    sys.stdout.write(out.getvalue())
    sys.stderr.write(err.getvalue().replace("ledgerboard.ledger: ", "ledger: "))
    return rc


if __name__ == "__main__":
    sys.exit(main())
