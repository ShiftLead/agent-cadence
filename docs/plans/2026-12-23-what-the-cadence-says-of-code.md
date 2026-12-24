# ADR 2026-12-23: the cadence says four things about code to every builder, has the reviewer look for three of them, and looks up the rest when it applies

**Status:** decided 2026-12-23 by Paul: *Split them. The rules are approved as designed: build them once the split is merged, with no need to ask me again unless they change.* Class: **wide** (it changes what consumers run from the payload), cap 6. Reach: **far-reaching** (its build changes `files/docs/cadence.md`, the guides and the procedure, all in this repo's `[far-reaching]`), so the Go was Paul's to give. The design was reviewed together with a scan of each push for secrets. The rounds ended after four on a counted **Hold: split or narrow**, which the judge confirmed: build-changing findings of the design reviews were 4, 1, 1, 2, all but two of the eight about the scan. Paul's answer split it: the scan is TD-368, a design of its own that starts from `docs/plans/2026-12-23-a-push-is-searched-for-secrets.md`. The words of the rules, the guides' lines and the prompt are those Paul approved. Record: `docs/reviews/TD-316.md`; in plain words, `docs/synopses/TD-316.md`.
**Date:** 2026-12-23
**Related:** TD-316 (this design); TD-314 (a rule has one home, and the reviewer looks for a copy), TD-315 (leads, pages and guides, the shape used here), TD-317 (the lint set and the type checker; its design waits for Paul in PR #329), TD-327 (the forge's scanning and the dependency tool), TD-368 (the scan before a push, split from this design); shiftlead#TD-3441 (size), shiftlead#TD-3449 (complexity), shiftlead#TD-3454 (a builder's test for a model)

## Context

- **What the cadence says of code today**: run the tests and the linter (§4.12), have a reviewer check correctness (§4.8.3), use the rule that exists (§7.9, §4.8.4), pin a hard lesson with a test (§7.10), and how a test takes its dates (§7.11).
- **What reviews have found.** The `cadence-review:` comments marked `code` on merged pull requests were read on 2026-12-23, by one Sonnet reader for each repo, and each distinct finding was put under the one item of TD-316 it fits best. A hand count with judgement calls, good for the order of size and no more:

  | item | this repo, 138 PRs | ShiftLead, 50 PRs (2026-12-17 to 12-23) |
  |---|---|---|
  | 1. an error dropped, or a failure read as success, as empty or as nothing | 59 | 8 |
  | 2. a bug's fix with no test that fails without it | 0 | 0 |
  | &nbsp;&nbsp;&nbsp;any other missing test, or one that passes with the change undone | 60 | 13 |
  | 3. replaced code or tests left behind | 3 | 1 |
  | &nbsp;&nbsp;&nbsp;a comment or document still describing the old way | 25 | 20 |
  | 4. a change that does several things | 0 | 0 |
  | 5. a dependency | 0 | 0 |
  | 6. a secret | 0 | 0 |
  | 7. a value that may be missing and is not handled | 1 | 1 |
  | &nbsp;&nbsp;&nbsp;a type hint | 0 | 0 |
  | 8. size or complexity | 0 | 0 |

  About 560 distinct findings here and 130 there; most of the rest are plain logic faults and wrong prose. **A zero is weak evidence**: no reviewer was asked to look for these. Typical of the first row: a git read that timed out taken as *the file is absent* (#109), a failing `docker ps` taken as *no container* (shiftlead #6510). The pull requests were written by strong models, so items 1 to 3 are what a strong model still gets wrong unasked.
- **What reading costs.** Of 708 ShiftLead build sessions the median read none of the rulebook's rules (`docs/history/TD-3452.md`, shiftlead). A rule a builder must follow every time has to be a line of its guide; a page it is told to look up is often not looked up. `builder.md` is 3,118 characters of its 4,000 and `reviewer.md` 2,074.
- **Paul, 2026-12-17**, in short: an on-prem model may need more explicit guidance; enforce with tools and put the guidance in the failure messages; yes to saying what a good type hint is.

## Options

1. **Do nothing.** The same three faults go on being found one review at a time, or not found.
2. **Say all eight to every session.** Eight more lines in each guide, five of them against faults reviews report rarely or never, and the three that matter are harder to see.
3. **A page of good practice** the guides point to. Most sessions do not open a page (above).
4. **Each item where its evidence puts it** (chosen): a tool where one can judge it; a line in the builder's guide and a question to the reviewer for the three that reviews keep finding; a line for the type hints, which Paul asked for and most changes to Python write; a page looked up when it applies for what seldom arises; left out, with what would bring it back, for the rest.

## Decision

Paul approved sections 1 and 2 on 2026-12-23; TD-367 builds them.

### 1. Where each item goes

| item | a tool | the builder | the reviewer |
|---|---|---|---|
| 1. errors | a catch-all and a dropped error: TD-317's set (`BLE001`, `S110`, `S112`) | **line**, §7.15 | **asked**, §4.8.23 |
| 2. tests that prove the change | none: it would run the tests against the old code for each change | **line**, §7.16 | **asked**, §4.8.23 |
| 3. what a change replaces | unused names and commented-out code: TD-317's set (`F401`, `F841`, `ERA001`) | **line**, §7.17 | **asked**, §4.8.23 |
| 4. scope | none | left out | left out |
| 5. a new dependency | its known faults: the tool TD-327 chooses | page, §7.18 | — |
| 6. secrets | a design of its own, TD-368 | — | — |
| 7. types | that hints are there and agree: TD-317's set and checker | **line**, §7.19 | — |
| 8. complexity | TD-317's set (`C901` at 10) | left to the tool | — |
| &nbsp;&nbsp;&nbsp;size | none | left out | left out |

TD-317's tools are not built, and nothing here waits for them: each rule below says only what a tool does not judge, so it reads the same before and after. Until they are, or if Paul turns them down, complexity and missing hints are held by nothing; the revisit triggers say what then.

**A dependency keeps its page though no review reported one**: the page costs the guide one short line, is read only by a session that adds one, and says what a diff does not show a reviewer (that the name was looked up, that its faults were checked).

**Left out, and what brings each back:**

- **Scope.** Reviews report none, and a flow's builder is already told to file what else it meets and not fix it. It comes back as a line if reviews report mixed changes, or if shiftlead#TD-3454's test, which scores *nothing outside the task's files changed*, shows a model that needs telling.
- **Size.** Guidance and not a gate, and not yet: shiftlead#TD-3441 proposes the figures (a second look at a function past 40 lines, no new job in a file past 1,000) and has shown nothing yet. When it has, its rule of thumb for any repo is an entry here.

### 2. The rules, as they will read

Five new rules in §7 and one sub-rule of §4.8. Each opens with its lead, and the text here is the whole page.

- **§7.15** **Handle, report or raise every failure you catch, and never let one read as success, as empty or as nothing.** A read that failed is *unknown*: a timeout is not an absent file, and a command that could not run found nothing out. Give the caller a value, an exit code or a printed line that differs from the clean one, and say what failed. A check may let work go on when it could not run, if it says it did not run. A catch-all, or an error passed over on purpose, has its reason beside it.
- **§7.16** **See each new test fail without the change it covers, and give every bug's fix such a test.** Undo the change, or break the line the test is for, run the test, and put the code back. A test that still passes proves nothing: cure it or remove it. Where no test can hold the behaviour, the pull request says so and says how it was checked.
- **§7.17** **Remove what a change replaces in the same change, and correct every comment and document that still describes the old way.** Search the whole repo for the old name and for the old behaviour in words: code, tests, options, messages, comments, documents. A dated record (an archived entry, a decided ADR, a change log) stays as it was written. What you cannot remove here, or what something outside the change still uses (a consumer, a deploy half done), is a ledger entry (§2.1).
- **§7.18** **Add a dependency only for a reason the pull request gives, at a pinned version, after a check for known vulnerabilities.** First ask whether the standard library or a dependency you have does the job. Look the package up where it is published and see that it is the one you mean: a name written from memory may belong to nobody, or to someone else. Pin it the way the repo pins its others.
- **§7.19** **Write a type hint that says what the value is, and cure a type error in the hint or the code, never by silencing it without a reason.** Data passed between modules has a named shape, a dataclass say, and not `dict` or `Any`. A value that can be missing says so (`Session | None`), and the `None` is handled. Where the checker is wrong, the exception names its rule and carries its reason.
- **§4.8.23** **In a code change, look for a failure that reads as success, a test that passes without the change, and anything the change left stale.** The rules are §7.15, §7.16 and §7.17. Undo or break the change in your own tree (§4.8.2) and run the tests that cover it: name each break that no test catches. A fork's pull request is read and never run (§4.12.3). A bug's fix with no test that fails without it is `build-changing`, unless the pull request says why no test can hold it and how it was checked.

A guide's lines are their leads, copied by `cadence_rule.py --guides --write`:

- `builder.md`, *While you work*: §7.15, §7.16, §7.17, §7.19. *Read the page when*: *you add a dependency: §7.18*.
- `reviewer.md`, *What you look for*: §4.8.23. *Read the page when*: *the change is code: §4.8.23, §7.15, §7.16, §7.17*.
- No other guide changes: `session.md` already sends a session that builds to the builder's.

The procedure's step 3 gives a code reviewer its prompt. After the words on a second copy it gains: *break the change, run the tests that cover it and name each break none catches (never on a fork's pull request, which is read and not run, §4.12.3); look for a failure that reads as success and for anything left stale, as cadence.md §4.8.23 says; a bug's fix with no test that fails without it is `build-changing` unless the pull request says why no test can hold it and how it was checked*.

## The build

TD-367.

| | Build | Done when |
|---|---|---|
| 1 | **The rules and the reviewer's question.** §7.15 to §7.19 and §4.8.23 in `cadence.md`; the two guides; the procedure's prompt; each reason in `cadence-rationale.md`, with the counts above; the numbers in `tests/fixtures/rule_numbers.txt`; `tests/test_parity.sh` holds that the procedure's prompt has these words and cites §4.8.23, and that §4.8.23 cites the three, and that `builder.md` carries the leads of §7.15, §7.16, §7.17 and §7.19 and `reviewer.md` that of §4.8.23; one `cadence-changes.md` entry | `cadence_rule.py --guides --check` passes, both guides are within 4,000 characters, and removing the procedure's citation, or any of those five guide lines, fails a test |

## Consequences

- A builder reads four more lines and a reviewer one. A review of code costs more: the reviewer breaks the change and runs its tests.
- Two items of the list, scope and size, are said nowhere.
- Secrets are looked for by nothing new until TD-368 is decided.

## Revisit triggers

- Reviews go on finding items 1 to 3 as often after a hundred code pull requests as in the table above: the lines do not work, and a tool or a brief is the next thing to try.
- A model below the present ones takes a builder's role: read its reviews against the table before trusting the zeros.
- Reviews report mixed changes, or shiftlead#TD-3441 or shiftlead#TD-3454 shows what *Left out* names.
- Paul turns TD-317 down, or its set lands without `C901` or the `ANN` rules: complexity and missing hints are then an entry of their own, to say or to drop.
