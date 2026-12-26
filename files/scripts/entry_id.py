#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/entry_id.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""The form of a ledger entry's id, known here and in no other script (TD-358, cadence.md §2.2).

An id is ``<PREFIX>-<n>``: ``TD-042``, or ``SL-042`` in a repo whose ledger's README names it with a ``Prefix: SL``
line. The form is ledgerboard's (SPEC *An entry's id*); this module holds the readers the other scripts need over it,
each with the edges it has always had for ``TD-n``. ``tests/test_entry_id.sh`` fails on an id pattern anywhere else.

- **Ids are compared by number**, never as text: ``TD-4`` finds ``SL-004``. An id is written as its entry's heading
  spells it (``spelled()``).
- **Where only an id can stand** (a file's name, Blocked by, ``<repo>#<id>``) it is read by its shape, ``ID``.
- **In prose** (a title, a body, a pull request) a bare id is read only with ``TD`` or a prefix of the text's own ledger,
  so ``UTF-8`` is a word, and so is another repo's ``LB-4`` with no repo before it.
- **Typed** as an argument it takes any case, and a prefix the ledger never had is refused (``typed()``).

``TD-n`` in a help text or a document means an entry's id, whatever its prefix. Stdlib only.
"""

from __future__ import annotations

import functools
import re
import sys
from collections.abc import Callable, Collection, Iterable
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ledgerboard as LB  # sibling SYNC package: the ledger's format, the id's among it

TD = LB.TD_PREFIX
ID = LB.ID_SHAPE   # a fragment: an id by its shape, whatever its prefix
FILE_RE = LB.ENTRY_FILE_RE   # `<id>.md`, the number captured
TYPED_RE = re.compile(rf"(?:(?P<name>{LB.PREFIX_SHAPE})-)?(?P<n>\d{{1,18}})", re.IGNORECASE | re.ASCII)
README, V1 = f"docs/ledger/{LB.LEDGER_README}", LB.LEDGER_V1_PATH   # the files a `Prefix:` line may stand in


def names(ledger: str | None) -> tuple[str, ...]:
    """A ledger's prefixes, the current one first and ``TD`` last; ``("TD",)`` with no ``Prefix:`` line."""
    return LB.prefixes(ledger or "")


def names_in(read: Callable[[str], str | None]) -> tuple[str, ...]:
    """The prefixes of the repo whose files ``read`` gives by their path from its top."""
    return names(read(README) or read(V1))


def names_on_disk(root: Path) -> tuple[str, ...]:
    """The prefixes of the repo checked out at ``root``."""
    def read(path: str) -> str | None:
        try:
            return (root / path).read_text(encoding="utf-8", errors="replace")
        except OSError:
            return None
    return names_in(read)


def here() -> tuple[str, ...]:
    """The prefixes of ledgerboard's open ``prefixed()`` scope, for a reader handed no ledger: ``TD`` last."""
    return (*sorted(LB._NAMES.get() - {TD}), TD)


def speak(listed: Iterable[str]) -> None:
    """Open ledgerboard's ``prefixed()`` scope for the rest of the scope the caller is in: a command, once it has found
    its ledger. Its ``main()`` holds ``LB.prefixed(())``, so that nothing outlives the run."""
    LB._NAMES.set(LB._NAMES.get() | frozenset(listed))


def prefix(tid: str) -> str:
    return LB._prefix_of(tid)


def number(tid: str) -> int:
    return LB._num(tid)


def spell(n: int, name: str = TD) -> str:
    """§2.2's width: three digits, more past 999."""
    return f"{name}-{n:03d}"


def spelled(*texts: str | None) -> dict[int, str]:
    """Each entry's id by its number, as its heading in ``texts`` spells it, at §2.2's width; the first text wins."""
    out: dict[int, str] = {}
    for text in texts:
        for m in LB.HEADING_RE.finditer(LB.COMMENT_RE.sub("", text or "")):
            out.setdefault(int(m.group(2)), spell(int(m.group(2)), prefix(m.group(1))))
    return out


def unlisted(tid: str, listed: Collection[str]) -> str:
    """Why ``tid`` is no id of the ledger with the prefixes ``listed``, or ""."""
    return "" if prefix(tid) in listed else LB._no_prefix(tid, tuple(listed))


def shaped(value: str, bare: bool = False) -> str | None:
    """A typed id in capitals, or None when it is not of an id's shape: said before any ledger is read. ``bare``: a
    number alone is one too, ``TD``'s, which finds an entry of any prefix."""
    m = TYPED_RE.fullmatch(value.strip())
    if not m or not (m["name"] or bare) or not int(m["n"]):
        return None
    return f"{(m['name'] or TD).upper()}-{m['n']}"


def not_an_id(value: str) -> str:
    """What is said of a typed ``value`` that ``shaped()`` refuses."""
    zero = ", n from 1" if TYPED_RE.fullmatch(value.strip()) and value.strip().strip("0")[-1:] == "-" else ""
    return f"an entry's id is TD-n{zero}, not {value!r}"


def typed(value: str, listed: Collection[str], held: dict[int, str] | None = None) -> str:
    """A typed id of the ledger with the prefixes ``listed``: in capitals, and spelled as the entry ``held`` has under
    its number where that has another prefix. ValueError, saying why, for a prefix the ledger never had or no id at all."""
    tid = shaped(value)
    if tid is None:
        raise ValueError(not_an_id(value))
    if why := unlisted(tid, listed):
        raise ValueError(why)
    mine = (held or {}).get(number(tid))
    return mine if mine and prefix(mine) != prefix(tid) else tid


def bare(listed: Iterable[str]) -> str:
    """A fragment: a bare id with a prefix ``listed``."""
    return rf"(?:{_any_of(listed)})-\d+"


def _any_of(listed: Iterable[str]) -> str:
    return "|".join(re.escape(x) for x in sorted(set(listed), key=lambda x: (-len(x), x)))


@functools.lru_cache(maxsize=64)
def _prose(listed: tuple[str, ...]) -> re.Pattern[str]:
    return re.compile(rf"(?<![\w#/.-])(?:(?P<repo>[\w.-]+(?:/[\w.-]+)?)#(?={ID})|(?=(?:{_any_of(listed)})-\d))"
                      rf"(?P<name>{LB.PREFIX_SHAPE})-(?P<n>\d+)\b")


def prose(listed: Iterable[str]) -> re.Pattern[str]:
    """An id in an entry's words: a bare one with a prefix ``listed``, or ``<repo>#<id>`` by its shape. Never the tail
    of a path or a longer word. Groups ``repo``, ``name``, ``n``."""
    return _prose(tuple(listed))


@functools.lru_cache(maxsize=64)
def _word(listed: tuple[str, ...]) -> re.Pattern[str]:
    return re.compile(rf"\b(?P<name>{_any_of(listed)})-0*(?P<n>\d+)\b")


def word(listed: Iterable[str]) -> re.Pattern[str]:
    """A bare id standing as a word, its number without padding: a pull request's title. Groups ``name``, ``n``."""
    return _word(tuple(listed))


def anchor(listed: Iterable[str]) -> re.Pattern[str]:
    """An entry heading's GitHub slug: ``## TD-21: x`` is ``td-21-x``. Group ``n``."""
    return re.compile(rf"(?:{_any_of(listed)})-0*(?P<n>\d+)(?:-|$)", re.IGNORECASE)


def grep(tid: str, listed: Iterable[str], repo: str | None = None) -> str:
    """An extended regex (``git grep -E``) for ``tid`` in prose, at any width and with any prefix ``listed``, or for
    ``<repo>#`` it."""
    before = f"{re.escape(repo)}#" if repo else "(^|[^A-Za-z0-9_#/.-])"
    alt = _any_of(listed)
    return rf"{before}{f'({alt})' if '|' in alt else alt}-0*{number(tid)}([^0-9]|$)"


def file_names(n: int, listed: Iterable[str]) -> list[str]:
    """The names a file named for entry ``n`` may have, padded before not: ``TD-004.md``, ``TD-4.md``."""
    return list(dict.fromkeys(f"{x}.md" for name in listed for x in (spell(n, name), f"{name}-{n}")))


def file_re(directory: str, n: int, listed: Iterable[str]) -> re.Pattern[str]:
    """The path of entry ``n``'s file directly in ``directory``, at any width."""
    return re.compile(rf"{re.escape(directory.rstrip('/'))}/(?:{_any_of(listed)})-0*{n}\.md")


def named_in(n: int, listed: Iterable[str]) -> re.Pattern[str]:
    """Entry ``n`` named in a pull request's words: ``TD`` in any case and with no hyphen too, as people write it; any
    other prefix in capitals with its hyphen. Never after ``#``, since ``<repo>#TD-n`` is another repo's (§2.2)."""
    own = [x for x in listed if x != TD]
    more = rf"|(?:{_any_of(own)})-0*{n}" if own else ""
    return re.compile(rf"(?<![A-Za-z0-9#])(?:(?i:{TD})-?0*{n}{more})(?!\d)")


def on_branch(ref: str, n: int, listed: Iterable[str]) -> tuple[bool, set[str]]:
    """(whether the branch ``ref`` names entry ``n`` as ``TD``, hyphen or none; the other prefixes ``listed`` that name it
    there). A prefix of the second counts only where a ledger holds the entry so spelled, which the caller looks up:
    ``fix-me-2`` names entry 2 only where there is a ``ME-002``."""
    def at(name: str, hyphen: str) -> bool:
        return re.search(rf"(?i)(?<![A-Za-z0-9#]){name}{hyphen}0*{n}(?!\d)", ref) is not None
    return at(TD, "-?"), {x for x in listed if x != TD and at(re.escape(x), "-")}
