# ADR 2026-12-31: the lock Claude Code puts on a worktree stops protecting it once its session has ended

**Status:** proposed, and held. **The author now recommends not building it:** a trial after round 8 showed that Claude Code releases these locks itself (Context). Round 8's design review called nothing build-changing; the trial of its first finding made that one so (F87). The closing fact-check read the trial's evidence and upheld it. The counted verdict after round 8 is **Hold: split or narrow**, and the judge raised it to the person: whether to build this at all is theirs. An earlier design, with a command that locks a worktree for a session, ended its five rounds on a counted **Hold: split or narrow**. Paul's answer of 2026-12-31 was *Split it, clean-up first*, and this is the clean-up alone. The command is TD-525. Class: **wide** (it changes what consumers run from the payload), cap 6. Reach: **far-reaching** (its build changes `files/docs/cadence.md`, which is in this repo's `[far-reaching]`), so the Go is the person's. Record: `docs/reviews/TD-507.md`; in plain words, `docs/synopses/TD-507.md`.
**Date:** 2026-12-31
**Related:** TD-507 (this design); TD-524 (its build); TD-525 (the command, a later piece of work with a design of its own); TD-492 and TD-493 (a worktree is in use when a process works in it: the design and its build, both landed); cadence.md §1.2, §1.5, §1.9.

## Context

`reap_worktrees.sh --reap` removes a worktree when its work has landed, it holds nothing unsaved, no process works in it, and it is not locked. Claude Code locks each worktree it makes, and that lock can outlive the session. The clean-up then leaves the worktree alone, though it was made the way §1.1 gives Claude Code's sessions, until something releases the lock.

What was tried on 2026-12-31 (Linux, git 2.48.1, Claude Code 2.1.358), in a throwaway repo:

- **Claude Code locks what it makes**: `claude --worktree <name>`, its `EnterWorktree` tool, and a subagent given a worktree. The reasons were `claude session <name> (pid 3925119 start 78254507)` and `claude agent <name> (pid … start …)`.
- **The name in it is the worktree's, not the session's.** What names the session is the process: its number, and its start in clock ticks since boot, which was the start `/proc/<pid>/stat` gave.
- **The lock outlives the session.** After two sessions (run with `-p`) had ended, both worktrees were still locked. A session that a person leaves at the prompt was not tried; one that is killed can release nothing.
- **A resumed session does not take it again.** One resumed in its worktree ran under the old lock, which named the ended process.
- **git refuses to remove a locked worktree, and its message offers `remove -f -f`.** That removed one with an unsaved file in it.

**Claude Code releases such locks itself, later.** This was found after round 8 and tried on 2.1.358, in throwaway repos with a home folder of their own:

- An interactive session left open released the locks of ended sessions 622 seconds after it started, in both runs where a sweep was due. In the run that had one, it left alone a lock whose process still ran.
- A sweep covers the repo its session is in. A lock of an ended session in a second repo stayed.
- Sweeps are spaced out for the whole login, by the time in `.last-cleanup` in its folder. A session started 25 seconds after one had run made none in 700 seconds; with that time set two days back, one ran. How long the space is was not found.
- A short `-p` run made none. Claude Code's own messages say that it skips a repo whose root is not trusted; that was not tried.

- What the trial does not show: it had a dummy key and no network, so a switch that Anthropic sets from its servers stood at its default. One message was typed into each session, and failed. The process of the lock left alone was a `sleep`, and that lock and the one in the second repo were set by hand on worktrees Claude Code had made.

Among what is left for this design: a repo where no session stays open for ten minutes when a sweep is due, versions of Claude Code without the sweep, more locks than one sweep takes (its messages name a limit), and settings that make it skip its sweep. How many real locks that is was not measured. Once a lock is released, the clean-up removes the worktree as it does today.

On the person's machine no worktree holds a lock of Claude Code's, since ShiftLead makes its sessions' worktrees with plain git. Five worktrees of one repo hold git's own lock, *initializing*, left by an add that did not finish. All five have no branch. Four have no directory, and the fifth is a complete, clean checkout.

The post-merge hook only reports. Nothing is removed until someone runs `--reap`.

## Options

1. **Do nothing but correct the script's help**, which says that nothing clears such a lock. Claude Code releases them where a session stays open long enough when a sweep is due, and a person unlocks the rest by hand. TD-524 is then cut down to that correction. **Recommended since the trial.**
2. **The clean-up reads Claude Code's lock as released once the process it names has gone.**
3. **That, and a command that makes a worktree and locks it for a session.** This was the earlier design. The fault the command cures is small and no case of it is known, and its rounds did not settle.
4. **A lock older than some number of days counts as released.** It needs no look at a process, but a session can run for weeks, and a day-old lock of a session that has ended would still stand.

Chosen: **2**, by Paul's answer, which came before the trial. The person is asked again.

## Decision

### 1. When a lock is released

The clean-up reads the reason from the `locked` file in the worktree's git directory, since `git worktree list --porcelain` puts quotes and escapes in some. The lock is **released** when all of these hold:

- its reason is, whole, `claude session <name> (pid <n> start <t>)` or `claude agent <name> (pid <n> start <t>)`, `<n>` and `<t>` in digits;
- the clean-up **sees every process of the machine**: TD-493's look found nothing that it cannot see, `/proc/self/ns/pid` is the machine's first set of process numbers (`pid:[4026531836]`, a constant of Linux), and `/proc/1/stat` can be read, which it cannot where other users' processes are hidden;
- **no Claude Code of another user hides where it works.** TD-493's look passes over one whose directory it cannot read, one that runs as root in a container for instance. While such a process runs, no lock is released, since it could be a session resumed in any of these worktrees. What counts as one is what any user can read: its name is `claude`, or it was started by its versioned path, as `_is_claude()` tests both, or its name is `node` and the text `claude` is anywhere in its command line, a path included. Another `node` does not count, or a server that runs as root would hold every lock;
- no process that runs has the number `<n>` and the start `<t>`. A process in a container has several numbers, one for each set it is in, on the `NSpid` line of `/proc/<pid>/status`, and `<n>` may be any of them. A zombie does not count as running.

Where something needed for this cannot be read, the lock stands.

A released lock no longer protects, and the worktree is judged as any other: landed, clean, no process in it, nothing nested unsaved. Its row reads `unlocked=yes`.

### 2. The removal

Time passes between the report and the removal, and a session may have started or been resumed in the worktree. So for **every** worktree it is about to remove, locked or not, the clean-up asks again: once before `hydrate_worktree.sh --dehydrate`, and once more as the last thing before the removal. It leaves the worktree alone, and says so, unless:

- a new look at the processes, by TD-493's test, finds none in the worktree and nothing that it cannot see. That is the test the report uses, so a clean-up inside a container still removes a worktree with no lock. Where a released lock is to be lifted, section 1's whole test must hold again;
- its lock is as it was judged: none where there was none, and the same reason where there was a released one. This is read last.

Then it runs `git worktree unlock` where there was a released lock, and `git worktree remove`. Where the unlock fails, it removes nothing and says so. A removal can fail in three ways, and `git worktree list` and a look for the directory tell them apart:

- **git refused**, and the worktree is still registered. The clean-up sets the lock again with the same reason, where it lifted one. Where that fails, it says that the worktree has no lock of its session's now.
- **The deletion stopped part way**, on a file this user may not delete for one. git has then dropped the registration all the same (seen on 2.48.1), so there is nothing to lock or to hydrate. The clean-up says that git no longer knows the worktree and names the directory left behind, for a person to delete. It does not say that it removed the worktree, and it keeps the branch. A later run deletes that as any landed branch with no worktree.
- **It was gone already**, removed by hand or by a second run: not registered, and no directory. The clean-up says that, and keeps the branch as in the case above.

Where a worktree stays, still registered, though its dehydration ran, in full or in part, the clean-up runs `hydrate_worktree.sh` on it again, since a session may be there, and says so if that failed. That is the usual hydration, so it has its limits: the worktree's `settings.local.json` is refreshed from the main checkout's, which drops a permission granted only there, and a nested worktree that `docs/nested-repos.txt` does not name is not made again. In a constellation it also makes the nested worktrees that a worktree never hydrated did not have.

A session that starts in the worktree in the instant between the last look and the removal is not seen, as today.

### 3. A lock that stands

A person's lock, another tool's, and git's *initializing* are left alone, as today. For every worktree that is landed and clean and whose lock stands, one of Claude Code's too, the report adds a line with the reason, `locked: <reason>`, with control characters shown as `?`. For one in a form of section 1 the line goes on with why it stands: its process runs, or this run cannot tell, and what it could not see. The hook's report stays silent where nothing can be removed, as today.

A reason that begins `claude session ` or `claude agent ` and does not end as section 1 says is Claude Code's in a form that this clean-up does not read: one with no start, for instance, which Claude Code's own program allows for. The lock stands, and the line says that the form is not one it reads.

*initializing* gets no rule of its own. Of the five known, the clean-up would keep each with no lock too: a worktree with no directory is not clean, and one with no branch never counts as landed. The help says how a person clears one by hand, and that a session puts the case to them: read what is in it, `git worktree unlock <path>`, then `git worktree remove <path>`, which works where the directory is gone too (seen on 2.48.1). Never `git worktree prune`, which also drops each unlocked worktree whose directory only a container can see. An unfinished checkout shows its files as deleted, and those already written as untracked too, and git then refuses to remove it. Once you have seen that every untracked path is one of the commit's own files, a single `--force` removes it.

### 4. What the rules tell a session

A session lifts no lock. §1.2 says, for a worktree whose work has merged: **where it is locked, leave it.** The clean-up removes it once its lock is Claude Code's and released, by section 1. Any other lock, and one that no clean-up can judge, is for a person to lift. A session never runs `git worktree unlock`, nor `remove -f -f`, which git's message offers and which deletes unsaved work. Its tool's own command for leaving a worktree, `ExitWorktree` in Claude Code, stays the way to remove one that it made with `EnterWorktree` in the same session. §1.5, for a worktree it entered and did not make, says the same, and has the session look for a lock before it dehydrates: a locked worktree is left as it is, hydrated.

So a session needs no way to tell whose a lock is. The earlier design gave it one, and four of its five rounds raised a finding on that rule, build-changing in three. The cost is that a worktree under Claude Code's lock stays until its session has ended and someone runs `--reap`.

### 5. What it does not see

- **A resumed session** is a new process, so its old locks are released. In a worktree it works in, its process protects it (TD-493), or, where it is another user's and hides its directory, no lock is released at all while it runs (section 1). A second worktree that Claude Code locked, a subagent's for instance, is then protected only while a command runs in it. **That is less than today**, when the old lock stands until a sweep of Claude Code's own releases it. An ended session and one that will be resumed cannot be told apart from outside.
- **A clean-up run inside a container releases no lock**, as today: it cannot see the host's processes. One run on the host can judge a lock that Claude Code set in a container, by the second number, where both have the repo at the same path. Where only the container has it, a person clears the lock by hand, as today.
- **Another user's process that section 1 does not take for Claude Code**, a shell or an install under some other name, whose directory cannot be read, is not seen, as TD-493 says. In a worktree that Claude Code locked, that lock no longer covers it once its session has ended. **That is less than today.**
- **WSL2** probably runs each distribution in a set of process numbers of its own (not tried). Then no lock is released there, as today, and the report's line says why.
- **A virtual machine**, or another machine, that has the repo at the same path is not seen by any of these signs. A lock set there reads as released here, and the other way round, and its processes are not seen either. So any worktree of a session there can be removed while the session works in it, where today its lock keeps it, at least until a sweep of Claude Code's own (whether one releases such a lock was not tried). **That is less than today.**
- **A container given a clock of its own** has other start times, so a lock set in it reads as released on the host. Its processes are seen there, so a worktree is then protected only while a process works in it.

In each case the most that can be lost is a worktree with landed work and nothing unsaved.

### 6. The build

**TD-524**, one pull request:

- `reap_worktrees.sh` and its header, which tells a person today to judge a lock by its process and unlock by hand;
- in `agent_sessions.py`, the test of a reason, the test of seeing every process, and the test for another user's Claude Code, which `working()` drops today, as functions a test can stand in for;
- cadence.md §1.9 (*it is not locked* becomes *no lock holds it: Claude Code's ends with its session, and any other stands*), §1.2 and §1.5 (section 4), with the rationale of those three;
- the comment in `git-hooks/post-merge` that lists the guards; `cadence-changes.md`;
- `tests/test_reap_worktrees.sh`, whose case 9 holds a worktree by a lock that names process 1 with a start it does not have, and so must name a process that runs; `tests/test_agent_sessions.sh`; and in `tests/test_internals_canary.sh` a test of the warning in section 3.

The suites stand in for the functions that read `/proc` where a case needs a container or hidden processes, and for the test of seeing every process, so that they pass inside a container too. A deletion that stops part way is played by a stand-in `git`, since a read-only directory does not stop root. The release tests start a real process as the holder of a lock, end it, and run the clean-up. The cases: each of the two forms, held and released; a number used again with another start; any other reason, and a form it does not read; a lock that changes, or that is new, between the report and the removal; a session that starts in the worktree between the two; a removal that git refuses, one whose deletion stops part way, and one called off after the dehydration; a worktree with no lock, landed and clean, that a clean-up inside a container still removes; a holder in another set of process numbers; each sign that not every process is seen; and another user's Claude Code whose directory cannot be read, by each of its three marks, and another user's `node` that is none.

## Consequences

- The first `--reap` after TD-524 may remove worktrees that Claude Code's locks have kept for long, where no sweep of its own reached them. Each has landed and is clean.
- A worktree made with plain git by a session that works elsewhere is as unprotected as today. TD-525 is about that.

## Revisit triggers

- Claude Code changes the end of its reason. The lock then reads as any other and is kept, and the report says that it does not read the form. A changed beginning is kept too, with no such word.
- Claude Code releases its own locks: met, by the trial in Context.
- A worktree is found removed under a session that was using it.
