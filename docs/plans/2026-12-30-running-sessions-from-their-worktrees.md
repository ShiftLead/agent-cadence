# ADR 2026-12-30: a worktree is in use when a process works in it, and a login's folder is asked only where the process cannot say

**Status:** proposed. This is the running-sessions half of an earlier design, split off by the person's answer of 2026-12-30 to its *Hold: split or narrow*. Class: **wide** (it changes what consumers run from the payload), cap 6. Reach: **far-reaching** (its build changes `files/docs/cadence.md`, which is in this repo's `[far-reaching]`), so the Go is the person's. Record: `docs/reviews/TD-492.md`, whose rounds 1 to 4 are of the earlier design; in plain words, `docs/synopses/TD-492.md`.
**Date:** 2026-12-30
**Related:** TD-492 (this design); TD-493 (its build); TD-494 (the list of past sessions' folders, a design of its own); TD-507 (a worktree names the session that made it); PR #613 and TD-491 (`claude_homes()`, merged); TD-043, TD-100, TD-109, TD-102, TD-252, TD-278 (the session adapter and its backends); cadence.md §1.1, §1.13, §9.18.3.

## Context

Two checks ask who is running. **The reaper** (`reap_worktrees.sh`) keeps a worktree with a live session in it. **The anchor guard** (`check_anchor.py`) warns a session that starts in a checkout where another runs. The session list (`list_sessions.py`) also marks the sessions that are running now. All three ask `live()` in `agent_sessions.py`.

For Claude Code, `live()` reads the register of sessions in each login folder it knows by name: `~/.claude`, the one `CLAUDE_CONFIG_DIR` names, and every `~/.claude-*`. That goes wrong two ways:

- **A session of a login kept anywhere else is nobody.** The reaper removes the worktree it is in, once its work has landed. In a container, ShiftLead keeps its logins in `/shiftlead/profiles/<name>`, which no name pattern here matches.
- **A folder that is not there stops the reaper for good.** Where `~/.claude` has no `sessions/`, the answer is *cannot see*, and nothing is ever removed.

Gemini CLI, Codex and Grok Build are found from `/proc`, but only where the tool's one checked home can be listed.

The person's direction, 2026-12-30: *"For running sessions, start from `git worktree list` and check whether any process is working in each worktree, and use login folders only where that cannot answer. The list of past sessions follows separately."* The reason given: git already knows the worktrees, and they are where our sessions start; and an idle session must not cost a wait or a round of tokens.

What was tried and read on the person's machine on 2026-12-30 (Linux, Claude Code 2.1.358):

- **A Claude Code process's working directory is its session's.** It was the one in the register for each of the 26 registered sessions then running. When a session opened a worktree with its own command, the process's directory moved there, and the register's with it.
- **A shell command's `cd` does not move it.** A session in one worktree that ran a command in a second one was seen there only while the command ran.
- **It finds what the register does not.** One running Claude Code was in no register read: a container's, its login in `/shiftlead/profiles/`. The host's `/proc` showed its directory.
- **Nothing had been left behind.** Every process in a worktree was a Claude Code session or below one.
- **One look at every process takes under a tenth of a second.** It sends no session anything: no message, no wait, no tokens.
- **What could not be read:** of this user's processes, `systemd` and its helper, `gpg-agent`, `sshd`, and three servers in containers. None was a coding tool.
- **A sandbox hides everything.** Run under `bwrap` with process numbers of its own, which is what Claude Code's sandbox uses on Linux, the look found two processes, both the sandbox's.

## Options

1. **Do nothing.** The two faults above stay.
2. **Ask each running process for its login's folder**, and read the register there. This was the earlier design's way. It still goes by the register to say where a session is, which the process says itself, and each of its four rounds changed it.
3. **Ask which process works in each worktree.** It needs no login folder, no tool's file format and no list. It does not say which session it is, which the reaper does not need.

Chosen: **3**, as the person directed, with the register read for what a process does not show.

## Decision

### 1. One look at the processes

A new function in `agent_sessions.py` reads each process in `/proc` once and gives its number, its name (`comm`) and its working directory. It covers every process whose directory can be read, whoever runs it.

- One that has ended is passed over, a zombie too.
- One whose directory cannot be read is passed over, unless it is this user's and is Claude Code's, Gemini CLI's, Codex's or Grok Build's by its `comm`, which can always be read. Section 4 says what happens then.

### 2. The reaper

A worktree that `git worktree list` names is **in use** when any process's working directory is that worktree or is inside it, links resolved. Any process counts, not a coding tool's alone: a person's shell, an editor, a server or a test run, and what started the reaper itself. Two things follow:

- A session of any login, of any tool, is seen where it works, one with no backend here too.
- A process left behind by a session that has ended keeps the worktree until it stops. So under a worktree kept for this reason whose work has landed and that is clean, the report names each process by its `comm` and number: `in use by: node (pid 4242)`. It prints no command line, which can hold a secret.

Grok Build's `live()` items count too, as today, since one of its processes can hold sessions in other directories (`--cwd`, several sessions, a leader). Claude Code's registers are not read here, but for section 4.

The look is taken once, before the reaper starts its own `git` commands, as `live()` is today. `git -C <worktree>` works in that worktree while it runs, so another script's can keep a worktree for one run, and the next run takes it.

### 3. The anchor guard and the session list

These need sessions and not any process: a person's shell in the main checkout is no second session. `live()` keeps its shape and its callers.

- **Claude Code's sessions come from the look.** A process is one where its `comm` is `claude`, or where its program is under `/claude/versions/` and its first argument's last part is `claude`. The second is for one started by its versioned path, whose `comm` is the version. The argument is asked because Claude Code also runs its own program as a search tool, under that tool's name. The walk that finds *this* session among its ancestors uses the same test.
- **The register gives the rest.** Where a register that `claude_homes()` names holds a row with that process's number and start, the item has the row's id and start time. Otherwise its id is `claude:<pid>`, as Gemini CLI's is `gemini:<pid>`, and its start time is the process's. The working directory is always the process's.
- **The anchor guard** thus warns of a session of any login. A helper that runs as `claude` in the checkout (`claude mcp serve`) reads as a session, which warns once too often and never too seldom.
- **The session list** marks a session as running by its id, which only a register gives. For a running Claude Code in a listed repo or its worktrees with no row, it says on stderr that one is running there and that it cannot tell which.
- **Gemini CLI, Codex and Grok Build** are looked for in `/proc` always, whatever homes are there. A home that is missing or cannot be read no longer makes the *live* answer *cannot see*. It still does for past sessions, which this design does not touch.

### 4. Where the processes cannot answer

| what is met | the reaper | the anchor guard and the session list |
|---|---|---|
| there is no `/proc` (macOS) | *cannot see*: it removes nothing, as today | Claude Code's sessions come from the registers, and an unread one is *cannot see*, as today; the other tools are *cannot see* where `agents` lists them, as today |
| process 1 is `bwrap`: a sandbox shows its own processes alone | *cannot see*: it removes nothing | *cannot see*, beside what was found |
| a Claude Code process of this user whose directory cannot be read | the register's row for its number and start gives the directory; with no such row, *cannot see*, naming the process | the same |
| the same for Gemini CLI, Codex or Grok Build | *cannot see*, naming the process, if `agents` lists the tool; Grok Build's rows are asked first | the same |
| `agents` lists a tool with no backend, or cannot be read | *cannot see*, as today | the same |

A register or a login folder that is missing or cannot be read is *cannot see* only in the first row, and in the third where the row was wanted.

The reaper's warning prints the reason, where today it says only that the register could not be read.

### 5. What it does not see

- **A session that stays in its own directory and works in a second worktree** is seen there only while one of its commands runs. Claude Code locks the worktrees it opens by its own command, for a session or a helper agent, and the reaper leaves a locked one alone. One made with plain `git worktree add` has no lock. TD-507 is the design for that, and neither waits for the other. Only a worktree whose work has landed and that holds nothing unsaved is ever removed.
- **Sessions outside a container, looked for from inside it**, as today. From the host, a container's process is seen where it has the checkout at the same path. Where the paths differ, so do the ones git recorded for the worktrees made there, and the reaper cannot read those worktrees from the host at all.
- **Another user's sessions**, where this user cannot read them, as today.
- **A Codex server that holds sessions in other directories**, as today.

### 6. The tests

A test's worktrees are in its own temporary directory, so no real session is in them and no switch is needed to hide the machine's. A stand-in for a session is a real process started in the worktree: a register file that names a directory its process is not in, as the suites write today, no longer says anything on Linux. The rows of section 4 are tested by standing in for the functions that read `/proc`, as `procfs_available()` is stood in for today.

### 7. The build

**TD-493**, one pull request: `agent_sessions.py`, `check_anchor.py`, `reap_worktrees.sh` and its header, `list_sessions.py`, the suites, cadence.md §1.13 (a running session is seen whatever folder its login has; the names matter for past ones) and §9.18.3 (what *cannot see* means for `agents`), the rationale, and `cadence-changes.md`. It needs nothing from TD-494 or TD-507. It meets TD-508 in `reap_worktrees.sh`, in other lines.

## Consequences

- A person's shell or editor left open in a worktree keeps it. That is new, and the report names it.
- Where `~/.claude` has no `sessions/`, as in a container whose logins are elsewhere, the reaper works again.
- Claude Code's register decides nothing on Linux but a session's name, so a change of its format no longer makes the reaper or the anchor guard see nobody. The warning that the format has changed (`registry_format_note()`) says so.
- On macOS nothing changes.

## Revisit triggers

- Claude Code, or another tool, keeps several sessions in one process, so that a process's directory is one session's of many.
- A process left behind keeps worktrees often enough that people stop reading the report.
- The reaper is wanted on macOS, where another way to a process's directory is needed.
