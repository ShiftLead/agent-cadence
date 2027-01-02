#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/nudge_user_attention.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""Due-date nudges for docs/user_attention.md items, delivered to any channel.

Reads the user-attention board, finds unchecked items whose optional
``Due: YYYY-MM-DD`` marker is today or past, and pushes ONE message (Telegram: in
parts, when long) listing them, with what is on or past its due day on the ledger of the board's repo (TD-434). On Mondays
it additionally appends a full-board summary (including
items with no due date) and all that waits on the person on that ledger. An entry whose question an
open board item asks is there as the item alone. A moved repo (``Ledgerboard: 4``) may have no board:
name the path it would have. The ledger is read at origin's default branch as last fetched, and this
fetches nothing: have the schedule run ``git fetch`` in that repo first. A ledger that cannot be read is said, on any day. Silent exit when
there is nothing to say. Snoozing an item = `board_edit.py snooze`, which writes `Hide until:` (TD-213):
the item is left out until then, and its Due: stays the deadline.

Delivery channel (first match wins — most repos have no Telegram, so the
generic hook comes first):
  1. NUDGE_COMMAND env var — a shell command; the message is piped to its
     stdin. Works with anything: ``mail -s 'board' you@example.com``,
     ``ntfy publish mytopic``, a curl to a Slack/Discord webhook, etc.
  2. TELEGRAM_BOT_TOKEN + TELEGRAM_CHAT_ID env vars — built-in Telegram
     sender (the channel this script was born with in its first consumer).
     Telegram refuses a message over 4096 characters, so a longer one goes in
     parts, cut between lines; if any part fails, the rest are still sent and
     the run exits nonzero.
  3. Neither set: the message prints to stdout (cron's default mail catches
     it if configured) and the run exits nonzero so the misconfiguration
     is visible.

When a message is going out anyway (due items, or the Monday summary), a
best-effort staleness line rides along if the board repo's agent-cadence pin
(``[agent-cadence]`` in ``docs/cadence.toml``) lacks the upstream's latest payload commit
(anonymous-https ``git ls-remote``, 5 s timeout, silent on any failure), or the repo still
carries a ``docs/cadence-sync.lock`` that nothing syncs any more (TD-169) —
so a consumer repo can't quietly fall behind for weeks. Staleness alone never
triggers a send. The check targets the BOARD's repo; keep the checkout this
script *runs from* current via whatever schedule updates it.

Point ``--board`` (or USER_ATTENTION_BOARD) at the LIVE working-tree copy of
the board, not a deploy-pinned checkout: the board is an operator to-do list,
not production code, and a snooze (`Hide until:`) or a moved Due date must take effect the
same day — not after a merge + deploy sync. Falls back to the copy next to
this script.

Secrets (NUDGE_COMMAND contents, Telegram tokens) come from the environment —
inject them in the cron line via your secrets manager (e.g. `doppler run -- ...`).

Report mode (``--report``, plan 2026-08-10 P2): print a machine-wide attention
report to stdout and exit — no delivery channel is ever invoked, regardless of
NUDGE_COMMAND/TELEGRAM_* being set. Boards come from repeated ``--board`` flags,
or (with none) from every entry in this machine's roster
(``repos.txt`` in ``$AGENT_CADENCE_REG_DIR``, else ``${XDG_CONFIG_HOME:-~/.config}/agent-cadence`` — written by `agent-cadence
adopt`; path-resolution spec: cadence.md §Machine scope), falling back to the
usual single-board resolution when no roster exists. Offline and fast by
default; ``--fetch`` (opt-in) additionally fetches each repo's origin serially —
hang-proofed (GIT_TERMINAL_PROMPT=0, BatchMode ssh, 30 s per repo, failures
degrade to a per-repo "fetch skipped" note) — and compares the local board
with the origin default branch's copy, plus the per-repo cadence staleness
line. When the local clone is merely BEHIND (local board untouched since the
merge-base, origin's has moved — the service-account append case, TD-030) the
row reads origin's board and says so; local-only or two-sided differences keep
reading the local file and are flagged. ``--due-only --fetch`` is the same
under a hard aggregate budget (``ATTENTION_DUE_FETCH_BUDGET``, default 8 s)
so a SessionStart hook can opt in without ever waiting long on the network.
Nudge (delivery) mode is unchanged and takes at most one ``--board``.

``--report --json`` prints the same rows as one JSON object instead of text
(boards, items with their 1-based board line numbers and parsed due dates, the
per-row notes, the sweep and sync-staleness lines, and with --fetch the repo-settings
drift line as `settings`, never under --due-only) so another tool can consume
the machine-wide view without parsing the human report; ``--due-only`` filters
the items the same way it filters the text. Items come in board order (the text
report sorts overdue-first) and there is no header tally — derive counts from
``items``. The text report stays the human surface and is unchanged.

Answers and decisions (TD-036): an item may end with ``Answers: a | b.`` (the
session's proposed answers) and ``Decided: <text> (YYYY-MM-DD).`` (written by
``board_edit.py decide`` on a person's action). A decided item stays on the
board and stays due, but it waits on a session, not the person: the reports
mark it so and list it first, ``--due-only`` shows it whether or not it is due,
the nudge never pushes it as due, and ``--json`` carries ``answers``,
``default``, ``consequences``, ``decided`` and ``waiting_on`` per item. One answer's label may
end in `` (default)`` — the one the session recommends (TD-066): stripped from the answer's
text, carried as ``default``, and shown in the reports' tag. An answer may say what it leads
to after its first `` — `` (TD-121): ``answers`` carries the labels, ``consequences`` the rest
beside them ("" for none).

For a tool that draws the board (TD-075) — so that it parses neither a board line nor a
sentence of this report: each ``--json`` item carries ``session`` and ``host`` (from its
``(session <name> on <host>)`` head; null when the head is not that shape) and ``refs`` (what
``Context:`` names, in order: ``TD-NNN`` or ``<repo>#TD-NNN``, ``PR #N``, ``branch <name>`` —
the branch best-effort, see ``item_refs``; empty when there is none) and ``ref_states`` (each TD's and PR's
``state`` — archived with its ``resolved`` date, open, unresolved; open, merged, closed — stated, never
judged, see ``ref_states``; a bare TD neither the ledger nor the archive has carries a
``warning``, TD-153; the full text report prints them as a ``refs:`` line under the item); each board carries ``fetch_case`` — one of ``skipped | none |
matches | behind | local | both | unrelated`` (``FETCH_CASES``), null when no fetch was asked —
and ``fetch_why`` for a skip, beside ``fetch_note``, whose sentence is for people. The
SessionStart line clips an item at ``MAX_ITEM_CHARS`` but prints a reply tail
(`` — <name>, YYYY-MM-DD: …``, after the item's ``Due:``, written by ``board_edit.py reply``)
whole after it, and each ``--json`` item carries them as ``replies`` (``by``, ``date``,
``text``, in order; empty when there is none).

The SessionStart line (``--report --due-only``, run by cadence_hooks.sh; cadence.md §3.9.1): at most
12 items (``DUE_ONLY_LIST_CAP``), then how many more; an item's title is clipped at 200 characters
(``MAX_ITEM_CHARS``). With ``--own-board`` the other repos are one line, counted from their boards on
disk and never fetched, and the overdue escalation and the board-size warning are this repo's alone.
With ``--fetch`` it also names this repo's open PRs older than ``pr-stale-days``, a draft only from 14 days
(``DRAFT_STALE_DAYS``) or ``pr-stale-days`` where that is longer, and marked *draft*; one whose files
already match its base marked *nothing left to merge*; an origin it cannot read gets one line saying
the PRs were not checked. An item's detail block is never on that line: the full report prints it
under the item, at most 20 lines (``MAX_DETAIL_LINES``), each clipped, and ``--json`` carries it as
``detail``. A hidden item (``Hide until:``) is left out everywhere but the board-size count.

The report ends with the person's own cadence layers that hold work no other machine has, and one whose
harvest stamp is old or could not be read (cadence.md §9.18.10): never under ``--due-only``; ``--json`` carries the lines as
``layers``. ``--fetch`` fetches each clone first; without it, *behind* is as of the last fetch.

One line more, once for the machine and never under ``--due-only``: betterleaks, which the pre-push hook searches
commits for secrets with, is not on ``PATH``, and a repo of the roster does not set ``secret-scan = "off"``
(cadence.md §7.20; ``--json``: ``secret_scan``). ``--due-only``'s own line is for the repo it runs in, printed when
``check_secrets.py --ask`` has a question about that program to file or close there, or cannot tell.

``--unattended`` (with ``--due-only --own-board``; cadence.md §3.9.3) is that line for a session nobody is
driving: it lists only what a session can act on — a decided item, a due item with a reply, a due
``watch``, a date that cannot be read, a board in a newer format — under the same clip and cap. This
repo's other due items wait on the person and are one line of counts: how many, by kind, and how many
are past ``escalate-overdue-days``. It never says to file an overdue item or to triage the board.

What waits on the person on each repo's ledger is in every report beside its board (TD-393, ledger_needs.py):
the session-start line lists this repo's, twelve at most, and counts the others'; the full report has all of it;
``--json`` carries it per repo as ``ledger``, null where there is none. A repo whose ledger declares
``Ledgerboard: 4`` keeps its sweep stamps there and may keep no board. The other repos' ledgers get
``ATTENTION_DUE_LEDGER_BUDGET`` seconds at session start (default 6); one there was no time for is named.

``--remote`` reads the ledger of a moved repo too (TD-434), a call for each entry, the smallest ledger first,
inside the tier's one budget (``ATTENTION_GH_BUDGET``, default 60 s). A ledger it did not read, or not whole, is
named. Of a repo that has not moved it reads the board alone.

Usage:
    nudge_user_attention.py [--board PATH] [--dry-run] [--force-weekly]
    nudge_user_attention.py --report [--board PATH ...] [--fetch] [--due-only] [--json]
"""

import argparse
import hashlib
import io
import json
import logging
import os
import re
import signal
import subprocess
import sys
import time
import urllib.parse
import urllib.request
from collections.abc import Callable, Iterable, Iterator
from dataclasses import dataclass, field
from datetime import date, datetime, timezone
from pathlib import Path
from typing import TYPE_CHECKING, TypeVar

if TYPE_CHECKING:
    from types import ModuleType

    from forge import GitHub, GitLab
    from ledger_needs import Needs

sys.path.insert(0, str(Path(__file__).resolve().parent))
import entry_id as I  # sibling SYNC script: the form of an entry's id (TD-358)
import ledgerboard as LB
from ledgerboard import (  # noqa: F401 # sibling SYNC file: the board format, defined once (ShiftLead/ledgerboard); re-exported
    ANSWER_SPLIT_RE,
    ANSWERS_RE,
    CONTEXT_RE,
    DECIDED_RE,
    DEFAULT_MARK_RE,
    DUE_ATTEMPT_RE,
    DUE_RE,
    HEAD_HOST_RE,
    HEAD_RE,
    KIND_RE,
    KINDS,
    LIVE_LOOK_ANSWERS,
    REF_BRANCH_RE,
    REF_FILE_RE,
    REF_PR_RE,
    REPLY_TAIL_RE,
    Board,
    BoardItem,
    _raw_answers,
    _trailer,
    context_refs,
    detail_block,
    due_tag,
    item_head,
    item_record,
    item_refs,
    load_board,
    needs_you,
    parse_answers,
    parse_decided,
    parse_default,
    parse_replies,
    reply_span,
    version_problem,
)

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
logger = logging.getLogger("nudge_user_attention")


class FormatTooNew(ValueError):
    """A ledger or board that declares a newer major of the formats than the ledgerboard package reads."""


_Read = TypeVar("_Read", bound=str | Board | None)   # checked() gives back what it was given


def checked(text: _Read, where: object) -> _Read:
    """`text` (a ledger's text, or a board's ``Board``) once ledgerboard's version_problem() finds nothing in it;
    else FormatTooNew naming
    `where` (TD-133, cadence.md §2.12.7). The spec's rule is that a reader meeting a newer major reads
    nothing and says so, and no parser checks for its caller — so every agent-cadence script that
    parses a ledger or a board reads it through here (this script, ledger.py, ledger_next_id.py,
    check_cadence.py), and a reader added later does too; board_edit.py, which imports ledgerboard
    alone, calls version_problem() itself."""
    why = version_problem(text if isinstance(text, Board) else (text or ""))
    if why:
        raise FormatTooNew(f"{where}: {why}. The cure is an `agent-cadence bump` (cadence.md §2.12.7)")
    return text

def _default_boards() -> list[Path]:
    boards = []
    env = os.environ.get("USER_ATTENTION_BOARD")
    if env:
        boards.append(Path(env))
    # Run through the launcher (TD-129) this script is in a cached tree, not the repo: the
    # launcher names the repo in CADENCE_REPO_ROOT. A copy in the repo finds it beside itself.
    root = os.environ.get("CADENCE_REPO_ROOT", "").strip()
    boards.append((Path(root) if root else Path(__file__).resolve().parent.parent) / "docs" / "user_attention.md")
    return boards

TELEGRAM_MAX = 4096  # characters in one message: sendMessage refuses a longer one whole
MAX_ITEM_CHARS = 200
# TD-084: the reports print an item's detail block under it, each line clipped like the head
# and at most this many lines — a board read from origin is text anyone who can push wrote.
MAX_DETAIL_LINES = 20
# The thresholds (TD-134): each a cadence_config.py key of the board's own repo, today's value its
# default. LIMITS holds the values for the board being read: use_limits(root) sets them before each
# board, so the functions below read the board's repo's values without each taking a root.
#   board-size-warn (TD-039): a board past this many open items is warned about (report and
#     SessionStart line).
#   escalate-overdue-days (TD-039): an item overdue this long is ledger material, not board
#     material — the report says "ledger it" and /stranded-work proposes the move. The other
#     trigger, an item snoozed twice, needs the board's git history, so the sweep checks that one
#     (docs/procedures/stranded-work.md).
#   sweep-every, deep-sweep-every (TD-12, TD-13): see sweep_note.
#   pr-stale-days (TD-052): see open_pr_lines.
LIMIT_DEFAULTS = {"sweep-every": 10, "deep-sweep-every": 30, "pr-stale-days": 2,
                  "escalate-overdue-days": 14, "board-size-warn": 15}
LIMITS = dict(LIMIT_DEFAULTS)
# A draft of days is work in progress; one of weeks is forgotten (TD-546). Fixed, not a setting: a longer
# pr-stale-days moves it.
DRAFT_STALE_DAYS = 14
_limits_cache: dict[str, tuple[dict, list[str]]] = {}


def use_limits(root: Path | None) -> list[str]:
    """Set LIMITS to root's values (env, the repo's docs/cadence.toml, the machine's file, the
    default — cadence.md §9.18). Returns what could not be read: a key that cannot be read keeps
    its default and is named, never silently replaced. No cadence_config.py beside this script
    (a consumer synced before TD-134) is the defaults."""
    key = str(root) if root is not None else ""
    if key not in _limits_cache:
        vals, problems = dict(LIMIT_DEFAULTS), []
        try:
            sys.path.insert(0, str(Path(__file__).resolve().parent))
            import cadence_config as C
        except ImportError:
            C = None
        if C is not None:
            try:
                files = C.sources(str(root) if root is not None else None)
            except C.ConfigError as e:
                files, problems = [], [str(e)]
            for k in LIMIT_DEFAULTS:
                if k not in C.KEYS:
                    continue
                try:
                    vals[k] = int(str(C.resolve(k, files)[0]))
                except (C.ConfigError, TypeError, ValueError) as e:
                    problems.append(f"{e} — using {vals[k]}")
        _limits_cache[key] = (vals, problems)
    vals, problems = _limits_cache[key]
    LIMITS.update(vals)
    BOARD["moved"] = root is not None and declares_moved(root / "docs" / "ledger")
    return problems


def text_moved(ledger: str | None) -> bool:
    """Whether a ledger's text declares ``Ledgerboard: 4`` or later: the one statement of what a moved repo is."""
    return LB.format_major(ledger or "") >= LB.MOVED_MAJOR


def declares_moved(ledger: Path) -> bool:
    """Whether the ledger directory's README.md declares ``Ledgerboard: 4``: what needs the person is on its entries there, and the board
    takes notes alone (TD-394). False with no ledger to read."""
    try:
        return text_moved((ledger / LB.LEDGER_README).read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError):
        return False


BOARD = {"moved": False}   # of the board being read, set with LIMITS
# TD-039: the SessionStart line lists at most this many items, then says how many more.
DUE_ONLY_LIST_CAP = 12



def _fs_ls(path: str) -> list[str] | None:
    """A directory's entries, each subdirectory's name ending ``/`` (the ``ls`` ``load_board()`` takes); None
    when ``path`` is no directory."""
    if not os.path.isdir(path):
        return None
    return sorted(n + "/" if os.path.isdir(os.path.join(path, n)) else n for n in os.listdir(path))


def _fs_read(path: str) -> str | None:
    try:
        return Path(path).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None


def board_exists(path: Path) -> bool:
    """A board at ``path``: its file (a v2 board, or a v3 board's stub), or the v3 directory beside it."""
    return path.is_file() or (path.suffix == ".md" and path.with_suffix("").is_dir()) or path.is_dir()


def load_local(path: Path, since: date | None = None) -> Board:
    """The board at ``path`` on disk, through ledgerboard's load_board() (v3.0, TD-263): a v2 file and its archive,
    or a v3 board's directory, through its stub or named itself (a stub that is missing reads the directory
    beside it). Raises OSError for a board file it may not read; else what it could not read is in the Board's
    ``problems``."""
    p = str(path)
    if path.is_file():
        path.open("rb").close()   # an unreadable board file is an OSError the reports name, never an empty board
    if not path.exists() and p.endswith(".md") and path.with_suffix("").is_dir():
        p = str(path.with_suffix(""))
    return load_board(p, _fs_ls, _fs_read, since=since)


def item_words(item: BoardItem) -> str:
    """The item as the reports print it (v3.0): its words, then each reply, `` — <by>, <date>: <words>``."""
    return item.words + "".join(f" — {by}, {d}: {w}" for by, d, w in item.replies)


def item_context_refs(item: BoardItem) -> list[str]:
    """The TDs, PRs and branches the item's ``Context`` names (v3.0: never a reply's)."""
    return context_refs(item.context) if item.context else []


def board_problems_note(board: Board) -> str | None:
    """What the read of the board skipped or could not settle (ledgerboard's ``Board.problems``: a duplicate
    item a merge kept, a file it cannot read), which is settled by hand: a duplicate by taking the extra copy out,
    as the board's form lets it (TD-466), since no writer's command names one of two copies."""
    if not board.problems:
        return None
    where, what = board.problems[0]
    more = f" (and {len(board.problems) - 1} more)" if len(board.problems) > 1 else ""
    cure = ""
    if any(why.startswith("duplicate:") for _, why in board.problems):
        cure = ("; a duplicate: write again, as a new item, what only an unread copy holds and is still wanted, then "
                "`git rm` every file named but the one read (cadence.md §3.4.9)" if board.form == "dir" else
                "; a duplicate: keep one of the lines named (the answered one, else the one replied to), note under it a copy that alone "
                "holds a reply or detail, and delete the others, each with its detail lines, in a pull request that "
                "does no more (cadence.md §3.4.2)")
    return (f"⚠ {len(board.problems)} board problem(s) — {where}: {what}{more}; settle each by hand{cure}")


def needing(board: Board, today: date) -> list[BoardItem]:
    """The open items that need the person, in board order: ledgerboard's needs_you() (v2.3, TD-213) —
    every open item but one its `Hide until:` hides until a later date (a decided item never is). What
    this report lists, surfaces, escalates and counts; a hidden item stays on the board (its size counts
    it), and in --json with `hidden: true`."""
    live = {id(it) for it, _, _ in needs_you(board, today)}
    return [it for it in board.items if id(it) in live]


def escalation(item: BoardItem, today: date) -> str | None:
    """Why this item belongs in the ledger rather than on the board (TD-039), or None.
    Not for fyi (it has no date to miss), a decided item (a session's work order) or a hidden one
    (the person snoozed it: `Hide until:`, TD-213)."""
    if item.kind == "fyi" or item.decided is not None or item.hidden(today):
        return None
    days = item.overdue_days(today)
    if days is not None and days >= LIMITS["escalate-overdue-days"]:
        return f"overdue {days}d"
    return None


def size_note(items: list[BoardItem]) -> str | None:
    """TD-039: the warning for a board past board-size-warn open items."""
    if len(items) <= LIMITS["board-size-warn"]:
        return None
    return (f"⚠ {len(items)} open items on this board (over {LIMITS['board-size-warn']}) — triage them "
            "(`board_edit.py done`; what is durable debt `ledger.py new` first): the board is only \"a human must act\" (cadence.md §3)")


def kind_counts(items: list[BoardItem]) -> str:
    """'decide 2, act 1, unmarked 3' — the kinds present, in KINDS order (TD-039)."""
    n = {k: sum(1 for i in items if i.kind == k) for k in (*KINDS, None)}
    return ", ".join(f"{k or 'unmarked'} {c}" for k, c in n.items() if c)


def _clip(text: str) -> str:
    return text if len(text) <= MAX_ITEM_CHARS else text[: MAX_ITEM_CHARS - 1] + "…"


def _detail_lines(item: BoardItem) -> list[str]:
    """TD-084: the item's detail block as the reports print it — indented under the item,
    each line clipped, at most MAX_DETAIL_LINES, then how many more (--json has them all)."""
    out = [f"      {_clip(d)}" for d in item.detail[:MAX_DETAIL_LINES]]
    if len(item.detail) > MAX_DETAIL_LINES:
        out.append(f"      … {len(item.detail) - MAX_DETAIL_LINES} more line(s) — --json has them all")
    return out



def _clip_keep_replies(item: BoardItem) -> str:
    """The SessionStart line's clip (TD-075): the item's words are cut at MAX_ITEM_CHARS as ever, but its
    replies — what the person said back on it — are printed whole after them. A reply lost to the clip is an
    answer the session it was written for never reads."""
    whole = item_words(item)
    if not item.replies or len(whole) <= MAX_ITEM_CHARS:
        return _clip(whole)
    return _clip(item.words) + whole[len(item.words):]



def item_tag(item: BoardItem, today: date, escalate: bool = True) -> str:
    """due_tag (with the recommended answer, TD-066), or — for a decided item (TD-036) —
    who it now waits on and since when. ``escalate=False`` (an unattended session, TD-351) leaves out
    the advice to file a long-overdue item and close it; the days overdue are in the tag either way."""
    if item.decided is None:
        if item.bad_due is not None:
            again = ("write it on its ledger entry, `ledger.py ask` or `ledger.py step`, with --due YYYY-MM-DD" if BOARD["moved"]
                     else "`board_edit.py add` it again with --due YYYY-MM-DD")
            return f"⚠ unparseable due date {_clip(item.bad_due)} — `board_edit.py done` it and {again}"
        rec = f" · default: {_clip(item.default)}" if item.default else ""
        if item.kind == "fyi":
            base = "fyi" + (" · ⚠ an fyi carries no Due: — `board_edit.py done` it and `board_edit.py add` "
                            "it again without --due" if item.fyi_due else "")
        elif item.kind == "watch":
            days = item.overdue_days(today)
            base = "watch · " + ("no check-by date" if item.due is None
                                 else f"check by {item.due.isoformat()}" if days is None
                                 else "check today" if days == 0 else f"check {days}d overdue")
        else:
            base = due_tag(item, today)
        esc = escalation(item, today) if escalate else None
        esc_tag = f" · ⚠ {esc} — `ledger.py new` it, then `board_edit.py done` it here" if esc else ""
        return base + rec + esc_tag
    text, on = item.decided
    age = (today - on).days
    since = f", {age}d ago" if age > 0 else ""
    return f"decided: {_clip(text)} on {on.isoformat()}{since} — waiting on a session"


def _report_sort_key(item: BoardItem, today: date) -> tuple[int, int]:
    """Decided first (oldest decision leading — a session's work order, TD-036), then
    overdue (most overdue leading), then dated soonest-first, then undated; then the
    watch items the same way, then fyi (TD-039: reported apart from the to-dos)."""
    if item.decided is not None:
        return (-1, item.decided[1].toordinal())
    if item.kind == "fyi":
        return (7, 0)
    if item.kind == "watch":
        days = item.overdue_days(today)
        return (4, -days) if days is not None else (5, item.due.toordinal()) if item.due else (6, 0)
    days = item.overdue_days(today)
    if days is not None:
        return (0, -days)
    if item.due is not None:
        return (1, item.due.toordinal())
    return (2, 0)


def surfaces_at_start(item: BoardItem, today: date) -> bool:
    """What the SessionStart line (--due-only) shows: every decided item, due or not,
    because it is a session's work order; an item whose Due: cannot be read (it might be
    due — TD-053); otherwise only due and overdue items — never an fyi (TD-039), and never an item
    the person hid (`Hide until:` a later date, ledgerboard's needs_you(), TD-213)."""
    if item.hidden(today) or (item.kind == "fyi" and item.decided is None):
        return False
    return item.decided is not None or item.bad_due is not None or item.overdue_days(today) is not None


def for_a_session(item: BoardItem, today: date) -> bool:
    """Of the items surfaces_at_start() shows, one a session can act on (TD-351): decided (its work order),
    a date nobody can read, a due ``watch`` (a session's own check, cadence.md §3.3.3), or a reply (the
    person's words to the session it names, §3.5.4). Any other waits on the person."""
    return surfaces_at_start(item, today) and (item.decided is not None or item.bad_due is not None
                                               or item.kind == "watch" or bool(item.replies))


def build_message(items: list[BoardItem], today: date, weekly: bool, ledger: list[str] | None = None,
                  moved: bool = False) -> str | None:
    """The single message for this run, whatever its length, or None if nothing to send. ``ledger``: the lines for the ledger of the
    board's repo; ``moved``: they name questions or steps of a moved repo, so the message says how to answer one."""
    # A decided item is a session's work order, not the person's (TD-036): not pushed as due.
    due_items = [(i, i.overdue_days(today)) for i in items if i.decided is None]
    due_items = [(i, d) for i, d in due_items if d is not None]

    lines: list[str] = []
    if due_items:
        lines.append(f"📌 attention board — {len(due_items)} item(s) due:")
        for item, _days in sorted(due_items, key=lambda p: -p[1]):
            lines.append(f"• ({due_tag(item, today)}) {_clip(item_words(item))}")

    if weekly and items:
        lines.append("")
        lines.append(f"🗓 Weekly board review — {len(items)} open item(s):")
        for item in items:
            marker = f" [due {item.due.isoformat()}]" if item.due else " [no due date]"
            lines.append(f"• {_clip(item_words(item))}{marker}")
        # (The old "run /stranded-work" Monday reminder is retired — TD-7/TD-12:
        # the Swept:/Swept-deep: staleness warnings are its pull-side successor.)

    on_board = bool(lines)
    if ledger:
        lines += [*([""] if lines else []), *ledger]
    if not lines:
        return None
    lines.append("")
    if on_board:
        import cadence_config as C  # sibling SYNC script: how a printed command names a script
        lines.append(f"Snooze: `{C.script_command('board_edit.py')} snooze --board <board> --id <id> --to <date>` hides an item until then; "
                     "its Due: stays the deadline.")
    if moved:
        lines.append('Answer: `ledger.py answer TD-n "<answer>"`; "Not yet" with `--until <date>` puts one off.')
    return "\n".join(lines)


def send_command(cmd: str, text: str) -> bool:
    """Pipe the message to an arbitrary shell command's stdin (NUDGE_COMMAND)."""
    try:
        r = subprocess.run(cmd, shell=True, input=text.encode(), timeout=120, check=False)
        if r.returncode != 0:
            logger.error("NUDGE_COMMAND exited %d", r.returncode)
        return r.returncode == 0
    except Exception:
        logger.exception("NUDGE_COMMAND failed")
        return False


def telegram_parts(text: str) -> list[str]:
    """``text`` in pieces Telegram takes, cut between lines; a line longer than a whole piece is cut inside. Counted in
    UTF-16 units, as Telegram counts text offsets: never fewer than its characters. No piece is blank: it refuses those."""
    parts, rest = [], text.strip()
    while rest:
        head = rest.encode("utf-16-le")[:2 * TELEGRAM_MAX].decode("utf-16-le", "ignore")  # ignore: half an emoji at the cut
        if head != rest and rest[len(head)] != "\n" and "\n" in head:
            head = head[:head.rindex("\n")]
        parts.append(head.rstrip())
        rest = rest[len(head):].lstrip()
    return parts


def send_telegram(text: str, token: str, chat_id: str) -> bool:
    """Best-effort Telegram push, in as many messages as the text needs. True only when every one was taken; one that
    fails does not hold back the rest."""
    parts = telegram_parts(text)
    sent = [_send_telegram_part(part, token, chat_id) for part in parts]
    if not all(sent) and len(parts) > 1:
        logger.error("Telegram took %d of the message's %d parts", sum(sent), len(parts))
    return all(sent)


def _send_telegram_part(text: str, token: str, chat_id: str) -> bool:
    try:
        payload = urllib.parse.urlencode(
            {"chat_id": chat_id, "text": text, "disable_web_page_preview": "true"}
        ).encode()
        req = urllib.request.Request(f"https://api.telegram.org/bot{token}/sendMessage", data=payload)
        with urllib.request.urlopen(req, timeout=30) as resp:
            ok = resp.status == 200
        if not ok:
            logger.error("Telegram send failed: HTTP %s", resp.status)
        return ok
    except Exception:
        logger.exception("Telegram send failed")
        return False


def _normalize_source_url(source: str) -> str | None:
    """Anonymous-https form of the lock's source (legacy slug, https, or ssh).

    Always anonymous https regardless of the URL's own auth form: an ssh or
    credentialed URL would hang or fail in a cron with no agent/TTY, and the
    check must never use (or expose) credentials. A bare ``owner/repo`` slug
    becomes a github.com URL only because that is what the old locks that wrote
    one meant — it is not a guess about any other remote (TD-098).
    """
    source = source.strip()
    if not source:
        return None
    if re.fullmatch(r"[\w.-]+/[\w.-]+", source):  # legacy slug owner/repo
        return f"https://github.com/{source}"
    m = re.fullmatch(r"(?:ssh://)?git@([\w.-]+)(?::\d+)?[:/](.+?)(?:\.git)?/?", source)
    if m:  # ssh port (if any) dropped — the https host serves the web UI/API
        return f"https://{m.group(1)}/{m.group(2)}"
    m = re.fullmatch(r"https?://(?:[^@/]+@)?([\w.-]+(?::\d+)?)/(.+?)(?:\.git)?/?", source)
    if m:
        return f"https://{m.group(1)}/{m.group(2)}"
    return None


# The forge adapter (TD-103): origin_forge() and forge_unread_line() live in forge.py, beside
# this script, with every forge call the open-PR line, the settings line and the remote tier
# make. Without it (a partial install) each of those says it could not look.
try:
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import forge as F
    origin_forge = F.origin_forge            # re-exported: callers and tests read them here
    forge_unread_line = F.forge_unread_line
except Exception as _e:  # noqa: BLE001
    F = None
    _FORGE_GONE = f"PRs not checked: scripts/forge.py could not be imported ({type(_e).__name__}: {_e})"

    def origin_forge(root: Path) -> tuple[str, str | None]:
        return "other", None

    def forge_unread_line(host: str) -> str:
        return _FORGE_GONE


def _forge(root: Path | None = None, **kw: Path | str | dict | float | None) -> "GitHub | GitLab | None":
    """The backend for root, or None when there is none (no forge.py, an unsupported forge)."""
    if F is None:
        return None
    try:
        return F.backend(root or Path("."), **kw)
    except F.ForgeUnreadable:
        return None


# What a pin runs (cadence.md §9.19): an upstream commit touching none of these changes nothing a
# pinned repo runs, so it never makes the pin read as behind (TD-035's rule, for a pin).
PAYLOAD_PATHS = ("files/", "launcher/", "sync.sh")


def _fresh_upstream_clone(url: str) -> tuple[Path, str] | None:
    """(root, origin/<default>) of an agent-cadence clone on this machine's roster whose origin is
    `url` (TD-035); None when there is none — or when that clone's origin/<default> is not the
    remote's tip right now (a live ls-remote, the same call the fallback makes): a clone nobody
    re-fetched must never answer "in step" for a repo that is behind."""
    for root in read_registry() or []:
        if not ((root / "sync.sh").is_file() and (root / "files").is_dir()):
            continue
        r = subprocess.run(["git", "-C", str(root), "remote", "get-url", "origin"],
                           check=False, capture_output=True, timeout=5)
        if r.returncode != 0 or _normalize_source_url(r.stdout.decode(errors="replace")) != url:
            continue
        branch = default_branch(root)
        ref = f"origin/{branch}"
        local = subprocess.run(["git", "-C", str(root), "rev-parse", "--verify", "-q", ref],
                               check=False, capture_output=True, timeout=5)
        live = subprocess.run(["git", "ls-remote", url, f"refs/heads/{branch}"], check=False,
                              capture_output=True, timeout=5, env={**os.environ, "GIT_TERMINAL_PROMPT": "0"})
        tip = live.stdout.split()[0].decode("ascii", errors="replace") if live.returncode == 0 and live.stdout else ""
        if not tip or local.stdout.decode(errors="replace").strip() != tip:
            return None          # stale or unverifiable: the caller falls back to the uncertain line
        return root, ref
    return None


def _read_pin(toml: Path) -> tuple[str, str] | None:
    """(source, ref) of the [agent-cadence] pin in a repo's docs/cadence.toml; None when there is
    none or it cannot be read (an older Python has no tomllib: nothing to say, not a failure)."""
    if not toml.is_file():
        return None
    try:
        import tomllib
    except ImportError:
        return None
    pin = tomllib.loads(toml.read_text(encoding="utf-8")).get("agent-cadence")
    if not isinstance(pin, dict):
        return None
    source, ref = pin.get("source"), pin.get("ref")
    if not isinstance(source, str) or not isinstance(ref, str) or not re.fullmatch(r"[0-9a-f]{40}", ref):
        return None
    return source, ref


def _git_out(root: Path, *args: str) -> tuple[int, str]:
    r = subprocess.run(["git", "-C", str(root), *args], check=False, capture_output=True, timeout=5)
    return r.returncode, r.stdout.decode(errors="replace").strip()


def _behind_in_clone(root: Path, tip: str, ref: str) -> tuple[bool, str | None]:
    """(whether the upstream clone at ``root`` can tell, the line when the pin ``ref`` is behind its ``tip``)."""
    rc, upstream = _git_out(root, "log", "-1", "--format=%H", tip, "--", *PAYLOAD_PATHS)
    if rc != 0 or not upstream or _git_out(root, "cat-file", "-e", f"{ref}^{{commit}}")[0] != 0:
        return False, None
    if _git_out(root, "merge-base", "--is-ancestor", upstream, ref)[0] == 0:
        return True, None
    _, n = _git_out(root, "rev-list", "--count", f"{ref}..{tip}", "--", *PAYLOAD_PATHS)
    return True, (f"🔄 cadence pin behind ({n or '?'} payload commit(s) since the pin {ref[:8]} → "
                  f"upstream {upstream[:8]}): move it with an `agent-cadence bump` PR in this repo.")


def _moved_at_remote(url: str, ref: str) -> str | None:
    """The fallback's line, where the remote's HEAD is not the pin ``ref``."""
    r = subprocess.run(
        ["git", "ls-remote", url, "HEAD"],
        check=False,
        capture_output=True,
        timeout=5,
        env={**os.environ, "GIT_TERMINAL_PROMPT": "0"},
    )
    if r.returncode != 0 or not r.stdout:
        return None
    head = r.stdout.split()[0].decode("ascii", errors="replace")
    if head == ref:
        return None
    return (
        f"🔄 cadence upstream moved (pin {ref[:8]} → upstream {head[:8]}) — possibly only files "
        f"outside the payload; `agent-cadence bump` with no argument lists what is new."
    )


def _staleness(docs: Path) -> str | None:
    """staleness_line()'s answer for the repo whose docs/ is ``docs``, a failure raised."""
    pin = _read_pin(docs / "cadence.toml")
    if pin is None:
        if (docs / "cadence-sync.lock").is_file():
            return ("🔄 this repo still carries synced cadence copies (docs/cadence-sync.lock), and "
                    "nothing syncs them any more: `sync.sh --pin <repo>` moves it to a pin (TD-129).")
        return None
    source, ref = pin
    url = _normalize_source_url(source)
    if url is None:
        return None
    clone = _fresh_upstream_clone(url)
    if clone is not None:
        told, line = _behind_in_clone(*clone, ref)
        if told:
            return line
    return _moved_at_remote(url, ref)


def staleness_line(board: Path | None) -> str | None:
    """One extra report line if the board repo runs an older cadence than upstream holds.

    `board` is `Path | None` because a roster repo may have no board at all, and two of the
    three call sites pass the roster row's value straight through. Until 2026-09-18 the
    annotation said `Path`, `None.parent` raised, and the blanket `except Exception` below
    turned it into `return None` — so the check was *structurally unreachable* for exactly
    those repos and nothing said so. The None case is handled here, explicitly: no board
    means no `docs/` beside it to read, which is not a staleness answer but the absence
    of a question.

    Reads docs/cadence.toml next to the board (so the check targets the BOARD's repo even
    when this script runs from another repo's checkout). A pinned repo (cadence.md §9.19) is
    behind when upstream's last commit touching the payload (PAYLOAD_PATHS) is not in its
    pin — TD-035's rule: a ledger edit upstream never reads as "behind". An agent-cadence clone
    on this machine's roster, fetched to the remote's tip, answers it; without one the
    fallback is the remote HEAD via anonymous ``ls-remote``, which cannot tell a payload
    change from any other, so its line says so. A repo with no pin that still carries
    ``docs/cadence-sync.lock`` was synced, and nothing syncs it any more (TD-129): its line
    says to move it to a pin (TD-169). A pin whose source is a local path (which `adopt` accepts)
    gets no line: `_normalize_source_url` reads URLs only. Best-effort by design (plan P2 / TD-2): any parse,
    git, or network failure returns None — the nudge's core job must never be blocked by
    this check. Rides along only when a message is already being sent (incl. Mondays), so
    staleness alone never triggers a send.
    """
    if board is None:
        return None
    try:
        return _staleness(board.parent)
    except (OSError, subprocess.SubprocessError, UnicodeDecodeError, ValueError):
        # The best-effort family the docstring means: the file unreadable (a TOML error is a
        # ValueError), git missing or timing out, a remote that will not answer. Nothing to
        # say, nothing to see.
        logger.debug("Staleness check skipped", exc_info=True)
        return None
    except Exception:
        # Anything else is a defect in this function, and the nudge still must not die of
        # it — but it must not be invisible either. DEBUG in a cron is invisible; this is
        # the level at which a five-month-unreachable check would have been noticed.
        logger.warning("Staleness check failed unexpectedly (bug, not environment)", exc_info=True)
        return None


def deliver(text: str) -> bool:
    """Send via the first configured channel (see module docstring)."""
    cmd = os.environ.get("NUDGE_COMMAND")
    if cmd:
        return send_command(cmd, text)
    token = os.environ.get("TELEGRAM_BOT_TOKEN")
    chat_id = os.environ.get("TELEGRAM_CHAT_ID")
    if token and chat_id:
        return send_telegram(text, token, chat_id)
    logger.error(
        "No delivery channel configured — set NUDGE_COMMAND (message piped to its "
        "stdin) or TELEGRAM_BOT_TOKEN+TELEGRAM_CHAT_ID. Printing to stdout instead."
    )
    print(text)
    return False


def root_of(board: Path) -> Path:
    """The checkout a board's path is in: the directory above its ``docs/``."""
    board = board.resolve()
    return board.parent.parent if board.parent.name == "docs" else board.parent


def resolve_board(explicit: str | None, boardless: Callable[[Path], bool] = lambda _path: False) -> Path | None:
    """The first candidate with a board there, or whose repo needs none, as ``boardless`` says."""
    candidates = [Path(explicit)] if explicit else []
    candidates += _default_boards()
    for path in candidates:
        if board_exists(path) or boardless(path):
            return path
    logger.error("No attention board found (tried: %s)", ", ".join(str(p) for p in candidates))
    return None


# --- report mode (plan 2026-08-10 P2) ----------------------------------------


# TD-12 sweep staleness: /stranded-work stamps `Swept: YYYY-MM-DD (host, quick|deep)`
# on the board as its final step; deep runs also stamp `Swept-deep: YYYY-MM-DD`
# (TD-13), which quick runs never touch — so the last transcript-scan date
# survives later quick sweeps instead of being overwritten out of existence.
# The report warns past LIMITS["sweep-every"] days (or when the header is absent) and,
# separately, when no deep sweep is on record or the last one is past
# LIMITS["deep-sweep-every"] days (a `Swept:` stamp whose own mode is deep counts as deep
# recency, so pre-TD-13 stamps never false-warn "never"). Both are keys of the board's repo
# (TD-134, cadence.md §9.18; defaults 10 and 30: weekly-ish quick, monthly-ish deep) —
# documented with a parity note in cadence.md §3; change writer, reader, and doc together.
SWEEP_RE = re.compile(r"^Swept:\s*(?P<date>\d{4}-\d{2}-\d{2})\s*(?:\((?P<meta>[^)]*)\))?", re.MULTILINE)
# `^Swept:` cannot match a `Swept-deep:` line (the colon is anchored), so the
# two headers never shadow each other.
# On duplicate `Swept-deep:` lines (a hand-edit or merge leftover — the procedure
# replaces in place, so normal use never makes one) the FIRST match binds:
# fail-safe, it can only over-warn relative to a fresher line below it.
# In a moved repo both stamps are lines of the LEDGER's README.md, not the board's (TD-393).
# TD-125: the memory harvest stamps `Harvested: YYYY-MM-DD ([<host-alias>, ]<n> repos)` as a header line at
# column 0 of the person's own cadence layer file (cadence.md §7.13, §9.18) — not a board, since its
# record lives in the layer repo. memory_harvest.py `stamp` is the writer and imports HARVEST_RE from
# here, never re-typing it; harvest_note() is the reader (parity pair, cadence.md §7.9), and both find
# the line through harvest_stamp(). "Monthly-ish":
# warned past HARVEST_STALE_DAYS. No layer set, or a layer with no stamp yet, is silent: TD-125 itself
# is the reminder until the first run. `^Swept:` cannot match it, nor it a sweep stamp.
HARVEST_STALE_DAYS = 30
HARVEST_RE = re.compile(r"^Harvested:\s*(?P<date>\d{4}-\d{2}-\d{2})\s*(?:\((?P<meta>[^)]*)\))?")   # for one line
SWEEP_DEEP_RE = re.compile(r"^Swept-deep:\s*(?P<date>\d{4}-\d{2}-\d{2})\s*(?:\((?P<meta>[^)]*)\))?", re.MULTILINE)
# The mode marker the stranded-work procedure calls load-bearing. Matched as its own comma-separated
# token in the parenthesised meta — its format is `(<host>, quick|deep)` —
# so `(myhost, deep)` and bare `(deep)` both read. In a multi-token meta the first
# token is the host and is never read as a mode, so `(deep-box)` and even a host
# literally named `deep` in `(deep, <mode>)` can't satisfy the check by accident.
SWEEP_MODES = ("quick", "deep")


def sweep_mode(meta: str | None) -> str | None:
    """'quick' | 'deep' from a stamp's meta, or None when it claims neither."""
    if not meta:
        return None
    tokens = [tok.strip().lower() for tok in meta.split(",")]
    # the mode is a standalone token; the first token is the host and is never a mode
    for tok in tokens[1:] if len(tokens) > 1 else tokens:
        if tok in SWEEP_MODES:
            return tok
    return None


def _civil_date(text: str) -> date | None:
    """A stamp's date, or None where it names no day of the calendar."""
    try:
        return datetime.strptime(text, "%Y-%m-%d").date()  # noqa: DTZ007  # local civil dates by design (TD-15)
    except ValueError:
        return None


def _deep_sweep_note(content: str, today: date, swept_on: date, mode: str | None) -> str | None:
    """sweep_note()'s second half, once the Swept: stamp (its day and ``mode``) reads healthy: the deep sweep's own
    warning.

    TD-13: deep coverage has its own slot and threshold. One `Swept:` slot let
    a quick sweep overwrite the record of the last deep one, so a
    permanently-quick repo read as fully healthy while the transcript scan —
    the thing that recovers closed-session work — was deferred forever with
    no signal. Checked only after the main stamp reads healthy: the more
    urgent warning wins, and re-running the sweep refreshes both."""
    deep_on = None
    dm = SWEEP_DEEP_RE.search(content)
    if dm is not None:
        deep_on = _civil_date(dm.group("date"))
        if deep_on is None:
            return "⚠ unparseable Swept-deep: header — fix the date or re-run /stranded-work deep"
        if (today - deep_on).days < -1:
            return f"⚠ Swept-deep: date is in the future ({dm.group('date')}) — fix the stamp"
    # A Swept: stamp whose own mode is deep is a deep sweep on record — the
    # second header only exists to PRESERVE that recency, so its absence next
    # to a fresh deep-mode stamp (a pre-TD-13 writer) must not warn "never".
    if mode == "deep" and (deep_on is None or swept_on > deep_on):
        deep_on = swept_on
    if deep_on is None:
        return (f"{NO_DEEP_SWEEP} (quick sweeps only) — the transcript scan that "
                "recovers closed-session work has not run; run /stranded-work deep (cadence.md §3.10)")
    if (today - deep_on).days > LIMITS["deep-sweep-every"]:
        return (f"⚠ last deep sweep {(today - deep_on).days}d ago — quick sweeps since keep the "
                "board fresh but do not scan transcripts; run /stranded-work deep")
    return None


def sweep_note(content: str, today: date) -> str | None:
    """Staleness warning for the Swept: stamp in ``content``, the board's README.md or a moved ledger's; None when fresh."""
    m = SWEEP_RE.search(content)
    if m is None:
        return "⚠ never swept (no Swept: header) — run /stranded-work in this repo (cadence.md §3.10)"
    swept_on = _civil_date(m.group("date"))
    if swept_on is None:
        return "⚠ unparseable Swept: header — fix the date or re-run /stranded-work"
    age = (today - swept_on).days
    if age < -1:
        # future-dated stamp (typo'd year, badly wrong clock) would otherwise read
        # as fresh forever — the exact silent-health illusion the stamp exists to
        # kill. One day of tolerance: a host in a timezone ahead of the reader can
        # legitimately stamp "tomorrow" for up to ~21 hours (TD-15).
        return f"⚠ Swept: date is in the future ({m.group('date')}) — fix the stamp"
    if age > LIMITS["sweep-every"]:
        meta = f", {m.group('meta')}" if m.group("meta") else ""
        return f"⚠ last sweep {age}d ago ({m.group('date')}{meta}) — run /stranded-work in this repo"
    # Checked AFTER staleness on purpose: a stale stamp's fix (re-run the sweep)
    # also fixes a missing marker, so the more urgent line is the one to show.
    # A date alone is not a coverage claim — without this, `Swept: <today>` with no
    # mode read as full health, which is the illusion TD-12 exists to remove.
    mode = sweep_mode(m.group("meta"))
    if mode is None:
        return (f"⚠ Swept: {m.group('date')} claims no quick|deep mode — re-run "
                "/stranded-work so the stamp records the coverage it actually had")
    return _deep_sweep_note(content, today, swept_on, mode)


NO_DEEP_SWEEP = "⚠ no deep sweep on record"


def harvest_stamp(lines: list[str]) -> tuple[int, re.Match[str]] | None:
    """The layer file's stamp: the index of its first Harvested: line outside a code fence, and the match;
    None when there is none. The one finder, for harvest_note() and memory_harvest.py's write_stamp() (TD-418)."""
    import cadence_rule  # sibling SYNC script, loaded here alone: nothing else in this file needs it
    fence = ""
    for i, ln in enumerate(lines):   # an example inside a fence is not the stamp
        fence, fenced = cadence_rule.fence_step(fence, ln)
        m = None if fenced else HARVEST_RE.match(ln)
        if m is not None:
            return i, m
    return None


def harvest_note(content: str, today: date) -> str | None:
    """Staleness warning for the layer file's Harvested: stamp; None when fresh or never stamped."""
    found = harvest_stamp(content.splitlines())
    if found is None:
        return None
    m = found[1]
    try:
        on = datetime.strptime(m.group("date"), "%Y-%m-%d").date()  # noqa: DTZ007  # local civil dates by design (TD-15)
    except ValueError:
        return "⚠ unparseable Harvested: stamp in your layer — fix the date or re-run /memory-harvest"
    age = (today - on).days
    if age < -1:
        return f"⚠ Harvested: date is in the future ({m.group('date')}) — fix the stamp in your layer"
    if age > HARVEST_STALE_DAYS:
        meta = f", {m.group('meta')}" if m.group("meta") else ""
        return (f"⚠ last memory harvest {age}d ago ({m.group('date')}{meta}) — run /memory-harvest "
                "(cadence.md §7.13)")
    return None


def never_hosted(root: Path) -> bool:
    """TD-28: no session transcript for this repo — its own dir, its worktrees, or any
    subdirectory a session started in — exists on this machine, so a deep sweep would have
    nothing of its own to scan. Asked of the session adapter (agent_sessions.ever_ran,
    TD-100), which is deliberately broad: a sibling repo sharing the path's prefix counts as
    "ran", the safe direction for a line that hides a warning. False whenever it cannot
    tell — a tool the repo lists that cannot be looked at keeps the warning."""
    try:
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        import agent_sessions
        return agent_sessions.ever_ran(root) is False
    except Exception:  # noqa: BLE001 — cannot tell: keep the warning
        return False


def sweep_note_for(content: str, today: date, root: Path | None) -> str | None:
    """sweep_note, except that "no deep sweep on record" for a repo where no session has
    ever run on this machine says so instead of warning (TD-28): an unswept repo with a
    history of sessions is a gap; one with none is nothing to do here."""
    note = sweep_note(content, today)
    if note and note.startswith(NO_DEEP_SWEEP) and root is not None and never_hosted(root):
        return ("ℹ no deep sweep on record — and no session has run in this repo on this "
                "machine, so it has no transcripts to scan (work done on it from other repos' sessions "
                "is read by /stranded-work deep via list_sessions --roster --mentioning)")
    return note


def machine_dir() -> Path:
    """The machine-scope directory (cadence.md §9): AGENT_CADENCE_REG_DIR when set — it
    isolates only the roster, leaving gh's credentials under XDG_CONFIG_HOME alone
    (TD-029) — else ${XDG_CONFIG_HOME:-~/.config}/agent-cadence."""
    if os.environ.get("AGENT_CADENCE_REG_DIR"):
        return Path(os.environ["AGENT_CADENCE_REG_DIR"])
    return Path(os.environ.get("XDG_CONFIG_HOME") or str(Path.home() / ".config")) / "agent-cadence"


def registry_path() -> Path:
    return machine_dir() / "repos.txt"


def registry_entry(line: str) -> str:
    """The path one line of the roster names, or "" for none: a `#` starts a comment, blanks around it go."""
    return line.split("#", 1)[0].strip()


def read_registry() -> list[Path] | None:
    """Canonicalized, deduped roster entries; None when no registry file exists.
    The one parser of the file (cadence.md §9.4, TD-366): import it, never type it again.

    Read-time canonicalization + dedupe is the defense-in-depth half of the
    registry contract (writers canonicalize too) — spec: cadence.md §Machine
    scope. Entries are returned even if the path is gone; callers degrade
    per-entry with a note rather than dropping rows silently. A file that is there and
    cannot be read raises OSError, and one with a NUL byte in a path ValueError: never an
    empty roster.
    """
    reg = registry_path()
    if not reg.is_file():
        return None
    entries: list[Path] = []
    seen: set[str] = set()
    for raw in reg.read_text(encoding="utf-8", errors="replace").splitlines():
        line = registry_entry(raw)
        if not line:
            continue
        p = Path(os.path.realpath(line))   # not resolve(): it raises on a symlink loop before Python 3.13
        if str(p) not in seen:
            seen.add(str(p))
            entries.append(p)
    return entries


FETCH_TIMEOUT = 30.0  # s per repo fetch (plan P2.5 hang-proofing)
# --due-only --fetch (TD-030): the SessionStart runner (cadence_hooks.sh) bounds each
# child at 25 s (CADENCE_HOOK_CHILD_TIMEOUT), so the aggregate fetch budget sits well
# under it with room for python startup, the per-repo git show/merge-base calls and
# TD-052's one gh call. Exhaustion degrades to "fetch skipped" per remaining repo, never to a
# hung session start. Env override exists for the test suite.
DUE_FETCH_BUDGET = float(os.environ.get("ATTENTION_DUE_FETCH_BUDGET", "8"))
# TD-393: the seconds a session start gives to counting what waits on the OTHER repos' ledgers, inside the same
# 25 s; a ledger past it is named as not read, never counted as empty.
DUE_LEDGER_BUDGET = float(os.environ.get("ATTENTION_DUE_LEDGER_BUDGET", "6"))
# TD-044: a fetch past its time is stopped with SIGTERM first — git's signal handlers
# remove the .lock files it holds (refs, packed-refs, FETCH_HEAD) — and SIGKILLed only
# if it is still running after this grace. A bare SIGKILL mid-write left a lock that
# failed the person's next `git pull` in some OTHER repo, reading as unrelated.
FETCH_TERM_GRACE = 1.0


def run_graceful(cmd: list[str], timeout: float, env: dict | None = None) -> subprocess.CompletedProcess:
    """subprocess.run(capture_output=True) whose timeout sends SIGTERM, waits
    FETCH_TERM_GRACE, then SIGKILLs; raises TimeoutExpired either way. The command runs
    in its own process group and the signal goes to the GROUP: git's children (ssh, a
    remote helper) hold the output pipes open, so signalling git alone and draining the
    pipes would wait on them for as long as they live."""
    with subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, env=env, start_new_session=True) as p:
        try:
            out, err = p.communicate(timeout=max(timeout, 0))
        except subprocess.TimeoutExpired:
            _signal_group(p, signal.SIGTERM)
            try:
                p.wait(timeout=FETCH_TERM_GRACE)
            except subprocess.TimeoutExpired:
                _signal_group(p, signal.SIGKILL)
                p.wait()
            raise subprocess.TimeoutExpired(cmd, timeout) from None
        return subprocess.CompletedProcess(cmd, p.returncode, out, err)


def _signal_group(p: subprocess.Popen, sig: int) -> None:
    try:
        os.killpg(p.pid, sig)
    except (ProcessLookupError, PermissionError):
        pass


def current_repo(cwd: Path | None = None) -> Path | None:
    """The main-checkout root of the repo this process (or ``cwd``) runs in (cadence.md §9 path spec), or None."""
    try:
        r = subprocess.run(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"],
                           check=False, capture_output=True, text=True, errors="surrogateescape", timeout=5, cwd=cwd)  # a path need not be UTF-8 (TD-551)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return Path(r.stdout.strip()).parent.resolve() if r.returncode == 0 and r.stdout.strip() else None


@dataclass
class FetchResult:
    """Outcome of one repo's origin comparison (TD-030).

    note     — the human line for the full report.
    content  — when set, the Board to READ instead of the local one (v3.0: a
               ``Board``, read whole from the ref's directory or file):
               origin's copy, used only when the local board carries nothing
               origin lacks (see _fetch_board). None = read the local board.
    source   — the ref the content came from (e.g. "origin/main"), for labels.
    """
    note: str
    content: Board | None = None
    source: str | None = None
    # TD-075: which case the comparison found, as a word a tool can key on — the note's
    # sentence is for people and may be reworded. One of FETCH_CASES; `why` is set for a skip.
    case: str = "skipped"
    why: str | None = None


# skipped: no comparison was made (why says why) · none: origin has no board · matches ·
# behind: only origin moved (its copy is shown) · local: only this clone moved (unpushed) ·
# both: both moved · unrelated: no common history to tell
FETCH_CASES = ("skipped", "none", "matches", "behind", "local", "both", "unrelated")


def default_branch(root: Path, run: Callable[[list[str]], subprocess.CompletedProcess[bytes]] | None = None) -> str:
    """The repo's default branch NAME — cadence.md §9 "Default-branch rule": the first of
    origin/HEAD's target, init.defaultBranch, main, master that exists on origin (an
    unset or dangling origin/HEAD falls through); else main. Parity: the shell default_branch() copies and the other Python scripts
    follow the same rule; tests/test_default_branch.sh runs every copy. ``run`` (args ->
    CompletedProcess) lets --fetch keep these calls under its aggregate deadline."""
    def git(*args: str) -> str | None:
        if run is not None:
            r = run(list(args))
            return r.stdout.decode() if r.returncode == 0 else None
        try:
            r = subprocess.run(["git", "-C", str(root), *args], check=False, capture_output=True,
                               text=True, timeout=10)
        except (OSError, subprocess.TimeoutExpired):
            return None
        return r.stdout if r.returncode == 0 else None

    head = git("symbolic-ref", "-q", "--short", "refs/remotes/origin/HEAD")
    cfg = git("config", "init.defaultBranch")
    for b in ((head or "").strip().removeprefix("origin/"), (cfg or "").strip(), "main", "master"):
        if b and git("rev-parse", "--verify", "-q", f"refs/remotes/origin/{b}") is not None:
            return b
    return "main"


class _OriginBoard:
    """One repo's board, here and at its origin, each git call under _fetch_board()'s limits."""

    def __init__(self, root: Path, deadline: float | None) -> None:
        self.root, self.deadline = root, deadline
        self.env = {
            **os.environ,
            "GIT_TERMINAL_PROMPT": "0",
            "GIT_SSH_COMMAND": "ssh -o BatchMode=yes -o ConnectTimeout=5",
        }

    def git(self, args: list[str], cap: float) -> subprocess.CompletedProcess:
        # Every call — the network fetch AND the local show/merge-base calls —
        # is clipped to the remaining aggregate deadline, so a wedged .git
        # cannot push --due-only past its budget any more than a dead remote can.
        timeout = cap
        if self.deadline is not None:
            timeout = min(timeout, self.deadline - time.monotonic())
            if timeout <= 0.05:
                raise subprocess.TimeoutExpired(args, 0)
        return subprocess.run(["git", "-C", str(self.root), *args],
                              check=False, capture_output=True, timeout=timeout, env=self.env)

    def snapshot(self, ref: str, rels: list[str]) -> dict[str, str]:
        """{path: blob sha} of every file of the board at ``ref``: its file (or stub), a v2 archive, and each file
        under a v3 board's directory (v3.0, TD-263: a directory board is compared whole, never by its stub).
        Without --full-tree, git reads and prints the paths from ``root``, as local_snapshot() does: ``root`` may
        lie below the repo's top, and --full-tree then names the board at the top, another one (TD-369)."""
        r = self.git(["ls-tree", "-r", ref, "--", *rels], 10)
        if r.returncode != 0:
            return {}
        out: dict[str, str] = {}
        for ln in r.stdout.decode("utf-8", errors="replace").splitlines():
            meta, _, path = ln.partition("\t")
            parts = meta.split()
            if len(parts) == 3 and parts[1] == "blob":
                out[path] = parts[2]
        return out

    def local_snapshot(self, rels: list[str]) -> dict[str, str]:
        """The working tree's files of the board, as snapshot() lists a ref's (git's blob sha of each)."""
        out: dict[str, str] = {}
        for rel in rels:
            p = self.root / rel
            files = [p] if p.is_file() else sorted(q for q in p.rglob("*") if q.is_file()) if p.is_dir() else []
            for f in files:
                data = f.read_bytes()
                out[f.relative_to(self.root).as_posix()] = hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()  # noqa: S324  # git's object id, not a security hash
        return out

    def board_at(self, ref: str, rel: str, snap: dict[str, str]) -> Board:
        """The board at ``ref`` through load_board(), its ls from the snapshot's paths, its reads by blob."""
        def ls(path: str) -> list[str] | None:
            pre = path.rstrip("/") + "/"
            names = {k[len(pre):].split("/", 1)[0] + ("/" if "/" in k[len(pre):] else "") for k in snap if k.startswith(pre)}
            return sorted(names) if names else None

        def read(path: str) -> str | None:
            sha = snap.get(path)
            if sha is None:
                return None
            r = self.git(["cat-file", "blob", sha], 10)
            return r.stdout.decode("utf-8", errors="replace") if r.returncode == 0 else None
        return load_board(rel, ls, read)

    def fetch(self, branch: str) -> str | None:
        """Fetches the default branch alone; why it failed, or None.
        TD-044: only the default branch, and never --prune — this is a reader; it must
        not delete remote-tracking refs as a side effect. A clone with no ref for the
        default yet gets a plain fetch (still unpruned) so it can learn one."""
        have = self.git(["rev-parse", "--verify", "-q", f"refs/remotes/origin/{branch}"], 10).returncode == 0
        timeout = FETCH_TIMEOUT
        if self.deadline is not None:  # the SIGTERM grace comes out of the budget, not on top of it
            timeout = min(timeout, self.deadline - time.monotonic() - FETCH_TERM_GRACE)
            if timeout <= 0.05:
                raise subprocess.TimeoutExpired("git fetch", 0)
        # an explicit refspec: `fetch origin <branch>` updates only FETCH_HEAD where
        # remote.origin.fetch is narrowed, and the compare would read a stale ref as current
        r = run_graceful(["git", "-C", str(self.root), "fetch", "-q", "--no-prune", "origin",
                          *([f"+refs/heads/{branch}:refs/remotes/origin/{branch}"] if have else [])],
                         timeout, self.env)
        if r.returncode == 0:
            return None
        err = r.stderr.decode("utf-8", errors="replace").strip().splitlines()
        return err[-1] if err else "git fetch failed"

    def compare(self, board: Path, ref: str) -> FetchResult:
        """The three-way compare of _fetch_board()'s text, at ``ref`` once fetched."""
        root = self.root
        rel = (board.relative_to(root) if board.is_relative_to(root) else Path("docs/user_attention.md")).as_posix()
        stem = rel[:-3] if rel.endswith(".md") else rel
        rels = [rel, f"{stem}_archive.md", stem] if rel.endswith(".md") else [rel]
        origin = self.snapshot(ref, rels)
        if not origin:
            return FetchResult(f"fetched; no board at {ref}", case="none")
        local = self.local_snapshot(rels)
        if origin == local:
            return FetchResult(f"fetched; board matches {ref}", case="matches")
        mb = self.git(["merge-base", "HEAD", ref], 10)
        if mb.returncode != 0:
            return FetchResult(f"fetched; board DIFFERS from {ref} (no common history to compare) — pull/push; showing local",
                               case="unrelated")
        base = self.snapshot(mb.stdout.decode().strip(), rels)
        if local == base:
            return FetchResult(
                f"fetched; local clone is behind — showing {ref}'s board (pull to catch up)",
                content=self.board_at(ref, rel, origin), source=ref, case="behind")
        if origin == base:
            return FetchResult(f"fetched; board DIFFERS from {ref} (local edits not pushed) — push for the cross-machine view",
                               case="local")
        return FetchResult(f"fetched; board DIFFERS from {ref} (both sides changed) — pull/push; showing local",
                           case="both")


def _fetch_board(root: Path, board: Path, deadline: float | None = None) -> FetchResult:
    """Opt-in origin comparison for one repo; NEVER hangs, never raises.

    Mandatory hang-proofing (plan P2.5): GIT_TERMINAL_PROMPT=0 + BatchMode ssh
    with a 5 s connect timeout, FETCH_TIMEOUT subprocess cap on the fetch and
    10 s on each local call — ALL of them further clipped to the remaining
    aggregate ``deadline`` when one is given — and every failure path degrades
    to a 'fetch skipped' note. A board that is missing locally is fine: it
    reads as no files and the compare decides whether origin's copy is the answer.

    Three-way compare (TD-030): the local working tree's board vs the board at
    origin/<default> vs the board at their merge-base — every file of it (v3.0,
    TD-263): the board file or stub, a v2 archive, and each file under a v3
    board's directory, compared by git's blob ids. Branch-independent —
    whatever branch or detached state the repo is on.
      local == origin            → matches
      local == base, origin ≠    → origin moved and local is untouched: read
                                   ORIGIN's board (content set), say so. This is
                                   the service-account append case — the line
                                   exists only on origin until someone pulls.
      origin == base, local ≠    → local edits not pushed: read local, say so.
      all three differ           → diverged: read local, flag it (no safe
                                   automatic answer).
    Reading origin's blob never mutates the clone beyond the fetch itself — a
    report must not fast-forward repos it is only inspecting.
    """
    boards = _OriginBoard(root, deadline)
    try:
        branch = default_branch(root, run=lambda a: boards.git(a, 10))
        why = boards.fetch(branch)
        if why is not None:
            return FetchResult(f"fetch skipped ({why})", why=why)
        return boards.compare(board, f"origin/{branch}")
    except subprocess.TimeoutExpired:
        if deadline is not None and time.monotonic() >= deadline - FETCH_TERM_GRACE - 0.05:
            return FetchResult("fetch skipped (budget exhausted)", why="budget exhausted")
        return FetchResult("fetch skipped (timeout)", why="timeout")
    except Exception as e:  # noqa: BLE001 — a dead report row beats a dead report
        return FetchResult(f"fetch skipped ({e})", why=str(e))


# --- Remote board tier (TD-6, plan 2026-08-13) -------------------------------
# Budget convention mirrors TD-10's GIT_TIMEOUT/GIT_BUDGET in
# check_claude_memory.sh: a per-call cap and an aggregate per-run cap, both
# named constants. Unlike the SessionStart hook (where exhaustion degrades to
# silence), --remote is a user-invoked report, so exhaustion prints an
# incomplete-note — never a stuck report, never a fake all-clear. The env
# overrides exist for the test suite only.
GH_TIMEOUT = float(os.environ.get("ATTENTION_GH_TIMEOUT", "10"))    # s per gh call
GH_BUDGET = float(os.environ.get("ATTENTION_GH_BUDGET", "60"))     # s aggregate
GH_LIST_LIMIT = int(os.environ.get("ATTENTION_GH_LIST_LIMIT", "500"))


def _remote_filter_path() -> Path:
    return machine_dir() / "remote_repos.txt"


def _read_remote_filter() -> tuple[dict[str, dict], list[str]]:
    """({host: {"discover": bool, "owners": [...], "repos": [...]}}, lines on a host the tier
    cannot read) from the optional machine-local filter. A line is `owner`, `owner/repo` or
    `host/owner/repo` (github.com's when no host is named, TD-103); on a GitLab host
    `host/group` names a group or user and `host/group/sub/repo` a project; a bare host
    (`gitlab.com`, `github.com`) is full discovery there — the user and their groups or orgs
    (TD-110). Repos on github.com are `owner/repo`, on GitLab `group/…/repo`, host apart.

    Missing file OR a file with no entries both mean "no filter" (D1 as
    amended 2026-08-13): full discovery, user + orgs, on GitHub. Same comment/blank
    conventions as repos.txt.
    """
    hosts: dict[str, dict] = {}
    elsewhere: list[str] = []
    f = _remote_filter_path()
    if not f.is_file():
        return hosts, elsewhere

    def host(h: str) -> dict:
        return hosts.setdefault(h, {"discover": False, "owners": [], "repos": []})

    for raw in f.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        first, _, rest = line.strip("/").partition("/")
        if F is not None and "." in first and (first.lower() == "github.com" or F.is_gitlab_host(first.lower())):
            # a GitHub owner never has a dot in it, so a dotted first part is a host
            h = host(first.lower())
            if not rest:
                h["discover"] = True
            else:
                h["owners" if "/" not in rest else "repos"].append(rest)
            continue
        if "/" not in line:
            host("github.com")["owners"].append(line)
            continue
        key = F.repo_key(line) if F is not None else None
        if key and key[0] != "github.com":
            elsewhere.append(line)
        else:
            host("github.com")["repos"].append(line)   # as before: the forge says what it makes of it
    return hosts, elsewhere


def _last_verdict(pr: dict) -> str | None:
    """The review verdict its comments leave standing, or None.
    A `cadence-review:` counts only from someone with a say in the repo, since comments come from anyone who can
    open a PR. Its verdict may sit on any line, the last one counting (TD-087)."""
    verdicts = []
    for c in pr.get("comments") or []:
        if not c.get("trusted"):
            continue
        hits = re.findall(r"^[ \t]*cadence-review:[ \t]*(SHIP|FIXED|BLOCK)\b",
                          c.get("body") or "", re.I | re.M)
        if hits:
            verdicts.append(hits[-1].upper())
    return verdicts[-1] if verdicts else None


def _old_pr(root: Path, forge: "GitHub | GitLab", pr: dict, deadline: float | None) -> tuple[int, str] | None:
    """(its age in days, its line) of a pull request open pr-stale-days or longer, a draft DRAFT_STALE_DAYS
    where that is longer; None for a younger one, or one with no readable date."""
    if F is None:
        return None
    try:
        created = datetime.fromisoformat(pr["created_at"].replace("Z", "+00:00"))
    except (KeyError, ValueError, AttributeError):
        return None
    age = (datetime.now(timezone.utc) - created).days
    draft = bool(pr.get("draft"))
    if age < (max(DRAFT_STALE_DAYS, LIMITS["pr-stale-days"]) if draft else LIMITS["pr-stale-days"]):
        return None
    verdict = _last_verdict(pr)
    mark = f", reviewed {verdict} — unmerged" if verdict else ""
    # TD-114: a PR whose changes all landed by another PR reads like any stale one, and a
    # session had to diff it to find nothing to merge (shiftlead#1728). Local git, bounded
    # by what is left of the budget; "cannot tell" says nothing.
    left = 5.0 if deadline is None else min(5.0, deadline - time.monotonic())
    if left > 0.5 and F.nothing_left(root, pr.get("base"), pr.get("head_sha"), left):
        # a draft is only named: whether to close it is its owner's call (TD-546)
        mark = ", nothing left to merge" + ("" if draft else " — close it as superseded")
    # This text lands in every session's context (TD-051), and titles come from anyone who can
    # open a PR: a title is one line of plain words, clipped.
    title = " ".join("".join(ch if ch.isprintable() else " " for ch in str(pr.get("title") or "")).split())
    num = forge.ref(pr["number"]) if isinstance(pr.get("number"), int) else "?"   # #N, or GitLab's !N
    return age, f"  • {num} {title[:100]} ({age}d open{', draft' if draft else ''}{mark})"


def open_pr_lines(root: Path, deadline: float | None) -> list[str]:
    """TD-052: the SessionStart line's other half — this repo's open PRs older than
    pr-stale-days (its repo's key, TD-134), a draft only from DRAFT_STALE_DAYS and marked as one
    (TD-546), a reviewed-but-unmerged one marked as such (the highest-value case: PR #89 sat
    seven days reviewed FIXED and nothing said so), and one with nothing left to merge — its
    files already the same on origin/<base> — marked superseded (TD-114, forge.nothing_left:
    local git). One gh call, clipped to what is left of the fetch budget; offline, no gh, or any
    failure is silence — but an origin that is not GitHub is said, once, never silence (TD-098)."""
    kind, host = origin_forge(root)
    if (kind, host) == ("other", "none"):   # TD-105: said once, not a warning — nothing is unread
        return [forge_unread_line("none")]
    if kind == "other":
        return [f"⚠ {forge_unread_line(host or '?')}"]
    timeout = 5.0 if deadline is None else min(5.0, deadline - time.monotonic())
    if timeout < 0.5:
        return []
    forge = _forge(root, cwd=root)
    if forge is None or F is None:
        return []
    try:
        prs = forge.open_prs(30, timeout)
    except (F.ForgeUnreadable, OSError, ValueError, TypeError):
        return []
    old = [o for o in (_old_pr(root, forge, pr, deadline) for pr in prs) if o is not None]
    if not old:
        return []
    old.sort(key=lambda p: -p[0])
    return [f"⚠ {len(old)} open PR(s) in {root.name} older than {LIMITS['pr-stale-days']} days — merge, close, "
            "or say on the board why they wait (cadence.md §3):"] + [ln for _, ln in old]


def _local_origin(root: Path) -> str | None:
    """Normalized (anonymous-https, lowercased) origin URL of a local repo."""
    try:
        r = subprocess.run(["git", "-C", str(root), "remote", "get-url", "origin"],
                           check=False, capture_output=True, text=True, timeout=10)
    except Exception:  # noqa: BLE001 — a missing origin just means no dedup match
        return None
    if r.returncode != 0:
        return None
    url = _normalize_source_url(r.stdout.strip())
    return url.lower() if url else None


# TD-034 tier 2: the merge settings cadence.md §4 assumes. adopt_repo_settings.sh checks and
# applies them one repo at a time; this only REPORTS, in the --fetch report, so drift is seen
# without anyone remembering to run it. One copy: each backend's settings_wanted, which that
# script reads through `forge.py wanted` (TD-104; this name is GitHub's, kept for its tests).
CADENCE_SETTINGS = dict(F.GitHub.settings_wanted) if F is not None else {}


def _no_auto_delete() -> set[str]:
    """owner/repo names (lowercased) listed in the machine-scope no_auto_delete.txt: repos
    that keep "Automatically delete head branches" off on purpose (they stack PRs, §4), so
    the settings line never nags about it. Same format as remote_repos.txt: a
    `host/owner/repo` line names that host's repo, an older `owner/repo` one github.com's."""
    try:
        lines = (machine_dir() / "no_auto_delete.txt").read_text(encoding="utf-8").splitlines()
    except OSError:
        return set()
    out = set()
    for ln in lines:
        ln = ln.split("#", 1)[0].strip().lower()
        if not ln:
            continue
        key = F.repo_key(ln) if F is not None else None
        out.add(key[1] if key and key[0] == "github.com" else ln)
    return out


def _settings_off(want: dict, got: dict) -> list[str] | None:
    """Each setting of ``want`` that ``got``, the forge's JSON, has otherwise; None where one cannot be read."""
    off = []
    for name, value in want.items():
        have = got.get(name)
        # Not readable here: GitHub reads a non-admin's as null, GitLab leaves the key out (its
        # squash template is null until set, which is drift) — cannot say, so say nothing.
        if name not in got or (have is None and isinstance(value, bool)):
            return None
        if have == value:
            continue
        if isinstance(value, bool):
            off.append(f"{name} {'on' if have else 'off'}")
        else:
            off.append(f"{name} {'unset' if have is None or F is None else F.show(have)}")
    return off


def settings_line(root: Path, spent: dict) -> str | None:
    """One "⚙ repo settings" line when the repo's merge settings (GitHub's, or GitLab's since
    TD-104), or a public GitHub repo's secret scanning, disagree with the cadence; None when they agree, there is no origin, or the forge
    cannot answer (offline, unauthenticated, a non-admin cannot see them) — never a guess,
    never a write. An origin no backend reads gets a "not checked" line instead, so the row
    never reads clean (TD-098)."""
    kind, slug = origin_forge(root)
    if (kind, slug) == ("other", "none"):
        return None   # no forge, no merge settings to compare (TD-105)
    if kind == "other":
        why = forge_unread_line(slug or "?").removeprefix("PRs not checked: ")
        return f"⚙ repo settings not checked: {why}"
    forge = _forge(root, spent=spent, per_call=GH_TIMEOUT, total=GH_BUDGET)
    if kind not in ("github", "gitlab") or slug is None or forge is None or F is None:
        return None
    want = dict(forge.settings_wanted)
    # a GitHub under a name of its own is listed with its host: `o/r` alone is github.com's (TD-403)
    listed = f"{forge.host}/{slug}" if kind == "github" and forge.host else slug
    if listed.lower() in _no_auto_delete():
        want.pop(forge.auto_delete)   # a repo that stacks PRs, by choice (§4)
    rc, out, _err = forge.repo_settings(slug)
    if rc != 0:
        return None
    try:
        got = json.loads(out)
    except ValueError:
        return None
    off = _settings_off(want, got)
    if off is None:
        return None
    # GitLab's automatic rebase (TD-469): one its JSON does not show adds nothing.
    off += [f"{r.name} off" for r in forge.merge_scans(got) if r.state == "drift"]
    # A public repo's secret scanning, judged from the JSON already read (TD-372). An unreadable one adds
    # nothing, and what would cost another call (the dependency alerts, GitLab's scanning) is the script's to name.
    off += [f"{r.name} off" for r in forge.secret_scans(got) if r.state == "drift"]
    if not off:
        return None
    import cadence_config as C  # sibling SYNC script: how a printed command names a script
    return (f"⚙ repo settings differ from cadence.md §4: {', '.join(off)} — "
            f"`{C.script_command('adopt_repo_settings.sh')} --check` for the detail (never applied from here)")


def _forge_why(rc: int, err: str, forge: "GitHub | GitLab", fallback: str) -> str:
    """Why a forge call gave no answer, in a few words."""
    if rc == -3:
        return f"{forge.cli} not installed"
    return "budget exhausted" if rc == -2 else (err.strip().splitlines() or [fallback])[-1]


def _shown_repo(host: str, name: str) -> str:
    return name if host == "github.com" else f"{host}/{name}"


def _discovered_owners(host: str, forge: "GitHub | GitLab", lines: list[str]) -> list[str] | None:
    """The forge's user and the orgs or groups they are in, with a line for what could not be asked; None where the
    user could not be named."""
    on, kind = ("", "org") if host == "github.com" else (f" on {host}", "group")
    rc, out, err = forge.whoami()
    if rc != 0:
        lines.append(f"⚠ remote tier unavailable{on} ({_forge_why(rc, err, forge, f'{forge.cli} could not name the user')})")
        return None
    user = out.strip()
    rc, out, err = forge.owners()
    if rc == 0:
        return [user, *(o for o in out.split() if o)]
    lines.append(f"⚠ {kind} discovery failed{on} ({_forge_why(rc, err, forge, f'{kind} listing failed')})"
                 f" — {kind} repos not covered")
    return [user]


def _owner_repos(host: str, owner: str, forge: "GitHub | GitLab", lines: list[str]) -> list[str]:
    """The names of an owner's repos that are not archived, with a line where they were not all listed."""
    at = _shown_repo(host, owner)
    rc, out, err = forge.list_repos(owner, GH_LIST_LIMIT)
    if rc != 0:
        lines.append(f"⚠ repo list failed for {at} ({_forge_why(rc, err, forge, 'repo list failed')})"
                     " — that owner not covered")
        return []
    try:
        listed = json.loads(out)
        names = [r["name"] for r in listed if not r.get("archived")]
    except (ValueError, KeyError, TypeError, AttributeError):
        lines.append(f"⚠ repo list unparseable for {at} — that owner not covered")
        return []
    if len(listed) >= GH_LIST_LIMIT:
        lines.append(f"⚠ repo list truncated at {GH_LIST_LIMIT} for {at} — remote coverage incomplete")
    return names


def _host_repos(host: str, spec: dict, forge: "GitHub | GitLab", lines: list[str]) -> tuple[list[tuple[str, str]], bool]:
    """([(host, repo as that forge names it)] to look for a board in, whether the host's user could be asked for)."""
    owners, asked = list(spec["owners"]), True
    if spec["discover"]:
        found = _discovered_owners(host, forge, lines)
        asked = found is not None
        # the forge's user first, then the ones the filter names, then the user's orgs
        owners = [*found[:1], *owners, *found[1:]] if found is not None else owners
    repos = [(host, r) for r in spec["repos"]]
    for owner in owners:
        repos += [(host, n) for n in _owner_repos(host, owner, forge, lines)]
    return repos, asked


def _probe_boards(probes: list[tuple[str, str]], forges: dict, today: date) -> tuple[dict[str, Board], list[tuple[str, str]], int]:
    """(each board found, by its repo as shown; the repos that could not be asked and why; how many were asked before
    the budget ran out)."""
    boards: dict[str, Board] = {}
    unprobeable: list[tuple[str, str]] = []
    probed = 0
    for h, name in probes:
        forge = forges[h]
        rc, out, err = forge.read_file(name, "docs/user_attention.md")
        if rc == -2:
            break
        probed += 1
        if rc == 0:
            boards[_shown_repo(h, name)] = _remote_board(forge, name, out, today)
        elif F is None or rc != F.NOT_FOUND:        # no board: silent by design
            unprobeable.append((_shown_repo(h, name), _forge_why(rc, err, forge, "probe failed")))
    return boards, unprobeable, probed


def _remote_unread_line(unread: list[tuple[str, str]]) -> str:
    """The one line for the remote ledgers that were not read, by why."""
    by_reason: dict[str, list[str]] = {}
    for name, reason in unread:
        by_reason.setdefault(reason, []).append(name)
    return (f"⚠ ledger not read in {len(unread)} repo(s), so what waits on the person there is not known: "
            + "; ".join(f"{', '.join(names)} ({_clip(reason)})" for reason, names in by_reason.items()))


def _remote_sections(boards: dict[str, Board], ledgers: dict[str, list[str]], today: date) -> list[str]:
    """A section for each remote repo with a board or a moved ledger."""
    lines: list[str] = []
    for name in sorted({*boards, *ledgers}):
        lines += ["", f"== {name} (remote-only, pushed state)"]
        if name in boards:
            lines += _remote_board_lines(name, boards[name], today)
        lines += ledgers.get(name, [])
    return lines


def remote_tier(local_roots: list[Path], today: date, spent: dict | None = None) -> list[str]:
    """Render the remote-only tier (TD-6): discover boards on GitHub — and on a GitLab host
    remote_repos.txt names (TD-110) — that no local row covers. Returns printable lines;
    every failure mode degrades to a ⚠ note — a per-repo failure must never ride the same
    silent path as a genuine 404, and discovery failure must never render as "no remote
    boards". Every forge call shares the one budget.
    """
    lines: list[str] = ["-- Remote tier (GitHub, pushed state only) --"]
    spent = spent if spent is not None else {"t": 0.0, "hit": False}

    if F is None:
        lines.append(f"⚠ remote tier unavailable ({forge_unread_line('?')})")
        return lines
    hosts, elsewhere = _read_remote_filter()
    if elsewhere:
        lines.append(f"⚠ {len(elsewhere)} remote_repos.txt line(s) on a host the remote tier cannot "
                     f"read yet, not covered (first: {elsewhere[0]}; TD-103)")
    if not hosts and not elsewhere:   # a filter naming only other hosts is still a filter
        hosts = {"github.com": {"discover": True, "owners": [], "repos": []}}
    order = sorted(hosts, key=lambda h: (h != "github.com", h))   # GitHub first, as before
    label = ", ".join("GitHub" if h == "github.com" else h for h in order) or "GitHub"
    lines[0] = f"-- Remote tier ({label}, pushed state only) --"

    forges: dict = {}
    candidates: list[tuple[str, str]] = []
    unavailable = False
    for h in order:
        kw = {"spent": spent, "per_call": GH_TIMEOUT, "total": GH_BUDGET}
        forges[h] = F.GitHub(**kw) if h == "github.com" else F.GitLab(slug=h, **kw)
        found, asked = _host_repos(h, hosts[h], forges[h], lines)
        candidates += found
        unavailable = unavailable or not asked

    local = {u for u in (_local_origin(r) for r in local_roots) if u}
    probes = sorted((c for c in dict.fromkeys(candidates)
                     if f"https://{c[0]}/{c[1]}".lower() not in local),      # local rows win (fresher)
                    key=lambda c: _shown_repo(*c))
    if not probes and unavailable:
        return lines
    boards, unprobeable, probed = _probe_boards(probes, forges, today)
    if spent["hit"]:
        lines.append(f"⚠ remote tier incomplete (budget exhausted after {probed} of {len(probes)} repos)")
    if unprobeable:
        n, (first, reason) = len(unprobeable), unprobeable[0]
        lines.append(f"⚠ {n} repo(s) unprobeable (first: {first}: {reason})")

    # TD-434: the ledgers after every board, so that they cost no board its place in the budget
    ledgers, unread = _remote_ledgers([(_shown_repo(h, name), forges[h], name) for h, name in probes], dict(unprobeable), _forge_why)
    if unread:
        lines.append(_remote_unread_line(unread))

    lines[0] = (f"-- Remote tier ({label}, pushed state only) — {len(boards)} remote-only "
                f"board(s){f' and {len(ledgers)} moved ledger(s)' if ledgers else ''} across {probed} repo(s) probed --")
    return lines + _remote_sections(boards, ledgers, today)


def _remote_board_lines(name: str, content: Board, today: date) -> list[str]:
    """One remote board's section: its open items, or why it was not read."""
    try:
        checked(content, name)
    except FormatTooNew as e:
        return [f"  ⚠ not read: {e}"]
    if content.form is None and content.problems:
        return [f"  ⚠ not read: {content.problems[0][1]}"]
    lines = []
    for item in sorted(needing(content, today), key=lambda i: _report_sort_key(i, today)):
        lines.append(f"  • ({due_tag(item, today)}) {_clip(item_words(item))}")
        lines.extend(_detail_lines(item))  # TD-084
    return lines or ["  (no open items)"]


def _remote_ledgers(repos: list[tuple[str, "GitHub | GitLab", str]], failed: dict[str, str],
                    why: Callable[..., str]) -> tuple[dict[str, list[str]], list[tuple[str, str]]]:
    """What waits on the person on the ledgers of ``repos`` ((shown name, forge, the forge's name)) that moved (TD-434):
    ({shown name: its section's lines}, [(shown name, why its ledger was not looked at)]). One call a repo reads its
    ledger's ``README.md``, and only where that declares ``Ledgerboard: 4`` is each entry read, a call each: the
    smallest ledger first, so that one large ledger does not take the budget from the rest. A repo in ``failed`` did
    not answer for its board, and is not asked again."""
    unread, moved = [], []
    for shown, forge, name in repos:
        if shown in failed:
            unread.append((shown, failed[shown]))
            continue
        rc, readme, err = _remote_file(forge, name, f"docs/ledger/{LB.LEDGER_README}")
        if (F is not None and rc == F.NOT_FOUND) or (rc == 0 and not text_moved(readme)):
            continue
        if rc != 0:
            unread.append((shown, why(rc, err, forge, "read failed")))
            continue
        moved.append((shown, forge, name, readme))
    return _remote_entries(moved, why) if moved else {}, unread


def _remote_entries(moved: list[tuple[str, "GitHub | GitLab", str, str]], why: Callable[..., str]) -> dict[str, list[str]]:
    """{shown name: its section's lines} of the ``moved`` repos ((shown name, forge, the forge's name, the ledger's
    ``README.md``)), whose entries are read here."""
    try:
        import ledger_needs as K
    except Exception as e:  # noqa: BLE001 — a detector never fails the report (cadence §7): each ledger is named as unread
        return {m[0]: [_remote_unread(f"{type(e).__name__}: {e}")] for m in moved}
    out, sized = {}, []
    for shown, forge, name, readme in moved:
        ls, get = _remote_reads(forge, name, why)
        names, reason = ls("docs/ledger")
        if names is None:
            out[shown] = [_remote_unread(reason)]
        else:
            sized.append((len(K.remote_files(names)), shown, readme, names, ls, get))
    today = K.utc_today()
    for _size, shown, readme, names, ls, get in sorted(sized, key=lambda r: r[:2]):
        n = K.read_remote(shown, readme, names, ls, get, today)
        out[shown] = [*([_remote_unread(n.problem)] if n.problem else []), *needs_section(K, n, today)] \
            or ["  (nothing on its ledger waits on the person)"]
    return out


def _remote_file(forge: "GitHub | GitLab", name: str, path: str) -> tuple[int, str, str]:
    """The forge's ``read_file()``, a file that is not UTF-8 text a failure like any other, never the report's end."""
    try:
        return forge.read_file(name, path)
    except UnicodeError as e:
        return 1, "", f"not UTF-8 text ({e.reason})" if isinstance(e, UnicodeDecodeError) else str(e)


def _remote_reads(forge: "GitHub | GitLab", name: str, why: Callable[..., str]) -> tuple[Callable, Callable]:
    """(ls, get) over one remote repo: each gives what it read, or None and why not."""
    def ls(path: str) -> tuple[list[str] | None, str]:
        rc, got, err = forge.list_dir(name, path)
        return (got, "") if rc == 0 else (None, why(rc, err, forge, "listing failed"))

    def get(path: str) -> tuple[str | None, str]:
        rc, got, err = _remote_file(forge, name, path)
        return (got, "") if rc == 0 else (None, why(rc, err, forge, "read failed"))
    return ls, get


def _remote_unread(why: str) -> str:
    return f"  ⚠ ledger not read, or not all of it, so what waits on the person there may be missing here: {_clip(why)}"


def _remote_board(forge: "GitHub | GitLab", name: str, stub: str, today: date) -> Board:
    """A remote repo's board (v3.0, TD-263), read through the forge: ``stub`` is ``docs/user_attention.md``'s
    text — a v2 board, or a v3 board's stub, whose directory is read through the forge's ``list_dir`` (GitHub's
    contents API, GitLab's repository tree: TD-266), its archive from this month alone (the remote tier shows
    open items). A directory the forge cannot list reads the stub alone: an empty Board naming the missing
    directory."""
    def ls(path: str) -> list[str] | None:
        if path == "docs/user_attention.md":
            return None
        rc, names, _err = forge.list_dir(name, path)
        return names if rc == 0 else None

    def read(path: str) -> str | None:
        if path == "docs/user_attention.md":
            return stub
        rc, out, _err = forge.read_file(name, path)
        return out if rc == 0 else None
    return load_board("docs/user_attention.md", ls, read, since=today.replace(day=1))


def _item_json(item: BoardItem, today: date) -> dict:
    """ledgerboard's item record (the board's API, TD-075/TD-084), plus this report's escalation (TD-039)."""
    return {**item_record(item, today), "escalate": escalation(item, today)}


def _names_for(root: Path | None, items: Iterable[BoardItem], cache: dict) -> tuple[str, ...]:
    """The prefixes to read ``items``' Contexts with (TD-358): those of the ledger of the board's own repo, in the checkout
    and at origin's default branch. Asked only where a Context holds an id-shaped word that is not ``TD``'s, so a
    session start in repos without a name of their own pays nothing."""
    if root is None or not any(I.prefix(m[0]) != I.TD for it in items for m in re.finditer(I.ID, it.context or "")):
        return ()
    names = cache.setdefault("names", {})
    if str(root) not in names:
        def at_origin(path: str) -> str | None:
            r = subprocess.run(["git", "-C", str(root), "show", f"origin/{default_branch(root)}:{path}"],
                               capture_output=True, text=True, timeout=10, check=False)
            return r.stdout if r.returncode == 0 else None
        try:
            there = I.names_in(at_origin)
        except (OSError, subprocess.SubprocessError):
            there = ()   # git did not answer: the checkout's alone
        names[str(root)] = (*I.names_on_disk(root), *there)
    return names[str(root)]


def _find_siblings() -> None:
    """Let an import find the scripts beside this one, wherever it is run from."""
    here = os.path.dirname(os.path.abspath(__file__))
    if here not in sys.path:
        sys.path.insert(0, here)


def _pr_state(n: int, root: Path, cache: dict) -> tuple[str | None, str]:
    """(the state of a pull request in the board's repo or None, why not), asked of the forge once per report."""
    key = (str(root), n)
    if key not in cache.setdefault("prs", {}):
        _find_siblings()
        import forge as F  # sibling SYNC script: the forge's PR read
        try:
            # cwd: the board's repo — `gh pr view N` names no repo, so it asks the one it runs in
            fg = cache.setdefault("forges", {}).get(str(root)) or F.backend(root, cwd=str(root))
            cache["forges"][str(root)] = fg
            cache["prs"][key] = ((fg.pr(n).get("state") or "").lower() or None, "")
        except F.ForgeUnreadable as e:
            cache["prs"][key] = (None, f"the forge did not answer: {e}")
    return cache["prs"][key]


def _entry_state(ref: str, root: Path | None, cache: dict) -> dict:
    """What ref_states() says of an entry, through ledger.py's resolver."""
    if "roster" not in cache:
        _find_siblings()
        import ledger as L  # sibling SYNC script: the TD resolver (it imports this one)
        cache["roster"] = L.Roster()
    if "#" in ref:
        st = cache["roster"].resolve(ref)
    elif root is None:
        st = {"state": "unresolved", "resolved": None, "why": "no repo for this board"}
    else:
        st = cache["roster"].state(root, ref)
    warning = f"not this repo's: write `<repo>#{ref}`" if "#" not in ref and st.get("missing") else None
    return {"state": st["state"], "resolved": st.get("resolved"), "why": st.get("why") or "", "warning": warning}


def ref_states(refs: list[str], root: Path | None, fetch: bool, cache: dict) -> list[dict]:
    """TD-152: the state of each TD and PR an item's ``Context:`` names — stated, never judged: a board
    item whose refs are all done is still the person's until it is closed (stranded-work step 1).
    A bare ``TD-NNN`` is the board's own repo's and ``<repo>#TD-NNN`` a roster repo's, each read
    through ledger.py's resolver (origin/<default> where fetched): archived (with its Resolved date),
    open or unresolved. A ``PR #N`` is asked of the forge only under ``fetch``, once per report, so the
    SessionStart line stays offline (and never under ``--due-only``), in the board's repo; otherwise, and
    when the forge cannot answer, its state is null
    and ``why`` says so. A branch is not looked up. ``cache`` lives for one report. A bare ``TD-NNN`` the
    board's ledger and archive both lack carries a ``warning`` (TD-153): another repo's entry is written
    ``<repo>#TD-NNN`` (cadence.md §3.3), and a bare one reads as this repo's (a wrong entry, where the
    number exists here, is beyond what this can see)."""
    out: list[dict] = []
    for ref in refs:
        if ref.startswith("branch "):
            continue
        rec: dict = {"ref": ref, "state": None, "resolved": None, "why": "", "warning": None}
        try:
            if not ref.startswith("PR #"):
                rec.update(_entry_state(ref, root, cache))
            elif not fetch:
                rec["why"] = "not looked up (no --fetch)"
            elif root is None:
                rec["why"] = "no repo for this board"
            else:
                rec["state"], rec["why"] = _pr_state(int(ref[4:]), root, cache)
        except Exception as e:  # noqa: BLE001 — a detector never fails the report (cadence §7): the ref says why it is unread
            rec["why"] = f"not read — {type(e).__name__}: {e}"
        out.append(rec)
    return out


def ref_states_line(states: list[dict]) -> str | None:
    """The report's line under an item: each ref and its state, as ref_states gives them."""
    if not states:
        return None
    parts = []
    for r in states:
        word = r["state"] or "state unknown"
        if r["state"] == "archived" and r["resolved"]:
            word += f" {r['resolved']}"
        if r["state"] in (None, "unresolved") and r["why"]:
            word += f" ({r['why']})"
        if r.get("warning"):
            word += f" ⚠ {r['warning']}"
        parts.append(f"{r['ref']} {word}")
    return "      refs: " + " · ".join(parts)


def own_layer_lines(fetch: bool) -> list[str]:
    """The person's own cadence layers whose clone holds work no other machine has (TD-126 (3)):
    a layer repo is no cadence repo, so it is read from the `layers` setting, never the roster.
    An install without cadence_layer.py has none; any other failure is one line, never the report."""
    here = os.path.dirname(os.path.abspath(__file__))
    if here not in sys.path:
        sys.path.insert(0, here)
    try:
        import cadence_layer
    except ModuleNotFoundError as e:
        if e.name == "cadence_layer":
            return []
        return [f"⚠ not read — {type(e).__name__}: {e}"]
    except Exception as e:  # noqa: BLE001 — a sibling that fails to load, however it does, is one line, never the report
        return [f"⚠ not read — {type(e).__name__}: {e}"]
    try:
        lines = cadence_layer.attention(fetch)
    except Exception as e:  # noqa: BLE001 — a detector never fails the report (cadence §7)
        return [f"⚠ not read — {type(e).__name__}: {e}"]
    own = None
    try:  # the harvest's stamp (TD-125): a read of the own layer file, never a fetch
        own = cadence_layer.own_layer()
        if own is not None and own.is_file():
            note = harvest_note(own.read_text(encoding="utf-8", errors="replace"), date.today())  # noqa: DTZ011  # civil dates (TD-15)
            if note:
                lines.append(f"• {note}")
    except Exception as e:  # noqa: BLE001 — a detector never fails the report (cadence §7)
        if not cadence_layer.said_unread(lines, own, e):
            lines.append(f"⚠ harvest stamp not read — {type(e).__name__}: {e}")
    return lines


def secret_scan_line(ask: bool) -> str | None:
    """What check_secrets.py has to say of the scan before a push (cadence.md §7.20, TD-378). ``ask``: the
    session-start line for the repo this runs in, to ask the person about a scanner that is not installed or close
    that question; else the full report's one line for the machine. A failure is said, and never fails the report."""
    try:
        import check_secrets as S  # sibling SYNC script, loaded here alone: it reads boards through this one
        return S.ask_line() if ask else S.missing_line(read_registry() or [])
    except Exception as e:  # noqa: BLE001 — a detector never fails the report (cadence §7)
        return f"⚠ not known whether pushes here are searched for secrets — {type(e).__name__}: {e}"


def has_ledger(root: Path) -> bool:
    """Whether the checkout at ``root`` holds a ledger, in either layout (cadence.md §2)."""
    return (root / "docs" / "ledger").is_dir() or (root / "docs" / "technical_debt.md").is_file()


class LedgerRows:
    """What waits on the person on each row's ledger (TD-393), read once per report through ledger_needs.py, the
    reading's one home. ``board_of(i)`` gives the board the report shows for row ``i``, or None: an entry whose
    question an open item of one of those boards asks is printed there and not again."""

    def __init__(self, rows: list[tuple[str, Path | None, Path | None, str | None]],
                 board_of: Callable[[int], Board | None]) -> None:
        self.rows, self.board_of, self.got = rows, board_of, {}
        self.boards: list | None = None
        self.left: float | None = None   # at session start: the time the ledgers but this repo's own still have
        self.count = False               # the rows read from here on are only counted
        self.error = ""
        try:
            import ledger_needs as K  # sibling SYNC script, loaded here alone: it reads boards through this one
            self.K, self.roster, self.today = K, K.L.Roster(), K.utc_today()
        except Exception as e:  # noqa: BLE001 — a detector never fails the report (cadence §7)
            self.K, self.error = None, f"{type(e).__name__}: {e}"

    @property
    def reader(self) -> "ModuleType":
        """ledger_needs.py, for what is done with a ``Needs``: a row has one only where the module loaded."""
        if self.K is None:
            raise RuntimeError(f"ledger_needs.py did not load: {self.error}")
        return self.K

    def _boards(self) -> list:
        if self.boards is None:
            self.boards, seen = [], set()
            for i, (_label, _board, root, _note) in enumerate(self.rows):
                board = self.board_of(i) if root is not None else None
                if root is None or board is None:
                    continue
                url = self.reader.G.origin_url(root)
                key = LB.origin_key(url) or str(root)
                if key not in seen:
                    seen.add(key)
                    self.boards.append(self.reader.asking(url, root.name, board))
        return self.boards

    def row(self, i: int) -> "Needs | None":
        """Row ``i``'s ``Needs``, or None: no ledger there, or this install cannot read one (``unread()`` says so)."""
        if self.K is None or self.rows[i][2] is None:
            return None
        if i not in self.got:
            label, _board, root, _note = self.rows[i]
            if self.left is not None and self.left <= 0:
                self.got[i] = self.K.Needs(label, problem="no time left at session start")
                return self.got[i]
            t0 = time.monotonic()
            self.got[i] = self.K.read(label, root, self._boards(), self.roster, self.today,
                                      count=self.count)
            if self.left is not None:
                self.left -= time.monotonic() - t0
        return self.got[i]

    def moved(self, i: int) -> bool:
        got = self.row(i)
        return got is not None and got.moved

    def unread(self, i: int) -> str | None:
        """Why row ``i``'s ledger was not read, or not whole."""
        if self.K is None:
            root = self.rows[i][2]
            return self.error if root is not None and has_ledger(root) else None
        got = self.row(i)
        return got.problem if got is not None else None


def ledger_unread_line(unread: list[tuple[str, str]]) -> str | None:
    """The one line for ledgers that were not read, or not whole: never silence, which reads as nothing waiting."""
    if not unread:
        return None
    return ("⚠ ledger not read, or not all of it, so what waits on the person there may be missing here: "
            + "; ".join(f"{label} ({_clip(why)})" for label, why in unread))


def _capped(lines: list[str]) -> list[str]:
    """The session-start cap (TD-039): the first DUE_ONLY_LIST_CAP lines, then how many more."""
    extra = len(lines) - DUE_ONLY_LIST_CAP
    return lines[:DUE_ONLY_LIST_CAP] + ([f"  … and {extra} more — run /attention"] if extra > 0 else [])


def start_needs(led: LedgerRows, mine: list[int], where: str) -> list[str]:
    """The session-start lines for what needs the person on the ledgers of the rows ``mine``, twelve at most, and
    the count of what they put off with *Not yet*."""
    got = [n for i in mine if (n := led.row(i)) is not None]
    asked = sorted(((n.label, r) for n in got for r in n.asked()), key=lambda p: led.reader.order(p[1]))
    out = []
    if asked:
        out.append(f"⚠ {len(asked)} on the ledger {where} need the person ({led.reader.kinds(r for _, r in asked)}) — "
                   "run /attention for the full report (cadence.md §3.9.1):")
        out += _capped([led.reader.need_line(label, r, led.today, _clip) for label, r in asked])
    put_off = led.reader.waiting_line([r for n in got for r in n.waiting()], f"on the ledger {where}") if got else None
    return out + ([put_off] if put_off else [])


def start_answers(led: LedgerRows, mine: list[int], where: str, unattended: bool) -> list[str]:
    """The session-start lines a session can act on: the person's answers, and the files waiting for a number."""
    got = [n for i in mine if (n := led.row(i)) is not None]
    answers = [led.reader.answer_line(n.label, r, _clip) for n in got for r in n.answers(returned=unattended)]
    files = [led.reader.file_line(n.label, f, title=not unattended) for n in got for f in n.unnumbered]
    if not answers and not files:
        return []
    said = [f"{len(answers)} answer(s) of the person's waiting for a session"] if answers else []
    said += [f"{len(files)} ledger file(s) waiting for a number"] if files else []
    return [f"⚠ {' and '.join(said)} {where} (cadence.md §3.9.1):", *_capped(answers + files)]


def ledger_section(led: LedgerRows, i: int) -> list[str]:
    """Row ``i``'s ledger in the full report: every need with what it is decided from, the count of what was put
    off, every answer waiting for a session and every file waiting for a number."""
    n = led.row(i)
    return needs_section(led.reader, n, led.today) if n is not None else []


def needs_section(K: "ModuleType", n: "Needs", today: date) -> list[str]:  # noqa: N803 — the module's name everywhere here
    """What ``ledger_section()`` prints of one reading; ``K`` is ledger_needs.py."""
    out, asked, answers = [], n.asked(), n.answers()
    if asked:
        out.append(f"  On the ledger, {len(asked)} need the person ({K.kinds(asked)}):")
        for r in asked:
            out.append(K.need_line("", r, today, _clip))
            more = K.detail_lines(r)
            out += [f"      {_clip(ln)}" for ln in more[:MAX_DETAIL_LINES]]
            if len(more) > MAX_DETAIL_LINES:
                out.append(f"      … {len(more) - MAX_DETAIL_LINES} more line(s) — --json has them all")
    put_off = K.waiting_line(n.waiting(), "on the ledger")
    if put_off:
        out.append(f"  {put_off}")
    if answers:
        out.append(f"  {len(answers)} answer(s) of the person's waiting for a session:")
        out += [K.answer_line("", r, _clip) for r in answers]
    if n.unnumbered:
        out.append(f"  {len(n.unnumbered)} ledger file(s) waiting for a number:")
        out += [K.file_line("", f, title=True) for f in n.unnumbered]
    return out


NO_BOARD = "no board (docs/user_attention.md not found)"


# One row a repo: its label; its board's path, None where there is none to read; its root, None where the
# roster's path is no git repo; and a note about the row, or None.
Row = tuple[str, Path | None, Path | None, str | None]


@dataclass
class ReportRows:
    """The rows of a report."""
    rows: list[Row] = field(default_factory=list)
    # Board paths that are absent on disk, by row index — still fetchable
    # (TD-030): a clone that predates the board's first commit, or a locally
    # deleted board, has origin's copy as the only readable one.
    missing: dict[int, Path] = field(default_factory=dict)

    def add(self, board: Path, root: Path, absent: str | None) -> None:
        """A row for the repo at ``root``; ``absent``: its note where ``board`` is not on disk."""
        there = board_exists(board)
        if not there:
            self.missing[len(self.rows)] = board
        self.rows.append((root.name, board if there else None, root, None if there else absent))

    def add_roster(self, entries: list[Path]) -> None:
        for root in entries:
            if not root.is_dir():
                self.rows.append((root.name, None, None, f"roster path missing ({root})"))
            elif not (root / ".git").exists():
                self.rows.append((root.name, None, None, f"roster path is not a git repo ({root})"))
            else:
                self.add(root / "docs" / "user_attention.md", root, NO_BOARD)   # a v2 board, or a v3 board's stub (load_local)

    def add_checkout(self, due_only: bool) -> int | None:
        """The one row of a machine with no roster, this checkout's; the exit code where there is nothing to show."""
        here_root = _default_boards()[-1].parent.parent
        no_board = not any(board_exists(p) for p in _default_boards())
        if no_board and has_ledger(here_root):   # TD-393: a repo may keep no board, and its ledger still asks
            self.missing[0] = _default_boards()[-1]
            self.rows.append((here_root.name, None, here_root, NO_BOARD))
            return None
        if due_only and no_board:
            # SessionStart hook path (TD-7): a repo with no board yet has
            # nothing due — exit 0 with NO output and no ERROR log, per the
            # hooks-never-break-a-session rule (cadence.md §1).
            return 0
        board = resolve_board(None)
        if board is None:
            return 1
        root = board.resolve().parent.parent
        self.rows.append((root.name, board, root, "no machine roster — showing this checkout's board only"))
        return None

    def named(self, name: str) -> int | str:
        """The row of a name as the headings print it, or of a roster path where two repos share a name; else why not."""
        want = Path(name).expanduser().resolve() if os.sep in name else None
        hits = [i for i, r in enumerate(self.rows) if (r[2] is not None and r[2].resolve() == want) if want] \
            or [i for i, r in enumerate(self.rows) if r[0] == name]
        if len(hits) == 1:
            return hits[0]
        if hits:
            return (f"{len(hits)} roster repos are named {name!r}: give its path — "
                    + ", ".join(str(self.rows[i][2]) for i in hits))
        return (f"no repo named {name!r} on this machine's roster "
                f"(known: {', '.join(r[0] for r in self.rows) or 'none'})")

    def of_board(self, own_board: str, due_only: bool) -> int | None:
        """The row of the repo whose board is ``own_board``, added where the roster has none; None where there is
        nothing of it to show in full."""
        ob = Path(own_board).resolve()
        own_main = current_repo(ob.parent if ob.parent.is_dir() else None)
        for i, (_l, _b, root, _n) in enumerate(self.rows):
            if root is not None and own_main is not None and root.resolve() == own_main:
                return i
        ob_root = root_of(ob)
        if not board_exists(ob) and not due_only and not has_ledger(ob_root):
            return None   # a repo off the roster with no board and no ledger: every board is shown in full (more, never less)
        self.add(ob, ob_root, None)   # not on the roster (or no roster): the board named is the row
        return len(self.rows) - 1


class Report:
    """One run of the report over its rows: what was fetched, and the boards and ledgers read so far."""

    def __init__(self, found: ReportRows, today: date, own_idx: int | None, *, fetch: bool, due_only: bool, unattended: bool) -> None:
        self.rows, self.missing, self.today, self.own_idx = found.rows, found.missing, today, own_idx
        self.fetch, self.due_only, self.unattended = fetch, due_only, unattended
        self.here = current_repo() if fetch else None  # resolved before the budget's clock starts
        # TD-030: with --fetch, each row's board may be read from origin/<default>
        # when the local clone is merely behind. Full report: no aggregate budget
        # (serial, FETCH_TIMEOUT per repo, as before). --due-only: hard aggregate
        # budget so the SessionStart hook never waits on the network for long.
        self.deadline = time.monotonic() + DUE_FETCH_BUDGET if (fetch and due_only) else None
        self.fetched: dict[int, FetchResult] = {}
        if fetch:
            self.fetch_boards()
        self.on_disk: dict[int, Board] = {}
        self.ref_cache: dict = {}   # TD-152: one roster read, one PR lookup per (repo, PR) per report
        self.led = LedgerRows(self.rows, self.shown_board)

    def fetch_boards(self) -> None:
        # TD-044: the repo this session runs in is fetched FIRST — the changes hook that
        # runs next reads its origin/<default>, and a slow remote earlier on the roster
        # must not starve it. The rest follow in roster order; rows print in roster order.
        order = sorted(range(len(self.rows)),
                       key=lambda i: 0 if (top := self.rows[i][2]) is not None and self.here is not None
                       and top.resolve() == self.here else 1)
        starved: list[str] = []
        for i in order:
            label, board, root, _note = self.rows[i]
            bpath = board if board is not None else self.missing.get(i)
            if bpath is None or root is None or (self.due_only and self.folded(i)):
                continue   # TD-146: at session start another repo's row is counted from disk, never fetched
            fr = _fetch_board(root, bpath, self.deadline)
            self.fetched[i] = fr
            if fr.case == "skipped" and fr.why == "budget exhausted":
                starved.append(label)
            if board is None and fr.content is not None:
                # Missing locally, present on origin: origin's copy IS the row.
                self.rows[i] = (label, bpath, root, None)
        if starved and self.due_only:
            # --due-only is silent about rows by design; a budget that ran out is the one
            # thing it must not hide, or "nothing due" reads as "checked everything".
            print(f"attention: fetch budget ({DUE_FETCH_BUDGET:g}s) ran out — {len(starved)} repo(s) "
                  f"read from their last fetch: {', '.join(starved)}", file=sys.stderr)

    def folded(self, i: int) -> bool:
        """Whether row ``i`` is another repo's beside the one shown in full (TD-146)."""
        return self.own_idx is not None and i != self.own_idx

    def source(self, i: int) -> str | None:
        """Where row ``i``'s board was read, when it was not the disk."""
        fr = self.fetched.get(i)
        return fr.source if fr is not None and fr.source else None

    def read_board(self, i: int, board: Path) -> Board:
        """The row's board (v3.0): origin's, where --fetch found the clone merely behind, else the disk's."""
        fr = self.fetched.get(i)
        if fr is not None and fr.content is not None:
            return checked(fr.content, f"{board} ({fr.source})")
        if i not in self.on_disk:   # read once: the ledger's reading asks for it too
            self.on_disk[i] = load_local(board)
        return checked(self.on_disk[i], board)

    def shown_board(self, i: int) -> Board | None:
        """The row's board as this report shows it, None where there is none or it cannot be read (its row says so)."""
        board = self.rows[i][1]
        try:
            return self.read_board(i, board) if board is not None else None
        except (OSError, FormatTooNew):
            return None

    def board_or_why(self, i: int) -> tuple[Board | None, str | None]:
        """(row ``i``'s board or None, why it cannot be read)."""
        board = self.rows[i][1]
        try:
            return (self.read_board(i, board) if board is not None else None), None
        except OSError as e:
            return None, f"unreadable board: {e}"
        except FormatTooNew as e:
            return None, f"not read: {e}"

    def stale(self, i: int) -> str | None:
        """Row ``i``'s staleness_line(). Its pin is beside its board, or where a moved repo's would be."""
        _label, board, root, _note = self.rows[i]
        return staleness_line(root / "docs" / "user_attention.md" if board is None and root is not None and self.led.moved(i) else board)


def _json_board(run: Report, i: int, row: dict) -> None:
    """Put what the --json report says of row ``i``'s board into ``row``."""
    content, why = run.board_or_why(i)
    if why:
        row["note"] = why
    if content is None:
        return
    root, today = run.rows[i][2], run.today
    if not run.led.moved(i):   # a moved repo's stamps are on its ledger
        row["sweep"] = sweep_note_for(content.preamble, today, root)
    row["archive"] = board_problems_note(content)   # v3.0: no archive prompt; the read's problems
    row["size"] = size_note(content.items)  # TD-039
    with LB.prefixed(_names_for(root, content.items, run.ref_cache)):
        row["items"] = [_item_json(it, today) for it in content.items if not run.due_only or surfaces_at_start(it, today)]
    for rec in row["items"]:   # TD-152: each ref's state, stated not judged
        # no PR lookups for --due-only: a session start pays no forge call (TD-152)
        rec["ref_states"] = ref_states(rec.get("refs") or [], root, run.fetch and not run.due_only, run.ref_cache)


def _json_row(run: Report, i: int, spent: dict) -> dict:
    """Row ``i`` of the --json report. Items come back in board order with their ids (v3.0, TD-263) so a
    consumer can edit the board (snooze, due, done, decide, reply) by `--id`."""
    label, board, root, note = run.rows[i]
    limits_problems = use_limits(root)   # TD-134: this board's repo's thresholds
    fr = run.fetched.get(i)
    row: dict = {"label": label, "board": str(board) if board else None,
                 "root": str(root) if root else None,
                 "source": run.source(i),
                 "note": note, "fetch_note": fr.note if fr is not None else None,
                 # TD-075: the same outcome as a word (FETCH_CASES); null when no fetch was asked
                 "fetch_case": fr.case if fr is not None else None,
                 "fetch_why": fr.why if fr is not None else None,
                 # stale: same gate as the text report — only a fetched row
                 # pays for the best-effort ls-remote (None = current/unknown)
                 "stale": run.stale(i) if fr is not None else None,
                 # TD-034: the merge-settings drift line — fetched rows of the full
                 # report only, never --due-only (a session start pays no gh call)
                 "settings": (settings_line(root, spent)
                              if fr is not None and root is not None and not run.due_only else None),
                 "sweep": None, "archive": None, "size": None, "items": [],
                 "limits": dict(LIMITS), "limits_note": "; ".join(limits_problems) or None,
                 # TD-393: what waits on the person on the repo's ledger; null when it has none
                 "ledger": None}
    needs = run.led.row(i)
    if needs is not None:
        row["ledger"] = needs.as_json(run.due_only)
        if needs.moved:
            row["sweep"] = sweep_note_for(needs.readme, run.today, root)
            if board is None:
                row["note"] = None   # a moved repo may keep no board
    elif run.led.unread(i):
        row["ledger"] = {"source": None, "moved": None, "problem": run.led.unread(i), "unnumbered": [], "needs": []}
    _json_board(run, i, row)
    return row


def _report_json(run: Report) -> None:
    """One object, every row, no delivery — the tool-facing twin of the text report."""
    spent = {"t": 0.0, "hit": False}
    doc = {"today": run.today.isoformat(), "due_only": run.due_only, "boards": [_json_row(run, i, spent) for i in range(len(run.rows))]}
    if not run.due_only:
        layer_lines = own_layer_lines(run.fetch)
        if layer_lines:
            doc["layers"] = layer_lines
        scan_line = secret_scan_line(ask=False)
        if scan_line:
            doc["secret_scan"] = scan_line
    print(json.dumps(doc, indent=2))


@dataclass
class StartLines:
    """What the session-start line has to say of the boards it lists."""
    newer: list[str] = field(default_factory=list)   # boards in a newer format, not read (TD-133)
    decided: list[str] = field(default_factory=list)
    due: list[str] = field(default_factory=list)
    due_items: list[BoardItem] = field(default_factory=list)
    bad: list[str] = field(default_factory=list)
    watch: list[str] = field(default_factory=list)
    oversized: list[str] = field(default_factory=list)
    escalate: int = 0
    persons: list[BoardItem] = field(default_factory=list)   # TD-351: the due items an unattended session gets as counts
    persons_late: int = 0

    def add(self, item: BoardItem, line: str) -> None:
        if item.decided is not None:
            self.decided.append(line)
        elif item.bad_due is not None:
            self.bad.append(line)
        elif item.kind == "watch":
            self.watch.append(line)
        else:
            self.due.append(line)
            self.due_items.append(item)

    def counts(self, unattended: bool) -> list[str]:
        """How many of each there are, for the line's head; none when there is nothing to list."""
        kinds = f" ({kind_counts(self.due_items)})" if any(it.kind for it in self.due_items) else ""
        return [f"{len(lines)} {what}" for lines, what in (
            (self.due, "attention item(s) due" + (" with a reply" if unattended else "") + kinds),
            (self.decided, "decided item(s) waiting on a session"),
            (self.bad, "with a due date that cannot be read"),
            (self.watch, "watch item(s) to check"),
            (self.newer, "board(s) in a newer format, not read")) if lines]


@dataclass
class Elsewhere:
    """TD-146: what the other repos' boards and ledgers hold for the person, by repo, and the most overdue of it."""
    boards: dict[str, int] = field(default_factory=dict)
    ledgers: dict[str, int] = field(default_factory=dict)
    worst: tuple[int, str] | None = None

    def add(self, counts: dict[str, int], label: str, late: int | None) -> None:
        counts[label] = counts.get(label, 0) + 1
        if late is not None and late > 0 and (self.worst is None or late > self.worst[0]):
            self.worst = (late, label)

    def line(self) -> str | None:
        if not self.boards and not self.ledgers:
            return None
        worst = f"most overdue: {self.worst[1]} {self.worst[0]}d" if self.worst else "none overdue"
        counts = [f"{sum(self.boards.values())} due"] if self.boards else []
        counts += [f"{sum(self.ledgers.values())} on the ledger waiting on the person"] if self.ledgers else []
        return (f"ℹ {' and '.join(counts)} in {len({*self.boards, *self.ledgers})} other repo(s) ({worst})"
                " — /attention all for every repo (cadence.md §3.9)")


def _start_row(run: Report, i: int, board: Path, said: StartLines) -> None:
    """Take the surfacing items of row ``i``'s board, one the session-start line lists."""
    label, today = run.rows[i][0], run.today
    use_limits(run.rows[i][2])   # TD-134: an unreadable setting is said by the full report, never here
    try:
        content = run.read_board(i, board)
    except OSError:
        return
    except FormatTooNew as e:
        said.newer.append(f"  ⚠ {label}: not read — {e}")
        return
    tag = f" [{run.source(i)} — local clone behind, pull]" if run.source(i) else ""
    if len(content.items) > LIMITS["board-size-warn"]:
        said.oversized.append(f"{label} {len(content.items)}")
    for item in sorted(content.items, key=lambda it: _report_sort_key(it, today)):
        if not surfaces_at_start(item, today):
            continue
        late = escalation(item, today) is not None
        if run.unattended and not for_a_session(item, today):
            said.persons.append(item)
            said.persons_late += late
            continue
        said.escalate += late
        said.add(item, f"  • {label}{tag}: ({item_tag(item, today, escalate=not run.unattended)}) {_clip_keep_replies(item)}")


def _start_boards(run: Report) -> tuple[StartLines, Elsewhere]:
    """Read every board for the session-start line: the rows it lists, and the counts of the others."""
    said, other = StartLines(), Elsewhere()
    for i, (label, board, _root, _note) in enumerate(run.rows):
        if board is None:
            continue
        if not run.folded(i):
            _start_row(run, i, board, said)
            continue
        content = run.shown_board(i)   # the full report names an unreadable board; the count is a pointer
        for item in content.items if content is not None else []:
            if surfaces_at_start(item, run.today):
                other.add(other.boards, label, item.overdue_days(run.today))
    return said, other


def _start_items(said: StartLines, where: str, unattended: bool) -> Iterator[str]:
    """The session-start lines of the boards' items, none when nothing surfaces."""
    parts = said.counts(unattended)
    if not parts:
        return
    yield (f"⚠ {' and '.join(parts)} {where} — "
           "run /attention for the full report (cadence.md §3):")
    yield from _capped(said.newer + said.decided + said.due + said.bad + said.watch)
    if said.escalate and not unattended:
        # Counts every surfacing item, listed or past the cap — so never "of them".
        yield (f"⚠ {said.escalate} item(s) overdue past their repo's escalate-overdue-days across these boards — "
               "`ledger.py new` each as a TD, then `board_edit.py done` it on the board (cadence.md §3.3.4)")


def _persons_line(led: LedgerRows, mine: list[int], said: StartLines, where: str) -> str | None:
    """TD-351: the one line that counts for an unattended session what waits on the person and not on it."""
    asked = [r for i in mine if (n := led.row(i)) is not None for r in n.asked()]
    if not said.persons and not asked:
        return None
    late_note = f"; {said.persons_late} past escalate-overdue-days" if said.persons_late else ""
    what = [f"{len(said.persons)} due item(s)"] if said.persons else []
    counts = [f"{kind_counts(said.persons)}{late_note}"] if said.persons else []
    if asked:
        what.append(f"{len(asked)} on the ledger")
        counts.append(led.reader.kinds(asked))
    return (f"ℹ {' and '.join(what)} {where} wait on the person, not on this session "
            f"({'; '.join(counts)}) — cadence.md §3.9.3")


def _count_ledgers(run: Report, mine: list[int], other: Elsewhere) -> list[tuple[str, str]]:
    """Count what the ledgers of the rows not in ``mine`` ask the person; (repo, why) of each not read."""
    led, unread = run.led, []
    led.left, led.count = DUE_LEDGER_BUDGET, True
    for i in range(len(run.rows)):
        if i in mine:
            continue
        label, why = run.rows[i][0], led.unread(i)
        if why:
            unread.append((label, why))
        n = led.row(i)
        for r in n.asked() if n is not None else []:
            other.add(other.ledgers, label, (led.today - date.fromisoformat(r["due"])).days if r["due"] else None)
    return unread


def _start_lines(run: Report) -> Iterator[str | None]:
    """The session-start wake-up (--due-only), line by line, None where one has nothing to say: see report()."""
    said, other = _start_boards(run)
    led, own = run.led, run.own_idx
    # `mine` is what the first lines are about: this repo's, or in the machine-wide line all.
    mine = [own] if own is not None else list(range(len(run.rows)))
    where = f"in {run.rows[own][0]}" if own is not None else "across this machine's repos"
    yield from _start_items(said, where, run.unattended)
    # TD-393: the ledgers
    if own is None:   # the machine-wide line lists every repo's: the budget holds there too
        led.left = DUE_LEDGER_BUDGET
    unread = [(run.rows[i][0], why) for i in mine if (why := led.unread(i))]
    if run.unattended:
        yield from start_answers(led, mine, where, unattended=True)
        yield _persons_line(led, mine, said, where)
    else:
        yield from start_needs(led, mine, where)
        if said.oversized:
            yield (f"⚠ board(s) over their repo's board-size-warn — triage them (`board_edit.py done`; durable debt "
                   f"`ledger.py new` first): {', '.join(said.oversized)}")
    unread += _count_ledgers(run, mine, other)
    yield other.line()
    if not run.unattended:
        yield from start_answers(led, mine, where, unattended=False)
    yield ledger_unread_line(unread)
    if run.fetch and run.here is not None:
        use_limits(run.here)
        yield from open_pr_lines(run.here, run.deadline)
    yield secret_scan_line(ask=True)


@dataclass
class Totals:
    """What the full report's first line counts."""
    boards: int = 0
    items: list[BoardItem] = field(default_factory=list)
    due: int = 0
    decided: int = 0
    watch: int = 0
    ledger: int = 0

    def add(self, items: list[BoardItem], today: date) -> None:
        """Count a board and the items on it that need the person."""
        self.boards += 1
        self.items += items
        self.due += sum(1 for i in items if i.decided is None and i.todo and i.overdue_days(today) is not None)
        self.watch += sum(1 for i in items if i.decided is None and i.kind == "watch" and i.overdue_days(today) is not None)
        self.decided += sum(1 for i in items if i.decided is not None)

    def line(self) -> str:
        decided_note = f", {self.decided} decided (waiting on a session)" if self.decided else ""
        decided_note += f", {self.watch} watch item(s) to check" if self.watch else ""
        decided_note += f", {self.ledger} on the ledger waiting on the person" if self.ledger else ""
        kinds_note = f" ({kind_counts(self.items)})" if any(i.kind for i in self.items) else ""
        return (f"Attention report — {self.boards} board(s), {len(self.items)} open item(s){kinds_note}, "
                f"{self.due} due/overdue{decided_note}")


@dataclass
class Section:
    """A row's section of the full report."""
    body: list[str] = field(default_factory=list)
    routine: set[str] = field(default_factory=set)   # the board's own upkeep lines, which a folded row leaves out (TD-146)
    items: list[BoardItem] | None = None   # the board's that need the person; None where no board was read
    asked: int = 0                         # the needs on the ledger

    def upkeep(self, line: str | None) -> None:
        if line:
            self.body.append(f"  {line}")
            self.routine.add(self.body[-1])


def _item_lines(run: Report, i: int, items: list[BoardItem]) -> list[str]:
    """The items of row ``i``'s board, the first due first, each with what it says and the state of what it names."""
    root, today = run.rows[i][2], run.today
    names = _names_for(root, items, run.ref_cache)
    out = []
    for item in sorted(items, key=lambda i: _report_sort_key(i, today)):
        out.append(f"  • ({item_tag(item, today)}) {_clip(item_words(item))}")
        out.extend(_detail_lines(item))  # TD-084
        with LB.prefixed(names):
            refs = item_context_refs(item)
        refs_ln = ref_states_line(ref_states(refs, root, run.fetch, run.ref_cache))
        if refs_ln:   # TD-152
            out.append(refs_ln)
    return out


def _add_board(run: Report, i: int, sec: Section, totals: Totals) -> None:
    """Row ``i``'s board in the full report, counted in ``totals``."""
    # errors="replace" where it is read: one mis-encoded board must degrade to mojibake in
    # its own row, never crash the whole multi-repo report (review finding)
    content, why = run.board_or_why(i)
    if why:
        sec.body.append(f"  ⚠ {why}")
    if content is None:
        return
    sec.items = needing(content, run.today)   # TD-213: an item hidden until a later date is left out
    totals.add(sec.items, run.today)
    sec.body += _item_lines(run, i, sec.items) if sec.items else ["  (no open items)"]
    hidden = len(content.items) - len(sec.items)
    if hidden > 0:
        sec.upkeep(f"({hidden} hidden (Hide until:) — on the board, out of this report until their date)")
    # Deliberately OUTSIDE the open-items gate (TD-14, decided
    # 2026-08-12): the sweep covers PRs, worktrees, unpushed
    # commits, and memories — an empty board proves nothing about
    # those, so staleness warns unconditionally.
    if not run.led.moved(i):
        sec.upkeep(sweep_note_for(content.preamble, run.today, run.rows[i][2]))
    sec.upkeep(size_note(content.items))
    sec.upkeep(board_problems_note(content))


def _add_ledger(run: Report, i: int, sec: Section) -> bool:
    """Row ``i``'s ledger in the full report; whether the repo has moved to it, and may keep no board."""
    needs = run.led.row(i)
    sec.asked = len(needs.asked()) if needs is not None else 0
    lines = ledger_section(run.led, i)
    sec.routine.update(lines)   # a folded row has the count
    sec.body += lines
    if needs is None or not needs.moved:
        return False
    sec.upkeep(sweep_note_for(needs.readme, run.today, run.rows[i][2]))   # its stamps are on the ledger
    return True


def _fetch_lines(run: Report, i: int, fr: "FetchResult", spent: dict) -> list[str]:
    """What the fetch of row ``i`` came to, and what only a fetched row is asked for."""
    _label, board, root, _note = run.rows[i]
    said = ["fetched" if board is None and fr.case == "none" and run.led.moved(i) else fr.note, run.stale(i),
            settings_line(root, spent) if root is not None else None]
    return [f"  {said[0]}", *(f"  {ln}" for ln in said[1:] if ln)]


def _folded_body(run: Report, i: int, sec: Section) -> list[str]:
    """TD-146: a folded row — its counts in one line, and every line saying the row could not be read
    or judged (its note, an unreadable board or setting, a fetch or sync problem) kept; its
    sweep, size and archive warnings wait for /attention <repo>."""
    label, _board, root, _note = run.rows[i]
    body = [ln for ln in sec.body if ln.startswith(("  ⚠", "  note:")) and ln not in sec.routine]
    if sec.items is None and not sec.asked:
        return body
    counts = []
    if sec.items is not None:
        n_due = sum(1 for it in sec.items if surfaces_at_start(it, run.today))
        worst = max((d for it in sec.items if (d := it.overdue_days(run.today))), default=0)
        counts.append(f"{len(sec.items)} open, {n_due} due" + (f" (most overdue {worst}d)" if worst else ""))
    if sec.asked:
        counts.append(f"{sec.asked} on the ledger waiting on the person")
    name = label if sum(1 for r in run.rows if r[0] == label) == 1 else str(root)
    return [f"  {', '.join(counts)} — /attention {name} for its items", *body]


def _section(run: Report, i: int, totals: Totals, spent: dict) -> str:
    """Row ``i`` of the full report."""
    label, board, root, note = run.rows[i]
    limits_problems = use_limits(root)   # TD-134: this board's repo's thresholds
    sec = Section()
    _add_board(run, i, sec, totals)
    moved = _add_ledger(run, i, sec)
    totals.ledger += sec.asked
    why = ledger_unread_line([(label, lacks)] if (lacks := run.led.unread(i)) else [])
    if why:
        sec.body.append(f"  {why}")
    sec.body += [f"  ⚠ a threshold setting cannot be read: {why} (cadence.md §9.18.3)" for why in limits_problems]
    if note and not (moved and board is None):
        sec.body.append(f"  note: {note}")
    fr = run.fetched.get(i)
    if fr is not None:
        sec.body += _fetch_lines(run, i, fr, spent)
    folded = run.folded(i)
    head = f"== {label}" + (f" ({board})" if board and not folded else "") + (f" — showing {run.source(i)}" if run.source(i) else "")
    return "\n".join([head, *(_folded_body(run, i, sec) if folded else sec.body)])


def _report_full(run: Report, remote: bool) -> None:
    """The full report: every row's section, and what is the machine's."""
    spent = {"t": 0.0, "hit": False}  # one gh budget for the settings lines and the remote tier
    totals = Totals()
    sections = [_section(run, i, totals, spent) for i in range(len(run.rows))]
    print(totals.line())
    if run.own_idx is not None:   # TD-146: the repo shown in full leads, the folded ones follow in roster order
        sections.insert(0, sections.pop(run.own_idx))
    for s in sections:
        print()
        print(s)
    layer_lines = own_layer_lines(run.fetch)
    if layer_lines:
        print()
        print("== your cadence layers (the machine's cadence.toml, cadence.md §9.18 — not on the roster)")
        for ln in layer_lines:
            print(f"  {ln}")
    scan_line = secret_scan_line(ask=False)
    if scan_line:
        print()
        print(scan_line)
    if remote:
        # Dedup compares against the rows actually rendered above, however
        # they were sourced (registry or explicit --board) — plan D-amendment.
        print()
        for ln in remote_tier([r for _, _, r, _ in run.rows if r is not None], run.today, spent):
            print(ln)


def _report_rows(boards_cli: list[str], own_board: str | None, due_only: bool) -> ReportRows | int:
    """The rows of a report: the boards named, else the roster's repos; the exit code where there is nothing to show."""
    found = ReportRows()
    if boards_cli:
        for b in boards_cli:
            board = Path(b).resolve()
            found.add(board, root_of(board), f"missing board file ({board})")
        return found
    entries = read_registry()
    if entries is not None:
        found.add_roster(entries)
    elif own_board is None:   # TD-146: else no roster, nothing to count — the board named is the one row (of_board())
        code = found.add_checkout(due_only)
        if code is not None:
            return code
    return found


def report(boards_cli: list[str], fetch: bool, due_only: bool = False, remote: bool = False,
           as_json: bool = False, own_board: str | None = None, own_repo: str | None = None,
           unattended: bool = False) -> int:
    """Machine-wide attention report to stdout. Report mode never delivers:
    deliver()/send_*() are unreachable from here regardless of environment.

    due_only (TD-7): the SessionStart wake-up line — only due/overdue items,
    plus every decided item (a session's work order, TD-036, listed first),
    one compact line each, and NOTHING when nothing is due, so a clean roster
    adds zero context noise. Row-level problems (missing boards, bad roster
    paths) are deliberately silent here; the full report is where they show.

    own_board (TD-146, with due_only): the session's repo is the one whose board this is. Its
    items are listed as above — fetched under ``fetch``, its open-PR line too — and every other
    roster repo's surfacing items fold into one count line read from disk, never fetched; the
    escalation and size warnings are the own repo's alone. Without due_only (``/attention``'s
    default, TD-146 slice 2) the own repo's section is in full and each other repo's folds to one
    line — its open and due counts and its most overdue item — every board fetched as before.
    own_repo names the roster repo (by its row's name) to show in full in place of a board path.

    unattended (TD-351, with due_only and own_board): only the own repo's items a session can act on
    are listed (for_a_session()); its other surfacing items are one count line, and the escalation and
    size warnings are left out.

    Beside each board, what waits on the person on the repo's ledger (TD-393, LedgerRows). A moved repo's
    board holds notes, so there the ledger is the whole of it and a missing board is not said."""
    today = date.today()  # noqa: DTZ011  # local civil dates by design (TD-15: one-day skew tolerated at the sweep comparisons)
    found = _report_rows(boards_cli, own_board, due_only)
    if isinstance(found, int):
        if found == 0 and as_json:   # the JSON twin still owes its consumer a parseable object (review finding on #82)
            print(json.dumps({"today": today.isoformat(), "due_only": True, "boards": []}))
        return found
    own_idx: int | None = None
    if own_repo is not None:
        named = found.named(own_repo)
        if isinstance(named, str):
            print(f"attention: {named}", file=sys.stderr)
            return 2
        own_idx = named
    elif own_board is not None:
        own_idx = found.of_board(own_board, due_only)
    run = Report(found, today, own_idx, fetch=fetch, due_only=due_only, unattended=unattended)
    if as_json:
        _report_json(run)
    elif due_only:
        for ln in _start_lines(run):   # each as it is known: what comes after may fail
            if ln:
                print(ln)
    else:
        _report_full(run, remote)
    return 0


def _parse_args() -> argparse.Namespace:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--board", action="append",
                    help="Path to user_attention.md (default: $USER_ATTENTION_BOARD, then this checkout). "
                         "Repeatable in --report mode; nudge mode takes at most one.")
    ap.add_argument("--dry-run", action="store_true", help="Print the message instead of sending")
    ap.add_argument("--force-weekly", action="store_true", help="Include the weekly summary regardless of weekday")
    ap.add_argument("--report", action="store_true",
                    help="Print a machine-wide attention report to stdout (no delivery) and exit. "
                         "--dry-run/--force-weekly are nudge-mode flags and are ignored here (a report "
                         "is already a dry run and always shows the full board).")
    ap.add_argument("--fetch", action="store_true",
                    help="With --report: also fetch each repo's origin (serial, hang-proofed) and compare boards; "
                         "a clone that is merely behind has its board read from origin/<default> (TD-030). "
                         "With --due-only: bounded by ATTENTION_DUE_FETCH_BUDGET (default 8 s) in aggregate.")
    ap.add_argument("--remote", action="store_true",
                    help="With --report: additionally discover boards on GitHub (gh CLI) that no "
                         "local row covers — the cross-machine tier (TD-6). Implies --fetch so the "
                         "freshness story stays coherent. Pushed state only.")
    ap.add_argument("--due-only", action="store_true",
                    help="With --report: print only due/overdue items, compactly; SILENT when none "
                         "are due (TD-7: the SessionStart wake-up line — offline, no delivery)")
    ap.add_argument("--own-board", metavar="PATH",
                    help="With --report: this board's repo in full, every other roster repo folded — with "
                         "--due-only into one count line read from disk (TD-146, the attention-scope setting's own), "
                         "else into one line each (/attention's default)")
    ap.add_argument("--unattended", action="store_true",
                    help="With --report --due-only --own-board: for a session nobody is driving — list only the items "
                         "a session can act on, and give the rest of this board's due items as counts (cadence.md §3.9.3)")
    ap.add_argument("--repo", metavar="NAME",
                    help="With --report: as --own-board, for the roster repo of this name (/attention <repo>)")
    ap.add_argument("--json", action="store_true",
                    help="With --report: print the rows as one JSON object (boards, items with board "
                         "line numbers and parsed due dates) for other tools; --due-only filters "
                         "items the same way. --remote is text-only and is refused with --json.")
    args = ap.parse_args()
    wrong = _args_problem(args)
    if wrong:
        ap.error(wrong)
    return args


def _args_problem(a: argparse.Namespace) -> str | None:
    """The first thing wrong with the options together, or None."""
    return next((why for bad, why in (
        (a.fetch and not a.report, "--fetch requires --report"),
        (a.remote and not a.report, "--remote requires --report"),
        (a.due_only and not a.report, "--due-only requires --report"),
        (a.json and not a.report, "--json requires --report"),
        ((a.own_board or a.repo) and (not a.report or a.json or a.board), "--own-board and --repo go with --report, without --json or --board"),
        (a.own_board and a.repo, "--own-board and --repo are one choice: give one"),
        (a.unattended and not (a.due_only and a.own_board), "--unattended goes with --report --due-only --own-board"),
        (a.json and a.remote, "--json does not cover --remote (the remote tier is text-only)"),
        (not a.report and a.board and len(a.board) > 1, "nudge mode takes at most one --board (use --report for a multi-board view)"),
    ) if bad), None)


def _ledger_of(path: Path, content: Board | None) -> LedgerRows:
    """The ledger of the repo whose board is at ``path``, as the one row."""
    root = root_of(path)
    return LedgerRows([(root.name, path, root, None)], lambda _i: content)


def _asks_on_ledger(path: Path) -> bool:
    """Its ledger is where what needs the person is: at origin's default branch, or on disk where that is not readable.
    Only of a path a board has: a mistyped one is an error, never a repo with no board."""
    return path.name in ("user_attention.md", "user_attention") and (
        declares_moved(root_of(path) / "docs" / "ledger") or (has_ledger(root_of(path)) and _ledger_of(path, None).moved(0)))


def _nudge(named: str | None, dry_run: bool, force_weekly: bool) -> int:
    """Send the person what needs them on one board and its ledger, where anything does."""
    board = resolve_board(named, _asks_on_ledger)
    if board is None:
        return 1
    today = date.today()  # noqa: DTZ011  # local civil dates by design (TD-15: one-day skew tolerated at the sweep comparisons)
    weekly = force_weekly or today.weekday() == 0  # Monday
    content, board_unread = None, []
    try:
        if board_exists(board):
            content = checked(load_local(board), board)
    except FormatTooNew as e:
        logger.error("not read: %s", e)
        if not _asks_on_ledger(board):
            return 1
        board_unread = [f"⚠ board not read: {e}"]   # it holds notes alone: the questions are still sent
    items = needing(content, today) if content is not None else []
    led = _ledger_of(board, content)
    needs, unread = led.row(0), led.unread(0)
    said = led.reader.message_lines(needs, led.today, weekly, _clip) if needs is not None else []
    asks = bool(said) and led.moved(0)
    said += board_unread
    if unread:   # said on any day: silence would read as nothing waiting
        said += [ledger_unread_line([(led.rows[0][0], unread)]) or ""]
    message = build_message(items, today, weekly, said, asks)

    if message is None:
        logger.info("Nothing due (%d open item(s) on the board, not weekly) — no nudge.", len(items))
        return 0
    stale = staleness_line(board)
    if stale:
        message += "\n\n" + stale
    if dry_run:
        print(message)
        return 0
    sent = deliver(message)
    logger.info("Nudge %s (%d open item(s), board: %s)", "sent" if sent else "NOT sent", len(items), board)
    return 0 if sent else 1


def lossy_stdout() -> None:
    """What cannot be printed, as a byte of a repo's name or a file's that is not UTF-8, is a ? from here on, and stops no
    line (TD-551). For the main() of a script that prints such a name: what ledger.py's git_io() lists is one (TD-555)."""
    if isinstance(sys.stdout, io.TextIOWrapper):  # not None, where the caller closed it, nor a caller's StringIO
        sys.stdout.reconfigure(errors="replace")


def main() -> int:
    args = _parse_args()
    lossy_stdout()
    if args.report:
        return report(args.board or [], args.fetch or args.remote, args.due_only, args.remote, args.json,
                      args.own_board, args.repo, args.unattended)
    return _nudge(args.board[0] if args.board else None, args.dry_run, args.force_weekly)


if __name__ == "__main__":
    sys.exit(main())
