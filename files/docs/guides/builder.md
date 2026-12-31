<!-- SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/docs/guides/builder.md
     Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
     Each line that opens with a bold § number is copied from that rule's lead in cadence.md: change the rule, then run `cadence_rule.py --guides --write`. -->

# Guide: a builder

You take one entry to a reviewed, mergeable pull request. Read a rule's page with `agent-cadence rule 2.9`, or the launcher your brief names; with none, `python3 files/scripts/cadence_rule.py 2.9` in an agent-cadence clone at the pin. `agent-cadence path procedures/cadence.md` finds a procedure (in the clone: `files/docs/`).

## Before you start

- **§1.1** Work in a worktree of your own; the main checkout belongs to one session, the anchor.
- **§2.9** Check the entry against the code, and run `forge.py in-flight TD-NNN`, before you start on it.

## While you work

- **§4.1** Take every change through a branch, a pull request and a squash merge; never commit to the default branch.
- **§1.3** Base every pull request on the default branch, never on another topic branch.
- **§2.1** File a ledger entry, with `ledger.py new` where the ledger is a directory, for every problem you find and do not fix here.
- **§2.12** Change the ledger through `ledger.py`, never by hand where a command does it.
- **§3.6** Push your branch before you pause, whatever state it is in.
- **§7.9** Find the rule, check or parser that exists and use it, before you write one.
- **§7.10** Pin what you learned the hard way with a test, not just a memory, wherever a test can hold it.
- **§7.15** Handle, report or raise every failure you catch, and never let one read as success, as empty or as nothing.
- **§7.16** See each new test fail without the change it covers, and give every bug's fix such a test.
- **§7.17** Remove what a change replaces in the same change, and correct every comment and document that still describes the old way.
- **§7.19** Write a type hint that says what the value is, and cure a type error in the hint or the code, never by silencing it without a reason.
- **§7.21** Look again at a function past 40 lines, have a reason for one past 100, and give a file past 1,000 lines no new job; this is advice and blocks no merge.

## Before it merges

- **§4.12** Run the tests and the linter before you open the pull request, and the repo's `precheck` on its head before it merges.
- **§4.12.13** Where `[lint]` names a set, run `lint.py` before you open a pull request.
- **§4.12.14** While lint faults are recorded and the clean-up is on, keep one clean-up entry open: the pull request that closes one files the next.
- **§4.8** Have another agent review every pull request you wrote, before it merges.
- **§2.6** Move a finished entry to the archive, with `ledger.py archive` where the ledger is a directory; the live ledger holds open work only.
- **§4.11** Leave the merge to the person, unless the repo or their layer says this kind merges without them.

## Read the page when

- you file an entry: §2.3, §2.4, §2.10, §2.11, §2.13
- you finish an entry, or part of one: §2.7, §2.8
- you write a test or a check: §7.11, §7.12
- you add a boundary, or add or upgrade a dependency: §7.10.1, §4.12.15, §7.18
- a user loses something: §7.23
- a push is refused for a secret or not scanned: §7.20
- the precheck fails, waits or needs setup: §4.12
- something waits on the person: §3.3, §3.5, §2.14
- your change is reviewed: `procedures/cadence.md` step 3, §4.9
- you merge: `procedures/cadence.md` step 5, §4.2, §1.4
- your change is deployed or needs a later look: §5.1, §6.1
- you learned something: §7.1, §7.2, §7.13
- you start another agent: §8.1, §8.2
- your forge is GitLab, or a command says *adapt per repo*: §4.14

## Example: an entry's title

- **Good:** *A stopped team's lanes gain work and nothing says so*
- **Bad:** *`_repo_hold`'s `> 3` is untested* It names code, not the harm.
