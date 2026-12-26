<!-- SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/docs/guides/README.md
     Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR. -->

# Guides

A guide is the one page a session reads for its role; it reads any rule by its number when the guide says to. A session with no guide of its own reads `session.md`. `agent-cadence path guides/reviewer.md` prints a guide's path.

| Guide | For |
|---|---|
| [`builder.md`](builder.md) | writes the code, tests or documents of an entry |
| [`reviewer.md`](reviewer.md) | reads a pull request or a design and gives a verdict |
| [`designer.md`](designer.md) | writes a design and takes it through its rounds |
| [`auditor.md`](auditor.md) | looks for problems and files them |
| [`session.md`](session.md) | a person's own session, and any role with no guide of its own |

## Keeping a guide true

Whoever changes a rule does this in the same pull request:

- **A changed lead:** run `cadence_rule.py --guides --write`, which copies it to every guide that has the rule. Never type those lines.
- **A new rule:** give it a lead, then choose its place: a line some role follows every time, a number under *Read the page when* (which covers the rule's sub-rules too), or the list below.
- **A guide stays within 4,000 characters.** `tests/test_cadence_rule.sh` in agent-cadence holds this and the copies, and fails for a rule with no lead or no place.

## Rules in no guide

One rule a line, with why no role needs it.

- §4.4: what a service account may push by itself; no session does it.
- §4.5: how a tool lands the person's own act, on an entry or on a board; the tool applies it.
- §4.6: the audit `check_cadence.py --since` makes; the tool applies it.
- §4.6.1: which of a tool's pull requests for the person pass with no review; the tool applies it.
- §4.6.3: when a tool's lift of a gate passes with no review; the tool applies it.
- §4.6.4: when the gate sweep's lifts pass with no review; the tool applies it.
- §9.7: how a script spells a roster entry; the scripts apply it.
- §9.11: how a script reads a missing or stale roster entry; the scripts apply it.
- §9.17: about how the cadence itself may grow; nothing a session does.
