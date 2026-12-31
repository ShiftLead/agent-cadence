# ADR 2026-12-31: a worktree a session makes is locked in that session's name, and the lock ends with the session

**Status:** proposed; in its review rounds. Class: **wide** (it changes what consumers run from the payload), cap 6. Reach: **far-reaching** (its builds change `files/docs/cadence.md`, which is in this repo's `[far-reaching]`), so the Go is the person's. Record: `docs/reviews/TD-507.md`; in plain words, `docs/synopses/TD-507.md`.
**Date:** 2026-12-31
**Related:** TD-507 (this design); its builds, TD-524 (the clean-up) and TD-525 (the helper); TD-492 and TD-493 (a worktree is in use when a process works in it: the design and its build, both landed); TD-139 (`open_worktree.sh` is the person's); cadence.md §1.1, §1.2, §1.5, §1.8, §1.9.

## Context

`reap_worktrees.sh --reap` removes a worktree when its work has landed, it holds nothing unsaved, no process works in it, and it is not locked. Two things are wrong with the lock.

**A worktree made with plain git has none.** A session that stays in its own directory and works in a second worktree is seen there only while one of its commands runs (TD-492's section 5). Between two commands that worktree can be removed. No unsaved work is lost, since a worktree with any is kept.

**A lock that Claude Code sets is never released.** So a worktree made the way §1.1 gives Claude Code's sessions is never removed by the clean-up, once its session has ended without removing it.

What was tried on 2026-12-31 (Linux, git 2.48.1, Claude Code 2.1.358), in a throwaway repo:

- **Claude Code still locks what it makes**: `claude --worktree <name>`, its `EnterWorktree` tool, and a subagent given a worktree. The reasons were `claude session <name> (pid 3925119 start 78254507)` and `claude agent <name> (pid … start …)`.
- **The name in it is the worktree's, not the session's.** What names the session is the process: its number, and its start in clock ticks since boot, which was the start `/proc/<pid>/stat` gave.
- **The lock outlives the session.** After two sessions (run with `-p`) had ended, both worktrees were still locked.
- **A resumed session does not take it again.** One resumed in its worktree ran under the old lock, which named the ended process.
- **Leaving with `ExitWorktree`, *keep*, releases it.**
- **git refuses to remove a locked worktree, and its message offers `remove -f -f`.** That removed one with an unsaved file in it.

And on the person's machine:

- In the 6,620 transcripts written to in the last 7 days, 86 have a session or subagent running `git worktree add` with a new branch, 199 times. Some of these are tests in throwaway repos. Claude Code's own `EnterWorktree` was used in none.
- No worktree there holds a lock of Claude Code's: ShiftLead makes its sessions' worktrees with plain git. A session works in the one it was started in, so TD-493 protects that.
- Five worktrees of one repo hold git's own lock, *initializing*. All five have no branch, and four have no directory.
- The post-merge hook only reports. Nothing is removed until someone runs `--reap`.

So the harm from the first fault is small and rare, and no case of it is known. The second is certain wherever `claude --worktree` is used as §1.1 says.

## Options

1. **Do nothing.** Both faults stay.
2. **The clean-up alone:** a lock whose process has gone counts as released. It cures the second fault and leaves the first.
3. **The clean-up, and a helper that makes a worktree and locks it.** It cures both, for a session that uses the helper.
4. **`hydrate_worktree.sh` takes the lock.** No new command. But a person and other scripts run it too, and again on a worktree that is there already, so it cannot tell who the worktree belongs to.
5. **A log of our own**, of who made what. It is a second record beside git's, which goes stale when a worktree is moved or removed.

Chosen: **3**, in two builds. The first is worth having alone.

## Decision

### 1. The form of the reason

The helper writes

    agent-cadence: <who> (pid <number> start <ticks>)

The end is Claude Code's own, so one reader serves both. The beginning is ours, so nobody takes the lock for one Claude Code made.

- **The process** is the coding tool's: the nearest of the helper's ancestors that `agent_sessions.py` knows as Claude Code, Gemini CLI, Codex or Grok Build, by the tests it has for each.
- **`<who>`** is for a person to read, and nothing is decided by it. It is `SHIFTLEAD_SESSION` where a launcher set that. Otherwise it is the tool's name, with the first 8 characters of `CLAUDE_CODE_SESSION_ID` where the tool is Claude Code and that is set. Any character but a letter, a digit, `.`, `_`, `-` and a space becomes `-`, and it is cut at 80.

### 2. When a lock is released

The clean-up reads a lock as **released** when all of these hold:

- its reason is, whole, `claude session <name> (pid <n> start <t>)`, `claude agent <name> (pid <n> start <t>)` or the helper's form;
- the processes can be read (TD-493's look found nothing that it cannot see);
- there is no process `<n>`, or it started at another tick than `<t>`, or it has ended and is a zombie.

Where the process is there and its start cannot be read, the lock stands.

A released lock no longer protects, and the worktree is judged as any other: landed, clean, no process in it, nothing nested unsaved. Its row reads `unlocked=yes`. Just before the removal the clean-up reads the lock again. If the reason is no longer the one it judged, it leaves the worktree alone. Otherwise it runs `git worktree unlock` and then `git worktree remove`; if the removal fails, it sets the lock again with the same reason.

**A resumed session** is a new process, so its old locks are released:

- In a worktree it works in, its process protects it (TD-493).
- A second worktree is unprotected until the session runs the helper on it again (section 4). That is today's state.

**A container and its host** number processes differently, so a lock made in one can read as released in the other, where both see the worktree at the same path. The other checks still stand, and the host sees a container's process where it works. What is left is the first fault, for that one case.

### 3. Any other lock

A person's, another tool's, and git's *initializing* are left alone, as today. For a worktree that is locked, landed and clean, the report adds a line with the reason, `locked: <reason>`, with control characters shown as `?`. The hook's report stays silent where nothing can be removed, as today.

A reason that begins `claude session ` or `claude agent ` and does not end as section 2 says is Claude Code's in a form we do not know. The lock stands, and the line says that the form has changed.

*initializing* left by an interrupted add gets no rule of its own. Such a worktree has no finished checkout, or no directory, and the clean-up keeps either whatever its lock says. The help says how to clear one by hand: read what is in it, `git worktree unlock <path>`, then `git worktree remove <path>`, or `git worktree prune` where the directory is gone.

### 4. The helper

`session_worktree.py <name> [--branch <branch>] [--at <folder>]`, run from the repo or any worktree of it:

1. It fetches, and says so if that failed.
2. It makes the worktree in `<worktree-root>/<name>`, or in `--at`'s folder, on a new branch from the default branch. The branch is named `<name>` unless `--branch` says otherwise. A branch that exists already is checked out as it is.
3. It locks it, with `git worktree lock --reason`.
4. It runs `hydrate_worktree.sh` on it, and prints the path.

- **Run on a worktree that is there already**, it takes the lock where there is none or a released one, hydrates, and makes nothing. This is what a resumed session does. Where another running session holds the lock, or it is of any other form, it changes nothing and exits 1 with the reason.
- **Where no coding tool is among its ancestors** (a person's shell), or the processes cannot all be seen (a sandbox, macOS), it makes the worktree, sets no lock, and says why.
- **Where the lock or the hydration fails**, the worktree stays, and it exits 1 saying which.

It opens no window. `open_worktree.sh` stays the person's, and sets no lock.

### 5. Who uses it

§1.1 names the helper in place of `git worktree add` and `hydrate_worktree.sh`, for:

- a session of any tool that makes a second worktree and stays where it is;
- a session of another tool than Claude Code that makes one for a session to start in. The lock then names the session that made it. The one that starts there is protected by its own process.

A Claude Code session that uses `claude --worktree` or `EnterWorktree` does not need it: Claude Code locks that worktree, and the process works in it. A detached worktree for a review, or a throwaway one, does not need it either: the clean-up never takes one with no branch.

### 6. Removing your own

§1.2 and §1.5 say: when your work has merged, run `git worktree unlock <path>`, then, in a constellation, `hydrate_worktree.sh --dehydrate <path>` as today, then `git worktree remove <path>`. Never `remove -f -f`, which git's message offers and which deletes unsaved work. A lock whose reason names another session is not yours to release. No command of our own is added for this. A session that ends without doing it leaves the worktree to the clean-up.

### 7. With TD-493

TD-493 is built. Its look at the processes comes first and stands: a process in a worktree keeps it, locked or not. This design adds only when a lock ends, and takes the same *cannot see* as a reason to remove nothing.

### 8. The builds

- **TD-524, the clean-up:** `reap_worktrees.sh` and its header, with the test of a reason in `agent_sessions.py`; its suites; cadence.md §1.9 (*it is not locked* becomes *no running session holds its lock, and nobody else does*), §1.2 and §1.5 (section 6); the rationale of those; `cadence-changes.md`. A test in `tests/test_internals_canary.sh` holds the warning of section 3.
- **TD-525, the helper:** `session_worktree.py`, its suite, the payload list in `sync.sh` and the table of file classes; cadence.md §1.1 and §1.8; `open_worktree.sh`'s header; `docs/using.md`; a row in `parity-pairs.md` for the reason; `cadence-changes.md`. It is blocked by TD-524: without that, its locks would never end.

Each test starts a real process as the holder of a lock, ends it, and runs the clean-up. For TD-524: a lock of each of the three forms, held and released; a number used again with another start; any other reason; a lock that changes between the report and the removal; a removal that fails; and processes that cannot be read. For TD-525: each tool as an ancestor, none, a second run by the same session, by a resumed one and by another, and a failed hydration.

## Consequences

- The first `--reap` after TD-524 may remove worktrees that Claude Code's locks have kept for months. Each has landed and is clean.
- A long-running session that never removes its second worktrees keeps them until it ends. The report names it.
- A session that goes on using plain `git worktree add` is as unprotected as today. No check looks for that.

## Revisit triggers

- Claude Code changes its reason. The lock then reads as any other and is kept, and the report says that the form has changed.
- Claude Code releases its own locks when a session ends.
- A worktree is found removed under a session that was using it.
