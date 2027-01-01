#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/agent_sessions.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""The session adapter (TD-100): what the safety nets know about agent sessions, read
through one module with a backend per tool (docs/plans/2026-10-12-session-introspection-adapter.md
in agent-cadence).

The nets — the anchor guard (check_anchor.py), the reaper's idle gate (reap_worktrees.sh),
the session index (list_sessions.py) and the sweep row (nudge_user_attention.py) — ask
here, never a tool's files directly. Every answer says what it saw AND which tools it could
not look at (`Seen.blind`): a tool whose state is absent or unreadable is "cannot see",
never "nobody here" — for a detector an empty disk is not evidence (cadence.md §7).

Who is running comes from the processes (TD-493, docs/plans/2026-12-30-running-sessions-from-their-worktrees.md
in agent-cadence): one look at /proc says which process works in which directory. The reaper asks
working(), where any process counts; the anchor guard and the session index ask live(), where a coding
tool's sessions do. A login's own folder is read for what a process does not show.

Which tools: every backend is asked, and the `agents` setting (cadence_config.py, default "claude")
names the ones that MUST be seen — a listed tool with no backend goes into `blind`, and so does one
whose past sessions' home is not there, for the questions about those.

Backends: claude (its processes, with the live registry sessions/*.json for their ids, and the
transcripts under projects/<munged path>/, in each home claude_homes() names — ~/.claude,
$CLAUDE_CONFIG_DIR and every ~/.claude-*, a login's own folder — both undocumented Claude Code
internals; TD-050's canary watches the registry); gemini (TD-109: ~/.gemini's projects.json and its
tmp/<slug>/chats/*.jsonl, liveness from /proc — Gemini CLI keeps no live registry); codex
(TD-102: the rollouts under ${CODEX_HOME:-~/.codex}/sessions/, found by the cwd their first
record names, liveness from /proc — the process holds its rollout open, which names it); grok
(TD-252: the session directories under ${GROK_HOME:-~/.grok}/sessions/, each home the machine's
`grok-homes` setting names (TD-301) and each running grok's own home, grouped by the cwd their
group's name encodes, liveness from /proc and a live id from the home's active_sessions.json,
TD-278).

Stdlib only; imported by the scripts beside it.
"""

import json
import os
import re
import shlex
import stat
import subprocess
import sys
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Iterator
    from datetime import date, datetime

BACKENDS = ("claude", "codex", "gemini", "grok")


@dataclass
class Seen:
    """What a query found (`items`) and, one line per tool, what it could not look at."""
    items: list = field(default_factory=list)
    blind: list = field(default_factory=list)


def read_json(text: str) -> object:
    """A tool's JSON, as json.loads reads it, with one error for all that does not read: ValueError. json.loads gives that
    for no JSON and for a whole number of more digits than Python reads (TD-540), but RecursionError, which no reader
    here looks for, for a value nested too deep (TD-544)."""
    try:
        return json.loads(text)
    except RecursionError as e:
        raise ValueError("nested too deep to read") from e


def cannot_see(seen: Seen) -> str:
    """The one line a net prints in place of "clean" when its answer is partial."""
    return "cannot see " + "; ".join(seen.blind)


def wanted(repo: "Path | str | None" = None) -> list[str]:
    """The tools the `agents` setting says must be seen (default ["claude"]). When the
    settings cannot be read, CADENCE_AGENTS still counts, and the answer carries a "!"
    entry naming the problem — every query turns it into a blind line, since the file
    may have listed a tool the nets now cannot know to look for."""
    raw, extra = "claude", []
    try:
        here = str(Path(__file__).resolve().parent)
        if here not in sys.path:
            sys.path.insert(0, here)
        import cadence_config as C
        root = C.repo_root(str(repo or "."))
        raw, _ = C.resolve("agents", C.sources(root))
    except Exception as e:  # noqa: BLE001 — no helper, or an unreadable file
        raw = os.environ.get("CADENCE_AGENTS", "").strip() or "claude"
        if not isinstance(e, ImportError):
            extra = [f"!the agents setting could not be read ({e})"]
    tools = [t.strip().lower() for t in str(raw or "").split(",") if t.strip()]
    return (tools or ["claude"]) + extra


def _blind_line(tool: str, what: str) -> str:
    """Why a listed tool is blind for `what` (sessions, transcripts)."""
    if tool.startswith("!"):
        return tool[1:]
    return f"{tool} {what}: no backend for {tool}"


def _gemini_dir(*parts: str) -> Path:
    return Path.home().joinpath(".gemini", *parts)


def _codex_dir(*parts: str) -> Path:
    return Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex").joinpath(*parts)


def _maybe_dir(p: Path) -> bool:
    """Whether p is a directory, or cannot be asked (then _unreadable() names it): never a plain file, never nothing."""
    try:
        return stat.S_ISDIR(os.stat(p).st_mode)
    except (FileNotFoundError, NotADirectoryError):
        return False
    except OSError:
        return True


def claude_homes() -> list[Path]:
    """The Claude Code homes to read, each once: ~/.claude first, then $CLAUDE_CONFIG_DIR, then every
    ~/.claude-* directory. A second login (another account, an API key) gets a folder of its own through
    CLAUDE_CONFIG_DIR, and its sessions work the same repos: read from ~/.claude alone, they are no
    history to the sweep. A home anywhere else is read only from a session that runs in it; its running
    sessions are seen all the same, by their processes (TD-493), without their ids. A relative CLAUDE_CONFIG_DIR means another folder in every directory, so
    it is not read: _claude_dirs() says so. Parity (§7.9): check_claude_memory.sh's CLAUDE_HOMES glob, for no python3."""
    env = os.environ.get("CLAUDE_CONFIG_DIR")
    out, seen = [], set()
    for home in [Path.home() / ".claude", *([Path(env)] if env and os.path.isabs(env) else []), *sorted(Path.home().glob(".claude-*"))]:
        real = os.path.realpath(home)
        if real not in seen and (not out or _maybe_dir(home)):  # ~/.claude is asked for even when it is not there
            seen.add(real)
            out.append(home)
    return out


def claude_user_settings() -> "Path | None":
    """The user settings file Claude Code reads in this environment: the login's own, in $CLAUDE_CONFIG_DIR
    where that is set, in place of ~/.claude's. None where the variable is relative, which names another
    file in every directory. Parity (§7.9): check_claude_memory.sh's USER_HOME, which must work with no python3."""
    env = os.environ.get("CLAUDE_CONFIG_DIR")
    if env and not os.path.isabs(env):
        return None
    return Path(env or Path.home() / ".claude") / "settings.json"


def _claude_dirs(part: str, *, missing_ok: bool = False) -> "tuple[list[Path], str | None]":
    """The `part` ("sessions", "projects") of every Claude home that has one, each once, and why the
    answer may be short: one is unreadable, ~/.claude is there without one, or no home has one (the last
    two not where `missing_ok`). What was read stands beside a why."""
    out: list[Path] = []
    seen: set[str] = set()
    why = missing = None
    env = os.environ.get("CLAUDE_CONFIG_DIR")
    if env and not os.path.isabs(env):
        why = f"CLAUDE_CONFIG_DIR is a relative path ({env})"
    main = Path.home() / ".claude"
    for home in claude_homes():
        d = home / part
        bad = _unreadable(d)
        if bad == f"no {d}":  # a home where nothing has run yet
            if missing_ok:
                continue
            missing = missing or bad
            if home == main and _maybe_dir(home):  # another home's empty folder is no answer for this one
                why = why or bad
        elif bad:
            why = why or bad
        elif os.path.realpath(d) not in seen:  # two homes may share one through a link
            seen.add(os.path.realpath(d))
            out.append(d)
    return out, why or (None if out else missing)


def _unreadable(d: Path) -> "str | None":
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


# ----------------------------------------------------------------------------------------
# The neutral operations
# ----------------------------------------------------------------------------------------

NO_PROC = "no /proc to find its processes by"


def live(repo: "Path | str | None" = None) -> Seen:
    """Live sessions on this machine: items are dicts with at least tool, id, pid, cwd (for Claude Code,
    the registry's keys too — sessionId, startedAt, procStart — where a row names the process). With no
    /proc (macOS) Claude Code's come from the registry alone, and no other tool's can be found."""
    out, want = Seen(), wanted(repo)
    seen_procs = procfs_available()
    procs: list[Proc] = []
    if seen_procs:
        procs, out.blind = look()
    for tool in sorted(set(BACKENDS) | set(want)):
        if tool not in BACKENDS:
            out.blind.append(_blind_line(tool, "sessions"))
        elif tool == "claude":
            why = _claude_dirs("sessions", missing_ok=seen_procs)[1]
            if why and tool in want:
                out.blind.append(f"claude sessions: {why}")
            # one home unread hides no other home's sessions
            if seen_procs:
                items, hidden = claude_live(procs)
                out.items += items
                out.blind += hidden
            else:
                out.items += [{**s, "tool": "claude", "id": _claude_id(s, s.get("pid", "?"))} for s in live_sessions()]
        elif seen_procs:
            items, partial = _PROC_BACKENDS[tool](procs)
            out.items += items
            out.blind += partial if tool in want else []
        elif tool in want:
            out.blind.append(f"{tool} sessions: {NO_PROC}")
    return out


def working(repo: "Path | str | None" = None) -> Seen:
    """What works in which directory, for the reaper: items are dicts with name (the process's comm), pid
    and cwd, one for every process whose directory can be read, whoever runs it — a shell and an editor as
    much as a session — and one for each session that only its tool's own state places (a Grok Build row, a
    Claude Code row whose process hides its directory). Anything in `blind` means a directory with nothing
    in it cannot be told from one that is in use, so nothing may be removed."""
    out, want = Seen(), wanted(repo)
    if not procfs_available():
        out.blind.append("which process works where: there is no /proc")
        return out
    procs, out.blind = look()
    out.items = [{"name": p.comm, "pid": p.pid, "cwd": p.cwd} for p in procs if p.cwd]
    hidden = [p for p in procs if not p.cwd]  # the others have said where they are
    for tool in sorted(set(BACKENDS) | set(want)):
        if tool not in BACKENDS:
            out.blind.append(_blind_line(tool, "sessions"))
            continue
        items, partial = claude_live(hidden) if tool == "claude" else _PROC_BACKENDS[tool](hidden)
        known = {(i["pid"], i["cwd"]) for i in out.items}
        out.items += [{"name": tool, "pid": i["pid"], "cwd": i["cwd"]} for i in items if (i["pid"], i["cwd"]) not in known]
        out.blind += partial if tool == "claude" or tool in want else []
    return out


def _claude_history(repo: Path) -> "tuple[list[tuple[str, Path, str | None]], str | None]":
    items = [("claude", d, d.name.split(WORKTREE_MARKER, 1)[1] if WORKTREE_MARKER in d.name else None) for d in project_dirs(repo)]
    return items, _claude_dirs("projects")[1]


def _codex_history(repo: Path) -> "tuple[list[tuple[str, Path, str | None]], str | None]":
    why = _codex_unreadable()
    return [] if why else [("codex", Path(cwd), wt) for cwd, wt in _codex_cwds(repo)], why


def _gemini_history(repo: Path) -> "tuple[list[tuple[str, Path, str | None]], str | None]":
    why = _unreadable(_gemini_dir("tmp"))
    return [] if why else [("gemini", d, wt) for d, wt in gemini_chat_dirs(repo)], why


def _grok_history(repo: Path) -> "tuple[list[tuple[str, Path, str | None]], str | None]":
    return [("grok", d, wt) for d, wt in _grok_cwds(repo)], grok_groups()[1]


# each tool's history_dirs() items, and why they may be short: one home unread hides no other home's sessions
_HISTORY = {"claude": _claude_history, "codex": _codex_history, "gemini": _gemini_history, "grok": _grok_history}


def history_dirs(repo: Path) -> Seen:
    """Where each tool keeps this repo's transcripts: items are (tool, dir, worktree name or
    None), each dir's files listed by transcripts(). A listed tool with no transcript store
    at all is blind; one whose store exists but holds nothing for this repo is simply empty.
    Codex keeps every rollout in one dated tree, so its "dir" is the cwd its rollouts name."""
    out, want = Seen(), wanted(repo)
    for tool in sorted(set(BACKENDS) | set(want)):
        if tool not in _HISTORY:
            out.blind.append(_blind_line(tool, "transcripts"))
            continue
        items, why = _HISTORY[tool](repo)
        if why and tool in want:
            out.blind.append(f"{tool} transcripts: {why}")
        out.items += items
    return out


def _under(cwd: str, repo: Path) -> bool:
    """Whether a directory a tool recorded is the repo or lies in it."""
    me = str(Path(repo).resolve())
    return cwd == me or cwd.startswith(me + "/")


def _claude_ran(repo: Path) -> tuple[bool, bool]:
    bases, why = _claude_dirs("projects")
    me = munge(repo)
    return any(any(d.glob("*.jsonl")) for base in bases for d in base.iterdir()
               if d.is_dir() and (d.name == me or d.name.startswith(me + "-"))), bool(why)


def _codex_ran(repo: Path) -> tuple[bool, bool]:
    if _codex_unreadable():
        return False, True
    return any(_under(cwd, repo) for cwd in codex_rollouts()), False


def _gemini_ran(repo: Path) -> tuple[bool, bool]:
    if _unreadable(_gemini_dir("tmp")):
        return False, True
    return any(_under(path, repo) and any(_gemini_dir("tmp", slug, "chats").glob("*.jsonl"))
               for path, slug in gemini_projects().items()), False


def _grok_ran(repo: Path) -> tuple[bool, bool]:
    groups, why = grok_groups()
    # os.listdir, never glob(): an unreadable group or session is blind, not "never ran"
    return any(_under(cwd, repo) and any(GROK_LOG in os.listdir(group / s) for s in os.listdir(group) if (group / s).is_dir())
               for cwd, group in groups), bool(why)


# whether a tool has a session of the repo's, and whether part of its history could not be looked at; an OSError is that too
_RAN = {"claude": _claude_ran, "codex": _codex_ran, "gemini": _gemini_ran, "grok": _grok_ran}


def ever_ran(repo: Path) -> "bool | None":
    """Whether any session ever ran in this repo, its worktrees or a subdirectory: True,
    False, or None when a listed tool cannot be looked at. Deliberately broad for Claude:
    every project dir whose name starts with the repo's munged path counts, which also
    counts a sibling repo sharing the prefix — that only ever says "ran", the safe
    direction for the line that hides a warning (TD-28). Gemini's and Codex's are broad the
    same way: a history in any directory under the repo counts."""
    blind, want = False, wanted(repo)
    for tool in sorted(set(BACKENDS) | set(want)):
        if tool not in _RAN:
            blind = True
            continue
        try:
            ran, partial = _RAN[tool](repo)
        except OSError:
            blind = True
            continue
        if ran:  # a session found in another home still says "ran"
            return True
        blind = blind or (partial and tool in want)
    return None if blind else False


def resume_hint(session_id: str, tool: str = "claude", transcript: "Path | None" = None) -> str:
    """The command that resumes a session. A Claude session is found only from its own home, so one whose
    `transcript` (<home>/projects/<dir>/<id>.jsonl) is outside ~/.claude names that home first, and one in
    ~/.claude drops a CLAUDE_CONFIG_DIR that names another."""
    if tool == "claude" and transcript is not None:
        home, main, env = transcript.parents[2], os.path.realpath(Path.home() / ".claude"), os.environ.get("CLAUDE_CONFIG_DIR")
        if os.path.realpath(home) == main:
            if env and os.path.realpath(env) != main:
                return f"env -u CLAUDE_CONFIG_DIR claude --resume {session_id}"
        else:
            return f"CLAUDE_CONFIG_DIR={shlex.quote(str(home))} claude --resume {session_id}"
    # gemini --resume <uuid> resumed that session when read (TD-109), though its --help names
    # only `latest` and an index; it is per project, so it runs in the session's directory
    return {"claude": f"claude --resume {session_id}",
            "codex": f"codex resume {session_id}",
            "gemini": f"gemini --resume {session_id}",
            "grok": f"grok --resume {session_id}"}.get(tool, f"resume {tool} session {session_id}")


def transcripts(tool: str, d: Path) -> list[Path]:
    """The transcript files of one history_dirs() item."""
    if tool == "codex":
        return list(codex_rollouts().get(_codex_key(str(d)), []))
    if tool == "grok":  # one directory per session, its log inside
        return sorted(d.glob(f"*/{GROK_LOG}"))
    return sorted(d.glob("*.jsonl"))


def scan(tool: str, path: Path) -> "dict | None":
    """A non-Claude transcript's head and tail, unclipped, in list_sessions' keys (id, start,
    last, first_user, last_assistant, summary); None when it cannot be read or says nothing.
    Claude's scan stays list_sessions.scan_session — its format is that script's history."""
    return {"gemini": gemini_scan, "codex": codex_scan, "grok": grok_scan}.get(tool, lambda _p: None)(path)


def format_canary() -> "str | None":
    """Each backend's format warning, or None (TD-050)."""
    notes = [n for n in (registry_format_note(), gemini_format_note(), codex_format_note(), grok_format_note()) if n]
    return "\n".join(notes) or None


# ----------------------------------------------------------------------------------------
# The look at the processes (TD-493)
# ----------------------------------------------------------------------------------------

@dataclass(frozen=True)
class Proc:
    """One running process. `cwd` is None where its directory cannot be read."""
    pid: int
    ppid: int
    comm: str
    cwd: "str | None"


def _read_stat(pid: int) -> "tuple[str, list[str]]":
    """/proc/<pid>/stat as (comm, the fields after it: state, ppid, …). comm is in parentheses and may itself
    hold spaces and parentheses, so it ends at the LAST one. ValueError where it is empty: the process has ended."""
    text = Path(f"/proc/{pid}/stat").read_bytes().decode("utf-8", "replace")
    end = text.rindex(")")
    return text[text.index("(") + 1:end], text[end + 2:].split()


def _proc_stat(pid: int) -> "tuple[str, list[str]] | None":
    """_read_stat(), or None where it cannot be read."""
    try:
        return _read_stat(pid)
    except (OSError, ValueError):
        return None


def _proc_cwd(pid: int) -> str:
    """The directory pid works in, links resolved by the kernel; OSError where it cannot be read or has ended."""
    return os.readlink(f"/proc/{pid}/cwd")


def processes() -> list[Proc]:
    """Every running process, whoever runs it, each read once. One that has ended is left out, a zombie too.
    One whose stat this user may not read is another's (a /proc mounted with hidepid) and
    is left out too. Any other failure, of /proc itself or of one process (no file descriptor left), is an
    OSError: never a list that is short without a word."""
    out = []
    for name in os.listdir("/proc"):
        if not name.isdigit():
            continue
        pid = int(name)
        try:
            comm, fields = _read_stat(pid)
        except (FileNotFoundError, ProcessLookupError, PermissionError, ValueError):
            continue  # ended, or another user's
        if len(fields) < 2 or fields[0] in ("Z", "X"):
            continue
        cwd: "str | None" = None
        try:
            cwd = _proc_cwd(pid)
        except (FileNotFoundError, ProcessLookupError):
            continue  # ended since it was listed
        except PermissionError:
            pass  # it hides its directory: the backends say what that means for a tool's own
        except OSError as e:
            raise OSError(e.errno, f"{e.strerror}, for {comm}, pid {pid}") from e
        out.append(Proc(pid, int(fields[1]), comm, cwd))
    return out


def look() -> "tuple[list[Proc], list[str]]":
    """The running processes, and why they may not be all of the machine's."""
    try:
        procs = processes()
    except OSError as e:
        return [], [f"the running processes: /proc cannot be read ({e.strerror or e})"]
    why = _partial_view()
    return procs, [f"every running process: {why}"] if why else []


def _proc_self() -> str:
    """The number /proc gives this process."""
    return os.readlink("/proc/self")


def _partial_view() -> "str | None":
    """Why this script sees only part of the machine's processes, as in a sandbox, or None. The last sign
    needs no knowledge of how a sandbox is made: Claude Code sets CLAUDECODE for what it runs, so one of the
    ancestors is Claude Code, unless it is hidden or has ended."""
    try:
        me = _proc_self()
    except OSError as e:
        return f"/proc/self cannot be read ({e.strerror or e})"
    if me != str(os.getpid()):
        return f"/proc is of another set of process numbers (it gives {me} for {os.getpid()})"
    if _comm(1) == "bwrap":
        return "process 1 is bwrap, a sandbox"
    if os.environ.get("CLAUDECODE"):
        rows = _claude_rows()
        if not any(_is_claude(pid, _comm(pid), rows) for pid in _ancestors()[1:]):
            return ("CLAUDECODE is set and no ancestor of this process is Claude Code: this is a sandbox, or a shell "
                    "that outlived its session (there, unset CLAUDECODE)")
    return None


def _comm(pid: int) -> str:
    """The process's name, "" where it cannot be read."""
    try:
        return Path(f"/proc/{pid}/comm").read_text(encoding="utf-8", errors="replace").strip()
    except OSError:
        return ""


def _argv(pid: int) -> list[str]:
    """The process's command line, [] where it has none or it cannot be read."""
    try:
        return [a for a in Path(f"/proc/{pid}/cmdline").read_bytes().decode("utf-8", "replace").split("\0") if a]
    except OSError:
        return []


def _ppid(pid: int) -> "int | None":
    stat_ = _proc_stat(pid)
    return int(stat_[1][1]) if stat_ and len(stat_[1]) > 1 else None


def _ancestors() -> list[int]:
    """This process, its parent and so on, process 1 too (a container's Claude Code can be that one)."""
    out: list[int] = []
    pid = os.getpid()
    while pid and pid not in out and len(out) < 64:
        out.append(pid)
        pid = _ppid(pid) or 0
    return out


def _is_mine(pid: int) -> bool:
    """Whether this user runs pid. /proc/<pid>'s owner does not say: it is root's for a process that hides
    its directory, which is when this is asked. One that has ended is nobody's; one that cannot be asked is mine."""
    try:
        text = Path(f"/proc/{pid}/status").read_text(encoding="utf-8", errors="replace")
    except (FileNotFoundError, ProcessLookupError):
        return False
    except OSError:
        return True
    m = re.search(r"^Uid:\s*(\d+)", text, re.MULTILINE)
    return m is None or int(m.group(1)) == os.getuid()


def _hidden(tool: str, pid: int) -> list[str]:
    """The blind line for a tool's process whose directory nothing names: none where another user runs it."""
    return [f"{tool} sessions: the directory of {_comm(pid) or tool} (pid {pid}) cannot be read"] if _is_mine(pid) else []


# ----------------------------------------------------------------------------------------
# The Gemini CLI backend (TD-109), on the facts read off Gemini CLI 0.64.0 on 2026-10-13
# (docs/plans/2026-10-12-session-introspection-adapter.md in agent-cadence, *Gemini CLI, as
# read*): ~/.gemini/projects.json maps an absolute path to a slug (the basename,
# lowercased); tmp/<slug>/.project_root holds the path again; each session is
# tmp/<slug>/chats/session-<time>-<uuid8>.jsonl, its first record {sessionId, projectHash,
# startTime, lastUpdated, kind}, then messages {id, timestamp, type: user|gemini, content}
# among {"$set": {...}} patches. No cwd field and no live registry.
# ----------------------------------------------------------------------------------------

# A Gemini CLI process: comm is node (the npm install) — or gemini, for an install that is
# its own binary — and its script is .../bin/gemini. comm alone matches every node process.
GEMINI_COMMS = {"node", "gemini"}


def gemini_projects() -> dict[str, str]:
    """Absolute project path -> slug: projects.json, then each tmp/<slug>/.project_root
    (which also covers a slug projects.json has lost). Unreadable parts are skipped —
    gemini_format_note() is what says the shape moved."""
    out: dict[str, str] = {}
    try:
        reg = read_json(_gemini_dir("projects.json").read_text(encoding="utf-8"))
        for path, slug in ((reg.get("projects") if isinstance(reg, dict) else None) or {}).items():
            if isinstance(path, str) and isinstance(slug, str) and "/" not in slug:
                out[path.rstrip("/") or "/"] = slug
    except (OSError, ValueError, AttributeError):
        pass
    try:
        for d in _gemini_dir("tmp").iterdir():
            try:
                path = (d / ".project_root").read_text(encoding="utf-8").strip().rstrip("/")
            except OSError:
                continue
            if path:
                out.setdefault(path, d.name)
    except OSError:
        pass
    return out


def gemini_chat_dirs(repo: "Path | str") -> list[tuple[Path, "str | None"]]:
    """(chats dir, worktree name or None) for the repo itself and each Claude-layout
    worktree under it (<repo>/.claude/worktrees/<name>, the dirs the Claude backend finds)."""
    me = str(Path(repo).resolve())
    wt_dir = me + "/.claude/worktrees/"
    out = []
    for path, slug in sorted(gemini_projects().items()):
        if path == me:
            wt = None
        elif path.startswith(wt_dir) and "/" not in path[len(wt_dir):]:
            wt = path[len(wt_dir):]
        else:
            continue
        d = _gemini_dir("tmp", slug, "chats")
        if d.is_dir():
            out.append((d, wt))
    return out


def _is_gemini(p: Proc) -> bool:
    if p.comm not in GEMINI_COMMS:
        return False
    argv = _argv(p.pid)
    if not argv:
        return False
    if os.path.basename(argv[0]) == "gemini":
        return True
    script = next((a for a in argv[1:] if not a.startswith("-")), "")
    return script.endswith("/bin/gemini") or script == "gemini"


def gemini_live(procs: list[Proc]) -> "tuple[list[dict], list[str]]":
    """The Gemini CLI sessions among the processes, and the ones whose directory cannot be read: one per
    process pair (the npm shim relaunches itself as a child, so a gemini process whose parent is one is the
    same session and is left out). The session id is not knowable from the process — no live registry, and
    the chat file names no pid — so `id` is gemini:<pid>, which never matches a transcript."""
    mine = {p.pid: p for p in procs if _is_gemini(p)}
    out: list[dict] = []
    blind: list[str] = []
    for pid, p in sorted(mine.items()):
        if p.ppid in mine:
            continue
        if p.cwd is None:
            blind += _hidden("gemini", pid)
            continue
        out.append({"tool": "gemini", "id": f"gemini:{pid}", "pid": pid, "cwd": p.cwd, **_started(pid)})
    return out, blind


def _started(pid: int) -> dict:
    """An item's startedAt (epoch ms), from the process."""
    started = _proc_start_epoch(pid)
    return {} if started is None else {"startedAt": started * 1000}


GEMINI_PREAMBLE = "<session_context>"  # what opens the user message Gemini CLI writes itself


def first_str(*values: object) -> "str | None":
    """The first of these that is a string with something in it, None for none: how a session's id (TD-531), start time
    and slug (TD-537) are taken from a file, since a value of another type stops the list of sessions."""
    return next((v for v in values if isinstance(v, str) and v), None)


def _gemini_text(content: object) -> str:
    """A Gemini message's text: a string, or a list of {text} parts, one whose text is no string left out (TD-528).
    Not `_codex_text`, which keeps an empty part as an empty line: each tool's format is read on its own."""
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "\n".join(t for p in content if isinstance(p, dict) and isinstance(t := p.get("text"), str) and t)
    return ""


def _objects(path: Path) -> "Iterator[tuple[int, dict]]":
    """Each line of a JSONL file that is a JSON object, with its line's number from 0. Raises OSError."""
    with open(path, encoding="utf-8", errors="replace") as f:
        for i, line in enumerate(f):
            try:
                obj = read_json(line)
            except ValueError:
                continue
            if isinstance(obj, dict):
                yield i, obj


def _mtime(path: Path) -> "datetime":
    from datetime import datetime, timezone
    return datetime.fromtimestamp(path.stat().st_mtime, tz=timezone.utc)


def _last_time(said: object, mtime: "datetime") -> "datetime":
    """The time a transcript last says, UTC where it names no zone, or the file's ``mtime`` where it says none that reads."""
    from datetime import datetime, timezone
    try:
        last = datetime.fromisoformat(str(said).replace("Z", "+00:00")) if said else mtime
    except ValueError:
        last = mtime
    return last if last.tzinfo is not None else last.replace(tzinfo=timezone.utc)


def _gemini_add(info: dict, obj: dict) -> None:
    """Take what one record after a chat's first adds to gemini_scan()'s info, `last` as the file writes it."""
    patch = obj.get("$set")
    if isinstance(patch, dict):
        info["last"] = patch.get("lastUpdated") or info["last"]
        if isinstance(patch.get("summary"), str):
            info["summary"] = patch["summary"]
        return
    text = _gemini_text(obj.get("content"))
    if obj.get("type") == "user" and not info["first_user"] and text.strip() \
            and not text.lstrip().startswith(GEMINI_PREAMBLE):
        info["first_user"] = text
    elif obj.get("type") == "gemini" and text.strip():
        info["last_assistant"] = text


def gemini_scan(path: Path) -> "dict | None":
    """One chat file: its id and start from the first record, `last` from the newest
    lastUpdated (a $set's, else the file's mtime), the first user text past Gemini's own
    <session_context> preamble, the last model reply and a $set summary."""
    info = {"id": None, "file": path, "start": None, "last": None, "first_user": "", "last_assistant": "", "summary": ""}
    try:
        for i, obj in _objects(path):
            if i == 0:
                info["id"], info["start"] = first_str(obj.get("sessionId")), first_str(obj.get("startTime"))
                info["last"] = obj.get("lastUpdated") or None
            else:
                _gemini_add(info, obj)
        mtime = _mtime(path)
    except OSError:
        return None
    info["last"] = _last_time(info["last"], mtime)
    if not info["id"] or not (info["first_user"] or info["last_assistant"] or info["summary"]):
        return None
    return info


def gemini_format_note() -> "str | None":
    """TD-050's canary for Gemini CLI (read on 0.64.0, and it updates itself): projects.json
    must be {"projects": {path: slug}}, and the newest settled chat file's first record must
    carry a sessionId and a startTime that are strings, since gemini_scan leaves out a chat
    with any other id and gives no start for any other time. Silent when ~/.gemini has no such file yet."""
    bad = []
    pj = _gemini_dir("projects.json")
    try:
        reg = read_json(pj.read_text(encoding="utf-8"))
        if not (isinstance(reg, dict) and isinstance(reg.get("projects"), dict)):
            bad.append(f"{pj} is not {{\"projects\": {{path: slug}}}}")
    except FileNotFoundError:
        pass
    except (OSError, ValueError) as e:
        bad.append(f"{pj} does not parse ({e})")
    now = time.time()
    try:
        settled = sorted(((f.stat().st_mtime, f) for f in _gemini_dir("tmp").glob("*/chats/*.jsonl")
                          if now - f.stat().st_mtime >= REGISTRY_SETTLE_S), reverse=True)
    except OSError:
        settled = []
    if settled:
        newest = settled[0][1]
        try:
            with open(newest, encoding="utf-8", errors="replace") as f:
                head = read_json(f.readline())
            ok = isinstance(head, dict) and all(first_str(head.get(k)) for k in ("sessionId", "startTime"))
        except (OSError, ValueError):
            ok = False
        if not ok:
            bad.append(f"the newest chat file ({newest}) does not open with a session record naming its id and start time")
    if not bad:
        return None
    return ("⚠ Gemini CLI's session files have moved on (read on 0.64.0): " + "; ".join(bad)
            + " — until the scripts are updated, the session index and the sweep row may miss Gemini sessions.")


# ----------------------------------------------------------------------------------------
# The Codex CLI backend (TD-102), on the facts read off codex-cli 0.163.0 on 2026-10-20
# (docs/plans/2026-10-12-session-introspection-adapter.md in agent-cadence, *Codex CLI, as
# read*): one rollout per session at $CODEX_HOME/sessions/YYYY/MM/DD/rollout-<local
# time>-<uuid>.jsonl, every record {timestamp, ordinal, type, payload}, the first a
# session_meta whose payload carries id, timestamp and cwd; user and assistant turns are
# response_item messages. No live registry: the running process (comm codex, under a node
# shim from npm) holds its rollout open, so /proc names the live session's id.
# ----------------------------------------------------------------------------------------

CODEX_COMM = "codex"
CODEX_ROLLOUT_RE = re.compile(r"^rollout-.+-([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\.jsonl$")
# What Codex injects as a user message ahead of the person's own: the repo's AGENTS.md and
# a tag-led block (<environment_context>, and the like)
CODEX_PREAMBLE_RE = re.compile(r"^(# AGENTS\.md instructions for |<([a-z_]+)>.*</\2>\s*$)", re.DOTALL)

# CODEX_HOME's sessions dir -> (cwd -> its rollouts, why some of it could not be read)
_codex_index: "dict[str, tuple[dict[str, list[Path]], str | None]]" = {}


def _codex_key(cwd: str) -> str:
    return os.path.normpath(cwd) if cwd.startswith("/") else cwd


def _codex_head(path: Path) -> "dict | None":
    """A rollout's session_meta payload, or None. An unreadable file raises OSError."""
    with open(path, encoding="utf-8", errors="replace") as f:
        line = f.readline()
    try:
        head = read_json(line)
    except ValueError:
        return None
    if not isinstance(head, dict) or head.get("type") != "session_meta" or not isinstance(head.get("payload"), dict):
        return None
    return head["payload"]


def _codex_walk() -> "tuple[dict[str, list[Path]], str | None]":
    """Every rollout's first record, grouped by its cwd (read once per process). The
    rollouts are not grouped by directory, so this is the one way to find a repo's. Each
    level is listed with os.listdir, never glob(), which swallows a PermissionError: an
    unreadable day dir or rollout makes the store blind, not empty. A home with no
    sessions/ yet (installed, never run) is empty."""
    root = _codex_dir("sessions")
    key = str(root)
    if key in _codex_index:
        return _codex_index[key]
    out: dict[str, list[Path]] = {}
    why = _unreadable(_codex_dir())
    if why is None and root.exists():
        try:
            for y in sorted(os.listdir(root)):
                for m in sorted(os.listdir(root / y)) if (root / y).is_dir() else []:
                    for d in sorted(os.listdir(root / y / m)) if (root / y / m).is_dir() else []:
                        day = root / y / m / d
                        for name in sorted(os.listdir(day)) if day.is_dir() else []:
                            if not CODEX_ROLLOUT_RE.match(name):
                                continue
                            meta = _codex_head(day / name)
                            cwd = meta.get("cwd") if meta else None
                            if isinstance(cwd, str) and cwd:
                                out.setdefault(_codex_key(cwd), []).append(day / name)
        except OSError as e:
            why = f"{getattr(e, 'filename', None) or root} unreadable ({e.strerror or e})"
    _codex_index[key] = (out, why)
    return out, why


def _codex_unreadable() -> "str | None":
    """Why Codex's store cannot be read, or None."""
    return _codex_walk()[1]


def codex_rollouts() -> dict[str, list[Path]]:
    """cwd -> its rollouts (see _codex_walk)."""
    return _codex_walk()[0]


def _codex_cwds(repo: "Path | str") -> list[tuple[str, "str | None"]]:
    """(cwd, worktree name or None) for the repo itself and each Claude-layout worktree
    under it that a rollout names — the dirs the other backends find."""
    me = str(Path(repo).resolve())
    wt_dir = me + "/.claude/worktrees/"
    out = []
    for cwd in sorted(codex_rollouts()):
        if cwd == me:
            out.append((cwd, None))
        elif cwd.startswith(wt_dir) and "/" not in cwd[len(wt_dir):]:
            out.append((cwd, cwd[len(wt_dir):]))
    return out


def _codex_open_rollout(pid: int) -> "str | None":
    """The session id of the rollout pid holds open (the oldest, when its sub-agents hold
    their own too); None when its fds cannot be read."""
    ids = []
    try:
        for fd in os.listdir(f"/proc/{pid}/fd"):
            try:
                m = CODEX_ROLLOUT_RE.match(os.path.basename(os.readlink(f"/proc/{pid}/fd/{fd}")))
            except OSError:
                continue
            if m:
                ids.append((os.path.basename(m.string), m.group(1)))
    except OSError:
        return None
    return min(ids)[1] if ids else None


def codex_live(procs: list[Proc]) -> "tuple[list[dict], list[str]]":
    """The Codex sessions among the processes, and the ones whose directory cannot be read: each process
    whose comm is codex (the native binary — the npm install's node shim is its parent and is not counted), a
    codex child of a codex in the same cwd folded into it (one in another cwd is a session of its own).
    The id is the rollout it holds open, else codex:<pid>.
    comm alone is the identity test, so another program named codex reads as a session:
    the guard then warns once too often, never too seldom."""
    mine = {p.pid: p for p in procs if p.comm == CODEX_COMM}
    out: list[dict] = []
    blind: list[str] = []
    for pid, p in sorted(mine.items()):
        if p.ppid in mine and mine[p.ppid].cwd == p.cwd:
            continue
        if p.cwd is None:
            blind += _hidden("codex", pid)
            continue
        out.append({"tool": "codex", "id": _codex_open_rollout(pid) or f"codex:{pid}", "pid": pid, "cwd": p.cwd, **_started(pid)})
    return out, blind


def _codex_text(content: object) -> str:
    """A Codex message's text: its list of {type: input_text|output_text, text} parts."""
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "\n".join(p["text"] for p in content if isinstance(p, dict) and isinstance(p.get("text"), str))
    return ""


def _codex_add(info: dict, obj: dict) -> None:
    """Take what one record of a rollout adds to codex_scan()'s info, `last` as the file writes it."""
    info["last"] = obj.get("timestamp") or info["last"]
    p, kind = obj.get("payload"), obj.get("type")
    if not isinstance(p, dict):
        return
    if kind == "session_meta":
        info["id"] = info["id"] or first_str(p.get("id"), p.get("session_id"))
        info["start"] = info["start"] or first_str(p.get("timestamp"), obj.get("timestamp"))
    elif kind == "response_item" and p.get("type") == "message":
        text = _codex_text(p.get("content"))
        if p.get("role") == "user" and not info["first_user"] and text.strip() \
                and not CODEX_PREAMBLE_RE.match(text.lstrip()):
            info["first_user"] = text
        elif p.get("role") == "assistant" and text.strip():
            info["last_assistant"] = text
    elif kind == "event_msg" and p.get("type") == "task_complete" \
            and isinstance(p.get("last_agent_message"), str) and p["last_agent_message"].strip():
        info["last_assistant"] = p["last_agent_message"]


def codex_scan(path: Path) -> "dict | None":
    """One rollout: its id and start from session_meta, `last` from the newest record's
    timestamp, the first user text past Codex's own preamble, and the last assistant text —
    a response_item from the assistant, or a task_complete's last_agent_message."""
    info = {"id": None, "file": path, "start": None, "last": None, "first_user": "", "last_assistant": "", "summary": ""}
    try:
        for _, obj in _objects(path):
            _codex_add(info, obj)
        mtime = _mtime(path)
    except OSError:
        return None
    info["last"] = _last_time(info["last"], mtime)
    if not info["id"] or not (info["first_user"] or info["last_assistant"]):
        return None
    return info


def codex_format_note() -> "str | None":
    """TD-050's canary for Codex (read on 0.163.0): the newest settled rollout must open
    with a session_meta record carrying cwd and an id codex_scan takes. Silent when there is no rollout yet;
    an empty one (a crash before its first write) is not judged."""
    now = time.time()
    try:
        settled = sorted(((f.stat().st_mtime, f) for f in _codex_dir("sessions").glob("*/*/*/rollout-*.jsonl")
                          if now - f.stat().st_mtime >= REGISTRY_SETTLE_S and f.stat().st_size), reverse=True)
    except OSError:
        return None
    if not settled:
        return None
    newest = settled[0][1]
    try:
        meta = _codex_head(newest)
    except OSError:
        return None  # unreadable is the store's blind line, not a format change
    if meta and first_str(meta.get("id"), meta.get("session_id")) and meta.get("cwd"):
        return None
    return (f"⚠ Codex's session files have moved on (read on 0.163.0): the newest rollout ({newest}) does not "
            "open with a session_meta record naming its id and cwd — until the scripts are updated, the "
            "session index and the sweep row may miss Codex sessions.")


# ----------------------------------------------------------------------------------------
# The Grok Build backend (TD-252), on the facts read off grok 1.0.77 on 2026-11-15 (its
# user guide's *Session Management*, a real install's ~/.grok, and a live `grok agent stdio`
# under a scratch GROK_HOME) and on 2026-11-29 UTC off live interactive TUI sessions (TD-278:
# `grok` left idle on 1.0.77, then, grok having updated itself, `grok --session-id <uuid>`
# on 1.0.92, once idle and once given a prompt, each in a pty in a scratch directory, with
# /proc, active_sessions.json and the unified log read): one directory per session at
# <its home>/sessions/<the cwd, URL-encoded>/<session id>/ — a group name over
# 255 bytes is a slug and a hash instead, the path in a .cwd file inside the group — each
# holding summary.json (created_at, updated_at, last_active_at, session_summary, …) and updates.jsonl
# (one ACP update a line, {timestamp: epoch seconds, method, params: {sessionId, update:
# {sessionUpdate, content}}}). The process (comm grok, its exe downloads/grok-linux-x86_64)
# holds no session file open. As read live (TD-278):
# - a TUI runs as one process in its cwd and connects "embedded": no `grok agent leader`
#   started, and all 78 launches the machine's three homes (the person's and two ShiftLead
#   profiles') had logged by then, TD-278's probes among them, connected the same way: 37
#   interactive, 41 headless. The user guide puts leader mode under `--leader` or `[cli]
#   use_leader = true` (off by default, *Authentication*); its config reference also names
#   `features.shared_daemon`, on a daemon route, which joins windows to a leader. So a
#   running leader was not seen and stays blind: its sessions name no cwd /proc shows.
# - <home>/active_sessions.json holds a row per open session, {session_id, pid,
#   pid_start (field 22 of /proc/<pid>/stat, clock ticks), cwd, opened_at}, written when
#   grok creates the session (in the prompted run about 4 s before the prompt was queued; the
#   two idle runs showed no row) and removed when grok quits. A live process a row names by
#   pid and pid_start holds that session: its id is the row's, so it matches its transcript.
#   The user guide's *Agent Dashboard* lets one TUI start sessions in other directories, so
#   every row of a process is read (several rows on one pid were not seen live), and /proc's
#   cwd is kept. A process with no row is grok:<pid>, like Gemini's; a row whose process
#   /proc does not show is blind.
#   Removal was read on a clean quit only: a row a crash leaves behind keeps that blind line,
#   naming the file, until grok rewrites it or a person removes the row — noisy, never unsafe.
# - a ShiftLead profile launches with its own GROK_HOME (and HOME), so its transcripts and
#   its active_sessions.json are in that home, not ${GROK_HOME:-~/.grok}: every live grok
#   process's home (GROK_HOME, else HOME/.grok, from /proc/<pid>/environ) is read beside
#   the default one. Once that grok quits nothing on the machine names its home, so the
#   person does: the machine's `grok-homes` setting (cadence.md §9.18, TD-301).
# ----------------------------------------------------------------------------------------

GROK_COMM = "grok"
GROK_LOG = "updates.jsonl"
GROK_SUMMARY = "summary.json"
GROK_OPEN = "active_sessions.json"


def _grok_dir(*parts: str) -> Path:
    return Path(os.environ.get("GROK_HOME") or Path.home() / ".grok").joinpath(*parts)


def _grok_group_cwd(group: Path) -> "str | None":
    """The cwd a session group stands for: its name URL-decoded, else its .cwd file (a long path)."""
    from urllib.parse import unquote
    name = unquote(group.name)
    if name.startswith("/"):
        return _codex_key(name)
    try:
        path = (group / ".cwd").read_text(encoding="utf-8").strip()
    except OSError:
        return None
    return _codex_key(path) if path.startswith("/") else None


def _grok_proc_home(pid: int) -> "Path | None":
    """The home a grok process uses: its GROK_HOME (a relative one from its cwd), else its
    HOME's .grok — from /proc/<pid>/environ, the environment it was started with. None when
    that cannot be read."""
    try:
        env = dict(e.split(b"=", 1) for e in Path(f"/proc/{pid}/environ").read_bytes().split(b"\0") if b"=" in e)
    except OSError:
        return None
    if env.get(b"GROK_HOME"):
        home = os.fsdecode(env[b"GROK_HOME"])
        if not home.startswith("/"):
            try:
                home = os.path.join(_proc_cwd(pid), home)
            except OSError:
                return None
        return Path(os.path.normpath(home))
    return Path(os.fsdecode(env[b"HOME"])) / ".grok" if env.get(b"HOME") else None


def _grok_procs() -> "tuple[dict[int, list[str]], list[int]] | None":
    """The running grok session processes (pid -> argv) and leaders, or None when /proc is unreadable."""
    procs: dict[int, list[str]] = {}
    leaders: list[int] = []
    try:
        for name in os.listdir("/proc"):
            if name.isdigit():
                argv = _grok_argv(int(name))
                if argv is None:
                    continue
                role = _grok_role(argv)
                if role == "session":
                    procs[int(name)] = argv
                elif role == "leader":
                    leaders.append(int(name))
    except OSError:
        return None
    return procs, sorted(leaders)


def _grok_declared() -> "tuple[list[Path], str | None]":
    """The homes the machine's `grok-homes` setting names (TD-301), and why the list may be
    short: the setting cannot be read, or an entry names no directory (a profile moved, a glob
    matching nothing). An entry is a path first, else a glob, of which only directories count."""
    import glob
    try:
        here = str(Path(__file__).resolve().parent)
        if here not in sys.path:
            sys.path.insert(0, here)
        import cadence_config as C
        entries, _ = C.resolve("grok-homes", C.sources(None))
    except ImportError:
        return [], None
    except Exception as e:  # noqa: BLE001 — an unreadable file, or a value of the wrong type
        return [], f"the grok-homes setting could not be read ({e})"
    out: list[Path] = []
    why = None
    for entry in entries if isinstance(entries, list) else ():   # unset: none
        path = os.path.expanduser(entry)
        found = [path] if os.path.exists(path) else sorted(p for p in glob.glob(path) if os.path.isdir(p))
        if not found:
            why = why or f"grok-homes names {entry}, and no directory is there"
        out += [Path(os.path.normpath(p)) for p in found]
    return out, why


def grok_homes(procs: "dict[int, list[str]] | None" = None, leaders: "list[int] | None" = None) -> list[Path]:
    """The Grok homes to read: ${GROK_HOME:-~/.grok} first, then the ones `grok-homes` names,
    then each running grok process's own (a ShiftLead profile's), each once. A process whose environ cannot be read adds
    nothing: its liveness still counts, from /proc."""
    if procs is None:
        procs, leaders = _grok_procs() or ({}, [])
    out = [_grok_dir()]
    seen = {os.path.realpath(out[0])}
    for home in _grok_declared()[0] + [_grok_proc_home(pid) for pid in sorted(procs) + list(leaders or ())]:
        if home is not None and os.path.realpath(home) not in seen:  # a link to a home already read is that home
            seen.add(os.path.realpath(home))
            out.append(home)
    return out


def grok_groups() -> "tuple[list[tuple[str, Path]], str | None]":
    """(cwd, its session group dir) in every home grok_homes() names, and why one could not
    be read (None when all could): what was found still stands beside a why. A home with no
    sessions/ yet (installed, never run) is empty."""
    out: list[tuple[str, Path]] = []
    why = _grok_declared()[1]
    for home in grok_homes():
        root = home / "sessions"
        bad = _unreadable(home)
        if bad is not None:
            if bad == f"no {home}" and home != _grok_dir():
                continue  # a process's home that is not there holds no history
            why = why or bad
            continue
        if not root.exists():
            continue
        try:
            for name in sorted(os.listdir(root)):
                group = root / name
                if group.is_dir():
                    cwd = _grok_group_cwd(group)
                    if cwd:
                        out.append((cwd, group))
                    else:  # a .cwd unreadable or gone: its sessions could be anyone's
                        why = why or f"{group} names no working directory"
        except OSError as e:
            why = why or f"{root} unreadable ({e.strerror or e})"
    return out, why


def _grok_cwds(repo: "Path | str") -> list[tuple[Path, "str | None"]]:
    """(group dir, worktree name or None) for the repo itself and each Claude-layout worktree
    under it — the dirs the other backends find — in every Grok home."""
    me = str(Path(repo).resolve())
    wt_dir = me + "/.claude/worktrees/"
    out = []
    for cwd, group in sorted(grok_groups()[0]):
        if cwd == me:
            out.append((group, None))
        elif cwd.startswith(wt_dir) and "/" not in cwd[len(wt_dir):]:
            out.append((group, cwd[len(wt_dir):]))
    return out


def _grok_is(pid: int) -> bool:
    """Whether pid is a Grok Build process. comm is the name it was started by, cut to 15
    characters: grok through the install's link, grok-linux-x86_ by the binary's own path,
    agent through the install's other link (bin/agent) — so the binary itself is asked too."""
    comm = _comm(pid)
    if comm == GROK_COMM or comm.startswith("grok-"):
        return True
    try:
        return os.path.basename(os.readlink(f"/proc/{pid}/exe")).startswith("grok-")
    except OSError:
        return False


def _grok_argv(pid: int) -> "list[str] | None":
    """The pid's argv when it is a Grok Build process, else None."""
    if not _grok_is(pid):
        return None
    return _argv(pid) or None


def _grok_role(argv: list[str]) -> str:
    """session, leader (`grok agent leader`: the daemon other clients share, which keeps a
    session running after its client quits, in no cwd of the session's) or tool (`grok
    leader …`, which manages leaders). The subcommand is the first word after the binary."""
    if argv[1:3] == ["agent", "leader"]:
        return "leader"
    if argv[1:2] == ["leader"]:
        return "tool"
    return "session"


def _grok_cwd(pid: int, argv: list[str]) -> str:
    """The session's working directory: `--cwd <dir>` where the command line names one, else the process's."""
    try:
        here = _proc_cwd(pid)
    except OSError:
        here = ""
    for i, a in enumerate(argv):
        given = a[len("--cwd="):] if a.startswith("--cwd=") else (argv[i + 1] if a == "--cwd" and i + 1 < len(argv) else None)
        if given:
            return _codex_key(os.path.join(here, given)) if given.startswith("/") or here else ""
    return here


def _grok_open_rows(homes: list[Path]) -> "tuple[list[tuple[Path, dict]], list[str]]":
    """Each home's active_sessions.json rows, as (the file, row), and its blind lines: a file
    that cannot be read, is not JSON, or is not a list. A missing file is no open session."""
    rows: list[tuple[Path, dict]] = []
    blind: list[str] = []
    for home in homes:
        reg = home / GROK_OPEN
        try:
            listed = read_json(reg.read_text(encoding="utf-8"))
        except FileNotFoundError:
            continue
        except (OSError, ValueError) as e:
            blind.append(f"grok sessions: {reg} unreadable ({e})")
            continue
        if not isinstance(listed, list):
            blind.append(f"grok sessions: {reg} is not a list of open sessions")
            continue
        rows += [(reg, r) for r in listed]
    return rows, blind


def _grok_rows_by_proc(procs: dict[int, list[str]], leaders: list[int]) -> "tuple[dict[tuple[int, int], list[dict]], list[str]]":
    """The open-session rows of each running Grok Build process, by (pid, start), and the blind lines of the rows that
    name none."""
    rows, blind = _grok_open_rows(grok_homes(procs, leaders))
    by_proc: dict[tuple[int, int], list[dict]] = {}
    for reg, row in rows:
        pid, start = (row.get("pid"), row.get("pid_start")) if isinstance(row, dict) else (None, None)
        if not (isinstance(pid, int) and isinstance(start, int)):
            blind.append(f"grok sessions: {reg} holds a row naming no pid and pid_start ({str(row)[:80]})")
        elif pid in procs and _proc_start_ticks(pid) == start:
            by_proc.setdefault((pid, start), []).append(row)
        elif pid not in leaders:  # a leader's own rows are its line's
            blind.append(f"grok sessions: {reg} lists session {row.get('session_id')} (pid {pid}), "
                         "which /proc does not show running")
    return by_proc, blind


def _grok_roots(procs: dict[int, list[str]]) -> dict[int, list[int]]:
    """The processes that are one session each, by its root: a grok child of one in the same cwd is folded into it."""
    roots: dict[int, list[int]] = {}
    for pid in sorted(procs):
        root, cwd = pid, _grok_cwd(pid, procs[pid])
        while (parent := _ppid(root)) in procs and parent != root and _grok_cwd(parent, procs[parent]) == cwd:
            root = parent
        roots.setdefault(root, []).append(pid)
    return roots


def _grok_named(root: int, here: str, held: list[dict]) -> list[tuple[str, str]]:
    """The (id, cwd) of each session the process ``root`` holds, each once: its rows', and one in ``here``, the
    directory /proc shows, where no row names that. A row whose own directory is none directory() takes is in ``here`` (TD-545)."""
    named: list[tuple[str, str]] = []
    for row in held:
        sid, given = first_str(row.get("session_id")) or f"grok:{root}", directory(row)
        cwd = _codex_key(given) if given else here
        if (sid, cwd) not in named:
            named.append((sid, cwd))
    if not held or here and _codex_key(here) not in {cwd for _, cwd in named}:
        named.append((f"grok:{root}", here))  # the directory /proc shows is never dropped
    return named


def grok_live() -> "tuple[list[dict], list[str]]":
    """Running Grok Build sessions, from /proc, and what keeps the answer partial. A grok
    process (a grok child of one in the same cwd folded into it) is one item for each row its
    home's active_sessions.json holds for it (same pid and pid_start), with the row's id and
    cwd — one TUI may hold several sessions — and a grok:<pid> item in /proc's cwd when no
    row names that directory. comm and the binary are the identity test, so another program
    named grok reads as a session: the guard then warns once too often, never too seldom.
    A running leader may hold sessions whose clients have quit, in directories /proc does not
    show, and a row naming a process /proc does not show running means the same: both are blind. So is
    a process whose directory neither a row, its command line nor /proc names (this user's alone)."""
    found = _grok_procs()
    if found is None:
        return [], ["grok sessions: /proc unreadable"]
    procs, leaders = found
    blind = [f"grok sessions: a leader (pid {p}) is running, and the sessions it holds name no directory /proc shows"
             for p in leaders]
    by_proc, partial = _grok_rows_by_proc(procs, leaders)
    blind += partial
    out = []
    for root, pids in sorted(_grok_roots(procs).items()):
        held = [row for p in sorted(pids, key=lambda p: p != root)
                if (ticks := _proc_start_ticks(p)) is not None for row in by_proc.get((p, ticks), ())]
        named = _grok_named(root, _grok_cwd(root, procs[root]), held)
        if not all(cwd for _, cwd in named):
            blind += _hidden("grok", root)
        out += [{"tool": "grok", "id": sid, "pid": root, "cwd": cwd, **_started(root)} for sid, cwd in named if cwd]
    return out, blind


# The tools whose sessions the processes alone name, each asked with the look; Grok Build reads its own.
_PROC_BACKENDS = {"codex": codex_live, "gemini": gemini_live, "grok": lambda _procs: grok_live()}


def _grok_text(content: object) -> str:
    """An update's text: a {type: text, text} block, or a list of {type: content, content: {…}} wrappers."""
    if isinstance(content, dict):
        if isinstance(content.get("content"), dict):
            return _grok_text(content["content"])
        return str(content.get("text") or "") if content.get("type") == "text" else ""
    if isinstance(content, list):
        return "\n".join(t for t in (_grok_text(c) for c in content) if t)
    return ""


def _grok_time(v: object) -> "datetime | None":
    """A time as Grok Build writes it, an ISO string or seconds, with a zone; None where it is neither."""
    from datetime import datetime, timezone
    try:
        if isinstance(v, str):  # nanoseconds on 1.0.77: fromisoformat takes six digits at most
            d = datetime.fromisoformat(re.sub(r"(\.\d{6})\d+", r"\1", v.replace("Z", "+00:00")))
        elif isinstance(v, (int, float)):
            d = datetime.fromtimestamp(v, tz=timezone.utc)
        else:
            return None
    except (ValueError, OverflowError, OSError):
        return None
    return d if d.tzinfo else d.replace(tzinfo=timezone.utc)


def _grok_summary(path: Path) -> dict:
    """The summary.json beside a session's log; {} where there is none that reads."""
    try:
        summary = read_json((path.parent / GROK_SUMMARY).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return summary if isinstance(summary, dict) else {}


def _grok_add(info: dict, rec: dict, before: "tuple[object, str]") -> "tuple[object, str]":
    """Take what one record adds to grok_scan()'s info. ``before`` and the answer: the last update's kind, and the agent
    message so far, whose chunks are joined while no other update comes between them."""
    params = rec.get("params")
    up = params.get("update") if isinstance(params, dict) else None
    if not isinstance(up, dict):
        return before
    kind_was, msg = before
    kind, text = up.get("sessionUpdate"), _grok_text(up.get("content"))
    if kind == "user_message_chunk" and not info["first_user"] and text.strip():
        info["first_user"] = text
    elif kind == "agent_message_chunk" and text:
        msg = msg + text if kind_was == kind else text
        if msg.strip():
            info["last_assistant"] = msg
    return kind, msg


def grok_scan(path: Path) -> "dict | None":
    """One session's updates.jsonl: its id is its directory's name, its start summary.json's
    created_at (else the first record's time), `last` the newest record's time, the first
    user prompt and the last agent message (chunks of one message joined)."""
    from datetime import datetime, timezone
    info = {"id": path.parent.name, "file": path, "start": None, "last": None, "first_user": "", "last_assistant": "",
            "summary": ""}
    first = last = None
    said: tuple[object, str] = (None, "")
    try:
        for _, rec in _objects(path):
            ts = rec.get("timestamp")
            if isinstance(ts, (int, float)) and not isinstance(ts, bool):
                first = ts if first is None else first
                last = ts
            said = _grok_add(info, rec, said)
        mtime = path.stat().st_mtime
    except OSError:
        return None
    summary = _grok_summary(path)
    if isinstance(summary.get("session_summary"), str):
        info["summary"] = summary["session_summary"]
    start = _grok_time(summary.get("created_at")) or _grok_time(first)  # an ISO string, as the other backends give it
    info["start"] = start.strftime("%Y-%m-%dT%H:%M:%SZ") if start else None
    info["last"] = _grok_time(last) or datetime.fromtimestamp(mtime, tz=timezone.utc)
    if not (info["first_user"] or info["last_assistant"]):
        return None
    return info


def grok_format_note() -> "str | None":
    """TD-050's canary for Grok Build (read on 1.0.77): every session group must name a cwd
    (URL-encoded, or a .cwd file), and the newest settled session's summary.json must parse
    as an object carrying created_at. Silent when there is no session yet."""
    root, now, bad = _grok_dir("sessions"), time.time(), []
    try:
        groups = [g for g in root.iterdir() if g.is_dir()]
        if any(_grok_group_cwd(g) is None for g in groups):
            bad.append(f"a session group under {root} names no working directory")
        settled = sorted(((s.stat().st_mtime, s) for g in groups for s in g.iterdir()
                          if s.is_dir() and now - s.stat().st_mtime >= REGISTRY_SETTLE_S), reverse=True)
    except OSError:
        return None  # unreadable is the store's blind line, not a format change
    if settled:
        newest = settled[0][1]
        try:
            summary = read_json((newest / GROK_SUMMARY).read_text(encoding="utf-8"))
            ok = isinstance(summary, dict) and "created_at" in summary
        except (OSError, ValueError):
            ok = False
        if not ok:
            bad.append(f"the newest session ({newest}) has no {GROK_SUMMARY} carrying created_at")
    if not bad:
        return None
    return ("⚠ Grok Build's session files have moved on (read on 1.0.77): " + "; ".join(bad)
            + " — until the scripts are updated, the session index and the sweep row may miss Grok sessions.")


# ----------------------------------------------------------------------------------------
# The Claude backend (moved from check_anchor.py and list_sessions.py, TD-100)
# ----------------------------------------------------------------------------------------

# A registry pid must belong to a process that plausibly IS its Claude Code
# session. Claude Code's own comm varies by install (native binary vs. a node
# launcher), so this is an allowlist of plausible names, not an identity test —
# its job is only to reject the obvious impostors a recycled pid produces (bash,
# python, vite, sleep). Widen it rather than narrowing it: a name missing here
# resurrects the false-conflict bug this filter exists to kill.
CLAUDE_COMM = "claude"
SESSION_COMMS = {CLAUDE_COMM, "node"}

# Clock skew allowance between the entry's startedAt (wall clock, written by the
# session process) and the process start derived from /proc. Both come from the
# same kernel, so the real spread is sub-second; this is slack, not a threshold.
START_SKEW_SEC = 120


def _proc_start_ticks(pid: int) -> int | None:
    """Field 22 of /proc/<pid>/stat — process start in clock ticks since boot.

    Raw ticks, deliberately unconverted: this is the unit the registry records,
    and comparing raw values avoids every rounding and clock-correction question
    that converting to wall-clock introduces.
    """
    stat_ = _proc_stat(pid)
    try:
        return int(stat_[1][19]) if stat_ else None
    except (ValueError, IndexError):
        return None


def _proc_start_epoch(pid: int) -> float | None:
    """Wall-clock start time of PID, or None if it can't be determined.

    btime in /proc/stat is the boot epoch; both it and the tick count are
    host-kernel values readable from inside a container, which is precisely the
    case this exists to serve.
    """
    ticks = _proc_start_ticks(pid)
    if ticks is None:
        return None
    try:
        hz = os.sysconf("SC_CLK_TCK")
        btime = None
        for line in Path("/proc/stat").read_text(encoding="ascii", errors="replace").splitlines():
            if line.startswith("btime "):
                btime = int(line.split()[1])
                break
        if btime is None or not hz:
            return None
        return btime + ticks / hz
    except (OSError, ValueError, AttributeError):
        return None


def _entry_proc_start(entry: dict) -> int | None:
    """The entry's recorded procStart in clock ticks (Claude Code writes it as a string)."""
    try:
        return int(entry["procStart"])
    except (KeyError, TypeError, ValueError, OverflowError):  # OverflowError: Infinity, which Python reads from JSON (TD-541)
        return None


def started_at(entry: dict) -> "datetime | None":
    """An item's or a registry row's startedAt (epoch ms), None where it is no number or a number that is no date (TD-541)."""
    from datetime import datetime, timezone
    ms = entry.get("startedAt")
    try:
        return datetime.fromtimestamp(ms / 1000, tz=timezone.utc) if isinstance(ms, (int, float)) else None
    except (OverflowError, ValueError, OSError):
        return None


def directory(entry: dict) -> str:
    """An item's or a registry row's cwd where it is an absolute path, else "": a value of another type, or a string no
    path can hold (a NUL, half of a surrogate pair that stands for no byte), stops whoever asks the disk about it, and a
    relative one names a different place to each reader (TD-541)."""
    cwd = first_str(entry.get("cwd")) or ""
    try:
        return cwd if os.path.isabs(cwd) and b"\0" not in os.fsencode(cwd) else ""
    except UnicodeEncodeError:
        return ""


def _pid_is_dead(entry: dict) -> bool:
    """True only when the entry's pid is POSITIVELY not this session's process.

    Undeterminable cases return False (keep the entry) — a guard that stays
    quiet is worse than one that occasionally warns twice.
    """
    pid = _entry_pid(entry)
    if pid is None:
        return False  # no pid recorded — nothing to disprove
    if not procfs_available():
        # No procfs at all (macOS, some sandboxes): a missing /proc/<pid> proves
        # nothing, and reading it as "dead" silenced the guard and made every
        # worktree look idle to the reaper (TD-043). Undeterminable — keep it.
        return False
    if not os.path.exists(f"/proc/{pid}"):  # Path.exists() raises on older Pythons where the number makes the path too long
        return True  # stale registry entry (same-namespace case)

    # PRIMARY, and exact: the registry records procStart in the same units and
    # epoch as /proc/<pid>/stat field 22, so equality identifies the SAME
    # PROCESS rather than merely a plausible one. Both values come from the one
    # kernel, so this is namespace-independent, and it needs neither the comm
    # allowlist nor btime — no wall-clock conversion means no exposure to a
    # post-boot clock correction shifting derived start times. Present on every
    # entry from Claude Code versions in circulation; the heuristics below exist
    # only for entries that predate the field.
    recorded = _entry_proc_start(entry)
    actual = _proc_start_ticks(pid)
    if recorded is not None and actual is not None:
        return recorded != actual

    # FALLBACK, in order of strength. Start time is checked first and decides on
    # its own: the session writes its own registry entry, so its process always
    # predates the entry, and a process that started after it took the pid later.
    started = started_at(entry)
    proc_start = _proc_start_epoch(pid)
    if started is not None and proc_start is not None:
        return proc_start > started.timestamp() + START_SKEW_SEC

    # Weakest, and only when nothing better is available: an unrecognized comm.
    # Deliberately last — comm is an allowlist, and /proc/<pid>/comm truncates at
    # 15 chars, so a future Claude Code launched under a different name would be
    # judged dead here and the guard would stop reporting real conflicts. That
    # silent-permissive direction is why this never runs while procStart or a
    # usable start time is available.
    try:
        comm = Path(f"/proc/{pid}/comm").read_text(encoding="ascii", errors="replace").strip()
    except OSError:
        comm = ""
    return bool(comm) and comm not in SESSION_COMMS


def procfs_available() -> bool:
    """Whether this host has a procfs to judge liveness by (TD-043)."""
    return Path("/proc/self").exists()


def live_sessions() -> list[dict]:
    """The registry's rows, in every home, whose process is not shown to have ended."""
    out = []
    for f in (f for reg in _claude_dirs("sessions")[0] for f in reg.glob("*.json")):
        try:
            obj = read_json(f.read_text(encoding="utf-8", errors="replace"))
        except (ValueError, OSError):  # a number too long to read is a ValueError of its own (TD-540)
            continue
        if not isinstance(obj, dict) or "sessionId" not in obj:
            continue
        if _pid_is_dead(obj):
            continue
        out.append(obj)
    return out


def _claude_rows() -> dict[int, dict]:
    """The live registry rows by pid. Where two homes hold one for a pid, the one whose procStart is the
    process's wins: only that is exact (_pid_is_dead())."""
    out: dict[int, dict] = {}
    for row in live_sessions():
        pid = _entry_pid(row)
        if pid is not None and (pid not in out or _entry_proc_start(out[pid]) is None):
            out[pid] = row
    return out


# argv[0] of a Claude Code started by its versioned path, whose comm is then the version. It runs the same
# program as a search tool under that tool's name, which this does not match.
CLAUDE_BY_VERSION_RE = re.compile(r"/claude/versions/[^/]+$")


def _is_claude(pid: int, comm: str, rows: dict[int, dict]) -> bool:
    """Whether a process is Claude Code: by its name, by a live registry row (an install whose comm is node),
    or by the path it was started by."""
    return comm == CLAUDE_COMM or pid in rows or bool(CLAUDE_BY_VERSION_RE.search((_argv(pid) or [""])[0]))


def _claude_id(row: dict, pid: object) -> str:
    """A running Claude Code's id: its registry row's, where that is a usable string, else claude:<pid> (TD-538)."""
    return first_str(row.get("sessionId")) or f"claude:{pid}"


def claude_live(procs: list[Proc]) -> "tuple[list[dict], list[str]]":
    """The Claude Code sessions among the processes, and the ones whose directory cannot be read. The
    process says where it works; its registry row, where it has one, gives the id and the start time, and
    the directory of a process that hides its own. With no row, or no usable id in it, the id is claude:<pid>, and a
    process whose child is Claude Code in the same directory is a wrapper script, not a session."""
    rows = _claude_rows()
    mine = {p.pid: p for p in procs if _is_claude(p.pid, p.comm, rows)}
    wrappers = {p.ppid for p in mine.values()
                if p.ppid in mine and p.ppid not in rows and p.cwd is not None and mine[p.ppid].cwd == p.cwd}
    out: list[dict] = []
    blind: list[str] = []
    for pid, p in sorted(mine.items()):
        if pid in wrappers:
            continue
        row = rows.get(pid, {})
        cwd = p.cwd or directory(row)
        if not cwd:
            blind += _hidden("claude", pid)
            continue
        out.append({**_started(pid), **row, "tool": "claude", "id": _claude_id(row, pid), "pid": pid, "cwd": cwd})
    return out, blind


REGISTRY_SETTLE_S = 5  # a registry file younger than this may still be being written


def registry_format_note() -> str | None:
    """TD-050 canary: the session registry is an undocumented Claude Code internal
    (verified against Claude Code 2.1.280). When the NEWEST settled entry does not parse as
    a session, its id a string, the format moved — and a session's id, the directory of a process that hides
    its own and a session whose process is named node are lost without a word (with no /proc,
    every session is). Judged on the newest
    file older than REGISTRY_SETTLE_S, never on this session's own entry (written as the
    session starts, racing the hooks) and never on "any file parses" (one stale entry in the
    old format would mask a change forever); a file younger than that may be mid-write. Each
    home's registry is judged by itself: the logins may run different versions."""
    return next((n for n in map(_registry_note, _claude_dirs("sessions")[0]) if n), None)


def _registry_note(reg: Path) -> str | None:
    now = time.time()
    try:
        settled = sorted(((f.stat().st_mtime, f) for f in reg.glob("*.json")
                          if now - f.stat().st_mtime >= REGISTRY_SETTLE_S), reverse=True)
    except OSError:
        return None
    if not settled:
        return None
    newest = settled[0][1]
    try:
        obj = read_json(newest.read_text(encoding="utf-8", errors="replace"))
        if isinstance(obj, dict) and first_str(obj.get("sessionId")) and "pid" in obj:
            return None
    except (ValueError, OSError):
        pass
    return (f"⚠ the newest entry in Claude Code's session registry ({newest}) does not read as a "
            "session — its format may have changed (verified against 2.1.280). Until the scripts are updated, "
            "the anchor guard and list_sessions cannot name a session's id, or see one whose process is named node; "
            "on a machine with no /proc they see none.")


def _ancestor_pids() -> set[int]:
    """Pids identifying THIS session: us up to our own Claude Code process, via /proc.

    The hook runs as a descendant of that process, so the session that
    spawned it is always an ancestor. The walk stops at (and includes) the
    first ancestor that is Claude Code by live()'s own test (or codex, TD-102) — that one is
    our session; anything ABOVE it is foreign, possibly a different session that spawned the
    shell this one was started from, and excluding it would silently suppress
    a genuine conflict. If no such ancestor is identifiable (no /proc, or a hook run
    before a node install's registry row is written), the walk runs to the top — over-inclusive
    fallback, trading the rare nested-session false negative for never regressing the
    /resume fix. On systems without /proc entirely it is just our own pid — the
    pre-fix behavior, never worse.
    """
    rows = _claude_rows()
    pids: set[int] = set()
    for pid in _ancestors():
        pids.add(pid)
        comm = _comm(pid)
        if pid != os.getpid() and (comm == CODEX_COMM or _is_claude(pid, comm, rows)):
            break  # our own session process — its ancestors are not us
    return pids


def _entry_pid(s: dict) -> int | None:
    pid = s.get("pid")
    if pid is None:
        return None
    try:
        return int(pid)
    except (TypeError, ValueError, OverflowError):  # OverflowError: Infinity, as in _entry_proc_start()
        return None


# Claude Code's own rule (TD-11), read from its bundle (2.1.283: `k`, `qx`, `Le`, `KJ`):
#   n = path.replace(/[^a-zA-Z0-9]/g, "-")      # per UTF-16 code unit
#   n.length <= 200 ? n : n.slice(0, 200) + "-" + Math.abs(javaHash(path)).toString(36)
# Parity (§7): check_claude_memory.sh's ENCODED calls this function for any path its sed
# fast path cannot get right (non-ASCII, or past the cap); tests/test_list_sessions.sh
# holds the expectations, taken from that JS run under node. Not modelled: Claude Code's
# CLAUDE_CODE_PROJECT_DIR_NAME override (honoured only with CLAUDE_CONFIG_DIR set), and
# a caller passing a Path has already had `//` collapsed, where the JS sees the raw string.
PROJECT_DIR_MAX = 200


def munge(path: Path) -> str:
    """Path -> Claude Code's project-dir name.

    Claude Code replaces every non-alphanumeric character with '-', not just
    '/' and '.'. Spelling out only those two silently loses any repo whose path
    contains '_' (or anything else): /workspaces/my_repo lives in
    ~/.claude/projects/-workspaces-my-repo, and the two-replace version
    looked for -workspaces-my_repo, found nothing, and reported "no
    project dirs" — indistinguishable from a repo that genuinely has no
    sessions. The character class is a superset of the old behavior ('-' maps
    to itself), so it changes nothing for paths that already worked.

    JavaScript strings are UTF-16, so the replace counts code units: an accented
    letter (NFC) is one '-', a decomposed one is its base letter plus one '-', and a
    character outside the BMP (an emoji) is TWO. A name past 200 units is cut there
    and suffixed with a base-36 hash of the whole path (TD-11).
    """
    s = str(path)
    units = s.encode("utf-16-le", "surrogatepass")
    out = "".join(c if c.isascii() and c.isalnum() else "-" * (len(c.encode("utf-16-le", "surrogatepass")) // 2)
                  for c in s)
    if len(out) <= PROJECT_DIR_MAX:
        return out
    h = 0
    for i in range(0, len(units), 2):   # Java's String.hashCode, as int32
        h = (h * 31 + int.from_bytes(units[i:i + 2], "little")) & 0xFFFFFFFF
    h = abs(h - (1 << 32) if h >= 1 << 31 else h)
    digits = ""
    while True:
        h, r = divmod(h, 36)
        digits = "0123456789abcdefghijklmnopqrstuvwxyz"[r] + digits
        if not h:
            break
    return f"{out[:PROJECT_DIR_MAX]}-{digits}"


def project_dirs(repo: Path) -> list[Path]:
    """The repo's own project dir plus worktree-variant dirs, in every Claude home."""
    me = munge(repo)
    dirs = []
    for base in _claude_dirs("projects")[0]:
        if (base / me).is_dir():
            dirs.append(base / me)
        # worktrees live under <repo>/.claude/worktrees/<name> → munged prefix match
        dirs += [d for d in base.iterdir() if d.is_dir() and d.name.startswith(me + WORKTREE_MARKER)]
    return dirs

# Claude Code's own worktree layout, <repo>/.claude/worktrees/<name>, munged
WORKTREE_MARKER = "--claude-worktrees-"


# --- who is running this: the attestation a gate route asks for (TD-218; ledgerboard's target design §1.1, §3.1)

AO_TIMEOUT = 20  # s for `ao status --json`; a host that cannot answer in that refuses (fail closed)


def person_session_refusal(env: "dict | None" = None) -> "str | None":
    """Why the running process may not lift, reassign or override a gate — None when it may. Only a session a
    person started and is driving writes one (target design §3.1, *Who may do any of this*): with no
    ``SHIFTLEAD_SESSION`` in the environment this is a person's own terminal, and it passes; with one, that
    record in ``ao status --json`` must be the person's own (``by_person`` true, ``unattended`` false, no seat,
    no controllers), and when ``ao`` cannot answer, or does not know the record, it is refused (fail closed).

    It is forgeable — ``env -u SHIFTLEAD_SESSION`` passes it — and is no proof of who ran it: what catches a
    forged lift is review of the diff and the merge gate's tripwire (check_cadence.py's gates row), as the
    design says. It keeps an unattended session that follows its brief from lifting a person's gate."""
    sid = (os.environ if env is None else env).get("SHIFTLEAD_SESSION", "").strip()
    if not sid:
        return None
    try:
        r = subprocess.run(["ao", "status", "--json"], capture_output=True, text=True, timeout=AO_TIMEOUT,
                           check=False)
    except (OSError, subprocess.TimeoutExpired) as e:
        return f"SHIFTLEAD_SESSION is {sid}, and `ao status --json` could not run ({e.__class__.__name__})"
    try:
        records = read_json(r.stdout) if r.returncode == 0 else None
    except ValueError:
        records = None
    if isinstance(records, dict):
        records = records.get("sessions")
    if not isinstance(records, list):
        return f"SHIFTLEAD_SESSION is {sid}, and `ao status --json` gave no session list (exit {r.returncode})"
    rec = next((x for x in records if isinstance(x, dict) and x.get("id") == sid), None)
    if rec is None:
        return f"SHIFTLEAD_SESSION is {sid}, which `ao status --json` does not list"
    why = [w for w, bad in (("not started by a person", rec.get("by_person") is not True),
                            ("unattended", rec.get("unattended") is not False),
                            ("holds a seat", bool(rec.get("seat"))),
                            (f"has controllers ({', '.join(map(str, rec.get('controllers') or []))})",
                             bool(rec.get("controllers")))) if bad]
    if why:
        return f"session {sid} is {'; '.join(why)} — only a person's own session lifts a person's gate"
    return None


def _answers_gate_added(decided: "date", since: "date | None", ends: "list[str]") -> bool:
    """Whether an answer the board dates ``decided`` can be to the gate the Log dates ``since`` (None: no line, so
    any answer can). The board is dated by the local clock and the ledger by the UTC day (ledgerboard's SPEC), so
    west of UTC a gate added in the evening carries the next day's date, and a press that same evening reads a day
    older than the gate (TD-338). The earliest day an answer can carry is therefore this machine's local day at
    00:00 UTC of ``since``: ``since`` itself at or east of UTC, the day before it west. That one earlier day is
    refused where the Log ends an earlier round of the same gate, by a lift or a reassign (``ends``, UTC days), on
    that day or later: the answer may be that round's."""
    from datetime import datetime, timezone
    if since is None or decided >= since:
        return True
    first = datetime(since.year, since.month, since.day, tzinfo=timezone.utc).astimezone().date()
    return decided >= first and not any(d >= decided.isoformat() for d in ends)


def recorded_answer(root: "Path | str", entry_text: str, gate: str, label: str, ref: str,
                    board_rel: str = "docs/user_attention.md") -> "str | None":
    """Where the person recorded the answer ``label`` to this entry's ``gate`` (``decision (<p>)``) — None when
    nowhere (TD-260, ShiftLead TD-1796). A session ``person_session_refusal()`` refuses may still lift a gate
    whose person has already answered it: a button press on the Queue is the person's act, and the session that
    applies it carries out their recorded answer rather than deciding anything. The record read is this repo's
    board at ``ref`` (origin's default branch), never the working tree, so a session's own uncommitted or
    unmerged edit is not evidence — read whole through ledgerboard's ``load_board()`` (v3.0, TD-263: its directory
    where the tree holds one, else ``board_rel``, a v2 board or the stub naming the directory): an **open** ``decide`` item — the work order not yet carried out — whose
    Context names the entry (a bare ``TD-n``, or ``TD-n`` and this gate, or the entry's ``Part of`` parent with
    the entry among its ``Parts:``), whose ``Decided:`` answer is ``label``, whose ``(by …)`` is the gate's
    person, and whose date is not before the gate's last ``gate added`` Log line (where the Log has one;
    ``_answers_gate_added()`` compares the board's local day with the Log's UTC day, TD-338), so an answer to an
    earlier round of the same gate is not replayed. The Queue's two writes land such an item: a
    decide on a gate's item that leaves the gate to a session (ShiftLead's board write-back) and its answer to
    an entry that waits on the person (a decided line, ``Context:`` the bare id). Returns the record in words,
    for the Log.

    Forgeable as the attestation is: an item hand-written as decided and merged would pass. What catches that is
    the merge gate's tripwire and review of the PR that put it on the default branch."""
    import ledgerboard as LB  # the board format, defined once (a sibling package; ledger.py imports it too)
    gate_m = re.fullmatch(r"decision \((?P<who>[^)]+)\)", " ".join(gate.split()))
    if not gate_m:
        return None
    person = gate_m.group("who").strip().lower()
    want = " ".join(label.split()).lower()
    import ledger as L  # the tree reader (git_io), imported here: ledger.py imports this module
    io = L.git_io(Path(root), ref, "docs")
    if io is None:
        return None
    try:
        ent = LB.entries(entry_text)[0]
        num = LB._num(ent["id"])
        parent, _ = LB.parse_part_of(ent["part_of_raw"])
        since = LB.gate_added(entry_text, gate)
        key = LB._gate_key(gate)
        ends = [r["date"] for r in LB.log_lines(entry_text) if r["kind"] in ("gate-lifted", "gate-reassigned") and r["date"]
                and LB._gate_key(r["gate"]) == key]
        board = LB.load_board(LB.BOARD_DIR if io[0](LB.BOARD_DIR) is not None else board_rel, *io)
        items = board.items   # open items only: a closed one was carried out already
    except (LB.Refused, ValueError, IndexError, KeyError):
        return None
    for it in items:
        if it.kind != "decide" or not it.decided or (it.decided_by or "").strip().lower() != person:
            continue
        if " ".join(it.decided[0].split()).lower() != want or not _answers_gate_added(it.decided[1], since, ends):
            continue
        ref_, g = LB._item_gate(it)
        if ref_ is None or "#" in ref_ or (g is not None and LB._gate_key(g) != key):
            continue
        named = LB._num(ref_) == num
        part = (g is not None and parent is not None and "#" not in parent and LB._num(ref_) == LB._num(parent)
                and any("#" not in p and LB._num(p) == num for p in it.parts if p))
        if named or part:
            return (f"{it.decided_by}'s answer {it.decided[0]!r} ({it.decided[1].isoformat()}) on the board item "
                    f"{it.id} {it.words[:60]!r}, at {ref}")
    return None
