# ADR 2026-12-17: a design that goes through review rounds keeps a plain-words synopsis, which its closing fact-check reads and its end-of-rounds item links

**Status:** decided 2026-12-17 by the team's build session for TD-249, which Paul handed to the team that day (TD-249's Log); no design review rounds of its own, the PR's review read it
**Date:** 2026-12-17
**Related:** TD-249; ADR `2026-11-17-design-round-endings.md` (its rule 8 lists what the end-of-rounds item carries; this adds one thing and replaces none), ADR `2026-10-30-design-review-rounds.md` (the closing fact-check), ADR `2026-10-30-review-outcomes.md` (the review record); ShiftLead TD-1527 (the same rule for its own designs, 2026-11-07)

## Context

- The person decides a design from its end-of-rounds item (cadence.md §4.8). The item and the review record are written at the level of findings: `F<n>` ids, mechanisms, file names. To judge `Go | One more round | Hold` the person reads the whole plan or decides from the findings.
- ShiftLead's designs already keep `docs/synopses/TD-<n>.md` (its TD-1527): four sections, at most 40 non-blank lines of at most 120 columns, held by its own test. Its Queue links the file by that path.
- Ledgerboard's designs keep files of the same name under no written rule. Read on 2026-12-17 from its main branch: of 24, 2 have the four sections, 14 are longer than 40 non-blank lines, and the longest is 121.

## Options

1. **Do nothing.** A repo other than ShiftLead has no rule, and its synopses go as ledgerboard's have.
2. **A section of the review record.** One file fewer, but the record is tables for reviewers, whose rows are kept for good, and a synopsis is rewritten whole every round. ShiftLead's links would also have to change.
3. **A file of its own, its shape left to each repo.** Ledgerboard shows what that gives: pages too long to read on one screen.
4. **A file of its own, its shape fixed by the cadence** (chosen).

For holding the rule: **a row of the cadence check** could judge only the form (sections, length), and what matters is that the page is true and leaves out no choice the person would weigh. A reader judges that, and the closing fact-check is already one. So there is no row and no new script; a repo may add a test of the form, as ShiftLead does.

## Decision

1. **The file.** A design that goes through review rounds keeps `docs/synopses/TD-<design>.md`, in the repo that holds the design's entry and its review record. There is one per design: a bought round or a `Hold` revision rewrites the design's own.
2. **When.** Each round's PR writes it last, after the round's fixes, and rewrites it whole, so it says what the design says now. A later fix that changes what it says (the closing fact-check's, a closing read's) is carried into it in the same commit.
3. **The shape.** `# TD-<n>: <the entry's title>` (its backticks dropped), then *What it does*, *The key choices, and why*, *What it rules out*, *What you will see*; at most 40 non-blank lines of at most 120 columns, headings counted. Plain words: under the title, no finding ids, no code, no file references. A repo's own `docs/synopses/README.md` or test may add to this, never drop from it.
4. **The closing fact-check reads it whole against the design:** it says nothing the design does not, and leaves out none of the choices the person would weigh. A finding about the synopsis alone is `minor`, since builders build from the plan; so it never opens a closing read or another round, and TD-247's one re-run reads its fix.
5. **The end-of-rounds item names it by its path,** first in its detail block's **Context:** (not the header field, which names the gate alone), with the review record's beside it. The item and the record keep their finding-level words and do not repeat it.
6. **Not asked for:** a design whose closing fact-check had run when this reached its repo (its pin's bump), unless it runs another round (a bought one, a `Hold` revision's), whose PR writes it. One still in its rounds writes it in its next round's PR, or with its closing fact-check if no round is left.

TD-243, which TD-249 asked about, was settled by ADR 2026-11-17 (the closing read); this changes nothing there.

## Consequences

- Each round writes one more short page, and the closing fact-check reads it.
- The four section names are written in two places, cadence.md §4.8 and `adr-template.md`'s closing comment: a parity pair (§7.9), held by `tests/test_parity.sh`.
- Ledgerboard's older synopses stay as they are.

## Revisit triggers

- The person decides designs from the item or the plan and does not open the synopsis.
- Synopses drift from the shape again in a repo with no test of its own: then a row of the cadence check earns its place.
