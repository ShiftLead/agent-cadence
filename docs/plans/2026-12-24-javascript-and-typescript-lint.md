# ADR 2026-12-24: the recommended lint set reads JavaScript and TypeScript through the repo's own ESLint, records old faults as one count a file and rule, and leaves types to the repo's own compiler

**Status:** accepted, on Paul's Go of 2026-12-24. Four review rounds ended by the stop rule: the design reviews raised 2, 1, 1 and 0 build-changing findings, each fixed and read, and an independent judge confirmed the counted **Go**. Class: **wide** (it adds to what consumers run from the payload), cap 6. Reach: **far-reaching** (its build changes `files/docs/cadence.md` and `files/scripts/cadence_config.py`, both in this repo's `[far-reaching]`, and what a repo's precheck fails on once it takes the new generation). Record: `docs/reviews/TD-414.md`; in plain words, `docs/synopses/TD-414.md`.
**Date:** 2026-12-24
**Related:** TD-414 (this design), TD-334 (its one build); TD-317 and its plan, `docs/plans/2026-12-17-recommended-lint-set-and-baseline.md`, called *the lint design* here: the set, its generations, `[lint]`, the record's rules, the teaching, the measure and the clean-up are its, and hold for JavaScript as they stand unless this text says otherwise; TD-335 (adoption), TD-333 (Python's type checker)

## Context

- **Why it is apart.** The lint design held JavaScript and TypeScript as its build 5, written beside the Python part and never tried on a repo that is mostly TypeScript. Paul, 2026-12-24: a design of its own, with a trial on such a repo.
- **What there is to lint.** Of the seven repos on the roster of Paul's machine, one has much of either language: 146 files, 34,865 lines, 144 of the files in one package in a folder below the root, with an `eslint.config.mjs`, one `tsconfig.json` and typescript-eslint. ShiftLead has 6 JavaScript files of its own (four more are vendored), with no `package.json` and no ESLint. One other repo has a single file.
- **The trial** (2026-12-24, on a scratch copy of that repo; ESLint 9.39.4, tsc 5.9.3, typescript-eslint 8.58.0, Node 22.23.2; a load of 21 to 25 on 24 cores). The install, `npm ci --ignore-scripts`, took 7 s.

  | What was run | Found | Time |
  |---|---|---|
  | the rules of §2 over the package's 144 files | 75 `complexity` in 29 files (69 in the source, 6 in tests) and 9 `no-undef` in one script; nothing else | 7 to 21 s |
  | the same rules with nothing turned off for TypeScript | 515 more `no-undef` and 46 `no-unused-vars`, all in TypeScript files | the same run |
  | the repo's own `eslint .` | the same 9 `no-undef`, and 5 warnings of typescript-eslint's `no-unused-vars` | 6 s |
  | `tsc --noEmit` on its `tsconfig.json`, which is `strict` | **no error** | 9 s |

- **What the trial says of the lint design's build 5:**
  - **There is no old type error to record.** A record of tsc's errors, with its codes, its lists of missing packages and its rule for project references, was the larger half of build 5, and no repo here would use it.
  - **`complexity` is the one rule that finds old faults**, since the repo's own config already runs ESLint's `recommended`. The record is needed for it: 75 faults cannot be cured in the pull request that takes the set.
  - **The 9 `no-undef` are not faults of the code.** The script runs under Node and the config names no globals, so `process` and `console` are unknown names. The repo's own lint command reads `src/` alone and never met them.
  - **`eqeqeq` without an option reported 2 places, both `x != null`**, which is the usual way to ask for *neither null nor undefined*. With `{"null": "ignore"}` it reports none.
  - **ESLint 10's `recommended` holds three rules that 9's does not.** One of them, `no-useless-assignment`, reported 4 places, each a starting value given to a `let`; the other two none.
- **The record was tried** as §3 has it, by a prototype. A second run gave the same counts. Two faults added to a file with recorded ones were the only two over their counts. After a rename, the totals by rule were the same.
- **The globs were tried**: a matcher of about 30 lines agreed with ruff 0.16.3 on 28 globs over 12 paths, each as an exclusion and as a per-file ignore, `vendor/` and `./vendor` among them.
- **How ESLint behaves**, tried here on 9.39.4, and where marked on 10.17.0 too:
  - It prints real paths. In a checkout reached through a symbolic link its paths did not match the ones it was given.
  - A file outside the config's folder, one the config ignores (both), and one no part of the config matches come back with one message, *File ignored…*, that has no rule and is not `fatal`. A file it cannot parse comes back with a `fatal` one (both). A file that is gone, or a config that does not load, stops the run: exit 2, and no JSON.
  - A comment `/* eslint <rule>: off */` in a file wins over `--rule`, and the report does not show it.
  - **The repo's own ESLint calls an excuse unused when its config does not run that rule**, as a warning, by default (both), and its `--fix` deletes the comment.
  - ESLint's own record, `eslint-suppressions.json`, makes the repo's own `eslint .` fail once it holds a rule that run does not ask for (the lint design's trial).
- **On `PATH` here is an ESLint 6.4.0**, from the system's packages, older than any flat config.

## Options

1. **Do nothing.** The repo keeps its own ESLint, which already finds likely faults. What it lacks is a limit on complexity that spares old code, the reasons for excuses, and the clean-up.
2. **A page of advice**: turn `complexity` on, and use ESLint's own record. That record fails the repo's own ESLint only when the two run different rules, so a repo that puts the set's rules in its config could use it. But then each repo holds a copy of the rule list, and the teaching, the merge-base rule and the clean-up do not reach it.
3. **The lint design's build 5 as written**: ESLint in any number of packages, with and without a config, and tsc with a record. It serves shapes that no repo here has, and most findings of its last review rounds were about those.
4. **ESLint through the one config a repo has, with one record, and no tsc** (chosen). It serves the one repo there is, and any other with one ESLint config; the rest is named as not served.

For the record, **an excuse on each line**, as ruff's is, would follow a renamed file by itself. It is not used: the repo's own ESLint would call each one unused and its `--fix` would delete them, and a comment cannot go everywhere in JSX.

## Decision

Decided.

### 1. What is read, and by what

- **`lint.py` runs ESLint where git tracks one `eslint.config.*`** (`.js`, `.mjs`, `.cjs`, `.ts`, `.mts` or `.cts`) outside `[lint] skip`, under a generation that has a JavaScript file. The folder it lies in is the **package**. Two or more such configs fail the run, naming them: move one's settings to the other or put its folder in `skip`. That is the rule Python has for ruff's.
- **With no such config ESLint is not run**, and the run passes, where no record is left (§3), with one line: how many JavaScript and TypeScript files were not read, and that an `eslint.config.mjs` turns it on. Files outside the package are counted in the same line. ESLint is never run without a config: nothing then says which globals the code has, and nothing parses TypeScript.
- **ESLint is the package's own**, and is looked for only where there is a file to read: `node_modules/.bin/eslint` in the package's folder or the nearest folder above it, up to the root. It is never taken from `PATH`. With none, the run is *not checked* (exit 2): *run `lint.py` after the install; if this pull request takes the set, the install goes into `precheck` in one before it*. So such a repo's `precheck` installs first, as the lint design's §2 has it for the type checker. It takes a pull request of its own, since the gate reads `precheck` from the checkout it is run in (`cadence.md` §4.12.11), which need not hold the pull request's change: a repo already on the Python set has `lint.py` first there, and its move to this one would then be *not checked* whatever it changed.
- **The files** are what `git ls-files -co --exclude-standard` lists in the package's folder with the ending `.js`, `.jsx`, `.mjs`, `.cjs`, `.ts`, `.tsx`, `.mts` or `.cts`, less those `skip` covers, those under a `node_modules` and those no longer on disk. They are given by name, after `--`, from the package's folder; with none left ESLint is not run, since with no name it would read the whole folder. ESLint's paths are matched to them by their real paths.
- **The run**: `eslint --format json --report-unused-disable-directives-severity off --suppressions-location <a temporary file holding {}> --config <that config>`, and `--rule` once for each rule of §2 that is on, with its options written out: a `--rule` that gives a severity alone keeps the options of the repo's config (tried, 9.39.4 and 10.17.0). The temporary file keeps a record the repo has for itself from hiding a fault. The config is named because ESLint 10 would else take one nearer a file, as one that `skip` leaves out by its name alone, or one git does not track (added in the build). `ESLINT_USE_FLAT_CONFIG` is taken out of its environment, since `false` there has ESLint 9 read an older kind of config. A rule the repo's config turns off is thereby on again.
- **What is read of its answer**: a report whose rule is one of those asked for; a `fatal` message, which is a fault named `syntax`, in tier `bug`, never recorded; and a message with no rule that opens with *File ignored*, whose file was not read and is counted in the line above. All else, the repo's own rules among it, is the repo's own lint's to show. An exit code of 2, or an answer that is not that JSON, is *not checked* (exit 2) with what ESLint said, and then no command writes anything, Python's record included.
- **The globs of `skip`, `exempt` and a drop are ruff's** (the lint design's §2, *What a glob covers*). `lint.py` works them out itself for ESLint, by a small matcher: `*` and `?` cross `/`; `**/` may match nothing; `[…]` and `{a,b}` as in ruff; a glob with no `/` covers a file of that name in any folder; in `skip` alone, a glob that matches a folder (`vendor` in any folder, `web/vendor` from the root) covers all it holds; a leading `./` or a trailing `/` holds it to the root, and one that ends in `/` covers no folder in `exempt` or a drop, where only a file at the root can have its name (corrected in the build, from ruff). A test runs it and the real ruff over one table.
- **A rule is on** when its tier is on and no drop turns it off everywhere. Each tool gets the drops of its own codes alone. What a drop with a glob, `exempt` (`complexity` here) or §2's list for TypeScript covers is taken out of the reports before anything is counted. The default `exempt` names Python's tests; a repo that wants its JavaScript tests out adds `**/*.test.ts` or the like.

### 2. The set

`files/lint/javascript-<month>.toml` covers both languages. Its rules, each with its tier, options and teaching text:

| tier | rules |
|---|---|
| `bug` | the 61 rules of ESLint 9.39.4's `recommended`, but the three under `dead` |
| `dead` | `no-unused-vars`, `no-unreachable`, `no-empty` |
| `complexity` | `complexity` at 10 |
| `style` | `eqeqeq` with `"always", {"null": "ignore"}`; `prefer-const`; `no-var` |

**Every rule that takes options has them written in the file**, at ESLint's defaults where the table names none, so that a repo cannot quiet a rule by an option (`no-empty` with `allowEmptyCatch`) and turns a rule off only by a drop with its reason. There is no `types` and no `format` tier. The least ESLint is 9.39.4. The three rules that only ESLint 10's `recommended` holds are left out, with the trial's counts as the reason; a later generation may take them.

**Off in a TypeScript file** (`.ts`, `.tsx`, `.mts`, `.cts`), written out in the file: the rules that typescript-eslint 8.58.0's `eslintRecommended` turns off, since the compiler reports the same or the rule takes a type for a variable, but `no-unreachable`, which tsc reports only where asked to; and `no-unused-vars`, which reports names in types. typescript-eslint's own rule for unused names stays the repo's to run.

**Its texts.** `complexity`, `no-undef`, `no-unused-vars`, `no-empty`, `eqeqeq` and `syntax` have their own; one text serves the rest of `recommended` and points to `https://eslint.org/docs/latest/rules/<rule>`. `no-undef`'s cure is to name the environment's globals in the ESLint config. `syntax` says that the parser may also refuse a file its own settings do not cover (one outside the project of a config that reads types), and that the cure is then the config or `skip`. Each *excuse when* shows `// eslint-disable-next-line <rule> -- <why>`, and says that a config which does not run the rule itself needs `linterOptions: { reportUnusedDisableDirectives: "off" }`, or the repo's own `eslint --fix` deletes the excuse. `lint.py` does not check for that line: an excuse so deleted makes the next run fail, so it cannot be lost unseen.

**A generation holds both languages, and neither build waits for the other.** A generation covers only the languages it has a file for, so from TD-334's on each one has a file for both, or a repo that took the next one would lose a language. A language that did not change gets a file of one key, `same-as = "<the newest generation whose file for the language holds rules>"`, which `cadence_config.py` follows to that file, one step and never a chain. So a rule's text keeps one home. TD-334 releases the next month not yet used, with `python-<month>.toml` as such a file; if TD-333 releases its generation later, that one's `javascript-<month>.toml` is one, and the other way round. The digest test reads the file it leads to.

### 3. The record

`docs/lint-suppressions.json` holds, for each file by its path from the root, a count for each rule: `{"web/src/a.ts": {"complexity": 2}}`, keys sorted. It is a tool's file that people do not edit, and is absent when nothing is recorded.

- **A run compares, for each file and rule**, the reports with the count. More: the rule fails there, and all its reports in that file are printed, those on lines the pull request changed first, since a count cannot tell the old from the new. Fewer, a file that is gone or was not read included: the record is stale, and the run fails, naming `lint.py --fix-stale`. As many: it passes. A file that does not parse fails as `syntax`, and its counts are neither compared nor lowered; `--baseline` refuses while there is one, as it does for Python.
- **`--baseline`** writes the counts as they are, and **`--fix-stale`** lowers them to what is reported and never raises one.
- **Where ESLint is not run, a record that is left is stale**: the config is gone, or the set is one with no JavaScript file. The run fails, and `--fix-stale` deletes the record and ESLint's version with it, with no ESLint needed. With `set = "none"` nothing is read, as today.
- **It may not grow**: the lint design's rule 1 (§3 there) counts it by rule over the whole repo against the merge-base, with the same `Lint-change:` trailer, and its counts join `[lint-change +<a> -<r> …]` and the closing `recorded faults` line.
- **A renamed file, or a function moved to another file, is recorded again by `--baseline`**, and that needs no trailer, since the totals by rule stay as they were. So where a rule fails in some file and the reports of that rule over the whole repo are no more than the merge-base recorded, the failure also names that command, for code that only moved. There is no command of its own for renames.
- **Two pull requests that both change the file may conflict**: take the base's file whole and run `--fix-stale`, or `--baseline` where the branch moved code between files. Two that each cure one fault of the same file and rule write the same count, and git joins them with no conflict and one too many. The next run on the merged tree finds the record stale, and `--fix-stale` cures it.
- **The version** goes in `docs/lint-baseline.json` as `"eslint": "9.39.4"`, one text as ruff's is, and is read as ruff's is. A repo that first gets an ESLint config with new code runs `--fix-stale`, which adds the version; with old code, `--baseline` with its trailer.

What it does not see, and this design accepts: in one file, a fault cured and another of the same rule added; the same where a silent merge, as above, left a count one too high and the next pull request adds a fault there; and a recorded function that grows more complex.

### 4. What a pull request may not do for itself

- **`skip`, `exempt`, the drops, the tiers, the set and the recorded version** need the trailer as they do now.
- **So does taking away the ESLint config**: where the merge-base has one outside its `skip` and, under a set with a JavaScript file, the head has none outside its own, or has it in a folder that is neither the same nor above it, since fewer files are then read.
- **A comment to ESLint gives its reason.** On a line the pull request adds, in a file ESLint was given, `lint.py` fails an `eslint-disable`, in any of its forms, that names no rule or has no `-- <why>` after it, and a `/* eslint <rule>: … */` with no `-- <why>`. Any rule counts, the repo's own too. A block comment must also close on the line it opens on: ESLint reads one over several lines whole, so `lint.py` finds these comments in the file's text and fails one that spans lines where the pull request added any of them. It looks at the text alone: a string that holds one is a false alarm, cured by splitting the string. A line that was only moved or indented again, so that the same text less its indentation is among the lines the pull request removes, is not asked; each removed line stands for one added line. For these no trailer is asked, unlike a file-wide excuse in Python: the reason is in the diff. A `/* global <name> */` comment, which tells `no-undef` of a name, is left to the review.
- **A change in the ESLint config is the review's to read**, since it is a program. The count of files not read, printed on each run, is the sign of a wider `ignores`.

### 5. The measure, the clean-up and adoption

- **`--measure` runs ESLint only with `--repo-config`**, since loading the config runs the repo's code, and the measure promises to run none. Without it, `javascript` and `typescript` are `measured: false`, and `why` names the flag. With no config, or no ESLint installed, `why` says that, and the rest of the measure goes on. The JSON keeps its schema 1: each language by its files' endings, as today, and `tools.eslint` one version. While a language that the set has a file for goes unmeasured, or ESLint did not read one of its files, no tier is recommended for finding nothing.
- **A piece of the clean-up holds one tool's faults**, ruff's of a tier first, then ESLint's, JavaScript and TypeScript together. `--next` runs ESLint for the lines, and `--next --check` reads the record alone.
- **`adopt` runs the measure as it does now, without the flag.** A repo in which git tracks an `eslint.config.*` counts as one with code, so its `[lint]` table comes commented out, and it is told the command with `--repo-config`; TD-335's `adopt` prints *not covered yet* for any unmeasured language, which this build changes to *not measured*. Where there is an ESLint config, the steps `adopt` prints for taking the set put the package's install before `lint.py`, in the `precheck` and by hand. To a repo on an older set, `bump`'s line that names the new one adds, where git tracks an ESLint config, that the install goes into `precheck` first, in a pull request of its own (§1). One with JavaScript and no config is told that ESLint will not run, and counts as one without code if it has nothing else.
- **`--args`** prints ESLint's command too, after ruff's.

### 6. Types: the repo's own compiler, in the repo's own precheck

`lint.py` does not run `tsc`. A TypeScript repo that keeps itself free of type errors needs one line in its `precheck` after the install, `(cd <folder> && npx --no -- tsc --noEmit)`, which passes or fails by itself. It runs in the folder of the `tsconfig.json`, since `npx` at the root does not find a compiler installed below it, and `--no` keeps it from fetching a package of that name. The `--` is needed: without it npm takes `--noEmit` for itself, and the compiler writes its output beside the sources (tried). Where git tracks a `tsconfig.json` outside `skip`, `--measure` prints that line as a remark, and so does `adopt`, which prints the measure's remarks. A `tsconfig.json` that only names `references` passes so with nothing checked, so for it the remark has `tsc -b` in place of `tsc --noEmit`, and says that this form writes its output into the tree: with `--noEmit` it fails clean code where one project references another (TS6310, tried on 5.9.3).

**So `type-checker` is Python's alone**, `on` or `off` as today, with no `python` or `typescript` value. Nothing in TD-333 waits for this design, and nothing here waits for TD-333.

### 7. Left out until someone asks

- Several ESLint configs in one repo, each with its own version.
- JavaScript with no ESLint config. ShiftLead is this case, and it can add a config when it wants the set for its 6 files. Tried on them with none: 181 `complexity`, 161 `no-unused-vars`, 25 `no-empty`, 2 others, and 1,116 `no-undef`, which a config's globals would cure.
- A record of old `tsc` errors, and project references.
- A stale `eslint-disable` as a fault. ESLint 9 and later warn of one by default in the repo's own run.
- A package manager that makes no `node_modules` (Yarn's Plug'n'Play), and ESLint's older `.eslintrc` config.
- A formatter for JavaScript, and typescript-eslint's rules as part of the set.

## The build

One build, TD-334. It comes after TD-335, which is built (#463), since the one repo it serves could not take the set before adoption was out; TD-333 may come before or after it. ESLint's own parts go in one class beside `Ruff` in `lint.py`, or in a module beside it.

**How it is tested.** The suite stays offline: a fixture package holds a `node_modules/.bin/eslint` that is a script printing the JSON a real ESLint printed for the same files, captured once and committed beside it. One suite in `tests/tools/` runs the real ESLint 9 and 10, by hand, and the pull request says that it ran.

**Done when:**
- a new `complexity` fault in a fixture's TypeScript file fails with its lead and cure; an old one passes after `--baseline`; a third in a file with two on record prints all three;
- a cured one fails until `--fix-stale`; a renamed file fails, naming `--baseline`, and after it passes with no trailer, and so does a function moved to another file; a record that grows fails without the trailer, and with it the status shows the count;
- a type name is no `no-undef` in a `.ts` file, and an unknown name in a `.js` file is; `x != null` passes;
- the repo's own `eslint .` gives the same answer before and after `--baseline`;
- a config that does not load, no `node_modules` and an ESLint older than the least are each *not checked* (exit 2), and neither record changes;
- a file that does not parse fails, is never recorded, and keeps the counts it had through `--fix-stale`;
- two configs fail by name; one of them in `skip` passes; with none, ESLint is not run and the run passes, saying how many files were not read;
- one `skip` leaves the same files out for ruff and for ESLint, over a table of globs run against the real ruff, and `exempt` and a drop with a glob likewise;
- a dropped rule's faults, and an exempt file's, are in no record; a config with `allowEmptyCatch` does not quiet `no-empty`;
- an added `// eslint-disable-next-line complexity`, `/* eslint-disable */` and `/* eslint no-empty: off */` each fail without a reason, a moved one passes, and the first and third pass with one; one written over several lines fails; taking the config away, or moving it to a folder below, needs the trailer, and a record left with no config fails until `--fix-stale`;
- a checkout reached through a symbolic link gives the same result;
- `--measure` runs no ESLint without `--repo-config` and says so, counts with it, and names the `tsc` line where there is a `tsconfig.json`; its `--noEmit` form, run as printed by the suite of real tools, fails on a type error and writes no file; `adopt` of a repo with an ESLint config leaves the table commented out;
- `--next` cuts a piece of ESLint's faults with their lines and never mixes them with ruff's, and `--next --check` runs no ESLint;
- under a generation with no JavaScript file ESLint is not run, and taking its config away needs no trailer; a `same-as` file gives the rules of the file it names, and one that names another such file is refused;
- `cadence.md` §4.12.17 (a rule of its own, since §4.12.13 was at its length) says when JavaScript is read, and that the install goes into `precheck` first and in a pull request before; `bump` says it to a repo on an older set with an ESLint config; `cadence-changes.md` has its line; the new files are in `sync.sh` and the README's table.

**As built** (TD-334, 2026-12-25). The real ESLint 9.39.4 and 10.17.0 behave as *Context* says. The three corrections above, on the globs, `--config` and the environment, are the only changes to the text. Settled in the build, where the text was silent:

- With no rule of the set on for JavaScript (`tiers = "types"`), ESLint is not run, and a record that is left is stale.
- A link to a file that is read under its own name is not read again.
- The failure of a file over its count says how many are on record, and only those beyond it count as faults to cure.
- `--next` takes the first faults of a file and rule, up to the count on record, as the recorded ones.
- A run needs no ruff where there is no Python and no ruff config.

## Consequences

- The one TypeScript repo starts with about 84 faults on record, or 75 once its config names Node's globals: three or four pieces of clean-up. Its precheck gets 7 to 21 s longer, after an install.
- The repo's own ESLint and its editor go on as before, and do not show the set's `complexity` unless the repo's config turns it on.
- A repo can take the set for Python and leave JavaScript out by naming its endings in `skip`.
- Nothing here checks types, so a TypeScript repo that never adds the `tsc` line is told once, by the measure, and not on each run.

## Revisit triggers

- A repo with a second ESLint config, or one that wants its plain JavaScript read with none.
- A TypeScript repo with old type errors it cannot cure at once.
- Stale excuses for the set's rules turn up in reviews.
- Renames make `--baseline` a chore, or let a new fault in beside a cured one.
