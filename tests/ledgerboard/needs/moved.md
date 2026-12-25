# Ledger

Ledgerboard: 4
People: pat, sam
Delegates: ops for pat (release)
Not answers: Say that again

## TD-1: An answer two days old

**Priority:** Medium
**Added:** 2026-11-01
**Blocked by:** decision (pat)

**Ask:** Ship number 1?

**Log:**
- 2026-11-20: gate added: decision (pat)
- 2026-12-08: answered: decision (pat) — by pat; answer "Hold: wait for the numbers"

## TD-2: An answer three days old

**Priority:** Medium
**Added:** 2026-11-01
**Blocked by:** decision (pat)

**Ask:** Ship number 2?

**Log:**
- 2026-11-20: gate added: decision (pat)
- 2026-12-07: answered: decision (pat) — by pat; answer "Hold: wait for the numbers"

## TD-3: A returned answer behind work in flight

**Priority:** Medium
**Added:** 2026-11-01
**Blocked by:** TD-30, decision (pat)

**Ask:** Ship number 3?

**Log:**
- 2026-11-20: gate added: decision (pat)
- 2026-12-01: answered: decision (pat) — by pat; answer "Hold: wait for the numbers"

## TD-4: A Not yet on a returned answer

**Priority:** Medium
**Added:** 2026-11-01
**Asks again:** 2027-01-08
**Blocked by:** decision (pat)

**Ask:** Ship number 4?

**Log:**
- 2026-11-20: gate added: decision (pat)
- 2026-12-01: answered: decision (pat) — by pat; answer "Hold: wait for the numbers"
- 2026-12-09: kept waiting: decision (pat) — by pat; answer "Not yet"; asks again 2027-01-08

## TD-5: Not clear followed by a Not yet

**Priority:** Medium
**Added:** 2026-11-01
**Asks again:** 2027-01-08
**Blocked by:** decision (pat)

**Ask:** Ship number 5?

**Log:**
- 2026-11-20: gate added: decision (pat)
- 2026-12-01: answered: decision (pat) — by pat; answer "Not clear"
- 2026-12-09: kept waiting: decision (pat) — by pat; answer "Not yet"; asks again 2027-01-08

## TD-6: Not clear on its own

**Priority:** Medium
**Added:** 2026-11-01
**Blocked by:** decision (pat)

**Ask:** Ship number 6?

**Log:**
- 2026-11-20: gate added: decision (pat)
- 2026-12-09: answered: decision (pat) — by pat; answer "Not clear."

## TD-7: A declared non-answer followed by a Not yet

**Priority:** Medium
**Added:** 2026-11-01
**Asks again:** 2027-01-08
**Blocked by:** decision (pat)

**Ask:** Ship number 7?

**Log:**
- 2026-11-20: gate added: decision (pat)
- 2026-12-01: answered: decision (pat) — by pat; answer "say that again"
- 2026-12-09: kept waiting: decision (pat) — by pat; answer "Not yet"; asks again 2027-01-08

## TD-8: An old kept waiting line holds nothing

**Priority:** Medium
**Added:** 2026-11-01
**Blocked by:** decision (pat)

**Ask:** Ship number 8?

**Log:**
- 2026-11-20: gate added: decision (pat)
- 2026-12-01: kept waiting: decision (pat) — by pat; answer "Not yet"

## TD-9: Asks again today

**Priority:** Medium
**Added:** 2026-11-01
**Asks again:** 2026-12-10
**Blocked by:** decision (pat)

**Ask:** Ship number 9?

## TD-10: Asks again tomorrow, work in flight

**Priority:** Medium
**Added:** 2026-11-01
**Asks again:** 2026-12-11
**Blocked by:** TD-30, decision (pat)

**Ask:** Ship number 10?

## TD-11: Asked again after an answer

**Priority:** Medium
**Added:** 2026-11-01
**Blocked by:** decision (pat)

**Ask:** Ship number 11?

**Log:**
- 2026-11-20: gate added: decision (pat)
- 2026-12-09: answered: decision (pat) — by pat; answer "Hold: wait for the numbers"
- 2026-12-09: asked again: decision (pat)

## TD-12: An answer dated on no day

**Priority:** Medium
**Added:** 2026-11-01
**Blocked by:** decision (pat)

**Ask:** Ship number 12?

**Log:**
- 2026-11-20: gate added: decision (pat)
- 2026-11-31: answered: decision (pat) — by pat; answer "Hold: wait for the numbers"

## TD-13: A question behind work in flight

**Priority:** Medium
**Added:** 2026-11-01
**Blocked by:** TD-30, decision (pat)

**Ask:** Ship number 13?

## TD-20: Every field of a question

**Priority:** Medium
**Added:** 2026-11-01
**Due:** 2026-12-09
**Asks again:** 2027-01-08
**Scope:** release
**Blocked by:** TD-30, decision (Pat)

**Ask:** Ship the release?

**Answers:** Go (default) — it ships on Monday | Hold: <note> — a session reworks it | Not yet

**Lifts:** Go

**Context:** The build is ready.

**Recommended:** Go, since the numbers are in.

**Caveats:** Go cannot be taken back.

**Covers:** TD-21, TD-22, TD-23, TD-24, TD-99

**Log:**
- 2026-11-20: gate added: decision (pat)
- 2026-12-01: answered: decision (pat) — by ops for pat (release); answer "Hold: trim it"
- 2026-12-09: kept waiting: decision (pat) — by pat; answer "Not yet"; asks again 2027-01-08

## TD-21: A covered part with no Ask

**Priority:** Medium
**Added:** 2026-11-01
**Part of:** TD-20
**Blocked by:** decision (pat)

## TD-22: A covered part with an Ask of its own

**Priority:** Medium
**Added:** 2026-11-01
**Part of:** TD-20
**Blocked by:** decision (PAT)

**Ask:** Ship number 22?

## TD-23: A listed part that asks someone else

**Priority:** Medium
**Added:** 2026-11-01
**Part of:** TD-20
**Blocked by:** decision (sam)

**Ask:** Ship number 23?

## TD-24: A listed entry that is no part

**Priority:** Medium
**Added:** 2026-11-01
**Blocked by:** decision (pat)

**Ask:** Ship number 24?

## TD-25: A part the Covers does not name

**Priority:** Medium
**Added:** 2026-11-01
**Part of:** TD-20
**Blocked by:** decision (pat)

**Ask:** Ship number 25?

## TD-30: Work in flight

**Priority:** Medium
**Added:** 2026-11-01

## TD-31: Every field of a step

**Priority:** Medium
**Added:** 2026-11-01
**Due:** 2026-12-10
**Doer:** team infra
**Blocked by:** step (pat)

**Last step:** Turn the old host off.

**Context:** It takes no traffic.

**Recommended:** Do it this week.

**Caveats:** It cannot be turned on again.

## TD-32: A look

**Priority:** Medium
**Added:** 2026-11-01
**Doer:** other/tool
**Scope:** release
**Blocked by:** step (pat)

**Step:** Look at the new page.

**Answers:** Works | Not right: <what> — a session fixes it

**Lifts:** Works

## TD-33: A step with answers of its own

**Priority:** Medium
**Added:** 2026-11-01
**Blocked by:** step (pat)

**Step:** Pick a host.

**Answers:** Go | Not yet

## TD-34: A step behind work in flight

**Priority:** Medium
**Added:** 2026-11-01
**Blocked by:** TD-30, step (pat)

**Step:** Deploy it.

## TD-35: A part held with its parent's step

**Priority:** Medium
**Added:** 2026-11-01
**Part of:** TD-34
**Blocked by:** step (pat)

**Step:** Deploy the part.

## TD-36: A step answered

**Priority:** Medium
**Added:** 2026-11-01
**Blocked by:** step (pat)

**Step:** Renew the key.

**Log:**
- 2026-11-20: gate added: step (pat)
- 2026-12-09: answered: step (pat) — by pat; answer "have a session do it"

## TD-37: A step with no sentence: the title stands for it

**Priority:** Medium
**Added:** 2026-11-01
**Blocked by:** step (pat)

## TD-38: A question with no sentence: the title stands for it

**Priority:** Medium
**Added:** 2026-11-01
**Blocked by:** decision (pat)

## TD-39: Two gates, each with a record

**Priority:** Medium
**Added:** 2026-11-01
**Blocked by:** decision (pat), step (sam), decision (Pat)

**Ask:** Ship it?

**Step:** Sign it.

## TD-40: A gate on no listed person, and Covers beside no part

**Priority:** Medium
**Added:** 2026-11-01
**Doer:** team infra
**Blocked by:** decision (kim)

**Ask:** Ship it?

**Covers:** TD-30
