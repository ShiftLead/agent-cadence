#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/ledger_needs.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""What waits on the person, read from a repo's ledger (cadence.md §3.9.1 to §3.9.3, TD-393).

``nudge_user_attention.py`` prints it: the line at session start, ``/attention``, ``--json``, the pushed message, and
``/attention remote``, for which ``read_remote()`` reads a repo that is on no disk here. The reading is ledgerboard's ``person_needs()``, the one every surface shares; this module finds the ledger, asks it, and sorts,
counts and words what comes back. It parses no entry of its own.

The ledger is the repo's ``origin/<default>`` as last fetched, else its working tree, as every other reader of a
ledger takes it: a question in a branch is not asked until it merges.

A **moved** repo's ledger declares ``Ledgerboard: 4``. There the entry is the one place for what needs the person:
its gate carries a due day, a *Not yet* with its day and the person's answer, the sweeps' stamps are in the ledger's
``README.md``, and the board holds notes or is not there. In any other repo a board item may ask an entry's
question, and the item is then the one printed: ``covers()``, ledgerboard's, says which.

Read-only, and offline but for the calls ``read_remote()`` is handed. A ledger that cannot be read is a ``problem``, never an empty list (cadence.md §7.15).
"""

import dataclasses
import re
from collections.abc import Callable, Iterable, Sequence
from dataclasses import dataclass, field
from datetime import date, datetime, timezone
from pathlib import Path

import entry_id as I
import gate_sweep as G  # the reader of a ledger and a board at origin's default branch
import ledger as L
import ledgerboard as LB

N = L.N   # nudge_user_attention as ledger.py loaded it: the FormatTooNew it raises is this one's

MINE = ("now", "early", "returned")   # the states in which the move is the person's (`returned`: a session's still)
STATUS_RE = re.compile(r"^\*\*Status:\*\*[ \t]*(\w+)", re.IGNORECASE | re.MULTILINE)

BoardRead = tuple[str, str, LB.Board]   # (origin URL, the repo's basename, its board), as covers() takes one


@dataclass
class Needs:
    """One repo's reading. ``records`` are ``person_needs()``'s, each with ``priority``, ``title`` and ``covered_by``
    (the open board item that asks it, ``{board, id}``, else None); ``unnumbered`` the files with no number yet."""
    label: str
    source: str = ""
    moved: bool = False
    problem: str | None = None   # why the ledger was not read, or not whole
    readme: str = ""             # a moved ledger's README.md: the sweeps' stamps
    records: list[dict] = field(default_factory=list)
    unnumbered: list[dict] = field(default_factory=list)

    def asked(self) -> list[dict]:
        """What needs the person now, and no open board item asks: by due day, then priority, then as the ledger has it."""
        live = [r for r in self.records if r["state"] in MINE and r["covered_by"] is None]
        return sorted(live, key=order)

    def waiting(self) -> list[dict]:
        """What the person answered *Not yet* to, until its day."""
        return [r for r in self.records if r["state"] == "waiting" and r["covered_by"] is None]

    def answers(self, returned: bool = False) -> list[dict]:
        """The answers a session can take up, oldest first; with ``returned`` those that came back to the person too."""
        states = ("answered", "returned") if returned else ("answered",)
        return sorted((r for r in self.records if r["state"] in states), key=lambda r: str(r["answered"]["date"]))

    def as_json(self, due_only: bool) -> dict:
        """The ``--json`` record: every need, or with ``due_only`` those the text lists or counts."""
        return {"source": self.source, "moved": self.moved, "problem": self.problem, "unnumbered": self.unnumbered,
                "needs": [r for r in self.records if not due_only or r["covered_by"] is None]}


def order(r: dict) -> tuple[bool, str, int]:
    """What has a due day first, the earliest leading; then by priority."""
    word = LB.first_word(r["priority"] or "")
    rank = LB.PRIORITIES.index(word) if word in LB.PRIORITIES else len(LB.PRIORITIES)
    return r["due"] is None, r["due"] or "", rank


def utc_today() -> date:
    return datetime.now(timezone.utc).date()


def asking(url: str, name: str, board: LB.Board) -> BoardRead:
    """A board as ``covers()`` takes it, cut to the open items that can cover a gate."""
    items = [it for it in board.items if it.kind == "decide" and it.context]
    return url, name, dataclasses.replace(board, items=items, closed=[])


def _bears(archived: str) -> bool:
    """Whether an archived entry can bear on what an open one waits for: one superseded, whose successor may be open,
    or one whose Status is no plain archived word, which ledgerboard reads as open. The rest are left out: on a ledger
    with 3,000 archived entries they are nine tenths of the time the reading takes."""
    m = STATUS_RE.search(archived)
    word = LB.first_word(m[1]) if m else ""
    return word == "superseded" or word not in LB.ARCHIVED_WORDS


def _open_alone(io: tuple[LB.Ls, LB.Read]) -> tuple[LB.Ls, LB.Read]:
    """``io`` with a ledger directory's archive left out: its open entries, and nothing else, are read."""
    return (lambda path: None if path == f"{L.LEDGER_DIR_REL}/{LB.LEDGER_ARCHIVE}" else io[0](path)), io[1]


def read(label: str, root: Path, boards: Sequence[BoardRead], roster: L.Roster, today: date,
         count: bool = False) -> Needs | None:
    """The repo's reading, or None where it has no ledger. Never raises: what went wrong is its ``problem``.

    ``count``: only how many need the person is wanted, as of another repo at session start. What an entry waits
    for tells ``early`` from ``now``, which count alike, so neither the archive nor another repo's ledger is read."""
    out = Needs(label)
    try:
        return out if _read(out, root, boards, None if count else roster.resolver, today) else None
    except (G.Unreadable, N.FormatTooNew, LB.Refused) as e:
        out.problem = str(e)
    except Exception as e:  # noqa: BLE001 — a detector never fails the report (cadence §7): the row says why it is unread
        out.problem = f"{type(e).__name__}: {e}"
    return out


Got = tuple[str | None, str]   # what one read through the forge gave: the text or None, and why it is None


def remote_files(names: Iterable[str]) -> list[str]:
    """The entry files among a ledger directory's ``names``: each is one call to read."""
    return [f"{L.LEDGER_DIR_REL}/{n}" for n in names if LB.ENTRY_FILE_RE.match(n)]


def read_remote(label: str, readme: str, names: Sequence[str], ls: Callable[[str], tuple[list[str] | None, str]],
                get: Callable[[str], Got], today: date) -> Needs:
    """A moved repo's reading where no clone of it is here: ``readme`` and ``names`` are its ledger's ``README.md`` and
    listing, ``ls`` and ``get`` list and read one more path through the forge. The archive is left out and no other
    repo's ledger is asked, so an entry that waits on other work may be given as pressing. What was not read is the
    ``problem``, with how much of the ledger that is; the rest is still read."""
    out = Needs(label, source="as pushed")
    files = {f"{L.LEDGER_DIR_REL}/{LB.LEDGER_README}": readme}
    paths, missed = remote_files(names), []
    if f"{LB.UNNUMBERED_DIR}/" in names:
        where = f"{L.LEDGER_DIR_REL}/{LB.UNNUMBERED_DIR}"
        more, why = ls(where)
        if more is None:
            missed.append(f"{where}/ not listed: {why}")
        paths += [f"{where}/{n}" for n in more or [] if n.endswith(".md") and n != LB.LEDGER_README]
    failed = []
    for path in paths:
        text, why = get(path)
        if text is None:
            failed.append(f"{path}: {why}")
        else:
            files[path] = text
    if failed:
        missed.append(f"{len(failed)} of {len(paths)} entries not read (first: {failed[0]})")
    try:
        _judge(out, Path(label), (LB._dict_ls(files), files.get), [], None, today, "")
    except (G.Unreadable, N.FormatTooNew, LB.Refused) as e:
        missed.append(str(e))
    except Exception as e:  # noqa: BLE001 — a detector never fails the report (cadence §7): the row says why it is unread
        missed.append(f"{type(e).__name__}: {e}")
    out.problem = "; ".join([*missed, *([out.problem] if out.problem else [])]) or None
    return out


def _read(out: Needs, root: Path, boards: Sequence[BoardRead], resolve: LB.Resolve | None, today: date) -> bool:
    io, out.source = G.tree_io(root)
    return _judge(out, root, io if resolve is not None else _open_alone(io), boards, resolve, today, G.origin_url(root))


def _judge(out: Needs, root: Path, io: tuple[LB.Ls, LB.Read], boards: Sequence[BoardRead],  # noqa: PLR0913, PLR0917 one reading, and each of these comes from its two callers
           resolve: LB.Resolve | None, today: date, url: str) -> bool:
    """Fill ``out`` from the tree ``io`` reads; False where that holds no ledger."""
    rel, text, archive = G.ledger_texts(root, io)
    if text is None:
        return False
    N.checked(text, f"{rel} ({out.source})")
    out.moved = L.is_moved(text)
    out.problem = L.v2_unread(rel, io) or None   # said beside what could be read
    names = I.names(text)
    if out.moved:
        out.readme = io[1](f"{rel}/{LB.LEDGER_README}") or ""
        out.unnumbered = _unnumbered(f"{rel}/{LB.UNNUMBERED_DIR}", io)
    with LB.prefixed(names), LB.one_run():   # one run: each text is parsed once for all of what follows
        bears = "\n\n".join(part for _, part in LB._sections(archive) if _bears(part))
        found = LB.person_needs([text, bears], today, resolve)
        if not found:
            return True
        held, files = LB._placeheld(text)   # an entry with no number yet has fields too
        heads = {files.get(e["id"], e["id"]): e for t in (bears, held) for e in LB.entries(t)}
        bodies = {} if out.moved else dict([*LB._sections(bears), *LB._sections(text)])
        repo = LB.origin_path(url) or root.name
        for r in found:
            e = heads[r["id"]]
            out.records.append({**r, "priority": e["fields"].get("priority") or None, "title": e["title"],
                                "covered_by": None if out.moved else _covered_by(bodies[r["id"]], r, boards, repo)})
    return True


def _covered_by(entry: str, r: dict, boards: Sequence[BoardRead], repo: str) -> dict | None:
    """The open board item that asks this entry's gate, which is then the one place it is printed. ``covers()`` is
    given only the items whose Context has the entry's number or its parent's: it reads every item it is given, for
    every gate, and the rest cannot name either."""
    parent, _ = LB.parse_part_of(LB.entries(entry)[0]["part_of_raw"])
    named = re.compile("|".join(rf"-0*{LB._num(t)}(?!\d)" for t in (r["id"], parent) if t))
    near = [(url, name, dataclasses.replace(b, items=[it for it in b.items if named.search(it.context or "")]))
            for url, name, b in boards]
    if not any(b.items for _, _, b in near):
        return None
    for board, item, state in LB.covers(entry, f"{r['kind']} ({r['person']})", near, repo):
        if state in ("open", "decided"):
            return {"board": board, "id": item.id}
    return None


def _unnumbered(where: str, io: tuple[LB.Ls, LB.Read]) -> list[dict]:
    """Each file waiting for a number: its name and its title. A file that is no entry is there too, with no title:
    ``v2_problems()`` says what is wrong with it."""
    out = []
    for name in sorted(io[0](where) or []):
        if not name.endswith(".md") or name == LB.LEDGER_README:
            continue
        text = io[1](f"{where}/{name}") or ""
        ok = LB.UNNUMBERED_FILE_RE.fullmatch(name) and not LB.unnumbered_problem(text)
        out.append({"file": f"{LB.UNNUMBERED_DIR}/{name}", "title": text.split("\n", 1)[0][3:].strip() if ok else None})
    return out


def _shown(r: dict) -> str:
    """The entry as the person reads it: its id, or for one with no number yet its file."""
    return r["id"] if "/" not in r["id"] else f"no number yet, {r['id']}"


def _tag(r: dict, today: date) -> str:
    """``question for Alex · 3d overdue · High``."""
    tags = [f"{'question' if r['kind'] == 'decision' else 'step'} for {r['person']}"]
    if r["due"]:
        late = (today - date.fromisoformat(r["due"])).days
        tags.append(f"{late}d overdue" if late > 0 else "due today" if late == 0 else f"due {r['due']}")
    if r["state"] == "early":
        tags.append("not pressing yet: it waits on other work first")
    if r["state"] == "returned":
        tags.append(f"answered {r['answered']['date']}, and no session has taken it up")
    if r["priority"]:
        tags.append(r["priority"])
    return " · ".join(tags)


def need_line(label: str, r: dict, today: date, clip: Callable[[str], str]) -> str:
    """One need as the reports print it; ``label`` is empty under the repo's own heading."""
    return f"  • {label + ': ' if label else ''}{_shown(r)} ({_tag(r, today)}) {clip(r['sentence'])}"


def answer_line(label: str, r: dict, clip: Callable[[str], str]) -> str:
    """One answer waiting for a session: the words whole, since they are what the session acts on."""
    a = r["answered"]
    by = f"{a['by']} (through {a['delegate']})" if a["delegate"] else a["by"]
    back = ", with the person again too" if r["state"] == "returned" else ""
    return f"  • {label + ': ' if label else ''}{_shown(r)} (answered {a['date']} by {by}{back}) “{a['words']}” — to: {clip(r['sentence'])}"


def file_line(label: str, f: dict, title: bool) -> str:
    """One file waiting for a number. ``title`` False (an unattended session): its title may be the person's question."""
    said = " — not an entry as it stands" if f["title"] is None else f" — {f['title']}" if title else ""
    return f"  • {label + ': ' if label else ''}{f['file']}{said}"


def detail_lines(r: dict) -> list[str]:
    """What the person decides from, under a need in the full report: a moved ledger's record carries it."""
    out = []
    if r["answers"]:
        out.append("Answers: " + " | ".join(
            a["label"] + (" (default)" if a["recommended"] else "") + (f" — {a['consequence']}" if a["consequence"] else "")
            for a in r["answers"]))
    if r["state"] == "returned":
        out.append(f"Answered: {r['answered']['words']}")
    for key in ("context", "recommended", "caveats"):
        if r[key]:
            out += f"{key.capitalize()}: {r[key]}".splitlines()
    return [ln for ln in out if ln.strip()]


def message_lines(n: Needs, today: date, weekly: bool, clip: Callable[[str], str]) -> list[str]:
    """The ledger's part of the pushed message (cadence.md §3.9.4): what is on or past its due day, or with ``weekly``
    all that needs the person and the count of what they put off. Each is there once."""
    asked = n.asked() if weekly else [r for r in n.asked() if r["due"] and date.fromisoformat(r["due"]) <= today]
    out = []
    if asked:
        out.append(f"🗓 On the ledger, {len(asked)} need you ({kinds(asked)}):" if weekly else
                   f"📌 On the ledger, {len(asked)} on or past the due day ({kinds(asked)}):")
        out += [need_line("", r, today, clip).lstrip() for r in asked]
    put_off = waiting_line(n.waiting(), "on the ledger") if weekly else None
    return out + ([put_off] if put_off else [])


def kinds(records: Iterable[dict]) -> str:
    """``question 2, step 1``, and how many are past their due day."""
    rs = list(records)
    n = [(w, sum(r["kind"] == k for r in rs)) for k, w in (("decision", "question"), ("step", "step"))]
    late = sum(r["overdue"] for r in rs)
    return ", ".join(f"{w} {c}" for w, c in n if c) + (f"; {late} past its due day" if late == 1 else
                                                       f"; {late} past their due day" if late else "")


def waiting_line(records: Sequence[dict], where: str) -> str | None:
    """The one line for what the person put off: a moved ledger says the next day one asks again."""
    if not records:
        return None
    days = [r["asks_again"] for r in records if r["asks_again"]]
    return (f"ℹ {len(records)} more {where} put off with Not yet" + (f"; the next asks again {min(days)}" if days else ""))
