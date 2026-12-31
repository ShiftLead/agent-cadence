# ADR 2026-12-31: a worktree a session makes is locked in that session's name, and the lock ends with the session

**Status:** proposed, and held. Its five rounds ended on a counted **Hold: split or narrow**, which the judge confirmed: build-changing findings of the design reviews were 4, 2, 1, 1, 1, and rounds 3 to 5 each reopened an earlier one, most often on removing your own worktree (section 6). The person is asked. Class: **wide** (it changes what consumers run from the payload), cap 6. Reach: **far-reaching** (its builds change `files/docs/cadence.md`, which is in this repo's `[far-reaching]`), so the Go is the person's. Record: `docs/reviews/TD-507.md`; in plain words, `docs/synopses/TD-507.md`.
**Date:** 2026-12-31
**Related:** TD-507 (this design); its builds, TD-524 (the clean-up) and TD-525 (the helper); TD-492 and TD-493 (a worktree is in use when a process works in it: the design and its build, both landed); TD-139 (`open_worktree.sh` is the person's); cadence.md §1.1, §1.2, §1.5, §1.8, §1.9.

## Context

`reap_worktrees.sh --reap` removes a worktree when its work has landed, it holds nothing unsaved, no process works in it, and it is not locked. Two things are wrong with the lock.

**A worktree made with plain git has none.** A session that stays in its own directory and works in a second worktree is seen there only while one of its commands runs (TD-492's section 5). Between two commands that worktree can be removed. No unsaved work is lost, since a worktree with any is kept.

**A lock that Claude Code sets can outlive its session.** The clean-up then never removes that worktree, though it was made the way §1.1 gives Claude Code's sessions.

What was tried on 2026-12-31 (Linux, git 2.48.1, Claude Code 2.1.358), in a throwaway repo:

- **Claude Code still locks what it makes**: `claude --worktree <name>`, its `EnterWorktree` tool, and a subagent given a worktree. The reasons were `claude session <name> (pid 3925119 start 78254507)` and `claude agent <name> (pid … start …)`.
- **The name in it is the worktree's, not the session's.** What names the session is the process: its number, and its start in clock ticks since boot, which was the start `/proc/<pid>/stat` gave.
- **The lock outlives the session.** After two sessions (run with `-p`) had ended, both worktrees were still locked. A session that a person leaves at the prompt was not tried; one that is killed can release nothing.
- **A resumed session does not take it again.** One resumed in its worktree ran under the old lock, which named the ended process.
- **Leaving with `ExitWorktree`, *keep*, releases it.**
- **git refuses to remove a locked worktree, and its message offers `remove -f -f`.** That removed one with an unsaved file in it.

And on the person's machine:

- In the 6,620 transcripts written to in the last 7 days, 86 have a session or subagent running `git worktree add` with a new branch, 199 times. Some of these are tests in throwaway repos. Claude Code's own `EnterWorktree` was used in none.
- No worktree there holds a lock of Claude Code's: ShiftLead makes its sessions' worktrees with plain git. A session works in the one it was started in, so TD-493 protects that.
- Five worktrees of one repo hold git's own lock, *initializing*. All five have no branch, and four have no directory.
- The post-merge hook only reports. Nothing is removed until someone runs `--reap`.

So the harm from the first fault is small and rare, and no case of it is known. The second was seen each time a session made with `claude --worktree`, as §1.1 says, ended by itself.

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

The end is Claude Code's own, so one reader serves both. The beginning is ours, so nobody takes the lock for one Claude Code made. The clean-up and the helper read the reason from the `locked` file in the worktree's git directory, since `git worktree list --porcelain` puts quotes and escapes in some.

- **The process** is the coding tool's: the nearest of the helper's ancestors that `agent_sessions.py` knows as Claude Code, Gemini CLI, Codex or Grok Build, by the tests it has for each. For Gemini CLI and Codex, which start a child of their own, it is the topmost of an unbroken chain of that tool's processes. For Claude Code it is always the nearest, the process its own lock names: above a background session there can be a Claude Code that serves several. Where that is a server that holds several sessions (a Grok Build leader, a Codex server), the lock lasts as long as the server.
- **`<who>`** is for a person to read, and nothing is decided by it. It is `SHIFTLEAD_SESSION` where a launcher set that. Otherwise it is the tool's name, with the first 8 characters of `CLAUDE_CODE_SESSION_ID` where the tool is Claude Code and that is set. Any character but an ASCII letter, a digit, `.`, `_`, `-` and a space becomes `-`, and it is cut at 80.

### 2. When a lock is released

The clean-up reads a lock as **released** when all of these hold:

- its reason is, whole, `claude session <name> (pid <n> start <t>)`, `claude agent <name> (pid <n> start <t>)` or the helper's form;
- the clean-up **sees every process of the machine**: TD-493's look found nothing that it cannot see, `/proc/self/ns/pid` is the machine's first set of process numbers (`pid:[4026531836]`, a constant of Linux), and `/proc/1/stat` can be read, which it cannot where other users' processes are hidden;
- no process that runs has the number `<n>` and the start `<t>`. A process in a container has several numbers, one for each set it is in, on the `NSpid` line of `/proc/<pid>/status`, and `<n>` may be any of them. A zombie does not count as running.

Where something needed for this cannot be read, the lock stands. So a clean-up run **inside a container** releases no lock, as today: it cannot see the host's processes. One run on the host knows by the second number a lock that Claude Code set in a container. A **virtual machine**, or another machine, that has the repo at the same path is not seen by any of these signs. Its Claude Code's locks read as released on the host, and the host's read as released in it, which is less than today. What can be lost is, again, a worktree with landed work and nothing unsaved.

A released lock no longer protects, and the worktree is judged as any other: landed, clean, no process in it, nothing nested unsaved. Its row reads `unlocked=yes`.

**The removal** of a worktree that had a released lock asks again first, since time has passed and a session may have been resumed in it. Before `hydrate_worktree.sh --dehydrate`, and again before the unlock, the clean-up takes a new look at the processes. If one works in the worktree, or the lock is held, or its reason is not the one it judged, or the look cannot see everything, it leaves the worktree alone and says so. The reason is read last of all, right before the unlock. Then it runs `git worktree unlock` and `git worktree remove`. If the removal fails, it sets the lock again with the same reason. Where the worktree stays after the dehydration, for either reason, it runs `hydrate_worktree.sh` on it again, since a session may be there, and says so if that failed.

**A worktree that had no lock** can gain one while the clean-up runs. So the clean-up reads the lock of every worktree again before its dehydration, and leaves alone one that had none and has one now. One that stays after its dehydration is hydrated again too.

**A resumed session** is a new process, so its old locks are released:

- In a worktree it works in, its process protects it (TD-493).
- A second worktree is unprotected until the session runs the helper on it again (section 4). For one that Claude Code locked, a subagent's for instance, **that is less than today**, when the old lock stands for good. The two cannot be told apart from outside: an ended session, and one that will be resumed. What can be lost is a worktree with landed work and nothing unsaved.

### 3. Any other lock

A person's, another tool's, and git's *initializing* are left alone, as today. For a worktree that is locked, landed and clean, the report adds a line with the reason, `locked: <reason>`, with control characters shown as `?`. The hook's report stays silent where nothing can be removed, as today.

A reason that begins `claude session ` or `claude agent ` and does not end as section 2 says is Claude Code's in a form we do not know. The lock stands, and the line says that the form has changed.

*initializing* left by an interrupted add gets no rule of its own. Such a worktree has no finished checkout, or no directory, and the clean-up keeps either whatever its lock says. The help says how to clear one by hand: read what is in it, `git worktree unlock <path>`, then `git worktree remove <path>`, or `git worktree prune` where the directory is gone. An unfinished checkout shows its files as deleted, and those already written as untracked too, and git then refuses to remove it. Once you have seen that every untracked path is one of the commit's own files, a single `--force` removes it.

### 4. The helper

`session_worktree.py <name> [--branch <branch>]` makes a worktree, and `session_worktree.py --again <path>` takes one back. It is run from the repo or any worktree of it. `<name>` may hold what `open_worktree.sh` allows: letters, digits, `.`, `_` and `-`.

**To make one:**

1. It fetches, and says so if that failed.
2. It makes the worktree at `<worktree-root>/<name>`. Where something other than an empty directory is there already, it changes nothing and exits 1.
3. The branch is a new one from the default branch, named `<name>` or as `--branch` says. A branch that exists is checked out only where `--branch` names it.
4. It locks the worktree, with `git worktree lock --reason`.
5. It runs `hydrate_worktree.sh` on it.
6. It reads the lock again, and prints the path.

**`--again`** is for a session that has been resumed. It makes nothing, and takes any worktree of the repo by its path, one that Claude Code made among them. Where the lock is this session's already, it stays. Where there is none, or a released one, the helper takes it, unless a process that is neither the helper, nor above it, nor below this session's works in the worktree. That is asked only where a lock would be set. It then hydrates and reads the lock again. Two sessions under one server (section 1) are one holder to it, and it does not refuse the second. It changes nothing and exits 1 with the reason where such a process works there, where another running session holds the lock, or where the lock is of any other form, or cannot be judged (section 2), as in a container.

**It sets a lock only where the clean-up could later release it:** a coding tool is among its ancestors, and it sees every process of the machine, by section 2's test. In a person's shell, a container, a sandbox or on macOS it makes the worktree, or with `--again` hydrates one that has no lock, sets none, says why, and exits 0. With `--again` on a locked one it exits 1 as above, unless the lock names this session's own process. A lock set in a container would never end, since only a clean-up on the host could release it. So a second worktree there is as unprotected as today.

**It exits 1, saying which, and leaves the worktree** where the lock or the hydration fails, or where the last reading finds the worktree gone or, if it set or kept a lock, finds that lock not its own. That catches most cases of a clean-up or a second helper at work at the same moment. A clean-up that has read the reason just before the helper took the lock can still remove the worktree just after the helper's last reading. That moment is short and the worktree's work has landed, so there is no guard file.

It opens no window. `open_worktree.sh` stays the person's, and sets no lock.

### 5. Who uses it

§1.1 names the helper for **a session of any tool that makes a second worktree and stays where it is**. After a resume it runs it with `--again <path>`, once for each second worktree it still uses. §1.1 says this too.

**For a worktree that a session will start in**, in a tool other than Claude Code, §1.1 keeps `git worktree add` and `hydrate_worktree.sh` as they are. That session's own process will protect it, and until then the clean-up keeps it, since a new branch with no commits is never removed. A lock would only hold it for a maker that has no more to do with it.

A Claude Code session that uses `claude --worktree` or `EnterWorktree` does not need it: Claude Code locks that worktree, and the process works in it. A detached worktree for a review, or a throwaway one, does not need it either: the clean-up never takes one with no branch.

### 6. Removing your own

A worktree is yours to remove when your session works in it: you made it for yourself, or you started in it. One you made for another session is that session's. The reason does not settle that: Claude Code's names the worktree, and after a resume it names a process that has ended.

§1.2 says, once your work has merged:

1. If the worktree is locked, go on only where the lock is **your own**, its reason Claude Code's or the helper's with the number and the start of your own tool's process, or **released**, which the report of `reap_worktrees.sh` says: `unlocked=yes` in the worktree's row. Never judge by hand whether a process has ended: in a container or a sandbox it only looks so, and there the report says `unlocked=no`. Any other lock is somebody's wish to keep the worktree, or a session at work: stop, and leave it.
2. In a constellation, `hydrate_worktree.sh --dehydrate <path>`, as today.
3. `git worktree unlock <path>` if it was locked, then `git worktree remove <path>`. Never `remove -f -f`, which git's message offers and which deletes unsaved work.

§1.5, for a worktree you entered and did not make, gets the same rule on the lock. No command of our own is added for this. A session that ends without doing it leaves the worktree to the clean-up.

### 7. With TD-493

TD-493 is built. Its look at the processes comes first and stands: a process in a worktree keeps it, locked or not. This design adds when a lock ends, and a second look before such a worktree is removed. It takes the same *cannot see* as a reason to remove nothing.

### 8. The builds

- **TD-524, the clean-up:** `reap_worktrees.sh` and its header, with the test of a reason, and of seeing every process, in `agent_sessions.py`, as functions a test can stand in for; its suites; cadence.md §1.9 (*it is not locked* becomes *no running session holds its lock, and nobody else does*), §1.2 and §1.5 (section 6); the rationale of those; the comment in `git-hooks/post-merge` that lists the guards; `cadence-changes.md`. A test in `tests/test_internals_canary.sh` holds the warning of section 3.
- **TD-525, the helper:** `session_worktree.py`, its suite, the payload list in `sync.sh` and the table of file classes; cadence.md §1.1 and §1.8, and their rationale; `open_worktree.sh`'s header and its usage line; `docs/using.md`; in `parity-pairs.md` a row for the reason, and the helper among the readers of `worktree-root`, with `tests/test_worktree_root.sh`; `cadence-changes.md`. It is blocked by TD-524: without that, its locks would never end. Between the two, a resumed session has no command to take a lock back.

The suites stand in for the functions that read `/proc` where a case needs a container or hidden processes, and for the test of seeing every process, so that they pass inside a container too.

Each test starts a real process as the holder of a lock, ends it, and runs the clean-up. For TD-524: a lock of each of the three forms, held and released; a number used again with another start; any other reason; a lock that changes, or that is new, between the report and the removal; a session that starts in it between the two; a removal that fails, and one called off after the dehydration; a holder in another set of process numbers; and each sign that not every process is seen. For TD-525: each tool as an ancestor, a chain of one tool, and none; a Claude Code under another; a path that is taken; a branch that exists; `--again` by the same session, by a resumed one, by another, and where another process works; a place where no lock is set, with a worktree that has one and one that has none; a lock that is not its own at the last reading; and a failed hydration.

## Consequences

- The first `--reap` after TD-524 may remove worktrees that Claude Code's locks have kept for months. Each has landed and is clean.
- A clean-up run inside a container still removes no worktree that is locked, its own sessions' among them.
- In a constellation the helper locks the topic's worktree and not the sibling repos' worktrees nested in it. A sibling's own clean-up can take one of those between two commands, as today.
- A long-running session that never removes its second worktrees keeps them until it ends. The report names it.
- A session that goes on using plain `git worktree add` is as unprotected as today. No check looks for that.

## Revisit triggers

- Claude Code changes its reason. The lock then reads as any other and is kept, and the report says that the form has changed.
- Claude Code releases its own locks when a session ends.
- A worktree is found removed under a session that was using it.
