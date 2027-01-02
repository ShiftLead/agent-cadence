#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/review_stats.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""Design-review outcomes, rebuilt on demand (TD-204, ADR 2026-10-30-review-outcomes rule 4).

    review_stats.py [--repo PATH] [--aged DAYS] [--json]
                    rebuild the dataset from every roster repo's review records and ledgers, and
                    write it with its aggregates and the rounds trial to review-stats/ beside the roster
    review_stats.py --candidates [--since DATE] [--repo PATH] [--json]
                    the backfill's mechanical half: entries that cite a design (directly, or
                    through a cited build's Part of:) and carry no
                    Escaped from: of any kind, and Escaped from: values naming a design with no record file
    review_stats.py --verdict TD-n [--after-round] [--repo PATH] [--json]
                    one design's counted verdict, the counts behind it, and a last line `next: <step>`
                    naming the next step of the ending (TD-281, cadence.md §4.8.16): --after-round after
                    each round's last review (hold | end | continue; revise or round while a Hold or a
                    bought round waits for its round, as --verdict), else after the closing fact-check
                    (closing-read | judge | round | revise | go | item); `done` on a decided record
    review_stats.py --tally TD-n [--write] [--repo PATH]
                    one record's counts per round, from its tables; --write puts them in the record (TD-247)

HOW --verdict COUNTS (cadence.md §4.8.12, which lists the four verdicts in order)
N is the repo's design-hold-rounds (cadence.md §9.18, default 3). A Hold counts only the rounds since the last
Hold (the record's Holds: line), and only what design reviews raised, never a fact-check; a round is one holding
a design review, and a role is read by its first word (fact-check, closing-read, judge, else a design review).
An unread finding is any review's, a fact-check's included, that no design review or closing read has run
after in the Reviews table's order (cadence.md §4.8.11); a `person` finding never is.
A reopen round is one in which a design review raised a build-changing finding whose status holds
`reopens F<n>` anywhere in its text. All of them since the last Hold count, not the last N rounds' alone, and
one that reopens a finding from before the Hold counts too. The last N rounds are not falling when each one's
build-changing count is at least the one before and the last is not zero; a design with fewer than N rounds is
never not falling. While Holds: names the last round nothing is counted yet: the next step is the revision.
--verdict warns when the record's tallies block is not what its rows give.

WHY
A design review's worth shows only later, in the defects it let through. The data for that
accumulates as a by-product (each design's record file, cadence.md §4.8; `**Escaped from:**` on a
defect, §2.13), and this turns it into numbers when someone asks — so a repo's round caps can be
tuned from evidence rather than guessed.

MECHANICAL, NO STATE
Every run rebuilds everything from the repos' files as they are on disk (working trees), with no
model, no agent and no judgement: an `Escaped from:` added since the last run is counted the next
time anyone runs it. Nothing is written into a repo but by --tally --write, into the one record it
names. It is run by hand, never by a hook or a sweep.

WHAT IT READS
The roster (nudge_user_attention.read_registry(), §9.2; `$AGENT_CADENCE_REG_DIR` honoured), or the
one repo `--repo` names. In each repo: `docs/reviews/TD-*.md` (the header's Design, Class, Decided
and Source; the Reviews table; the findings table), its `design-rounds` and `design-rounds-wide`
(cadence_config.py), and the `**Escaped from:**` field of its live and archived ledger entries
(ledgerboard.entries() over both texts), its first word split and stripped as first_word() does
but not lower-cased. A value is one of three kinds (TD-432):
- a design, `TD-NNN` (this repo) or `<repo>#TD-NNN` (ledger.py's Roster: a roster basename, or
  owner/name; the basename compared case-insensitively and TD read upper-cased). It is **resolved**
  (the design's record file exists), **out of scope** (its repo is off the roster, the Roster cannot
  resolve it, or it is outside --repo) or **unresolved** (in scope, no record);
- a **pull request**, `#n`, `<repo>#n`, `!n` or `<repo>!n`: the design was right and the build wrong.
  Its repo is not looked up, so one off the roster reads the same;
- **unknown**, in any case: a defect nobody could place in one look.
A value of any other form is **unresolved** too. Only resolved escapes count toward a design's
escape rate; pull requests and unknowns are counted and listed by their state, and rate nothing here.

WHAT IT WRITES
`review-stats/` beside the roster (machine_dir()): `design-rounds.json` (one row per design, in the
shape of agent-cadence's published `docs/review-data/design-rounds.json`, plus the record's own
fields), `design-rounds.md` (the aggregates and the per-design table) and `trial.md` (the rounds
rules rerun over the rows against each repo's caps). The aggregates and the trial are ported from
that dataset's frozen `aggregate.py` and `trial_rules.py`, which reproduce over the same json;
`tests/test_review_stats.sh` holds the two to each other. Per class: the escape rate is aged
`rounds` designs with a resolved escape over aged `rounds` designs (`--aged`, default 14 days
since `Decided:`; a `pending` or younger design is listed apart, and a `backfill` record — written
only for a design with an escape — is listed, never rated); build-changing per round is the count
of findings so labelled in that round, reviews' and fact-checks' apart.

PROXY
A review "raises" a build-changing finding by its labelled rows; a review with `unlabelled` rows
(a backfill record's counted-only findings, or a malformed row in a rounds record) and none
labelled build-changing reads by the trial's total-findings proxy instead.

COMMENTS (TD-354)
An HTML comment in a record, or in an entry's text as --candidates searches it, is not read, and a mark that is only
quoted is text. (An entry's fields are read by ledgerboard, whose rule is its own.) Inside a line that starts with `|`
the marks are text, so a finding may quote them; a comment after the row's last pipe is still one, if it closes on
that line. A comment may span lines only where it opens at the start of a line, spaces and other comments
aside; anywhere else it closes on its line. To comment a row out, open the comment before its first `|`: the row's
line goes with it, and the rows below are read. One that opens after a row's last pipe and closes on a later line is
no comment: that row is not read, for want of a closing `|`, and a later line of it that holds no `|` ends the table,
so close it on the row's line. As in HTML the first `-->` ends it, one the row quotes too.

THE NEXT STEP (TD-281, ADR 2026-11-17-design-round-endings rules 1, 2 and 9)
--verdict reads one record (the repo --repo names, else the current one) and the design's entry. The
next step follows rule 9's order — decided, a standing Hold (revise), a bought round not yet run (round) or run (item), the
verdict, the cap ending, two judge rows, the judge's line in `Verdict:` read by rule 6's table. A
header line a record lacks reads as none, no judge's line, pending, and far-reaching with a warning.
The fixtures in tests/test_review_verdict.sh are the spec for its edges.

THE TALLIES (TD-247)
--tally counts one record's findings by class and its tokens, per round and in all, so nobody keeps a
count by hand. --write puts the block at the record's end, or in the place of the one it holds,
between the two `tallies` comment lines; a rewrite with the same rows changes nothing. It refuses
(exit 2, nothing written) a record it cannot read, one with a row it cannot read, since the counts would be
short, and one whose tallies lines are not one pair. --verdict warns when a record's block is not what its rows
give. A finding is counted in its review's round, a `person` one in its own round cell.

Exit: 0, or 2 on a usage error (no roster, a --repo that is not a directory), for --tally on no record
or one it refuses (above), and for --verdict on an input it cannot resolve: the design's entry in
neither the ledger nor its archive, no record, a missing or unknown Class:, a Reviews or findings table whose header
lacks a column, or its opening or closing `|` (TD-371), a Source: backfill record, or a
pending record with a row of either table that is not read (TD-349), named: one whose cell count is not its
header's (a pipe inside a cell is written `\\|`), one with no opening or no closing `|` (TD-364), a Reviews row with
no R<n> or no round, or one that repeats an R<n>, and a finding by a review the table lacks or by a judge. A decided
record that can be read answers `done` whatever its rows.
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import re
import statistics
import sys
from collections import Counter
from collections.abc import Sequence
from dataclasses import dataclass, field
from itertools import pairwise
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cadence_config as C  # sibling SYNC script: the one settings reader (§9.18)
import entry_id as I  # sibling SYNC script: the form of an entry's id (TD-358)
import ledger as L  # sibling SYNC script: the ledger reader and the Roster
import ledgerboard as LB  # sibling SYNC file: the ledger format
import nudge_user_attention as N  # sibling SYNC script: the roster and machine_dir (§9)

REVIEWS_DIR = "docs/reviews"
OUT_DIR = "review-stats"
HEADER_RE = re.compile(r"^\*\*(Design|Class|Decided|Source|Reach|Verdict|Go by|Holds|Bought):\*\*[ \t]*(.*?)[ \t]*$", re.M)
DATE_RE = re.compile(r"\d{4}-\d{2}-\d{2}")
LABEL_RE = re.compile(r"^\*\*([A-Za-z][^*:\n]*?)(?::\*\*|\*\*)", re.M)  # **Why:** or **Done when**
CLASSES = ("in-repo", "wide")
FINDING_CLASSES = ("build-changing", "minor", "unlabelled")
VARIANTS = ("primary", "strict")
MAX_ROUND = 99  # a round cell past this is a typo (a date), not a round
ROLE_KINDS = ("design", "fact-check", "closing-read", "judge")   # a role read by its first word (TD-281 rule 1)
REOPENS_RE = re.compile(r"\breopens\s+F\d+", re.I)
JUDGE_LINE_RE = re.compile(r"cadence-judge:\s*(CONFIRM|RAISE)\s*·\s*reach\s+(routine|far-reaching)\b\s*·?\s*(.*)$", re.I)
TALLY_BEGIN = "<!-- tallies: written by `review_stats.py --tally TD-n --write`, never by hand; a fact-check does not judge them (cadence.md §4.8) -->"
TALLY_END = "<!-- /tallies -->"
TALLY_BEGIN_RE = re.compile(r"^<!-- tallies:.*-->[ \t]*$", re.M)
TALLY_END_RE = re.compile(r"^<!-- /tallies -->[ \t]*$", re.M)
CELL_SPLIT_RE = re.compile(r"(?<!\\)\|")  # a pipe written `\|` is a cell's text, not its end (TD-349)
ROW_TAIL_RE = re.compile(r"(?<!\\)\|[ \t]*((?:<!--(?:(?!-->).)*-->\s*)+)$")  # comments after a row's last pipe
DELIMITER_RE = re.compile(r"^(?=.*-)(?=.*\|)[\s|:-]+$")  # the line under a table's header
TABLE_FIRSTS = ("review", "id", "in round")  # the first header cell of each table a record holds
VERDICT_HEAD_RE = re.compile(r"^(Go|Hold)\b[^(]*\(R(\d+)\)", re.I)


# ---------------------------------------------------------------- reading


def comments(text: str) -> list[tuple[int, int]]:
    """Each HTML comment's (start, end) in ``text``, in order; a mark a table row or a sentence quotes opens none
    (TD-354). A comment may span lines only where nothing but spaces and other comments come before it on its line; after
    other text it closes on its line. In a line that starts with ``|`` only one after the last pipe counts. Comments
    alone on their lines are one span over those lines, indent and newline too: the blank line left would end a table."""
    out: list[tuple[int, int]] = []
    pos = 0
    while pos < len(text):
        eol = text.find("\n", pos)
        eol = len(text) if eol < 0 else eol
        first, at, bare = len(out), pos, True   # bare: only spaces and comments so far
        while True:
            if bare and text[at:eol].lstrip().startswith("|"):
                m = ROW_TAIL_RE.search(text, at, eol)
                if m:
                    out.append(m.span(1))
                break
            a = text.find("<!--", at, eol)
            if a < 0:
                bare = bare and not text[at:eol].strip()
                break
            bare = bare and not text[at:a].strip()
            b = text.find("-->", a + 4) if bare else text.find("-->", a + 4, eol)
            if b < 0:
                bare = False
                break
            at = b + 3
            out.append((a, at))
            if at > eol:
                eol = text.find("\n", at)
                eol = len(text) if eol < 0 else eol
        if bare and len(out) > first and not text[at:eol].strip():
            out[first:] = [(pos, min(eol + 1, len(text)))]
        pos = eol + 1
    return out


def uncommented(text: str) -> str:
    """``text`` with its comments() taken out."""
    out, at = [], 0
    for a, b in comments(text):
        out.append(text[at:a])
        at = b
    return "".join(out) + text[at:]


def table(text: str, first: str) -> tuple[list[str] | str | None, list[list[str] | str]]:
    """(the header's cells lowercased, the data rows) of the Markdown table whose header's first cell is
    ``first``; (None, []) when there is none. A row is its cells, or its line as written when that holds an unescaped
    pipe and lacks the opening or the closing one, which GitHub renders as a row too (TD-364). A line with no unescaped
    pipe ends the table. A header that lacks the opening or the closing pipe over a delimiter row, a header on GitHub too,
    is given as its line, with no rows: columns() refuses it (TD-371). Of two tables the first counts, whole or not."""
    lines = uncommented(text).split("\n")
    for i, line in enumerate(lines):
        if _cut_header(line, first) and i + 1 < len(lines) and DELIMITER_RE.match(lines[i + 1]):
            return line.strip(), []
        cells = _cells(line)
        if cells and cells[0].lower() == first and i + 1 < len(lines) and set(lines[i + 1].replace("|", "").strip()) <= set("-: "):
            rows: list[list[str] | str] = []
            for nxt in lines[i + 2:]:
                c = _cells(nxt)
                if c is None or nxt.rstrip().endswith("\\|"):   # an escaped pipe closes no row
                    if not CELL_SPLIT_RE.search(nxt):
                        break
                    rows.append(nxt.strip())
                    continue
                if c[0].lower() != first and c[0].lower() in TABLE_FIRSTS:   # the next table's header: a comment may be all that parts them
                    break
                rows.append(c)
            return [h.lower() for h in cells], rows
    return None, []


def _cut_header(line: str, first: str) -> bool:
    """Whether ``line`` is a table's header with ``first`` as its first cell and no opening or no closing pipe."""
    s = line.strip()
    return bool(_lacks(s) and CELL_SPLIT_RE.search(s)) and CELL_SPLIT_RE.split(s.removeprefix("|"))[0].strip().lower() == first


def columns(head: list[str] | str | None, need: tuple[str, ...], path: Path | str, name: str) -> tuple[dict[str, int] | None, str]:
    """Each needed column's index in ``head``, read by its name (TD-293: a writer may add a column, such
    as a separate mechanism, and a table read by position would misread every cell after it); (None, the
    problem) when the header lacks one, or its opening or closing pipe (TD-371). No table at all is no columns and no
    problem."""
    if head is None:
        return {}, ""
    if isinstance(head, str):
        return None, f"{path}: the {name} table's header {head!r} has no {_lacks(head)} | — the record is not read"
    idx = {h: i for i, h in reversed(list(enumerate(head)))}
    missing = [n for n in need if n not in idx]
    if missing:
        return None, f"{path}: the {name} table's header ({' | '.join(head)}) has no {', '.join(missing)} column — the record is not read"
    return {n: idx[n] for n in need}, ""


def _cells(line: str) -> list[str] | None:
    """A table row's cells, each `\\|` in one read as `|`; None when the line is no row."""
    s = line.strip()
    if not (s.startswith("|") and s.endswith("|")) or len(s) < 2:
        return None
    return [c.strip().replace("\\|", "|") for c in CELL_SPLIT_RE.split(s[1:-1])]


def _lacks(line: str) -> str:
    """Which of its two outer pipes a table line lacks: "opening", "closing", both, or ""; an escaped one closes nothing."""
    return " and ".join(w for w, there in (("opening", line.startswith("|")),
                                           ("closing", line.endswith("|") and not line.endswith("\\|"))) if not there)


def _not_read(row: list[str] | str, head: list[str]) -> str:
    """A table() row that is not read, quoted with why, or "" when it is read: one with no opening or closing pipe
    (TD-364), or one whose cell count is not its header's, since which cell is the class cannot be known, and a
    guess can count a build-changing finding as none (TD-349)."""
    if isinstance(row, str):
        return f"{row!r} not read: it has no {_lacks(row) or 'cell between its'} |"
    if len(row) == len(head):
        return ""
    return f"{' | '.join(row)!r} not read: {len(row)} cells where its header has {len(head)}; a pipe inside a cell is written \\|"


def read_record(path: Path, repo: str, td: int) -> tuple[dict | None, list[str]]:
    """(the record, its problems) of one ``docs/reviews/TD-NNN.md``; the record is None when it cannot be read at all."""
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError as e:
        return None, [f"{path}: {e}"]
    return parse_record(text, path, repo, td)


def record_id(td: int, path: Path | str) -> str:
    """The design's id as its record's file name spells it, at §2.2's width; ``TD``'s where the name is no id."""
    stem = Path(path).stem
    return I.spell(td, I.prefix(stem) if I.shaped(stem) == stem else I.TD)


@dataclass
class _Problems:
    """What a record's reading says of it: every problem, and those that leave a row out of the counts."""
    path: Path | str
    said: list[str] = field(default_factory=list)
    dropped: list[str] = field(default_factory=list)

    def say(self, what: str) -> None:
        self.said.append(f"{self.path}: {what}")

    def drop(self, what: str) -> None:
        self.say(what)
        self.dropped.append(self.said[-1])


def _source_of(head: dict[str, str], probs: _Problems) -> str:
    """The header's Source: rounds, unless it says backfill."""
    source = LB.first_word(head.get("source")) or "rounds"
    if source in ("rounds", "backfill"):
        return source
    probs.say(f"Source {head.get('source')!r} read as rounds")
    return "rounds"


def _decided_of(head: dict[str, str], probs: _Problems) -> str:
    """The header's Decided: its date, or pending."""
    dm = DATE_RE.match(head.get("decided") or "")
    if not dm:
        return "pending"
    try:
        dt.date.fromisoformat(dm.group(0))
    except ValueError:
        probs.say(f"Decided {dm.group(0)!r} is no date (read as pending)")
        return "pending"
    return dm.group(0)


def _read_reviews(rows: list[list[str] | str], col: dict[str, int], head: list[str], probs: _Problems) -> dict[str, dict]:
    """{its id: the review} of each row of the Reviews table that reads."""
    reviews: dict[str, dict] = {}
    for c in rows:
        if why := _not_read(c, head):
            probs.drop(f"Reviews row {why}")
            continue
        rv, rnd, role, model, tokens, date = (c[col[k]] for k in ("review", "round", "role", "model", "tokens", "date"))
        if not re.fullmatch(r"R\d+", rv) or not rnd.isdigit() or not 1 <= int(rnd) <= MAX_ROUND:
            probs.drop(f"Reviews row {' | '.join(c)!r} not read")
            continue
        if rv in reviews:
            probs.drop(f"{rv} is in the Reviews table twice (the first row read)")
            continue
        kind = role_kind(role)
        if role.strip().lower() not in ROLE_KINDS:
            probs.say(f"{rv} role {role!r} read as {kind}")
        tok = int(tokens.replace(",", "")) if tokens.replace(",", "").isdigit() else None
        reviews[rv] = {"review": rv, "round": int(rnd), "role": kind, "model": model or "?", "tokens": tok,
                       "date": date, "build_changing": 0, "minor": 0, "unlabelled": 0}
    return reviews


def _finding_class(fid: str, cell: str, source: str, probs: _Problems) -> str:
    k = cell.lower()
    if k == "unlabelled" and source != "backfill":
        probs.say(f"{fid} is unlabelled in a rounds record (read as the proxy)")
    elif k not in FINDING_CLASSES:
        probs.say(f"{fid} class {cell!r} unknown (read as unlabelled)")
        return "unlabelled"
    return k


def _read_findings(rows: list[list[str] | str], col: dict[str, int], head: list[str], probs: _Problems, *,
                   reviews: dict[str, dict], source: str) -> list[dict]:
    """Each row of the findings table that reads, counted on the review in ``reviews`` that raised it."""
    findings: list[dict] = []
    for c in rows:
        if why := _not_read(c, head):
            probs.drop(f"findings row {why}")
            continue
        fid, rnd, by, topic, cls_cell, status = (c[col[k]].strip() for k in ("id", "round", "by", "topic", "class", "status"))
        r = reviews.get(by)
        if r is None and by.lower() != "person":
            probs.drop(f"{fid} names review {by!r}, which the Reviews table has not")
            continue
        k = _finding_class(fid, cls_cell, source, probs)
        if r is not None and r["role"] == "judge":
            probs.drop(f"{fid} is raised by a judge row ({by}), which raises no findings (not counted)")
            continue
        if r is not None:
            r[k.replace("-", "_")] += 1
        findings.append({"id": fid, "round": int(rnd) if rnd.isdigit() else None, "by": r["review"] if r else "person",
                         "topic": topic, "class": k, "status": status})
    return findings


def parse_record(text: str, path: Path | str, repo: str, td: int) -> tuple[dict | None, list[str]]:
    """read_record() on a record's text, wherever it was read (the gate sweep reads origin's tree, TD-344);
    ``path`` names it in the problems."""
    probs = _Problems(path)
    head = {m.group(1).lower(): m.group(2) for m in HEADER_RE.finditer(uncommented(text))}
    cls = LB.first_word(head.get("class"))
    if cls not in CLASSES:
        return None, [f"{path}: Class {head.get('class')!r} is neither in-repo nor wide"]
    source, decided = _source_of(head, probs), _decided_of(head, probs)
    rhead, rrows = table(text, "review")
    rcol, err = columns(rhead, ("review", "round", "role", "model", "tokens", "date"), path, "Reviews")
    fhead, frows = table(text, "id")
    fcol, ferr = columns(fhead, ("id", "round", "by", "topic", "finding", "class", "status"), path, "findings")
    if rcol is None or fcol is None:
        return None, probs.said + [e for e in (err, ferr) if e]
    rhead, fhead = (h if isinstance(h, list) else [] for h in (rhead, fhead))   # no table: no header, and no row to hold to it
    reviews = _read_reviews(rrows, rcol, rhead, probs)
    dropped_reviews = list(probs.dropped)
    findings = _read_findings(frows, fcol, fhead, probs, reviews=reviews, source=source)
    order = sorted(reviews.values(), key=lambda r: int(r["review"][1:]))
    return {"repo": repo, "td": td, "id": record_id(td, path), "design": head.get("design") or "", "class": cls, "decided": decided,
            "source": source, "reviews": order, "findings": findings,
            "reach": head.get("reach"), "verdict": head.get("verdict"), "go_by": head.get("go by"),
            "holds": head.get("holds"), "bought": head.get("bought"), "dropped": probs.dropped,
            "dropped_reviews": dropped_reviews}, probs.said


def role_kind(cell: str) -> str:
    """A Reviews row's kind, by its role's first word (TD-281 rule 1): fact-check, closing-read, judge, else design."""
    w = (cell.strip().split() or [""])[0].lower()
    return w if w in ("fact-check", "closing-read", "judge") else "design"


def ledger_texts(root: Path) -> tuple[str, str]:
    """``root``'s ledger and its archive, read from its working tree."""
    io = L.fs_io()
    rio = (lambda p: io[0](str(root / p))), (lambda p: io[1](str(root / p)))
    rel = L.ledger_at(root, rio)
    led, arch = L.read_pair(rel, L.ARCHIVE_REL if rel == L.LEDGER_REL else None, rio)
    return led or "", arch or ""


def ledger_entries(root: Path) -> list[dict]:
    """Every live and archived entry of ``root``'s ledger, read from its working tree, each with ``archived``."""
    led, arch = ledger_texts(root)
    out = []
    for text, archived in ((led, False), (arch, True)):
        for e in LB.entries(text):
            e["archived"] = archived
            out.append(e)
    return out


def entry_bodies(root: Path) -> dict[str, str]:
    """Each entry's whole body text by id, live and archived, for the citation search."""
    out: dict[str, str] = {}
    for text in ledger_texts(root):
        text = uncommented(text)
        for m in LB.HEADING_RE.finditer(text):
            nxt = LB.SECTION_RE.search(text, m.end())
            out.setdefault(m.group(1), text[m.end(): nxt.start() if nxt else len(text)])
    return out


def raw_word(value: str | None) -> str:
    """A field's first word, split and stripped as ledgerboard's first_word() does, case kept."""
    m = LB.WORD_RE.search(value or "")
    return m.group(0).strip("*_`").rstrip(".:") if m else ""


PULL_RE = re.compile(rf"(?:{LB.REPO})?[#!][1-9][0-9]*")   # the pull request that brought a defect in (TD-432)
VALUE_FORMS = "#n, <repo>#n, !n or <repo>!n (a pull request), TD-NNN or <repo>#TD-NNN (a design), or unknown"


class Scope:
    """The repos read, their records, and how a design reference resolves."""

    def __init__(self, roots: list[Path], only: Path | None):
        self.roots = roots
        self.only = only
        self.roster = L.Roster()
        self.records: dict[tuple[str, int], Path] = {}
        self.names: dict[str, tuple[str, ...]] = {}   # each repo's prefixes, and its ids as its headings spell them
        self.spelled: dict[str, dict[int, str]] = {}
        for root in roots:
            led, arch = ledger_texts(root)
            self.names[str(root)], self.spelled[str(root)] = I.names(led), I.spelled(led, arch)
            d = root / REVIEWS_DIR
            for p in sorted(d.iterdir()) if d.is_dir() else []:
                m = I.FILE_RE.match(p.name)
                if m and p.is_file():
                    self.records[(str(root), int(m.group(1)))] = p

    def id_of(self, root: Path | str, n: int) -> str:
        """Design ``n``'s id in the repo at ``root``: as its record's name spells it, else as its entry's heading does."""
        path = self.records.get((str(root), n))
        return record_id(n, path) if path else self.spelled.get(str(root), {}).get(n) or I.spell(n)

    def resolve(self, here: Path, value: str) -> tuple[str, Path | None, int | None, str]:
        """(state, design repo root, design TD number, why) of one Escaped from: value, or one design reference,
        written in ``here``'s ledger; a pull request and `unknown` name no design, and are looked up nowhere."""
        if PULL_RE.fullmatch(value):
            return "pull request", None, None, ""
        if value.lower() == "unknown":
            return "unknown", None, None, ""
        repo, _, typed = value.rpartition("#")
        tid = I.shaped(typed)
        if tid is None or ("#" in value and not re.fullmatch(r"[\w.-]+(?:/[\w.-]+)?", repo)):
            return "unresolved", None, None, f"cannot read {value!r} — write {VALUE_FORMS}"
        n = I.number(tid)
        if not repo:
            root = here
        else:
            if not LB.XREPO_ITEM_RE.match(f"{repo}#{tid}"):
                return "unresolved", None, None, f"cannot read {value!r} — write {VALUE_FORMS}"
            mine = [r for r in self.roots if r.name.lower() == repo.lower()] if "/" not in repo else []
            found, why = (mine[0], "") if len(mine) == 1 else self.roster._find(repo)
            if found is None:
                return "out of scope", None, n, why
            root = found.resolve()
        if str(root) not in {str(r) for r in self.roots}:
            return "out of scope", root, n, f"{root} is outside --repo {self.only}" if self.only else f"{root} is not read"
        if why := I.unlisted(tid, self.names[str(root)]):
            return "unresolved", root, None, f"{value}: {why}"
        if (str(root), n) in self.records:
            return "resolved", root, n, ""
        return "unresolved", root, n, f"no {REVIEWS_DIR}/{self.id_of(root, n)}.md in {root}"


# ---------------------------------------------------------------- the rows


def build_rows(scope: Scope, aged_days: int, today: dt.date) -> tuple[list[dict], list[dict], list[str]]:
    """(one dataset row per readable record, every Escaped from: value with its state, problems)."""
    probs: list[str] = []
    rows: dict[tuple[str, int], dict] = {}
    for (root, n), path in sorted(scope.records.items()):
        rec, p = read_record(path, Path(root).name, n)
        probs += p
        if rec is None:
            continue
        rows[(root, n)] = to_row(rec, root, aged_days, today)
    escapes: list[dict] = []
    for root in scope.roots:
        for e in ledger_entries(root):
            raw = e["fields"].get("escaped from")
            if raw is None:
                continue
            value = raw_word(raw)
            state, droot, dn, why = scope.resolve(root, value)
            key = (str(droot), dn) if droot and dn is not None else None   # a resolved one has both
            if state == "resolved" and key and key not in rows:
                state, why = "unresolved", f"its record {scope.records[key]} could not be read (see Not read as written)"
            esc = {"repo": root.name, "id": e["id"], "title": e["title"], "archived": e["archived"], "value": value,
                   "state": state, "why": why, "design": f"{Path(droot).name}#{scope.id_of(droot, dn)}" if droot and dn is not None else None}
            escapes.append(esc)
            if state == "resolved" and key in rows:
                rows[key]["post_build_defects"].append({"where": f"{root.name}#{e['id']}", "what": e["title"]})
    return list(rows.values()), escapes, probs


def to_row(rec: dict, root: str, aged_days: int, today: dt.date) -> dict:
    design = [r for r in rec["reviews"] if r["role"] == "design"]
    facts = [r for r in rec["reviews"] if r["role"] == "fact-check"]
    models: list[str] = []
    for r in design:
        if r["model"] not in models:
            models.append(r["model"])
    detail = []
    for i, r in enumerate(design, 1):
        total = r["build_changing"] + r["minor"] + r["unlabelled"]
        bc = r["build_changing"] if (r["build_changing"] or not r["unlabelled"]) else None
        detail.append({"n": i, "review": r["review"], "round": r["round"], "model": r["model"], "verdict": None,
                       "build_changing": bc, "minor": r["minor"], "total_findings": total, "tokens": r["tokens"]})
    nrounds = max((r["round"] for r in rec["reviews"]), default=0)
    per = {"reviews": [0] * nrounds, "fact_checks": [0] * nrounds, "closing_reads": [0] * nrounds, "judges": [0] * nrounds}
    for r in rec["reviews"]:
        if r["role"] == "judge":   # a judge raises no findings: its key counts its runs
            per["judges"][r["round"] - 1] += 1
        else:
            key = {"design": "reviews", "fact-check": "fact_checks", "closing-read": "closing_reads"}[r["role"]]
            per[key][r["round"] - 1] += r["build_changing"]
    tokens: dict[str, int] = {}
    unknown = 0
    for r in rec["reviews"]:
        if r["tokens"] is None:
            unknown += 1
        else:
            tokens[r["model"]] = tokens.get(r["model"], 0) + r["tokens"]
    age = None if rec["decided"] == "pending" else (today - dt.date.fromisoformat(rec["decided"])).days
    caps = repo_caps(root)
    return {
        "repo": rec["repo"], "td": rec["id"], "plan": f"{rec['id']} {rec['design']}".strip(),
        "date": rec["decided"], "decided": rec["decided"], "class": rec["class"], "source": rec["source"],
        "mode": "rounds", "source_kind": "record", "batch": "review-stats", "stop": None,
        "models": models, "reviews": len(design), "rounds": len({r["round"] for r in design}),
        "fact_checks": len(facts), "closing_reads": sum(r["role"] == "closing-read" for r in rec["reviews"]),
        "judges": sum(r["role"] == "judge" for r in rec["reviews"]), "reviews_detail": detail,
        "fact_checks_detail": [{"review": r["review"], "round": r["round"], "model": r["model"], "tokens": r["tokens"],
                                "build_changing": r["build_changing"], "minor": r["minor"]} for r in facts],
        "tokens_by_model": tokens, "tokens_unknown": unknown, "build_changing_per_round": per,
        "age_days": age, "aged": age is not None and age > aged_days, "caps": caps, "post_build_defects": [],
    }


_CAPS: dict[str, dict] = {}


def repo_caps(root: str) -> dict:
    """{in-repo: design-rounds, wide: design-rounds-wide} as cadence_config resolves them for ``root``."""
    if root not in _CAPS:
        files = C.sources(root)
        caps = {}
        for cls, key in (("in-repo", "design-rounds"), ("wide", "design-rounds-wide")):
            try:
                caps[cls] = int(str(C.resolve(key, files)[0]))
            except (C.ConfigError, TypeError, ValueError):   # a bad value: that key's default, the other kept
                caps[cls] = int(C.KEYS[key][0])
        _CAPS[root] = caps
    return _CAPS[root]


# ---------------------------------------------------------------- the port: aggregate.py


def med(xs: Sequence[float]) -> float | None:
    return statistics.median(xs) if xs else None


def fmt(x: object) -> str:
    if x is None:
        return "n/a"
    return ("%g" % x) if isinstance(x, float) else str(x)


def in_aggregates(D: list[dict]) -> list[dict]:
    return [r for r in D if r.get("mode", "rounds") == "rounds" and r.get("reviews") and r.get("rounds")]


def last3(r: dict) -> int | None:
    """Index (1-based) of the last review with >=3 findings; None if findings are not known for at least half the reviews."""
    d = r.get("reviews_detail") or []
    if not d:
        return None
    known = [x for x in d if x.get("total_findings") is not None]
    if len(known) * 2 < len(d):
        return None
    idx = [x["n"] for x in known if x["total_findings"] >= 3]
    return max(idx) if idx else 0


def block(recs: list[dict]) -> dict:
    rv = [r["reviews"] for r in recs]
    rd = [r["rounds"] for r in recs]
    cnt = Counter(rd)
    dist = ", ".join("%s x%d" % (fmt(k), v) if v > 1 else fmt(k) for k, v in sorted(cnt.items()))
    within = {lim: (sum(1 for x in rd if x <= lim), len(rd)) for lim in (3, 4, 6)}
    return dict(n=len(recs), rv=(med(rv), max(rv) if rv else None, min(rv) if rv else None),
                rd=(med(rd), max(rd) if rd else None, min(rd) if rd else None), dist=dist, within=within)


def l3(recs: list[dict]) -> dict:
    vals = [(r, last3(r)) for r in recs]
    vals = [(r, v) for r, v in vals if v is not None]
    idx = [v for r, v in vals]
    rds = [v / len(r["models"]) for r, v in vals]
    return dict(n=len(vals), med_idx=med(idx), min=min(idx) if idx else None, max=max(idx) if idx else None, med_rounds=med(rds))


def aggregate_lines(D: list[dict]) -> list[str]:
    """The aggregate.py lines this port reproduces, formatted as it formats them."""
    recs = in_aggregates(D)
    B = {c: block([r for r in recs if r["class"] == c]) for c in CLASSES}
    Lx = {c: l3([r for r in recs if r["class"] == c]) for c in CLASSES}
    out: list[str] = []
    w = out.append
    w("| | designs | reviews: median / max / min | rounds: median / max / min |")
    w("|---|---|---|---|")
    for c in CLASSES:
        w("| %s | %d | %s / %s / %s | %s / %s / %s |" % (c, B[c]["n"], *map(fmt, B[c]["rv"]), *map(fmt, B[c]["rd"])))
    w("")
    w("- **Distribution of in-repo rounds** (%d): %s." % (B["in-repo"]["n"], B["in-repo"]["dist"]))
    w("- **Distribution of wide rounds** (%d): %s." % (B["wide"]["n"], B["wide"]["dist"]))
    bi = B["in-repo"]["within"]
    if bi[3][1]:
        w("- **In-repo rounds within 3 / 4 / 6:** " + ", ".join("%d of %d (%.0f%%) within %d" % (bi[k][0], bi[k][1], 100.0 * bi[k][0] / bi[k][1], k) for k in (3, 4, 6)) + ".")
    bw = B["wide"]["within"]
    w("- **Wide rounds within 3 / 4 / 6:** " + ", ".join("%d of %d within %d" % (bw[k][0], bw[k][1], k) for k in (3, 4, 6)) + ".")
    a, b = Lx["in-repo"], Lx["wide"]
    w("- **Median last review with 3+ findings** (designs with finding counts for at least half their reviews): in-repo %d designs, median review index %s (= round %s), range %s-%s; wide %d designs, median index %s (= round %s)."
      % (a["n"], fmt(a["med_idx"]), fmt(a["med_rounds"]), fmt(a["min"]), fmt(a["max"]), b["n"], fmt(b["med_idx"]), fmt(b["med_rounds"])))
    return out


# ---------------------------------------------------------------- the port: trial_rules.py


def is_ready(v: str | None) -> bool:
    return v is not None and v.strip().lower() in ("ready", "no findings")


def raises(r: dict, variant: str) -> bool:
    bc = r.get("build_changing")
    if bc is not None:
        return bc >= 1
    v, tf = r.get("verdict"), r.get("total_findings")
    ready = is_ready(v)
    primary = (v is not None and not ready) or (tf is not None and tf >= 3)
    if variant == "primary":
        return primary
    if primary:
        return True
    if ready:
        return False
    return tf is None or tf >= 1


def size_of(d: dict) -> int:
    models = d.get("models") or []
    det = {r["model"] for r in d["reviews_detail"]}
    return max(len(models), len(det), 1)


def simulate(d: dict, cap: int, variant: str) -> dict:
    rv = d["reviews_detail"]
    size = size_of(d)
    n = len(rv)
    chunks = [rv[i: i + size] for i in range(0, n, size)]
    for i, ch in enumerate(chunks, 1):
        if not any(raises(r, variant) for r in ch):
            return dict(end="stop", round=i, sim=min(n, i * size), n=n, size=size)
        if i == cap:
            return dict(end="cap", round=i, sim=min(n, i * size), n=n, size=size)
    return dict(end="open", round=len(chunks), sim=n, n=n, size=size)


def cap_of(d: dict, cap: int | None = None) -> int:
    """The design's cap: ``cap`` when the caller varies it, else its repo's for its class."""
    return cap if cap is not None else (d.get("caps") or {"in-repo": 4, "wide": 6})[d["class"]]


def pct(a: int, b: int) -> str:
    return "%d/%d (%d%%)" % (a, b, round(100 * a / b)) if b else "0/0"


def tmed(xs: Sequence[float]) -> float:
    return statistics.median(xs) if xs else float("nan")


def trial_aggregate(designs: list[dict], variant: str, cap: int | None = None) -> dict[str, dict]:
    out = {}
    for cls in CLASSES:
        ds = [d for d in designs if d["class"] == cls]
        res = [(d, simulate(d, cap_of(d, cap), variant)) for d in ds]
        saved = [r["n"] - r["sim"] for _, r in res]
        out[cls] = dict(n=len(ds), saved=saved, stop=sum(r["end"] == "stop" for _, r in res),
                        cap=sum(r["end"] == "cap" for _, r in res), open=sum(r["end"] == "open" for _, r in res),
                        actual=sum(r["n"] for _, r in res))
    return out


def trial_lines(D: list[dict]) -> list[str]:
    """The trial: trial_rules.py's per-design, aggregate and sensitivity tables, each design at its repo's caps."""
    designs = [d for d in D if d.get("mode") != "parallel" and d.get("reviews_detail")]
    out: list[str] = []
    w = out.append
    w("## Per design (each repo's caps)\n")
    w("| class | plan | reviews | size | rounds | P end | P round | P saved | P asked | S end | S round | S saved | S asked |")
    w("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
    for d in sorted(designs, key=lambda d: (d["class"], d["date"], d["plan"])):
        p = simulate(d, cap_of(d), "primary")
        s = simulate(d, cap_of(d), "strict")
        w("| %s | %s | %d | %d | %s | %s | %d | %d | %s | %s | %d | %d | %s |"
          % (d["class"], d["plan"][:48].replace("|", "/"), p["n"], p["size"], "%g" % (p["n"] / p["size"]),
             p["end"], p["round"], p["n"] - p["sim"], "yes" if p["end"] == "cap" else "no",
             s["end"], s["round"], s["n"] - s["sim"], "yes" if s["end"] == "cap" else "no"))
    w("")
    w("## Aggregate at each repo's caps\n")
    w("| class | proxy | designs | ends by stop rule | ends at cap (person asked) | open (history ended first, no rule fired) | reviews actual | reviews saved | saved per design (mean) | saved median | designs with 0 saved |")
    w("|---|---|---|---|---|---|---|---|---|---|---|")
    base = {v: trial_aggregate(designs, v) for v in VARIANTS}
    for cls in CLASSES:
        for v in VARIANTS:
            a = base[v][cls]
            if not a["n"]:
                continue
            w("| %s | %s | %d | %s | %s | %s | %d | %d (%d%%) | %.2f | %g | %d |"
              % (cls, v, a["n"], pct(a["stop"], a["n"]), pct(a["cap"], a["n"]), pct(a["open"], a["n"]), a["actual"],
                 sum(a["saved"]), round(100 * sum(a["saved"]) / a["actual"]) if a["actual"] else 0,
                 sum(a["saved"]) / a["n"], tmed(a["saved"]), sum(x == 0 for x in a["saved"])))
    w("")
    w("## Sensitivity to the cap\n")
    for cls, caps in (("in-repo", (3, 4, 5, 6)), ("wide", (5, 6, 7))):
        w("### %s (cap varied; item rate = share ending at cap)\n" % cls)
        w("| cap | proxy | designs | item rate (asked) | stop | open | reviews saved | of actual | saved median per design |")
        w("|---|---|---|---|---|---|---|---|---|")
        for cap in caps:
            for v in VARIANTS:
                a = trial_aggregate(designs, v, cap)[cls]
                if not a["actual"]:
                    continue
                w("| %d | %s | %d | %s | %d | %d | %d | %d (%d%%) | %g |"
                  % (cap, v, a["n"], pct(a["cap"], a["n"]), a["stop"], a["open"], sum(a["saved"]), a["actual"],
                     round(100 * sum(a["saved"]) / a["actual"]), tmed(a["saved"])))
        w("")
    return out


# ---------------------------------------------------------------- the outcomes


def outcome_lines(D: list[dict], escapes: list[dict], aged_days: int) -> list[str]:
    """Escape rates per class, build-changing per round, tokens by model, and the escapes not counted."""
    out: list[str] = []
    w = out.append
    w("## Escapes (rounds designs Decided more than %d days ago)\n" % aged_days)
    w("| class | aged rounds designs | with a resolved escape | escape rate | young or pending (not rated) | backfill (listed, not rated) |")
    w("|---|---|---|---|---|---|")
    for c in CLASSES:
        rs = [r for r in D if r["class"] == c and r["source"] == "rounds"]
        aged = [r for r in rs if r["aged"]]
        hit = [r for r in aged if r["post_build_defects"]]
        bf = [r for r in D if r["class"] == c and r["source"] == "backfill"]
        w("| %s | %d | %d | %s | %d | %d |" % (c, len(aged), len(hit), pct(len(hit), len(aged)), len(rs) - len(aged), len(bf)))
    w("")
    w("## Build-changing findings per round (reviews / fact-checks / closing reads; judge runs)\n")
    for c in CLASSES:
        n = max((len(r["build_changing_per_round"]["reviews"]) for r in D if r["class"] == c), default=0)

        def col(key: str, i: int, c: str = c) -> int:
            return sum(r["build_changing_per_round"].get(key, [])[i] for r in D
                       if r["class"] == c and i < len(r["build_changing_per_round"].get(key, [])))
        w("- **%s:** %s." % (c, ", ".join("round %d: %d / %d / %d; %d" % (i + 1, col("reviews", i), col("fact_checks", i),
                                                                           col("closing_reads", i), col("judges", i))
                                          for i in range(n)) or "no rounds"))
    w("")
    w("## Rounds and tokens\n")
    w("| class | designs | rounds: median / total | tokens: median per design / total | reviews with tokens unknown |")
    w("|---|---|---|---|---|")
    for c in CLASSES:
        rs = [r for r in D if r["class"] == c]
        rd = [r["rounds"] for r in rs]
        tk = [sum(r["tokens_by_model"].values()) for r in rs]
        w("| %s | %d | %s / %d | %s / %d | %d |" % (c, len(rs), fmt(med(rd)), sum(rd), fmt(med(tk)), sum(tk), sum(r["tokens_unknown"] for r in rs)))
    w("")
    by_model: dict[str, int] = {}
    for r in D:
        for m, t in r["tokens_by_model"].items():
            by_model[m] = by_model.get(m, 0) + t
    w("**Tokens by model:** " + (", ".join("%s %d" % (m, t) for m, t in sorted(by_model.items())) or "none recorded") + ".\n")
    w("## Every Escaped from: value\n")
    w("**By state:** " + (", ".join("%s %d" % kv for kv in sorted(Counter(e["state"] for e in escapes).items())) or "none") + ".\n")
    w("| defect | value | state | design | why |")
    w("|---|---|---|---|---|")
    for e in escapes:
        w("| %s#%s | `%s` | %s | %s | %s |" % (e["repo"], e["id"], e["value"], e["state"], e["design"] or "-", (e["why"] or "-").replace("|", "/")))
    w("")
    return out


def per_design_lines(D: list[dict]) -> list[str]:
    out = ["## Per design\n",
           "| repo | design | class | source | decided | age | reviews | fact-checks | closing reads | judge runs | rounds | build-changing per round (reviews / fact-checks / closing reads) | tokens by model | escapes |",
           "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"]
    for r in D:
        per = r["build_changing_per_round"]
        out.append("| %s | %s | %s | %s | %s | %s | %d | %d | %d | %d | %d | %s | %s | %s |" % (
            r["repo"], r["plan"][:70].replace("|", "/"), r["class"], r["source"], r["decided"],
            "-" if r["age_days"] is None else "%dd" % r["age_days"], r["reviews"], r["fact_checks"],
            r.get("closing_reads", 0), r.get("judges", 0), r["rounds"],
            " ".join("%d/%d/%d" % x for x in zip(per["reviews"], per["fact_checks"], per.get("closing_reads", [0] * len(per["reviews"])), strict=True)) or "-",
            ", ".join("%s %d" % kv for kv in sorted(r["tokens_by_model"].items())) or "-",
            "; ".join(d["where"] for d in r["post_build_defects"]) or "-"))
    out.append("")
    return out


def write_out(D: list[dict], escapes: list[dict], probs: list[str], aged_days: int, today: dt.date) -> Path:
    d = N.machine_dir() / OUT_DIR
    d.mkdir(parents=True, exist_ok=True)
    (d / "design-rounds.json").write_text(json.dumps(D, indent=1) + "\n", encoding="utf-8")
    md = ["# Design-review outcomes on this machine", "",
          "Rebuilt %s by `review_stats.py` from %d review records (TD-204). Mechanical: rerun it after any record or `Escaped from:` changes." % (today, len(D)), "",
          "## Aggregates (ported from aggregate.py)", ""]
    md += aggregate_lines(D) + [""] + outcome_lines(D, escapes, aged_days) + per_design_lines(D)
    if probs:
        md += ["## Not read as written", ""] + ["- " + p for p in probs] + [""]
    (d / "design-rounds.md").write_text("\n".join(md) + "\n", encoding="utf-8")
    trial = ["# Trial of the rounds rules against the rebuilt data", "",
             "Ported from `trial_rules.py`: round = one pass through the design's own models; stop after a round with no build-changing finding; cap = the design's repo's `design-rounds` / `design-rounds-wide`. Labelled findings where a record has them, the total-findings proxy for `unlabelled` ones; recurring topics are not simulated.", ""]
    (d / "trial.md").write_text("\n".join(trial + trial_lines(D)) + "\n", encoding="utf-8")
    return d


# ---------------------------------------------------------------- candidates


def where_cited(body: str, start: int) -> str:
    """The field or section a citation at ``start`` of an entry body sits in."""
    label = "body"
    for m in LABEL_RE.finditer(body, 0, start + 1):
        if m.start() <= start:
            label = m.group(1).strip()
    return label


def _design_cited(scope: Scope, root: Path, ents: dict[str, dict], eid: str, m: re.Match[str]) -> tuple[Path, int, str | None] | None:
    """(the repo, the number, how it was reached) of the design an id in the text of entry ``eid`` leads to: one with a
    review record, or the parent of a part of one. None where it leads to none."""
    repo, n, ref = m["repo"], int(m["n"]), m[0]
    if not repo and n == L._num(eid):
        return None   # an entry naming itself
    state, droot, dn, _ = scope.resolve(root, ref)
    hop = None
    tgt = next((v for k, v in ents.items() if L._num(k) == n), None) if not repo else None
    if state != "resolved" and tgt is not None:
        parent, _bad = LB.parse_part_of(tgt.get("part_of_raw"))
        if parent and L._num(parent) != L._num(eid):
            state, droot, dn, _ = scope.resolve(root, parent)
            hop = f"{ref} (Part of: {parent})"
    if state != "resolved" or droot is None or dn is None:   # a resolved one has both
        return None
    return droot, dn, hop


def _cites_of(scope: Scope, root: Path, ents: dict[str, dict], eid: str, body: str) -> list[dict]:
    """The designs the text of entry ``eid`` names, each once for each place it is named in."""
    e = ents[eid]
    am = DATE_RE.search(e["fields"].get("added") or "")
    cites, seen = [], set()
    for m in I.prose(scope.names[str(root)]).finditer(body):
        found = _design_cited(scope, root, ents, eid, m)
        if found is None:
            continue
        droot, dn, hop = found
        where = where_cited(body, m.start())
        key = (str(droot), dn, where)
        if key in seen:
            continue
        seen.add(key)
        cites.append({"repo": root.name, "id": eid, "title": e["title"], "archived": e["archived"],
                      "added": am.group(0) if am else None, "design": f"{Path(droot).name}#{scope.id_of(droot, dn)}",
                      "where": where, "via": hop})
    return cites


def candidates(scope: Scope, since: str | None, escapes: list[dict]) -> dict:
    """{cites: [...], designs_without_record: [...]} — the backfill's mechanical half; judges nothing."""
    cites = []
    for root in scope.roots:
        ents = {e["id"]: e for e in ledger_entries(root)}
        bodies = entry_bodies(root)
        for eid, e in ents.items():
            if "escaped from" in e["fields"]:
                continue
            am = DATE_RE.search(e["fields"].get("added") or "")
            if not since or (am and am.group(0) >= since):
                cites += _cites_of(scope, root, ents, eid, bodies.get(eid, ""))
    missing = [e for e in escapes if e["state"] == "unresolved" and e["design"]]
    return {"cites": cites, "designs_without_record": missing}


# ---------------------------------------------------------------- the verdict (TD-281, cadence.md §4.8)


class Unresolvable(Exception):
    """An input --verdict or --tally cannot read without guessing: exit 2, naming it."""


def _rounds_list(value: str | None, name: str = "", warn: list[str] | None = None) -> list[int]:
    """`Holds:` / `Bought:` — rounds as `4, 9`; `none`, empty or missing is no round. Rounds start at 1, so a 0 is
    left out, with a warning to write none. Any other form is read by the numbers in it (a 0 left out there too),
    with a warning, since a date or prose there reads as rounds."""
    v = (value or "").strip()
    written = {int(n) for n in re.findall(r"\d+", v)}
    rounds = sorted(written - {0})
    if warn is not None and v and v.lower() != "none":
        if not re.fullmatch(r"\d+(\s*,\s*\d+)*", v):
            warn.append(f"{name}: {v!r} is neither none nor a list of rounds (4, 9) — read as {rounds}")
        elif 0 in written:
            warn.append(f"{name}: {v!r} holds a 0, which is left out: rounds start at 1; for no round write none")
    return rounds


def judge_line(verdict: str | None) -> dict | None:
    """The header's `Verdict:` read: {verdict, review, outcome, reach, reason}, or None with no valid judge's line."""
    head = VERDICT_HEAD_RE.match((verdict or "").strip())
    line = JUDGE_LINE_RE.search(verdict or "")
    if not head or not line:
        return None
    return {"verdict": head.group(1).capitalize(), "review": "R" + head.group(2), "outcome": line.group(1).upper(),
            "reach": line.group(2).lower(), "reason": line.group(3).strip()}


def count_verdict(rec: dict, hold_n: int, cap: int, warn: list[str] | None = None) -> dict:
    """The counts and the counted verdict of one record (rule 2), over the rounds since the last Hold (rule 1)."""
    rows = rec["reviews"]
    pos = {r["review"]: i for i, r in enumerate(rows)}
    design_rounds = sorted({r["round"] for r in rows if r["role"] == "design"})
    holds, bought = _rounds_list(rec.get("holds"), "Holds", warn), _rounds_list(rec.get("bought"), "Bought", warn)
    last_hold = max(holds, default=0)
    window = [n for n in design_rounds if n > last_hold]
    counts = {n: sum(r["build_changing"] for r in rows if r["role"] == "design" and r["round"] == n) for n in design_rounds}
    fact_counts = {n: sum(r["build_changing"] for r in rows if r["role"] == "fact-check" and r["round"] == n) for n in design_rounds}
    reopen = sorted({rows[pos[f["by"]]]["round"] for f in rec["findings"]
                     if f["by"] != "person" and rows[pos[f["by"]]]["role"] == "design" and f["class"] == "build-changing"
                     and REOPENS_RE.search(f["status"]) and rows[pos[f["by"]]]["round"] in window})
    last_n = [counts[n] for n in window[-hold_n:]]
    not_falling = len(window) >= hold_n and all(b >= a for a, b in pairwise(last_n)) and last_n[-1] > 0
    # read: a design review or a closing read runs after the finding's review in the table's order
    readers = [i for i, r in enumerate(rows) if r["role"] in ("design", "closing-read")]
    unread = [f for f in rec["findings"] if f["by"] != "person" and not any(i > pos[f["by"]] for i in readers)]
    unread_bc = [f["id"] for f in unread if f["class"] == "build-changing"]
    last_design = max((i for i, r in enumerate(rows) if r["role"] == "design"), default=-1)
    closing_since = any(i > last_design and r["role"] == "closing-read" for i, r in enumerate(rows))
    if len(reopen) >= hold_n or not_falling:
        v = "Hold"
    elif closing_since and unread_bc:
        v = "One more round"
    elif unread_bc:
        v = "Closing read"
    else:
        v = "Go"
    last_other = max((i for i, r in enumerate(rows) if r["role"] != "judge"), default=-1)
    return {
        "verdict": v, "rounds": design_rounds, "window": window, "holds": holds, "bought": bought,
        "last_round": design_rounds[-1] if design_rounds else 0, "cap": cap, "hold_rounds": hold_n,
        "past_cap": len(window) >= cap, "counts": counts, "fact_check_counts": fact_counts, "reopen_rounds": reopen,
        "not_falling": not_falling, "unread_build_changing": unread_bc,
        "unread_minor": [f["id"] for f in unread if f["class"] != "build-changing"],
        "closing_read_since": closing_since,
        "judges_since": [r["review"] for i, r in enumerate(rows) if i > last_other and r["role"] == "judge"],
    }


def _after_round_step(c: dict, bought_ended: bool) -> str:
    """--after-round's word: `hold`, `end` or `continue`."""
    last = c["last_round"]
    if not last:
        return "continue"
    if bought_ended:
        return "end"
    if c["verdict"] == "Hold":
        return "hold"
    return "end" if c["counts"][last] == 0 or c["past_cap"] else "continue"


def _judged_step(rec: dict, c: dict, entry: dict) -> str:
    """The step once the counted verdict is one a judge reads: `judge` until one has, then what its line says."""
    if len(c["judges_since"]) >= 2:
        return "item"
    v, j = c["verdict"], judge_line(rec.get("verdict"))
    if not (j and j["verdict"] == v and c["judges_since"] == [j["review"]]):
        return "judge"
    far = reach_word(rec) == "far-reaching" or j["reach"] == "far-reaching"
    if j["outcome"] == "RAISE" or far:
        return "item"
    if v == "Go":
        return "item" if re.search(r"\bdecision\s*\(", entry.get("blocked_raw") or "", re.I) else "go"
    return "item" if c["holds"] else "revise"


def _verdict_step(rec: dict, c: dict, entry: dict, bought_ended: bool) -> str:
    """The step at 3, *What --verdict prints at 3*, for a design no open Hold or bought round decides."""
    last, v = c["last_round"], c["verdict"]
    if not last:
        return "round"
    if bought_ended:
        return "item"
    if v == "Closing read":
        return "closing-read"
    if v == "One more round":
        return "item" if c["past_cap"] else "round"
    if c["past_cap"] and c["counts"][last] > 0:
        return "item"
    return _judged_step(rec, c, entry)


def next_step(rec: dict, c: dict, entry: dict, after_round: bool) -> str:
    """Rule 9's next step: --after-round's `hold | end | continue`, else *What --verdict prints at 3*, in that order."""
    if rec["decided"] != "pending":
        return "done"
    last, holds = c["last_round"], c["holds"]
    if last and last in holds:
        return "revise"                       # a Hold stands and the revision has recorded no round yet
    last_bought = max(c["bought"], default=None)
    live_bought = last_bought is not None and last_bought >= max(holds, default=0)
    if live_bought and last == last_bought:
        return "round"                        # the person's One more round is waiting for its round
    bought_ended = live_bought and last > last_bought
    return _after_round_step(c, bought_ended) if after_round else _verdict_step(rec, c, entry, bought_ended)


def reach_word(rec: dict, warn: list[str] | None = None) -> str:
    """The designer's mark: routine or far-reaching; a missing or unreadable `Reach:` is far-reaching (any doubt)."""
    reach = (rec.get("reach") or "").strip()
    word = LB.first_word(reach) if reach else ""
    if word in ("routine", "far-reaching"):
        return word
    if warn is not None:
        warn.append(f"Reach: {reach!r} cannot be read — read as far-reaching" if reach else "no Reach: line — read as far-reaching")
    return "far-reaching"


def record_path(root: Path, td: int) -> Path:
    """Entry ``td``'s record file in ``root``; raises Unresolvable when there is none."""
    led, arch = ledger_texts(root)
    path = next((p for x in I.file_names(td, I.names(led)) if (p := root / REVIEWS_DIR / x).is_file()), None)
    if path is None:
        raise Unresolvable(f"no {REVIEWS_DIR}/{I.spelled(led, arch).get(td) or I.spell(td)}.md in {root}")
    return path


def verdict(root: Path, td: int, after_round: bool) -> dict:
    """{counts..., verdict, next, warnings} for TD-<td>'s record in ``root``; raises Unresolvable."""
    path = record_path(root, td)
    rec, probs = read_record(path, root.name, td)
    if rec is None:
        raise Unresolvable("; ".join(probs) or f"{path}: cannot be read")
    if rec["source"] == "backfill":
        raise Unresolvable(f"{path}: Source: backfill — a record written after the fact has no rounds to end")
    if rec["decided"] == "pending" and rec["dropped"]:
        raise Unresolvable("a row is not read, so the counts would be short: " + "; ".join(rec["dropped"]))
    entry = next((e for e in ledger_entries(root) if L._num(e["id"]) == td), None)
    if entry is None:
        raise Unresolvable(f"{rec['id']} is in neither the ledger nor its archive in {root}")
    files = C.sources(str(root))
    caps = repo_caps(str(root))
    try:
        hold_n = int(str(C.resolve("design-hold-rounds", files)[0]))
    except (C.ConfigError, TypeError, ValueError):
        hold_n = int(C.KEYS["design-hold-rounds"][0])
    warn = list(probs)
    c = count_verdict(rec, hold_n, caps[rec["class"]], warn)
    if rec["decided"] == "pending":
        reach_word(rec, warn)
    gb = (rec.get("go_by") or "").strip()
    if LB.first_word(gb) == "judge" and not any(r["role"] == "judge" for r in rec["reviews"]):
        warn.append(f"Go by: {gb!r} names the judge, but the Reviews table has no judge row")
    if stale := stale_tallies(path, rec):
        warn.append(stale)
    c["next"] = next_step(rec, c, entry, after_round)
    c.update({"td": rec["id"], "class": rec["class"], "decided": rec["decided"], "warnings": warn,
              "form": "after-round" if after_round else "verdict"})
    return c


def verdict_lines(c: dict) -> list[str]:
    w = c["window"]
    out = [f"{c['td']} ({c['class']}, cap {c['cap']}, design-hold-rounds {c['hold_rounds']}; Decided: {c['decided']})",
           "rounds since the last Hold: %d%s%s" % (len(w), f" ({w[0]}–{w[-1]})" if w else "",
                                                   f"; Holds: {', '.join(map(str, c['holds']))}" if c["holds"] else ""),
           "build-changing per round (design reviews / fact-checks): "
           + (", ".join(f"{n}: {c['counts'][n]}/{c['fact_check_counts'][n]}" for n in c["rounds"]) or "no round"),
           "reopen rounds since the last Hold: " + (", ".join(map(str, c["reopen_rounds"])) or "none"),
           f"last {c['hold_rounds']} rounds not falling: {'yes' if c['not_falling'] else 'no'}",
           "unread build-changing: " + (", ".join(c["unread_build_changing"]) or "none"),
           "unread minor: " + (", ".join(c["unread_minor"]) or "none"),
           f"closing read since the last design review: {'yes' if c['closing_read_since'] else 'no'}",
           "judge rows since the last other row: " + (", ".join(c["judges_since"]) or "none"),
           f"verdict: {c['verdict']}" + (": split or narrow" if c["verdict"] == "Hold" else "")]
    if c["bought"]:
        out.append("Bought: " + ", ".join(map(str, c["bought"])))
    return out + [f"next: {c['next']}"]



# ---------------------------------------------------------------- the tallies (TD-247)


def tally_lines(rec: dict) -> list[str]:
    """The tallies table: findings by class and tokens, per round and in all, counted from the record's rows."""
    rows = rec["reviews"]
    person = [f for f in rec["findings"] if f["by"] == "person"]
    rounds = sorted({r["round"] for r in rows} | {f["round"] for f in person})

    def found(classes: Counter) -> str:
        s = f"{classes['build-changing']} build-changing, {classes['minor']} minor"
        return s + (f", {classes['unlabelled']} unlabelled" if classes["unlabelled"] else "")

    def line(name: str, rs: list[dict], ps: list[dict]) -> str:
        cells = [name]
        for kind in ("design", "fact-check", "closing-read"):
            k = [r for r in rs if r["role"] == kind]
            n = Counter({c: sum(r[c.replace("-", "_")] for r in k) for c in FINDING_CLASSES})
            cells.append(f"{len(k)}: {found(n)}" if k else "0")
        cells.append(str(sum(r["role"] == "judge" for r in rs)))
        cells.append(found(Counter(f["class"] for f in ps)) if ps else "0")
        unknown = sum(r["tokens"] is None for r in rs)
        cells.append(str(sum(r["tokens"] or 0 for r in rs)) + (f" + {unknown} unknown" if unknown else ""))
        return "| " + " | ".join(cells) + " |"

    return ["| in round | design reviews: findings | fact-checks: findings | closing reads: findings | judge runs | the person's findings | tokens |",
            "|---|---|---|---|---|---|---|",
            *(line(str(n), [r for r in rows if r["round"] == n], [f for f in person if f["round"] == n]) for n in rounds),
            line("all", rows, person)]


def tally_span(text: str) -> tuple[int, int] | None:
    """Where the tallies block is in a record's text, or None when it has none; raises Unresolvable unless
    the tallies lines are one pair, in order."""
    begins, ends = list(TALLY_BEGIN_RE.finditer(text)), list(TALLY_END_RE.finditer(text))
    if not begins and not ends:
        return None
    if len(begins) != 1 or len(ends) != 1 or ends[0].start() < begins[0].end():
        raise Unresolvable("its tallies lines are not one `<!-- tallies: … -->` and one `<!-- /tallies -->` after it: remove them and run it again")
    return begins[0].start(), ends[0].end()


def with_tallies(text: str, rec: dict) -> str:
    """The record's text with its tallies block written, in place or at the end."""
    block = "\n".join([TALLY_BEGIN, "", *tally_lines(rec), "", TALLY_END])
    span = tally_span(text)
    if span:
        return text[:span[0]] + block + text[span[1]:]
    return text.rstrip("\n") + "\n\n" + block + "\n"


def stale_tallies(path: Path, rec: dict) -> str:
    """Why a record's tallies block is not its rows' counts, or "" (no block is no complaint: older records have none)."""
    text = path.read_text(encoding="utf-8", errors="replace")
    try:
        if tally_span(text) is None:
            return ""
        if bad_rows(rec):
            return "the tallies cannot be checked while a row is not read: fix the row, then run review_stats.py --tally --write"
        if with_tallies(text, rec) == text:
            return ""
    except Unresolvable as e:
        return f"tallies: {e}"
    return f"the tallies are not what the rows give: run review_stats.py --tally {rec['id']} --write"


def bad_rows(rec: dict) -> list[str]:
    """The rows the counts would miss."""
    return rec["dropped"] + [f"{f['id']} is the person's and its round cell is no round" for f in rec["findings"]
                             if f["by"] == "person" and not f["round"]]


def tally(root: Path, td: int, write: bool) -> tuple[list[str], str]:
    """(the tallies table, what --write did); raises Unresolvable."""
    path = record_path(root, td)
    rec, probs = read_record(path, root.name, td)
    if rec is None:
        raise Unresolvable("; ".join(probs) or f"{path}: cannot be read")
    if bad := bad_rows(rec):
        raise Unresolvable("a row is not read, so the counts would be short: " + "; ".join(bad))
    if not write:
        return tally_lines(rec), ""
    try:
        text = path.read_bytes().decode("utf-8")
        new = with_tallies(text, rec)
        if new != text:
            path.write_bytes(new.encode("utf-8"))
    except (OSError, UnicodeDecodeError) as e:
        raise Unresolvable(f"{path}: {e}") from e
    except Unresolvable as e:
        raise Unresolvable(f"{path}: {e}") from e
    return tally_lines(rec), f"{'wrote the tallies in' if new != text else 'the tallies are current in'} {path}"


def main_tally(a: argparse.Namespace) -> int:
    td, root = named_design(a, a.tally, "--tally")
    if root is None:
        return 2
    try:
        lines, did = tally(root, td, a.write)
    except Unresolvable as e:
        print(f"review_stats.py: cannot count the tallies: {e}", file=sys.stderr)
        return 2
    print(did or "\n".join(lines))
    return 0


# ---------------------------------------------------------------- main


def roots_for(repo: str | None) -> tuple[list[Path], Path | None, str]:
    if repo:
        p = Path(repo).resolve()
        return ([p], p, "") if p.is_dir() else ([], None, f"--repo {repo}: not a directory")
    reg = N.read_registry()
    if reg is None:
        return [], None, f"no roster at {N.registry_path()} (cadence.md §9.2); pass --repo PATH"
    return [p for p in reg if p.is_dir()], None, ""


def _parse(argv: list[str]) -> argparse.Namespace:
    ap = argparse.ArgumentParser(prog="review_stats.py", description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--repo", help="read this repo only, not the roster")
    ap.add_argument("--aged", type=int, default=14, metavar="DAYS", help="a design counts toward escape rates once Decided more than DAYS ago (14)")
    ap.add_argument("--candidates", action="store_true", help="list the backfill's candidates instead of rebuilding")
    ap.add_argument("--since", metavar="DATE", help="with --candidates: entries Added on or after DATE (YYYY-MM-DD)")
    ap.add_argument("--json", action="store_true", help="print JSON")
    ap.add_argument("--verdict", metavar="TD-n", help="a design's counted verdict and its next step (TD-281, cadence.md §4.8.12)")
    ap.add_argument("--after-round", action="store_true", help="with --verdict: after a round's last review, print hold, end or continue")
    ap.add_argument("--tally", metavar="TD-n", help="a review record's counts per round, from its tables (TD-247)")
    ap.add_argument("--write", action="store_true", help="with --tally: write them in the record's tallies block")
    return ap.parse_args(argv)


def _misused(a: argparse.Namespace) -> str | None:
    """What is wrong with the options given together, or None. --tally and --verdict each end the look at what follows them."""
    if (a.write and not a.tally) or (a.tally and (a.verdict or a.after_round or a.json or a.candidates or a.since)):
        return "--write goes with --tally, and --tally with --write and --repo alone"
    if a.tally:
        return None
    if a.after_round and not a.verdict:
        return "--after-round goes with --verdict"
    if a.verdict or not a.since:
        return None
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", a.since):
        return "--since takes YYYY-MM-DD"
    return None if a.candidates else "--since goes with --candidates"


def _print_candidates(c: dict, as_json: bool) -> None:
    if as_json:
        print(json.dumps(c, indent=1))
        return
    print("Entries citing a design, with no Escaped from: (%d) — judge each: did that design miss it?" % len(c["cites"]))
    for x in c["cites"]:
        print("  %s#%s  cites %s in %s%s%s  %s" % (x["repo"], x["id"], x["design"], x["where"],
                                                 " via " + x["via"] if x["via"] else "", " (archived)" if x["archived"] else "", x["title"][:80]))
    print("Escaped from: values naming a design with no record file (%d)" % len(c["designs_without_record"]))
    for e in c["designs_without_record"]:
        print("  %s#%s  -> %s  %s" % (e["repo"], e["id"], e["design"], e["why"]))


def main(argv: list[str]) -> int:
    a = _parse(argv)
    wrong = _misused(a)
    if wrong:
        print("review_stats.py: " + wrong, file=sys.stderr)
        return 2
    if a.tally:
        return main_tally(a)
    if a.verdict:
        return main_verdict(a)
    roots, only, err = roots_for(a.repo)
    if err:
        print("review_stats.py: " + err, file=sys.stderr)
        return 2
    scope = Scope(roots, only)
    today = dt.datetime.now().astimezone().date()
    D, escapes, probs = build_rows(scope, a.aged, today)
    if a.candidates:
        _print_candidates(candidates(scope, a.since, escapes), a.json)
        return 0
    out = write_out(D, escapes, probs, a.aged, today)
    summary = {"out": str(out), "repos": len(roots), "designs": len(D), "escapes": Counter(e["state"] for e in escapes), "problems": probs}
    if a.json:
        print(json.dumps(summary, indent=1))
    else:
        print("wrote %s: %d designs from %d repos; escapes %s" % (out, len(D), len(roots), dict(summary["escapes"]) or "none"))
        for p in probs:
            print("  not read as written: " + p)
    return 0


def named_design(a: argparse.Namespace, value: str, flag: str) -> tuple[int, Path | None]:
    """(the design's number, the repo) a --verdict or --tally names; the repo is None after a usage error is said."""
    tid = I.shaped(value, bare=True)
    if tid is None:
        print(f"review_stats.py: {flag} takes TD-n, not {value!r}", file=sys.stderr)
        return 0, None
    root = Path(a.repo).resolve() if a.repo else Path(C.repo_root(os.getcwd()) or os.getcwd())
    if not root.is_dir():
        print(f"review_stats.py: --repo {a.repo}: not a directory", file=sys.stderr)
        return 0, None
    if why := I.unlisted(tid, I.names(ledger_texts(root)[0])):
        print(f"review_stats.py: {flag} {value}: {why}", file=sys.stderr)
        return 0, None
    return I.number(tid), root


def main_verdict(a: argparse.Namespace) -> int:
    td, root = named_design(a, a.verdict, "--verdict")
    if root is None:
        return 2
    try:
        c = verdict(root, td, a.after_round)
    except (Unresolvable, C.ConfigError) as e:
        print(f"review_stats.py: cannot count the verdict: {e}", file=sys.stderr)
        return 2
    if a.json:
        c = dict(c, counts={str(k): v for k, v in c["counts"].items()},
                 fact_check_counts={str(k): v for k, v in c["fact_check_counts"].items()})
        print(json.dumps(c, indent=1))
        return 0
    for w in c["warnings"]:
        print("review_stats.py: warning: " + w, file=sys.stderr)
    print("\n".join(verdict_lines(c)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
