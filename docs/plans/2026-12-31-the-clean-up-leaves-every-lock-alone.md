# ADR 2026-12-31: the clean-up leaves every locked worktree alone, and says why it is locked

**Status:** accepted: Paul's answer of 2026-12-31 on TD-507 decides it (#682), and #676 builds it. Class: **wide** (it changes what consumers run from the payload). Reach: **far-reaching** as reviewed; as decided it changes no rule. Record: `docs/reviews/TD-507.md`; in plain words, `docs/synopses/TD-507.md`.
**Date:** 2026-12-31
**Related:** TD-507 (this decision); TD-524 (its build, in the same pull request); TD-525 (a command and a mark of our own, for every tool: a design still to be made); TD-492 and TD-493 (a worktree is in use when a process works in it); cadence.md §1.9.

## Context

`reap_worktrees.sh --reap` removes a worktree when its work has landed, it holds nothing unsaved, no process works in it, and it is not locked. git lets anyone lock a worktree and give a reason. Three kinds of lock are known:

- **Claude Code's**, on each worktree it makes. Tried on 2026-12-31 with 2.1.358: the reason names a process and its start, and the lock was still there after its session had ended. In the same day's trials a later session of Claude Code released such locks itself, in its own repo, about ten minutes after it started, though not on every start.
- **git's own**, *initializing*, while it makes a worktree. An interrupted add leaves it behind. Five worktrees of one repo on the person's machine hold it. Four have no directory. The fifth is a complete, clean checkout with no branch.
- **A person's**, or another tool's.

The report said only `unlocked=no`. The script's help spoke of Claude Code's locks alone, said that nothing clears one, and told the reader to judge a lock by whether its process is gone.

Two designs were reviewed before this one: a command that locks a worktree for a session (rounds 1 to 5), and a clean-up that reads Claude Code's reason and releases the lock once its process has gone (rounds 6 to 8). Each ended on a Hold, and the person decided.

## Options

1. **The clean-up reads Claude Code's reason** and treats the lock as ended with its process. It rests on one tool's wording, which that tool may change, and does nothing for the others.
2. **Leave the locks to Claude Code**, which releases some itself, and only correct the help. It rests on one tool's behaviour too.
3. **The clean-up leaves every lock alone, reports its reason, and its help says how a person clears one.** A mark of our own, which the clean-up can read whatever tool made the worktree, is designed separately.

Chosen: **3**. Paul's reason: *"We cannot rely on claude code functionality - we could be using grok, gemini, codex, other down the road. We do need to make sure we do not break because of the individual functionality of a cli."*

## Decision

1. **A lock keeps its worktree, whoever set it and however old it is.** The clean-up lifts none, and decides nothing from the reason. There is no mark of our own yet. TD-525 designs one, and what the clean-up then does with it.
2. **The report gives the reason.** Under every locked worktree it adds the line `locked: <reason>`, or `locked: no reason given`. The reason is as `git worktree list --porcelain` prints it, which puts one with control characters in quotes and escapes, so it is always one line. Unlike `in use by:`, it is given for work that has not landed too: none of the five known *initializing* locks is on a worktree that counts as landed. The hook's report stays silent where nothing can be removed, as before.
3. **The help says how to clear a lock by hand.** That is for whoever set it, or the person, once whoever set it is done with the worktree. Best is to unlock it and let the next run judge it. For removing it at once, the help lists what to look at first: files saved nowhere else, commits on no branch, and other repos nested in it. It names no tool that will do this. It warns against `remove -f -f`, which git's own message offers and which deletes unsaved work, and says that a directory can look gone only because a container has it.
4. ***initializing* gets no rule of its own.** The same steps clear it, a worktree with no directory included (tried on git 2.48.1). The help adds how to see whether an unfinished checkout holds anything: `git reset` in it makes its status true.

## Consequences

- A worktree whose lock outlives its session stays until a tool or a person lifts the lock. It costs disk, and no work is lost.
- A second worktree made with plain git is as unprotected as before, between two commands of the session that uses it. TD-525 is about that.
- A tool that changes how it words or releases its locks changes nothing here.

## Revisit triggers

- TD-525's design gives the clean-up a mark of our own to read.
- Locks that nobody lifts pile up on a machine, by the report's `locked:` lines.
