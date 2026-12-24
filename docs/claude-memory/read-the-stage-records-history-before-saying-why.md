---
name: read-the-stage-records-history-before-saying-why
description: why ShiftLead's home started a session or asked a question is read from the stage record's commits, not worked out from its code
metadata:
  type: feedback
---

Before telling Paul why ShiftLead's home did something to an entry, read the record's history: `git log origin/shiftlead/state -- entries/TD-n.json`, then `git show <commit>:entries/TD-n.json` for each step. Each commit is one act, with its time.

**Why:** On 2026-12-23 I told Paul that his answer's label (*Split it*) made the home forget TD-317's merged pull request and ask a needless question. I had read that in the code (`_move` in `stage_make.py` clears a pull request it reads as merged) and not checked that it happened. The record's commits show the pull request was never dropped. ShiftLead's own reading (shiftlead#TD-3776) is that the home applied the answer while its view of the pull request was older than the merge.

**How to apply:** code shows what can happen; the record shows what did. Say which of the two a claim rests on.
