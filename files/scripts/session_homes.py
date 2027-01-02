#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/session_homes.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""The folders a machine's past sessions are looked for in (TD-512, cadence.md §9.20;
docs/plans/2026-12-30-a-list-of-login-folders-for-past-sessions.md in agent-cadence).

A coding tool keeps its sessions in a home, a folder it finds from a variable or by its default, and a second
login is a second home. survey() gives one tool's homes, each once: the default, the one its variable names, those
in tool-homes.json, and the ones read beside these (~/.claude-*, the `grok-homes` setting, a running Grok Build's
own). With them it says where each was named, which can be read, and why the answer may be short.

tool-homes.json is a launcher's list of every login's folder, beside the machine's cadence.toml; listing() is its
one reader, and cadence.md §9.20 its format's home.

Running sessions are found from their processes, which agent_sessions.py reads (TD-493), so it passes in the
homes of the running Grok Builds. What is inside a session folder is its business too.

Stdlib only; imported by agent_sessions.py beside it.
"""

import glob
import json
import os
import stat
from collections.abc import Iterable
from dataclasses import dataclass, field
from pathlib import Path

import cadence_config as C

FILE_NAME = "tool-homes.json"
FORMAT = 1   # the highest this reader knows; raised only when an old reader would read the file wrongly

VARIABLE = {"claude": "CLAUDE_CONFIG_DIR", "codex": "CODEX_HOME", "gemini": "GEMINI_CLI_HOME", "grok": "GROK_HOME"}
# what the variable stands at when unset, under ~: GEMINI_CLI_HOME names the parent of Gemini CLI's home
DEFAULT_FOLDER = {"claude": ".claude", "codex": ".codex", "gemini": "", "grok": ".grok"}
SESSIONS = {"claude": "projects", "codex": "sessions", "gemini": "tmp", "grok": "sessions"}   # the session folder in a home

# where a home was named, beside its tool's variable
DEFAULT, LISTED, PATTERN, SETTING, RUNNING = "the default", FILE_NAME, "~/.claude-*", "grok-homes", "a running Grok Build"


def read_json(text: str) -> object:
    """A tool's JSON, as json.loads reads it, with one error for all that does not read: ValueError. json.loads gives that
    for no JSON and for a whole number of more digits than Python reads (TD-540), but RecursionError, which no reader
    here looks for, for a value nested too deep (TD-544)."""
    try:
        return json.loads(text)
    except RecursionError as e:
        raise ValueError("nested too deep to read") from e


def maybe_dir(p: Path) -> bool:
    """Whether p is a directory, or cannot be asked (then unreadable() names it): never a plain file, never nothing."""
    try:
        return stat.S_ISDIR(os.stat(p).st_mode)
    except (FileNotFoundError, NotADirectoryError):
        return False
    except OSError:
        return True


def _gone(p: "Path | str") -> bool:
    """Whether nothing is at p, a link to nothing not counted. Not os.path.lexists(), which says so too of what it may not ask
    about, as in a directory that can be listed and not searched."""
    try:
        os.lstat(p)
    except (FileNotFoundError, NotADirectoryError):
        return True
    except OSError:
        return False
    return False


def unreadable(d: Path) -> "str | None":
    """Why directory d cannot be read, or None. os.listdir, not is_dir(): is_dir() only needs
    the PARENT searchable, and pathlib's glob() swallows a PermissionError and yields nothing
    — chmod 000 on a populated registry read as empty and reaped a live worktree in review."""
    try:
        os.listdir(d)
    except FileNotFoundError:
        return f"no {d}"
    except OSError as e:
        return f"{d} unreadable ({e.strerror or e})"
    return None


def home_in(tool: str, folder: "Path | str") -> Path:
    """The home a folder stands for: the folder that the tool's variable would name, and for Gemini CLI the .gemini in it."""
    return Path(folder, ".gemini") if tool == "gemini" else Path(folder)


def default_folder(tool: str) -> Path:
    return Path.home() / DEFAULT_FOLDER[tool]


# ----------------------------------------------------------------------------------------
# tool-homes.json
# ----------------------------------------------------------------------------------------

@dataclass
class Listing:
    """What the file says: `folders` are (tool, folder) for our tools and `unknown` for any other, and `faults` are
    (the tool it hides a home of, or None for every tool; the words)."""
    path: str
    state: str = "not there"   # or "there", or "cannot be opened", where it may not be there at all
    by: str = ""
    folders: list[tuple[str, str]] = field(default_factory=list)
    unknown: list[tuple[str, object]] = field(default_factory=list)
    faults: "list[tuple[str | None, str]]" = field(default_factory=list)

    def name(self) -> str:
        return f"{self.path} (written by {self.by})" if self.by else self.path

    def faults_of(self, tool: str) -> list[str]:
        """The faults that hide a home of the tool's, or could."""
        return [words for of, words in self.faults if of in (None, tool)]


def listing_path() -> str:
    return os.path.join(os.path.dirname(C.machine_path()), FILE_NAME)


def _clip(value: object, n: int = 80) -> str:
    """A value from the file, on one line and not long, for a message: what cannot be printed is a ?."""
    text = " ".join(str(value).split()).encode("utf-8", "replace").decode("utf-8")
    return text if len(text) <= n else text[:n - 1] + "…"


def _whole_path(folder: object) -> bool:
    """Whether it is an absolute path that the disk can be asked about: no NUL, and no half of a surrogate pair."""
    try:
        return isinstance(folder, str) and folder.startswith("/") and b"\0" not in os.fsencode(folder)
    except UnicodeEncodeError:
        return False


def _top_fault(data: object) -> "str | None":
    """Why none of the file's entries can be read, or None."""
    if not isinstance(data, dict):
        return "is not a JSON object"
    form = data.get("format")
    if not isinstance(form, int) or isinstance(form, bool) or form < 1:
        return "has no `format` that is a whole number of 1 or more"
    if form > FORMAT:
        return (f"is of format {_clip(form)}, and this agent-cadence reads up to {FORMAT}: the file is right and the reader old, "
                "so move this repo's pin (agent-cadence bump)")
    if not isinstance(data.get("written_by"), str):
        return "has no `written_by` that is a string"
    return None if isinstance(data.get("homes"), list) else "has no `homes` that is an array"


def _take_entry(out: Listing, i: int, entry: object) -> None:
    tool = entry.get("tool") if isinstance(entry, dict) else None
    if not isinstance(entry, dict) or not isinstance(tool, str):
        out.faults.append((None, f"{out.name()}: entry {i} names no tool ({_clip(entry)})"))
    elif tool not in VARIABLE:   # a launcher may know a tool that this version does not
        out.unknown.append((tool, entry.get("folder")))
    elif not isinstance(folder := entry.get("folder"), str) or not _whole_path(folder):
        out.faults.append((tool, f"{out.name()}: entry {i}, of {tool}, has no absolute path for its `folder` ({_clip(entry)})"))
    else:
        out.folders.append((tool, folder))


def listing() -> Listing:
    """tool-homes.json as it stands. No file says nothing; one that cannot be read, or an entry that cannot, is a fault."""
    out = Listing(listing_path())
    if _gone(out.path):
        return out
    out.state = "cannot be opened"
    try:
        if not stat.S_ISREG(os.stat(out.path).st_mode):   # never opened: a pipe would be waited on
            raise OSError("it is no file")
        text = Path(out.path).read_bytes()
        out.state = "there"
        data = read_json(text.decode("utf-8"))
    except OSError as e:
        out.faults.append((None, f"{out.path} cannot be opened ({e.strerror or e})"))
        return out
    except ValueError as e:
        out.faults.append((None, f"{out.path} is not JSON ({_clip(e)})"))
        return out
    if isinstance(data, dict) and isinstance(data.get("written_by"), str):
        out.by = _clip(data["written_by"], 40)
    fault = _top_fault(data)
    if fault or not isinstance(data, dict):
        out.faults.append((None, f"{out.name()} {fault}"))
        return out
    for i, entry in enumerate(data["homes"], 1):
        _take_entry(out, i, entry)
    return out


# ----------------------------------------------------------------------------------------
# The homes of one tool
# ----------------------------------------------------------------------------------------

@dataclass
class Home:
    """One home: `named` is where, in order, each with the home as it was written there. `state` is how it was found:
    "read", "empty" (no session ran there), "not there", or why it cannot be read."""
    tool: str
    path: Path
    named: dict[str, Path]
    state: str = "not asked"
    has_store: bool = False

    @property
    def store(self) -> Path:
        """Its session folder."""
        return self.path / SESSIONS[self.tool]


@dataclass
class Why:
    """Why the answer for a tool's past sessions may be short. `absent`: there is nothing of it to read, which for a tool
    nobody listed is no fault."""
    text: str
    absent: bool = False


@dataclass
class Homes:
    """One tool's homes. `read` are those whose session folder can be listed, a folder two homes share once."""
    tool: str
    file: Listing
    homes: list[Home] = field(default_factory=list)
    read: list[Home] = field(default_factory=list)
    why: list[Why] = field(default_factory=list)
    asked_for: bool = False   # a variable, the file or a setting names a home, there or not

    def add(self, where: str, home: Path) -> None:
        """Take in a home: one that another name has brought in already, by a link too, gets this name beside it."""
        self.asked_for = self.asked_for or where in (VARIABLE[self.tool], LISTED)
        real = os.path.realpath(home)
        for h in self.homes:
            if os.path.realpath(h.path) == real:
                h.named.setdefault(where, home)
                return
        self.homes.append(Home(self.tool, home, {where: home}))

    def installed(self) -> bool:
        """Whether the tool is on this machine, as far as its homes say; asked once they have been looked at."""
        return self.asked_for or any(h.state != "not there" for h in self.homes)


def variable_folder(tool: str) -> "str | None":
    """The folder the tool's variable names in this process, None where it is unset or relative: a relative one is another
    folder in every directory."""
    value = os.environ.get(VARIABLE[tool])
    return value if value and os.path.isabs(value) else None


def grok_setting() -> "tuple[list[Path], list[str], bool]":
    """The homes the machine's `grok-homes` setting names (TD-301), why the list may be short, and whether it names any: the
    setting cannot be read, or an entry names no directory (a profile moved, a glob matching nothing). An entry is a path
    first, else a glob, of which only directories count."""
    try:
        entries, _ = C.resolve("grok-homes", C.sources(None))
    except (C.ConfigError, ValueError, OSError, RecursionError) as e:   # an unreadable file, one nested too deep, or a value of the wrong type
        return [], [f"the grok-homes setting could not be read ({e})"], False
    out: list[Path] = []
    why: list[str] = []
    named = entries if isinstance(entries, list) else []   # unset: none
    for entry in named:
        path = os.path.expanduser(entry)
        found = [path] if os.path.exists(path) else sorted(p for p in glob.glob(path) if os.path.isdir(p))
        if not found:
            why.append(f"grok-homes names {entry}, and no directory is there")
        out += [Path(os.path.normpath(p)) for p in found]
    return out, why, bool(named)


def _add_setting(out: Homes) -> None:
    homes, why, asked = grok_setting()
    out.asked_for = out.asked_for or asked
    out.why += [Why(w) for w in why]
    for p in homes:
        out.add(SETTING, p)


def named(tool: str, running: Iterable[Path] = ()) -> Homes:
    """The tool's homes, each once, as they are named and with none looked at yet; in `why`, what keeps the list itself short."""
    file = listing()
    out = Homes(tool, file, why=[Why(w) for w in file.faults_of(tool)])
    out.add(DEFAULT, home_in(tool, default_folder(tool)))
    var = VARIABLE[tool]
    folder, value = variable_folder(tool), os.environ.get(var)
    if folder:
        out.add(var, home_in(tool, folder))
    elif value:
        out.asked_for = True
        out.why.append(Why(f"{var} is a relative path ({value})"))
    for of, listed in file.folders:
        if of == tool:
            out.add(LISTED, home_in(tool, listed))
    if tool == "claude":
        for p in filter(maybe_dir, sorted(Path.home().glob(".claude-*"))):
            out.add(PATTERN, p)
    if tool == "grok":
        _add_setting(out)
    for p in running:
        out.add(RUNNING, p)
    return out


def _look(h: Home) -> "str | None":
    """Look at a home: its state and whether it has a session folder; why it cannot be read, or None."""
    try:
        inside = os.listdir(h.store)
    except OSError:
        pass
    else:
        h.has_store, h.state = True, "read" if inside else "empty"
        return None
    bad = unreadable(h.path)
    if bad == f"no {h.path}":
        h.state = "not there"
        return None
    if not bad and _gone(h.store):   # a link to nothing is there, and cannot be read
        h.state = "empty"
        return None
    h.has_store = not bad
    h.state = bad or unreadable(h.store) or "changed while it was read"
    return h.state


def _missing(h: Home, file: Listing) -> "str | None":
    """Why a home that is not there is no small thing: its tool's variable or the file names it. Any other may be gone."""
    var = VARIABLE[h.tool]
    by = [who for where, who in ((var, f"{var} names"), (LISTED, f"{file.name()} lists")) if where in h.named]
    return f"no {h.named.get(LISTED) or h.path}, which {' and '.join(by)}" if by else None


def _bare_default(h: Home, homes: Homes) -> bool:
    """Whether ~/.claude is there without its projects/, and nothing says that this is as it should be: a container's logins
    are all elsewhere, and its launcher lists them and not ~/.claude."""
    if h.tool != "claude" or DEFAULT not in h.named or h.state != "empty" or h.has_store:
        return False
    return LISTED in h.named or not any(o.has_store and LISTED in o.named for o in homes.homes)


def survey(tool: str, running: Iterable[Path] = ()) -> Homes:
    """named(), with each home looked at: which can be read, and every reason the answer may be short (the plan's section 3)."""
    out = named(tool, running)
    told = False   # whether a home has said itself why there is nothing to read
    stores: set[str] = set()
    bad = {id(h): _look(h) for h in out.homes}
    for h in out.homes:
        if why := bad[id(h)] or (_missing(h, out.file) if h.state == "not there" else None):
            out.why.append(Why(why))
            told = True
        elif _bare_default(h, out):
            out.why.append(Why(f"no {h.store}", absent=True))
            told = True
        elif h.has_store and (real := os.path.realpath(h.store)) not in stores:
            stores.add(real)
            out.read.append(h)
    if not told:
        there = [h for h in out.homes if h.state != "not there"]
        if not there:
            out.why.append(Why(f"no {out.homes[0].path}", absent=True))
        elif tool in ("claude", "gemini") and not any(h.has_store for h in there):   # the other two make theirs on first use
            out.why.append(Why(f"no {there[0].store}", absent=True))
    return out
