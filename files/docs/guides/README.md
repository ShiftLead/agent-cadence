<!-- SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/docs/guides/README.md
     Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR. -->

# Guides

A guide is the one page a session reads for its role; it reads any rule by its number when the guide says to. `agent-cadence path guides/reviewer.md` prints a guide's path.

| Guide | For |
|---|---|
| [`builder.md`](builder.md) | writes the code, tests or documents of an entry |
| [`reviewer.md`](reviewer.md) | reads a pull request or a design and gives a verdict |

## Keeping a guide true

Whoever changes a rule does this in the same pull request:

- **A changed lead:** run `cadence_rule.py --guides --write`, which copies it to every guide that has the rule. Never type those lines.
- **A new rule:** choose its place, as a line the role does every time, as a number under *Read the page when*, or in the list below.
- **A guide stays within 4,000 characters.** `tests/test_cadence_rule.sh` in agent-cadence holds this and the copies.

## Rules in no guide

One rule a line, with why no role needs it.

- §4.4: what a service account may push by itself; no session does it.
- §4.6: the audit `check_cadence.py --since` makes; the tool applies it.
- §4.7: set once for a repo, when it adopts the cadence.
- §9.17: about how the cadence itself may grow; nothing a session does.
