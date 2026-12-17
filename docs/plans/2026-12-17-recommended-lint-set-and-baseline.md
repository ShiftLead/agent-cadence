# ADR 2026-12-17: the cadence ships a recommended lint set for each language, an existing repo takes it with its present faults recorded, and every failure says its cure

**Status:** proposed. Class: **wide** (it adds to what consumers run from the payload and changes what `adopt` seeds), cap 6. Reach: **far-reaching** (its builds change `files/docs/cadence.md` and the seeded `files/docs/cadence.toml`, both in this repo's `[far-reaching]`, and what every repo's precheck fails on), so it waits for Paul's Go. Record: `docs/reviews/TD-317.md`.
**Date:** 2026-12-17
**Related:** TD-317 (this design); TD-315 (a rule's lead and its place in a guide), TD-316 (code quality; its step 7 names what no tool judges), TD-327 (checks beyond the linter, in this shape); shiftlead#TD-3447 to shiftlead#TD-3450 and shiftlead#TD-3470 (ShiftLead's clean-up, the trial), shiftlead#TD-3453 (ShiftLead's set-up, which runs the measure)

## Context

- **What the cadence says today.** §4.12 tells a repo to run its tests and lint before a PR, and names one command, `precheck` in `docs/cadence.toml`, that the merge gate runs on the PR's head. It says nothing about which rules. This repo's `ruff.toml` selects `E4, E7, E9, F, DTZ, PLW1510, PLW1508, I001`; ShiftLead's `pyproject.toml` selects `E, F, I, UP, B, SIM` and its code holds 383 `noqa: BLE001` comments for a rule it never turned on (shiftlead#TD-3447).
- **A trial over this repo**, ruff 0.16.3, `files/scripts` and `launcher` with the vendored `ledgerboard` left out, 2026-12-17. The set proposed below reports 871 places: 708 missing type hints (`ANN`), 100 functions more complex than 10 (`C901`), 42 stale excuses (`RUF100`), 11 catch-alls (`BLE001`), 8 of bugbear (`B007`, `B905`, `B023`), one dropped error (`S110`) and one line of commented-out code (`ERA001`). Of 962 functions, 661 (69%) have every hint. The style rules (`I`, `UP`, `SIM`) report 77 more, and `ruff format --check` would change 24 files.
- **ShiftLead's trial** (shiftlead#TD-3447, shiftlead#TD-3470, read from its ledger): `BLE001`, `S110`, `S112`, `ERA001` and `RUF006` report 15 places in `src`, and then 206 stale excuses; of 7,323 functions 7,174 have a return type; pyright 1.1.414 at its basic level reports 3,695 errors, 2,844 of one cause, in about 90 seconds on a busy machine.
- **What each tool offers for a baseline**, tried on 2026-12-17 in a clone of this repo:

  | Tool | Its own means | Survives lines moving | Survives a file renamed | Shrinks by itself |
  |---|---|---|---|---|
  | ruff 0.16.3 | `--add-noqa=<reason>` writes `# noqa: <codes> <reason>` on each failing line (but see below) | yes: the excuse is on the line | yes | no; `RUF100` reports a stale code, and `--fix` removes it from the codes but not from any text after them |
  | basedpyright 1.40.2 | `--writebaseline` writes `.basedpyright/baseline.json`: per file, each error's rule and column range, no line number, so a new error of the same rule at the same columns can take a fixed one's place | yes: a line added above a baselined error kept it excused | **no**: the renamed file's 2 errors failed | **yes**: a plain run rewrote the file one smaller after a fix (*went down by 1*); `--writebaseline` records new errors too |
  | pyright 1.1.414 | none | — | — | — |
  | mypy 2.5.0 | none (third-party tools only) | — | — | — |
  | ESLint 10.17.0 | `--suppress-all` writes `eslint-suppressions.json`: per file and rule, a count; a file over its count reports all that rule's faults in it | yes | **no**: the renamed file failed | **forced**: a run with fewer faults than counted exits 2 until `--prune-suppressions` |
  | tsc 5.9.3 | none; `// @ts-expect-error` on the line above is its own excuse, and one that excuses nothing is itself an error (TS2578) | yes | yes | forced |

- **The type checkers over this repo's scripts** (22 files, 21,214 lines, no cache, the same busy machine): pyright and basedpyright at basic report the same errors (154 and 156 in two runs), in 14 to 21 s; mypy at its defaults reports 342 in 7 to 9 s. The times moved by seconds with the machine's load, so they say only that mypy is the fastest and the other two are alike. pyright and basedpyright print the same message and name the rule (*"strip" is not a known attribute of "None" (reportOptionalMemberAccess)*); mypy's names a code in brackets (*Item "None" of "Optional[str]" has no attribute "strip" [union-attr]*). The `basedpyright` package from PyPI carries its own Node, so no `npm` tree is needed; the `pyright` package fetches one on first run.
- **How ruff layers settings**, tried: `--select` on the command line replaces the repo's selection and keeps its other settings (line length, excluded paths, per-file ignores); `--extend-select` adds to it, and so adds to ruff's own defaults where the repo selects nothing, which in 0.16.3 are wide (bugbear, `ASYNC`, `S110` among them). A `per-file-ignores` given by `--config` replaces the repo's own, and `extend-per-file-ignores` adds to it; either glob is read from the directory ruff runs in. `--output-format json` gives each fault's `noqa_row`, the line its excuse belongs on.
- **What ruff's own baseline writer does**, tried: `--add-noqa=<reason>` merges a new code into an excuse already on the line and replaces that excuse's reason with its own (`# noqa: BLE001 old reason` became `# noqa: BLE001, E701, S110 cadence-baseline`), and on a signature written over several lines it puts each argument's excuse on that argument's line.
- **Paul, 2026-12-17**, in short: default linter settings, and a way for an existing code base to take them; enforce with tools and put the guidance in the failure messages; yes to type checking beside the linter; yes to type hints on new and changed Python functions.

## Options

1. **Do nothing.** Each repo keeps guessing, ShiftLead's 383 excuses for an unselected rule stay a sign of it, and an existing repo never turns on a rule that reports hundreds of old faults.
2. **A page of advice** listing good rules. It costs nothing to write, no repo is held to it, and a failure still teaches nothing.
3. **A copy of the settings in each repo**, written by `adopt` and refreshed by `bump`. An editor's plain `ruff check` sees the set. But each repo then holds a copy of a rule list whose home is here (§7.9), a bump rewrites a file the repo owns, and a repo that edits its copy drifts with nothing to say so.
4. **The set here, run by one script that reads it with the repo's own choices** (chosen). The set has one home, a repo names which generation it takes and writes only what it changes and why, and the script is where a failure is taught and the baseline is held. An editor's plain `ruff check` sees only the repo's own settings; `lint.py --args` prints the arguments that run the set.

For the baseline: **one record of ours for every tool** (a file of known faults, compared by our script) is uniform but is a format we own, and a moved line or file is ours to follow. **Each tool's own means** (chosen, as the entry asks) follows lines for free; what it lacks is a small check in the script, below: basedpyright's and ESLint's records lose a renamed file, and ruff's excuse comment is kept as the means while our script writes it, since `--add-noqa` loses an excuse's reason and its count of lines can hide a new code. A per-file ignore (`per-file-ignores`) is not used for the baseline: it excuses a whole file, so a new fault in an old file passes.

For the type checker: **pyright** has no baseline. **mypy** is the fastest here and has no baseline of its own. **basedpyright** (chosen) is pyright with a baseline: the same checks and messages, as fast within the noise here, and installed with no separate Node.

## Decision

Proposed; the question for Paul is whether to build this.

### 1. The set: a file for each language, in generations

The set lives in the payload, one file per language and generation: `files/lint/python-2026-12.toml` and `files/lint/javascript-2026-12.toml`, each with the synced-file header (`tests/test_sync_provenance.sh`). A **generation** is named by the month it was released and is never changed once released, except its teaching text (§4 below); a test holds each released generation's rules and settings to a fixed digest, the header and the teaching text left out.

**A generation lists exact codes, never a family.** A family (`B`, `F`, `PLE`) grows when a newer ruff adds rules to it, so the set would change while its file did not; the comment at the top of this repo's `ruff.toml` records that drift. So the families below are written out code by code when a generation is made, by `lint.py --expand <family>…`, which prints the **stable** codes the installed tool holds (those `ruff check --select <family> --show-settings` lists, never `ruff rule --all`, which holds preview and removed ones too), and the file names the tool version they were read from. ESLint's `recommended` is written out the same way, rule by rule. A newer tool then adds nothing to a generation. A code it has removed, or does not know, makes ruff exit 2 with its own message, and one it has moved back to preview or remapped to another code only warns; `lint.py` reads all four, and fails either with its own line, naming the code and saying that the repo's tool is newer than its generation and that a new generation is the cure. A new rule, or one dropped, is a new generation. Old generations stay, since a repo may name one.

Each rule is one table: its code, its **tier**, its settings, and its teaching text. The tiers, in the clean-up's order (§6), and the families each generation 2026-12 writes out:

| tier | Python (ruff) | JavaScript (ESLint) |
|---|---|---|
| `bug` — a likely fault | `E4`, `E7`, `E9`, `F` but `F401` and `F841`; `PLE`; `B`; `BLE001`, `S110`, `S112` (an error dropped); `RUF006` (a task nothing holds); `DTZ` (a time with no zone); `PLW1510`, `PLW1508` | every rule of ESLint's `recommended` but those under `dead` |
| `dead` — dead code and stale excuses | `F401`, `F841`, `ERA001`, `RUF100`, `PGH004` (an excuse that names no rule) | `no-unused-vars` (at its default, which reports an unread `catch (e)`: the cure is `catch {`), `no-unreachable`, `no-empty` |
| `types` — the hints, Python only | `ANN001`, `ANN002`, `ANN003`, `ANN201`, `ANN202`, `ANN204`, `ANN205`, `ANN206`, with `mypy-init-return` on, so an `__init__` with at least one typed argument needs no `-> None` (an untyped one is `ANN001`'s, and one with no argument still needs it) | none: TypeScript's types are its compiler's (§7) |
| `complexity` | `C901` at 10 | `complexity` at 10 |
| `style` | `I`, `UP`, `SIM` | `eqeqeq`, `prefer-const`, `no-var` |
| `format` | `ruff format --check` | none in this generation |

Left out, each with its line in the file: `ANN401` (a plain `Any`), since ShiftLead's `src` would report it in 1,455 places (TD-317's own count) and TD-316's guidance covers what a good hint is; `ASYNC`, until shiftlead#TD-3447's reading of its 47 `ASYNC240` reports says whether they are faults; `E501`, which the format owns; the counts of arguments, branches and statements, which report hundreds of places and few faults (shiftlead#TD-3447). Each tool's least version is in the file (ruff 0.16.3, basedpyright 1.40.2, ESLint 10.17.0, tsc 5.9.3, the versions tried here); a lower one fails with the line that installs it.

The trial's lesson is taken before the first generation is released: build 1 reads shiftlead#TD-3447 to shiftlead#TD-3450 and shiftlead#TD-3470 as they then stand, and a rule ShiftLead found mostly wrong leaves the set, saying so in its line.

### 2. How a repo takes it: `[lint]` in its `docs/cadence.toml`

A repo names its choices in a `[lint]` table of `docs/cadence.toml`, which people write and tools only read (§9.18). `cadence_config.py` is its one reader: build 1 adds the table there, as `[far-reaching]` and `[precheck-paths]` were added, with each key checked by `--check`, and `lint.py` reads it through that module.

```toml
[lint]
set = "2026-12"          # the generation it takes, or "none" with a reason in `none-why`
tiers = "all"            # or the tiers on, by name: "bug, dead, types, complexity"
type-checker = "on"      # the type checker (§7); "off" where few functions have hints
exempt = ["tests/**", "**/test_*.py", "**/conftest.py"]   # no `types` rules and no `complexity` here
skip = []                # paths the set never reads or writes: vendored code ("files/scripts/ledgerboard/**")
add = []                 # codes this repo runs beyond the set, from the same tool
[lint.drop]              # a code of the set this repo turns off, and why: the reason is required
"B008" = "FastAPI's Depends() is a call in a default by design"
```

`tiers` and `type-checker` are apart: the `types` tier is the hints, and the checker reads them. A repo with the tier on and the checker off still asks every new function for its hints (§7).

**One script runs it**: `files/scripts/lint.py`, run as `agent-cadence run lint.py` in the repo's `precheck` before its tests. With no `[lint] set` it fails, saying to take the set or write `set = "none"` with its reason, so a repo cannot be without it by not deciding. It reads the generation's files and the repo's `[lint]`, and runs each tool on the repo:

- **ruff** with `--select` of the codes of the tiers that are on, less the drops, with `add`; `--extend-exclude` of `skip`, with `--force-exclude` so that a path given by name (`--measure <path>`, a list of changed files) is still skipped; and `--config 'lint.extend-per-file-ignores = …'` giving the exempt paths no `types` or `complexity` codes. `--select` replaces the repo's own selection, so ruff's wide defaults never run beside the set and a tier that is off is off; the repo's other settings (line length, excluded paths, its own per-file ignores) still apply. A code in `add` that the repo selects in its own file for its editor is no copy of the set's.
- **ESLint** with `--rule` for each rule of the tiers that are on, less the drops, which adds to the repo's own flat config (its files and globals). A repo with no ESLint config is run with `--no-config-lookup` over its `.js`, `.mjs` and `.cjs` files outside `skip`, and the run says that its globals are unknown and that an `eslint.config.mjs` naming them is the cure.

Nothing is written to the repo. `lint.py --args` prints the arguments it would pass, for a person or an editor that wants to see the set.

Each tool is found as the repo's own environment gives it: ESLint and tsc in `node_modules/.bin`, else on `PATH`; ruff and basedpyright on `PATH`, so a repo whose tools live in its own environment runs `pdm run agent-cadence run lint.py`, or its own runner's form. A tool missing, or older than the generation's least version, fails with the line that installs it, never passes in silence. A language the repo has no files of is skipped and said in one line.

**A later change reaches a repo as a new generation, never as a changed one.** A bump never changes which generation the repo names, and since a generation lists exact codes, a newer tool adds none; so neither a bump nor a tool's upgrade adds a rule. A tool's upgrade can still find more under the same code, which is the repo's own PR that moves the tool and records what it finds (§3, rule 1). When the new pin holds a newer generation than the repo's `set`, `bump` prints it and the command that measures it (§5); `bump` reads the pin's `files/lint/` for that, which is build 6's change to `launcher/words.py`. Taking it is the repo's own PR: it changes `set` and records the new faults (§3).

**ShiftLead moves to it** once build 6 lands: its `precheck` runs `lint.py`, its `pyproject.toml` selects for its editor only what it also names in `add`, and it keeps no list of the set's codes.

### 3. The baseline: no worse than today

`lint.py --baseline` records what the tiers that are on report today, each tool by its own means, never in `skip`:

- **ruff**: `lint.py` writes the excuses itself, from ruff's `--output-format json` with the set's arguments, on each fault's `noqa_row`, in ruff's own form, which ruff then reads. A line with no excuse gets `# noqa: <codes>  [cadence-baseline: <codes>]`. A line that has one keeps its codes and its reason, and gains the new codes in both places: `# noqa: BLE001, E701 old reason [cadence-baseline: E701]`. `--add-noqa` is not used, since it drops the reason already there.
- **basedpyright**: `basedpyright --writebaseline`, into `.basedpyright/baseline.json`.
- **ESLint**: `eslint --suppress-all`, into `eslint-suppressions.json`.
- **tsc**: a `// @ts-expect-error cadence-baseline` above each failing line.

It also writes `docs/lint-baseline.json`, a tool's file people do not edit: the generation, the tiers, and each tool's version that the record was made with. **The record may shrink and never grow.** On every run with a base to compare (`--base <ref>`, which the precheck passes as the PR's base, and `origin/<default>` otherwise), `lint.py` fails when:

1. **A tool's record holds more than at the base**, counted code by code: for ruff, the codes inside `[cadence-baseline: …]` across the tree; for basedpyright, the entries of `.basedpyright/baseline.json`; for ESLint, the counts of `eslint-suppressions.json`. It may hold more only in a PR that changes `[lint] set`, `tiers` or `type-checker`, or a tool's version against `docs/lint-baseline.json`; such a PR says why in its body, and its review reads the new faults.
2. **An excused code is new on its line.** A line the PR adds that carries `[cadence-baseline: …]` must match a line the PR removes, the whole comment set aside, and its excused codes must be among that line's: a move or a rename carries its excuse, and new code cannot borrow one, nor an old line gain a code.
3. **A function the PR changed keeps an excused missing hint** (Paul's step 8). A linter sees a file, not a change, so `lint.py` reads the diff: for each Python file it changes, it parses the base's and the head's text with `ast`, and a function whose `ast.dump` differs from every same-named function the PR's changed files held at the base is *changed*. A changed function fails when any line of its signature, from `def` to the line before its body, carries `[cadence-baseline: …]` with an `ANN` code (on a signature over several lines each argument's excuse is on its own line): *you changed `f`; give its arguments and its return their types*. A function moved whole is not changed.

**A renamed file keeps its record.** Before the tools run, `lint.py` reads the renames in `git diff -M --name-status <base>` and rewrites those paths' keys in `.basedpyright/baseline.json` and `eslint-suppressions.json`, which the PR then commits. A file split in two, or code moved between files, loses those tools' entries for it: `lint.py --baseline --moved` records the new files' faults, rule by rule, up to what the PR's old files lost, so the total does not rise. ruff's and tsc's excuses move with their lines and need neither.

**It shrinks by itself or is made to.** basedpyright drops a fixed error from its file on a plain run, and ESLint exits 2 until `--prune-suppressions`; for ruff, `RUF100` (in `dead`) reports an excuse that excuses nothing, and `lint.py --fix-stale` removes its code from the comment's codes and its bracket, and the comment when it is left empty. In each case the failure says the command. Turning a tier off makes its excuses stale and they go; turning it on again is a PR that records anew (rule 1).

What the tools' own records cannot see, and this design accepts: within one file, a fault fixed and a new one of the same rule added keep ESLint's count equal; and basedpyright's record, which holds a rule and its columns with no line, takes a new error of the same rule at the same columns in the same file for a fixed one.

### 4. A failure teaches

`lint.py` wraps the tools, since no tool's settings can carry a message of ours. After a tool's own lines it prints, once for each rule that failed, that rule's text from the generation's file, in TD-315's shape: the **lead**, one instruction of at most 200 characters ending in a full stop, then at most four short lines, *why*, *cure* (the command where the tool can fix it), *example*, and *excuse when* (when an excuse is right, and its form, `# noqa: <code> <reason>`). For example:

```
src/run.py:40:12: BLE001 Do not catch blind exception: `Exception`
BLE001 — Catch the exceptions you expect, and let the rest rise.
  why: a catch-all also hides the fault you did not expect, and the run goes on wrong.
  cure: name them, `except (OSError, ValueError):`.
  excuse when: a loop that must outlive any one item's failure, which logs it: `# noqa: BLE001 <why>`.
```

A family has one text, which its codes share, and a code may have its own. A test fails while a code of a released generation has neither. Each of `lint.py`'s own failures (§3's three, a tool missing, no `set`) is taught the same way.

**An excuse gives its reason.** On the lines a PR adds, `lint.py` fails a `noqa` that names no rule (also `PGH004`), and one, or a `# pyright: ignore[<rule>]`, with no word after its codes other than a `[cadence-baseline: …]` that rule 2 of §3 allows. basedpyright's `reportIgnoreCommentWithoutRule` and `reportUnnecessaryTypeIgnoreComment` are on, so a stale or blanket type excuse fails too. An excuse already in the code is not asked for a reason until its line changes.

**The rule in the rulebook** amends §4.12, which already asks for the lint before a PR: once TD-315's build 3 has divided §4.12, as a sub-rule of it, else as a sentence of it. Its lead: *Run `lint.py` before a pull request; take the set's generation, and record what an existing code base already breaks.* It names the set and `lint.py`, and the teaching text stays in the set's files, its one home. Where TD-315's guides exist, its lead goes in the builder's and the reviewer's guides' part 2, and otherwise this is said in TD-315's build 3 or 5 by the build that lands second.

### 5. The measure: one command that changes nothing

`agent-cadence run lint.py --measure [<path>] [--set <generation>] [--json]` runs every tier of the set over a repo, whether it has taken the set or not, and changes nothing in it: ruff with `--no-cache`, basedpyright with no `--writebaseline`, ESLint with no `--fix` and no cache, and `skip` read from the repo's `[lint]` when it has one. It reports:

- counts by tier, in the clean-up's order, and by rule within each;
- counts by file and tier: the twenty files with the most in its text, every file with `--files` and in `--json`;
- the typed share: functions outside the exempt paths, those with every hint as the `types` tier asks (an `__init__` with no `-> None` counts when it has at least one argument and all are typed), and the share (`661 of 962 (69%)` here);
- what it recommends: the tiers a new repo or an existing one turns on, whether the type checker is on (§7), and the clean-up's entries in order (§6), one a line.

`--json` gives the same for a program (shiftlead#TD-3453). The language with no files is left out; a language the set has no file for is named, *not measured*.

### 6. The clean-up's order

The tiers are the order: `bug`, then `dead` (stale excuses with it, mostly by `--fix`), then `types`, then `complexity`, then `style` (mostly by `--fix`), and the `format` last, in a PR that changes nothing else. An existing repo turns on `bug`, `dead`, `types` and `complexity` with its baseline in one PR, and each of `style` and `format` in the PR that cleans it, since their faults are fixed by the tool and an excuse on each would only clutter. Each entry is of a size one session finishes: a tier in one PR where its count is small, else a directory at a time; `--measure`'s list names them so. A likely bug's entry is Medium; the rest are Low.

### 7. Type checking beside the linter

- **Python: basedpyright, at pyright's basic level.** The repo's own `pyrightconfig.json`, or `[tool.basedpyright]` in `pyproject.toml`, sets `typeCheckingMode = "basic"`, since basedpyright's own default is stricter, and names `skip` in its `exclude`; `--baseline` writes that file when there is none, and `lint.py` fails, saying the line, when the level is missing. The exempt paths are checked like any other, since a test's calls are where a wrong hint shows; their errors go in the baseline.
- **When it is on.** On for a new repo. For an existing one, on with a baseline when **at least 80%** of its functions outside the exempt paths have every hint, a share `--measure` reports; below that it is offered and off (`type-checker = "off"`), since it would check little that is written down, and `--measure` offers it again once the share passes 80%. The `types` tier stays on either way, so the share rises with each new function. This repo, at 69%, starts with it off; ShiftLead, where at least 97% of `src`'s functions have every hint (7,174 of 7,323 have a return type and 7,311 every argument), starts with it on.
- **TypeScript**: `tsc --noEmit`, with the repo's own `tsconfig.json`, run under `type-checker`; a new repo's has `strict`.
- **The time it costs**: 14 to 21 s over this repo's scripts, and about 90 s over ShiftLead's `src` on a busy machine (pyright's figure, shiftlead#TD-3470), in every precheck. No faster mode is designed here: shiftlead#TD-3470 reads the time on a quiet machine, and a cure, if one is needed, is an entry of its own.

### 8. Type hints on new and changed Python functions

The `types` tier's `ANN` rules ask every argument and every return of a function for its type. A function written before the baseline carries its excuse on its signature; §3's rule 3 holds a changed function to the rule, and a new one has no excuse to carry. The exempt paths (`[lint] exempt`, by default the tests) get no `ANN` rules and no `complexity`; a throwaway script is named there by its path. `ANN401` is off (§1).

## The builds

Each is `Part of` TD-317, blocked on the one before it and on Paul's decision. Every build adds its line to `cadence-changes.md` when a session must do something differently, and every new payload file goes in `sync.sh`'s `SYNC_FILES` (by its path under `files/`, `lint/python-2026-12.toml`) and the README's table, with the synced-file header.

| | Build | Done when |
|---|---|---|
| 1 | **The Python set and the script.** `files/lint/python-2026-12.toml`, written out code by code by `--expand` after reading ShiftLead's trial, with every code's tier and text; the `[lint]` table in `cadence_config.py`; `lint.py` running ruff with `[lint]`, its `set = "none"`, drops, `add`, `skip`, exempt paths and `--args`; the teaching after a failure; the excuse-reason check; the digest test; §4.12's amendment | a fixture repo with a `BLE001` fails with its lead and cure, and passes with an excuse that gives a reason |
| 2 | **The baseline for ruff.** `--baseline` writing the excuses, `docs/lint-baseline.json`, `--fix-stale`, and §3's three checks against `--base` | a fixture's new fault fails, an old one passes, a moved excused line passes, an old line that gains a code fails, and a changed function with an excused missing hint on any line of its signature fails |
| 3 | **The measure.** `--measure`, `--files`, `--json`, the typed share and the clean-up's list | it runs over a fixture and changes no file in it |
| 4 | **The type checker.** basedpyright under `type-checker`; its level and `exclude`, its baseline, the rename rewrite and `--moved`; the type excuses' reasons | a fixture's renamed file keeps its excused errors, and a new error fails |
| 5 | **JavaScript and TypeScript.** `files/lint/javascript-2026-12.toml`, written out rule by rule; ESLint by `--rule`, with and without a config of the repo's; its suppressions and their renames; `tsc` with `@ts-expect-error` | the same fixtures in JavaScript pass and fail as in Python |
| 6 | **Adopt and bump.** The seed `docs/cadence.toml` gains the `[lint]` table, commented out, and `lint.py` in its commented `precheck` example; `adopt` copies the seed as it does today, then runs `lint.py --measure` and prints its counts and the next step, which the adoption PR's author takes: for a repo with no code, uncomment the table with `tiers = "all"`; for one with code, a PR of its own that runs `lint.py --baseline`. No tool writes the table. `bump` names a newer generation | a fixture repo adopted with no code is told to uncomment the table, one with code is told its counts, and `bump` over a pin with a newer generation names it |
| 7 | **This repo takes it.** `[lint]` here with `skip = ["files/scripts/ledgerboard/**"]` (vendored and byte-held, so never excused in place), `ruff.toml` selecting for the editor only what `add` names, the baseline, the `precheck`; the clean-up's entries filed, in order | `precheck` runs `lint.py` and passes, the vendored package is unchanged, and the entries are in the ledger |

## Consequences

- Every repo's precheck that runs `lint.py` can fail on a rule it did not choose; the failure says why and how to cure it, and a drop with its reason is the repo's way out.
- An existing repo's code gains a `[cadence-baseline: …]` excuse on each old fault: here, 871 before any cleaning. They are the clean-up's list, in the code where the next reader sees them.
- A plain `ruff check` in an editor does not see the set; `lint.py --args` prints what runs it.
- The set's teaching text is in the payload, so its words, like the rules', change by a PR here and reach a repo by its bump.
- This repo's own `ruff.toml` stops being the reference for what a script here must pass.

## Revisit triggers

- A tier's rule is excused with a reason in most of the places it fires, across the repos on the machine: it leaves the set in the next generation.
- basedpyright stops being kept, or pyright gains a baseline of its own.
- ESLint's count per file, or basedpyright's columns, let new faults through in practice: then a record of ours for that tool.
- shiftlead#TD-3470 finds the type checker's time in the precheck too long on a quiet machine.
