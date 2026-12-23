# ADR 2026-12-23: the cadence says four things about code to every builder, has the reviewer look for three of them, looks up the rest when it applies, and scans each push for secrets

**Status:** proposed. Class: **wide** (it changes what consumers run from the payload), cap 6. Reach: **far-reaching** (its builds change `files/docs/cadence.md`, the guides, the procedure and the seeded `files/docs/cadence.toml`, all in this repo's `[far-reaching]`), so it waits for Paul's Go. The rounds ended after four on a counted **Hold: split or narrow**: build-changing findings of the design reviews were 4, 1, 1, 2, and round 4 reopened one of round 3's (F34 reopens F31, the hook's time limit). Record: `docs/reviews/TD-316.md`; in plain words, `docs/synopses/TD-316.md`.
**Date:** 2026-12-23
**Related:** TD-316 (this design); TD-314 (a rule has one home, and the reviewer looks for a copy), TD-315 (leads, pages and guides, the shape used here), TD-317 (the lint set and the type checker; its design waits for Paul in PR #329), TD-327 (the forge's scanning and the dependency tool); shiftlead#TD-3441 (size), shiftlead#TD-3449 (complexity), shiftlead#TD-3454 (a builder's test for a model)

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
- **Secrets.** The three public repos have GitHub's secret scanning and push protection on (read through `gh api`, 2026-12-23). Nothing looks at a push from a repo whose forge does not do it, and nothing on this machine looks before the push. The precheck runs after a push, when a secret is already on the forge.
- **Two scanners, tried on 2026-12-23**, each over the whole history of the default branch and over a made repo of eight planted secrets:

  | | gitleaks 8.30.1 | betterleaks 2.0.3 |
  |---|---|---|
  | kept up | *feature complete*, security patches only; its README sends readers to betterleaks | by the same author, last release 2026-12-16 |
  | licence, form | MIT, one binary (22 MB) | MIT, one binary (28 MB) |
  | shiftlead, 6,506 commits | 35.1 s, 13 findings | 3.9 s, 9 findings |
  | this repo, 385 commits | 5.3 s, none | 0.7 s, 3 findings |
  | ledgerboard, 726 commits | 7.8 s, none | 1.2 s, 2 findings |
  | planted, of 8 | 6 | 7 |
  | one commit | not timed | 0.3 s |

  By their files, all 14 betterleaks findings are test fixtures and vendored minified scripts. It can scan a list of commits (`--commit-list-file`), works in a linked worktree, redacts what it prints, checks no key against a provider unless asked, and loads no settings file from the repo it scans. A secret added in one commit and removed in the next is found; one in a commit message is found when asked for (`--include=commit-messages`). `--include=merges` finds one typed into a merge's own resolution, and also reports every line a clean merge of `main` brings in, which the remote already has. Its exit code does not tell a finding from most errors, both 1; its JSON report does, by its findings and its `scan.state`. The eighth planted secret, a Doppler service token (`dp.st.…`), is missed by both, whose rule knows only `dp.pt.`; three lines of settings beside the tool's own rules found it.
- **Paul, 2026-12-17**, in short: an on-prem model may need more explicit guidance; enforce with tools and put the guidance in the failure messages; yes to saying what a good type hint is.

## Options

1. **Do nothing.** The same three faults go on being found one review at a time, or not found.
2. **Say all eight to every session.** Eight more lines in each guide, five of them against faults reviews report rarely or never, and the three that matter are harder to see.
3. **A page of good practice** the guides point to. Most sessions do not open a page (above).
4. **Each item where its evidence puts it** (chosen): a tool where one can judge it; a line in the builder's guide and a question to the reviewer for the three that reviews keep finding; a line for the type hints, which Paul asked for and most changes to Python write; a page looked up when it applies for what seldom arises; left out, with what would bring it back, for the rest.

For secrets: **the forge alone** covers no private repo on a free plan, and finds a secret only as it arrives. **The precheck** runs after the push. **A list of patterns of our own** is a second copy of a list others keep, and always behind it. **A scanner run by the pre-push hook** (chosen) is the last moment a secret is still only here, and that hook already runs in every worktree of an adopted repo. betterleaks rather than gitleaks, for the reasons in the table. It is an outside program, as `gh` and `ruff` are; nothing in the payload comes to need it in order to run.

## Decision

Proposed; the question for Paul is whether to build this.

### 1. Where each item goes

| item | a tool | the builder | the reviewer |
|---|---|---|---|
| 1. errors | a catch-all and a dropped error: TD-317's set (`BLE001`, `S110`, `S112`) | **line**, §7.15 | **asked**, §4.8.23 |
| 2. tests that prove the change | none: it would run the tests against the old code for each change | **line**, §7.16 | **asked**, §4.8.23 |
| 3. what a change replaces | unused names and commented-out code: TD-317's set (`F401`, `F841`, `ERA001`) | **line**, §7.17 | **asked**, §4.8.23 |
| 4. scope | none | left out | left out |
| 5. a new dependency | its known faults: the tool TD-327 chooses | page, §7.18 | — |
| 6. secrets | **the pre-push scan**, §3 below | page, §7.20, named by the refusal | — |
| 7. types | that hints are there and agree: TD-317's set and checker | **line**, §7.19 | — |
| 8. complexity | TD-317's set (`C901` at 10) | left to the tool | — |
| &nbsp;&nbsp;&nbsp;size | none | left out | left out |

TD-317's tools are not built, and nothing here waits for them: each rule below says only what a tool does not judge, so it reads the same before and after. Until they are, or if Paul turns them down, complexity and missing hints are held by nothing; the revisit triggers say what then.

**A dependency keeps its page though no review reported one**: the page costs the guide one short line, is read only by a session that adds one, and says what a diff does not show a reviewer (that the name was looked up, that its faults were checked).

**Left out, and what brings each back:**

- **Scope.** Reviews report none, and a flow's builder is already told to file what else it meets and not fix it. It comes back as a line if reviews report mixed changes, or if shiftlead#TD-3454's test, which scores *nothing outside the task's files changed*, shows a model that needs telling.
- **Size.** Guidance and not a gate, and not yet: shiftlead#TD-3441 proposes the figures (a second look at a function past 40 lines, no new job in a file past 1,000) and has shown nothing yet. When it has, its rule of thumb for any repo is an entry here.

### 2. The rules, as they will read

Six new rules in §7 and one sub-rule of §4.8. Each opens with its lead, and the text here is the whole page.

- **§7.15** **Handle, report or raise every failure you catch, and never let one read as success, as empty or as nothing.** A read that failed is *unknown*: a timeout is not an absent file, and a command that could not run found nothing out. Give the caller a value, an exit code or a printed line that differs from the clean one, and say what failed. A check may let work go on when it could not run, if it says it did not run. A catch-all, or an error passed over on purpose, has its reason beside it.
- **§7.16** **See each new test fail without the change it covers, and give every bug's fix such a test.** Undo the change, or break the line the test is for, run the test, and put the code back. A test that still passes proves nothing: cure it or remove it. Where no test can hold the behaviour, the pull request says so and says how it was checked.
- **§7.17** **Remove what a change replaces in the same change, and correct every comment and document that still describes the old way.** Search the whole repo for the old name and for the old behaviour in words: code, tests, options, messages, comments, documents. A dated record (an archived entry, a decided ADR, a change log) stays as it was written. What you cannot remove here, or what something outside the change still uses (a consumer, a deploy half done), is a ledger entry (§2.1).
- **§7.18** **Add a dependency only for a reason the pull request gives, at a pinned version, after a check for known vulnerabilities.** First ask whether the standard library or a dependency you have does the job. Look the package up where it is published and see that it is the one you mean: a name written from memory may belong to nobody, or to someone else. Pin it the way the repo pins its others.
- **§7.19** **Write a type hint that says what the value is, and cure a type error in the hint or the code, never by silencing it without a reason.** Data passed between modules has a named shape, a dataclass say, and not `dict` or `Any`. A value that can be missing says so (`Session | None`), and the `None` is handled. Where the checker is wrong, the exception names its rule and carries its reason.
- **§7.20** **When a push is refused for a secret, take the secret out of the commits themselves, and replace a real one that was ever pushed.** Section 3 gives its text.
- **§4.8.23** **In a code change, look for a failure that reads as success, a test that passes without the change, and anything the change left stale.** The rules are §7.15, §7.16 and §7.17. Undo or break the change in your own tree (§4.8.2) and run the tests that cover it: name each break that no test catches. A fork's pull request is read and never run (§4.12.3). A bug's fix with no test that fails without it is `build-changing`, unless the pull request says why no test can hold it and how it was checked.

A guide's lines are their leads, copied by `cadence_rule.py --guides --write`:

- `builder.md`, *While you work*: §7.15, §7.16, §7.17, §7.19. *Read the page when*: *you add a dependency: §7.18*; *a push is refused for a secret: §7.20*.
- `reviewer.md`, *What you look for*: §4.8.23. *Read the page when*: *the change is code: §4.8.23, §7.15, §7.16, §7.17*.
- `reviewer.md`, with build 2, *Read the page when*: *the change accepts a value the secret scan found: §7.20*.
- No other guide changes: `session.md` already sends a session that builds to the builder's.

The procedure's step 3 gives a code reviewer its prompt. After the words on a second copy it gains: *break the change, run the tests that cover it and name each break none catches (never on a fork's pull request, which is read and not run, §4.12.3); look for a failure that reads as success and for anything left stale, as cadence.md §4.8.23 says; a bug's fix with no test that fails without it is `build-changing` unless the pull request says why no test can hold it and how it was checked*.

### 3. The scan before a push

**`files/scripts/check_secrets.py`**, run by the shipped `pre-push` hook after its main-branch guard, on the ref lines git gives the hook. For each ref that is not a deletion it takes the commits the remote lacks (`git rev-list <local sha> --not --remotes=<remote>`, the remote being the hook's first argument), and runs one scan for each ref that has any. Where that remote has no tracking refs here (a new remote, or a push to a URL) it leaves out what any remote has (`--not --remotes`), so that published history is not read again:

`betterleaks git --redact --no-banner -s --allow-external-objects --include=commit-messages -c <settings> [--ignore-file <accepted>] --commit-list-file=- -o <report> .`

`<settings>` is `files/scripts/check_secrets.toml`: the tool's own rules (`[extend] useDefault = true`) and one more for Doppler's other tokens, `\bdp\.(?:st|sa|scim|audit|ct)\.(?:[a-z0-9_-]{2,35}\.)?[A-Za-z0-9]{40,44}\b`, which found two made-up ones in the trial; the build checks the token kinds against Doppler's own page. `<accepted>` is `docs/secrets-accept.txt` as the pushed commit holds it (`git show <local sha>:…`), written to a temporary file, so that a line nobody committed accepts nothing and every acceptance reaches the review. With no commit to scan it runs nothing. The scanner's own output is captured and never shown; the script reads the report (a `.json` file) alone. It runs with every `BETTERLEAKS_*` variable removed, since they can change a fingerprint, accept from another file, or send what is found to its provider. `--allow-external-objects` is for a clone that borrows another's objects (`git clone --shared`), which is otherwise not scanned.

| result | the hook |
|---|---|
| the report lists a finding, whatever else it says | exit 1, the push is refused, with the text below |
| exit 0, and the report's `scan.state` is `complete` with no finding | prints nothing; the push goes on |
| anything else: the scanner is missing, failed, left no whole report or one whose `schema_version` is not the string `"1"`, or was not done 10 seconds after the hook began, all refs together | one line, *not scanned*, with the reason, and the install line where it is missing; the push goes on (exit 0), or is refused (exit 1) where the repo sets `secret-scan = "required"` |

The 10 seconds are one limit for the whole push, since the system's own pushes give up by a clock that counts the hook's time: at 60 seconds in `ledger_next_id.py` and `gate_sweep.py`, at 20 in ShiftLead's `board.py`, or less near the end of a press's own 40. A hung scanner is stopped, and the push goes on, before they do, but for a press already near its end, which can still fail and says so. The longest scan of the trial, a whole history, took 3.9. Every refusal is exit 1 and never 2: the hook's shim reads 2 as *the launcher could not run the pin* and lets the push go. A `docs/cadence.toml` that cannot be read, or a `secret-scan` value it does not know, counts as `required` here and is said in the line, since what the repo asked for is unknown.

A failure is never read as clean (§7.15). The scan is a seatbelt, as the main-branch guard is: `git push --no-verify` skips both.

**The setting**, `secret-scan` in the repo's `docs/cadence.toml`, `required` or `off`, unset by default: unset scans where the scanner is installed and warns where it is not. It is a repo key like `publish-gate` (§9.18.4), read from nowhere else. The hook reads the main checkout's file, as the shim does for the pin, so a branch cannot turn its own scan off.

**The install line** names the version tried: *install betterleaks 2.0.3 or a later 2.x on your PATH: https://github.com/betterleaks/betterleaks/releases*.

**The refusal teaches**: for each finding its rule, commit, file and line (or *the commit message*) and its fingerprint, never the value, then:

```
pre-push: BLOCKED — a secret is in the commits you are pushing (cadence.md §7.20).
  cure: take it out of the commit that adds it (amend it, or rebase); a later commit that deletes it still pushes it.
  not a secret? in the commit that adds it (amend or rebase), end its line with `betterleaks:allow` and why. Where that commit must stay, or the file takes no comment, commit its fingerprint to docs/secrets-accept.txt.
```

**§7.20's text**: *A later commit that deletes it leaves it in the history, so amend or rebase the commit that added it. One that was ever pushed is known: tell the person, who replaces it, before anything else. Keep the value itself out of the ledger, the board and the pull request. A value that is no secret, a test's made-up key, is accepted on its line, in the commit that adds it, with `betterleaks:allow` and the reason; or, where that commit must stay or the file takes no comment, by its fingerprint in `docs/secrets-accept.txt`, one to a line, under a `#` line that says why. The review reads each acceptance.*

`docs/secrets-accept.txt` holds a hash of the value and not the value, and is made by hand when first needed.

**What it does not do.** It holds only where the hook runs: a machine with no launcher or one that cannot resolve the pin, a clone whose own `pre-push` hook or `core.hooksPath` was kept, and a repo that opted out of the hook push unscanned, `required` or not. A secret typed only while a merge's conflict is resolved is not seen: `--include=merges` would refuse a push for what `main` already holds. Nor is an annotated tag's message, nor, on a push to a remote with no tracking refs here, a commit that another remote already has, a private one included. It reads no old history: a repo that wants that runs the scanner once by hand. The forge's own scanning, and turning it on, is TD-327's.

## The builds

Each is `Part of` TD-316 and held by Paul's decision; they touch different files but for `cadence.md`, `builder.md`, `reviewer.md`, `rule_numbers.txt`, `cadence-rationale.md` and `cadence-changes.md`, so the second is blocked by the first. Neither needs the other: if the design is split, build 1 with sections 1 and 2 stands alone, and the scan (§7.20, section 3, build 2) goes on as a design of its own. All but two of the design reviews' eight build-changing findings are about the scan.

| | Build | Done when |
|---|---|---|
| 1 | **The rules and the reviewer's question.** §7.15 to §7.19 and §4.8.23 in `cadence.md`; the two guides; the procedure's prompt; each reason in `cadence-rationale.md`, with the counts above; the numbers in `tests/fixtures/rule_numbers.txt`; `tests/test_parity.sh` holds that the procedure's prompt has these words and cites §4.8.23, and that §4.8.23 cites the three, and that `builder.md` carries the leads of §7.15, §7.16, §7.17 and §7.19 and `reviewer.md` that of §4.8.23; one `cadence-changes.md` entry | `cadence_rule.py --guides --check` passes, both guides are within 4,000 characters, and removing the procedure's citation, or any of those five guide lines, fails a test |
| 2 | **The scan before a push.** `check_secrets.py` and its settings; the hook's call; `secret-scan` in `cadence_config.py`, the seed and §9.18.4; §7.20, its number in `rule_numbers.txt`, its reason in `cadence-rationale.md` and its lines in `builder.md` and `reviewer.md`; the payload lists (`sync.sh`, README); one `cadence-changes.md` entry with the install line. Tests are offline, with a stand-in scanner on `PATH` that records its arguments, the commit list on its input, the accepted file's text and its environment, and answers as the real one did, captured once | in a fixture repo a push with a finding is refused with the text above and no value in it; a clean one passes in silence; the scanner's recorded arguments are section 3's, the settings file, borrowed objects and commit messages among them, with no `BETTERLEAKS_*` variable passed on; the commit list is exactly what the remote lacks; an acceptance in the pushed commit accepts and one left uncommitted does not; `off` scans nothing, a branch that sets `off` is still scanned, and an unreadable or unknown setting acts as `required`; a push to a remote with no tracking refs scans only what no remote has; a missing, failing or hung scanner, and a report that is not whole, print *not scanned* and pass, and are refused with exit 1 under `required`, through the shim too; with a hung scanner and two refs the hook returns within its 10 seconds; a deletion and a push with no new commit scan nothing; a linked worktree's push is scanned; a merge of a `main` that holds a finding is pushed; the main-branch guard refuses as before. Its pull request says what the real scanner did with a planted Doppler token |

## Consequences

- A builder reads four more lines and a reviewer one. A review of code costs more: the reviewer breaks the change and runs its tests.
- Each push takes about a third of a second longer where the scanner is installed, and prints a line where it is not. A repo's first push of a long history takes seconds.
- Each machine installs one more program by hand to be covered.
- Two items of the list, scope and size, are said nowhere.

## Revisit triggers

- Reviews go on finding items 1 to 3 as often after a hundred code pull requests as in the table above: the lines do not work, and a tool or a brief is the next thing to try.
- A model below the present ones takes a builder's role: read its reviews against the table before trusting the zeros.
- Reviews report mixed changes, or shiftlead#TD-3441 or shiftlead#TD-3454 shows what *Left out* names.
- Paul turns TD-317 down, or its set lands without `C901` or the `ANN` rules: complexity and missing hints are then an entry of their own, to say or to drop.
- betterleaks stops being kept, or its false findings stop pushes more than rarely.
