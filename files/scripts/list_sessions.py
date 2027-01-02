#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/list_sessions.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""Index of agent sessions for one or more repos — richer than /resume's blurbs.

Reads each given repo's transcripts (its own and its worktrees') through the session
adapter, agent_sessions.py (TD-100). For Claude Code these are the JSONL files under its
per-project dirs. It prints one block per session: id, start, last activity, git branch,
how it STARTED (first real user message), how it ENDED (last assistant text), the latest
compaction RECAP and session slug when present (more relevant when a session starts or
ends with a slash command or harness noise), an ACTIVE-NOW flag from the adapter's live
sessions, the directory the session ran from (the repo checkout or its worktree — this is
what distinguishes repos in a combined index), and the session's open items on
that repo's docs/user_attention.md (flagged, with the item text listed in the
session's details). In a moved repo (its ledger declares `Ledgerboard: 4`, cadence.md §3.3)
a question or a step for the person is on a ledger entry, which this index does not read, since
an entry seldom names the session that asked: no session is marked for one, and the legend names
each such repo (TD-438).

The index is generated on demand from the transcripts — never maintained by
hand — so it is always current and covers crashed/disconnected sessions too.

Usage:
    list_sessions.py [--repo PATH]... [--roster] [--mentioning PATH]... [--limit N] [--days N]
                     [--chars N] [--format text|md] [--tail N]
    list_sessions.py --homes

--repo is repeatable: pass each repo that runs sessions on this machine to get
one combined, recency-sorted index (e.g. --repo ~/proj-a --repo ~/proj-b).
--roster adds every repo on this machine's roster (cadence.md §9).

--mentioning PATH (repeatable, TD-28) keeps only the sessions whose transcript
names that repo's path (absolute, or ~/-relative) — work on repo A routinely
happens from a session running in repo B, and its transcript lives under B.
`--roster --mentioning <this repo>` lists the candidates from every repo on the
machine. Three signals make a candidate, each named on the session's `via:` line:
the transcript names the repo's path or any of its worktrees'; the session started
in a worktree of the repo outside the repo's dir (its transcripts are scanned too);
or the transcript names a commit of the repo (any ref) made while the session ran.
Each is a heuristic: it surfaces candidates for a person or the sweeping session to
judge; it decides nothing.

--tail N prints each session's last N messages whole, the person's and the agent's and an error that came
in place of a reply, and the list of steps the tool kept, in place of the blurbs (TD-510): what the deep
stranded-work sweep reads, the same for each tool the adapter knows (session_tail.py). With it, --limit counts
the sessions of each directory of each tool, not of the whole index, so that a busy tool hides no other's; the
last lines say how many of each tool's were printed and how many it left out, and the first name each transcript
that could not be read. Send it to a file: it is long.

--homes lists no session: it prints every folder that past sessions are looked for in, for each tool and each
login (TD-512, cadence.md §9.20): first the path of this machine's tool-homes.json and whether it is there, then a
line for each home with where it was named and "read", "empty" or why it cannot be read, and last a "cannot see"
line for each reason that the answer may be short, whatever the `agents` setting lists. It says nothing of a tool
that `agents` leaves out and that is not on this machine.

--format text (default) prints terminal-friendly blocks; --format md renders a
markdown overview table plus per-session detail sections (what the
generate_session_index.sh cron wrapper writes to docs/session_index.md).

Resume a listed session with the line each block prints (Claude Code: claude --resume <session-uuid>;
Gemini CLI: gemini --resume <session-uuid>, run from the directory the block names; Codex:
codex resume <session-uuid>; Grok Build: grok --resume <session-uuid>, run from the directory the
block names). The line of a session in another home than the tool's default names that home first.
A tool the `agents` setting lists that the adapter cannot read is named on stderr, not skipped.
"""

import argparse
import os
import re
import subprocess
import sys
from collections import Counter
from datetime import datetime, timedelta, timezone
from pathlib import Path

# Where sessions and transcripts live is the session adapter's (TD-100): the Claude backend
# — munge(), its project dirs, the live registry — is agent_sessions.py beside this script.
# munge and project_dirs are re-exported: check_claude_memory.sh and the tests call them here.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import agent_sessions
import session_homes
from agent_sessions import PROJECT_DIR_MAX, munge, project_dirs  # noqa: F401
from ledgerboard import load_board  # sibling SYNC package (TD-263)
from nudge_user_attention import (
    declares_moved,  # the one reading of what a moved repo is (TD-438)
    read_registry,  # the roster's one parser (TD-366)
)
from session_tail import is_harness_noise, stores_unread, tail_lines, unreadable


def short_path(p: Path) -> str:
    """Home-relative display form (~/repo, ~/repo/.claude/worktrees/x)."""
    s = str(p)
    home = str(Path.home())
    return "~" + s[len(home):] if s.startswith(home + "/") else s



RECAP_BOILERPLATE = re.compile(
    r"^.{0,40}(This session is being continued from a previous conversation[^:]*:|"
    r"The conversation is summarized below:?)\s*", re.DOTALL)


def _first_text(content: object) -> str:
    """Plain text from a message content field (string or block list): the first block whose text is a string (TD-523)."""
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        for block in content:
            if isinstance(block, dict) and block.get("type") == "text" and isinstance(text := block.get("text"), str):
                return text
    return ""


def _message_text(obj: dict) -> str:
    """The text of a transcript line's message: none where `message` is not an object, as in `"message": null` (TD-527)."""
    message = obj.get("message")
    return _first_text(message.get("content")) if isinstance(message, dict) else ""


def _is_real_user_text(text: str) -> bool:
    # skip harness noise and interrupts
    return bool(text.strip()) and not is_harness_noise(text) and not text.lstrip().startswith("[Request interrupted")


def _clip(text: str, n: int) -> str:
    text = " ".join(text.split())
    return text if len(text) <= n else text[: n - 1] + "…"


def _take_head(info: dict, obj: dict) -> None:
    info["start"] = info["start"] or agent_sessions.first_str(obj.get("timestamp"))
    info["branch"] = info["branch"] or obj.get("gitBranch")
    info["slug"] = info["slug"] or agent_sessions.first_str(obj.get("slug"))


def _take_line(info: dict, line: str, obj: dict | None, chars: int) -> None:
    """Take a transcript line's summary, first user message and slug into `info`, parsing it (`obj`, where it is already) only
    when its text says it holds one."""
    if '"type":"summary"' in line:
        obj = obj or _try_json(line)
        if obj and obj.get("type") == "summary":
            info["summary"] = obj.get("summary", info["summary"])
    if not info["first_user"] and '"type":"user"' in line:
        obj = obj or _try_json(line)
        if obj and obj.get("type") == "user" and not obj.get("isCompactSummary"):
            text = _message_text(obj)
            if _is_real_user_text(text):
                info["first_user"] = _clip(text, chars)
    if info["slug"] is None and '"slug":"' in line:
        obj = obj or _try_json(line)
        if obj:
            info["slug"] = agent_sessions.first_str(obj.get("slug"))


def _read_lines(path: Path, info: dict, chars: int) -> tuple[str | None, str | None]:
    """One pass over the transcript into `info`; its last assistant line and its last recap line, raw. Raises OSError."""
    last_assistant_line = last_recap_line = None
    head_budget = 200  # head fields live in the first lines; don't full-parse huge slug-less files
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            obj = None
            if head_budget > 0 and (info["start"] is None or info["branch"] is None or info["slug"] is None):
                head_budget -= 1
                obj = _try_json(line)
                if obj:
                    _take_head(info, obj)
            _take_line(info, line, obj, chars)
            if '"isCompactSummary":true' in line:
                last_recap_line = line
            if '"type":"assistant"' in line and '"type":"text"' in line:
                last_assistant_line = line
    return last_assistant_line, last_recap_line


def scan_session(path: Path, chars: int) -> dict | None:
    """Single pass over the transcript; substring-gate lines before JSON-parsing."""
    info = {
        "id": path.stem,
        "file": path,
        "last": None,
        "start": None,
        "branch": None,
        "slug": None,
        "first_user": "",
        "last_assistant": "",
        "summary": "",
        "recap": "",
    }
    try:
        info["last"] = datetime.fromtimestamp(path.stat().st_mtime, tz=timezone.utc)
        assistant, recap = _read_lines(path, info, chars)
    except OSError:
        return None  # gone between the glob and now (a session exiting): not an error

    for raw, key in ((assistant, "last_assistant"), (recap, "recap")):
        obj = _try_json(raw) if raw else None
        if obj:
            text = _message_text(obj)
            if key == "recap":
                text = RECAP_BOILERPLATE.sub("", text)
            if text.strip():
                info[key] = _clip(text, chars)

    if not (info["first_user"] or info["last_assistant"] or info["recap"]):
        return None  # empty/degenerate session file
    return info


def _clipped(s: "dict | None", chars: int) -> "dict | None":
    """Another tool's scan (agent_sessions.scan) in scan_session's shape: texts clipped,
    the keys only Claude Code writes (branch, slug, recap) empty."""
    if not s:
        return None
    return {**s, "branch": None, "slug": None, "recap": "",
            **{k: _clip(s.get(k) or "", chars) for k in ("first_user", "last_assistant", "summary")}}


def _try_json(line: str) -> dict | None:
    try:
        obj = agent_sessions.read_json(line)
    except ValueError:
        return None
    return obj if isinstance(obj, dict) else None


def active_sessions(repos: "list[Path] | tuple[()]" = ()) -> dict[str, str]:
    """session id -> cwd for currently-running sessions, from the session adapter.

    Liveness is the adapter's corroborated test (procStart first), not a bare
    /proc/<pid>, which manufactures false liveness under a bind-mounted ~/.claude (a
    reused low pid) — the index then said "already running" for a dead session nobody
    resumed (TD-043). What the adapter cannot see is named once on stderr: those
    sessions' ACTIVE-NOW flags are unknown, not false (TD-100). So is a Claude Code running in
    one of `repos` that no registry read here gives a usable id: nothing marks its session (TD-493, TD-538)."""
    seen = agent_sessions.live()
    if seen.blind:
        print(f"note: {agent_sessions.cannot_see(seen)} — ACTIVE-NOW flags are unknown.", file=sys.stderr)
    # with no /proc a row is taken as it stands, so it may hold no pid, and no directory to ask about
    unnamed = [s for s in seen.items if s["tool"] == "claude" and s["id"].startswith("claude:")
               and agent_sessions.directory(s)] if repos else []
    mains = {main_checkout(str(r)) or r for r in repos} if unnamed else set()
    for s in unnamed:
        cwd = Path(s["cwd"])
        main_ = main_checkout(s["cwd"])
        if main_ in mains if main_ else any(r == cwd or r in cwd.parents for r in repos):  # a deleted directory has no repo to ask
            print(f"note: a Claude Code (pid {s.get('pid', '?')}) is running in {short_path(cwd)}, and which session it is "
                  "cannot be told: it is not marked ACTIVE NOW.", file=sys.stderr)
    return {s["id"]: s.get("cwd", "") for s in seen.items if s.get("id")}


def _ls(path: str) -> list[str] | None:
    if not os.path.isdir(path):
        return None
    return sorted(n + "/" if os.path.isdir(os.path.join(path, n)) else n for n in os.listdir(path))


def _read(path: str) -> str | None:
    try:
        return Path(path).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None


def board_items(repo: Path) -> dict[str, list[str]]:
    """The open items of the repo's attention board, keyed by the session each names (its ``Session``'s name,
    the 8-character session id a session writes; ``on <host>`` aside), each listed by its words. The board is
    read through ledgerboard's load_board() (v3.0, TD-263): a v2 ``docs/user_attention.md``, or a v3 board's
    directory through its stub."""
    board = load_board(str(repo / "docs" / "user_attention.md"), _ls, _read)
    items: dict[str, list[str]] = {}
    for it in board.items:
        if it.session:
            items.setdefault(it.session, []).append(" ".join(it.words.split()))
    return items


def _title(s: dict) -> str:
    return s["id"][:8] + (f" — {s['slug']}" if s["slug"] else "")


def _anchor(title: str) -> str:
    """GitHub/VS Code-style anchor slug for a heading (sufficient for our titles)."""
    return re.sub(r"[^\w\- ]", "", title.lower()).replace(" ", "-")


def _session_flags(s: dict, live: dict, parked: dict) -> list[str]:
    """Status flags shared by both renderers (location is rendered separately)."""
    flags = []
    if s["id"] in live:
        flags.append("ACTIVE NOW")
    if s["id"][:8] in parked:
        flags.append("PARKED ITEMS ON BOARD")
    if s["branch"] and s["branch"] not in ("main", ""):
        flags.append(f"branch:{s['branch']}")
    return flags


def _resume(s: dict, live: dict) -> str:
    return ("already running — switch to it" if s["id"] in live
            else agent_sessions.resume_hint(s["id"], s.get("tool", "claude"), s.get("file")))


def _times(s: dict) -> tuple[str, str]:
    return (s["start"] or "?")[:16].replace("T", " "), s["last"].strftime("%Y-%m-%d %H:%M")


def _unmarked(moved: list[Path]) -> str:
    """The legend's line for the moved repos among those asked for, or "": what no flag here can say (TD-438)."""
    if not moved:
        return ""
    return (f"Not marked: a question or a step waiting on the person in {', '.join(short_path(r) for r in moved)}. It is on "
            "the repo's ledger, which this index does not read, so a session with no flag may still have asked something: "
            "/attention lists it.")


def print_text(sessions: list[dict], live: dict, parked: dict, moved: list[Path]) -> None:
    for s in sessions:
        started, last = _times(s)
        flags = _session_flags(s, live, parked)
        branch = [f for f in flags if f.startswith("branch:")]
        flags = [f for f in flags if not f.startswith("branch:")] + [s["where"]] + branch
        flag_str = f"  [{', '.join(flags)}]"
        slug = f" ({s['slug']})" if s["slug"] else ""
        print(f"● {s['id']}{slug}{flag_str}")
        print(f"  {started} → {last} UTC")
        if s["summary"]:
            print(f"  summary: {s['summary']}")
        if s["recap"]:
            print(f"  recap:   {s['recap']}")
        if s["first_user"]:
            print(f"  started: {s['first_user']}")
        if s["last_assistant"]:
            print(f"  ended:   {s['last_assistant']}")
        if s.get("via"):
            print(f"  via:     {s['via']}")
        for item in parked.get(s["id"][:8], []):
            print(f"  parked:  {_clip(item, 200)}")
        print(f"  resume:  {_resume(s, live)}")
        print()
    print(f"{len(sessions)} session(s) shown. Flags: ACTIVE NOW (running), PARKED ITEMS ON BOARD (on user_attention.md), ~/… (directory the session ran from — repo checkout or worktree; may since have been removed).")
    if note := _unmarked(moved):
        print(note)


def newest_per_dir(sessions: list[dict], limit: int) -> tuple[list[dict], Counter[str]]:
    """The first `limit` sessions of each directory of each tool, and how many of each tool's that leaves out."""
    seen: Counter[tuple[str, Path]] = Counter()
    kept, left = [], Counter()
    for s in sessions:
        seen[s["tool"], s["dir"]] += 1
        if seen[s["tool"], s["dir"]] <= limit:
            kept.append(s)
        else:
            left[s["tool"]] += 1
    return kept, left


def print_tails(sessions: list[dict], live: dict, n: int, left: Counter[str], unread: list[str]) -> None:
    """--tail: what could not be read, then each session's last n messages and its steps, whole (TD-510)."""
    for u in unread:
        print(f"NOT READ: {u}")
    for s in sessions:
        started, last = _times(s)
        flags = [s["tool"], *_session_flags(s, live, {}), s["where"]]
        print(f"● {s['id']}  [{', '.join(flags)}]")
        print(f"  {started} → {last} UTC")
        if s.get("via"):
            print(f"  via:     {s['via']}")
        print(f"  resume:  {_resume(s, live)}")
        print("\n".join(tail_lines(s["tool"], s["file"], n)))
        print()
    shown = Counter(s["tool"] for s in sessions)
    print(f"{len(sessions)} session(s) printed: {', '.join(f'{t} {c}' for t, c in sorted(shown.items())) or 'none'}.")
    if unread:
        print(f"NOT READ: {len(unread)}, named at the top.")
    if left:
        print(f"Left out by --limit, older ones of a directory: {', '.join(f'{t} {c}' for t, c in sorted(left.items()))}.")


def _cell(text: str) -> str:
    """Make a string safe inside a markdown table cell."""
    return text.replace("|", "\\|").replace("\n", " ") or "—"


def print_md(sessions: list[dict], live: dict, parked: dict, moved: list[Path]) -> None:
    if not sessions:
        print("_No sessions found._")
        return
    print("| Session | Slug | Start (UTC) | Last active (UTC) | Where | Status |")
    print("|---|---|---|---|---|---|")
    for s in sessions:
        started, last = _times(s)
        flags = _session_flags(s, live, parked)
        status = _cell(", ".join(flags)) if flags else ""
        link = f"[`{s['id'][:8]}`](#{_anchor(_title(s))})"
        print(f"| {link} | {_cell(s['slug'] or '')} | {started} | {last} | {_cell(s['where'])} | {status} |")
    print()
    print("Status: **ACTIVE NOW** = running right now · **PARKED ITEMS ON BOARD** = has open items on"
          " that repo's `docs/user_attention.md` (listed under the session's details below) · Where ="
          " directory the session ran from (repo checkout or worktree; a removed worktree's path still"
          " identifies the repo). Session ids link to the details.")
    print()
    if note := _unmarked(moved):
        print(note)
        print()
    for s in sessions:
        started, last = _times(s)
        flags = _session_flags(s, live, parked)
        print(f"### {_title(s)}")
        print()
        meta = f"{started} → {last} UTC · {s['where']}"
        if flags:
            meta += " · " + " · ".join(f"**{f}**" for f in flags)
        print(meta)
        print()
        for label, key in (("summary", "summary"), ("recap", "recap"),
                           ("started", "first_user"), ("ended", "last_assistant")):
            if s[key]:
                print(f"- **{label}:** {s[key]}")
        if s.get("via"):
            print(f"- **via (--mentioning):** {s['via']}")
        for item in parked.get(s["id"][:8], []):
            print(f"- **parked (board item, needs action):** {item}")
        print(f"- **resume:** `{_resume(s, live)}`" if s["id"] not in live
              else "- **resume:** already running — switch to it")
        print()


def default_repo() -> str:
    """No --repo: the MAIN checkout of the repo the cwd is in (TD-053). "." from a worktree
    indexed that worktree's dir only, and from a subdirectory found no project dirs at all —
    and §1 puts nearly every session in a worktree."""
    try:
        r = subprocess.run(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"],
                           capture_output=True, text=True, errors="surrogateescape", timeout=5, check=False)  # a path need not be UTF-8 (TD-549)
        if r.returncode == 0 and r.stdout.strip():
            return str(Path(r.stdout.strip()).parent)
    except (OSError, subprocess.TimeoutExpired):
        pass
    return "."


def roster_repos() -> list[Path]:
    """The machine roster's repos that are here (cadence.md §9.4): a missing roster is an empty list,
    a gone path is skipped, and a roster that cannot be read raises OSError or ValueError."""
    return [p for p in read_registry() or [] if p.is_dir()]


def _git(repo: Path, *args: str) -> str:
    """A git command's stdout in repo, or "" when it fails or git is absent."""
    try:
        r = subprocess.run(["git", "-C", str(repo), *args],
                           capture_output=True, text=True, errors="surrogateescape", timeout=10, check=False)  # a path need not be UTF-8 (TD-545)
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return r.stdout if r.returncode == 0 else ""


def main_checkout(spec: str) -> "Path | None":
    """The main checkout of the git repo a path is in (a worktree maps to it), or None."""
    common = _git(Path(spec).expanduser().absolute(), "rev-parse", "--path-format=absolute", "--git-common-dir").strip()
    return Path(common).parent if common else None


def worktrees(main: Path) -> list[Path]:
    """Every worktree git knows for the repo, its main checkout included (TD-28's
    worktree signal: a worktree outside <repo>/.claude/worktrees is a path no needle
    built from the repo's own path would match)."""
    return [Path(line[9:]) for line in _git(main, "worktree", "list", "--porcelain").splitlines()
            if line.startswith("worktree ")]


def outside_worktrees(main: Path) -> list[Path]:
    """The worktrees not under the main checkout's dir: one under it already matches as
    the repo's path, and a needle per worktree is a regex search per transcript."""
    return [w for w in worktrees(main) if w != main and main not in w.parents]


def mention_needles(spec: str) -> list[bytes]:
    """The spellings a transcript may use for a repo: the path as given and resolved
    (a symlinked checkout), each also ~/-relative, and — when the path is inside a git
    worktree — its main checkout's root, which is how other sessions usually name it,
    and each of its worktrees outside that root (a path of its own, TD-28)."""
    given = Path(spec).expanduser().absolute()
    paths = [given, given.resolve()]
    main = main_checkout(spec)
    if main:
        paths.append(main)
        paths += outside_worktrees(main)
    out: list[bytes] = []
    for p in paths:
        for form in (str(p), short_path(p)):
            b = os.fsencode(form)  # the path's own bytes, which need not be UTF-8 (TD-549)
            if (form == str(p) or form.startswith("~/")) and b not in out:
                out.append(b)
    return out


def mentions(path: Path, needles: list[bytes]) -> bool:
    """Does the transcript name any needle AS A PATH — not as the prefix of a longer name
    (/a/repo must not match /a/repo2 or /a/repo.old, but "…in /a/repo." is a mention)?
    Read in chunks; transcripts are large."""
    pats = [re.compile(re.escape(n) + rb"(?![A-Za-z0-9_\-]|\.[A-Za-z0-9_\-])") for n in needles]
    keep = max(len(n) for n in needles)
    tail = b""
    try:
        with open(path, "rb") as f:
            while chunk := f.read(1 << 20):
                buf = tail + chunk
                if any(p.search(buf) for p in pats):
                    return True
                tail = buf[-keep:]
    except OSError:
        return False
    return False


# A commit id as a transcript prints one: git's short form or longer, lowercase hex,
# with no hex either side (so never a slice of a longer hash; a uuid's group of 12 is a
# token, and counts only if it begins a commit made in the window)
HEX_TOKEN = re.compile(rb"(?<![0-9a-f])[0-9a-f]{7,40}(?![0-9a-f])")
FIRST_TS = re.compile(rb'"(?:timestamp|startTime)"\s*:\s*"([0-9T:.+\-]{19,}Z?)"')
WINDOW_SLACK = timedelta(minutes=5)   # a forge's merge clock against this machine's


def repo_commits(main: Path, since: "datetime | None") -> list[tuple[datetime, bytes]]:
    """The repo's commits on every ref (a squash merge reaches here only by a fetch):
    (committer time, full id)."""
    args = ["log", "--all", "--format=%H %ct"]
    if since:
        args.append(f"--since={int((since - WINDOW_SLACK).timestamp())}")
    out = []
    for line in _git(main, *args).splitlines():
        sha, _, ct = line.partition(" ")
        if len(sha) == 40 and ct.isdigit():
            out.append((datetime.fromtimestamp(int(ct), tz=timezone.utc), sha.encode()))
    return out


def _window_start(path: Path) -> "datetime | None":
    """When the session began: the first timestamp its transcript records."""
    try:
        with open(path, "rb") as f:
            m = FIRST_TS.search(f.read(1 << 16))
        when = datetime.fromisoformat(m.group(1).decode().replace("Z", "+00:00")) if m else None
        return when.replace(tzinfo=timezone.utc) if when and when.tzinfo is None else when
    except (OSError, ValueError):
        return None


def _commits_in_window(path: Path, commits: list[tuple[datetime, bytes]]) -> dict[bytes, list[bytes]]:
    """The commits made while the transcript's session ran, by their first 7 digits. Raises OSError."""
    end = datetime.fromtimestamp(path.stat().st_mtime, tz=timezone.utc) + WINDOW_SLACK
    start = _window_start(path)
    start = start - WINDOW_SLACK if start else None
    by7: dict[bytes, list[bytes]] = {}
    for when, sha in commits:
        if when <= end and (start is None or when >= start):
            by7.setdefault(sha[:7], []).append(sha)
    return by7


def _named_in(text: bytes, by7: dict[bytes, list[bytes]]) -> bytes | None:
    """The first hex token of `text` that names one of the commits."""
    if not any(k in text for k in by7):   # C-speed gate before the token scan
        return None
    return next((tok for tok in HEX_TOKEN.findall(text)
                 if any(sha.startswith(tok) for sha in by7.get(tok[:7], ()))), None)


def names_commit(path: Path, commits: list[tuple[datetime, bytes]]) -> "bytes | None":
    """TD-28's commit signal: the first commit of the repo the transcript names (git
    prints the id when it commits, merges or fetches) that was made while the session
    ran — from its first timestamp to its last write. The window keeps a stray hex
    token naming an old commit from counting, and leaves most transcripts unread: one
    with no commit of the repo in its window is never opened. Like the path, it decides
    nothing."""
    try:
        by7 = _commits_in_window(path, commits)
        if not by7:
            return None
        tail = b""
        with open(path, "rb") as f:
            while True:
                chunk = f.read(1 << 20)
                buf = tail + chunk
                # scan whole lines only: a hex run cut at the chunk's end is not a token
                cut = buf.rfind(b"\n") + 1 if chunk else len(buf)
                tail = buf[cut:]
                tok = _named_in(buf[:cut], by7)
                if tok or not chunk:
                    return tok
    except OSError:
        return None


def _parse_args() -> argparse.Namespace:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--repo", action="append", dest="repos", metavar="PATH",
                    help="Repo path; repeatable — pass each repo running sessions on this machine "
                         "for one combined index (default: cwd)")
    ap.add_argument("--roster", action="store_true",
                    help="Also scan every repo on this machine's roster (cadence.md §9)")
    ap.add_argument("--mentioning", action="append", default=[], metavar="PATH",
                    help="Keep only sessions with a sign of work on this repo — its path or a worktree's, "
                         "a session started in an outside worktree, a commit of it made while it ran; "
                         "repeatable (TD-28)")
    ap.add_argument("--limit", type=int, default=20, help="Max sessions to show (default 20); with --tail, of each directory of each tool")
    ap.add_argument("--days", type=int, default=0, help="Only sessions active in the last N days (0 = all)")
    ap.add_argument("--chars", type=int, default=160, help="Blurb length (default 160)")
    ap.add_argument("--format", choices=("text", "md"), default="text",
                    help="Output format: text for terminals (default), md for a markdown index file")
    ap.add_argument("--tail", type=int, metavar="N",
                    help="Print each session's last N messages whole, and its list of steps, in place of the blurbs (TD-510)")
    ap.add_argument("--homes", action="store_true",
                    help="Print every folder that past sessions are looked for in, and why one cannot be read, in place of the sessions (TD-512)")
    args = ap.parse_args()
    if args.tail is not None and (args.tail < 1 or args.format == "md"):
        ap.error("--tail takes a number of messages, 1 or more, and prints text only")
    return args


def _asked_repos(args: argparse.Namespace) -> list[Path]:
    """The repos to list, or none where the roster gives none, having said why."""
    repos = [Path(r).resolve() for r in (args.repos or ([] if args.roster else [default_repo()]))]
    if args.roster:
        try:
            repos += [r for r in roster_repos() if r not in repos]
        except (OSError, ValueError) as e:
            print(f"The machine roster cannot be read: {e}", file=sys.stderr)
            return []
        if not repos:
            print("No repos: the machine roster is empty or missing, and no --repo was given.")
    return repos


class _Index:
    """The sessions of the repos asked for, and what was met on the way to them."""

    def __init__(self, repos: list[Path], args: argparse.Namespace) -> None:
        self.repos, self.chars, self.tail = repos, args.chars, args.tail
        self.cutoff = datetime.now(tz=timezone.utc) - timedelta(days=args.days) if args.days else None
        self.needles: list[bytes] = []
        self.commits: list[tuple[datetime, bytes]] = []
        self.elsewhere: list[Path] = []   # worktrees of a mentioned repo outside its dir (TD-28)
        for m in args.mentioning:
            self._mention(m)
        self.sessions: list[dict] = []
        self.scanned = 0  # transcript files read, for the TD-050 canary below
        self.parked: dict[str, list[str]] = {}
        self.missing: list[Path] = []
        self.moved: list[Path] = []   # the repos asked for whose questions are on the ledger (TD-438)
        self.blind: list[str] = []
        self.unread = stores_unread() if self.tail else []   # the transcripts there and not readable (TD-510)

    def _mention(self, spec: str) -> None:
        self.needles += [n for n in mention_needles(spec) if n not in self.needles]
        main_ = main_checkout(spec)
        if main_:
            self.commits += repo_commits(main_, self.cutoff)
            self.elsewhere += [w for w in (w.resolve() for w in outside_worktrees(main_))
                               if w not in self.repos and w not in self.elsewhere]

    def read(self) -> None:
        for repo in self.repos:
            self._read_repo(repo)
        for tree in self.elsewhere:   # its board is the main checkout's, and with no session started in it there is nothing to say
            self._read_dirs(tree)

    def _read_repo(self, repo: Path) -> None:
        if declares_moved(repo / "docs" / "ledger"):
            self.moved.append(repo)   # before the look for transcripts: a session of another repo may have asked here
        if not self._read_dirs(repo):
            self.missing.append(repo)
            return
        for sid, items in board_items(repo).items():
            self.parked.setdefault(sid, []).extend(items)

    def _read_dirs(self, repo: Path) -> bool:
        """Read the sessions started in one repo or worktree; whether a tool has a directory of them."""
        found = agent_sessions.history_dirs(repo)
        self.blind += [b for b in found.blind if b not in self.blind]
        for tool, d, wt_name in found.items:
            # NB wt_name comes from the munged project-dir name, so dots in a worktree
            # name display as dashes — display-only, and the path still names the repo.
            run_dir = repo / ".claude" / "worktrees" / wt_name if wt_name else repo
            files = agent_sessions.transcripts(tool, d)
            if self.tail:
                self.unread += unreadable(tool, d, files)
            for f in files:
                self._read_file(f, tool, d, repo, run_dir)
        return bool(found.items)

    def _read_file(self, f: Path, tool: str, d: Path, repo: Path, run_dir: Path) -> None:
        # --days by mtime BEFORE reading anything: across a roster, reading every
        # transcript in full only to drop most of them is the expensive part
        try:
            if self.cutoff and datetime.fromtimestamp(f.stat().st_mtime, tz=timezone.utc) < self.cutoff:
                return
        except OSError:
            return  # gone since the glob (a session exiting) — TD-053's race, here too
        via = self._via(f, repo) if self.needles else ""
        if via is None:
            return
        self.scanned += 1
        s = scan_session(f, self.chars) if tool == "claude" else _clipped(agent_sessions.scan(tool, f), self.chars)
        if s:
            self.sessions.append({**s, "where": short_path(run_dir), "tool": tool, "dir": d, "via": via})

    def _via(self, f: Path, repo: Path) -> "str | None":
        """TD-28's signals, cheapest first; each makes a candidate, none a verdict. None: no sign of work on the repo."""
        if repo in self.elsewhere:
            return "ran in a worktree of it"
        if mentions(f, self.needles):
            return "names its path"
        if sha := names_commit(f, self.commits):
            return f"names commit {sha.decode()}, made there while this session ran"
        return None

    def note_gaps(self) -> None:
        """Say on stderr which repos have no transcripts, and that none of those read could be understood."""
        for repo in self.missing:
            print(f"note: no session transcripts found for {repo} — skipped.", file=sys.stderr)
        if self.scanned and not self.sessions:
            # TD-050 canary: transcripts are an undocumented Claude Code format (verified
            # against 2.1.280); files present and none readable is a format change more often
            # than an empty history — say so rather than print an empty index
            print(f"note: {self.scanned} transcript file(s) found and none had a readable user or assistant "
                  "message — they hold only commands, or Claude Code's transcript format has changed "
                  "(verified against 2.1.280).", file=sys.stderr)


def print_homes() -> None:
    """--homes: where past sessions are looked for, and each reason the answer may be short (TD-512)."""
    wanted = agent_sessions.wanted(default_repo())
    file = session_homes.listing()
    print(f"{file.path}: {'there' if file.there else 'not there'}{f', written by {file.by}' if file.by else ''}")
    blind = [w[1:] for w in wanted if w.startswith("!")]
    for tool in agent_sessions.BACKENDS:
        homes = agent_sessions.past(tool)
        if not homes.installed() and tool not in wanted:
            continue
        for h in homes.homes:
            print(f"{tool}  {h.path}  ({', '.join(h.named)})  {h.state}")
        blind += [f"{tool} transcripts: {w.text}" for w in homes.why]
    for tool, folder in file.unknown:
        print(f"{tool}  {folder}  ({file.path})  passed over: this version reads no such tool")
    for why in blind:
        print(f"cannot see {why}")


def main() -> int:
    args = _parse_args()
    # what cannot be printed, as half of a surrogate pair in a message or a slug, is a ?, and stops no list (TD-540)
    sys.stdout.reconfigure(errors="replace")  # pyright: ignore[reportAttributeAccessIssue] a std stream here is a TextIOWrapper, which typeshed calls TextIO
    if args.homes:
        print_homes()
        return 0
    repos = _asked_repos(args)
    if not repos:
        return 1
    index = _Index(repos, args)
    index.read()
    if index.blind:
        # a tool the repo lists cannot be looked at: the index is partial, said first (TD-100)
        print(f"note: cannot see {'; '.join(index.blind)} — this index leaves those sessions out.", file=sys.stderr)
    live = active_sessions(repos + index.elsewhere)  # before the return below: a login read by nobody has no transcripts here either
    if len(index.missing) == len(repos) and not index.sessions and not index.unread:
        print(f"No session transcripts found for: {', '.join(str(r) for r in repos)}"
              + (f" (cannot see {'; '.join(index.blind)})" if index.blind else ""))
        return 1
    index.note_gaps()
    sessions = sorted(index.sessions, key=lambda s: s["last"], reverse=True)
    if index.cutoff:
        sessions = [s for s in sessions if s["last"] >= index.cutoff]
    if args.tail:
        kept, left = newest_per_dir(sessions, args.limit)
        print_tails(kept, live, args.tail, left, index.unread)
    else:
        show = print_md if args.format == "md" else print_text
        show(sessions[: args.limit], live, index.parked, index.moved)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
