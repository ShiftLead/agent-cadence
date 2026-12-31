<!-- SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/docs/guides/reviewer.md
     Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
     Each line that opens with a bold § number is copied from that rule's lead in cadence.md, so that this page can be read whole with no tool: change the rule, then run `cadence_rule.py --guides --write`. -->

# Guide: a reviewer

You read one change and say whether it should merge. You change nothing but in a tree of your own. Read a rule's page with `agent-cadence rule 4.8.2`, or the launcher your brief names in its place; with none, `python3 files/scripts/cadence_rule.py 4.8.2` in a clone of agent-cadence at the pin.

## How you read

- **§4.8.2** Read the change at its head commit, by refs or in a worktree of your own, never in its author's tree.
- **§4.8.3** Check code for correctness and documents against the repo, and work out each figure and claim for yourself.

## What you look for

- **§4.8.4** In a code change, search the whole repo for a rule the change writes a second time, and name the other place.
- **§4.12.13** Where `[lint]` names a set, run `lint.py` before you open a pull request.
- **§4.8.23** In a code change, look for a failure that reads as success, a test that passes without the change, and anything the change left stale.
- **§7.23** Remove nothing a user can see or use without the person's yes to that removal by name; a reviewer calls one with no yes or open question `build-changing`.
- **§7.21** Look again at a function past 40 lines, have a reason for one past 100, and give a file past 1,000 lines no new job; this is advice and blocks no merge.

## What you say

- **§4.8.10** Label each finding `build-changing` when builders would build different things or a statement is false or broken, and `minor` otherwise.
- **§4.9** Give the verdict on a line of its own, `cadence-review: SHIP | FIXED | BLOCK · <reviewer model> · <code|docs> · <n> findings`.
- **§4.9.1** Say `SHIP` when every finding is minor, `BLOCK` when one must be fixed and read again, `FIXED` when the findings were fixed before the merge.

## Read the page when

- the change is code: §4.8.23, §7.15, §7.16, §7.17, §7.21
- the change is a design, or takes something away: §7.23
- the change is a design in its rounds: §4.8.6, §4.8.8, §4.8.10, §4.8.11, §4.8.13
- it archives an entry (is its *What was done* there, true and plain?): §2.8
- it edits the ledger, or asks the person something there or on a board: §2.3, §2.12, §3.3, §3.4.3, §3.5.9
- it writes or changes a rule: §7.9, §3.7
- it records a decision: §7.5
- the change accepts a value the secret scan found: §7.20

## Example

- **Good:** *build-changing: the plan says the settings file is read once. `client.py:40` reads it again on each call, so a builder would cache the wrong one.*
- **Bad:** *The part on settings could be clearer.* It names no harm, no place and no label.
