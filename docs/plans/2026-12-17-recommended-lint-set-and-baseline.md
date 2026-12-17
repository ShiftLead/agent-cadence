# ADR 2026-12-17: the cadence ships a recommended lint set for each language, an existing repo takes it with its present faults recorded, and every failure says its cure

**Status:** proposed. Class: **wide** (it adds to what consumers run from the payload and changes what `adopt` seeds), cap 6. Reach: **far-reaching** (its builds change `files/docs/cadence.md` and the seeded `files/docs/cadence.toml`, both in this repo's `[far-reaching]`, and what every repo's precheck fails on), so it waits for Paul's Go. Record: `docs/reviews/TD-317.md`.
**Date:** 2026-12-17
**Related:** TD-317 (this design); TD-315 (a rule's lead and its place in a guide), TD-316 (code quality; its step 7 names what no tool judges), TD-327 (checks beyond the linter, in this shape); shiftlead#TD-3447 to shiftlead#TD-3450 and shiftlead#TD-3470 (ShiftLead's clean-up, the trial), shiftlead#TD-3453 (ShiftLead's set-up, which runs the measure)

## Context

- **What the cadence says today.** §4.12 tells a repo to run its tests and lint before a PR, and names one command, `precheck` in `docs/cadence.toml`, that the merge gate runs on the PR's head. It says nothing about which rules. This repo's `ruff.toml` selects `E4, E7, E9, F, DTZ, PLW1510, PLW1508, I001`; ShiftLead's `pyproject.toml` selects `E, F, I, UP, B, SIM` and its code holds 383 `noqa: BLE001` comments for a rule it never turned on (shiftlead#TD-3447).
- **A trial over this repo**, ruff 0.16.3, `files/scripts` and `launcher` with the vendored `ledgerboard` left out, 2026-12-17. The set proposed below reports 871 places: 774 missing type hints (`ANN`), 100 functions more complex than 10 (`C901`), 42 stale excuses (`RUF100`), 11 catch-alls (`BLE001`), 8 of bugbear (`B007`, `B905`, `B023`), one dropped error (`S110`) and one line of commented-out code (`ERA001`). Of 962 functions, 661 (69%) have every hint. The style rules (`I`, `UP`, `SIM`) report 77 more, and `ruff format --check` would change 24 files.
- **ShiftLead's trial** (shiftlead#TD-3447, shiftlead#TD-3470, read from its ledger): `BLE001`, `S110`, `S112`, `ERA001` and `RUF006` report 15 places in `src`, and then 206 stale excuses; of 7,323 functions 7,174 have a return type; pyright 1.1.414 at its basic level reports 3,695 errors, 2,844 of one cause, in about 90 seconds on a busy machine.
- **What each tool offers for a baseline**, tried on 2026-12-17 in a clone of this repo:

  | Tool | Its own means | Survives lines moving | Survives a file renamed | Shrinks by itself |
  |---|---|---|---|---|
  | ruff 0.16.3 | `--add-noqa=<reason>` writes `# noqa: <codes> <reason>` on each failing line, after any comment already there | yes: the excuse is on the line | yes | no; `RUF100` reports a stale one and `--fix` removes it |
  | basedpyright 1.40.2 | `--writebaseline` writes `.basedpyright/baseline.json`: per file, each error's rule and column range, no line number | yes: a line added above a baselined error kept it excused | **no**: the renamed file's 2 errors failed | **yes**: a plain run rewrote the file one smaller after a fix (*went down by 1*); `--writebaseline` records new errors too |
  | pyright 1.1.414 | none | — | — | — |
  | mypy 2.5.0 | none (third-party tools only) | — | — | — |
  | ESLint 10.17.0 | `--suppress-all` writes `eslint-suppressions.json`: per file and rule, a count | yes | **no**: the renamed file failed | **forced**: a run with fewer faults than counted exits 2 until `--prune-suppressions` |
  | tsc | none; `// @ts-expect-error` on the line above is its own excuse, and one that excuses nothing is itself an error | yes | yes | forced |

- **The type checkers over this repo's scripts** (22 files, 21,214 lines, no cache, the same busy machine): pyright at basic, 154 errors in 14.0 s; basedpyright at basic, the same 154 in 16.1 s; mypy at its defaults, 342 errors in 7.1 s. pyright and basedpyright print the same message and name the rule (*"strip" is not a known attribute of "None" (reportOptionalMemberAccess)*); mypy's names a code in brackets (*Item "None" of "Optional[str]" has no attribute "strip" [union-attr]*). The `basedpyright` package from PyPI carries its own Node, so no `npm` tree is needed; the `pyright` package fetches one on first run.
- **How ruff layers settings**, tried: a setting given on the command line, or in a file `--config` names that `extend`s the repo's own, adds to the repo's selection, and an `extend-select` there turns a rule back on that the repo's own file ignores. A `per-file-ignores` glob given that way is read from the directory ruff runs in.
- **Paul, 2026-12-17**, in short: default linter settings, and a way for an existing code base to take them; enforce with tools and put the guidance in the failure messages; yes to type checking beside the linter; yes to type hints on new and changed Python functions.

## Options

1. **Do nothing.** Each repo keeps guessing, ShiftLead's 383 excuses for an unselected rule stay a sign of it, and an existing repo never turns on a rule that reports hundreds of old faults.
2. **A page of advice** listing good rules. It costs nothing to write, no repo is held to it, and a failure still teaches nothing.
3. **A copy of the settings in each repo**, written by `adopt` and refreshed by `bump`. An editor's plain `ruff check` sees the set. But each repo then holds a copy of a rule list whose home is here (§7.9), a bump rewrites a file the repo owns, and a repo that edits its copy drifts with nothing to say so.
4. **The set here, run by one script that reads it with the repo's own choices** (chosen). The set has one home, a repo names which generation it takes and writes only what it changes and why, and the script is where a failure is taught and the baseline is held. An editor's plain `ruff check` sees only the repo's own settings; `lint.py --args` prints what to add to see the set.

For the baseline: **one record of ours for every tool** (a file of known faults, compared by our script) is uniform but is a format we own, and a moved line or file is ours to follow. **Each tool's own means** (chosen, as the entry asks) follows lines for free; what it lacks — ruff's excuses can grow, basedpyright's and ESLint's records lose a renamed file — is a small check in the script, below. A per-file ignore (`per-file-ignores`) is not used for the baseline: it excuses a whole file, so a new fault in an old file passes.

For the type checker: **pyright** has no baseline. **mypy** is the fastest here and has no baseline of its own. **basedpyright** (chosen) is pyright with a baseline: the same checks and messages, two seconds slower over this repo, and installed with no Node.

## Decision

Proposed; the question for Paul is whether to build this.

### 1. The set: a file for each language, in generations

The set lives in the payload, one file per language and generation: `files/lint/python-2026-12.toml` and `files/lint/javascript-2026-12.toml`. A **generation** is named by the month it was released and is never changed once released, except its teaching text (§4 below); a test holds each released generation's rules and settings to a fixed digest. A new rule, or a rule dropped, is a new generation. Old generations stay, since a repo may name one.

Each rule, or family of rules, is one table: its code, its **tier**, its settings, and its teaching text. The tiers, in the clean-up's order (§6):

| tier | Python (ruff) | JavaScript (ESLint) |
|---|---|---|
| `bug` — a likely fault | `E4`, `E7`, `E9`, `F` but `F401` and `F841`; `PLE`; `B`; `BLE001`, `S110`, `S112` (an error dropped); `RUF006` (a task nothing holds); `DTZ` (a time with no zone); `PLW1510`, `PLW1508` | the rules ESLint's `recommended` turns on, but those under `dead` |
| `dead` — dead code and stale excuses | `F401`, `F841`, `ERA001`, `RUF100`, `PGH004` (an excuse that names no rule) | `no-unused-vars` (its `caughtErrors` at `all`: the cure is `catch {`), `no-unreachable`, `no-empty` |
| `types` — Python only | `ANN001`, `ANN002`, `ANN003`, `ANN201`, `ANN202`, `ANN204`, `ANN205`, `ANN206`; and the type checker (§7) | TypeScript: `tsc --noEmit` (§7) |
| `complexity` | `C901` at 10 | `complexity` at 10 |
| `style` | `I`, `UP`, `SIM` | `eqeqeq`, `prefer-const`, `no-var` |
| `format` | `ruff format --check` | none in this generation |

Left out, each with its line in the file: `ANN401` (a plain `Any`), since ShiftLead's `src` would report it in 1,455 places and TD-316's guidance covers what a good hint is; `ASYNC`, since ShiftLead's 47 `ASYNC240` reports were mostly not faults (shiftlead#TD-3447); `E501`, which the format owns; the counts of arguments, branches and statements, which report hundreds of places and few faults (shiftlead#TD-3447). Each tool's least version is in the file (ruff 0.16.3, basedpyright 1.40.2, ESLint 10.17.0, the versions tried here); a lower one fails with the line that installs it.

The trial's lesson is taken before the first generation is released: build 1 reads shiftlead#TD-3447 to shiftlead#TD-3450 and shiftlead#TD-3470 as they then stand, and a rule ShiftLead found mostly wrong leaves the set, saying so in its line.

### 2. How a repo takes it: `[lint]` in its `docs/cadence.toml`

A repo names its choices in a `[lint]` table of `docs/cadence.toml`, which people write and tools only read (§9.18):

```toml
[lint]
set = "2026-12"                       # the generation it takes; absent, lint.py checks nothing and says so
tiers = "bug, dead, types, complexity" # those on; a new repo has all six
types = "on"                          # the type checker (§7); "off" where few functions have hints
exempt = ["tests/**", "**/test_*.py", "**/conftest.py"]   # no `types` rules and no `complexity` here
[lint.drop]                           # a rule of the set this repo turns off, and why: the reason is required
"B008" = "FastAPI's Depends() is a call in a default by design"
```

**One script runs it**: `files/scripts/lint.py`, run as `agent-cadence run lint.py` in the repo's `precheck` before its tests. It reads the generation's files and the repo's `[lint]`, and runs each tool on the repo with the set given on the command line: for ruff, `--extend-select` of the tiers' rules, `--extend-ignore` of the drops, and `--config` for each setting and for the exempt paths' `per-file-ignores`; for ESLint, a `--rule` for each rule. Nothing is written to the repo, and the repo's own settings (line length, excluded paths, an ESLint config's files and globals) still apply. A drop is applied last, so it wins over the set. `lint.py --args` prints the arguments it would pass, for a person or an editor that wants to see the set.

Each tool is found on `PATH`: a repo whose tools live in its own environment runs `pdm run agent-cadence run lint.py`, or its own runner's form. A tool missing, or older than the generation's least version, fails with the line that installs it, never passes in silence. A language the repo has no files of is skipped and said in one line.

**A later change reaches a repo as a new generation, never as a changed one.** A bump never changes which generation the repo names, so a bump cannot fail its checks. When the new pin holds a newer generation than the repo's `set`, `bump` prints it and the command that measures it (§5). Taking it is the repo's own PR: it changes `set` and records the new faults (§3).

**ShiftLead moves to it** once build 6 lands: its `pyproject.toml` keeps only what it selects beyond the set, its `precheck` runs `lint.py`, and it keeps no list of the set's rules.

### 3. The baseline: no worse than today

`lint.py --baseline` records what the tiers that are on report today, each tool by its own means:

- **ruff**: `ruff check --add-noqa="cadence-baseline"` with the set's arguments. Each failing line gets `# noqa: <codes> cadence-baseline`.
- **basedpyright**: `basedpyright --writebaseline`, into `.basedpyright/baseline.json`.
- **ESLint**: `eslint --suppress-all`, into `eslint-suppressions.json`.
- **tsc**: a `// @ts-expect-error cadence-baseline` above each failing line.

It also writes `docs/lint-baseline.json`, a tool's file people do not edit: the generation and each tool's version that the record was made with. **The record may shrink and never grow.** On every run with a base to compare (`--base <ref>`, which the precheck passes as the PR's base, and `origin/<default>` otherwise), `lint.py` fails when:

1. **A tool's record holds more than at the base**: ruff's count of `cadence-baseline` excuses, the entries of `.basedpyright/baseline.json`, or the counts of `eslint-suppressions.json`. It may hold more only in a PR that changes `[lint] set`, a tool's version in `docs/lint-baseline.json`, or the tiers that are on; such a PR says why in its body, and its review reads the new faults.
2. **An excuse line is new.** A line the PR adds that carries `cadence-baseline` must be, with the marker set aside, the text of a line the PR removes: a move or a rename carries its excuse, and new code cannot borrow one.
3. **A function the PR changed keeps an excused missing hint** (Paul's step 8). A linter sees a file, not a change, so `lint.py` reads the diff: for each Python file it changes, it parses the base's and the head's text with `ast`, and a function whose `ast.dump` differs from every same-named function the PR's changed files held at the base is *changed*. A changed function whose `def` line carries `cadence-baseline` for an `ANN` rule fails: *you changed `f`; give its arguments and its return their types*. A function moved whole is not changed.

**A renamed file keeps its record.** Before the tools run, `lint.py` reads the renames in `git diff -M --name-status <base>` and rewrites those paths' keys in `.basedpyright/baseline.json` and `eslint-suppressions.json`, which the PR then commits. A file split in two, or code moved between files, loses those tools' entries for it: `lint.py --baseline --moved` records the new files' faults, rule by rule, up to what the PR's old files lost, so the total does not rise. ruff's and tsc's excuses move with their lines and need neither.

**It shrinks by itself or is made to.** basedpyright drops a fixed error from its file on a plain run, and ESLint exits 2 until `--prune-suppressions`; for ruff, `RUF100` (in `dead`) reports a `cadence-baseline` excuse that excuses nothing, and `ruff --fix` removes it. In each case the failure says the command.

What ESLint's counts cannot see, and this design accepts: within one file, a fault fixed and a new one of the same rule added keep the count equal.

### 4. A failure teaches

`lint.py` wraps the tools, since no tool's settings can carry a message of ours. After a tool's own lines it prints, once for each rule that failed, that rule's text from the generation's file, in TD-315's shape: the **lead**, one instruction of at most 200 characters ending in a full stop, then at most four short lines, *why*, *cure* (the command where the tool can fix it), *example*, and *excuse when* (when an excuse is right, and its form, `# noqa: <code> <reason>`). For example:

```
src/run.py:40:12: BLE001 Do not catch blind exception: `Exception`
BLE001 — Catch the exceptions you expect, and let the rest rise.
  why: a catch-all also hides the fault you did not expect, and the run goes on wrong.
  cure: name them, `except (OSError, ValueError):`.
  excuse when: a loop that must outlive any one item's failure, which logs it: `# noqa: BLE001 <why>`.
```

A family has one text and a rule may have its own. A run that fails on rules without text still prints the tool's lines and `ruff rule <code>`; a test fails while a rule of a released generation has no text.

**An excuse gives its reason.** On the lines a PR adds, `lint.py` fails a `noqa` that names no rule (also `PGH004`), and one, or a `# pyright: ignore[<rule>]`, with no word after its codes; `cadence-baseline` is a reason only on the lines rule 2 of §3 allows. basedpyright's `reportIgnoreCommentWithoutRule` and `reportUnnecessaryTypeIgnoreComment` are on, so a stale or blanket type excuse fails too. An excuse already in the code is not asked for a reason until its line changes.

The rule in the rulebook is one new rule of §4, at the next free number when build 1 lands, with its lead (*Run `lint.py` before a pull request; take the set's generation, and record what an existing code base already breaks.*); it names the set and `lint.py`, and the teaching text stays in the set's files, its one home.

### 5. The measure: one command that changes nothing

`agent-cadence run lint.py --measure [<path>] [--set <generation>] [--json]` runs every tier of the set over a repo, whether it has taken the set or not, and changes nothing in it: ruff with `--no-cache`, basedpyright with no `--writebaseline`, ESLint with no `--fix` and no cache. It reports:

- counts by tier, in the clean-up's order, and by rule within each;
- the twenty files with the most, and their counts by tier;
- the typed share: functions outside the exempt paths, those with every hint, and the share (`661 of 962 (69%)` here);
- what it recommends: the tiers a new repo or an existing one turns on, whether `types` is on (§7), and the clean-up's entries in order (§6), one a line.

`--json` gives the same for a program (shiftlead#TD-3453). The language with no files is left out; a language the set has no file for is named, *not measured*.

### 6. The clean-up's order

The tiers are the order: `bug`, then `dead` (stale excuses with it, mostly by `--fix`), then `types`, then `complexity`, then `style` (mostly by `--fix`), and the `format` last, in a PR that changes nothing else. An existing repo turns on `bug`, `dead`, `types` and `complexity` with its baseline in one PR, and each of `style` and `format` in the PR that cleans it, since their faults are fixed by the tool and an excuse on each would only clutter. Each entry is of a size one session finishes: a tier in one PR where its count is small, else a directory at a time; `--measure`'s list names them so. A likely bug's entry is Medium; the rest are Low.

### 7. Type checking beside the linter

- **Python: basedpyright, at pyright's basic level.** The repo's own `pyrightconfig.json`, or `[tool.basedpyright]` in `pyproject.toml`, sets `typeCheckingMode = "basic"`, since basedpyright's own default is stricter; `--baseline` writes it when there is none, and `lint.py` fails, saying the line, when the level is missing. It runs with the `types` tier.
- **When it is on.** On for a new repo. For an existing one, on with a baseline when **at least 80%** of its functions outside the exempt paths have every hint, a share `--measure` reports; below that it is offered and off (`types = "off"`), since it would check little that is written down, and `--measure` offers it again once the share passes 80%. `ANN` stays on either way, so the share rises with each new function. This repo, at 69%, starts with it off; ShiftLead, where at least 97% of `src`'s functions have every hint (7,174 of 7,323 have a return type and 7,311 every argument), starts with it on.
- **TypeScript**: `tsc --noEmit`, with the repo's own `tsconfig.json`; a new repo's has `strict`.
- **The time it costs**: 16 s over this repo's scripts, and about 90 s over ShiftLead's `src` on a busy machine (pyright's figure, shiftlead#TD-3470), in every precheck. No faster mode is designed here: shiftlead#TD-3470 reads the time on a quiet machine, and a cure, if one is needed, is an entry of its own.

### 8. Type hints on new and changed Python functions

The `types` tier's `ANN` rules ask every argument and every return of a function for its type. A function written before the baseline carries its excuse on its `def` line; §3's rule 3 holds a changed function to the rule, and a new one has no excuse to carry. The exempt paths (`[lint] exempt`, by default the tests) get no `ANN` rules and no `complexity`; a throwaway script is named there by its path. `ANN401` is off (§1).

## The builds

Each is `Part of` TD-317, blocked on the one before it and on Paul's decision. Every build adds its line to `cadence-changes.md` when a session must do something differently, and every new payload file goes in `sync.sh`'s `SYNC_FILES` and the README's table.

| | Build | Done when |
|---|---|---|
| 1 | **The Python set and the script.** `files/lint/python-2026-12.toml` with every rule's tier and text, after reading ShiftLead's trial; `lint.py` running ruff with `[lint]`, its drops, the exempt paths and `--args`; the teaching after a failure; the excuse-reason check; the digest test; the new rule of §4 | a fixture repo with a `BLE001` fails with its lead and cure, and passes with an excuse that gives a reason |
| 2 | **The baseline for ruff.** `--baseline`, `docs/lint-baseline.json`, and §3's three checks against `--base` | a fixture's new fault fails, an old one passes, a moved excused line passes, and a changed function with an excused missing hint fails |
| 3 | **The measure.** `--measure`, `--json`, the typed share and the clean-up's list | it runs over a fixture and changes no file in it |
| 4 | **The type checker.** basedpyright with the `types` tier and `types = "on" \| "off"`; its level, its baseline, the rename rewrite and `--moved`; the type excuses' reasons | a fixture's renamed file keeps its excused errors, and a new error fails |
| 5 | **JavaScript and TypeScript.** `files/lint/javascript-2026-12.toml`, ESLint by `--rule`, its suppressions and their renames, `tsc` with `@ts-expect-error` | the same fixtures in JavaScript pass and fail as in Python |
| 6 | **Adopt and bump.** `adopt` seeds the `[lint]` table and puts `lint.py` in the seeded `precheck`: with every tier on for a repo with no code, else commented out, printing the measure and the next step (`lint.py --baseline` in its own PR); `bump` names a newer generation | a new fixture repo adopted fails on its first fault, and an existing one is told its counts |
| 7 | **This repo takes it.** `[lint]` here, `ruff.toml` keeping only what it adds beyond the set (its `I001` is the set's `style`), the baseline, the `precheck`; the clean-up's entries filed, in order | `precheck` runs `lint.py` and passes, and the entries are in the ledger |

## Consequences

- Every repo's precheck can fail on a rule it did not choose; the failure says why and how to cure it, and a drop with its reason is the repo's way out.
- An existing repo's code gains a `cadence-baseline` excuse on each old fault: here, 871 before any cleaning. They are the clean-up's list, in the code where the next reader sees them.
- A plain `ruff check` in an editor does not see the set; `lint.py --args` prints what to add.
- The set's teaching text is in the payload, so its words, like the rules', change by a PR here and reach a repo by its bump.
- This repo's own `ruff.toml` stops being the reference for what a script here must pass.

## Revisit triggers

- A tier's rule is excused with a reason in most of the places it fires, across the repos on the machine: it leaves the set in the next generation.
- basedpyright stops being kept, or pyright gains a baseline of its own.
- ESLint's count per file lets new faults through in practice: then a record of ours for JavaScript.
- shiftlead#TD-3470 finds the type checker's time in the precheck too long on a quiet machine.
