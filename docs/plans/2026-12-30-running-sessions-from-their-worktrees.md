# ADR 2026-12-30: a worktree is in use when a process works in it, and a login's folder is asked only where the process cannot say

**Status:** accepted, on Paul's Go of 2026-12-30. Its two rounds (5 and 6) ended by the stop rule: build-changing findings of the design reviews were 1, then 0, and a review has read every fix of one. The counted verdict is **Go**, which the judge confirmed. This is the running-sessions half of an earlier design, split off by the person's answer of 2026-12-30 to its *Hold: split or narrow*. Class: **wide** (it changes what consumers run from the payload), cap 6. Reach: **far-reaching** (its build changes `files/docs/cadence.md`, which is in this repo's `[far-reaching]`), so the Go was the person's. Record: `docs/reviews/TD-492.md`, whose rounds 1 to 4 are of the earlier design; in plain words, `docs/synopses/TD-492.md`.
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

- **A Claude Code process's working directory is its session's.** It was the one in the register for each of the 26 registered sessions then running. When a session opened a worktree with its own command, the process's directory moved there, and the register's with it; the worktree was locked with a reason that names the session.
- **A shell command's `cd` does not move it.** A session in one worktree that ran a command in a second one was seen there only while the command ran.
- **It finds what the register does not.** One running Claude Code was in no register read: a container's, its login in `/shiftlead/profiles/`. The host's `/proc` showed its directory.
- **Nothing had been left behind.** Every process in a worktree was a Claude Code session or below one.
- **One look at every process takes under a tenth of a second.** It sends no session anything: no message, no wait, no tokens.
- **What could not be read:** of this user's processes, `systemd` and its helper, `gpg-agent`, `sshd`, and three servers in containers. None was a coding tool.
- **A sandbox hides everything.** Run under `bwrap` with process numbers of its own, the look found two processes, both the sandbox's. With the host's `/proc` left in place there, `/proc/self` gave another number than the process's own. Claude Code's own sandbox could not be tried: it does not start on this machine, for want of a package. Its program holds a second step that makes process numbers anew, so process 1 in it may not be `bwrap`.

## Options

1. **Do nothing.** The two faults above stay.
2. **Ask each running process for its login's folder**, and read the register there. This was the earlier design's way. It still goes by the register to say where a session is, which the process says itself, and each of its four rounds changed it.
3. **Ask which process works in each worktree.** It needs no login folder, no tool's file format and no list. It does not say which session it is, which the reaper does not need.

Chosen: **3**, as the person directed, with the register read for what a process does not show.

## Decision

### 1. One look at the processes

A new function in `agent_sessions.py` reads each process in `/proc` once and gives its number, its name (`comm`) and its working directory. It covers every process whose directory can be read, whoever runs it.

- One that has ended is passed over, a zombie too.
- One whose directory cannot be read is passed over, unless it is a coding tool's. Section 4 says what happens then. It is a tool's by the test `live()` uses for that tool, which goes by the `comm` and the command line, and those can be read where the directory cannot: for Gemini CLI, never its `comm` alone, which is `node`; for Claude Code, the test of section 3.

### 2. The reaper

A worktree that `git worktree list` names is **in use** when any process's working directory is that worktree or is inside it, links resolved. Any process counts, not a coding tool's alone: a person's shell, an editor, a server or a test run, and what started the reaper itself. Two things follow:

- A session of any login, of any tool, is seen where it works, one with no backend here too.
- A process left behind by a session that has ended keeps the worktree until it stops. So under a worktree kept for this reason whose work has landed and that is clean, the report names each process by its `comm` and number: `in use by: node (pid 4242)`. It prints no command line, which can hold a secret. The report the post-merge hook makes stays silent where nothing can be removed, as today, so these lines are read there only beside a worktree that can go, and always in a report run by hand.

Grok Build's `live()` items count too, as today, and so do its *cannot see* lines (section 4), since one of its processes can hold sessions in other directories (`--cwd`, several sessions, a leader). Claude Code's registers are not read here, but for section 4.

The look is taken once, where `live()` is asked today: after the fetch, and before any worktree is judged. `git -C <worktree>` works in that worktree while it runs, so another script's can keep a worktree for one run, and the next run takes it.

### 3. The anchor guard and the session list

These need sessions and not any process: a person's shell in the main checkout is no second session. `live()` keeps its shape and its callers.

- **Claude Code's sessions come from the look.** A process is one where any of these holds:
  - its `comm` is `claude`;
  - a register that `claude_homes()` names holds a row with its number and start, which `_pid_is_dead()` judges as today. This keeps an install whose `comm` is `node`;
  - its first argument is a path that ends in `/claude/versions/<version>`, for one started by that path, whose `comm` is the version. Claude Code also runs its own program as a search tool, but under that tool's name, so that is not one.

  One with no row whose child is Claude Code in the same directory is a wrapper script, and is not counted.

  The walk that finds *this* session among its ancestors uses the same three, so that an install whose `comm` is `node` finds itself. It looks at process 1 too, which a container's Claude Code can be. Where the hook at session start runs before the row is written, the anchor guard says *cannot see* once, and removes nothing.
- **The register gives the rest.** Where there is such a row, the item has the row's id and start time. Otherwise its id is `claude:<pid>`, as Gemini CLI's is `gemini:<pid>`, and its start time is the process's. The working directory is always the process's.
- **The anchor guard** thus warns of a session of any login. A helper that runs as `claude` in the checkout (`claude mcp serve`) reads as a session, which warns once too often and never too seldom.
- **The session list** marks a session as running by its id, which only a register gives. For a running Claude Code in a listed repo or its worktrees with no row, it says on stderr that one is running there and that it cannot tell which.
- **Gemini CLI, Codex and Grok Build** are looked for in `/proc` always, whatever homes are there. A home that is missing or cannot be read no longer makes the *live* answer *cannot see*. It still does for past sessions, which this design does not touch.

### 4. Where the processes cannot answer

| what is met | the reaper | the anchor guard and the session list |
|---|---|---|
| there is no `/proc` (macOS) | *cannot see*: it removes nothing, as today | Claude Code's sessions come from the registers, and an unread one is *cannot see*, as today (TD-541: so is, to the anchor guard, a session whose row names no usable directory); the other tools are *cannot see* where `agents` lists them, as today |
| the script sees only part of the machine's processes, as in a sandbox (below) | *cannot see*: it removes nothing | *cannot see*, beside what was found |
| a Claude Code process whose directory cannot be read | the register's row for its number and start gives the directory, whoever runs it; with no such row, *cannot see*, naming the process, if it is this user's, and passed over if not | the same |
| the same for Gemini CLI, Codex or Grok Build | *cannot see*, naming the process, if it is this user's and `agents` lists the tool; a Grok Build row for it is asked first | the same |
| Grok Build has a leader running, a row that names no running process or cannot be used, or an `active_sessions.json` that cannot be read | *cannot see* if `agents` lists it, as today | the same |
| a Grok Build row of a running process names no directory a path can hold (TD-545) | the session is taken to be in the directory `/proc` shows for the process | the same |
| `agents` lists a tool with no backend, or cannot be read | *cannot see*, as today | the same |

**The script sees only part of the processes** when there is a `/proc` and any of these holds:

- `/proc/self` gives another number than the process's own: the `/proc` is of another set of process numbers;
- process 1 is `bwrap`;
- `CLAUDECODE` is set, which Claude Code does for what it runs, and none of the script's ancestors is Claude Code. All of them are asked, process 1 too, and past a Codex, which inherits the variable when Claude Code starts it. This needs no knowledge of how the sandbox is made. It also holds for a shell that inherited the variable and outlived its session, as in a `tmux` server started from one. There the reaper removes nothing, and its reason names the variable to unset.

A container is not such a case: a session in one has its Claude Code there with it.

A Claude Code register or login folder that is missing is *cannot see* only in the first row, and in the third where the row was wanted. One that is there and cannot be read is that for the anchor guard and the session list too, since it may name a session whose `comm` is `node`; the reaper has seen that process's directory and goes on.

The reaper's warning prints the reason, where today it says only that the register could not be read.

### 5. What it does not see

- **A session that stays in its own directory and works in a second worktree** is seen there only while one of its commands runs. Claude Code locks the worktree it opens by its own command, and the reaper leaves a locked one alone. One made with plain `git worktree add` has no lock. TD-507 is the design for that, and neither waits for the other. Only a worktree whose work has landed and that holds nothing unsaved is ever removed.
- **Sessions outside a container, looked for from inside it**, as today. From the host, a container's process is seen where it has the checkout at the same path. Where the paths differ, so do the ones git recorded for the worktrees made there, and the reaper cannot read those worktrees from the host at all.
- **Another user's sessions**, where this user can read neither the process's directory nor a register row for it, as today.
- **A shell or server whose directory cannot be read**: another user's, or, from inside a sandbox that keeps the machine's process numbers, this user's too. For this user's Claude Code, and for the other tools `agents` lists, section 4 asks the register or says *cannot see*; a session of a tool it does not list is passed over.
- **A Grok Build started as `agent` whose directory cannot be read**, since its program cannot be read then either.
- **A session of a tool other than Claude Code, in a sandbox not made with `bwrap`, that runs the reaper**, as today.
- **A Codex server that holds sessions in other directories**, as today.

### 6. The tests

A test's worktrees are in its own temporary directory, so no real session is in them, and no switch is needed to hide the machine's. A test that reads all of `live()` counts only what is in its own directory, as some do today. A stand-in for a session is a real process started in the worktree: a register file that names a directory its process is not in, as the suites write today, no longer says anything on Linux. The suites unset `CLAUDECODE`, but for the test of that sign. The rows of section 4, and each of its three signs, are tested by standing in for the functions that read `/proc`, as `procfs_available()` is stood in for today.

### 7. The build

**TD-493**, one pull request: `agent_sessions.py`, `check_anchor.py`, `reap_worktrees.sh` and its header, `list_sessions.py`, the suites, cadence.md §1.9 (*no live session is in it* becomes *no process works in it*), §1.13 (a running session is seen whatever folder its login has; the names matter for past ones) and §9.18.3 (what *cannot see* means for `agents`), the rationale of §1.6, §1.7 and §1.9, `docs/using.md`, the post-merge hook's comment, and `cadence-changes.md`. It needs nothing from TD-494 or TD-507. It meets TD-508 in `reap_worktrees.sh`, in other lines.

## Consequences

- A person's shell or editor left open in a worktree keeps it. That is new, and the report names it.
- Where `~/.claude` has no `sessions/`, as in a container whose logins are elsewhere, the reaper works again.
- On Linux a change of the register's format no longer makes the reaper see nobody. What it still costs is a session's id, the directory of a process that hides its own, and a session of an install whose `comm` is `node`. The warning that the format has changed (`registry_format_note()`) says that.
- On macOS nothing changes.

## Revisit triggers

- Claude Code, or another tool, keeps several sessions in one process, so that a process's directory is one session's of many.
- A process left behind keeps worktrees often. The post-merge hook does not say so when nothing else can go, so it shows in a report run by hand.
- The reaper is wanted on macOS, where another way to a process's directory is needed.
