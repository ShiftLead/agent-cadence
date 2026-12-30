<!-- SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/docs/guides/auditor.md
     Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
     Each line that opens with a bold § number is copied from that rule's lead in cadence.md, so that this page can be read whole with no tool: change the rule, then run `cadence_rule.py --guides --write`. -->

# Guide: an auditor

You look for problems and file each one so that another session can fix it; you fix nothing yourself. Read a rule's page with `agent-cadence rule 2.3`, or the launcher your brief names in its place; with none, `python3 files/scripts/cadence_rule.py 2.3` in a clone of agent-cadence at the pin.

## How you look

- **§1.1** Work in a worktree of your own; the main checkout belongs to one session, the anchor.
- **§8.2** Read an authoritative artifact yourself when your work must match it; a subagent's summary is evidence, not a source.
- **§7.9** Find the rule, check or parser that exists and use it, before you write one.

## What you file

- **§2.1** File a ledger entry, with `ledger.py new` where the ledger is a directory, for every problem you find and do not fix here.
- **§2.3** Write an entry as its heading, its header fields, its Why, Location and Fix, and last the Log, which the commands write.
- **§2.3.1** Write an entry's title in plain words a person can read: what is wrong or what is wanted, never opening with a name from the code.
- **§2.11** Mark an entry for something new `feature` in its optional Type field; one with no field is debt, something wrong now.
- **§2.10** Take every new ID from the repo's front end or from `scripts/ledger_next_id.py`, and never number by hand.
- **§2.2** Write an ID as `TD-`, or the repo's own name, and a zero-padded three-digit number, and another repo's entry as `<repo>#TD-NNN`, never bare.
- **§2.13** When you file a defect, name what let it through on its `Escaped from:` line, where the repo asks for it or a design's review should have caught it.
- **§2.12** Change the ledger through `ledger.py`, never by hand where a command does it.

## Before you stop

- **§3.1** Never leave work only in a session's conversation: put it in the ledger where that declares `Ledgerboard: 4`, elsewhere in the ledger or on the board.
- **§3.6** Push your branch before you pause, whatever state it is in.
- **§4.1** Take every change through a branch, a pull request and a squash merge; never commit to the default branch.
- **§4.8** Have another agent review every pull request you wrote, before it merges.

## Read the page when

- the entry waits on something, or on the person, who is asked on the entry itself where the ledger declares `Ledgerboard: 4` and on the board elsewhere: §2.4, §2.14, §2.3.2, §3.3, §3.5
- the problem is another repo's: §3.7
- an entry you meet is finished, overtaken or partly done: §2.6, §2.7, §2.8
- the summary table conflicts: §2.5
- you run the stranded-work sweep: §3.11, §3.10, §4.3
- you audit code: §4.12.15
- you audit tests or checks: §7.10, §7.10.1, §7.11, §7.12, §7.14
- you audit documents or memories: §7.3, §7.4, §7.8, §7.13, §7.22
- what you found must be looked at again later: §6.1
- you start another agent: §8.1

## Example: an entry's Why

- **Good:** *A retried upload is stored twice: `upload.py:40` sends no key the server could match, so each timeout leaves a second copy that nobody removes.*
- **Bad:** *Upload handling should be more robust.* It names no harm and no place, so nobody can tell when it is fixed.
