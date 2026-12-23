# ADR 2026-12-23: a check gates a merge only when it can be right about the change itself; the forge watches for secrets and vulnerable packages, and the rest is the audit's

**Status:** proposed. Class: **wide** (it changes what consumers run from the payload), cap 6. Reach: **far-reaching** (its builds change `files/docs/cadence.md` and the guides, both in this repo's `[far-reaching]`), so it waits for Paul's Go. The rounds ended after three by the stop rule on a counted **Go**, which the judge confirmed: build-changing findings of the design reviews were 4, 2, 0. Record: `docs/reviews/TD-327.md`; in plain words, `docs/synopses/TD-327.md`.
**Date:** 2026-12-23
**Related:** TD-327 (this design); TD-316 (the rules about code and the scan before a push; PR #393 waits for Paul), TD-317 (the lint set and the type checker; PR #329 waits for Paul), TD-034 (the settings script and its line in the attention report); shiftlead#TD-3471 (an import rule with no test)

## Context

- **The settings script** (`files/scripts/adopt_repo_settings.sh`) compares four merge settings with the forge's and applies them. The list is `settings_wanted` in `files/scripts/forge.py`, which the attention report's `⚙ repo settings differ` line reads too (`settings_line` in `nudge_user_attention.py`). Nothing looks at the forge's scanning.
- **The forge's scanning, read on 2026-12-23 with `gh api`.** On the three public repos secret scanning and push protection are on (all three were off on 2026-12-17) and the alerts for vulnerable dependencies are off. On the four private repos of this machine's roster `security_and_analysis` is `null` to a token with admin rights, and the alerts are off.
- **What GitHub offers** (its documentation, the same day): secret scanning and push protection are free on a public repo; on a private one they are part of a paid product, billed by use, on a Team or Enterprise plan. Dependabot's alerts are read and set at `repos/<slug>/vulnerability-alerts`: 204 is on, 404 off, and admin rights are needed. An alert comes when the default branch's dependencies change or an advisory is published. The files GitHub reads for Python include `requirements.txt`, `pipfile.lock` and `poetry.lock`, and its page names neither `pdm.lock` nor `uv.lock`.
- **What GitLab offers**: secret push protection and dependency scanning are both in its Ultimate tier alone. Secret detection in a pipeline is in every tier, and is a CI job.
- **Tools tried on 2026-12-23:**

  | tool | on what | result |
  |---|---|---|
  | osv-scanner 2.8.1 (one binary, 63 MB) | ShiftLead's `pdm.lock`, 53 packages | 0.6 s; one package with a known vulnerability, `certifi`, which nothing had reported |
  | | the network cut | exit 127, and a last line that says *0 vulnerabilities* |
  | | a clean file; a directory with nothing to read | exit 0; exit 128 |
  | | an `osv-scanner.toml` beside the lock file, with an id, a reason and an `effectiveUntil` date | passed over until the date, reported again after it |
  | pip-audit 2.10.1 | a `requirements.txt` | 0.9 s, found what is known; it has no option for a `pdm.lock` or a `package-lock.json` |
  | import-linter 2.18 | ShiftLead, *`sessionorc` never imports `shiftlead`*, and a planted import inside a function | 0.3 s; kept, then broken with the module and line named |
  | ten lines of `ast` | the same | 2.6 s; the same line named |
  | vulture 2.16 | this repo's scripts and launcher, vendored code left out | at full confidence 1 item, an argument the function never reads; at 60%, 12, one of them a class that a shell script imports |

- **From the entry's trial on ShiftLead** (2026-12-17): vulture at full confidence named 11 items and all 11 were needed; at 60% it named 340. deptry reported 1,036 issues, nearly all from one package that installs two. jscpd found 8 copied blocks.
- **A boundary with no test here too.** `CLAUDE.md` says the scripts are standard library only. All 29 Python files of `files/scripts` and `launcher` keep to it today, and no test would fail if one did not.

## Options

1. **Do nothing.** A new public repo starts with scanning off unless someone remembers, a vulnerable package is found by chance, and a boundary holds until a session breaks it unseen.
2. **Every tool in the precheck.** An advisory published overnight then fails every open pull request, none of which caused it; a precheck needs the network; and a tool that is wrong on every item it is surest of stops good work.
3. **Each check where it can be right** (chosen): in the precheck what judges the change alone and gives the same answer tomorrow; on the forge what watches over time; in the audit what needs a reader.

For the vulnerable packages, **pip-audit and `npm audit`** are one tool for each language, and pip-audit does not read every lock file in use. **osv-scanner** (chosen) reads them all, tells *found* from *could not look* by its exit code, and takes an exception with a reason and an end date. **The forge's alerts alone** miss `pdm.lock` and come after the merge.

For the boundaries, **import-linter in every repo** is a dependency for what ten lines do. It earns its place where a chain of imports matters (a imports b, which imports c) or a repo has several layers.

## Decision

Proposed; the question for Paul is whether to build this.

### 1. The forge's scanning, in the settings script

`adopt_repo_settings.sh` prints a second table after the merge settings, *scanning*, on GitHub:

| setting | read from | wanted | `--apply` |
|---|---|---|---|
| `secret_scanning` | `security_and_analysis.secret_scanning.status` | `enabled`, on a public repo | `PATCH repos/<slug>`, its body `{"security_and_analysis": {"secret_scanning": {"status": "enabled"}}}` |
| `secret_scanning_push_protection` | the same, `.secret_scanning_push_protection.status` | `enabled`, on a public repo | the same call, its own key in the same body |
| `dependency_alerts` | `GET repos/<slug>/vulnerability-alerts` | on, on every repo | `PUT` on the same path |

- **`enabled` reads `ok` on any repo.** On a repo that is not public the first two are otherwise never wanted and never set: their row reads `n/a`, with *paid on a private repo: yours to turn on*. A script does not start a bill.
- **`n/a` is no drift** and does not change the exit code. Drift in this table counts as drift does today: `--check` exits 1, and `--apply` asks once for both tables, writes only what differs, and reads again until it agrees or the tries run out: drift still there is exit 1, as now, and a setting it still cannot read is exit 2.
- **`--no-scanning`** leaves the table out of both, for a repo that keeps one of the three off on purpose. The attention report has no such list: a public repo with no secret scanning goes on being named.
- **What cannot be read is *cannot verify*, exit 2**, as now: on a public repo, a secret setting that is missing or is neither `enabled` nor `disabled`; a repo whose JSON gives no `visibility` (public is `visibility` = `public` and nothing else, an internal repo being paid as a private one is); or an answer to the alerts' `GET` that is neither 204 nor 404. A 404 is read as *off* only once the repo's own JSON says `permissions.admin` is true, since GitHub lets only an admin read it. **Either table unreadable, `--apply` writes nothing**, in both.
- **A write the forge refuses** is printed with the forge's own message. The merge settings are written first, then the secret settings, then the alerts; each is tried whatever became of the one before, and the script then says which were applied and exits 2.
- **On GitLab** the table is one line, information alone: *scanning: not checked; secret push protection and dependency scanning need GitLab Ultimate. In any tier, a pipeline that includes `Jobs/Secret-Detection.gitlab-ci.yml` finds a secret after its push.*
- **The rule has one home**, `forge.py`, apart from the merge settings: `settings_wanted` and the commands `wanted`, `repo-settings` and `patch-settings` stay as they are. A new function takes the repo's JSON and judges the two secret settings; a new command, `forge.py scanning <slug>`, adds the alerts and prints one line for each setting, its name, its state (`ok`, `drift`, `n/a`, `unreadable`) and what was read; `forge.py set-scanning <slug> <name>…` writes the named ones. The shell script prints the states, counts them and decides nothing.
- **The attention report's `⚙` line** names a secret setting too when that function says `drift`. It judges the JSON the line already reads, so it costs no call. An unreadable one adds nothing to the line, as now. It does not name the alerts, which would cost one more call for each repo.
- **Not turned on: Dependabot's own pull requests** (`dependabot_security_updates`). They come from outside the cadence, with no entry and no review.

§4.7 gains the sentence that says so, and the adoption checklist's step 4 names scanning beside the merge settings; build 2 adds *(where the forge refuses no push for a secret: §4.12.13)* there. The change-log entry asks each repo to run `--check` and to put drift to the person before any `--apply`: these are the owner's settings. It says *once for each repo: look for the board item first*, since each worktree is shown the entry.

### 2. Which check goes where: §4.12.13

A new sub-rule, and the home of the set beyond the linter. *§4.12.13* here stands for the next free number under §4.12 when build 2 lands, since TD-317 adds sub-rules there too, and every citation of it follows:

> **§4.12.13** **Put a check in `precheck` only when it judges the change alone and is right when it fails; leave the rest to the forge, to an audit or to a run by hand.**
>
> | check | where | why there |
> |---|---|---|
> | tests, the linter, the type checker | `precheck` | they judge the tree and nothing else |
> | the design's boundaries (§7.10.1) | `precheck`, as tests | the same |
> | secrets | the forge, at the push (`adopt_repo_settings.sh`) | after the push it is too late |
> | faults newly found in a package you have | the forge's alerts, and an audit | they are published with no change of yours |
> | known faults in a package you add or upgrade | by hand, before you push | it needs the network |
> | unused functions, classes and files | an audit | the tools name code that is reached by name |
>
> - **A package:** `osv-scanner scan source -L <lock file>`. Exit 0 is clean, 1 found something. Anything else, or no such tool here, is *not checked*, whatever its last line says: say so in the pull request, and never call it clean. Cure a fault in a package your change adds or moves, by the version it names; any other is a ledger entry (§2.1). One you must live with goes in `osv-scanner.toml` beside the lock file, with its id, the reason and an `effectiveUntil` date.
> - **Where the forge refuses no push for a secret** (a private GitHub repo without Secret Protection; GitLab below Ultimate), say so in the repo's map. On GitLab, add its pipeline job `Jobs/Secret-Detection.gitlab-ci.yml`, which finds one after the push: it runs on each push, the exception to §4.12.11. On GitHub nothing looks.
> - **An audit of code** runs that on each lock file, and `vulture <paths> --min-confidence 60` on Python; its report names a tool it lacked as *not checked*. Each package fault is an entry. Vulture's list is where to look, never what to delete: search the whole repo for the name, scripts, templates and strings included, before you file one.
> - **Not recommended as a gate:** copy-paste detection (the copy that matters is one rule written two ways, which a reader finds, §4.8.4); a check of declared dependencies, until its settings know the repo's packages; mutation testing, which runs the tests once for every change it makes.

Neither tool is installed by the cadence, and nothing in the payload needs one to run.

### 3. A boundary is a test: §7.10.1

> **§7.10.1** **Hold each boundary the design states with a test that fails when it is broken, and name that test beside the boundary in the repo's map.** A boundary is a rule about what may import, call or name what: *the core never imports the client*, *only an adapter names a tool*, *standard library only*.
> - The test's failure says the rule, the place that states it, and the file and line that broke it. An import inside a function counts.
> - The map (§7.6) states each boundary in one line that ends with its test's name. That is how a session learns which rules a repo has: one with no test is held by nobody, and its line ends with the ledger entry for it. The design's own text is left as it is.
> - A break that is there already is a line of a list in the test: its file, what it imports, calls or names there, and its ledger entry, one line for each occurrence. The test fails on any break not listed, a second one of the same kind too, and on a listed one that is gone, so the list only shrinks.
> - A few lines of the test's own are enough for one rule. Use import-linter where a chain of imports matters, or there are several layers.
> - A boundary no test can judge says so in its line.

**The boundaries a repo has already** are found once: build 2's change-log entry asks each repo to list the boundaries its design states in its map, and to file an entry (§2.1) for each that has no test. Until the test exists the boundary's line ends with that entry's ID, so that no second session files it.

**Where sessions meet it.** `designer.md` gains *the design states a boundary: §7.10.1*, and `auditor.md`'s *you audit tests or checks* gains that number; `builder.md` gains *you add a boundary, or add or upgrade a dependency: §7.10.1, §4.12.13*, joined to TD-316's line on a dependency where that has landed, since the guide has little room left once all three designs are in; `auditor.md` gains *you audit code: §4.12.13*. No guide gains a line that every session reads.

**Beside TD-316 and TD-317.** Nothing here waits for either, and nothing here changes if Paul turns one down. TD-316's §7.18 (a new dependency) asks for *a check for known vulnerabilities* and leaves the tool to this design: whichever of the two is built second adds there: *(§4.12.13; "not checked", said in the pull request, is an answer)*. TD-316's scan before a push covers what the forge does not look at, a private repo's push. If it is built, whichever comes second puts it in §4.12.13, in place of *On GitHub nothing looks*: *Where the scan of §7.20 runs, it looks before the push; elsewhere, on GitHub nothing looks.* The secrets row then names §7.20 beside the forge. Build 2 does this for what has landed, and for what has not writes it in the Log of TD-316's build (TD-367, TD-368), or as a comment on PR #393 while those entries are only there.

## The builds

Both are `Part of` TD-327 and held by Paul's decision. They touch different rules of `cadence.md`, and both add to `cadence-changes.md`, so the second is blocked by the first.

| | Build | Done when |
|---|---|---|
| 1 | **The forge's scanning.** `forge.py`, `adopt_repo_settings.sh`, `settings_line` in `nudge_user_attention.py`; §4.7 and the adoption checklist; the row of `parity-pairs.md`; one `cadence-changes.md` entry, as section 1 says. Tests with the suites' stand-in `gh` | with a stand-in forge: a public repo with any of the three off is drift, exit 1, and `--apply` turns on that one alone; a private one shows the two as `n/a`, is never sent them (each `PATCH` body the stand-in receives is compared whole), reads `ok` where one is on, and is still drift with its alerts off; a secret setting missing or of another value on a public repo, a missing `visibility`, an alerts answer that is neither 204 nor 404, and a 404 with no admin rights are each exit 2 and write nothing under `--apply`, a drifted merge setting beside them included; with the secret settings' write refused the alerts are still turned on, the forge's words are printed, what was applied is named, and the exit is 2; one that cannot be read back after a write is exit 2; `--no-scanning` reads and writes none of the three; GitLab prints its one line and its exit code is as before; the `⚙` line names a public repo's secret settings and makes no more calls than it did. Then the script is run with `--apply` on this repo, which Paul's Go on this design covers, and its output is in the pull request |
| 2 | **The two rules, and the first boundary.** §4.12.13 and §7.10.1, their numbers in `tests/fixtures/rule_numbers.txt`, the words section 1 adds to the adoption checklist, their reasons in `cadence-rationale.md` with the trials above, the three guides, one `cadence-changes.md` entry, as section 3 says; what §7.18 and TD-316's scan ask of §4.12.13, as *Beside TD-316 and TD-317* says; and `tests/test_stdlib_only.sh`, which holds this repo's own boundary over the `*.py` files git tracks under `files/scripts` and `launcher` (not the Python inside a shell script, which its line says), with its name at the end of `CLAUDE.md`'s line | `cadence_rule.py --guides --check` passes and every guide is within 4,000 characters; each of the three guides names the numbers section 3 gives it, and the checklist names §4.12.13; the new test passes on the tree, and fails naming the file, the line and the rule when one of them has an `import x` or a `from x import y` of a package that is neither the standard library's nor the repo's own, inside a function too |

## Consequences

- A public repo that drifts back to no scanning is named at the next attention report. A private repo on a free plan has the alerts, and for secrets only what TD-316 brings.
- The alerts come to the repo's administrators by GitHub's own notices. Nothing in the cadence reads them.
- A repo whose lock file GitHub does not read is covered only when a session adds a package or an audit runs.
- Two more tools are named and neither is required, so a session may skip one. It must then say *not checked*.

## Revisit triggers

- An audit finds a vulnerable package that had been known for more than a month: the check then needs a schedule, not a person's memory.
- GitHub reads `pdm.lock` and `uv.lock`: the audit's run of osv-scanner is then a second copy.
- GitHub makes secret scanning free on private repos, or a repo buys it: the *public only* condition goes.
- A tool for unused code is right on nearly all it names in two repos: it may gate.
