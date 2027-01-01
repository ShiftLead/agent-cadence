#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/doc_check.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""Say which documents have grown too long, what nothing refers to, and which references are dead (TD-478, cadence.md §7.22).

    doc_check.py            three lists, each with its total and at most ten rows, a memory index too long always among them; exit 0
                            whatever they hold
    doc_check.py --links    the links alone, every dead one; exit 1 on one, 2 where they could not be looked at
    --json                  the same as one object, for a program, with every row
    --repo DIR              DIR's repo instead of the current directory's

It reads the Markdown files git tracks, as they are in the working tree, and writes nothing. A length blocks no merge. A dead link may: a repo
that wants that puts `--links` in its `precheck`.

The lists:
    too long         each document or section past its limit, the furthest past in proportion first, with its words, the limit and the title
                     of its longest part: a document's longest section, or the section itself. The memory index has a limit of its own
                     too, below
    named nowhere    each document that no other file links to or names by its path; and, in the documents judged by their sections, the
                     longest sections that nothing else names. A question to ask of it, not a fault: people read from top to bottom too
    dead references  each link to a file or a heading that is not there; and each `§<n> *<title>*` whose title is nowhere in the document
                     whose section has that number, where that document is judged by its sections. One that cites another repo's document
                     by such a number is read as this repo's

A section is the text from one opening to the next. A heading opens one. So does a line at the left margin that starts in bold and follows a
blank line or a heading; a line that wraps onto a bold word does not, and in a code block nothing does. Its title is the heading, or the words
in that first bold, a full stop at the end left out. It is named by a link to its heading, by the number its heading opens with after a `§`, or
by its title in italics, whole or up to its first bracket or colon, in any text file git tracks, code among them. A word is what `wc -w`
counts, code blocks included. Text before the first opening is in no section, so a document judged by its sections that has none is not judged.

The limits are the repo's, in docs/cadence.toml, over these defaults:

    [docs]
    skip = []                   # added to the default: no list says anything of these
    [docs.words]                # the whole document
    "**/*.md" = 5000
    "README.md" = 1500
    "AGENTS.md" = 2000
    "CLAUDE.md" = 2000
    "docs/decisions/**" = 0     # 0: no limit, and its sections are not judged
    [docs.section-words]        # each section, for a document read by its parts; the whole then has no limit
    # "docs/design/**" = 3000   # a repo's own line: no default names one

The memory index, docs/claude-memory/MEMORY.md, is too long past 200 lines or 25,000 bytes as well, whatever its words: Claude Code loads the
first 200 lines or 25 KB of it when a session starts, so a memory listed further down is one the session is not told of. Its row says which
limit it passed, its lines and bytes, and the first line past the limit. Claude Code counts characters and leaves some text out first, so what
it loads ends at that line or a little after it; in --json these are its `index`, and its `limit` is null where
its words are within theirs. No line in docs/cadence.toml moves these two, and `skip` leaves the index out as it does any document.

The repo's lines come before the defaults, and within a table the last line that matches a file wins. A file that lines of the repo's in both
tables match goes by its [docs.words] one. In [docs.section-words] a 0 sets no limit, and what names each section is still looked for.
A glob is a path from the repo's root with no `/` or `./` before it, as ruff reads one: `*` crosses `/`, in the two tables of limits a `.md` covers `.markdown` and `.MD` too, `**/` takes no folder too, and `README.md` is the root's alone. In
`skip`, as in [lint]'s, a folder's name covers all it holds, and a name with no `/` is one at any depth.
The default `skip` is what is a record, is written elsewhere, or is a test's (what a skipped file names is named all the same): the ledger, the board, docs/history/, docs/reviews/, the skill
pointers `adopt` seeds, CHANGELOG.md, and folders named vendor, vendored, third_party, node_modules, test, tests, testdata or fixtures.

Links are checked by rumdl (https://rumdl.dev), its rules MD051 and MD057 alone and the repo's own rumdl settings left out, found on PATH.
With none, or one that fails, the report says *links not checked* and why. A reference link whose label is defined nowhere is not looked for, nor a
missing file whose link starts with `/`, nor anything a `<!-- rumdl-disable -->` or `<!-- markdownlint-disable -->` in the document turns off.
rumdl is given the skipped files too, so that a link to a heading of one is checked: one that it cannot read, a name that is not UTF-8, or more paths than a command
line holds (about 2 MB), is a run that failed.

Exit codes: 0 printed, or with --links no dead link; 1 with --links, a dead one; 2 not looked: no git repo, a setting that cannot be read, a
file that cannot be read, or with --links no rumdl or one that failed. Needs Python >= 3.11 (tomllib). Stdlib only.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from bisect import bisect_right
from collections import defaultdict
from collections.abc import Iterable
from dataclasses import asdict, dataclass, field
from itertools import accumulate
from urllib.parse import unquote

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cadence_config
from cadence_rule import fence_step
from lint import Globs, glob_regex

ROWS = 10                               # the most rows of a list
ENDINGS = (".md", ".markdown")
LINK_RULES = ("MD051", "MD057")         # rumdl's: a heading that is not there, a file that is not there

HEADING_RE = re.compile(r" {0,3}#{1,6}(?:[ \t]+(.*?))?(?:[ \t]+#+)?[ \t]*$")
UNDERLINE_RE = re.compile(r" {0,3}(?:=+|-+)[ \t]*$")          # under one line of text, a heading of the older form
NO_TEXT_RE = re.compile(r"\s*(?:$|[>|#*+-]|\d+[.)]\s)|\s{4}")   # a line that such an underline makes no heading of
BOLD_RE = re.compile(r"\*\*(?=\S)(.+?)\*\*", re.S)
NUMBER = r"\d+(?:\.\d+)*[a-z]?"
HEADING_NUMBER_RE = re.compile(rf"§?({NUMBER})(?![\w-])[.:]?\s*")
NAMED_NUMBER_RE = re.compile(rf"§\s?({NUMBER})(?!\w|\.\d)")
# A line's end, and what opens the next one of a comment or a quote; or the end of one string of a program and the start of the next.
WRAP = r"""(?:["'][ \t]*\n[ \t]*[rbuf]*["']|[ \t]*\n[ \t]*(?:#+|//+|>+)?[ \t]*)"""
NEXT_LINE = r"\n(?![ \t]*(?:\n|\Z))"                         # one with text on it: a blank line ends an italic
INLINE_CODE_RE = re.compile(rf"(?<!`)(`+)(?!`)(?:[^`\n]|{NEXT_LINE}|(?!\1(?!`))`+)+?\1(?!`)")
ITALIC = rf"\*(?![\s*])([^*\n]*(?:{NEXT_LINE}[^*\n]*){{0,6}})(?<!\s)\*(?!\*)"
STAR_RE = re.compile(rf"(?<![*\w]){ITALIC}")
UNDERSCORE_RE = re.compile(rf"(?<!\w)_(?![\s_])([^_\n]*(?:{NEXT_LINE}[^_\n]*){{0,6}})(?<!\s)_(?!\w)")
TITLED_NUMBER_RE = re.compile(rf"§({NUMBER})(?:[ \t]+|{WRAP}){ITALIC}")
MD_LINK_RE = re.compile(r"\]\(\s*(?:<([^>\n]+)>|([^()\s<>]+))|^ {0,3}\[[^\]\n]+\]:\s*(?:<([^>\n]+)>|(\S+))", re.M)
ENDING_RE = re.compile(r"\.(?:md|markdown)(?!\w)(?:#[\w%-]+)?", re.I)
AROUND_PATH = r"[\s()<>\[\]{}\"'`*|,;=]"                      # what ends a path in a text


class CannotLook(Exception):
    """What stops the run, in a line."""


@dataclass
class Section:
    path: str
    line: int                  # its first, from 1
    end: int                   # its last
    title: str
    slug: str | None           # its heading's anchor; None for one that opens in bold
    number: str | None
    words: int


@dataclass
class IndexSize:
    """How a memory index stands past what is loaded of it."""
    lines: int
    bytes: int
    passed: list[str]          # "lines", "bytes" or both
    first_past: int            # the first line that is not whole within the limits, from 1


@dataclass
class Document:
    path: str
    text: str
    limit: int                 # 0: none
    by_section: bool
    index: IndexSize | None = None   # of the memory index alone, where it is past a limit
    words: int = 0
    sections: list[Section] = field(default_factory=list)


@dataclass
class Row:
    """One line of a list. `title` is the longest part of one too long, or the section that nothing names."""
    path: str
    line: int
    kind: str                  # "document" or "section"
    words: int
    title: str | None = None
    limit: int | None = None   # the one its words are past; None where they are past none
    index: IndexSize | None = None

    def past(self) -> float:
        """How far past its limit it is, in proportion; the furthest, where it is past more than one."""
        sizes = [(self.words, self.limit)] if self.limit else []
        if self.index:
            sizes += [(self.index.lines, cadence_config.MEMORY_INDEX_LINES), (self.index.bytes, cadence_config.MEMORY_INDEX_BYTES)]
        return max((n / limit for n, limit in sizes), default=0)


@dataclass
class Dead:
    path: str
    line: int
    what: str


@dataclass
class Links:
    checked: bool
    why: str = ""              # why not, where they were not
    dead: list[Dead] = field(default_factory=list)


# ---- the text ----------------------------------------------------------------------------------------------

def plain(text: str) -> str:
    """A title on one line, its links as their words, a full stop at its end left out."""
    text = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", re.sub(WRAP, " ", text))
    return " ".join(text.split()).removesuffix(".").strip()


def bare(text: str) -> str:
    """Text to look for a title in: no marks, one case, one space between words. A colon and a table's bars are left out too, so that
    *Queue page: card* finds the row `| Queue page | **card** |`."""
    return " ".join(re.sub(r"[*`:|]", " ", re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", re.sub(WRAP, " ", text))).split()).casefold()


def slug_of(title: str, seen: dict[str, int]) -> str:
    """The anchor a forge gives a heading; the second of a name gets `-1`."""
    slug = re.sub(r"[^\w\- ]", "", title.lower()).replace(" ", "-")
    n = seen[slug]
    seen[slug] += 1
    return f"{slug}-{n}" if n else slug


def openings(lines: list[str]) -> list[tuple[int, str, bool]]:
    """(the line's index, the title, whether it is a heading) of each section."""
    out: list[tuple[int, str, bool]] = []
    fence, after = "", True             # `after`: the line before is blank or a heading, or there is none
    for i, line in enumerate(lines):
        fence, fenced = fence_step(fence, line)
        if fenced:
            after = False
        elif m := HEADING_RE.match(line):
            out.append((i, m[1] or "", True))
            after = True
        elif i and UNDERLINE_RE.match(line) and not NO_TEXT_RE.match(lines[i - 1]) and (i == 1 or not lines[i - 2].strip()):
            if out and out[-1][0] == i - 1:   # the line above had opened in bold
                out.pop()
            out.append((i - 1, lines[i - 1].strip(), True))
            after = True
        else:
            if after and line.startswith("**") and (title := bold_opening(lines, i)):
                out.append((i, title, False))
            after = not line.strip()
    return out


def bold_opening(lines: list[str], at: int) -> str | None:
    """The words in the bold that opens the paragraph at this line, or None where nothing closes it."""
    end = at
    while end < len(lines) and lines[end].strip():
        end += 1
    m = BOLD_RE.match("\n".join(lines[at:end]))
    return m[1].strip("*") if m else None


def cut(doc: Document) -> None:
    """Fill in a document's words and its sections."""
    lines = doc.text.split("\n")
    doc.words = len(doc.text.split())
    found, seen = openings(lines), defaultdict(int)
    for k, (at, title, heading) in enumerate(found):
        end = found[k + 1][0] if k + 1 < len(found) else len(lines)
        title = plain(title)
        number = HEADING_NUMBER_RE.match(title) if heading else None
        doc.sections.append(Section(doc.path, at + 1, end, title, slug_of(title, seen) if heading else None, number[1] if number else None,
                                    sum(len(line.split()) for line in lines[at:end])))


def names_of(section: Section) -> set[str]:
    """What its title in italics may be: whole or up to its first bracket or colon, with its number or without."""
    whole = {section.title}
    if section.number:
        whole.add(HEADING_NUMBER_RE.sub("", section.title, count=1))
    return {n for t in whole for n in (t, re.split(r"[(\[:]", t, maxsplit=1)[0].strip()) if n}


class Lines:
    """Which line of a text an offset is on, and whether it is in a Markdown code block or code span."""

    def __init__(self, text: str) -> None:
        self.starts = [0, *(m.end() for m in re.finditer("\n", text))]
        self.text = text
        self.fenced: list[bool] | None = None      # of each line
        self.spans: list[tuple[int, int]] = []

    def at(self, offset: int) -> int:
        return bisect_right(self.starts, offset)

    def in_code(self, offset: int) -> bool:
        if self.fenced is None:
            self.fenced, fence, prose = [], "", []
            for line in self.text.split("\n"):
                fence, fenced = fence_step(fence, line)
                self.fenced.append(fenced)
                prose.append(" " * len(line) if fenced else line)   # or a fence would open a span that takes the prose after it
            self.spans = [m.span() for m in INLINE_CODE_RE.finditer("\n".join(prose))]
        k = bisect_right(self.spans, (offset, len(self.text))) - 1
        return self.fenced[self.at(offset) - 1] or k >= 0 and offset < self.spans[k][1]


# ---- the repo ----------------------------------------------------------------------------------------------

def tracked(root: str) -> list[str]:
    """The files git tracks and the working tree has, no link and no submodule among them."""
    p = subprocess.run(["git", "-C", root, "ls-files", "-s", "-z"], capture_output=True, check=False)
    if p.returncode:
        raise CannotLook(f"git ls-files failed: {p.stderr.decode(errors='replace').strip()}")
    out: dict[str, None] = {}
    for entry in p.stdout.split(b"\0"):
        mode, _, path = entry.partition(b"\t")
        if mode.startswith(b"100"):
            out[os.fsdecode(path)] = None
    return [f for f in out if os.path.lexists(os.path.join(root, f))]


def read_bytes(root: str, path: str) -> bytes:
    try:
        with open(os.path.join(root, path), "rb") as f:
            return f.read()
    except OSError as e:
        raise CannotLook(f"{path} cannot be read: {e.strerror or e}") from None


def read(root: str, path: str) -> str | None:
    """A file's text, or None for one that is not text."""
    data = read_bytes(root, path)
    return None if b"\0" in data[:8192] else data.decode("utf-8-sig", "replace").replace("\r\n", "\n")


def index_size(data: bytes) -> IndexSize | None:
    """A memory index past what is loaded of it, or None for one within both limits. Its bytes are the file's own, as on disk."""
    lines = data.splitlines(keepends=True)
    most_lines, most_bytes = cadence_config.MEMORY_INDEX_LINES, cadence_config.MEMORY_INDEX_BYTES
    first_past = {}
    if len(lines) > most_lines:
        first_past["lines"] = most_lines + 1
    if len(data) > most_bytes:
        first_past["bytes"] = bisect_right(list(accumulate(map(len, lines))), most_bytes) + 1
    return IndexSize(len(lines), len(data), list(first_past), min(first_past.values())) if first_past else None


Table = list[tuple[re.Pattern[str], int]]


class Limits:
    """Which limit a document has, by the repo's lines and then the defaults."""

    def __init__(self, own: cadence_config.DocsSettings) -> None:
        self.words, self.section_words, self.default = (
            [(glob_regex(g), n) for g, n in lines] for lines in (own.words, own.section_words, cadence_config.DOCS_WORDS))

    @staticmethod
    def last(table: Table, path: str) -> int | None:
        as_md = os.path.splitext(path)[0] + ENDINGS[0]   # a glob for `.md` covers a document of another ending
        return next((n for glob, n in reversed(table) if glob.fullmatch(path) or glob.fullmatch(as_md)), None)

    def of(self, path: str) -> tuple[int, bool]:
        """(the limit, whether it is each section's)."""
        whole = self.last(self.words, path)
        section = self.last(self.section_words, path) if whole is None else None
        if section is not None:
            return section, True
        if whole is None:
            whole = self.last(self.default, path)
        return whole or 0, False


@dataclass
class Tree:
    root: str
    files: list[str]                    # every file git tracks: any text among them may name a document or a section
    documents: dict[str, Document]
    skip: Globs                         # what no list says anything of


def look(root: str, files: list[tuple[str, dict]]) -> Tree:
    own = cadence_config.docs_settings(files)
    skip, limits = Globs((*cadence_config.DOCS_SKIP, *own.skip), skip=True), Limits(own)
    paths = tracked(root)
    documents = {}
    for path in paths:
        if path.lower().endswith(ENDINGS) and not skip.cover(path):
            text = read(root, path)
            if text is not None:
                documents[path] = Document(path, text, *limits.of(path))
                cut(documents[path])
                if path == cadence_config.MEMORY_INDEX:
                    documents[path].index = index_size(read_bytes(root, path))
    return Tree(root, paths, documents, skip)


# ---- the lists ---------------------------------------------------------------------------------------------

def too_long(documents: Iterable[Document]) -> list[Row]:
    out = []
    for d in documents:
        if d.limit and d.by_section:
            out += [Row(s.path, s.line, "section", s.words, s.title, d.limit) for s in d.sections if s.words > d.limit]
        wordy = bool(d.limit) and not d.by_section and d.words > d.limit
        if wordy or d.index:
            longest = max(d.sections, key=lambda s: s.words, default=None)
            out.append(Row(d.path, 1, "document", d.words, longest.title if longest else None, d.limit if wordy else None, d.index))
    return sorted(out, key=lambda r: (-r.past(), r.path, r.line))


class Names:
    """What the repo's text names: documents by path, and sections by link, number and title; and the dead `§<n> *<title>*`."""

    def __init__(self, tree: Tree) -> None:
        self.documents = tree.documents
        self.named_documents: set[str] = set()
        self.named: set[tuple[str, int]] = set()      # (path, first line) of a section
        self.dead: list[Dead] = []
        self.by_number: dict[str, list[Section]] = defaultdict(list)
        self.by_title: dict[str, list[Section]] = defaultdict(list)
        self.by_slug: dict[tuple[str, str], Section] = {}
        self.bare: dict[str, str] = {}
        self.skip = tree.skip
        self.spaced = [p for p in tree.documents if re.search(AROUND_PATH, p)]   # a path that a text does not show the ends of
        for s in (s for d in tree.documents.values() if d.by_section for s in d.sections):
            if s.number:
                self.by_number[s.number].append(s)
            for name in names_of(s):
                self.by_title[name].append(s)
            if s.slug is not None:
                self.by_slug[(s.path, s.slug)] = s
        for path in tree.files:
            held = tree.documents.get(path)
            text = held.text if held else read(tree.root, path)
            if text is not None:
                self.read(path, text)

    def name(self, sections: Iterable[Section], path: str, line: int) -> None:
        """Each of these is named at this place, unless the place is in it."""
        self.named.update((s.path, s.line) for s in sections if s.path != path or not s.line <= line <= s.end)

    def read(self, path: str, text: str) -> None:
        lines = Lines(text)
        self.paths(path, text, lines)
        if "§" in text:
            for m in NAMED_NUMBER_RE.finditer(text):
                self.name(self.by_number.get(m[1], ()), path, lines.at(m.start()))
            if not self.skip.cover(path):
                self.titled_numbers(path, text, lines)
        for italic in (STAR_RE, UNDERSCORE_RE):
            for m in italic.finditer(text):
                self.name(self.by_title.get(plain(m[1]), ()), path, lines.at(m.start()))

    def paths(self, path: str, text: str, lines: Lines) -> None:
        """The links and the paths in a text."""
        for p in self.spaced:
            if p != path and p in text:
                self.named_documents.add(p)
        for m in ENDING_RE.finditer(text):
            before = re.split(AROUND_PATH, text[max(0, m.start() - 300):m.start()])[-1]
            self.follow(before + m[0], path, lines.at(m.start()))
        if path in self.documents:
            for m in MD_LINK_RE.finditer(text):
                self.follow(next(g for g in m.groups() if g), path, lines.at(m.start()))

    def follow(self, target: str, path: str, line: int) -> None:
        """What a link or a path in the text leads to: from the file's folder, from the root, or after an address of its own."""
        file, _, anchor = target.partition("#")
        file, anchor = unquote(file).partition("?")[0], unquote(anchor)
        if not file:
            hits = {path}
        else:
            near = os.path.normpath(os.path.join(os.path.dirname(path), file))
            hits = {p for p in (near, os.path.normpath(file.lstrip("/"))) if p in self.documents}
            if not hits and re.match(r"[a-z]+://|[/~$]", file):
                parts = file.split("/")
                hits = set([p for i in range(1, len(parts)) if (p := "/".join(parts[i:])) in self.documents and "/" in p][:1])
        self.named_documents.update(hits - {path})
        self.name([s for p in hits if anchor and (s := self.by_slug.get((p, anchor)))], path, line)

    def titled_numbers(self, path: str, text: str, lines: Lines) -> None:
        """Each `§<n> *<title>*` whose title the document with that section does not hold."""
        for m in TITLED_NUMBER_RE.finditer(text):
            homes = sorted({s.path for s in self.by_number.get(m[1], ())})
            if not homes or path in self.documents and lines.in_code(m.start()):
                continue
            title = bare(plain(m[2]).rstrip("….").rstrip())
            if title and not any(title in self.held(home) for home in homes):
                self.dead.append(Dead(path, lines.at(m.start()), f"§{m[1]} *{plain(m[2])}*: no such title in {' or '.join(homes)}"))

    def held(self, path: str) -> str:
        """A document's text to look for a title in, without the `§<n> *<title>*` in it, which would each find itself."""
        if path not in self.bare:
            self.bare[path] = bare(TITLED_NUMBER_RE.sub(" ", self.documents[path].text))
        return self.bare[path]

    def nowhere(self) -> list[Row]:
        """The documents, then the sections, the longest first."""
        documents = [Row(d.path, 1, "document", d.words) for d in self.documents.values() if d.path not in self.named_documents]
        sections = [Row(s.path, s.line, "section", s.words, s.title) for d in self.documents.values() if d.by_section
                    for s in d.sections if (s.path, s.line) not in self.named]
        return [r for rows in (documents, sections) for r in sorted(rows, key=lambda r: (-r.words, r.path, r.line))]


def check_links(tree: Tree) -> Links:
    """Every dead link in the documents, by rumdl. It is given every Markdown file in one run, the skipped ones too: it knows the headings
    of those it is given, and passes over a link to a heading of any other."""
    if not tree.documents:
        return Links(True)
    exe = shutil.which("rumdl")
    if not exe:
        return Links(False, "rumdl is not on PATH; install it (https://rumdl.dev), pinned as the repo pins its other tools")
    cmd = [exe, "check", "--isolated", "--no-cache", "--no-exclude", "--enable", ",".join(LINK_RULES), "--output-format", "json", "--",
           *(f for f in tree.files if f.lower().endswith(ENDINGS))]
    try:
        p = subprocess.run(cmd, cwd=tree.root, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=300, check=False)
        if p.returncode not in (0, 1):
            raise ValueError(f"exit {p.returncode}: {p.stderr.strip()[:300]}")
        rows = json.loads(p.stdout)
        if bool(rows) != bool(p.returncode):
            raise ValueError(f"exit {p.returncode} with {len(rows)} findings")
        dead = [Dead(r["file"], r["line"], r["message"]) for r in rows if r["file"] in tree.documents]
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError) as e:
        return Links(False, f"rumdl failed: {e}")
    return Links(True, dead=sorted(dead, key=lambda d: (d.path, d.line)))


# ---- what is printed ---------------------------------------------------------------------------------------

def shown_index(size: IndexSize) -> str:
    limits = {"lines": cadence_config.MEMORY_INDEX_LINES, "bytes": cadence_config.MEMORY_INDEX_BYTES}
    passed = " and ".join(f"{limits[unit]:,} {unit}" for unit in size.passed)
    return (f"{size.lines:,} line{'' if size.lines == 1 else 's'} and {size.bytes:,} bytes, limit {passed}; "
            f"line {size.first_past:,} is the first past it")


def shown(row: Row) -> str:
    if row.index and row.limit is None:
        return f"  {row.path} — {shown_index(row.index)}"
    size = f"{row.words:,} word{'' if row.words == 1 else 's'}" + (f", limit {row.limit:,}" if row.limit else "")
    if row.kind == "section":
        return f"  {row.path}:{row.line} — {size}: section \"{row.title}\""
    longest = "" if row.limit is None else f"; longest part \"{row.title}\"" if row.title is not None else "; it has no parts"
    return f"  {row.path} — {size}{longest}" + (f"; {shown_index(row.index)}" if row.index else "")


def counted(rows: list[Row]) -> str:
    """How many documents and sections, in words."""
    kinds = [(sum(r.kind == k for r in rows), k) for k in ("document", "section")]
    return " and ".join(f"{n:,} {k}{'' if n == 1 else 's'}" for n, k in kinds if n) or "none"


def some(rows: list[Row]) -> list[Row]:
    """At most ROWS of them; of a list with both kinds, half for each where both have as many."""
    documents, sections = ([r for r in rows if r.kind == k] for k in ("document", "section"))
    first = max(ROWS - len(sections), ROWS // 2)
    return documents[:first] + sections[:ROWS - len(documents[:first])]


def some_long(long: list[Row]) -> list[Row]:
    """The first ROWS of them; a memory index further down takes the last place, since nothing else says that the rest of it is not loaded."""
    return long[:ROWS] if any(r.index for r in long[:ROWS]) else [*long[:ROWS - 1], *([r for r in long[ROWS - 1:] if r.index] or long[ROWS - 1:ROWS])]


def report(long: list[Row], nowhere: list[Row], dead: list[Dead], links: Links) -> str:
    out = [f"Too long: {counted(long)}", *map(shown, some_long(long)),
           f"Named nowhere: {counted(nowhere)}", *map(shown, some(nowhere)),
           f"Dead references: {len(dead) or 'none'}", *(f"  {d.path}:{d.line}: {d.what}" for d in dead[:ROWS])]
    if not links.checked:
        out.append(f"  links not checked: {links.why}")
    return "\n".join(out)


def links_alone(links: Links, count: int, as_json: bool) -> int:
    if as_json:
        print(json.dumps({"schema": 1, "documents": count, "links": asdict(links)}, indent=1))
    elif links.checked:
        for d in links.dead:
            print(f"{d.path}:{d.line}: {d.what}")
        print(f"doc_check: {len(links.dead) or 'no'} dead link{'' if len(links.dead) == 1 else 's'} in {count:,} document{'' if count == 1 else 's'}")
    if not links.checked:
        print(f"doc_check: links not checked: {links.why}", file=sys.stderr)
        return 2
    return 1 if links.dead else 0


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--links", action="store_true", help="check the links alone: exit 1 on a dead one, 2 where it could not look")
    ap.add_argument("--json", action="store_true", help="one object, for a program")
    ap.add_argument("--repo", default=".", help="the repo to read (default: the current directory's)")
    a = ap.parse_args(argv)
    try:
        root = cadence_config.repo_root(a.repo)
        if root is None:
            raise CannotLook(f"{a.repo} is in no git repository")
        tree = look(root, cadence_config.sources(root))
        links = check_links(tree)
        if a.links:
            return links_alone(links, len(tree.documents), a.json)
        names = Names(tree)
    except (CannotLook, cadence_config.ConfigError) as e:
        print(f"doc_check: {e}", file=sys.stderr)
        return 2
    long, nowhere = too_long(tree.documents.values()), names.nowhere()
    dead = sorted([*links.dead, *names.dead], key=lambda d: (d.path, d.line))
    if a.json:
        print(json.dumps({"schema": 1, "documents": len(tree.documents), "too_long": [asdict(r) for r in long],
                          "named_nowhere": [asdict(r) for r in nowhere], "dead": [asdict(d) for d in dead],
                          "links": {"checked": links.checked, "why": links.why}}, indent=1))
    else:
        print(report(long, nowhere, dead, links))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
