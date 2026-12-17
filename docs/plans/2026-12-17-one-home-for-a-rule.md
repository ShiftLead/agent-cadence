# ADR 2026-12-17: a rule has one home in the code, a second copy needs a written reason and a test, and a code review looks for one

**Status:** decided 2026-12-17 by Paul (Go); wide (it changes what consumers run from the cadence payload) and far-reaching (it changes `files/docs/cadence.md`, which every session reads), so it waited for Paul's Go; no design review rounds of its own, the PR's review read it
**Date:** 2026-12-17
**Related:** TD-314; shiftlead#TD-3423, shiftlead#TD-3424, shiftlead#TD-3432, shiftlead#TD-3435 and shiftlead#TD-3417 (copies that disagree), shiftlead#TD-3439 (ShiftLead's audit, for what gets past a review); cadence.md §7.4 (the same rule for prose)

## Context

- cadence.md §7.9 says how to keep a rule's copies in step: one document names the rule and lists every site. Nothing in the cadence says not to write the second copy, and no reviewer is asked to look for it.
- Two sweeps of ShiftLead's code on 2026-12-17 found over twenty rules written in two or more places, several giving different answers on the same input. Each had passed its own pull request's review: the reviewer reads the change, and the other copy is not in it.
- Paul, 2026-12-17, in short: several places doing one job is a bad idea even where they agree today, so consolidate what makes sense unless there is a significant argument against it.

## Options

1. **Do nothing.** Copies keep arriving, and the list in §7.9 is asked only of those someone noticed.
2. **A script that finds copies.** It could find repeated text. The copies that cost something are written differently and decide the same question, which only a reader sees.
3. **The rule in §7.9 alone.** The author is told; the reviewer, who has no reason to look outside the diff, is not.
4. **The rule in §7.9, and the question in §4.8's code review** (chosen).

For where a reviewer is told: each repo's own review brief would be a copy of the question per repo. §4.8 holds it, for a reviewer briefed to read the cadence, and the procedure's step 3 cites it, for one whose prompt is made there.

## Decision

Decided by Paul, 2026-12-17: Go, on the text as proposed.

1. **§7.9 opens with the rule.** Before writing a rule, a check or a parser, look for the one that exists and call it or extend it, though a copy would agree today.
2. **A second copy needs a reason written beside it,** in a comment at the copy: another language, a package that may not import the other, a script that must run alone, or one as weighty (Paul's *significant argument*). A test then fails when the two differ, or §7.9's list says why none can. The list stays as it is.
3. **What is no second copy:** a one-line idiom; two rules that happen to agree and answer different questions; a vendored copy; a format's writer and its reader, which §7.9's list already pairs. They stay apart.
4. **§4.8's code review asks it.** The reviewer searches the repo, not the diff alone, and names the other place.
5. **The size of the answer.** A copy the change writes is fixed in its PR, and so is a rule it alters in one of its copies: altering one alone makes them disagree. Any other copy is an entry of its own, never a wider change there.

## Consequences

- A code review costs a search of the repo beyond the diff.
- Copies already in a repo stay until an entry is filed for each; nothing here asks for a sweep.
- The check is a reader's. No script and no row of the cadence check holds it; `tests/test_parity.sh` holds only that §7.9, §4.8 and the procedure's prompt keep saying it.

## Revisit triggers

- Copies keep passing review in a repo that runs this: then a wider read (ShiftLead's audit) belongs in the cadence.
- Reviews keep reporting things §7.9 says are no copy: then its list is too short or unclear.
