# Ledger

Ledgerboard: 4

People: pat, robin
Answered by: owner
Delegates: lead for pat (wording)
Not answers: Too long
Live ref: acme/reports@promote/live
Fields: Owner = person | pat
Swept: 2026-01-10 (quick)
Swept-deep: 2026-01-01 (deep)

## TD-001: A decision with all that is written with it

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** decision (pat)
**Due:** 2026-01-20
**Scope:** wording

**Why:** Invented.

**Ask:** Should the report be weekly?

**Answers:** Weekly (default) — the session builds it | Daily — the session builds that instead | Not yet — it waits

**Lifts:** Weekly | Daily

**Context:** The report is sent by hand today.
It takes an hour.

**Recommended:** Weekly, since nobody reads it daily.

**Caveats:** Daily costs a scheduler.

## TD-002: A step the entry goes on after

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** step (robin)
**Due:** 2026-01-18
**Asks again:** 2026-02-10
**Doer:** team reports
**Scope:** wording

**Why:** Invented.

**Step:** Create the mailbox the report is sent from.

**Log:**
- 2026-01-03: gate added: step (robin)
- 2026-01-11: kept waiting: step (robin) — by robin; answer "Not yet"; asks again 2026-02-10

## TD-003: A last step

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** step (pat)
**Doer:** acme/reports

**Why:** Invented.

**Last step:** Deploy the report with the command below.

**Log:**
- 2026-01-03: gate added: step (pat)

## TD-004: A look

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** TD-003, step (pat)

**Why:** Invented.

**Last step:** Look at the report page and say whether it works.

**Answers:** Works | Not right: <what>

**Lifts:** Works

## TD-005: A design's question that covers its builds

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** decision (pat)

**Why:** Invented.

**Ask:** Should the design be built as written?

**Covers:** TD-006, TD-007

## TD-006: A covered part with no question of its own

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** decision (pat)
**Part of:** TD-005

**Why:** Invented.

## TD-007: A covered part whose own question is not read

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** decision (pat)
**Part of:** TD-005

**Why:** Invented.

**Ask:** Is this one read?

## TD-008: A part the question does not cover

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** decision (pat)
**Part of:** TD-005

**Why:** Invented.

## TD-009: A step with no sentence

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** step (pat)

**Why:** Invented.

## TD-010: A step with both sentences

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** step (pat)

**Why:** Invented.

**Step:** Send the mail.

**Last step:** Send the mail.

## TD-011: Two people's gates on one entry

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** decision (pat), step (robin)

**Why:** Invented.

**Ask:** Should the report be weekly?

**Step:** Send the mail.

## TD-012: A gate that names a repo, not a person

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** decision (acme)

**Why:** Invented.

**Ask:** Should the report be weekly?

## TD-013: An entry a person owns that nothing holds

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Owner:** pat

**Why:** Invented.

## TD-014: An entry the person owns that a date holds

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Owner:** person
**Blocked by:** until 2026-03-01

**Why:** Invented.

## TD-015: An answer that stands

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** decision (pat)

**Why:** Invented.

**Ask:** Should the report be weekly?

**Log:**
- 2026-01-03: gate added: decision (pat)
- 2026-01-13: answered: decision (pat) — by pat; answer "Hold: wait for the figures"

## TD-016: Not clear and then Not yet

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** decision (pat)
**Asks again:** 2026-02-12

**Why:** Invented.

**Ask:** Should the report be weekly?

**Log:**
- 2026-01-03: gate added: decision (pat)
- 2026-01-12: answered: decision (pat) — by pat; answer "Not clear"
- 2026-01-13: kept waiting: decision (pat) — by pat; answer "Not yet"; asks again 2026-02-12

## TD-017: An answer and then Not yet

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** decision (pat)
**Asks again:** 2026-02-12

**Why:** Invented.

**Ask:** Should the report be weekly?

**Log:**
- 2026-01-03: gate added: decision (pat)
- 2026-01-08: answered: decision (pat) — by pat; answer "Hold: wait for the figures"
- 2026-01-13: kept waiting: decision (pat) — by pat; answer "Not yet"; asks again 2026-02-12

## TD-018: A question left behind by gate applied

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open

**Why:** Invented.

**Ask:** Should the report be weekly?

**Log:**
- 2026-01-03: gate added: decision (pat)
- 2026-01-05: answered: decision (pat) — by pat; answer "Hold: build the small one"
- 2026-01-06: gate applied: decision (pat) — by build-1; built the small one

## TD-019: A question a step took the place of

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** step (pat)

**Why:** Invented.

**Ask:** Should the report be weekly?

**Step:** Create the mailbox.

**Log:**
- 2026-01-03: gate added: decision (pat)
- 2026-01-06: gate applied: decision (pat) — by build-1; a step is wanted first
- 2026-01-06: gate added: step (pat)

## TD-020: A question left behind after that step was done

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open

**Why:** Invented.

**Ask:** Should the report be weekly?

**Step:** Create the mailbox.

**Log:**
- 2026-01-03: gate added: decision (pat)
- 2026-01-06: gate applied: decision (pat) — by build-1; a step is wanted first
- 2026-01-06: gate added: step (pat)
- 2026-01-07: gate found done: step (pat) — by build-2; the mailbox answers a test mail

## TD-021: A question with no gate and nothing that took it

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open

**Why:** Invented.

**Ask:** Should the report be weekly?

## TD-022: A step with answers that are no look's

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** step (pat)

**Why:** Invented.

**Step:** Send the mail.

**Answers:** Sent | Not sent

**Lifts:** Sent

## TD-023: A delegate's answer, then asked again

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Blocked by:** decision (pat)
**Scope:** wording

**Why:** Invented.

**Ask:** Should the report be weekly?

**Log:**
- 2026-01-03: gate added: decision (pat)
- 2026-01-09: answered: decision (pat) — by lead for pat (wording); answer "Hold: shorter"
- 2026-01-10: asked again: decision (pat)
- 2026-01-11: sent back to design — by the person's session desk; rethink it
- 2026-01-12: sent back to design — by pat

## TD-024: A part of TD-005 that was let go

**Priority:** Medium
**Added:** 2026-01-02
**Status:** Open
**Part of:** TD-005

**Why:** Invented.

**Log:**
- 2026-01-03: gate added: decision (pat)
- 2026-01-06: gate applied: decision (pat) — by build-1; covered by TD-005; not needed for it
