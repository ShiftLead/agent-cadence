<!-- SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/docs/adr-template.md
     Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR. -->

# ADR <id>: <the decision, as one sentence>

<!-- Copy this file to <the repo's ADR directory>/<id>-<slug>.md and drop this comment and the
     SYNCED FILE header above. <id> is the repo's own scheme (NNN, or YYYY-MM-DD). The rules —
     when a decision earns an ADR, what each field means, why a decided ADR is never edited —
     are cadence.md §7 (Architecture decisions). -->

**Status:** proposed | decided YYYY-MM-DD by <who> | superseded by ADR <id> (its path)
**Date:** YYYY-MM-DD
**Related:** TD-NNN, PR #N, ADR <id>

## Context

What forced the decision: the problem, the constraint, what was measured. Enough that a reader
who was not there can tell whether it still holds.

## Options

Each option considered, one short paragraph, with what it costs — including "do nothing".

## Decision

What was chosen, and by whom. While Status is `proposed`, the question put to the decider and
the recommended answer.

## Consequences

What changes because of it, what gets harder, and what is now out of bounds.

## Revisit triggers

The observable events that would reopen it ("a second consumer needs X", "the table passes
1M rows"). Reopening means a new ADR that supersedes this one — never an edit to this one.

<!-- A design that goes through review rounds (cadence.md §4.8.6, §4.8.17) keeps its
review record in docs/reviews/TD-NNN.md, named by the design's entry — not in this ADR. The Status
line above states the class (in-repo or wide, and why) and the reach (routine or far-reaching, and
why) before round 1, and how the rounds ended. Each reviewer is given the findings table and names a
finding it reopens by its id ("reopens F2"), kept in its status once applied ("applied: … (reopens F2)").
A role is read by its first word; a judge row's line goes verbatim in Verdict:, after the counted
verdict it judged and its R<n>. Holds: and Bought: list rounds ("4, 9"), or none. A finding the
person raises has `person` in its by cell. The tables are read by their headers' names (TD-293):
keep these column names; a column added to the header and to every row is ignored, and a row with more or fewer
cells than its header, or with no opening or closing pipe, is not read (TD-349, TD-364), nor is a
record with such a header (TD-371). Write a pipe inside a cell as `\|`, as the forms below do. The topic
is the mechanism the finding touches, in a phrase: one cell, not two. The counts are never typed: `review_stats.py
--tally TD-n --write` writes the tallies block at the record's end, and rewrites it after the rows change (TD-247).
The record file's form (cadence.md §4.8.17, §4.8.18; Source: backfill only for one written after the fact, §2.13):

# Review record: TD-NNN

**Design:** docs/plans/YYYY-MM-DD-slug.md
**Class:** in-repo | wide
**Decided:** YYYY-MM-DD | pending
**Source:** rounds | backfill
**Reach:** routine | far-reaching — <reason>
**Verdict:** <Go | Hold> (R<n>) · cadence-judge: <CONFIRM | RAISE> · reach <routine | far-reaching> · <reason> | none
**Go by:** judge | judge (<seat>) | <person> | pending
**Holds:** none
**Bought:** none

| review | round | role | model | tokens | date |
|---|---|---|---|---|---|
| R1 | 1 | fact-check \| design \| closing-read \| judge | <the exact model id, or alias?> | <the runner's total, or ?> | YYYY-MM-DD |

| id | round | by | topic | finding | class | status |
|---|---|---|---|---|---|---|
| F1 | 1 | R1 \| person | <the mechanism, in a phrase> | <what is wrong> | build-changing \| minor | applied \| rejected: <why> \| open \| reopens F<n> |

The same design keeps a synopsis for the person in docs/synopses/TD-NNN.md (cadence.md
§4.8.9, TD-249): plain words, at most 40 non-blank lines of at most 120 columns, headings
counted, and under the title no finding ids, code or file references; rewritten whole by each round's PR.
*What you will see* names each removal in plain words, with what is lost (§7.23).
Its form, the title's backticks dropped:

# TD-NNN: <the entry's title>

## What it does

## The key choices, and why

## What it rules out

## What you will see
-->
