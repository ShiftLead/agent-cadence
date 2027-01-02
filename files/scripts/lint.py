#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/lint.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""Run the recommended lint set a repo has taken, and say how to cure what fails (TD-317, cadence.md §4.12.13).

    lint.py                     run the set over this repo; each rule that fails is taught once, after the faults
    lint.py --baseline          record the faults there are today, on their lines or as counts, so that only a new one fails
    lint.py --fix-stale         take away the excuses, and lower the counts, that cover nothing any more; record no fault
    lint.py --fix-renames       carry the recorded type errors of each file the pull request renames to its new name
    lint.py --measure [PATH]    count what every tier of the set finds, and what is recorded; change nothing, set taken or not
    lint.py --next              cut the next piece of the clean-up, and print the command that files its ledger entry; write nothing
    lint.py --next --check      one line for the stranded-work sweep: whether the clean-up is moving
    lint.py --args              print the commands it would run, for a person or an editor, and run nothing
    lint.py --expand <family>…  the stable codes the installed ruff holds of each family, for writing a new set
    --base BRANCH               compare with this branch, not the one the precheck names or origin's default
    --repo DIR                  DIR's repo instead of the current directory's
    --set GENERATION            with --measure: this set, not the repo's own or the newest
    --files                     with --measure: every file with a fault, not the twenty with the most
    --json                      with --measure: the same as one object, for a program
    --no-checker                with --measure: leave the type checker out
    --repo-config               with --measure: run the repo's own ESLint and read the packages of its .venv, which runs its code; for code you trust

Only --baseline, --fix-stale and --fix-renames write. A repo takes a set in docs/cadence.toml (`cadence_config.py --check` checks the table):

    [lint]
    set = "2027-02"       # the generation, files/lint/<language>-<set>.toml here; or "none", with `none-why`
    tiers = "all"         # or by name: bug, dead, types, complexity, style, format; left out, all but format
    type-checker = "on"   # run basedpyright too, from the set 2027-01 on; "off" where it is left out
    clean-up = "on"       # the default; "off", with `clean-up-why`: no entries to cure what is recorded (*The clean-up*, below)
    exempt = ["tests/**", "**/test_*.py", "**/conftest.py"]   # no `types` and no `complexity` here (the default)
    skip = []             # never read: vendored code
    [lint.drop]           # a code of the set turned off, and why; or in the files a glob names alone
    "B008" = "FastAPI's Depends() is a call in a default by design"
    "F401 @ **/__init__.py" = "a package's re-exports"

The globs are ruff's for every language, and its `*` crosses `/`: `tests/*.py` covers `tests/sub/b.py` too, as `tests/**/*.py` does. One with
no `/` (`s*.py`) covers a file of that name in any folder; in `skip` alone it covers a folder of that name too (`vendor`), at any depth,
with all it holds. For the files of one folder alone, name them: `tests/{a,b}.py`.

What decides, between the set and the repo's own ruff config (ruff.toml, .ruff.toml or pyproject.toml at the root):
    - The set's codes, and the settings its file holds (a complexity of 10), win over the config's.
    - `extend-select` is what the repo runs beyond the set, or of a tier it keeps off. A drop wins over it.
    - `select` is the editor's alone. So is `ignore`: one naming a code that is on gets a warning.
    - `per-file-ignores` and `extend-per-file-ignores` naming a code that is on fail: a drop gives the reason.
    - A second ruff config that git tracks fails, unless `skip` covers it: ruff obeys the nearest one.
    - The rest (line length, `exclude`, the Python version) is the repo's.
    - With no config at the root ruff is run as if there were none anywhere, so that one above the repo, or the
      person's own, never decides; the Python version is then `requires-python`'s, and one newer than ruff knows stops the run.
    - Its own RUF100 must be off, by its `ignore`, or its `ruff check --fix` would delete the excuses of rules it does not
      run itself. ruff has it on by default, with no config too. `--measure` says what to write; `--baseline` refuses
      where it would leave a marker, and a run fails where the repo's own ruff calls an excuse in use here unused.
RUF100, an excuse that excuses nothing, always runs. An author's excuse for a code this run does not ask about is left
alone, and with the `dead` tier off only an excuse the baseline wrote is reported.

The record (TD-331). `--baseline` excuses each fault of a rule that is on, on its own line, and marks it as recorded:

    except Exception:  # noqa: BLE001  [cadence-baseline: BLE001]

It never records RUF100 (it takes the stale excuse away), a fault only the repo's own `extend-select` asks for, or the
format. It names the codes of a bare `# noqa`, formats again each file that was formatted before, and writes the version
of each tool it ran to docs/lint-baseline.json, a tool's file. Another version may judge the same code differently, so a run
that fails under one says so first. A marker whose code is dropped, off or exempt there is stale, as one that excuses
nothing is: --fix-stale takes both away, but of a bare `# noqa` that still excuses a fault only the marker beside it. In an excuse of more than its line (`# ruff: noqa: F811`, `# flake8: noqa: F811`,
`# ruff: file-ignore[…]`, `disable[…]` with its `enable[…]`, `ignore[…]`) a stale code goes in the same way.
What goes from an excuse with no marker is counted apart, and its lines are named as they stood; so is a code that its author
wrote and ruff did not obey (`# noqa: T201, F401. debug`). An excuse that lay idle behind the one that goes (ruff obeys only the
first `noqa` of a comment, and some forms, `# isort: skip_file` too, only where they open it) goes with it, for it would come to excuse what nobody asked for. ruff reads an excuse
that a comment only quotes (`# noqa F401` in backticks) as a real one: where either command would have to rewrite it,
it writes nothing and names the lines. A pull request that adds one with no reason fails, with the cure for a quote; a
quoted form that ruff cannot read (`# noqa: F401` in backticks) excuses nothing, and passes. An excuse of a whole file is read
the same way (`# ruff: noqa: F401 ` in backticks, with that space, is obeyed), and no trailer lets a quoted one through. So too for the type checker:
it obeys `# pyright: ignore[reportFoo]` and `# type: ignore[x]` in backticks, and not a list with a character it does not allow there (`[<rule>]`).

What a pull request may not do, against the merge-base of its base branch and its head (the working tree, by hand):
    - record more faults of a rule than the merge-base does, counted over the whole repo;
    - change a function and leave a missing hint recorded on its signature. A move within its file, a comment and
      layout are no change;
    - let more pass: a longer `skip` or `exempt`, a new drop, a tier off, another set, another version of a tool, another
      root ruff config (but its `select`, its `ignore`, and a code added to `extend-select`), a `requires-python`
      by which ruff, or the type checker, checks for an older Python, or one more `# ruff: noqa`, `# flake8: noqa`,
      `# ruff: file-ignore[…]`, `disable[…]` or `ignore[…]` of a rule that is on, where it stands in a place ruff obeys
      it (obeyed() has the places); in brackets by its code, or by its name (`unused-import`) where the repo's ruff config turns `preview` on;
    - add an excuse with no reason after its codes, or change the line of one.
`# isort: skip_file`, `# isort: off` and `# fmt: off` are not looked for: they are the review's to read.
A file git tracks and an ignore file hides from ruff fails, whatever the pull request.
A commit of the pull request with the trailer `Lint-change: <why>` lets the first three through, for the review to
judge. The run then prints `lint-change +<a> -<r> fn <m>` (codes the record gained and lost, changed functions with a
recorded hint) and writes it to the file CADENCE_PRECHECK_NOTE names, which precheck.py puts in its status.
precheck.py names the two ends in CADENCE_PR_BASE and CADENCE_PR_HEAD; by hand the base is origin's default branch as
last fetched. On that branch there is nothing to compare with, and the run says so.
A run that passes ends with `recorded faults: <n>`, and how many fewer or more that is than the base's.

The type checker (TD-333), where `type-checker` is on: basedpyright, over the Python files ruff reads, exempt ones too. An
error, a warning and a note all count.
    - Its config is the repo's: pyrightconfig.json, or [tool.basedpyright] or [tool.pyright] in pyproject.toml. --baseline writes
      the first where there is none. It must set `typeCheckingMode` to "basic" or stricter, `reportIgnoreCommentWithoutRule` and
      `reportUnnecessaryTypeIgnoreComment` to "error", and `pythonVersion` where pyproject.toml has no `requires-python`; it may
      not turn `reportMissingImports` off, nor hold `extends` or `baselineFile`. A key or a value the checker does not know stops the run.
    - To leave the tests out of it, and not out of ruff, name them in that config's `exclude`: `"exclude": ["tests"]`. Its
      `include` does not do that, since each file is given to the checker by name. A run says how many files were left out.
    - Run it after the repo's install and in its environment: it reads the packages of the root `.venv`, else of the Python on PATH. An
      import it does not find hides errors, so it is never recorded: --baseline refuses, and a run fails.
    - The errors there were are in docs/lint-types.json, a tool's file, by file and rule and with no line. It may only shrink, as the
      markers may. A cured error fails until --fix-stale takes it out, and that waits until no new one stands. Moved or
      indented code can show an old error again: --baseline records it anew. On a conflict take the base's file whole, run
      this branch's --fix-renames or --baseline again if it had one, then --fix-stale.
    - Excuse an error by its rule and with a reason, `# pyright: ignore[<rule>] <why>`. An added `# type: ignore` fails on a line
      in every form; over a whole file it needs the trailer, as an added `# pyright: basic`, `# pyright: <rule>=false` or `@no_type_check` does.
    - The checker reads nothing in the `else` of `if TYPE_CHECKING:`, under `if not TYPE_CHECKING:`, or in code it takes for unreachable
      (`if False:`, another platform's branch). A type error there passes, and at `basic` or `strict` no run says so: look for an added
      one when you review.
    - Any change of its config needs the trailer too, and so does turning it off, which makes its whole record stale.
Partial classes that share names they do not declare give most of a large repo's errors: declare the names in one common base
first, then take the old `# type: ignore` comments away, and record what is left.

JavaScript and TypeScript (TD-334), under a set with a file for them, 2027-02 or later:
    - ESLint is run where git tracks one `eslint.config.*` outside `skip`, over the files in its folder and below. Two fail the run. With
      none it is not run, and the run says how many files were not read, as it does of those outside that folder or left out by the config.
    - It is the package's own, `node_modules/.bin/eslint` in that folder or above it, 9.39.4 or newer, and never one on PATH. So run it after the
      install, which goes into `precheck` ahead of lint.py, in a pull request before the one that takes the set. With none: *not checked*.
    - The set's rules run with the options its file gives, whatever the config says of them. Turn one off in [lint.drop]. The config's other rules are
      the repo's own lint's to show. A rule the compiler does better is not counted in a TypeScript file.
    - The faults there were are counted by file and rule in docs/lint-suppressions.json, a tool's file. A file with more fails, and all its
      faults of that rule are shown, since a count cannot tell the old from the new; one with fewer fails until --fix-stale. After a file is renamed, or
      code moved to another, run --baseline: with no more of a rule than the merge-base it needs no trailer. On a conflict take the base's file
      whole, then --fix-stale, or --baseline where this branch moved code. A file that does not parse fails as `syntax`, and is never recorded.
    - An added comment to ESLint names its rule and says why, on one line: `// eslint-disable-next-line <rule> -- <why>`, and
      `/* eslint <rule>: off -- <why> */`. No trailer lets one through. Taking the ESLint config away, or to a folder below, needs the trailer.
    - No types are checked: --measure prints the line that has the repo's own `tsc` do it in `precheck`.

The measure (TD-332). `--measure` runs every tier, whatever `tiers` says, with the repo's `exempt`, `skip` and drops where
it has a [lint]. PATH is a repo, or a file or folder in one, which is then counted alone. *New* is what ruff reports,
*recorded* what a marker excuses; an excuse with a reason is in neither. A file no rule can read counts as a likely bug,
`invalid-syntax` or `E902`. What the repo's `per-file-ignores` hide is counted and named; what its `extend-per-file-ignores` hide
can only be named, and what its `exclude` leaves out is not counted, as in any run. The typed share is the functions outside the exempt paths that have every hint the `types` tier asks
for, dropped codes among them. It recommends the tiers to turn on (bug, dead, types and complexity; one that finds
nothing; one the repo has on), the codes the repo's own ruff runs today that would stop, and the clean-up's pieces in order,
then one line for each other tier with faults. A piece is 40 faults of one tier and one tool, and the last what is left: the file with
the most, the rest of its folder, then the nearest folders. The type checker's errors are the step `checker`, after `types`;
it is recommended where 80% of the functions have every hint, or it is on, and where it cannot run a remark says why. It runs none of the repo's
code, so with no --repo-config it reads the packages of the Python on PATH, and does not run ESLint, whose config is a program. While JavaScript or TypeScript goes
unmeasured, in whole or in part, no tier is recommended for finding nothing. Faults never fail it. --json prints (remarks go to stderr):

    {schema: 1, set, tools: {<tool>: <version>},
     languages: {python: {measured: true, tiers: {<tier>: {new, recorded, rules: {<code>: {new, recorded}}}},
                          checker: {new, recorded, rules: {<rule>: {new, recorded}}},   # left out when it did not run
                          files: [{path, tier, new, recorded}], typed_share: {typed, total}},
                 javascript, typescript: {measured: true, tiers, files} | {measured: false, why}},
     recommend: {tiers: [<tier>], type_checker: "on" | "off", entries: [{title, tier, priority, paths, count}]}}

The clean-up (TD-370, cadence.md §4.12.14). A recorded fault fails nothing, so its repair is a ledger entry, one open at a
time, known by its field `Clean-up: lint`. `--next` takes the first piece, cut as `--measure` cuts, of the first step that has faults on record and
prints it with the `ledger.py new` command that files it, one tool's faults and ruff's first: `Medium` for a likely bug, `Low` for the rest, and the Kind
`build`, with the commonest Type and Owner of the open entries of that Kind. Where the ledger is one file, or there is none, it prints
the entry's text to add by hand. `--next --check` exits 1 for the sweep to act on: faults are recorded and no clean-up entry
is open, or two are, or the open one waits on something, was added over 30 days ago or has no date it can read, or there is no
entry it can read. A marker that holds nothing stops both (exit 2) until --fix-stale has taken it away.
With nothing recorded the clean-up is finished, and with no [lint], or `set = "none"`, there is none: both exit 0.
`clean-up = "off"`, with its reason in `clean-up-why`, keeps the rules and leaves the recorded faults where they are: `--next`, with
`--check` or without, then cuts no piece and exits 0 with one line, the reason, the number recorded and any clean-up entry still
open; and `--baseline` asks for no entry. A new fault fails as before and the record may only shrink, so it needs no `Lint-change:`
trailer. Take the key out, or write "on", and the clean-up goes on from what is still recorded.

Notebooks are not read, since an excuse cannot be written into one, and the format check leaves Markdown out.

Exit codes: 0 passed, written, measured or printed, or the repo takes no set, or has no code to read; 1 faults, a clean-up that stands still, a ruff config that would hide some,
no record, or a pull request that does what it may not; 2 not checked, or not written: no `set`, settings or a base that
cannot be read, a path that is not UTF-8, which the tools cannot name, a tool missing, too old, or without a code of the set, or a
fault that cannot be recorded.
Needs Python >= 3.11 (tomllib). Stdlib only.
"""

from __future__ import annotations

import argparse
import ast
import io
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import tokenize
from collections import Counter
from collections.abc import Callable, Iterable, Iterator
from contextlib import redirect_stdout
from dataclasses import dataclass, field
from datetime import date
from functools import cached_property
from pathlib import Path

import tomllib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cadence_config
import person_text

TEACHING = ("lead", "why", "cure", "example", "excuse-when")   # a text's keys, in the order they are printed
RECORD = "docs/lint-baseline.json"      # the version of each tool the record was made with: a tool's file
TYPES_RECORD = "docs/lint-types.json"    # the type checker's record of the errors there were: a tool's file
SUPPRESSIONS = "docs/lint-suppressions.json"   # ESLint's: how many faults of each rule each file had: a tool's file
TRAILER = "Lint-change"
ADD_TRAILER = f"`git commit --amend --no-edit --trailer \"{TRAILER}: <why>\"`"
UNQUOTE = ("quote it without its `#` (`noqa: F401`, `pyright: ignore[<rule>]`), and a marker without its brackets; or, where the excuse is meant, "
           "take the odd quote mark out of the comment")

# What lint.py itself refuses, taught as a rule is.
OWN = {
    "no-set": {
        "lead": "Take a recommended lint set, or say why this repo takes none.",
        "why": "with neither, nobody can tell a repo that decided from one that forgot.",
        "cure": "in docs/cadence.toml, `[lint]` with `set = \"<generation>\"`, or `set = \"none\"` and `none-why = \"<why>\"`."},
    "settings": {
        "lead": "Correct the `[lint]` table in docs/cadence.toml.",
        "why": "a setting that cannot be read is never guessed at, since the guess could hide a fault.",
        "cure": "`lint.py --help` shows each key; `cadence_config.py --check` reads the table again."},
    "tool-missing": {
        "lead": "Install the tool this repo's set needs.",
        "why": "a check that did not run must never look like one that passed."},
    "config-unreadable": {
        "lead": "Put the ruff config in a form that `lint.py` can read.",
        "why": "it must know what the config turns off, and it does not skip that when it cannot tell."},
    "second-config": {
        "lead": "Keep one ruff config, at the root of the repo.",
        "why": "ruff obeys the config nearest a file, so another can quiet a whole folder with nobody seeing it.",
        "cure": "move its settings to the root's, or put its folder in `[lint] skip`."},
    "per-file-ignore": {
        "lead": "Turn a rule of the set off in `[lint.drop]`, with its reason, and not in the ruff config.",
        "why": "a per-file ignore gives no reason, and nobody sees that the rule is off there.",
        "cure": "take the code out of the config and write the drop: in `[lint.drop]`, `\"<code> @ <glob>\" = \"<why>\"`; "
                "or name the files in `[lint] exempt` or `skip`."},
    "own-unused": {
        "lead": f"Have this repo's own ruff leave `{cadence_config.LINT_ALWAYS}` to `lint.py`.",
        "why": "it runs fewer rules than the set, or runs them more loosely, so it calls their excuses unused, and its "
               "`ruff check --fix` would delete them.",
        "cure": f"put `{cadence_config.LINT_ALWAYS}` in its `ignore`, as the line above says; `lint.py` goes on checking for stale excuses."},
    "ignored": {
        "lead": "Let the linter read every file git tracks, or name it in `[lint] skip`.",
        "why": "ruff leaves out what a `.gitignore` or `.ignore` names, tracked or not, so its faults pass with nobody seeing it.",
        "cure": "take the file out of the ignore file, or stop tracking it; or skip it, where it is vendored."},
    "invalid-syntax": {
        "lead": "Make the file one that Python can parse.",
        "why": "no rule can read it, so nothing else in it was checked, and no excuse can cover this."},
    "no-record": {
        "lead": f"Record what this repo's code holds today, in {RECORD} and on the lines.",
        "why": "a repo's old faults are recorded so that only new ones fail, and the record names the tool that judged them."},
    "record-grew": {
        "lead": "Cure a new fault; do not record it.",
        "why": "the record holds what was there before the set was taken, and it may only shrink.",
        "cure": "cure the fault and take its marker away, or excuse it with a reason: `# noqa: <code> <why>`, `# pyright: ignore[<rule>] <why>` or `// eslint-disable-next-line <rule> -- <why>`.",
        "excuse-when": f"the pull request records on purpose (a first baseline, a new set, a tool moved): {ADD_TRAILER}."},
    "changed-function": {
        "lead": "Give a function you change the types of its arguments and its return.",
        "why": "you have just read it, so nobody will find its types more cheaply than you do now.",
        "cure": "write the hints, then take the marker away: `lint.py --fix-stale` does.",
        "excuse-when": f"a tool changed it and not you, over many files: {ADD_TRAILER}."},
    "no-reason": {
        "lead": "Name the rule an excuse is for, and say why after its codes.",
        "why": "the next reader cannot tell an excuse that is right from one that was quick.",
        "cure": "`# noqa: <code> <why>`, or `# pyright: ignore[<rule>] <why>` for a type error; or cure the fault and take the excuse away."},
    "quoted-excuse": {
        "lead": "Quote an excuse in a comment so that no tool reads it as one.",
        "why": "ruff or the type checker obeys it although you only write about it, so it can hide a fault of its line, or of the whole file.",
        "cure": f"{UNQUOTE}, and give the excuse its rule and its reason."},
    "type-ignore": {
        "lead": "Excuse a type error by its rule, with `# pyright: ignore[<rule>] <why>`.",
        "why": "a `# type: ignore` hides every type error on its line, whatever rule it names.",
        "cure": "cure the error; or take the comment away, run `lint.py`, and excuse the rule it then names."},
    "checker-config": {
        "lead": "Give the type checker one config, at the root of the repo, that `lint.py` can read and compare.",
        "why": "a setting that is missing or not understood makes it check something else, and still pass.",
        "cure": "do what the line above says; `lint.py --baseline` writes a whole config where a repo has none."},
    "import-not-found": {
        "lead": "Run `lint.py` after the install, in the repo's own environment.",
        "why": "a value from an import that is not found can be anything, so the errors it would show vanish.",
        "cure": "in `precheck`, `<install> && <the repo's runner> agent-cadence run lint.py`; list the package among the repo's dependencies if it is not.",
        "excuse-when": "it is found only at run time: a path in `extraPaths` of the type checker's config, or `# pyright: ignore[reportMissingImports] <why>`."},
    "renamed": {
        "lead": f"Run `lint.py --fix-renames` and commit {TYPES_RECORD}.",
        "why": "the type checker's record knows an error by its file's name, so a renamed file's old errors read as new."},
    "types-stale": {
        "lead": f"Run `lint.py --fix-stale` and commit {TYPES_RECORD}.",
        "why": "an error that is recorded and gone is a free place for a new one."},
    "lets-more-pass": {
        "lead": f"Say why this pull request lets more pass, in a commit's `{TRAILER}: <why>` trailer.",
        "why": "a change to the check is judged by whoever reviews it, so they must see that there is one.",
        "cure": f"undo it; or, where it is meant, {ADD_TRAILER}."},
    "second-eslint-config": {
        "lead": "Keep one ESLint config in the repo.",
        "why": "`lint.py` runs one ESLint from one folder, so with two it cannot tell which files each is for.",
        "cure": "move one's settings to the other, or put its folder in `[lint] skip`."},
    "suppressions-stale": {
        "lead": f"Run `lint.py --fix-stale` and commit {SUPPRESSIONS}; or `lint.py --baseline`, where code only moved to another file.",
        "why": "a fault that is recorded and gone is a free place for a new one."},
    "js-no-reason": {
        "lead": "Name the rule that a comment to ESLint is about, and say why after `--`, all on one line.",
        "why": "the next reader cannot tell an excuse that is right from one that was quick.",
        "cure": "`// eslint-disable-next-line <rule> -- <why>`, or `/* eslint <rule>: off -- <why> */`; or cure the fault and take the comment away. "
                "A string that only holds such a comment is read as one: split it."},
    "file-excuse": {
        "lead": "Excuse a fault on its own line, not over a whole file or block.",
        "why": "such a comment also hides every fault that comes later.",
        "cure": "`# noqa: <code> <why>` on the line, or `# pyright: ignore[<rule>] <why>`; or a drop for the file in `[lint.drop]`, with its reason.",
        "excuse-when": f"the file is made by a tool: {ADD_TRAILER}."},
}


@dataclass(frozen=True, order=True)
class Fault:
    """What any tool reports, in the one shape the rest of this script reads."""
    path: str
    row: int
    col: int
    code: str
    message: str


@dataclass
class Report:
    """One tool's run: its faults, what lint.py refuses beside them (a key of OWN, and a line), and remarks."""
    faults: list[Fault] = field(default_factory=list)
    refused: list[tuple[str, str]] = field(default_factory=list)
    notes: list[str] = field(default_factory=list)
    first: list[str] = field(default_factory=list)    # said before the faults, where there are any
    changed: set[Fault] = field(default_factory=set)  # those shown ahead of the others of their file: on a line the pull request changed
    spared: int = 0                                   # how many of the faults are on record, where a count cannot tell which


class CannotRun(Exception):
    """The tool, or its config, stops the run: a key of OWN ("" for a line that says it all), and the line."""

    def __init__(self, key: str, line: str) -> None:
        super().__init__(line)
        self.key, self.line = key, line


def refuse_unnameable(path: str, shown: str) -> None:
    """Stop at a path that is not UTF-8. ruff, basedpyright and ESLint each name a file in UTF-8 text, where such a path is
    another one that does not exist, so what they say could not be matched to the file (TD-551)."""
    if "\N{REPLACEMENT CHARACTER}" in shown and not os.path.lexists(path):
        raise CannotRun("", f"{shown}: this path is not UTF-8, and the lint tools cannot name it, so nothing in it can be judged: rename it")


def git_files(root: str, *args: str) -> list[str]:
    p = subprocess.run(["git", "-C", root, "ls-files", "-z", *args], capture_output=True, text=True,
                       errors="surrogateescape", check=False)   # a name git lists need not be UTF-8
    if p.returncode:
        raise CannotRun("", f"git ls-files failed: {p.stderr.strip()}")
    return sorted({f for f in p.stdout.split("\0") if f})


def git(root: str, *args: str) -> str | None:
    """What git prints, None where it fails."""
    p = subprocess.run(["git", "-C", root, *args], capture_output=True, text=True, errors="surrogateescape", check=False)
    return p.stdout if p.returncode == 0 else None


def tool_version(name: str, p: subprocess.CompletedProcess[str], tool: dict) -> str:
    """The version a tool's `--version` printed, no older than its table in the set asks for."""
    m = re.search(r"\d+\.\d+\.\d+", p.stdout)
    if p.returncode or not m:
        raise CannotRun("", f"`{name} --version` gave no version (exit {p.returncode}): {(p.stderr or p.stdout).strip()}")
    if [int(n) for n in m[0].split(".")] < [int(n) for n in tool["least"].split(".")]:
        raise CannotRun("tool-missing", f"{name} {m[0]} is older than {tool['least']}, the least this set needs: {tool['install']}")
    return m[0]


# ---- the merge-base --------------------------------------------------------------------------------------

@dataclass
class Base:
    """What a pull request is compared with: the merge-base, and what lies between it and the working tree."""
    root: str
    commit: str
    why: str                         # the `Lint-change:` trailers of its commits, "" with none
    came_from: dict[str, str | None]  # each file that differs, and its path at the merge-base (None: it is new)

    def read(self, path: str) -> bytes | None:
        """A file as it was, None where there was none."""
        p = subprocess.run(["git", "-C", self.root, "cat-file", "blob", f"{self.commit}:{path}"], capture_output=True, check=False)
        return p.stdout if p.returncode == 0 else None

    def matching(self, pattern: str) -> set[str]:
        """The files whose text at the merge-base matches this extended regex."""
        p = subprocess.run(["git", "-C", self.root, "grep", "-l", "-z", "-I", "-i", "-E", "-e", pattern, self.commit, "--"],
                           capture_output=True, text=True, errors="surrogateescape", check=False)
        if p.returncode not in (0, 1):   # 1: no file matches
            raise CannotRun("", f"git cannot search the merge-base {self.commit[:12]}: {p.stderr.strip()}")
        return {f.partition(":")[2] for f in p.stdout.split("\0") if f}

    def export(self, dest: str, pattern: str) -> None:
        """Write to `dest` the files whose text matches this extended regex, and those that say what a linter reads
        (every TOML file and the ignore files), so that it can be run on them as they were."""
        listed = git(self.root, "ls-tree", "-r", "-z", self.commit)
        if listed is None:
            raise CannotRun("", f"git cannot list the merge-base {self.commit[:12]}")
        held = self.matching(pattern)
        if git(dest, "init", "-q") is None:   # ruff reads a .gitignore only inside a repository
            raise CannotRun("", f"git cannot make a repository in {dest}")
        links = []
        for entry in filter(None, listed.split("\0")):
            mode, path = entry.split(" ", 1)[0], entry.split("\t", 1)[1]
            if mode == "120000":
                links.append(path)
            elif mode.startswith("100") and (path in held or path.endswith(".toml") or os.path.basename(path) in (".gitignore", ".ignore")):
                self.write(dest, path, self.read(path) or b"")
        for path in links:   # once every file they may lead to is there
            self.export_link(dest, path)

    def export_link(self, dest: str, path: str) -> None:
        """Write to `dest` what the link `path` was: a config's text, or a link to the file it led to, where that is there."""
        target = os.path.normpath(os.path.join(os.path.dirname(path), (self.read(path) or b"").decode(errors="surrogateescape")))
        if path.endswith(".toml"):   # a config: what it says, whatever its target is called
            text = self.read(target)
            if text is not None:
                self.write(dest, path, text)
        elif not target.startswith(("..", "/")) and os.path.isfile(os.path.join(dest, target)):
            to = os.path.join(dest, path)
            os.makedirs(os.path.dirname(to), exist_ok=True)
            os.symlink(os.path.join(dest, target), to)

    @staticmethod
    def write(dest: str, path: str, data: bytes) -> None:
        to = os.path.join(dest, path)
        os.makedirs(os.path.dirname(to), exist_ok=True)
        with open(to, "wb") as f:
            f.write(data)


def find_base(root: str, named: str | None) -> tuple[Base | None, str]:
    """(the merge-base, ""), or (None, why there is nothing to compare with). One that was named and cannot be read
    stops the run."""
    ref, head = named or os.environ.get("CADENCE_PR_BASE"), os.environ.get("CADENCE_PR_HEAD") or "HEAD"
    if not ref:
        if head != "HEAD":
            raise CannotRun("", "CADENCE_PR_HEAD names a pull request and CADENCE_PR_BASE does not say what it is compared "
                                "with: precheck.py could not fetch its base branch")
        import nudge_user_attention  # the default-branch rule, wanted by hand alone
        default = nudge_user_attention.default_branch(Path(root))
        ref = f"refs/remotes/origin/{default}"
        if git(root, "rev-parse", "-q", "--verify", f"{ref}^{{commit}}") is None or git(root, "rev-parse", "-q", "--verify", "HEAD") is None:
            return None, f"there is no origin/{default} here"
        branch = (git(root, "symbolic-ref", "-q", "--short", "HEAD") or "").strip()
        if branch == default or (not branch and git(root, "merge-base", "--is-ancestor", "HEAD", ref) is not None):
            return None, f"this is {default}, not a pull request"
    elif git(root, "rev-parse", "-q", "--verify", f"refs/remotes/origin/{ref}^{{commit}}") is not None:
        ref = f"refs/remotes/origin/{ref}"
    commit = (git(root, "merge-base", ref, head) or "").strip()
    log = git(root, "log", f"--format=%(trailers:key={TRAILER},valueonly,unfold)", f"{commit}..{head}") if commit else None
    changed = git(root, "diff", "--name-status", "-M", "-z", "--no-ext-diff", commit, "--") if commit else None
    if log is None or changed is None:
        raise CannotRun("", f"{ref} and {head} have no merge-base that git can read here, so nothing can be compared")
    came_from: dict[str, str | None] = {f: None for f in git_files(root, "-o", "--exclude-standard")}
    fields = iter(changed.split("\0"))
    for status in filter(None, fields):
        old = next(fields)
        new = next(fields) if status[0] in "RC" else old
        came_from[new] = None if status == "A" else old
    return Base(root, commit, "; ".join(line.strip() for line in log.splitlines() if line.strip()), came_from), ""


# ---- ruff ------------------------------------------------------------------------------------------------
# All that is ruff's own is in this part: its arguments, its output, its excuses and its config. The rest of the
# script sees a Report, so that another tool can be added beside it.

CONFIG_NAMES = (".ruff.toml", "ruff.toml", "pyproject.toml")   # in the order ruff looks for them
SETTLED = ("select", "ignore", "extend-ignore", "extend-select")   # what check_args() replaces or passes on itself
ENABLED_RE = re.compile(r"linter\.rules\.enabled = \[(.*?)\]", re.S)
TARGET_RE = re.compile(r"^analyze\.target_version = (\d+)\.(\d+)$", re.M)   # the linter's own line says `none` for ruff's default
PREVIEW_RE = re.compile(r"^linter\.preview = (enabled|disabled)$", re.M)
CODE_RE = re.compile(r"\b[A-Z]+[0-9]+\b")
CODES_RE = re.compile(r"[A-Z]+[0-9]+")   # in the codes of a `noqa` that NOQA_RE or WIDE_RE read, which ruff takes joined too (`F401E711`)
UNREAD = ["*.ipynb"]                     # what the set never reads; the format check leaves *.md out too
SPACE = r"\t-\r \x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000"   # what ruff takes for space, in a [class]: Python's `\s` less \x1c to \x1f
# The codes of a `noqa` as ruff reads them: parted by commas or spaces, or joined, a comma ahead of the first too. One that it cannot
# read voids them all, so a quote right after the last (`# noqa: F401, E711`) leaves an excuse of nothing.
NOQA_CODES = rf"[{SPACE}]*:[{SPACE},]*(?P<codes>[A-Z]+[0-9]+(?:[{SPACE},]*[A-Z]+[0-9]+)*)(?=[{SPACE},#]|$)(?![{SPACE},]*[A-Z]+[0-9])"
# An excuse as ruff reads one, with codes or none. A colon with no code after it that ruff can read excuses nothing.
NOQA_RE = re.compile(rf"#[{SPACE}]*(?i:noqa)(?:{NOQA_CODES}|(?P<broken>[{SPACE}]*:)|(?=[{SPACE}#]|$))")
VOID = "void"                            # in place of a code, for an excuse that ruff cannot read: at a merge-base it spares no excuse that ruff obeys
MARKER_RE = re.compile(r"\[cadence-baseline: ([A-Z]+[0-9]+(?:, [A-Z]+[0-9]+)*)\]")   # what --baseline writes after it
OPENS_RE = re.compile(rf"#[{SPACE}]*(?i:noqa)")    # the first of a line decides, even one ruff cannot read: it voids what follows
# The codes a reason opens with (`F401`, `F401:why`), which ruff would read as more of the excuse's own once one stands ahead of them.
LEADING_RE = re.compile(r"^(?:[A-Z]+[0-9]+(?:[\s,:;.]+|$))+")
MARKER_LIKE_RE = re.compile(rf"[{SPACE}]*\[cadence-baseline\b[^\]]*\]?")
# A list in brackets as ruff reads one: its items parted by single commas, one after the last allowed, and one it cannot read voids them all.
# An item it can read may still name no rule: `F401:` and `F401-` excuse nothing, and void nothing beside them (tried on 0.16.3).
# Which others ruff takes for letters Python cannot say, so any outside ASCII passes: a no would hide an excuse that ruff obeys.
ITEM = rf"(?:[A-Za-z]|[^\x00-\x7f{SPACE}])(?:[A-Za-z0-9_:-]|[^\x00-\x7f{SPACE}])*"   # no character in both halves: a long list would never end
ITEMS = rf"[{SPACE}]*{ITEM}(?:[{SPACE}]*,[{SPACE}]*{ITEM})*[{SPACE}]*(?:,[{SPACE}]*)?"
# A comment that excuses more than its line, as ruff reads one, and the `enable` that ends a `disable`.
# `file-ignore`, `disable` and `enable` count only where they open the comment; obeyed() tells the other places ruff obeys none in.
WIDE_RE = re.compile(rf"#[{SPACE}]*(?P<noqa>(?:ruff|flake8)[{SPACE}]*:[{SPACE}]*(?i:noqa))"
                     rf"(?:{NOQA_CODES}|(?=[{SPACE}#]|$)(?![{SPACE}]*:))"
                     rf"|(?:^#[{SPACE}]*ruff[{SPACE}]*:[{SPACE}]*(?=file-ignore|disable|enable)|#[{SPACE}]*ruff[{SPACE}]*:[{SPACE}]*(?=ignore))"
                     rf"(?P<form>(?:file-)?ignore|disable|enable)[{SPACE}]*\[(?P<list>{ITEMS})\]")
WIDE_OPENS_RE = re.compile(rf"#[{SPACE}]*(?:ruff|flake8)[{SPACE}]*:[{SPACE}]*(?i:noqa)")   # of these too the first of a comment decides
# What hides the order of a file's imports (I001), as ruff reads it: the whole of a comment, to the letter (tried on 0.16.3).
ISORT_RE = re.compile(rf"# (?P<what>(?:ruff: )?isort: ?(?:skip_file|(?<= )off))[{SPACE}]*\Z")
HAS_EXCUSE = r"noqa|cadence-baseline|ruff[[:space:]]*:"   # in git's regex: every file one of the above can be in
HAS_EXCUSE_RE = re.compile(HAS_EXCUSE.replace("[[:space:]]", r"\s"), re.I)
PASSES = 5                               # how often --baseline writes and formats before it gives up
KINDS_RE = re.compile(r"\(([^()]*)\)$")   # the end of a RUF100's message, which unused_kinds() reads
NOT_RECORDED = {cadence_config.LINT_ALWAYS, "PGH004"}   # each is about an excuse, and is cured by changing that


def deciding(comment: str) -> tuple[int, re.Match[str] | None]:
    """(where the `noqa` that decides for the comment opens, -1 for none; its match, None where ruff cannot read it).
    It is the first: where ruff cannot read that one, it reads none after it."""
    first = OPENS_RE.search(comment)
    return (first.start(), NOQA_RE.match(comment, first.start())) if first else (-1, None)


@dataclass
class Excuse:
    """The comment of a line, where it holds a `noqa` or a marker."""
    before: str                 # the line's text ahead of the comment
    comment: str
    named: bool                 # whether the first `noqa` in it is one: `# noqa-` and `# noqax` are not, and void any after them
    blanket: bool               # one that excuses every rule
    codes: list[str]
    marked: list[str]           # the codes its marker records

    @staticmethod
    def read(before: str, comment: str) -> Excuse:
        (_, m), marker = deciding(comment), MARKER_RE.search(comment)
        codes = CODES_RE.findall(m["codes"]) if m and m["codes"] else []
        return Excuse(before, comment, bool(m), bool(m) and not codes and not m["broken"], codes, marker[1].split(", ") if marker else [])

    def ahead(self, end: int) -> str:
        """The comment up to `end`, where its `noqa` opens, less each whole marker; one that is quoted or broken is its author's words."""
        return re.sub(rf"[{SPACE}]*{MARKER_RE.pattern}", lambda m: m[0] if quoted(self.comment, m.start(1)) else "", self.comment[:end])

    def parts(self) -> tuple[str, str]:
        """(what stands ahead of the `noqa`, what follows its codes), each less the marker. One that ruff cannot read follows whole: an
        excuse has to go ahead of it to count."""
        start, m = deciding(self.comment)
        if not m:
            cut = start if start >= 0 else len(self.comment)
            return trimmed(MARKER_LIKE_RE.sub("", self.comment[:cut])), MARKER_LIKE_RE.sub("", self.comment[cut:])
        # nothing comes off the end but the marker: `# noqa,` less its comma would excuse every rule
        return trimmed(self.ahead(m.start())), re.sub(rf"^[{SPACE},]+", "", MARKER_LIKE_RE.sub("", self.comment[m.end():]))

    def quote(self) -> str:
        """What becomes of an excuse the comment only quotes: "read" where ruff obeys it, "unread" where ruff cannot read
        the quoted form, so that nothing on the line is excused; "" for an excuse that is no quote."""
        start, m = deciding(self.comment)
        if start < 0 or not quoted(self.comment, start):
            return ""
        return "read" if m and not m["broken"] else "unread"

    def unexplained(self) -> set[str]:
        """The codes that give no reason; {""} for an excuse that names no code, {VOID} for one that ruff cannot read."""
        if not self.named or (self.codes and re.search(r"\w", self.parts()[1])) or self.quote() == "unread":
            return set()
        return set(self.codes) - set(self.marked) if self.codes else {"" if self.blanket else VOID}

    def unsaid(self, codes: list[str]) -> set[str]:
        """The codes its reason opens with, which ruff did not obey, that rewritten() to these codes takes away. One that its
        marker alone names is among them: such a marker is void, so the record does not count it."""
        m = LEADING_RE.match(self.parts()[1])
        return set(CODES_RE.findall(m[0])) - {*codes, *self.codes} if m else set()

    def rewritten(self, codes: list[str], marked: list[str]) -> tuple[str, list[str]]:
        """(the whole line, excusing these codes; what unwoken() cut). With none left the reason goes too, up to a next comment, as in ruff."""
        codes, marked = list(dict.fromkeys(codes)), list(dict.fromkeys(marked))
        ahead, tail = self.parts()
        if codes:
            tail = LEADING_RE.sub("", tail)
            if re.match(r"[A-Z]+[0-9]", tail):   # ruff would read `S3Client is slow` as a code it cannot read, which voids the excuse
                tail = f"- {tail}"
            excuse = f"# noqa: {', '.join(codes)}" + (f" {tail}" if tail else "")
            if marked:
                excuse += f"{' ' if tail else '  '}[cadence-baseline: {', '.join(marked)}]"
        else:
            excuse = tail[tail.index("#"):] if "#" in tail else ""
        allowed = {**excused(self.before, self.comment), "noqa": set(codes)}
        comment, cut = unwoken(self.before, "  ".join(filter(None, [ahead, excuse])), allowed)
        return f"{self.before}{comment}" if comment else self.before.rstrip(), cut

    def unmarked(self) -> tuple[str, list[str]]:
        """(the whole line less its marker, its bare `noqa` as it was; what unwoken() cut)."""
        _, m = deciding(self.comment)
        start, end = m.span() if m else (0, 0)
        tail = MARKER_LIKE_RE.sub("", self.comment[end:])
        if not re.match(rf"[{SPACE}]*(?:#|\Z)|[{SPACE}]+[^{SPACE}:]", tail):   # `# noqa: why`, its marker gone, would excuse nothing
            tail = f" - {tail.lstrip()}"
        comment, cut = unwoken(self.before, self.ahead(start) + self.comment[start:end] + tail, excused(self.before, self.comment))
        return f"{self.before}{comment}", cut


def quoted(comment: str, start: int) -> bool:
    """Whether what opens at `start` stands in quotes or backticks in the comment, so that its author writes about an
    excuse. ruff reads it as one all the same. Backticks may open or close on another line; a `'` after a letter opens none."""
    ahead, rest = comment[:start], comment[start:]
    ticks = [len(re.findall("`+", part)) for part in (ahead, rest)]
    single = re.sub(r"(?<!\w)'[^']*'", "", ahead)
    return (any(n % 2 for n in ticks) or bool(ahead.count('"') % 2 and '"' in rest) or bool(re.search(r"(?<!\w)'", single) and "'" in rest)
            or any(ahead.count(a) > ahead.count(b) for a, b in ("\u201c\u201d", "\u2018\u2019")))


@dataclass(frozen=True)
class WideQuote:
    """An excuse of more than its line that a comment only quotes, though the tool obeys it."""
    key: tuple[str, str]        # its form, and its code or rule
    path: str
    row: int
    comment: str


def quotes_added(more: Counter[tuple[str, str]], now: list[WideQuote], was: list[WideQuote], came_from: dict[str, str | None]
                 ) -> tuple[Counter[tuple[str, str]], list[tuple[str, str]]]:
    """Of the excuses of more than a line that a pull request adds (`more`): (those that are meant, those only quoted, as refusals).
    A quote is an old one where its file held the same comment, under this name or the one it came from; any other is asked, whatever went."""
    there = Counter((q.key, q.path, q.comment) for q in was)
    asked: list[WideQuote] = []
    for q in now:
        at = q.key, came_from.get(q.path, q.path) or "", q.comment
        if there[at]:
            there[at] -= 1
        elif q.path in came_from:   # a file the pull request leaves alone adds none
            asked.append(q)
    lines = dict.fromkeys(f"{q.path}:{q.row}: `{q.comment}` quotes an excuse, which is read as a real one" for q in asked)   # one that names two codes is said once
    return more - Counter(q.key for q in asked), [("quoted-excuse", line) for line in lines]


def obeyed(m: re.Match[str], before: str) -> bool:
    """Whether ruff obeys this match of WIDE_RE, with `before` ahead of its comment on the line (each place tried on 0.16.3).
    A `noqa` form wants a line with no code, and to be the first of its comment, even after one ruff cannot read; `disable` wants no code too; `file-ignore` wants the line's first column; `ignore`
    may trail code, and stands after another comment only there. Where ruff obeys one in some such places alone (an indented
    `disable` inside brackets), this says yes: a no would hide a fault with nobody asked why."""
    code = bool(before.strip())
    if m["noqa"]:
        first = WIDE_OPENS_RE.search(m.string)
        return not code and first is not None and first.start() == m.start()
    if m["form"] == "disable":
        return not code
    if m["form"] == "file-ignore":
        return not before
    return code or m.start() == 0


def listed(m: re.Match[str]) -> list[str]:
    """What this match of WIDE_RE lists, as written: the codes of a `noqa` form, or the items in brackets, which may name no rule."""
    return [c.strip() for c in m["list"].split(",") if c.strip()] if m["form"] else CODES_RE.findall(m["codes"] or "")


def narrowed(comment: str, start: int, gone: set[str]) -> str:
    """The comment, the excuse of more than a line that opens at `start` less these codes. With none left it goes, and its
    reason up to a next comment, as in Excuse.rewritten."""
    m = WIDE_RE.match(comment[start:])
    group = "list" if m and m["form"] else "codes"
    if not m or not m[group]:
        return comment
    left = [c for c in dict.fromkeys(listed(m)) if c not in gone]
    if left:
        return comment[:start + m.start(group)] + ", ".join(left) + comment[start + m.end(group):]
    _, mark, rest = comment[start + m.end():].partition("#")
    return trimmed(comment[:start] + mark + rest)


def trimmed(text: str) -> str:
    """The text less the space at its end, as ruff counts space: Python's `rstrip` takes \\x1c too, and `# noqa\\x1c` less that excuses every rule."""
    return re.sub(rf"[{SPACE}]+\Z", "", text)


def unused_kinds(message: str) -> dict[str, list[str]]:
    """What a RUF100 says of each excuse it reports, by kind (`unused`, `non-enabled`, …): codes, or names, as they are written there. {} for a bare one."""
    m = KINDS_RE.search(message)
    return {k: re.findall("`([^`]+)`", v) for k, _, v in (p.partition(": ") for p in m[1].split("; "))} if m else {}


def wide_in_force(before: str, comment: str) -> Iterator[re.Match[str]]:
    """Each excuse of more than its line in the comment that ruff obeys, and each `enable`."""
    return (m for m in WIDE_RE.finditer(comment) if obeyed(m, before))


def in_force(before: str, comment: str) -> Iterator[tuple[str, list[str], re.Match[str]]]:
    """(its form, what it names, its match) for each excuse in the comment that ruff obeys; [""] for one of every rule."""
    _, m = deciding(comment)
    if m and not m["broken"]:
        yield "noqa", CODES_RE.findall(m["codes"] or "") or [""], m
    for m in wide_in_force(before, comment):
        yield m["form"] or "file noqa", listed(m) or [""], m
    m = ISORT_RE.match(comment)
    if m:
        yield "isort", [m["what"]], m


def excused(before: str, comment: str) -> dict[str, set[str]]:
    """What each form of excuse in the comment names, of those that ruff obeys."""
    out: dict[str, set[str]] = {}
    for form, names, _ in in_force(before, comment):
        out.setdefault(form, set()).update(names)
    return out


class QuoteCut(ValueError):
    """An excuse that would come to life opens the comment, and is quoted: neither it nor its `#` can go."""


def unwoken(before: str, comment: str, allowed: dict[str, set[str]]) -> tuple[str, list[str]]:
    """(a rewritten comment less each excuse that names more than its form is allowed, what those named). Such a one lay idle
    behind the excuse that went: ruff obeys the first `noqa` alone, and some forms only where they open the comment. It goes with
    its reason up to a next comment; one the comment only quotes loses its `#` instead, and keeps its words. QuoteCut where that
    `#` opens the comment, whose words would then be code."""
    cut: list[str] = []
    while True:   # each round takes a `#` away
        woken = next(((form, names, m) for form, names, m in in_force(before, comment) if not set(names) <= allowed.get(form, set())), None)
        if woken is None:
            return comment, cut
        form, names, m = woken
        if quoted(comment, m.start()):
            if m.start() == 0:
                raise QuoteCut
            comment = comment[:m.start()] + re.sub(rf"^#[{SPACE}]*", "", comment[m.start():])
        else:
            cut += dict.fromkeys(names) if form != "enable" else ()   # an `enable` excuses nothing
            _, mark, rest = comment[m.end():].partition("#")
            comment = trimmed(comment[:m.start()] + mark + rest)


def read_source(data: bytes) -> tuple[str, str]:
    """(a Python file's text with its line ends as they are, its encoding). ValueError or SyntaxError where it has none."""
    encoding, _ = tokenize.detect_encoding(io.BytesIO(data).readline)
    return data.decode(encoding), encoding


def split_lines(text: str) -> list[str]:
    """The lines as Python and ruff count them, each with its end."""
    return re.findall(r"[^\r\n]*(?:\r\n|\r|\n)|[^\r\n]+", text)


def tokens(text: str) -> Iterator[tokenize.TokenInfo]:
    """A file's tokens, SyntaxError where Python cannot read one."""
    try:
        yield from tokenize.generate_tokens(io.StringIO(text, newline="").readline)
    except tokenize.TokenError as e:
        raise SyntaxError(str(e)) from None


def comments(text: str) -> Iterator[tuple[int, str, str]]:
    """(row, the line's text ahead of it, the comment), never one in a string. SyntaxError where Python cannot read it."""
    for t in tokens(text):
        if t.type == tokenize.COMMENT:
            yield t.start[0], t.line[:t.start[1]] if "\n" not in t.line.rstrip("\r\n") else \
                split_lines(text)[t.start[0] - 1][:t.start[1]], t.string.rstrip("\r\n")


def functions(text: str) -> dict[str, list[ast.FunctionDef | ast.AsyncFunctionDef]]:
    """Every function by its qualified name (`Class.method`, `outer.inner`), which several can share."""
    found: dict[str, list[ast.FunctionDef | ast.AsyncFunctionDef]] = {}
    todo: list[tuple[str, ast.AST]] = [("", ast.parse(text))]
    while todo:
        scope, node = todo.pop()
        for child in ast.iter_child_nodes(node):
            name = f"{scope}{child.name}" if isinstance(child, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)) else ""
            if isinstance(child, (ast.FunctionDef, ast.AsyncFunctionDef)):
                found.setdefault(name, []).append(child)
            todo.append((f"{name}." if name else scope, child))
    return found


def is_overload(node: ast.FunctionDef | ast.AsyncFunctionDef) -> bool:
    return any("overload" in (getattr(d, "id", ""), getattr(d, "attr", "")) for d in node.decorator_list)


def signature(node: ast.FunctionDef | ast.AsyncFunctionDef, lines: list[str]) -> range:
    """The rows of a signature, from `def` to the line ahead of the body, or the body's first where it opens there."""
    first = node.body[0]
    row = min([first.lineno, *(d.lineno for d in getattr(first, "decorator_list", []))])
    ahead = lines[row - 1].encode()[:first.col_offset] if row == first.lineno else b""
    return range(node.lineno, row + bool(ahead.strip()))


def toml_value(v: object) -> str:
    """A bool, a number, a string, or a list or table of strings, as TOML on one line."""
    if isinstance(v, dict):
        return "{" + ", ".join(f"{json.dumps(k)} = {toml_value(x)}" for k, x in v.items()) + "}"
    return json.dumps(v)


@dataclass
class RuffConfig:
    """What this script needs of the repo's own ruff config, its `extend` chain followed."""
    name: str | None = None                                   # the root's config; None: there is none
    selects: bool = False                                     # whether it has a `select`
    extend_select: list[str] = field(default_factory=list)
    ignore: list[tuple[str, str, list[str]]] = field(default_factory=list)               # (file, key, codes)
    per_file: list[tuple[str, str, str, list[str]]] = field(default_factory=list)        # (file, key, glob, codes)
    rest: list[dict] = field(default_factory=list)            # each file's table, less the keys `lint.py` settles itself


class Ruff:
    language = "python"

    def __init__(self, root: str, spec: dict, lint: dict, measuring: bool = False) -> None:
        self.root, self.spec = root, spec
        self.lint = {**lint, "drops": [d for d in lint["drops"] if d[0] in spec["rule"]]}   # another language's are not ruff's to know
        self.measuring = measuring                            # count what the repo's per-file ignores hide
        self.rules = {c: r["tier"] for c, r in spec["rule"].items()}
        self.dropped = {c for c, glob, _ in lint["drops"] if glob is None}
        self.asked = {c for c, t in self.rules.items() if t in lint["tiers"]} - self.dropped | {cadence_config.LINT_ALWAYS}

        self.version = ""
        self.python = (0, 0)                                  # the Python version ruff checks for, once start() has asked
        self.twins: set[str] = set()                          # links to a file ruff reads under its own name too
        self.files: list[str] = []                            # the files run() read
        self.held: list[Fault] = []                           # the faults on record, each where its marker is
        self.record: Counter[str] = Counter()                 # the same, by code
        self.excuses: dict[tuple[str, int], Excuse] = {}      # (path, row): each excuse in the files ruff reads
        self.wide: Counter[tuple[str, str]] = Counter()       # (form, code): each comment that excuses more than a line
        self.wide_at: dict[tuple[str, str], list[str]] = {}
        self.wide_quotes: list[WideQuote] = []                # those of them that a comment only quotes
        self.said: dict[tuple[str, int], tuple[str, str]] = {}   # (path, row): a line's text ahead of its comment, and that
        self.idle_bare: set[tuple[str, int]] = set()         # where a bare `noqa` stands that ruff calls unused
        self.wide_stale: dict[tuple[str, int], list[tuple[int, set[str]]]] = {}   # where in it one of `wide` opens, its stale codes
        self.taken: list[tuple[tuple[str, int], str]] = []    # ((path, row), code): what settle() took from an excuse with no marker

    def start(self, report: Report) -> tuple[RuffConfig, set[str], set[str]]:
        """What every run settles first: (the repo's config, the codes that are on, those `extend-select` names)."""
        self.version = self.check_version()
        self.check_codes()
        config = self.read_config()
        self.python = self.target(config)
        on, extended = self.codes_on(config)
        self.check_ignores(config, on, report)
        self.check_one_config(config, report)
        return config, on, extended

    def run(self) -> Report:
        """Run the set over the repo."""
        report = Report()
        config, on, extended = self.start(report)
        books = self.outside_skip(git_files(self.root, "-co", "--exclude-standard", "--", "*.ipynb"))
        if books:
            report.notes.append(f"{len(books)} notebook(s) not read ({books[0]}…): an excuse cannot be written into one")
        files = self.files = self.files_read(config)
        self.check_ignored(files, config, report)
        if not files:
            report.notes.append("warning: ruff found no file to read: if there is code here, `[lint] skip` or the ruff config leaves it out")
        found = self.check(config)
        broken = {f.path for f in found if f.code in ("invalid-syntax", "E902")}
        for path in self.scan(files) - broken:
            report.refused.append(("", f"{path}: ruff reads this file and Python {sys.version.split()[0]} does not, so its excuses were not read"))
        report.faults, _ = self.judge(found, on, self.all_stale(extended))
        if not self.measuring:
            self.check_own_unused(found, config, report)
        if "format" in self.lint["tiers"]:
            report.faults += [f for f in self.unformatted(config) if f.path not in broken]
        return report

    def all_stale(self, extended: set[str]) -> bool:
        """Whether a stale excuse is a fault when a person wrote it, too."""
        return "dead" in self.lint["tiers"] or cadence_config.LINT_ALWAYS in extended

    def commands(self) -> list[list[str]]:
        """What run() passes to ruff, less what shapes its output."""
        config = self.read_config()
        out = [["ruff", "check", *self.check_args(config)]]
        if "format" in self.lint["tiers"]:
            out.append(["ruff", "format", "--check", *self.format_args(config)])
        return out

    # -- its arguments

    def base_args(self, config: RuffConfig, unread: list[str]) -> list[str]:
        # `--extend-exclude` splits a glob at its commas (`{a,b}`); the setting does not, and adds to the repo's too.
        out = ["--force-exclude", "--config", f"extend-exclude = {toml_value([*self.lint['skip'], *unread])}"]
        if config.name is None:
            out += self.bare_args()
        return out

    def format_args(self, config: RuffConfig) -> list[str]:
        return self.base_args(config, [*UNREAD, "*.md"])

    def check_args(self, config: RuffConfig, unread: Iterable[str] = ()) -> list[str]:
        # A config's `fix` or `fix-only` would rewrite the files and report what is left, so a fault would pass.
        out = ["--no-fix", "--no-fix-only", "--select", ",".join(sorted(self.asked))]
        if config.extend_select:
            out += ["--extend-select", ",".join(config.extend_select)]
        if self.dropped:
            out += ["--ignore", ",".join(sorted(self.dropped))]
        for key, value in self.spec["setting"].items():
            out += ["--config", f"{key} = {toml_value(value)}"]
        if self.measuring:
            out += ["--config", "lint.per-file-ignores = {}"]
        off: dict[str, set[str]] = {}
        for glob in self.lint["exempt"]:
            off.setdefault(glob, set()).update(c for c, t in self.rules.items() if t in ("types", "complexity"))
        for code, glob, _ in self.lint["drops"]:
            if glob is not None:
                off.setdefault(glob, set()).add(code)
        if off:
            out += ["--config", f"lint.extend-per-file-ignores = {toml_value({g: sorted(c) for g, c in off.items()})}"]
        return out + self.base_args(config, [*UNREAD, *unread])

    # -- running it

    def call(self, *args: str) -> subprocess.CompletedProcess[str]:
        """ruff at the repo's root, with none of its own variables: RUFF_OUTPUT_FILE would take its answer elsewhere."""
        exe = shutil.which("ruff")
        if exe is None:
            raise CannotRun("tool-missing", f"ruff is not installed, or not on PATH: {self.spec['tool']['ruff']['install']}")
        env = {k: v for k, v in os.environ.items() if not k.startswith("RUFF_")}
        try:
            return subprocess.run([exe, *args], cwd=self.root, env=env, capture_output=True, text=True,
                                  encoding="utf-8", errors="replace", check=False)
        except OSError as e:
            raise CannotRun("tool-missing", f"{exe} cannot be run: {e.strerror or e}") from None

    def check(self, config: RuffConfig, *args: str) -> list[Fault]:
        return self.ask(["check", "--no-cache", "--output-format", "json", *self.check_args(config), *(args or (".",))])

    def unformatted(self, config: RuffConfig) -> list[Fault]:
        return self.ask(["format", "--check", "--no-cache", "--output-format", "json", *self.format_args(config), "."])

    def ask(self, args: list[str]) -> list[Fault]:
        """Its faults. `self.excuse_row` then gives the line each one's excuse belongs on, where it can have one."""
        p = self.call(*args)
        try:
            # with no file to read `ruff format` says so on stderr alone, and prints no JSON
            none = p.returncode == 0 and not p.stdout.strip() and "No Python files found" in p.stderr
            found = [] if none else json.loads(p.stdout)
            # `ruff format` exits 2 for a file it cannot parse or read and reports it like any other fault; any other 2 is a
            # failed run. The one it cannot read is `io` there, and E902 to `ruff check`.
            if p.returncode not in (0, 1) and not any(d["code"] in ("invalid-syntax", "io") for d in found):
                raise ValueError
            for d in found:
                d["code"] = "E902" if d["code"] == "io" else d["code"]
        except ValueError:
            said = p.stderr.strip() or p.stdout.strip()[:500] or "it said nothing"
            raise CannotRun("", f"ruff {args[0]} failed (exit {p.returncode}): {said}") from None
        faults = [Fault(os.path.relpath(d["filename"], self.root), (d["location"] or {}).get("row", 1),
                        (d["location"] or {}).get("column", 1), d["code"] or "invalid-syntax", d["message"]) for d in found]
        # the lines ruff's own fix of each changes
        self.fix_rows = {f: {e["location"]["row"] for e in (d.get("fix") or {}).get("edits", [])} for f, d in zip(faults, found, strict=True)}
        self.excuse_row: dict[Fault, int | None] = {f: d.get("noqa_row") for f, d in zip(faults, found, strict=True)}
        return [f for f in faults if f.path not in self.twins]

    def check_version(self) -> str:
        return tool_version("ruff", self.call("--version"), self.spec["tool"]["ruff"])

    def enabled(self, *args: str) -> tuple[dict[str, str], str]:
        """({code: name} for the rules ruff would run under these arguments alone, what it said on stderr). Empty
        when ruff refuses them."""
        p = self.call("check", "--isolated", *args, "--show-settings", os.path.abspath(__file__))
        return ({} if p.returncode else self.rules_shown(p)), p.stderr

    @staticmethod
    def rules_shown(p: subprocess.CompletedProcess[str]) -> dict[str, str]:
        """{code: name} of the rules `--show-settings` lists."""
        m = ENABLED_RE.search(p.stdout)
        if not m:
            raise CannotRun("", f"`ruff check --show-settings` no longer lists its rules as this script reads them (exit {p.returncode})")
        return {c: n for n, c in re.findall(r"(\S+) \(([A-Z]+[0-9]+)\)", m[1])}

    def check_codes(self) -> None:
        """A code ruff dropped, or moved back to preview, would fail the run or go unasked in silence."""
        have, said = self.enabled("--select", ",".join(sorted(self.asked)))
        gone = sorted(self.asked - set(have)) if have else sorted(self.asked & set(CODE_RE.findall(said)))
        if gone:
            raise CannotRun("", f"{', '.join(gone)}: ruff {self.version} no longer has this rule, so this repo's ruff is newer than its "
                                f"set {self.lint['set']}; the cure is a new generation of the set, and until then ruff {self.spec['tool']['ruff']['read-from']}")
        if not have:
            raise CannotRun("", f"ruff refused the set's codes: {said.strip()}")

    def covered(self, selectors: list[str], where: str) -> set[str]:
        """The set's codes these selectors name, as ruff reads them: a code, a family, a rule's name or ALL."""
        if not selectors:
            return set()
        everything, _ = self.enabled("--preview", "--select", "ALL")
        rest, said = self.enabled("--preview", "--select", "ALL", "--ignore", ",".join(selectors))
        if not rest and "ALL" not in selectors and said:
            raise CannotRun("config-unreadable", f"{where}: {said.strip()}")
        return (set(everything) - set(rest)) & set(self.rules)

    def codes_on(self, config: RuffConfig) -> tuple[set[str], set[str]]:
        """(the set's codes that are on, those of them `extend-select` names)."""
        extended = self.covered(config.extend_select, f"{config.name}: extend-select")
        return (self.asked | extended) - self.dropped, extended

    def bare_args(self) -> list[str]:
        """ruff with no config, neither one above the repo nor the person's own; the Python version is `requires-python`'s."""
        target = self.requires_python()
        return ["--isolated", *(["--config", f"target-version = {toml_value(target)}"] if target else [])]

    def settings_shown(self, config: RuffConfig) -> str:
        """What `--show-settings` prints for the repo's root under its own config, or under none."""
        # the config is named as a file to read: by --config, ruff would not take `requires-python` from the pyproject.toml beside it
        args = [os.path.join(self.root, config.name)] if config.name else [*self.bare_args(), os.path.abspath(__file__)]
        p = self.call("check", "--no-force-exclude", "--show-settings", *args)
        if p.returncode:
            name = self.requires_python()
            if config.name is None and name and f"unknown variant `{name}`" in p.stderr:
                raise CannotRun("", f"pyproject.toml: `requires-python` is \"{self.python_spec()}\", and ruff {self.version or 'here'} does not know Python "
                                    f"3.{name[3:]}: take a ruff that does, or write a `ruff.toml` at the root with the newest `target-version` this one knows")
            raise CannotRun("config-unreadable", f"{config.name or 'ruff'}: {p.stderr.strip()}")
        return p.stdout

    def target(self, config: RuffConfig) -> tuple[int, int]:
        """The Python version ruff checks for at the repo's root, as ruff itself settles it: with a config, one it does not
        know in `requires-python`, too old or too new, gives way to its default in silence; with none, a newer one stops here."""
        m = TARGET_RE.search(self.settings_shown(config))
        if not m:
            raise CannotRun("", "`ruff check --show-settings` no longer names its Python version as this script reads it")
        return int(m[1]), int(m[2])

    def own_rules(self, config: RuffConfig) -> set[str]:
        """The codes the repo's own ruff runs."""
        own = ["--config", os.path.join(self.root, config.name)] if config.name else ["--isolated"]
        p = self.call("check", *own, "--no-force-exclude", "--show-settings", os.path.abspath(__file__))
        if p.returncode:
            raise CannotRun("config-unreadable", f"{config.name or 'ruff'}: {p.stderr.strip()}")
        return set(self.rules_shown(p))

    def own_unused(self, config: RuffConfig) -> str | None:
        """How to stop the repo's own ruff from calling the set's excuses unused, in a line; None where it does not look."""
        if cadence_config.LINT_ALWAYS not in self.own_rules(config):
            return None
        code = cadence_config.LINT_ALWAYS
        why = f"{code}, so its `ruff check --fix` would delete the excuses of rules it does not run itself"
        if config.name is None:
            return f"no ruff config, and ruff's defaults run {why}: write a `ruff.toml` at the root that holds `lint.ignore = [\"{code}\"]`" + (
                # below the oldest Python ruff knows, a config of its own would have it take its default instead
                " and `target-version = \"py37\"`" if self.requires_python() == "py37" else "")
        # ruff reads the old top-level `ignore` only while there is no `lint.ignore`
        keys = {k for shown, k, _ in config.ignore if shown == config.name}
        key = "ignore" if "ignore" in keys and "lint.ignore" not in keys else "lint.ignore"
        return f"{config.name}: it runs {why}: add \"{code}\" to its `{'tool.ruff.' if config.name == 'pyproject.toml' else ''}{key}`"

    def check_own_unused(self, found: list[Fault], config: RuffConfig, report: Report) -> None:
        """Refuse a repo whose own ruff calls an excuse of the set unused that is in use here. `found` is what this run
        reported: an excuse both call unused is truly stale."""
        paths = sorted({path for path, _ in self.said})
        cure = self.own_unused(config) if paths else None
        if cure is None:
            return
        here: dict[tuple[str, int], set[str]] = {}
        for f in found:
            if f.code == cadence_config.LINT_ALWAYS:
                here.setdefault((f.path, f.row), set()).update(self.unused_codes(f))
        lost = []
        # with a config, ruff finds it: named by --config, it would not take `requires-python` from the pyproject.toml beside it
        for f in self.ask(["check", *([] if config.name else self.bare_args()), "--no-fix", "--no-fix-only", "--no-cache", "--force-exclude",
                           "--output-format", "json", "--", *paths]):
            if f.code != cadence_config.LINT_ALWAYS:
                continue
            at, named = (f.path, f.row), self.unused_codes(f)
            codes = (named & set(self.rules)) - here.get(at, set())
            if not named and at not in here:   # a bare `noqa`
                codes = {"every rule"}
            if codes:
                lost.append(f"{f.path}:{f.row} ({', '.join(sorted(codes))})")
        if lost:
            report.refused.append(("own-unused", f"{some(lost)}: excused here, and unused to this repo's own ruff. {cure}"))

    def would_stop(self, tiers: list[str]) -> str | None:
        """What the repo's own ruff runs today and would not under these tiers of the set, in a line; None for nothing."""
        config = self.read_config()
        kept = {c for c, t in self.rules.items() if t in tiers} | {cadence_config.LINT_ALWAYS} | self.dropped
        if config.extend_select:
            kept |= set(self.enabled("--preview", "--select", ",".join(config.extend_select))[0])
        lost = sorted(self.own_rules(config) - kept)
        if not lost:
            return None
        cure = "name in `extend-select` those to keep"
        if config.selects:
            return f"{config.name}: its `select` runs {', '.join(lost)}, which the set would stop: {cure}"
        families = Counter(c.rstrip("0123456789") for c in lost)
        return (f"{config.name or 'no ruff config'}: with no `select`, ruff runs its defaults here, and the set would stop {len(lost)} of them "
                f"({by_code(families)}; `ruff check --isolated --show-settings` lists them): {cure}")

    def files_read(self, config: RuffConfig) -> list[str]:
        """The files of code ruff reads here; it lists the TOML files it reads beside them. A link to one of them is
        left out, as `self.twins`: the same line would be counted, and written, twice."""
        p = self.call("check", *self.check_args(config), "--show-files", ".")
        if p.returncode:
            raise CannotRun("", f"ruff check --show-files failed (exit {p.returncode}): {p.stderr.strip()}")
        files = {os.path.relpath(line, self.root) for line in p.stdout.splitlines() if line and not line.endswith((".toml", ".md"))}
        for f in sorted(files):
            refuse_unnameable(os.path.join(self.root, f), f)
        top = os.path.realpath(self.root)
        self.twins = {f for f in files if os.path.islink(os.path.join(self.root, f))
                      and os.path.relpath(os.path.realpath(os.path.join(self.root, f)), top) in files}
        return sorted(files - self.twins)

    def check_ignored(self, files: list[str], config: RuffConfig, report: Report) -> None:
        """Refuse a tracked file only an ignore file keeps from ruff: with those not read, ruff finds it."""
        tracked = git_files(self.root, "--", "*.py", "*.pyi")
        unread = [f for f in tracked if f not in {*files, *self.twins} and os.path.isfile(os.path.join(self.root, f))]
        if self.outside_skip(unread):
            args = self.check_args(config, self.untracked_configs())
            p = self.call("check", *args, "--no-respect-gitignore", "--show-files", ".")
            if p.returncode:
                raise CannotRun("", f"ruff check --show-files failed (exit {p.returncode}): {p.stderr.strip()}")
            found = {os.path.relpath(line, self.root) for line in p.stdout.splitlines()}
            report.refused += [("ignored", f"{f}: git tracks it, and an ignore file hides it from ruff") for f in unread if f in found]

    def untracked_configs(self) -> list[str]:
        """A glob for each folder git tracks nothing in and a ruff config lies in, as in an ignored `env/`. Its config is
        not the repo's, and one this ruff cannot read would stop the run (TD-383)."""
        folders = [f for f in git_files(self.root, "-o", "--directory") if f.endswith("/")]
        held = [f.rstrip("/") for f in folders
                if any(name in files for _, _, files in os.walk(os.path.join(self.root, f)) for name in CONFIG_NAMES)]
        # `./` holds a glob to the root: without it `env` is a folder of that name at any depth
        return ["./" + re.sub(r"[*?\[{}]", r"[\g<0>]", f.replace("\\", "\\\\")) for f in held]

    def has_code(self) -> bool:
        """Whether there is anything to run ruff for: a Python file, or a config, which can name files of other names."""
        return bool(git_files(self.root, "-co", "--exclude-standard", "--", "*.py", "*.pyi")) or self.read_config().name is not None

    def outside_skip(self, paths: list[str]) -> list[str]:
        """Those of these files `skip` does not cover, by ruff's own reading of its globs."""
        if not paths or not self.lint["skip"]:
            return paths
        p = self.call("check", "--isolated", "--no-respect-gitignore", "--config", "exclude = []", "--config",
                      f"extend-exclude = {toml_value(self.lint['skip'])}", "--force-exclude", "--show-files", "--", *paths)
        if p.returncode:
            raise CannotRun("", f"ruff could not read `[lint] skip`: {p.stderr.strip()}")
        kept = {os.path.relpath(line, self.root) for line in p.stdout.splitlines() if line}
        return [f for f in paths if f in kept]

    # -- its excuses

    def scan(self, files: Iterable[str]) -> set[str]:
        """Read these files' excuses into `self.excuses` and `self.wide`. The files Python cannot read are returned."""
        self.excuses, self.wide, self.wide_at, self.wide_quotes, self.said = {}, Counter(), {}, [], {}
        unread = set()
        for path in files:
            try:
                with open(os.path.join(self.root, path), "rb") as f:
                    text, _ = read_source(f.read())
                for row, before, comment in comments(text) if HAS_EXCUSE_RE.search(text) else ():
                    self.scan_comment(path, row, before, comment)
            except (OSError, ValueError, SyntaxError):
                unread.add(path)
        return unread

    def scan_comment(self, path: str, row: int, before: str, comment: str) -> None:
        self.said[path, row] = before, comment
        for m in wide_in_force(before, comment):
            if m["form"] == "enable":
                continue
            form = f"# ruff: {m['form']}" if m["form"] else "# " + re.sub(r"\s*:\s*", ": ", m["noqa"].lower())
            for code in filter(None, map(self.code_of, listed(m))) if m["form"] else listed(m) or [""]:
                self.wide[form, code] += 1
                self.wide_at.setdefault((form, code), []).append(f"{path}:{row}")
                if quoted(comment, m.start()):
                    self.wide_quotes.append(WideQuote((form, code), path, row, comment))
        excuse = Excuse.read(before, comment)
        if excuse.named or excuse.marked:
            self.excuses[path, row] = excuse

    @cached_property
    def names(self) -> dict[str, str]:
        """{a rule's name: its code} where the repo's config turns `preview` on, with which ruff obeys a name in brackets as it does a
        code (tried on 0.16.3: to the letter, never in a `noqa`); {} where it is off, as ruff then obeys none."""
        config = self.read_config()
        if config.name is None:
            return {}
        m = PREVIEW_RE.search(self.settings_shown(config))
        if not m:
            raise CannotRun("", "`ruff check --show-settings` no longer says whether `preview` is on as this script reads it")
        if m[1] == "disabled":
            return {}
        p = self.call("rule", "--all", "--output-format", "json")
        try:
            return {r["name"]: r["code"] for r in json.loads(p.stdout)}
        except (ValueError, KeyError, TypeError):
            raise CannotRun("", f"`ruff rule --all` no longer lists its rules as this script reads them (exit {p.returncode}): {p.stderr.strip()}") from None

    def code_of(self, item: str) -> str | None:
        """The code that ruff takes this item of a list in brackets for; None for one that names no rule."""
        return item if CODES_RE.fullmatch(item) else self.names.get(item)

    def unused_codes(self, f: Fault) -> set[str]:
        """The codes a RUF100 calls unused, however the excuse writes them."""
        return {c for items in unused_kinds(f.message).values() for c in map(self.code_of, items) if c}

    def wide_start(self, f: Fault) -> int | None:
        """Where in its line's comment the excuse this RUF100 reports opens, if it excuses more than its line."""
        before, comment = self.said.get((f.path, f.row), ("", ""))
        start = f.col - 1 - len(before)
        return start if start >= 0 and WIDE_RE.match(comment[start:]) else None

    def note_wide(self, f: Fault, start: int, gone: set[str]) -> None:
        """Keep the codes to take out of a stale excuse of more than its line, and out of the `enable` that ends it, which
        ruff's own fix names: the two pair only while they list the same codes."""
        self.wide_stale.setdefault((f.path, f.row), []).append((start, gone))
        for row in self.fix_rows[f] - {f.row}:
            m = WIDE_RE.match(self.said.get((f.path, row), ("", ""))[1])
            if m and m["form"] == "enable":
                self.wide_stale.setdefault((f.path, row), []).append((0, gone))

    def narrow_wide(self, at: tuple[str, int], comment: str) -> str:
        """The comment of this line less what is stale in its excuses of more than the line."""
        for start, gone in sorted(self.wide_stale.get(at, []), key=lambda w: w[0], reverse=True):
            was, comment = comment, narrowed(comment, start, gone)
            if comment == was:
                raise CannotRun("", f"{at[0]}:{at[1]}: `{was[start:]}` excuses more than its line, and is stale for "
                                    f"{', '.join(sorted(gone)) or 'a code it names twice'}: take that out of the comment by hand")
        return comment

    def judge(self, found: list[Fault], on: set[str], all_stale: bool) -> tuple[list[Fault], dict[tuple[str, int], set[str]]]:
        """(the faults that count, the codes to take out of each stale excuse of a line), `self.wide_stale` for those of
        more than a line, `self.idle_bare`, and `self.record`. ruff reports an excuse for a code it was not asked for there as *non-enabled*:
        stale where the baseline wrote it, else its author's."""
        faults, stale, off = [], {}, {}
        self.wide_stale, self.idle_bare = {}, set()
        for f in found:
            if f.code != cadence_config.LINT_ALWAYS:
                faults.append(f)
                continue
            wide = self.wide_start(f)
            excuse = self.excuses.get((f.path, f.row)) if wide is None else None
            marked = excuse.marked if excuse else []
            m, kinds = KINDS_RE.search(f.message), unused_kinds(f.message)
            idle = [c for c in kinds.pop("non-enabled", []) if c in marked]
            if m and not kinds and not idle or not all_stale and not marked:
                continue
            twice = set(kinds.get("duplicated", []))   # a rewrite writes each code once
            gone = {c for codes in kinds.values() for c in codes} - twice | set(idle)
            if wide is None:
                stale[f.path, f.row], off[f.path, f.row] = gone, set(idle)
                if excuse and excuse.blanket:
                    self.idle_bare.add((f.path, f.row))
            else:
                self.note_wide(f, wide, gone)
            said = [f"{k}: {', '.join(f'`{c}`' for c in v)}" for k, v in [*kinds.items(), ("recorded, and not on here", idle)] if v]
            faults.append(Fault(f.path, f.row, f.col, f.code, f"{f.message[:m.start()]}({'; '.join(said)})" if m else f.message))
        self.held = []
        for at, excuse in self.excuses.items():
            # RUF100 in a `noqa` would hide the day the marker beside it goes stale
            void = {c for c in excuse.marked if c not in on or c not in excuse.codes or c in NOT_RECORDED}
            void |= {cadence_config.LINT_ALWAYS} & set(excuse.codes) if excuse.marked else set()
            new = sorted(void - stale.get(at, set()))
            if new:
                faults.append(Fault(*at, len(excuse.before) + 1, cadence_config.LINT_ALWAYS,
                                    f"A recorded excuse that holds nothing (its `noqa` does not list it, or it is not on here: {', '.join(f'`{c}`' for c in new)})"))
                stale.setdefault(at, set()).update(new)
            self.held += [Fault(*at, 1, c, "recorded") for c in sorted(set(excuse.marked) - void - off.get(at, set()))]
        self.record = Counter(f.code for f in self.held)
        return faults, stale

    # -- the measure

    def tier_of(self, code: str) -> str | None:
        """The tier a fault counts in; None for a rule only the repo asks for."""
        return {"unformatted": "format", "invalid-syntax": "bug"}.get(code) or self.rules.get(code)

    def typed_share(self, files: list[str]) -> tuple[int, int, list[str]]:
        """(the functions of these files with every hint, all of them, the files Python cannot parse). Exempt paths and
        `@overload` stubs are left out. ruff judges the hints; at a limit of 0 its C901 reports every function there is,
        so a file it does not name there is exempt, has none, or is one ruff cannot parse, which run() reports."""
        codes = sorted(c for c, t in self.rules.items() if t == "types")
        held = {**self.spec["setting"], "lint.mccabe.max-complexity": 0,
                "lint.per-file-ignores": {g: [*codes, "C901"] for g in self.lint["exempt"]}}
        args = [a for k, v in held.items() for a in ("--config", f"{k} = {toml_value(v)}")]
        found = self.ask(["check", "--isolated", "--no-cache", "--ignore-noqa", "--output-format", "json",
                          "--select", ",".join([*codes, "C901"]), *args, "--", *files]) if files else []
        missing: dict[str, set[int]] = {}
        for f in found:
            if f.code in (*codes, "C901"):
                missing.setdefault(f.path, set()).update([f.row] if f.code != "C901" else [])
        typed = total = 0
        unread = []
        for path, rows in sorted(missing.items()):
            try:
                with open(os.path.join(self.root, path), "rb") as fh:
                    text, _ = read_source(fh.read())
                nodes = [n for same in functions(text).values() for n in same if not is_overload(n)]
            except (ValueError, SyntaxError, RecursionError):
                unread.append(path)
                continue
            lines = split_lines(text)
            total += len(nodes)
            typed += sum(not rows & set(signature(n, lines)) for n in nodes)
        return typed, total, unread

    # -- the record, written

    def start_whole(self) -> tuple[RuffConfig, set[str], set[str], list[str]]:
        """start(), and the files ruff reads. Stops where a config or an ignore file hides some of the record."""
        report = Report()
        config, on, extended = self.start(report)
        if report.refused:
            raise CannotRun(*report.refused[0])
        files = self.files_read(config)
        self.check_ignored(files, config, report)
        if report.refused:
            raise CannotRun(*report.refused[0])
        return config, on, extended, files

    def on_record(self) -> list[Fault]:
        """The faults on record, each where its marker is. Stops at a file whose markers cannot be read, since they would
        pass for cured, and at a marker that holds nothing, which would be filed again or pass for none."""
        config, on, extended, files = self.start_whole()
        unread = self.scan(files)
        if unread:
            raise CannotRun("", f"Python {sys.version.split()[0]} cannot read {some(sorted(unread))}, so what is recorded there is not known")
        _, stale = self.judge(self.check(config) if self.excuses else [], on, self.all_stale(extended))
        idle = sorted(f"{path}:{row}" for (path, row), codes in stale.items() if codes & set(self.excuses[path, row].marked))
        if idle:
            raise CannotRun("", f"{some(idle)}: a marker here holds nothing (its fault is cured, or its rule is not on): run `lint.py --fix-stale` first")
        return self.held

    def settle(self, record: bool, then: Callable[[], None]) -> tuple[Counter[str], Counter[str]]:
        """Take the stale excuses away and, with `record`, excuse each fault there is; (the record before, and after).
        `ruff format` can move an excuse off its line, so it writes, formats what was formatted, and looks again. What
        it cannot settle it puts back as it was, and so where `then`, which runs once all is written, raises."""
        config, on, extended, files = self.start_whole()
        if record:
            self.refuse_unrecordable(files, config)
        loose = {f.path for f in self.unformatted(config)}
        if record and "format" in self.lint["tiers"] and loose:
            raise CannotRun("", f"the `format` tier is on, and the format has no record: run `ruff format` first, in a commit that does "
                                f"nothing else ({some(sorted(loose))})")
        cure = self.own_unused(config) if record else None
        kept: dict[str, bytes] = {}
        self.taken = []
        before: Counter[str] | None = None
        try:
            for _ in range(PASSES + 1):
                edits = self.plan(files, config, on, self.all_stale(extended), record)
                before = self.record if before is None else before
                if cure and (self.record or any(MARKER_RE.search(line or "") for line in edits.values())):
                    raise CannotRun("own-unused", cure)
                if not edits:
                    then()
                    return before, self.record
                touched = self.write(edits, kept)
                tidy = sorted(touched - loose)
                if tidy:
                    p = self.call("format", "--no-cache", *self.format_args(config), "--", *tidy)
                    if p.returncode:
                        raise CannotRun("", f"ruff format failed (exit {p.returncode}): {p.stderr.strip()}")
            raise CannotRun("", f"the excuses did not settle after {PASSES} passes of writing and formatting, and nothing was changed: "
                                f"{some(sorted({path for path, _ in edits}))}")
        except BaseException:
            for path, data in kept.items():
                with open(os.path.join(self.root, path), "wb") as f:
                    f.write(data)
            raise

    def refuse_unrecordable(self, files: list[str], config: RuffConfig) -> None:
        found = self.check(config)
        unreadable = sorted({f.path for f in found if f.code == "E902"})
        if unreadable:
            raise CannotRun("", f"{some(unreadable)}: ruff cannot read it, which cannot be recorded: look at its permissions, and its encoding, which is UTF-8")
        broken = sorted({f.path for f in found if f.code == "invalid-syntax"})
        if broken:
            raise CannotRun("invalid-syntax", f"{some(broken)}: a syntax error cannot be recorded")
        unread = self.scan(files)
        if unread:
            raise CannotRun("", f"Python {sys.version.split()[0]} cannot read {some(sorted(unread))}, so its excuses cannot be written")
        whole = sorted({at for (_, code), places in self.wide_at.items() if not code for at in places})
        quotes = sorted({f"{q.path}:{q.row}" for q in self.wide_quotes if not q.key[1]})
        if quotes:
            raise CannotRun("quoted-excuse", f"{some(quotes)}: the comment quotes an excuse of every rule in the file, which is read as a real one")
        if whole:
            raise CannotRun("file-excuse", f"{some(whole)}: excuses every rule in the file, so there is nothing to record: take it away first")

    def refuse_quoted(self, of_line: set[tuple[str, int]]) -> None:
        """Stop where a line to be rewritten, for its own excuse (`of_line`) or for one of more than the line, only quotes
        that excuse: the rewrite would cut the author's words."""
        opens = {at: OPENS_RE.search(self.said[at][1]) or MARKER_LIKE_RE.search(self.said[at][1]) for at in of_line if at in self.said}
        starts = [(at, m.start()) for at, m in opens.items() if m]
        starts += [(at, start) for at, wide in self.wide_stale.items() for start, _ in wide]
        places = sorted({at for at, start in starts if quoted(self.said[at][1], start)})
        if places:
            raise self.quote_refusal(places)

    @staticmethod
    def quote_refusal(places: list[tuple[str, int]]) -> CannotRun:
        return CannotRun("", f"{', '.join(f'{path}:{row}' for path, row in places)}: the comment quotes an excuse, which is read as a real one, "
                             f"and to settle it would cut the comment's words: {UNQUOTE}. Then run this again")

    def note_taken(self, stale: dict[tuple[str, int], set[str]], emptied: set[tuple[str, int]]) -> None:
        """Keep what goes from the excuses no marker counts, for update() to say; note_cut() adds what ruff did not obey.
        `emptied`: the bare ones that go whole."""
        for at, excuse in self.excuses.items():
            self.taken += [(at, c) for c in sorted(stale.get(at, set()) & set(excuse.codes) - set(excuse.marked))]
        self.taken += [(at, "a bare `noqa`") for at in sorted(emptied)]
        for at, wide in self.wide_stale.items():
            for start, gone in wide:
                m = WIDE_RE.match(self.said[at][1][start:])
                if m and m["form"] != "enable":   # it goes with its `disable`, which is counted
                    self.taken += [(at, c) for c in sorted(gone)]

    def note_cut(self, at: tuple[str, int], names: Iterable[str]) -> None:
        """Keep what goes from this line though ruff did not obey it, "" for a bare `noqa`."""
        self.taken += [(at, name or "a bare `noqa`") for name in sorted(names)]

    def settled_wide(self, at: tuple[str, int], before: str, comment: str) -> tuple[str, str]:
        """(this line's comment less what is stale in its excuses of more than the line; the whole line)."""
        comment, cut = unwoken(before, self.narrow_wide(at, comment), excused(before, comment))
        self.note_cut(at, cut)
        return comment, f"{before}{comment}" if comment else before.rstrip()

    def settled_line(self, at: tuple[str, int], before: str, comment: str, gone: set[str], wanted: set[str], on: set[str],
                     emptied: set[tuple[str, int]]) -> str:
        """The whole line, its own excuse less the codes `gone` and with those `wanted`. A bare one that is not in `emptied`
        still excuses a fault: its marker alone goes."""
        excuse = Excuse.read(before, self.settled_wide(at, before, comment)[0])
        if excuse.blanket and not wanted and at not in emptied:
            line, idle = excuse.unmarked()
            self.note_cut(at, idle)
            if line == f"{before}{comment}":   # the marker that is read is one the comment quotes
                raise self.quote_refusal([at])
            return line
        new = sorted(wanted - set(excuse.codes))
        codes = [c for c in excuse.codes if c not in gone] + new
        line, idle = excuse.rewritten(codes, [c for c in excuse.marked if c not in gone] + [c for c in new if c in on])
        self.note_cut(at, [*excuse.unsaid(codes), *idle])
        if line == f"{before}{comment}":
            raise CannotRun("", f"{at[0]}:{at[1]}: {', '.join(sorted(gone | wanted))} is reported whatever this line's excuse says")
        return line

    def plan(self, files: list[str], config: RuffConfig, on: set[str], all_stale: bool, record: bool) -> dict[tuple[str, int], str | None]:
        """The line each excuse should be on, as it should read: {(path, row): its new text, None for a line that goes}."""
        unread = self.scan(files)
        faults, stale = self.judge(self.check(config), on, all_stale)
        add: dict[tuple[str, int], set[str]] = {}
        for f in faults if record else ():
            if f.code in on - NOT_RECORDED:
                add.setdefault((f.path, self.excuse_row[f] or f.row), set()).add(f.code)
        bare = {at for at, e in self.excuses.items() if e.blanket} if record else set()
        named: dict[tuple[str, int], set[str]] = {at: set() for at in bare}
        for f in self.check(config, "--ignore-noqa", "--", *sorted({path for path, _ in bare})) if bare else ():
            at = (f.path, self.excuse_row[f] or f.row)
            if at in bare and f.code not in NOT_RECORDED:
                named[at].add(f.code)
        self.refuse_quoted({*stale, *add, *bare})
        emptied = {at for at in bare | self.idle_bare if not add.get(at) and not named.get(at)}   # each bare one that goes whole
        self.note_taken(stale, emptied)
        edits: dict[tuple[str, int], str | None] = {}
        cut_quotes: list[tuple[str, int]] = []
        texts: dict[str, tuple[list[str], dict[int, tuple[str, str]]]] = {}   # a file's lines, and its comments by row
        for at in sorted({*stale, *add, *bare, *self.wide_stale}):
            path, row = at
            if path in unread:
                continue
            if path not in texts:
                with open(os.path.join(self.root, path), "rb") as fh:
                    text, _ = read_source(fh.read())
                texts[path] = split_lines(text), {n: (before, comment) for n, before, comment in comments(text)}
            lines, said = texts[path]
            line = lines[row - 1].rstrip("\r\n")
            before, comment = said.get(row, (f"{line.rstrip()}  ", ""))
            try:
                edits[at] = self.settled_line(at, before, comment, stale.get(at, set()), add.get(at, set()) | named.get(at, set()), on, emptied) \
                    if at in {*stale, *add, *bare} else self.settled_wide(at, before, comment)[1] or None
            except QuoteCut:
                cut_quotes.append(at)
        if cut_quotes:
            raise self.quote_refusal(cut_quotes)
        return edits

    def write(self, edits: dict[tuple[str, int], str | None], kept: dict[str, bytes]) -> set[str]:
        """Put the lines in place, each file as it was in `kept`; the files."""
        paths = {path for path, _ in edits}
        for path in paths:
            with open(os.path.join(self.root, path), "rb") as f:
                data = f.read()
            kept.setdefault(path, data)
            text, encoding = read_source(data)
            lines = split_lines(text)
            for (at, row), new in edits.items():
                if at == path:
                    old = lines[row - 1]
                    lines[row - 1] = "" if new is None else new + old[len(old.rstrip("\r\n")):]
            with open(os.path.join(self.root, path), "wb") as f:
                f.write("".join(lines).encode(encoding))
        return paths

    # -- against the merge-base

    def recorded(self) -> Counter[str]:
        """The record alone: what a merge-base's files, exported on their own, held."""
        config = self.read_config()
        on, extended = self.codes_on(config)
        self.scan(self.files_read(config))
        self.judge(self.check(config) if self.excuses else [], on, self.all_stale(extended))
        return self.record

    def wide_excuses(self) -> tuple[Counter[tuple[str, str]], list[WideQuote]]:
        self.scan(self.files_read(self.read_config()))
        return self.wide, self.wide_quotes

    def unexplained(self, base: Base) -> list[tuple[str, str]]:
        """The excuses a pull request adds with no reason, as refusals. One whose line was there, excusing as much, is not asked."""
        out = []
        for path in sorted({p for p, _ in self.excuses} & set(base.came_from)):
            was: Counter[tuple[str, str]] = Counter()
            for line, bare in self.bare_excuses(base, path):
                was.update((line, c) for c in bare)
            for (at, row), excuse in self.excuses.items():
                bare = excuse.unexplained() if at == path else set()
                key = excuse.before.strip()
                fresh = {c for c in bare if not was[key, c] and not was[key, ""]}
                was.subtract((key, c) for c in bare - fresh if was[key, c])
                if fresh:
                    what = ", ".join(sorted(fresh)) if not fresh & {"", VOID} else "it names no rule"
                    out.append(("quoted-excuse", f"{path}:{row}: `{excuse.comment}` quotes an excuse, which is read as a real one") if excuse.quote()
                               else ("no-reason", f"{path}:{row}: `{excuse.comment}` gives no reason ({what})"))
        return out

    @staticmethod
    def bare_excuses(base: Base, path: str) -> list[tuple[str, set[str]]]:
        """(the text ahead of it, its codes with no reason) for each excuse of the file at the merge-base."""
        old = base.came_from[path]
        try:
            text, _ = read_source((base.read(old) if old else None) or b"")
            found = [Excuse.read(before, comment) for _, before, comment in comments(text)]
        except (ValueError, SyntaxError):
            return []   # it could not be read then, so nothing in it is an excuse that was there
        return [(e.before.strip(), e.unexplained()) for e in found if e.named]

    def changed_functions(self, base: Base) -> list[str]:
        """The functions a pull request changes whose signature still holds a recorded missing hint."""
        rows: dict[str, set[int]] = {}
        for (path, row), excuse in self.excuses.items():
            if path in base.came_from and any(c.startswith("ANN") for c in excuse.marked):
                rows.setdefault(path, set()).add(row)
        out = []
        for path in sorted(rows):
            old = base.came_from[path]
            try:
                with open(os.path.join(self.root, path), "rb") as f:
                    text, _ = read_source(f.read())
                now = functions(text)
            except (ValueError, SyntaxError, RecursionError) as e:
                raise CannotRun("", f"{path}: Python {sys.version.split()[0]} cannot parse it, so its functions cannot be compared: {e}") from None
            try:
                was = functions(read_source((base.read(old) if old else None) or b"")[0])
            except (ValueError, SyntaxError, RecursionError):
                was = {}
            lines = split_lines(text)
            for name, nodes in now.items():
                same = {ast.dump(n) for n in was.get(name, [])}
                out += [f"{path}:{n.lineno}: `{name}` is changed or new here, and its missing hints are recorded"
                        for n in nodes if rows[path] & set(signature(n, lines)) and ast.dump(n) not in same]
        return out

    # -- its config

    def load_table(self, path: str) -> dict | None:
        """A ruff config's own table; None for a pyproject.toml with no [tool.ruff]."""
        shown = os.path.relpath(path, self.root)
        try:
            table = cadence_config.load(path)
        except cadence_config.ConfigError as e:
            raise CannotRun("config-unreadable", f"{shown}: {e}") from None
        if table is None:
            raise CannotRun("config-unreadable", f"{shown}: no such file")
        if os.path.basename(path) != "pyproject.toml":
            return table
        tool = table.get("tool", {})
        ruff = tool.get("ruff") if isinstance(tool, dict) else None
        if ruff is not None and not isinstance(ruff, dict):
            raise CannotRun("config-unreadable", f"{shown}: [tool.ruff] is not a table")
        return ruff

    def python_spec(self) -> str | None:
        """The root pyproject.toml's `requires-python`, as written."""
        path = os.path.join(self.root, "pyproject.toml")
        try:
            project = (cadence_config.load(path) or {}).get("project", {})
        except cadence_config.ConfigError as e:
            raise CannotRun("config-unreadable", f"pyproject.toml: {e}") from None
        spec = project.get("requires-python") if isinstance(project, dict) else None
        return spec if isinstance(spec, str) else None

    def requires_python(self) -> str | None:
        """ruff's name for the oldest Python that `requires-python` names as a lower bound, 3.7 at the least, which is the
        oldest ruff knows; None where it names none. As in ruff, the lowest of several counts, and a bare `>=3` names none.
        It may be newer than ruff knows, and with a root config ruff may take another: target() says which."""
        bounds = re.findall(r"(?:>=?|~=|==)\s*(\d+)\.(\d+)", self.python_spec() or "")
        oldest = min(((int(major), int(minor)) for major, minor in bounds), default=(4, 0))
        return f"py3{max(oldest, (3, 7))[1]}" if oldest < (4, 0) else None

    def read_config(self) -> RuffConfig:
        """The config at the repo's root, as ruff would settle it: a file's own keys over those of the one it extends."""
        out = RuffConfig()
        for name in CONFIG_NAMES:
            path = os.path.join(self.root, name)
            if os.path.lexists(path) and self.load_table(path) is not None:
                out.name = name
                break
        if out.name is None:
            return out
        for shown, table in self.extend_chain(os.path.join(self.root, out.name)):
            self.add_layer(out, shown, table)
            left = {k: v for k, v in table.items() if k not in SETTLED and k != "lint"}
            left["lint"] = {k: v for k, v in table.get("lint", {}).items() if k not in SETTLED}
            if left != {"lint": {}}:
                out.rest.append(left)
        return out

    def extend_chain(self, path: str) -> list[tuple[str, dict]]:
        """(the file as shown, its table), the furthest file first."""
        chain: list[tuple[str, dict]] = []
        seen = set()
        while True:
            shown = os.path.relpath(path, self.root)
            if os.path.realpath(path) in seen:
                raise CannotRun("config-unreadable", f"{shown}: `extend` comes back to it")
            seen.add(os.path.realpath(path))
            table = self.load_table(path)
            if table is None:
                raise CannotRun("config-unreadable", f"{shown}: it is extended and has no [tool.ruff]")
            chain.insert(0, (shown, table))
            up = table.get("extend")
            if up is None:
                return chain
            if not isinstance(up, str) or "$" in up:
                raise CannotRun("config-unreadable", f"{shown}: `extend = {up!r}` cannot be followed: name the file by its path")
            path = os.path.join(os.path.dirname(path), os.path.expanduser(up))

    def add_layer(self, out: RuffConfig, shown: str, table: dict) -> None:
        lint = table.get("lint", {})
        if not isinstance(lint, dict):
            raise CannotRun("config-unreadable", f"{shown}: `lint` is not a table")
        forms = (("", table), ("lint.", lint))   # ruff reads the old top-level form and [lint] alike

        def codes(key: str) -> list[tuple[str, list[str]]]:
            found = [(pre + key, src[key]) for pre, src in forms if key in src]
            for name, v in found:
                if not is_codes(v):
                    raise CannotRun("config-unreadable", f"{shown}: `{name}` is not a list of codes")
            return found

        def globs(key: str) -> list[tuple[str, str, str, list[str]]]:
            found = [(pre + key, src[key]) for pre, src in forms if key in src]
            for name, v in found:
                if not isinstance(v, dict) or not all(is_codes(c) for c in v.values()):
                    raise CannotRun("config-unreadable", f"{shown}: `{name}` is not a table of globs and their codes")
            return [(shown, name, g, c) for name, v in found for g, c in v.items()]

        if codes("select"):   # a file's own `select` starts afresh: what it extends no longer adds to it
            out.selects, out.extend_select, out.ignore = True, [], []
        out.extend_select += [c for _, v in codes("extend-select") for c in v]
        out.ignore += [(shown, name, v) for key in ("ignore", "extend-ignore") for name, v in codes(key)]
        own = globs("per-file-ignores")
        if own:
            out.per_file = [e for e in out.per_file if e[1].endswith("extend-per-file-ignores")]
        out.per_file += own + globs("extend-per-file-ignores")

    def check_ignores(self, config: RuffConfig, on: set[str], report: Report) -> None:
        for shown, key, glob, selectors in config.per_file:
            hidden = sorted(self.covered(selectors, f"{shown}: {key}") & on)
            if hidden:
                said = "" if not self.measuring else "; not counted, since ruff cannot be told to pass over it" if "extend-" in key else "; counted here"
                report.refused.append(("per-file-ignore", f"{shown}{self.line_of(shown, glob)}: `{key}` turns off {some(hidden)} in {glob}{said}"))
        for shown, key, selectors in config.ignore:
            hidden = sorted((self.covered(selectors, f"{shown}: {key}") & on) - {cadence_config.LINT_ALWAYS})   # own_unused() asks for that one
            if hidden:
                report.notes.append(f"warning: {shown}: `{key}` names {some(hidden)}, which the set still checks, so an editor and this "
                                    "check disagree: drop it in [lint.drop] with a reason, or take it out there")

    def line_of(self, shown: str, glob: str) -> str:
        """`:<line>` of a glob in a config, where it is written there as it reads."""
        with open(os.path.join(self.root, shown), encoding="utf-8") as f:
            return next((f":{n}" for n, line in enumerate(f, 1) if f'"{glob}"' in line or f"'{glob}'" in line), "")

    def check_one_config(self, config: RuffConfig, report: Report) -> None:
        tracked = git_files(self.root, "--", *(f":(glob)**/{n}" for n in CONFIG_NAMES))
        others = [f for f in tracked if f != config.name and os.path.isfile(os.path.join(self.root, f))]
        for f in self.outside_skip(others):
            if self.load_table(os.path.join(self.root, f)) is not None:
                read = "ruff obeys it there, over the root's" if os.path.dirname(f) else f"ruff reads {config.name} and not this one"
                report.refused.append(("second-config", f"{f}: a second ruff config ({read})"))


def is_codes(v: object) -> bool:
    return isinstance(v, list) and all(isinstance(c, str) for c in v)


# ---- basedpyright ------------------------------------------------------------------------------------------
# The type checker (TD-333), run where `[lint] type-checker` is on. As with ruff, all that is its own is in this part.

CHECKER_CONFIG = "pyrightconfig.json"    # what --baseline writes where the repo has no config for it
NOT_FOUND = ("reportMissingImports", "reportMissingModuleSource")   # an import it does not find, which is never recorded
NO_RULE = "no-rule"                      # its name here for an error that has none
QUIET = (False, "none", "hint")          # the levels at which a rule reports nothing
ENOUGH_TYPED = 80                        # the percentage of functions with every hint from which it is recommended
AUTO_EXCLUDED = ["**/node_modules", "**/__pycache__", "**/.*", "**/__editable__.*"]   # by the checker, whatever the config says
OWN_INTERPRETER = ("pythonPath", "venv", "venvPath")   # the config's keys that name one
# An excuse as the checker reads one, in quotes or backticks too. A list with any other character in it, such as `[<rule>]`, voids the
# whole excuse; a `:` is allowed in the first form's alone (`[ty:some-rule]`). Every printable character was tried on basedpyright 1.40.3.
TYPE_IGNORE_RE = re.compile(r"#\s*type:\s*ignore(?:\s*\[[\sA-Za-z0-9_,:-]*\]|(?=\s|$)(?!\s*\[))")
PYRIGHT_IGNORE_RE = re.compile(r"#\s*pyright:\s*ignore\s*\[(?P<rules>[\sA-Za-z0-9_,-]*)\]")
PYRIGHT_SETS_RE = re.compile(r"^#\s*pyright:\s*(?!\s|ignore\b)(?P<what>.*)")

Entries = dict[str, list[dict]]          # the record: {path: its errors, each a rule and a range with no line}


def read_types(root: str, data: bytes | None = None) -> Entries:
    """The type checker's record, from the repo's file or from its text; empty where there is none."""
    try:
        if data is None:
            with open(os.path.join(root, TYPES_RECORD), "rb") as f:
                data = f.read()
        files = json.loads(data)["files"]
        return {os.path.normpath(path): [dict(e) for e in errors] for path, errors in files.items() if errors}
    except FileNotFoundError:
        return {}
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as e:
        raise CannotRun("", f"{TYPES_RECORD} cannot be read ({e!r}): it is a tool's file; take the base branch's, run the `lint.py "
                            "--fix-renames` or `--baseline` this branch had, if any, then `lint.py --fix-stale`") from None


def types_text(entries: Entries) -> str:
    return json.dumps({"files": {f"./{path}": errors for path, errors in sorted(entries.items()) if errors}}, indent=4) + "\n"


def write_types(root: str, entries: Entries) -> None:
    """Put the record in place; with nothing to record there is no file."""
    path = os.path.join(root, TYPES_RECORD)
    if any(entries.values()):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(types_text(entries))
    elif os.path.lexists(path):
        os.unlink(path)


def rules_of(entries: Entries) -> Counter[str]:
    return Counter(e.get("code") or NO_RULE for errors in entries.values() for e in errors)


def types_on_record(root: str) -> list[Fault]:
    """The type errors on record, read from it alone, so with no lines."""
    return [Fault(path, 1, e.get("range", {}).get("startColumn", 0) + 1, e.get("code") or NO_RULE, "recorded")
            for path, errors in sorted(read_types(root).items()) for e in errors]


def checker_config(read: Callable[[str], bytes | None]) -> tuple[str, dict] | None:
    """(the repo's config for the checker as shown, its table), as the checker finds it; None where there is none. `read`
    gives a file of the root, or None."""
    raw = read(CHECKER_CONFIG)
    if raw is not None:
        try:
            table = json.loads(raw)
        except ValueError as e:
            raise CannotRun("checker-config", f"{CHECKER_CONFIG}: it is not plain JSON, which has no comments and no trailing comma: {e}") from None
        if not isinstance(table, dict):
            raise CannotRun("checker-config", f"{CHECKER_CONFIG}: it is not a table of settings")
        return CHECKER_CONFIG, table
    raw = read("pyproject.toml")
    try:
        tool = tomllib.loads((raw or b"").decode()).get("tool", {})
    except ValueError as e:
        raise CannotRun("checker-config", f"pyproject.toml: {e}") from None
    held = [name for name in ("basedpyright", "pyright") if isinstance(tool, dict) and name in tool]
    if not held:
        return None
    if len(held) > 1:
        raise CannotRun("checker-config", "pyproject.toml: it has both [tool.basedpyright] and [tool.pyright], and the checker then reads neither: keep one")
    if not isinstance(tool[held[0]], dict):
        raise CannotRun("checker-config", f"pyproject.toml: [tool.{held[0]}] is not a table")
    return f"pyproject.toml [tool.{held[0]}]", tool[held[0]]


def excluded(path: str, globs: list[str]) -> bool:
    """Whether the checker's `exclude` covers this file, as it reads a glob: from the root, `*` within one folder, `**` over any."""
    for glob in globs:
        parts = [p for p in glob.split("/") if p not in ("", ".")]
        pattern = "".join("(?:/[^/]+)*?" if p == "**" else "/" + re.escape(p).replace(r"\*", "[^/]*").replace(r"\?", "[^/]") for p in parts)
        if re.match(f"{pattern}(?:/|$)", f"/{path}"):
            return True
    return False


def unchecked_uses(text: str) -> int:
    """How often a file uses `no_type_check`, under any name it is imported by: over a function, it hides every error in it."""
    if "no_type_check" not in text:
        return 0
    # its tokens and not its tree, which this Python cannot build of a newer one's syntax
    read = [t for t in tokens(text) if t.type not in (tokenize.COMMENT, tokenize.NL)]
    names, used, imports = {"no_type_check"}, Counter[str](), False
    for before, t, after in zip(read, read[1:], read[2:], strict=False):
        if t.string in ("from", "import") and before.string != "yield":
            imports = True
        elif t.type == tokenize.NEWLINE or t.string == ";":
            imports = False
        elif t.string == "no_type_check" and imports and after.string == "as":
            names.add(read[read.index(after) + 1].string)
        elif t.type == tokenize.NAME and not imports and (t.string == "no_type_check" or before.string != "." and after.string != "="):
            used[t.string] += 1   # another module's `.q`, or an argument `q=`, is not the name it was imported by
    return sum(used[name] for name in names)


@dataclass(frozen=True)
class TypeExcuse:
    """An excuse of a line for the type checker that a pull request may not add."""
    row: int
    before: str                 # the line's text ahead of the comment
    comment: str
    rule: str                   # the rule it excuses with no reason, "" for a `type: ignore`
    quote: bool                 # whether the comment only quotes it, though the checker obeys it


def type_excuses(text: str, path: str = "") -> tuple[list[TypeExcuse], Counter[tuple[str, str]], list[WideQuote]]:
    """A file's excuses for the type checker: (those of a line, how often each form over the whole file, or a whole function,
    quiets it, by form and rule, and those of the whole file that a comment only quotes)."""
    of_line: list[TypeExcuse] = []
    quotes: list[WideQuote] = []
    whole: Counter[tuple[str, str]] = Counter({("@no_type_check", ""): unchecked_uses(text)})
    lines = split_lines(text)
    for row, before, comment in comments(text) if re.search(r"(?:type|pyright):", text) else ():
        alone = not before.strip()
        blanket = [quoted(comment, m.start()) for m in TYPE_IGNORE_RE.finditer(comment)]
        if blanket:
            # ahead of the file's first statement it covers all of the file
            if alone and all(not line.strip() or line.lstrip().startswith("#") for line in lines[:row - 1]):
                whole["# type: ignore", ""] += 1
                if all(blanket):
                    quotes.append(WideQuote(("# type: ignore", ""), path, row, comment))
            else:
                of_line.append(TypeExcuse(row, before.strip(), comment, "", all(blanket)))
        for m in PYRIGHT_IGNORE_RE.finditer(comment):
            after = MARKER_LIKE_RE.sub("", NOQA_RE.sub("", comment[m.end():]))
            if not re.search(r"\w", after):
                quote = quoted(comment, m.start())
                of_line += [TypeExcuse(row, before.strip(), comment, rule.strip(), quote) for rule in m["rules"].split(",") if rule.strip()]
        sets = PYRIGHT_SETS_RE.search(comment) if alone else None
        for part in sets["what"].split(",") if sets else ():
            rule, given, level = (p.strip() for p in part.partition("="))
            if rule and (level not in ("true", "error") if given else rule != "strict"):
                whole["# pyright:", rule] += 1
    return of_line, whole, quotes


@dataclass
class Checked:
    """One run of the type checker."""
    faults: list[Fault]                  # what it reports beyond the record it was given, but for `lost`
    lost: dict[str, list[str]]           # each module it did not find, and where it is imported
    left: Entries                        # the record as the run left it, less the files it did not read
    unread: int                          # how many of the files its config leaves out


class Basedpyright:
    def __init__(self, ruff: Ruff, trusted: bool = True) -> None:
        self.ruff, self.root = ruff, os.path.realpath(ruff.root)
        self.spec = ruff.spec["tool"][cadence_config.CHECKER]
        self.trusted = trusted           # whether the repo's own `.venv` may be run
        self.version = ""

    def paths(self) -> list[str]:
        """The files it is given by name, once ruff has run: those of Python that ruff read."""
        return [f for f in self.ruff.files if f.endswith((".py", ".pyi"))]

    def check_version(self) -> str:
        self.version = tool_version(cadence_config.CHECKER, self.call("--version"), self.spec)
        return self.version

    def call(self, *args: str) -> subprocess.CompletedProcess[str]:
        exe = shutil.which(cadence_config.CHECKER)
        if exe is None:
            raise CannotRun("tool-missing", f"{cadence_config.CHECKER} is not installed, or not on PATH: {self.spec['install']}")
        try:
            return subprocess.run([exe, *args], cwd=self.root, capture_output=True, text=True, encoding="utf-8", errors="replace",
                                  stdin=subprocess.DEVNULL, check=False)
        except OSError as e:
            raise CannotRun("tool-missing", f"{exe} cannot be run: {e.strerror or e}") from None

    # -- its config

    def read_config(self) -> tuple[str, dict] | None:
        def read(name: str) -> bytes | None:
            try:
                with open(os.path.join(self.root, name), "rb") as f:
                    return f.read()
            except FileNotFoundError:
                return None
            except OSError as e:
                raise CannotRun("checker-config", f"{name}: {e.strerror or e}") from None
        return checker_config(read)

    def interpreter(self) -> str:
        """The Python whose packages it reads, as it finds one: the root `.venv`'s, else the one on PATH."""
        own = os.path.join(self.root, ".venv", "bin", "python")
        if self.trusted and os.path.exists(own):
            return own
        return shutil.which("python3") or shutil.which("python") or sys.executable

    def python_version(self) -> str:
        """The `X.Y` of that Python."""
        exe = self.interpreter()
        try:
            p = subprocess.run([exe, "-I", "-c", "import sys; print('%d.%d' % sys.version_info[:2])"], capture_output=True, text=True,
                               stdin=subprocess.DEVNULL, check=False)
        except OSError as e:
            raise CannotRun("", f"{exe} cannot be run: {e.strerror or e}") from None
        if p.returncode or not re.fullmatch(r"\d+\.\d+", p.stdout.strip()):
            raise CannotRun("", f"{exe} did not say its version (exit {p.returncode}): {(p.stderr or p.stdout).strip()}")
        return p.stdout.strip()

    def oldest(self) -> str | None:
        """The oldest Python of `requires-python`, as the checker writes one."""
        name = self.ruff.requires_python()
        return f"3.{name[3:]}" if name else None

    def given_python(self, table: dict) -> str | None:
        """The version it is given; None where its config names one, or nothing does."""
        return None if "pythonVersion" in table else self.oldest()

    def fresh_config(self) -> dict:
        """What --baseline writes where the repo has no config."""
        return {**self.spec["config"], **({} if self.oldest() else {"pythonVersion": self.python_version()})}

    def lacks(self, shown: str, table: dict) -> list[str]:
        """What keeps the repo's config from being one to judge by, a line each."""
        def line(key: str, value: object) -> str:
            return f"`\"{key}\": {json.dumps(value)}`" if shown == CHECKER_CONFIG else f"`{key} = {json.dumps(value)}`"
        never = {"extends": "`extends` names another file, whose settings `lint.py` does not compare: move them here",
                 "baselineFile": f"take `baselineFile` out: the checker then excuses what that file holds, and not what {TYPES_RECORD} does"}
        out = [f"{shown}: {why}" for key, why in never.items() if key in table]
        for key, value in self.spec["config"].items():
            if key == "typeCheckingMode":   # a level it does not know is named by the checker itself
                if table.get(key) in (None, "off"):
                    out.append(f"{shown}: add {line(key, value)}, or a stricter level")
            elif table.get(key) not in ("error", True):
                out.append(f"{shown}: add {line(key, value)}")
        if "pythonVersion" not in table and not self.oldest():
            out.append(f"{shown}: add {line('pythonVersion', self.python_version())}, or the oldest Python this repo runs on: with neither that nor "
                       "`requires-python` in pyproject.toml, two machines would judge the code differently")
        places = table.get("executionEnvironments", [])
        for n, part in enumerate([table, *(p for p in (places if isinstance(places, list) else []) if isinstance(p, dict))]):
            at = f" in entry {n} of `executionEnvironments`" if n else ""
            if part.get("reportMissingImports", True) in QUIET:
                out.append(f"{shown}: take `reportMissingImports` out{at}: with it off, a run with nothing installed finds no error and passes")
            out += [f"{shown}: take `{key}` out{at}, which turns it down there" for key in self.spec["config"]
                    if n and key != "typeCheckingMode" and part.get(key, "error") not in ("error", True)]
        return out

    # -- running it

    def config_args(self, table: dict) -> list[str]:
        out = ["--threads", str(min(4, os.cpu_count() or 1))]
        python = self.given_python(table)
        if python:
            out += ["--pythonversion", python]
        if "pythonPlatform" not in table:
            out += ["--pythonplatform", "Linux"]
        if not self.trusted or not any(k in table for k in OWN_INTERPRETER):
            out += ["--pythonpath", self.interpreter()]
        return out

    def command(self) -> list[str]:
        """What a run passes to it, less what shapes its output; the record is left as it is."""
        config = self.read_config()
        return [cadence_config.CHECKER, "--baselinefile", TYPES_RECORD, "--baselinemode=lock", *self.config_args(config[1] if config else {}), *self.paths()]

    def run(self, paths: list[str], entries: Entries, table: dict | None, write: bool = False) -> Checked:
        """Check these files against a copy of this record; `write`: and put every error in it. With no `table`, under what
        --baseline would write, held outside the repo."""
        here = set(paths)
        with tempfile.TemporaryDirectory(prefix="lint-types-") as tmp:
            copy = os.path.join(tmp, "types.json")
            with open(copy, "w", encoding="utf-8") as f:
                # an import that is not found was never recorded by --baseline
                f.write(types_text({p: [e for e in errors if e.get("code") not in NOT_FOUND] for p, errors in entries.items() if p in here}))
            args = ["--outputjson", "--baselinefile", copy, "--writebaseline" if write else "--baselinemode=auto"]
            if table is None:
                table = self.fresh_config()
                with open(os.path.join(tmp, CHECKER_CONFIG), "w", encoding="utf-8") as f:
                    # imports are looked for beside the config, unless it says where
                    json.dump({**table, "executionEnvironments": [{"root": self.root, "extraPaths": [self.root, os.path.join(self.root, "src")]}]}, f)
                args += ["-p", os.path.join(tmp, CHECKER_CONFIG)]
            p = self.call(*args, *self.config_args(table), *paths)
            globs = [*AUTO_EXCLUDED, *(g for g in table.get("exclude", []) if isinstance(g, str))]
            out = {path for path in paths if excluded(path, globs)}
            # with every file left out, a run in threads prints nothing at all
            found, read = ([], 0) if out == here and p.returncode == 0 and not (p.stdout + p.stderr).strip() else self.answer(p)
            left = read_types(tmp, Path(copy).read_bytes())
        lost: dict[str, list[str]] = {}
        for f in found:
            if f.code in NOT_FOUND:
                m = re.search(r'"([^"]+)"', f.message)
                lost.setdefault(m[1] if m else f.message, []).append(f"{f.path}:{f.row}")
        unread = len(paths) - read
        if len(out) != unread:   # this reading of the globs is not the checker's: leave those files' errors as they are
            out = set()
        return Checked([f for f in found if f.code not in NOT_FOUND], lost, {path: e for path, e in left.items() if path not in out}, unread)

    def answer(self, p: subprocess.CompletedProcess[str]) -> tuple[list[Fault], int]:
        """(its errors, warnings and notes, how many files it read). Its exit code says nothing here: it is 0 for a config it cannot
        read, which it names on stderr alone and then goes on without."""
        said = "\n".join(dict.fromkeys(line for line in p.stderr.splitlines() if line.strip()))
        if said:
            raise CannotRun("checker-config", f"{cadence_config.CHECKER} did not check this as it was asked to: {said[:1500]}")
        start = re.search(r"^\{$", p.stdout, re.M)   # a line about the record can come before it
        try:
            answer = json.loads(p.stdout[start.start():] if start else "")
            faults = []
            for d in answer["generalDiagnostics"]:
                at = d.get("range", {}).get("start", {"line": 0, "character": 0})
                faults.append(Fault(os.path.relpath(d["file"], self.root), at["line"] + 1, at["character"] + 1, d.get("rule") or NO_RULE,
                                    re.sub(r"\s*\n\s*", "; ", d["message"].strip())))
            return faults, answer["summary"]["filesAnalyzed"]
        except (ValueError, KeyError, TypeError) as e:
            raise CannotRun("", f"{cadence_config.CHECKER} failed (exit {p.returncode}), and its answer cannot be read ({e!r}): {p.stdout.strip()[:500]}") from None

    def not_found(self, lost: dict[str, list[str]], table: dict) -> str:
        named = [k for k in OWN_INTERPRETER if k in table]
        reads = f"the interpreter that {named[0]} of its config names" if named else f"the interpreter the checker reads ({self.interpreter()})"
        return f"{reads} does not have {some([f'{module} ({at[0]})' for module, at in sorted(lost.items())])}"

    def settled(self, config: tuple[str, dict]) -> dict:
        """This config's table, one to judge by."""
        wrong = self.lacks(*config)
        if wrong:
            raise CannotRun("checker-config", "\n".join(wrong))
        return config[1]

    def check(self, base: Base | None, report: Report) -> None:
        """The run of the gate."""
        entries = read_types(self.root)
        config = self.read_config()
        wrong = self.lacks(*config) if config else [f"there is no config for the type checker: `lint.py --baseline` writes {CHECKER_CONFIG}"]
        if not config or wrong:
            report.refused += [("checker-config", line) for line in wrong]
            return
        table = config[1]
        ran = self.run(self.paths(), entries, table)
        if ran.unread:
            report.notes.append(f"{ran.unread} file(s) the type checker did not read: its config's `exclude`, or a hidden folder, leaves them out")
        moved = {new: old for old, new in renames(base, entries).items()}
        report.refused += [("renamed", f"{new}: it was {old}, and the {len(entries[old])} type errors recorded there are not under its new name") for new, old in sorted(moved.items())]
        faults = [f for f in ran.faults if f.path not in moved]
        report.faults += faults
        if ran.lost:
            report.refused.append(("import-not-found", self.not_found(ran.lost, table)))
        elif ran.faults:
            if entries and faults:
                report.notes.append(f"whether {TYPES_RECORD} holds an error that is cured was not looked at: the checker cannot tell while a new one stands")
        elif ran.left != entries:
            gone = rules_of(entries) - rules_of(ran.left)
            report.refused.append(("types-stale", f"{TYPES_RECORD} holds errors that are cured, or in a file no longer checked: {by_code(gone)}"))

    # -- the record, written

    def settle(self, record: bool) -> str | None:
        """Record every error there is, or, without `record`, take away the cured ones; what to say of the config, where it had to
        be written. Nothing is written where it raises."""
        entries = read_types(self.root)
        path = os.path.join(self.root, CHECKER_CONFIG)
        said = None
        config = self.read_config()
        if config is None:
            if not record:
                raise CannotRun("checker-config", f"there is no config for the type checker: `lint.py --baseline` writes {CHECKER_CONFIG}")
            said, config = self.write_config()
        try:
            if not self.paths():   # with none named it would read the whole folder
                write_types(self.root, {})
            elif record or entries:
                table = self.settled(config)
                ran = self.run(self.paths(), {} if record else entries, table, write=record)
                if ran.lost:
                    raise CannotRun("import-not-found", self.not_found(ran.lost, table))
                if ran.faults and not record:
                    raise CannotRun("", f"cure the new type errors first, or run `lint.py --fix-renames` for a file that was renamed; {TYPES_RECORD} cannot be "
                                        f"made smaller while one stands: {some([f'{f.path}:{f.row} ({f.code})' for f in sorted(ran.faults)])}")
                write_types(self.root, ran.left)
        except BaseException:
            if said:
                os.unlink(path)
            raise
        return said

    def write_config(self) -> tuple[str, tuple[str, dict]]:
        """(what to say of it, the config it wrote)."""
        table = self.fresh_config()
        with open(os.path.join(self.root, CHECKER_CONFIG), "w", encoding="utf-8") as f:
            f.write(json.dumps(table, indent=2) + "\n")
        python = table.get("pythonVersion")
        said = f"wrote {CHECKER_CONFIG}, the type checker's config" + (
            f"; its `pythonVersion` is {python}, that of {self.interpreter()}: name the oldest Python this repo runs on, if that is another" if python else "")
        return said, (CHECKER_CONFIG, table)

    def located(self, paths: list[str]) -> tuple[list[Fault], list[Fault], dict[str, list[str]]]:
        """(the new errors of these files, the recorded ones, each with its line, the modules not found). The record has no lines, so those are
        read off a run with an empty one."""
        config = self.read_config()
        table = self.settled(config) if config else None
        whole = self.run(paths, {}, table)
        entries = {p: e for p, e in read_types(self.root).items() if p in set(paths)} if config else {}
        new = Counter(self.run(paths, entries, table).faults if entries else whole.faults)
        return sorted(new.elements()), sorted((Counter(whole.faults) - new).elements()), whole.lost

    def find_recorded(self) -> list[Fault]:
        """The errors on record, each with its line, which a run gives."""
        self.ruff.files = self.ruff.files_read(self.ruff.read_config())
        self.check_version()
        _, recorded, lost = self.located(self.paths())
        if lost:
            raise CannotRun("import-not-found", self.not_found(lost, (self.read_config() or ("", {}))[1]))
        if len(recorded) != len(types_on_record(self.root)):
            raise CannotRun("types-stale", f"{TYPES_RECORD} holds errors that are cured, or in a file no longer checked")
        return recorded

    # -- against the merge-base

    def excuses_added(self, base: Base) -> tuple[list[tuple[str, str]], list[str]]:
        """What a pull request adds: (its excuses that none may write, that give no reason or that a comment only quotes, as
        refusals; the comments and decorators that quiet a whole file or function)."""
        refused: list[tuple[str, str]] = []
        now: Counter[tuple[str, str]] = Counter()
        was: Counter[tuple[str, str]] = Counter()
        now_quotes: list[WideQuote] = []
        was_quotes: list[WideQuote] = []
        at: dict[tuple[str, str], list[str]] = {}
        checked = set(self.paths())
        for path, old in sorted(base.came_from.items()):
            before, whole, quotes = self.excuses_of(base.read(old) if old else None, old or "")
            was += whole
            was_quotes += quotes
            if path not in checked:
                continue
            lines, whole, quotes = self.excuses_of(Path(self.root, path).read_bytes(), path)
            now += whole
            now_quotes += quotes
            for key in +whole:
                at.setdefault(key, []).append(path)
            had = Counter((e.before, e.rule) for e in before)
            for e in lines:
                if had[e.before, e.rule]:
                    had[e.before, e.rule] -= 1
                elif e.quote:
                    refused.append(("quoted-excuse", f"{path}:{e.row}: `{e.comment}` quotes an excuse, which is read as a real one"))
                elif e.rule:
                    refused.append(("no-reason", f"{path}:{e.row}: `{e.comment}` gives no reason ({e.rule})"))
                else:
                    refused.append(("type-ignore", f"{path}:{e.row}: `{e.comment}`"))
        more, quoting = quotes_added(now - was, now_quotes, was_quotes, base.came_from)
        return refused + quoting, [f"{some(at[key])}: `{' '.join(filter(None, key))}` over the whole {'function' if key[0].startswith('@') else 'file'}, one more than the merge-base has"
                                   for key in sorted(more)]

    @staticmethod
    def excuses_of(data: bytes | None, path: str = "") -> tuple[list[TypeExcuse], Counter[tuple[str, str]], list[WideQuote]]:
        try:
            return type_excuses(read_source(data or b"")[0], path)
        except (ValueError, SyntaxError):
            return [], Counter(), []   # no Python, or none that can be read: a run names that by itself

    def config_moved(self, base: Base) -> str | None:
        """Whether the config is another than at the merge-base, in a line."""
        now = self.read_config()
        try:
            was = checker_config(base.read)
        except CannotRun as e:
            return f"the merge-base's config for the type checker cannot be read: {e.line}"
        if (now[1] if now else None) == (was[1] if was else None):
            return None
        return f"{now[0] if now else was[0] if was else CHECKER_CONFIG}: the type checker's config is not the merge-base's"


def renames(base: Base | None, entries: Entries) -> dict[str, str]:
    """{the name on record: the name now} for each file with errors on record that the pull request renames, and whose record has not
    followed. The name on record is the merge-base's, or one between, where the file was renamed again after --fix-renames."""
    moved = {old: new for new, old in base.came_from.items() if old and old != new and new not in entries} if base else {}
    out = {old: new for old, new in moved.items() if old in entries}
    between = {path for path in entries if base and path not in base.came_from and not os.path.lexists(os.path.join(base.root, path))}
    if not base or not between or len(out) == len(moved):
        return out
    was = read_types(base.root, base.read(TYPES_RECORD) or b'{"files": {}}')
    for old, new in sorted(moved.items()):   # a record between holds nothing but errors the merge-base's had
        held = [path for path in sorted(between) if all(e in was.get(old, []) for e in entries[path])]
        if old not in out and held:
            out[max(held, key=lambda path: len(entries[path]))] = new
            between -= set(out)
    return out


def fix_renames(root: str, base_name: str | None) -> int:
    lint = settings(root)
    if no_set(lint):
        return 0
    base, alone = find_base(root, base_name)
    if base is None:
        raise CannotRun("", f"{alone}, so there is no rename to follow")
    entries = read_types(root)
    done = []
    while moved := renames(base, entries):   # one at a time: a name that is taken is free once its own errors have moved on
        old, new = min(moved.items())
        entries[new] = entries.pop(old)
        done.append(f"  {old} -> {new}: {len(entries[new])} recorded type errors")
    if done:
        write_types(root, entries)
    print("\n".join([f"lint.py: {TYPES_RECORD}: {len(done)} renamed file(s) followed", *done]))
    return 0


# ---- ESLint ------------------------------------------------------------------------------------------------
# JavaScript and TypeScript (TD-334), read through the repo's own ESLint where the set has a file for them. As with ruff, all that is
# its own is in this part, and ruff need not be installed for any of it.

JS_LANGUAGES = {"javascript": (".js", ".jsx", ".mjs", ".cjs"), "typescript": (".ts", ".tsx", ".mts", ".cts")}
JS_ENDINGS = tuple(e for endings in JS_LANGUAGES.values() for e in endings)
ESLINT_CONFIGS = tuple(f"eslint.config.{e}" for e in ("js", "mjs", "cjs", "ts", "mts", "cts"))   # parity: launcher/words.py ESLINT_CONFIG_RE
# A comment that turns a rule off, or gives it other options, as ESLint reads one: in a block, or for one line after `//`.
DIRECTIVE_RE = re.compile(r"/\*\s*(?P<block>eslint(?:-disable(?:-next-line|-line)?)?)(?=\s|\*/)(?P<in_block>.*?)(?:\*/|\Z)"
                          r"|//[^\S\n]*(?P<line>eslint-disable(?:-next-line|-line)?)(?=\s|\Z)(?P<in_line>[^\n]*)", re.S)
WHY_RE = re.compile(r"\s-{2,}\s")        # what parts a comment's rules from its reason

Counts = dict[str, dict[str, int]]       # ESLint's record: {path: {rule: how many}}


def glob_class(glob: str, at: int) -> tuple[str, int]:
    """(the regex of the `[…]` that opens at `at`, where it ends)."""
    start = at + 1 + (glob[at + 1:at + 2] in ("!", "^"))
    end = glob.find("]", start + 1)       # a `]` that comes first is a letter of it
    if end < 0:
        raise ValueError("a `[` that nothing closes")
    letters = re.sub(r"([\\\[\]^&~|])", r"\\\1", glob[start:end])
    return f"[{'^' if start == at + 2 else ''}{letters}]", end + 1


def glob_stars(glob: str, at: int, out: list[str], depth: int) -> int:
    """Add the regex of the stars that open at `at`; where they end. `**` as a whole part of a path takes any number of
    folders, none among them; any other star takes any text, a `/` too."""
    if not glob.startswith("**", at):
        out.append(".*")
        return at + 1
    ahead, after = glob[at - 1:at], glob[at + 2:at + 3]
    if ahead not in ("", "/") and not (depth and ahead in ("{", ",")):
        out.append(".*")
        return at + 2
    ends = not after or depth > 0 and after in (",", "}")
    if ends or after == "/":
        if ahead != "/":
            out.append("(?:/?|.*/)")
        else:
            out[-1] = "/.*" if ends else "(?:/|/.*/)"
        return at + 2 + (after == "/")
    out.append(".*")
    return at + 2


def glob_regex(glob: str) -> re.Pattern[str]:
    """A glob as ruff reads one. ValueError where it cannot be read."""
    out: list[str] = []
    at = depth = 0
    while at < len(glob):
        c = glob[at]
        if c == "*":
            at = glob_stars(glob, at, out, depth)
            continue
        if c == "[":
            part, at = glob_class(glob, at)
            out.append(part)
            continue
        if c == "\\":
            at += 1
            if at == len(glob):
                raise ValueError("a `\\` at its end")
            out.append(re.escape(glob[at]))
        elif c in "{}" or c == "," and depth:
            depth += {"{": 1, "}": -1}.get(c, 0)
            out.append({"{": "(?:", "}": ")", ",": "|"}[c])
        else:
            out.append("." if c == "?" else re.escape(c))
        if depth < 0:
            break
        at += 1
    if depth:
        raise ValueError("a `{` or a `}` with no other")
    return re.compile("".join(out), re.S)


class Globs:
    """The globs of `skip`, `exempt` or a drop, each covering the files it covers for ruff (design §1; tests/test_lint_globs.sh). Two rare
    forms differ: ruff's `?` takes no letter outside ASCII, and it takes no empty choice, as in `{,s}a.js`."""

    def __init__(self, globs: Iterable[str], skip: bool = False) -> None:
        self.skip = skip                 # in `skip` a folder's name covers all it holds; elsewhere a leading `!` turns a glob round
        self.read: list[tuple[re.Pattern[str], re.Pattern[str] | None, bool]] = []   # from the root, by the name alone, turned round
        for glob in globs:
            turned = not skip and glob.startswith("!")
            text = glob[turned:]
            try:
                whole = glob_regex(os.path.normpath("/" + text).replace("//", "/"))
                if text.startswith("/"):
                    whole = re.compile("(?!)")   # a path of the machine, which is none of the repo's
                self.read.append((whole, None if "/" in text else glob_regex(text), turned))
            except (ValueError, re.error) as e:
                raise CannotRun("settings", f"{cadence_config.REPO_FILE}: [lint] the glob {glob!r} cannot be read: {e}") from None

    def cover(self, path: str) -> bool:
        names = [path]
        while self.skip and "/" in names[-1]:
            names.append(os.path.dirname(names[-1]))
        names += [""] if self.skip else []   # the root itself, which `.` names
        return any(any(whole.fullmatch("/" + p) or p and name and name.fullmatch(os.path.basename(p)) for p in names) != turned
                   for whole, name, turned in self.read)


def read_suppressions(root: str, data: bytes | None = None) -> Counts:
    """ESLint's record, from the repo's file or from its text; empty where there is none."""
    try:
        if data is None:
            with open(os.path.join(root, SUPPRESSIONS), "rb") as f:
                data = f.read()
        held = json.loads(data)
        if not all(type(n) is int and n > 0 for rules in held.values() for n in rules.values()):
            raise ValueError("a count that is no number above 0")
        return held
    except FileNotFoundError:
        return {}
    except (OSError, ValueError, AttributeError) as e:
        raise CannotRun("", f"{SUPPRESSIONS} cannot be read ({e!r}): it is a tool's file; take the base branch's whole, then run `lint.py "
                            "--fix-stale`, or `--baseline` where this branch moved code between files") from None


def write_suppressions(root: str, counts: Counts) -> None:
    """Put the record in place; with nothing to record there is no file."""
    path = os.path.join(root, SUPPRESSIONS)
    held = {p: {c: n for c, n in rules.items() if n} for p, rules in counts.items()}
    held = {p: rules for p, rules in held.items() if rules}
    if held:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(json.dumps(held, indent=2, sort_keys=True) + "\n")
    elif os.path.lexists(path):
        os.unlink(path)


def totals(counts: Counts) -> Counter[str]:
    """The record by rule, over the whole repo."""
    out: Counter[str] = Counter()
    for rules in counts.values():
        out.update(rules)
    return out


def counted(faults: Iterable[Fault]) -> Counts:
    out: Counts = {}
    for f in faults:
        rules = out.setdefault(f.path, {})
        rules[f.code] = rules.get(f.code, 0) + 1
    return out


def within(path: str, folder: str) -> bool:
    return folder in ("", path) or path.startswith(folder + "/")


def text_lines(data: bytes | None) -> list[str]:
    return (data or b"").decode("utf-8", "surrogateescape").split("\n")


def line_changes(base: Base, path: str) -> tuple[dict[int, str], list[str]]:
    """({row: text} of the lines a pull request adds to this file, the lines it takes out of it)."""
    old = base.came_from[path]
    if not os.path.isfile(os.path.join(base.root, path)):
        return {}, text_lines(base.read(old) if old else None)
    if old is None:
        return dict(enumerate(text_lines(Path(base.root, path).read_bytes()), 1)), []
    said = git(base.root, "--literal-pathspecs", "diff", "-U0", "--no-color", "--no-ext-diff", "--no-textconv", "--text", f"{base.commit}:{old}", "--", path)
    if said is None:
        raise CannotRun("", f"git cannot compare {path} with the merge-base's {old}")
    added: dict[int, str] = {}
    gone: list[str] = []
    row = 0                              # 0 until the first hunk: the lines ahead of it are the diff's own header
    for line in said.split("\n"):
        m = re.match(r"@@ -\S+ \+(\d+)", line)
        if m:
            row = int(m[1]) or 1
        elif row and line.startswith("+"):
            added[row] = line[1:]
            row += 1
        elif row and line.startswith("-"):
            gone.append(line[1:])
        elif line.startswith(" "):
            row += 1
    return added, gone


def comment_faults(text: str) -> Iterator[tuple[int, int, str]]:
    """(its first row, its last, what is wrong) for each comment to ESLint that names no rule, gives no reason or runs over several lines."""
    at = 0
    while m := DIRECTIVE_RE.search(text, at):
        at = m.start() + 2               # one can stand inside what reads as another, as after a string that holds one; one quoted in a reason is asked for its own
        kind, said = m["block"] or m["line"], m["in_block"] or m["in_line"] or ""
        why = WHY_RE.search(said)
        rules = said[:why.start()] if why else said
        if kind == "eslint" and not said.strip():
            continue                     # it sets nothing
        first = text.count("\n", 0, m.start()) + 1
        last = first + m[0].count("\n")
        wrong = "it runs over several lines" if last > first else "it names no rule" if not re.search(r"[^\s,]", rules) else \
            "it gives no reason after `--`" if not why or not re.search(r"\w", said[why.end():]) else ""
        if wrong:
            yield first, last, wrong


def only_references(text: str) -> bool:
    """Whether a tsconfig.json only names other projects, so that `tsc --noEmit` checks nothing of them. It may hold comments and commas
    that JSON does not."""
    strings = r'("(?:\\.|[^"\\])*")'
    plain = re.sub(strings + r"|//[^\n]*|/\*.*?\*/", lambda m: m[1] or "", text, flags=re.S)
    try:
        table = json.loads(re.sub(strings + r"|,(?=\s*[}\]])", lambda m: m[1] or "", plain))
    except ValueError:
        return False
    return isinstance(table, dict) and bool(table.get("references")) and not table.get("files") and "include" not in table


class Eslint:
    language = "javascript"
    name = "eslint"
    BROKEN = "syntax"                    # its name here for a file it cannot parse: no rule, and never recorded

    def __init__(self, root: str, spec: dict, lint: dict) -> None:
        self.root, self.spec, self.lint = os.path.realpath(root), spec, lint
        drops = [(code, glob) for code, glob, _ in lint["drops"] if code in spec["rule"]]
        self.on = sorted({c for c, r in spec["rule"].items() if r["tier"] in lint["tiers"]} - {c for c, glob in drops if glob is None})
        self.off = [(Globs([glob]), {code}) for code, glob in drops if glob is not None]
        self.off.append((Globs(lint["exempt"]), {c for c, r in spec["rule"].items() if r["tier"] in ("types", "complexity")}))
        self.skip = Globs(lint["skip"], skip=True)
        self.configs = self.read_here(f":(glob)**/{name}" for name in ESLINT_CONFIGS)
        self.folder = os.path.dirname(self.configs[0]) if len(self.configs) == 1 else None
        listed = {f for f in git_files(root, "-co", "--exclude-standard", "--", *(f"*{e}" for e in JS_ENDINGS))
                  if "node_modules" not in f.split("/")[:-1] and os.path.isfile(os.path.join(self.root, f)) and not self.skip.cover(f)}
        # a link to a file that is read under its own name would count its faults twice
        self.listed = sorted(f for f in listed if not os.path.islink(self.at(f)) or os.path.relpath(os.path.realpath(self.at(f)), self.root) not in listed)
        self.files = [f for f in self.listed if self.folder is not None and within(f, self.folder)]   # those ESLint is given
        self.version = ""
        self.broken: set[str] = set()    # of those, the ones read() found it cannot parse
        self.unread: set[str] = set()    # and the ones its config leaves out

    def at(self, path: str) -> str:
        return os.path.join(self.root, path)

    def read_here(self, patterns: Iterable[str]) -> list[str]:
        """The files git tracks under these names that are on disk and outside `skip`."""
        return [f for f in git_files(self.root, "--", *patterns) if os.path.isfile(self.at(f)) and not self.skip.cover(f)]

    # -- running it

    def why_not(self) -> str | None:
        """Why ESLint is not run here; None where it is."""
        if len(self.configs) > 1:
            return f"{some(self.configs)}: more than one ESLint config"
        if self.folder is None:
            return "git tracks no ESLint config; an `eslint.config.mjs` turns it on"
        if not self.files:
            return f"there is no JavaScript or TypeScript file to read in {self.folder or 'the repo'}"
        return None if self.on else "no rule of the set for it is on"

    @property
    def runs(self) -> bool:
        return self.why_not() is None

    def exe(self) -> str:
        """The package's own ESLint, never one on PATH."""
        folder = self.folder or ""
        while True:
            exe = os.path.join(self.root, folder, "node_modules", ".bin", "eslint")
            if os.path.exists(exe):
                return exe
            if not folder:
                raise CannotRun("tool-missing", f"no `node_modules/.bin/eslint` in {self.folder or 'the top folder'}{' or above it' if self.folder else ''}: run `lint.py` after the "
                                                f"install (`npm ci`; {self.spec['tool']['eslint']['install']} where the package has no ESLint). If this pull request takes the set, "
                                                "the install goes into `precheck` in one before it")
            folder = os.path.dirname(folder)

    def call(self, *args: str) -> subprocess.CompletedProcess[str]:
        exe = self.exe()
        env = {k: v for k, v in os.environ.items() if k != "ESLINT_USE_FLAT_CONFIG"}   # which could have it read another config
        try:
            return subprocess.run([exe, *args], cwd=self.at(self.folder or ""), env=env, capture_output=True, text=True, encoding="utf-8",
                                  errors="replace", stdin=subprocess.DEVNULL, check=False)
        except OSError as e:
            raise CannotRun("tool-missing", f"{exe} cannot be run: {e.strerror or e}") from None

    def check_version(self) -> str:
        self.version = tool_version(self.name, self.call("--version"), self.spec["tool"][self.name])
        return self.version

    def args(self) -> list[str]:
        """What a run passes to it, from the package's folder. Each rule has its options written out, since one with none keeps the
        config's; and the config is named, since ESLint 10 would take one nearer a file, as in a folder that `skip` covers."""
        rules = [a for c in self.on for a in ("--rule", json.dumps({c: ["error", *self.spec["rule"][c].get("options", [])]}))]
        return ["--report-unused-disable-directives-severity", "off", "--config", os.path.basename(self.configs[0]), *rules,
                "--", *(os.path.relpath(f, self.folder or ".") for f in self.files)]

    def shown_command(self) -> str:
        """The command of a run, less what shapes its output."""
        command = shlex.join([os.path.relpath(self.exe(), self.at(self.folder or "")), *self.args()])
        return f"(cd {shlex.quote(self.folder)} && {command})" if self.folder else command

    def read(self) -> list[Fault]:
        """Run it: every fault that counts here. `self.broken` and `self.unread` are then known."""
        self.check_version()
        with tempfile.TemporaryDirectory(prefix="lint-eslint-") as tmp:
            none = os.path.join(tmp, "none.json")
            with open(none, "w", encoding="utf-8") as f:   # a record the repo keeps for itself would hide faults
                f.write("{}")
            p = self.call("--format", "json", "--suppressions-location", none, *self.args())
        named = {os.path.realpath(self.at(f)): f for f in self.files}
        try:
            if p.returncode not in (0, 1):
                raise ValueError
            said = [(named[os.path.realpath(r["filePath"])], m) for r in json.loads(p.stdout) for m in [*r["messages"], None]]
        except (ValueError, KeyError, TypeError):
            raise CannotRun("", f"ESLint failed (exit {p.returncode}): {p.stderr.strip()[:3000] or p.stdout.strip()[:500] or 'it said nothing'}") from None
        self.unread = set(self.files) - {path for path, _ in said}
        self.broken = set()
        faults = [f for path, m in said if m for f in self.fault(path, m)]
        return sorted(faults)

    def fault(self, path: str, m: dict) -> Iterator[Fault]:
        """What one message of its answer counts for. All but these is the repo's own lint's to show."""
        code, said = m.get("ruleId"), re.sub(r"\s*\n\s*", "; ", m["message"].strip())
        if m.get("fatal"):
            self.broken.add(path)
            code = self.BROKEN
        elif code is None and said.startswith("File ignored"):
            self.unread.add(path)
        elif code is None or code not in self.on or not self.counts(path, code):
            code = None
        if code:
            yield Fault(path, m.get("line") or 1, m.get("column") or 1, code, said)

    def counts(self, path: str, code: str) -> bool:
        """Whether this rule holds for this file."""
        if path.endswith(JS_LANGUAGES["typescript"]) and code in self.spec["typescript"]["off"]:
            return False
        return not any(code in codes and globs.cover(path) for globs, codes in self.off)

    def not_read(self) -> list[str]:
        """The files of either language that no rule was run on, once read() has run."""
        return sorted({*self.listed} - {*self.files} | self.unread) if self.runs else self.listed

    def unread_line(self) -> list[str]:
        """How many files were not read and why, where there are any: the sign of a wider `ignores` in the config."""
        unread = self.not_read()
        if not unread:
            return []
        why = self.why_not()
        if why is None:
            outside = len(unread) - len(self.unread)
            why = ", ".join(filter(None, [f"{outside} outside {self.folder}, its config's folder" if outside else "",
                                          f"{len(self.unread)} that {self.configs[0]} leaves out" if self.unread else ""]))
        return [f"{len(unread)} JavaScript and TypeScript file(s) not read: {why}"]

    # -- its record

    def check(self, base: Base | None, report: Report) -> None:
        """The run of the gate."""
        if len(self.configs) > 1:
            report.refused.append(("second-eslint-config", self.why_not() or ""))
            return
        held = read_suppressions(self.root)
        faults = self.read() if self.runs else []
        report.notes += self.unread_line()
        if held and not self.runs:
            report.refused.append(("suppressions-stale", f"{SUPPRESSIONS}: ESLint is not run ({self.why_not()}), so none of this record is in force"))
            return
        now = counted(faults)
        over = {(path, code) for path, rules in now.items() for code, n in rules.items() if n > held.get(path, {}).get(code, 0)}
        report.faults += [f for f in faults if (f.path, f.code) in over]
        report.spared += sum(held.get(path, {}).get(code, 0) for path, code in over)
        self.show_over(base, held, now, over, report)
        less = [f"{path}: {code} {n} on record and {now.get(path, {}).get(code, 0)} here" for path, rules in sorted(held.items()) if path not in self.broken
                for code, n in sorted(rules.items()) if now.get(path, {}).get(code, 0) < n]
        if less:
            report.refused.append(("suppressions-stale", f"{SUPPRESSIONS} holds faults that are cured, or in a file that is gone or not read: {some(less)}"))

    def show_over(self, base: Base | None, held: Counts, now: Counts, over: set[tuple[str, str]], report: Report) -> None:
        """What to say of a file with more faults of a rule than its record: a count cannot tell the old from the new."""
        for path in sorted({path for path, _ in over}):
            rows = line_changes(base, path)[0] if base and path in base.came_from else {}
            report.changed |= {f for f in report.faults if f.path == path and f.row in rows}
        report.notes += [f"{path}: {now[path][code]} of {code} here and {held[path][code]} on record, so not all are new; those on lines this pull request changed come first"
                         for path, code in sorted(over) if held.get(path, {}).get(code)]
        here = totals(now) + totals({path: rules for path, rules in held.items() if path in self.broken})
        data = base.read(SUPPRESSIONS) if base else None
        try:
            was = totals(read_suppressions(self.root, data or b"{}") if base else held)
        except CannotRun:
            return                       # compare() says that the merge-base's cannot be read
        moved = [code for code in sorted({code for _, code in over}) if code != self.BROKEN and here[code] <= was[code]]
        if moved:
            report.notes.append(f"the whole repo has no more of {some(moved)} than the merge-base recorded: where this pull request only renamed a file or moved code, "
                                "`lint.py --baseline` records it again, with no trailer")

    def settled(self, record: bool) -> Counts:
        """What the record is to hold: the faults there are, or, without `record`, no more than it held."""
        if len(self.configs) > 1:
            raise CannotRun("second-eslint-config", self.why_not() or "")
        if not self.runs:
            return {}
        held = read_suppressions(self.root)
        faults = self.read()
        if record and self.broken:
            raise CannotRun("", f"{some(sorted(self.broken))}: ESLint cannot parse it, which cannot be recorded: run `lint.py`, which says where, and correct it first")
        now = counted(faults)
        return now if record else {path: rules if path in self.broken else {code: min(n, now.get(path, {}).get(code, 0)) for code, n in rules.items()}
                                   for path, rules in held.items()}

    def measured(self, inside: Callable[[str], bool]) -> tuple[list[Fault], list[Fault]]:
        """(the faults beyond the record, those on it) in these files. Which of several of one rule in a file are the new ones no count says."""
        return self.split([f for f in self.read() if inside(f.path)])

    def split(self, faults: list[Fault]) -> tuple[list[Fault], list[Fault]]:
        left = {(path, code): n for path, rules in read_suppressions(self.root).items() for code, n in rules.items()}
        new, recorded = [], []
        for f in faults:
            on_it = left.get((f.path, f.code), 0) > 0
            (recorded if on_it else new).append(f)
            left[f.path, f.code] = left.get((f.path, f.code), 0) - on_it
        return new, recorded

    def find_recorded(self) -> list[Fault]:
        """The faults on record, each with its line, which a run gives."""
        _, recorded = self.split(self.read())
        if counted(recorded) != read_suppressions(self.root):
            raise CannotRun("suppressions-stale", f"{SUPPRESSIONS} holds faults that are cured, or in a file that is gone or not read")
        return recorded

    # -- against the merge-base

    def config_lost(self, base: Base, skip: list[str]) -> list[str]:
        """The ESLint configs of the merge-base, outside its `skip`, with none here in their folder or above it: fewer files are then read."""
        listed = git(self.root, "ls-tree", "-r", "-z", "--name-only", base.commit)
        if listed is None:
            raise CannotRun("", f"git cannot list the merge-base {base.commit[:12]}")
        skipped = Globs(skip, skip=True)
        return [f"{f}: the merge-base has this ESLint config, and there is none in its folder or above it now, so fewer files are read"
                for f in listed.split("\0") if os.path.basename(f) in ESLINT_CONFIGS and not skipped.cover(f)
                and not any(within(os.path.dirname(f), os.path.dirname(c)) for c in self.configs)]

    def unexplained(self, base: Base) -> list[str]:
        """The comments to ESLint on lines a pull request adds that do not name a rule and say why. A line it only moved is not asked:
        each line it takes away stands for one that it adds."""
        changed = [path for path in sorted(base.came_from) if path.endswith(JS_ENDINGS) or (base.came_from[path] or "").endswith(JS_ENDINGS)]
        lines = {path: line_changes(base, path) for path in changed} if self.files else {}
        gone = Counter(line.strip() for _, taken in lines.values() for line in taken)
        out = []
        for path in sorted({*lines} & {*self.files}):
            added = lines[path][0]
            text = "\n".join(text_lines(Path(self.at(path)).read_bytes()))
            moved: dict[int, bool] = {}
            for first, last, wrong in comment_faults(text):
                for row in range(first, last + 1):
                    if row in added and row not in moved:
                        key = added[row].strip()
                        moved[row] = gone[key] > 0
                        gone[key] -= moved[row]
                if any(row in added and not moved[row] for row in range(first, last + 1)):
                    out.append(f"{path}:{first}: `{text.split(chr(10))[first - 1].strip()[:200]}`: {wrong}")
        return out

    # -- the repo's own compiler

    def compiler_lines(self, inside: Callable[[str], bool]) -> list[str]:
        """The line that has the repo's own compiler check its types, which lint.py leaves to it (design §6)."""
        out = []
        for path in [f for f in self.read_here([":(glob)**/tsconfig.json"]) if inside(f)][:5]:
            with open(self.at(path), encoding="utf-8", errors="replace") as f:
                parts = only_references(f.read())
            command = f"npx --no -- tsc {'-b' if parts else '--noEmit'}"
            folder = os.path.dirname(path)
            out.append(f"{path}: `lint.py` checks no types here. In `precheck`, after the install: `{f'(cd {shlex.quote(folder)} && {command})' if folder else command}`"
                       + ("; it only names other projects, so `-b` builds those, and writes its output into the tree" if parts else ""))
        return out


# ---- the rest: any tool's faults --------------------------------------------------------------------------

def some(codes: list[str]) -> str:
    return ", ".join(codes[:5]) + (f" and {len(codes) - 5} more" if len(codes) > 5 else "")


def text_for(code: str, spec: dict) -> dict | None:
    """The teaching text of a code: its own, else its family's, the longest name that opens it. A family's letters
    are the code's own (`S` is not `SIM`'s). None for a code the set does not hold."""
    if code == "unformatted":
        return spec["format"]
    checker = spec["tool"].get(cadence_config.CHECKER, {})
    if checker and (code == NO_RULE or code.startswith("report")):
        opens = [name for name in checker["text"] if code.startswith(name)]
        return checker["text"][max(opens, key=len)] if opens else checker
    rule = spec["rule"].get(code)
    if rule is None:
        return OWN.get(code)
    if "lead" in rule:
        return rule
    if not CODE_RE.fullmatch(code):   # ESLint's rules have names
        return spec["family"].get("eslint")
    letters = code.rstrip("0123456789")
    families = [f for f in spec["family"] if f.rstrip("0123456789") == letters and code.startswith(f)]
    return spec["family"][max(families, key=len)] if families else None


def teach(name: str, text: dict) -> list[str]:
    head = f"{name} — {text['lead']}" if name else text["lead"]
    return [head] + [f"  {k.replace('-', ' ')}: {text[k]}" for k in TEACHING[1:] if k in text]


def show(report: Report, spec: dict) -> None:
    faults = sorted(report.faults, key=lambda f: (f.path, f not in report.changed, f))
    for line in report.first if faults or report.refused else ():
        print(line)
    for f in faults:
        print(f"{f.path}:{f.row}:{f.col}: {f.code} {f.message}")
    shared: dict[int, tuple[list[str], dict]] = {}   # the type checker's rules share texts, and ESLint's; each is printed once
    for code in sorted({f.code for f in faults}):
        text = text_for(code, spec)
        if text is None:
            print(f"\n{code} — not a rule of the set: this repo's own `extend-select` asks for it; `ruff rule {code}` explains it.")
        elif code in OWN or code == "unformatted" or code in spec["rule"] and (CODE_RE.fullmatch(code) or "lead" in spec["rule"][code]):
            print("\n".join(["", *teach(code, text)]))
        else:
            shared.setdefault(id(text), ([], text))[0].append(code)
    for codes, text in shared.values():
        print("\n".join(["", *teach(", ".join(codes), text)]))
    if faults and report.refused:
        print()
    refuse(report.refused)
    for note in report.notes:
        print(note)


def refuse(refused: list[tuple[str, str]]) -> None:
    """lint.py's own refusals: the lines of a kind, then that kind's text once."""
    for n, key in enumerate(dict.fromkeys(k for k, _ in refused)):
        print("\n".join([*([""] if n else []), *(line for k, line in refused if k == key), *(teach("", OWN[key]) if key in OWN else [])]))


def settings(root: str) -> dict:
    """The repo's [lint]. CannotRun where it names no set or cannot be read."""
    try:
        table = cadence_config.load(os.path.join(root, cadence_config.REPO_FILE)) or {}
        lint = table.get(cadence_config.LINT_TABLE, {})
        if isinstance(lint, dict) and "set" not in lint:
            held = ", ".join(cadence_config.lint_generations()) or "none"
            raise CannotRun("no-set", f"{cadence_config.REPO_FILE}: no `[lint] set` (this agent-cadence holds: {held})")
        return cadence_config.lint_table(cadence_config.REPO_FILE, lint)
    except cadence_config.ConfigError as e:
        raise CannotRun("settings", str(e)) from None


def read_record(root: str, data: bytes | None = None) -> dict[str, str] | None:
    """{tool: the version the record was made with}, from the repo's file or from its text; None where there is none."""
    try:
        if data is None:
            with open(os.path.join(root, RECORD), "rb") as f:
                data = f.read()
        tools = json.loads(data)["tools"]
        if not isinstance(tools, dict) or not all(isinstance(v, str) for v in tools.values()):
            raise TypeError("`tools` is not a table of versions")
    except FileNotFoundError:
        return None
    except (OSError, ValueError, KeyError, TypeError) as e:
        raise CannotRun("", f"{RECORD} cannot be read ({e!r}): it is a tool's file; take the base branch's, then run `lint.py --fix-stale`") from None
    return tools


def write_record(root: str, tools: dict[str, str]) -> None:
    path = os.path.join(root, RECORD)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(json.dumps({"tools": tools}, indent=2, sort_keys=True) + "\n")


def install_line(name: str, version: str) -> str:
    """The command that installs this version of a tool."""
    return f"`npm install --save-dev --save-exact eslint@{version}`" if name == Eslint.name else f"`pip install '{name}=={version}'`"


def check_record(root: str, ran: dict[str, str], report: Report) -> None:
    """Whether the record names each tool that ran, {name: version}, and what to say when it names another version. A
    version of "" is one that was not asked for."""
    tools = read_record(root)
    if tools is None:
        report.refused.append(("no-record", f"{RECORD}: there is none; `lint.py --baseline` writes it, whether there are faults or not"))
        return
    said = []
    for name, version in ran.items():
        if name not in tools:
            report.refused.append(("no-record", f"{RECORD} names no version of {name}: `lint.py --fix-stale` adds it where the {'JavaScript' if name == Eslint.name else 'Python'} here is new; "
                                                "where it is old, `lint.py --baseline` records its faults"))
        elif version and tools[name] != version:
            said.append(f"this is {name} {version}, and this repo's record was made with {name} {tools[name]}")
            report.first.append(f"{said[-1]}: a fault below may be the newer one's alone. Install the recorded one, {install_line(name, tools[name])}, "
                                f"or move to this one in a pull request that runs `lint.py --baseline`, with its `{TRAILER}: <why>` trailer.\n")
    if not report.faults and not report.refused:
        report.notes += [f"note: {line}" for line in said]


def older_target(was: Ruff, then: RuffConfig, tool: Ruff, now: RuffConfig) -> list[str]:
    """Whether ruff checks for an older Python than at the merge-base, and why, in a line; nothing where the root ruff config's own
    `target-version` moved, which asks for the trailer by itself."""
    old, new = was.target(then), tool.python
    pins = [[t["target-version"] for t in config.rest if "target-version" in t] for config in (then, now)]
    if new >= old or pins[0] != pins[1]:
        return []
    specs = [was.python_spec(), tool.python_spec()]
    shown = [f'"{s}"' if s else "none" for s in specs]
    why = f"`requires-python` goes from {shown[0]} to {shown[1]}" if specs[0] != specs[1] else f"`requires-python` is {shown[1]}"
    if (then.name is None) != (now.name is None):
        why = f"the root ruff config {'is new' if then.name is None else 'is gone'}, and {why}"
    elif specs[0] == specs[1]:
        why = "what the root ruff config takes by its `extend` moved"
    elif tool.requires_python() != f"py{new[0]}{new[1]}":
        why += " (ruff takes its default where that names no version it knows)"
    return [f"ruff checks for Python {new[0]}.{new[1]} here and {old[0]}.{old[1]} at the merge-base, and some rules ask less of an older one: {why}"]


def older_checked(was: Ruff, checker: Basedpyright, base: Base) -> list[str]:
    """The same of the type checker; nothing where its config names the version on either side, since a move of that asks for the
    trailer by itself."""
    try:
        then, now = checker_config(base.read), checker.read_config()
    except CannotRun:   # config_moved() says so
        return []
    old, new = Basedpyright(was).given_python(then[1] if then else {}), checker.given_python(now[1] if now else {})
    if not old or not new or int(new[2:]) >= int(old[2:]):
        return []
    return [f"the type checker checks for Python {new} here and {old} at the merge-base: "
            f"`requires-python` goes from \"{was.python_spec()}\" to \"{checker.ruff.python_spec()}\""]


def lets_more_pass(old: dict | None, new: dict) -> list[str]:
    """What of the merge-base's [lint] this one no longer holds the code to. Nothing where it took no set."""
    if old is None or old["set"] == "none":
        return []
    at = f"{cadence_config.REPO_FILE}: [lint]"
    if new["set"] != old["set"]:
        out = [f"{at} set is \"{new['set']}\", and was \"{old['set']}\""]
        if new["set"] == "none":
            return out
    else:
        out = []
    for key in ("skip", "exempt"):
        out += [f"{at} {key} gains {json.dumps(g)}" for g in new[key] if g not in old[key]]
    had = {(code, glob) for code, glob, _ in old["drops"]}
    out += [f"{at} drops {code}{f' in {glob}' if glob else ''}" for code, glob, _ in new["drops"] if (code, glob) not in had]
    out += [f"{at} turns the tier `{t}` off" for t in old["tiers"] if t not in new["tiers"]]
    if old["type-checker"] == "on" != new["type-checker"]:
        out.append(f"{at} turns the type checker off")
    return out


def compare_types_record(base: Base, before: Counter[str]) -> tuple[Counter[str], list[str]]:
    """(these counts with the merge-base's recorded type errors, why those cannot be read)."""
    data = base.read(TYPES_RECORD)
    try:
        return before + rules_of(read_types(base.root, data) if data is not None else {}), []
    except CannotRun:
        return before, [f"the merge-base's {TYPES_RECORD} cannot be read, so it counts as empty"]


def compare_suppressions(base: Base, before: Counter[str]) -> tuple[Counter[str], list[str]]:
    """The same for ESLint's record."""
    try:
        return before + totals(read_suppressions(base.root, base.read(SUPPRESSIONS) or b"{}")), []
    except CannotRun:
        return before, [f"the merge-base's {SUPPRESSIONS} cannot be read, so it counts as empty"]


def recorded_at(root: str, tool: Ruff | None, base: Base, code: str) -> list[str]:
    """Where the files a pull request touches hold a recorded fault of this code."""
    at = [f"{path}:{row}" for (path, row), e in tool.excuses.items() if code in e.marked and path in base.came_from] if tool else []
    if at:
        return at
    held = [path for path, errors in sorted(read_types(root).items()) if code in rules_of({path: errors})]
    held += [path for path, rules in sorted(read_suppressions(root).items()) if code in rules]
    return [path for path in held if path in base.came_from] or held   # a type error can come from a file that is not touched


@dataclass
class Comparison:
    """What compare() has found so far of a pull request and its merge-base."""
    old: dict | None                  # the merge-base's [lint], None where it has none or it cannot be read
    known: bool                       # whether all that the merge-base records could be read
    weaker: list[str]                 # what lets more pass than the merge-base does
    wide: list[str] = field(default_factory=list)              # the excuses for a whole file that were added
    before: Counter[str] = field(default_factory=Counter)      # the faults recorded at the merge-base, by code
    now: Counter[str] = field(default_factory=Counter)         # and here

    @property
    def had_set(self) -> bool:
        return bool(self.old) and self.old["set"] != "none"

    @property
    def had_checker(self) -> bool:
        return self.had_set and bool(self.old) and self.old["type-checker"] == "on"

    def count(self, before: Counter[str], unread: list[str]) -> None:
        """Take the counts one more record of the merge-base brings them to, or why it cannot be read."""
        self.before = before
        self.weaker += unread
        self.known = self.known and not unread


def compare_settings(root: str, base: Base, lint: dict) -> Comparison:
    """The comparison begun, with the [lint] tables and the tools' versions."""
    weaker: list[str] = []
    try:
        old = cadence_config.lint_from_text((base.read(cadence_config.REPO_FILE) or b"").decode())
    except (ValueError, cadence_config.ConfigError) as e:   # a UnicodeDecodeError is a ValueError
        old, weaker = None, [f"{cadence_config.REPO_FILE}: the merge-base's [lint] cannot be read, so nobody can tell what this lets pass: {e}"]
    found = Comparison(old, known=not weaker, weaker=weaker)
    found.weaker += lets_more_pass(old, lint)
    data = base.read(RECORD)
    before_tools, now_tools = read_record(root, data) if data is not None else {}, read_record(root) or {}
    found.weaker += [f"{RECORD}: {t} moves from {v} to {now_tools[t]}" for t, v in (before_tools or {}).items() if now_tools.get(t, v) != v]
    return found


def compare_ruff(found: Comparison, tree: str, old: dict, base: Base, tool: Ruff | None, checker: Basedpyright | None) -> None:
    """Count what ruff's excuses record in the merge-base's `tree`, and hold the root ruff config to the one there."""
    try:
        was = Ruff(tree, cadence_config.lint_generation(old["set"])[Ruff.language], old)
        if was.has_code():   # with no Python there need be no ruff
            found.before = was.recorded()
        if not tool:
            return
        then, now = was.read_config(), tool.read_config()
        found.weaker += older_target(was, then, tool, now)
        found.weaker += older_checked(was, checker, base) if checker and old["type-checker"] == "on" else []
        lost = [c for c in then.extend_select if c not in now.extend_select]
        if then.rest != now.rest or lost:
            found.weaker.append(f"{now.name or then.name}: the root ruff config is not the merge-base's"
                                + (f" (`extend-select` loses {some(lost)})" if lost else ""))
    except CannotRun as e:
        found.known = False
        found.weaker.append(f"the merge-base cannot be read as this set reads it, so its record counts as empty: {e.line}")


def compare_wide(found: Comparison, tree: str, base: Base, lint: dict, tool: Ruff, report: Report) -> None:
    """Find ruff's excuses for a whole file that the merge-base's `tree` has not."""
    on, _ = tool.codes_on(tool.read_config())
    try:
        held, held_quotes = Ruff(tree, tool.spec, lint).wide_excuses()
    except CannotRun as e:   # nothing is known to have been there, so each one counts as new
        held, held_quotes = Counter(), []
        if not found.weaker:
            found.weaker.append(f"the merge-base's ruff config cannot be read: {e.line}")
    more = Counter({(form, code): n for (form, code), n in (tool.wide - held).items() if not code or code in on})
    more, quotes = quotes_added(more, [q for q in tool.wide_quotes if not q.key[1] or q.key[1] in on], held_quotes, base.came_from)
    report.refused += quotes
    found.wide += [f"{some(tool.wide_at[form, code])}: `{form}` {'of ' + code if code else 'of every rule'}, one more than the merge-base has"
                   for form, code in sorted(more)]


def compare_js(found: Comparison, root: str, base: Base, js: Eslint | None, report: Report) -> None:
    """Hold ESLint's record and config to the merge-base's."""
    if found.old and found.had_set:
        found.count(*compare_suppressions(base, found.before))
        found.weaker += js.config_lost(base, found.old["skip"]) if js else []
    if js:
        found.now += totals(read_suppressions(root))
        report.refused += [("js-no-reason", line) for line in js.unexplained(base)]


def compare_types(found: Comparison, root: str, base: Base, checker: Basedpyright | None, report: Report) -> None:
    """Hold the type checker's record, config and excuses to the merge-base's."""
    if found.had_checker:
        found.count(*compare_types_record(base, found.before))
        moved = checker.config_moved(base) if checker else None
        found.weaker += [moved] if moved else []
    if checker:
        found.now += rules_of(read_types(root))
        refused, whole = checker.excuses_added(base)
        report.refused += refused
        found.wide += whole


def note_change(found: Comparison, why: str, changed: list[str], report: Report) -> None:
    """Say what a pull request with a `Lint-change:` trailer changes, which refuses nothing, to the precheck too."""
    line = f"lint-change +{(found.now - found.before).total()} -{(found.before - found.now).total()} fn {len(changed)}"
    report.notes += [f"{TRAILER}: {why}", line, *(f"  {w}" for w in [*found.weaker, *found.wide])]
    note = os.environ.get("CADENCE_PRECHECK_NOTE")
    if note:
        with open(note, "w", encoding="utf-8") as f:
            f.write(line + "\n")


def compare(root: str, base: Base, lint: dict, tool: Ruff | None, js: Eslint | None, checker: Basedpyright | None, report: Report) -> int | None:
    """Hold a pull request to its merge-base; `tool` has run, or is None where there was nothing to run it on. Returns
    how many faults the merge-base records, None where that cannot be read."""
    found = compare_settings(root, base, lint)
    with tempfile.TemporaryDirectory(prefix="lint-base-") as tmp:
        tree = os.path.realpath(tmp)
        base.export(tree, HAS_EXCUSE)
        if found.old and found.had_set:
            compare_ruff(found, tree, found.old, base, tool, checker)
        if tool:
            compare_wide(found, tree, base, lint, tool, report)
    found.now = tool.record.copy() if tool else Counter()
    compare_js(found, root, base, js, report)
    compare_types(found, root, base, checker, report)
    changed = tool.changed_functions(base) if tool else []
    report.refused += tool.unexplained(base) if tool else []
    if base.why:
        note_change(found, base.why, changed, report)
    else:
        report.refused += [("record-grew", f"{code}: {found.now[code]} recorded here, and {found.before[code]} at the merge-base"
                            + f"; among {some(recorded_at(root, tool, base, code))}")
                           for code in sorted(found.now - found.before)]
        report.refused += [("changed-function", line) for line in changed]
        report.refused += [("lets-more-pass", line) for line in found.weaker]
        report.refused += [("file-excuse", line) for line in found.wide]
    return found.before.total() if found.known else None


def no_set(lint: dict) -> bool:
    if lint["set"] == "none":
        print(f"lint.py: this repo takes no lint set: {lint['none-why']}")
    return lint["set"] == "none"


def joined(held: dict[str, dict]) -> dict:
    """A generation's texts and tiers as one, whatever the language: what text_for() reads."""
    spec, js = held[Ruff.language], held.get(Eslint.language)
    if js is None:
        return spec
    return {**spec, "rule": {**spec["rule"], **js["rule"], Eslint.BROKEN: js[Eslint.BROKEN]}, "family": {**spec["family"], **js["family"]}}


def make_tools(root: str, lint: dict) -> tuple[dict, Ruff, Eslint | None]:
    """(the set's texts, ruff, ESLint: None where the set has no file for JavaScript)."""
    held = cadence_config.lint_generation(lint["set"])
    js = held.get(Eslint.language)
    return joined(held), Ruff(root, held[Ruff.language], lint), Eslint(root, js, lint) if js else None


def make_checker(tool: Ruff, trusted: bool = True) -> Basedpyright | None:
    """The type checker, where `[lint]` turns it on."""
    return Basedpyright(tool, trusted) if tool.lint["type-checker"] == "on" else None


def run_tools(root: str, tool: Ruff | None, js: Eslint | None, checker: Basedpyright | None, base: Base | None) -> tuple[Report, str]:
    """(what each tool that is on reports, the tools that ran, as shown). `tool` is None where there is no Python."""
    report = tool.run() if tool else Report()
    ran = {"ruff": tool.version} if tool else {}
    if checker and checker.paths():
        ran[cadence_config.CHECKER] = checker.check_version()
        checker.check(base, report)
    elif tool and read_types(root):
        why = "the type checker is off" if not checker else "there is no Python file for the type checker"
        report.refused.append(("types-stale", f"{TYPES_RECORD}: {why}, so none of this record is in force"))
    if js:
        js.check(base, report)
        ran.update({Eslint.name: js.version} if js.version else {})
    elif read_suppressions(root):
        report.refused.append(("suppressions-stale", f"{SUPPRESSIONS}: this set has no rules for JavaScript, so none of this record is in force"))
    if ran:
        check_record(root, ran, report)
    return report, ", ".join(f"{name} {version}" for name, version in ran.items())


def lint_repo(root: str, base_name: str | None) -> int:
    lint = settings(root)
    base, alone = find_base(root, base_name)
    report, spec, tool, ran, before = Report(), {"rule": {}, "family": {}, "tool": {}}, None, "no lint set", None
    checker = js = None
    if lint["set"] != "none":
        spec, tool, js = make_tools(root, lint)
        tool = tool if tool.has_code() else None
        checker = make_checker(tool) if tool else None
        report, tools = run_tools(root, tool, js, checker, base)
        ran = f"set {lint['set']}: {', '.join(lint['tiers'])}; {tools}" if tools else "no Python files here, so ruff was not run"
    if base:
        before = compare(root, base, lint, tool, js, checker, report)
    elif tool or js and js.runs:
        report.notes.append(f"not compared with a merge-base ({alone}): a new marker, a changed function and a weaker setting were not looked for")
    show(report, spec)
    failed = len(report.faults) - report.spared + len(report.refused)
    if failed:
        print()
    elif no_set(lint):
        return 0
    print(f"lint.py: {f'failed: {failed} to cure' if failed else 'passed'} ({ran})")
    if not failed:
        now = (tool.record.total() if tool else 0) + (rules_of(read_types(root)).total() if checker else 0) + (totals(read_suppressions(root)).total() if js else 0)
        moved = "" if before is None else " (as many as the base)" if now == before else \
            f" ({abs(now - before)} {'fewer' if now < before else 'more'} than the base)"
        print(f"recorded faults: {now}{moved}")
    return 1 if failed else 0


def print_args(root: str) -> int:
    lint = settings(root)
    if not no_set(lint):
        _, tool, js = make_tools(root, lint)
        for command in tool.commands():
            print(shlex.join(command))
        checker = make_checker(tool)
        if checker and tool.has_code():
            tool.files = tool.files_read(tool.read_config())
            print(shlex.join(checker.command()))
        if js and js.runs:
            print(js.shown_command())
    return 0


def by_code(counts: Counter[str]) -> str:
    return ", ".join(f"{code} {n}" for code, n in sorted(counts.items())) or "none"


def check_versions(tools: dict[str, str], now: dict[str, str]) -> None:
    """Stop --fix-stale under another version of a tool than the record's."""
    for name, version in now.items():
        held = tools.get(name)
        if held not in (None, version):
            raise CannotRun("", f"this is {name} {version}, and this repo's record was made with {name} {held}, which may still need an excuse this one "
                                f"calls stale: install that one, {install_line(name, held)}, or run `lint.py --baseline` to move")


def update_empty(root: str, tool: Ruff, record: bool) -> str | None:
    """--baseline and --fix-stale of a repo with no Python; what to say of the type checker's config."""
    checker = make_checker(tool)
    said = checker.settle(record) if checker and (record or checker.read_config()) else None
    write_types(root, {})
    return said


def settle_eslint(js: Eslint | None, record: bool, tools: dict[str, str]) -> tuple[Counts, dict[str, str]]:
    """(what ESLint's record is to hold, its version where it ran), before anything is written."""
    now = {Eslint.name: js.check_version()} if js and js.runs else {}
    if not record:
        check_versions(tools, now)
    return js.settled(record) if js else {}, now


def update(root: str, record: bool) -> int:
    """--baseline, and --fix-stale."""
    lint = settings(root)
    if no_set(lint):
        return 0
    _, tool, js = make_tools(root, lint)
    tools = read_record(root)
    if not record and tools is None:
        raise CannotRun("no-record", f"{RECORD}: there is none; `lint.py --baseline` writes it")
    old = read_suppressions(root)
    counts, now = settle_eslint(js, record, tools or {})
    checker = make_checker(tool)
    kept = {} if record else {t: v for t, v in (tools or {}).items() if t != Eslint.name and (checker or t != cadence_config.CHECKER)}
    said: list[str] = []
    before, after = Counter[str](), Counter[str]()
    python = tool.has_code()
    if python:
        now["ruff"] = tool.check_version()
        tool.files = tool.files_read(tool.read_config())
        if checker and checker.paths():
            now[cadence_config.CHECKER] = checker.check_version()
        if not record:
            check_versions(tools or {}, now)
        types = rules_of(read_types(root))

        def settle_types() -> None:
            """Runs once ruff's excuses are in place, since writing them can move the code; what it refuses undoes them."""
            if checker:
                said.extend(filter(None, [checker.settle(record)]))
            else:
                write_types(root, {})

        before, after = tool.settle(record, settle_types)
        before, after = before + types, after + rules_of(read_types(root))
    else:
        said.extend(filter(None, [update_empty(root, tool, record)]))
    write_suppressions(root, counts)
    write_record(root, {**kept, **now})
    if python or now:
        show_moved(tool if python else None, before + totals(old), after + totals(counts))
    else:
        print(f"lint.py: no Python files here: {RECORD} names no tool")
    print("".join(f"{line}\n" for line in said), end="")
    if record and (python or now):
        next_steps(tool if python else None, lint, before + totals(old), after + totals(counts))
    return 0


def show_moved(tool: Ruff | None, before: Counter[str], after: Counter[str]) -> None:
    """What --baseline or --fix-stale did to the record."""
    unread = tool.scan(tool.files) | {f.path for f in tool.check(tool.read_config()) if f.code in ("invalid-syntax", "E902")} if tool else ()
    if unread:
        print(f"warning: {some(sorted(unread))}: cannot be read, so its excuses were left as they are")
    print(f"lint.py: recorded faults: {after.total()} ({by_code(after)})")
    print(f"  added: {by_code(after - before)}\n  taken away: {by_code(before - after)}")
    if tool and tool.taken:
        print(f"  taken away from excuses with no marker: {by_code(Counter(c for _, c in tool.taken))}, at "
              + ", ".join(f"{path}:{row}" for path, row in sorted({at for at, _ in tool.taken})))   # each one: a cut comment may be among them


def next_steps(tool: Ruff | None, lint: dict, before: Counter[str], after: Counter[str]) -> None:
    """What --baseline asks for after it."""
    stops = tool.would_stop(lint["tiers"]) if tool else None
    if stops:
        print(stops)
    if after - before:
        print(f"Commit it with the trailer `{TRAILER}: <why>`, then run `lint.py`.")
    if after and lint["clean-up"] == "on":
        print("In the same pull request file the first clean-up entry, when none is open: `lint.py --next` prints it.")


# ---- the measure -----------------------------------------------------------------------------------------

PIECE = 40                               # the most faults one clean-up entry holds; cadence.md §4.12.14 says it too
STEPS = ("bug", "dead", "types", "checker", "complexity", "style", "format")   # the clean-up's order: LINT_TIERS, and the type checker's errors
ALWAYS_ON = ("bug", "dead", "types", "complexity")   # what any repo turns on, its old faults recorded
FAULTS = {                               # a tier's faults, one and several, in an entry's title
    "bug": ("likely bug", "likely bugs"), "dead": ("dead or stale line", "dead or stale lines"),
    "types": ("missing type hint", "missing type hints"), "checker": ("type error", "type errors"), "complexity": ("function that does too much", "functions that do too much"),
    "style": ("fault of style", "faults of style"), "format": ("unformatted file", "unformatted files")}


def apart(a: str, b: str) -> int:
    """How many steps lead from one folder to the other, up to the folder that holds both and down again."""
    one, other = Path(a).parts, Path(b).parts
    return len(one) + len(other) - 2 * len(Path(os.path.commonpath([a, b])).parts)


def pieces(faults: Iterable[Fault]) -> Iterator[list[Fault]]:
    """One tier's faults cut for the clean-up, PIECE at a time and the last what is left: the file with the most left, in
    line order, then the other files of its folder, most first, then those of the next folder, the nearest to the first
    and of these the one with the most. Each piece depends on what is left alone, so --next cuts as --measure lists."""
    left: dict[str, list[Fault]] = {}
    for f in sorted(faults):
        left.setdefault(f.path, []).append(f)
    while left:
        start = os.path.dirname(min(left, key=lambda p: (-len(left[p]), p)))
        held = Counter(os.path.dirname(f.path) for there in left.values() for f in there)
        turn = {d: n for n, d in enumerate(sorted(held, key=lambda d: (apart(start, d), -held[d], d)))}
        piece: list[Fault] = []
        for path in sorted(left, key=lambda p: (turn[os.path.dirname(p)], -len(left[p]), p)):
            room = PIECE - len(piece)
            piece += left[path][:room]
            left[path] = left[path][room:]
            if not left[path]:
                del left[path]
            if len(piece) == PIECE:
                break
        yield piece


def entry(tier: str, faults: list[Fault], turn_on: bool = False) -> dict:
    """One clean-up entry of the measure's list; with `turn_on`, the whole of a tier that is off."""
    paths = list(dict.fromkeys(f.path for f in faults))
    what = f"{len(faults)} {FAULTS[tier][len(faults) != 1]}"
    # `ledger.py new` refuses a title that names a file, and a folder whose name reads as code
    many = "one file" if len(paths) == 1 else f"{len(paths)} files"
    folders = {os.path.dirname(p) for p in paths}
    around = os.path.commonpath(folders)   # the folder that holds them all; "" is the repo's top
    unnamed = "one folder" if len(folders) == 1 else f"{len(folders)} folders"
    named = (around or "the top folder") if len(folders) == 1 else unnamed + (f" in {around}" if around else "")
    title = f"Cure {what} in {many} of {named}"
    if any(p.refuse for p in person_text.title_problems(title)):
        title = f"Cure {what} in {many} of {unnamed}"
    if turn_on and tier == "checker":
        title = f"Turn the type checker on, and record its {what}"
    elif turn_on:
        title = f"Turn the {tier} tier on, and cure its {what} in the same pull request"
    return {"title": title, "tier": tier, "priority": "Medium" if tier == "bug" else "Low", "paths": paths, "count": len(faults)}


def tally(new: Iterable[Fault], recorded: Iterable[Fault]) -> dict[str, int]:
    return {"new": len(list(new)), "recorded": len(list(recorded))}


def by_rule(new: list[Fault], recorded: list[Fault]) -> dict:
    """One step's counts, as --json gives them."""
    return {**tally(new, recorded), "rules": {c: tally((f for f in new if f.code == c), (f for f in recorded if f.code == c))
                                              for c in sorted({f.code for f in [*new, *recorded]})}}


def measure_types(tool: Ruff, trusted: bool, paths: list[str], out: dict, remarks: list[str]) -> tuple[list[Fault], list[Fault]] | None:
    """The type checker's (new, recorded) errors in these files; None where it cannot run, with a remark that says why."""
    checker = Basedpyright(tool, trusted)
    try:
        version = checker.check_version()
        new, recorded, lost = checker.located([f for f in checker.paths() if f in set(paths)])
    except CannotRun as e:
        remarks.append(f"the type checker was left out: {e.line}")
        return None
    out["tools"][cadence_config.CHECKER] = version
    if lost:
        config = checker.read_config()
        remarks.append(f"{len(lost)} import(s) were not found, so the type errors of what they give are not counted: "
                       + checker.not_found(lost, config[1] if config else {})
                       + ("" if trusted else "; `--repo-config` reads the repo's own `.venv`, and runs its Python to do so"))
    return new, recorded


@dataclass
class JsMeasure:
    """What --measure finds of JavaScript and TypeScript."""
    new: list[Fault] = field(default_factory=list)
    recorded: list[Fault] = field(default_factory=list)
    tiers: dict[str, str] = field(default_factory=dict)       # each rule's tier
    whole: bool = True                                        # whether every file of a language the set covers was read

    def of(self, tier: str) -> tuple[list[Fault], list[Fault]]:
        return [f for f in self.new if self.tiers[f.code] == tier], [f for f in self.recorded if self.tiers[f.code] == tier]


def measure_js(root: str, held: dict[str, dict], lint: dict, trusted: bool, inside: Callable[[str], bool], out: dict, remarks: list[str]) -> JsMeasure:
    """Measure JavaScript and TypeScript into `out`. ESLint's config is a program of the repo's, so it is run only where `trusted`."""
    spec = held.get(Eslint.language)
    js = Eslint(root, spec or {"rule": {}}, lint)
    here = {language: [f for f in js.listed if f.endswith(endings) and inside(f)] for language, endings in JS_LANGUAGES.items()}
    here = {language: files for language, files in here.items() if files}
    remarks += js.compiler_lines(inside)
    if not here or not spec:
        out["languages"].update({language: {"measured": False, "why": f"the set {lint['set']} has no file for it"} for language in here})
        return JsMeasure()
    found = JsMeasure(tiers={Eslint.BROKEN: "bug", **{c: r["tier"] for c, r in spec["rule"].items()}})
    why = js.why_not() or (None if trusted else "its ESLint config is a program of this repo's: `--measure --repo-config` runs it, for code you trust")
    if why is None:
        try:
            found.new, found.recorded = js.measured(inside)
            out["tools"][Eslint.name] = js.version
        except CannotRun as e:
            why = e.line
    if why is not None:
        out["languages"].update({language: {"measured": False, "why": why} for language in here})
        return JsMeasure(whole=False)
    found.whole = not any(inside(f) for f in js.not_read())
    remarks += js.unread_line() if not found.whole else []
    shown = [t for t in cadence_config.LINT_TIERS if t in found.tiers.values()]
    for language in here:
        steps = {t: tuple([f for f in part if f.path.endswith(JS_LANGUAGES[language])] for part in found.of(t)) for t in shown}
        out["languages"][language] = {"measured": True, "tiers": {t: by_rule(*steps[t]) for t in shown}, "files": by_file(steps)}
    return found


def by_file(steps: dict) -> list[dict]:
    """A row for each path and step with a fault, as --json gives them; `steps` holds each step's (new, recorded)."""
    counts = {t: (Counter(f.path for f in a), Counter(f.path for f in b)) for t, (a, b) in steps.items()}
    return [{"path": path, "tier": t, "new": a[path], "recorded": b[path]} for path in sorted({f.path for a, b in steps.values() for f in [*a, *b]})
            for t, (a, b) in counts.items() if a[path] or b[path]]


def advise_checker(spec: dict, own: dict | None, share: dict | None, remarks: list[str]) -> str:
    """`on` where the set holds the type checker and most of what it reads has its hints, or it is on already."""
    if cadence_config.CHECKER not in spec["tool"]:
        return "off"
    if own and own["type-checker"] == "on" or not share or share["typed"] * 100 >= share["total"] * ENOUGH_TYPED:
        return "on"
    remarks.append(f"the type checker is offered, and off: fewer than {ENOUGH_TYPED}% of the functions have every hint. `type-checker = \"on\"` turns it on all the same")
    return "off"


def measured_set(root: str, generation: str | None) -> tuple[dict | None, dict[str, dict], dict]:
    """(the repo's own [lint] or None, the files of the set to measure with, by language, the settings to measure with:
    every tier, whatever the repo has on)."""
    try:
        own = cadence_config.lint_settings([(cadence_config.REPO_FILE, cadence_config.load(os.path.join(root, cadence_config.REPO_FILE)) or {})])
    except cadence_config.ConfigError as e:
        raise CannotRun("settings", str(e)) from None
    try:
        name = generation or (own["set"] if own and own["set"] != "none" else cadence_config.lint_generations()[-1])
        held = cadence_config.lint_generation(name)
        lint = own or cadence_config.lint_table(cadence_config.REPO_FILE, {"set": name})
    except cadence_config.ConfigError as e:
        raise CannotRun("", str(e)) from None
    return own, held, {**lint, "set": name, "tiers": list(cadence_config.LINT_TIERS)}


@dataclass
class PyMeasure:
    """What --measure finds of Python: ruff's faults, and the type checker's (new, recorded) where it ran."""
    new: list[Fault] = field(default_factory=list)
    recorded: list[Fault] = field(default_factory=list)
    types: tuple[list[Fault], list[Fault]] | None = None


def measure_python(tool: Ruff, checked: bool, trusted: bool, inside: Callable[[str], bool], out: dict, remarks: list[str]) -> PyMeasure:
    """Measure Python into `out`, its counts left to the caller."""
    if not tool.has_code():
        return PyMeasure()
    report = tool.run()
    out["tools"]["ruff"] = tool.version
    remarks += [*(line for _, line in report.refused), *report.notes]
    if any(key == "per-file-ignore" for key, _ in report.refused):
        remarks.append("turn each per-file ignore above into a drop with its reason, in `[lint.drop]`: `\"<code> @ <glob>\" = \"<why>\"`")
    files = [f for f in tool.files if inside(f)]
    found = PyMeasure([f for f in report.faults if inside(f.path) and tool.tier_of(f.code)], [f for f in tool.held if inside(f.path)])
    if files:
        typed, total, unread = tool.typed_share(files)
        unread += [f.path for f in found.new if f.code in ("invalid-syntax", "E902")]
        remarks += [f"{path}: it cannot be parsed, so its functions are not in the typed share" for path in sorted(set(unread))]
        out["languages"][Ruff.language] = {"measured": True, "tiers": {}, "files": [], "typed_share": {"typed": typed, "total": total}}
        if checked and cadence_config.CHECKER in tool.spec["tool"] and any(f.endswith((".py", ".pyi")) for f in files):
            found.types = measure_types(tool, trusted, files, out, remarks)
    return found


def worklist(steps: dict[str, tuple[list[Fault], list[Fault]]], js: JsMeasure, worked: list[str]) -> list[dict]:
    """The clean-up's entries: the pieces of each step that is worked, then the whole of each that is to be turned on."""
    both = {t: ([*a, *b], [f for part in js.of(t) for f in part]) for t, (a, b) in steps.items()}   # a piece holds one tool's faults
    entries = [entry(t, piece) for t in worked for faults in both[t] for piece in pieces(faults)]
    return entries + [entry(t, sorted([*a, *b]), turn_on=True) for t, (a, b) in both.items() if t not in worked and (a or b)]


def measure(root: str, generation: str | None, part: str, checked: bool, trusted: bool) -> tuple[dict, list[str]]:
    """(what --json prints, the remarks beside it), over the files under `part`, "." for all. `checked`: the type checker's
    errors too; `trusted`: the Python of the repo's own `.venv` may be run for them."""
    own, held, lint = measured_set(root, generation)
    spec = held[Ruff.language]
    tool = Ruff(root, spec, lint, measuring=True)

    def inside(path: str) -> bool:
        return part in (".", path) or path.startswith(part + "/")

    out: dict = {"schema": 1, "set": lint["set"], "tools": {}, "languages": {}}
    remarks: list[str] = []
    py = measure_python(tool, checked, trusted, inside, out, remarks)
    steps: dict[str, tuple[list[Fault], list[Fault]]] = {
        t: ([f for f in py.new if tool.tier_of(f.code) == t], [f for f in py.recorded if tool.tier_of(f.code) == t]) if t != "checker" else py.types or ([], [])
        for t in STEPS}
    tiers = {t: steps[t] for t in cadence_config.LINT_TIERS}
    if Ruff.language in out["languages"]:
        python = out["languages"][Ruff.language]
        python["tiers"] = {t: by_rule(a, b) for t, (a, b) in tiers.items()}
        if py.types:
            python["checker"] = by_rule(*py.types)
        python["files"] = by_file(steps)
    js = measure_js(root, held, lint, trusted, inside, out, remarks)
    taken = own["tiers"] if own and own["set"] != "none" else []
    on = [t for t, (a, b) in tiers.items() if t in ALWAYS_ON or t in taken or js.whole and not any([a, b, *js.of(t)])]
    checker = advise_checker(spec, own, out["languages"].get(Ruff.language, {}).get("typed_share"), remarks)
    worked = [t for t in STEPS if t in on or t == "checker" and checker == "on"]
    out["recommend"] = {"tiers": on, "type_checker": checker, "entries": worklist(steps, js, worked)}
    stops = tool.would_stop(on) if "ruff" in out["tools"] else None
    if part != ".":
        remarks.append(f"only {part} was counted, so what is recommended is for it alone")
    return out, [*remarks, *filter(None, [stops, quiet_first(tool)])]


def quiet_first(tool: Ruff) -> str | None:
    """What the repo's own ruff config needs before the set's first excuse. A repo with no Python yet may have no ruff
    either, and that fails no measure: it is told how to install it."""
    try:
        if not tool.has_code():
            tool.check_version()
        cure = tool.own_unused(tool.read_config())
    except CannotRun as e:
        if tool.has_code():
            raise
        return f"before the first Python file: {e.line}"
    return f"before the first excuse or `--baseline`: {cure}" if cure else None


def show_language(language: str, said: dict, every_file: bool) -> None:
    """One language's counts: by step and rule, by file, and the share of its functions with every hint."""
    if not said["measured"]:
        print(f"\n{language}: not measured: {said['why']}")
        return
    print(f"\n{language:<16}{'new':>8}{'recorded':>10}")
    shown_steps = {**said["tiers"], **({"checker": said["checker"]} if "checker" in said else {})}
    for tier, t in sorted(shown_steps.items(), key=lambda s: STEPS.index(s[0])):
        print(f"{tier:<16}{t['new']:>8}{t['recorded']:>10}")
        for code, n in t["rules"].items():
            print(f"  {code:<14}{n['new']:>{max(1, 22 - max(14, len(code)))}}{n['recorded']:>10}")
    show_files(said["files"], every_file)
    if "typed_share" in said:
        typed, total = said["typed_share"].values()
        print(f"\ntyped share: {f'{typed} of {total} functions ({typed / total:.0%})' if total else 'no functions'}")


def show_files(rows: list[dict], every_file: bool) -> None:
    """The files with the most faults, or every one that has any."""
    files: dict[str, list[dict]] = {}
    for row in rows:
        files.setdefault(row["path"], []).append(row)
    most = sorted(files, key=lambda p: (-sum(r["new"] + r["recorded"] for r in files[p]), p))
    shown = most if every_file else most[:20]
    if shown:
        print(f"\nfiles, by faults new + recorded{'' if len(shown) == len(most) else f' (20 of {len(most)}: --files lists them all)'}")
    for path in shown:
        print(f"  {path}: " + ", ".join(f"{r['tier']} {r['new']}+{r['recorded']}" for r in files[path]))


def show_measure(found: dict, remarks: list[str], every_file: bool) -> None:
    print(f"lint.py --measure: set {found['set']}{''.join(f'; {t} {v}' for t, v in found['tools'].items())}")
    if not found["languages"]:
        print("no code here that a set covers")
    for language, said in found["languages"].items():
        show_language(language, said, every_file)
    advice = found["recommend"]
    print(f"\nrecommended, in {cadence_config.REPO_FILE}'s [lint]: tiers = \"{', '.join(advice['tiers'])}\", type-checker = \"{advice['type_checker']}\"")
    if advice["entries"]:
        print("the clean-up, in order:")
    for e in advice["entries"]:
        where = f" ({e['paths'][0]})" if len(e["paths"]) == 1 else ""
        print(f"  {e['priority']}: {e['title']}{where}")
    if remarks:
        print("\n" + "\n".join(remarks))


def measure_repo(root: str, a: argparse.Namespace) -> int:
    at, top = os.path.abspath(os.path.join(a.repo or ".", a.measure)), os.path.realpath(root)
    # a link in the repo is counted under its own name; one from outside it, to the repo, is the repo
    part = os.path.relpath(os.path.join(os.path.realpath(os.path.dirname(at)), os.path.basename(at)), top)
    if part.startswith(".."):
        part = os.path.relpath(os.path.realpath(at), top)
    found, remarks = measure(root, a.generation, part if a.measure else ".", not a.no_checker, a.repo_config)
    if a.json:
        print("\n".join(remarks), end="\n" if remarks else "", file=sys.stderr)
        print(json.dumps(found, indent=2))
    else:
        show_measure(found, remarks, a.files)
    return 0


# ---- the clean-up ----------------------------------------------------------------------------------------

CLEAN_UP = ("Clean-up", "lint")          # the header field that marks its ledger entry
STALLED_DAYS = 30                        # how long one may be open before the sweep names it; --help and procedures/stranded-work.md say it too


@dataclass
class Books:
    """What the clean-up reads of the repo's ledger."""
    path: str = ""                                            # the directory; "" where no entry can be read
    why: str = ""                                             # and then why not
    text: str = ""
    archive: str = ""
    entries: list[dict] = field(default_factory=list)         # the open ones, as ledger.py reads them
    declared: dict[str, list[str]] = field(default_factory=dict)   # the values its `Fields:` line gives each field
    one_file: bool = False                                    # there is a ledger, and it is one file

    @staticmethod
    def read(root: str) -> Books:
        import ledger  # the ledger's reader, wanted by the clean-up alone
        path = os.path.join(root, ledger.LEDGER_DIR_REL)
        if not os.path.isdir(path):
            one = os.path.isfile(os.path.join(root, ledger.LEDGER_REL))
            return Books(why=f"the ledger is one file, {ledger.LEDGER_REL}" if one else "there is no ledger here", one_file=one)
        io = ledger.fs_io()
        text, archive = ledger.read_pair(path, None, io)
        broken = ledger.v2_unread(path, io) or ledger.LB.version_problem(text or "")
        if broken:
            raise CannotRun("", f"{ledger.LEDGER_DIR_REL} cannot be read: {broken}")
        found = ledger.pickable(text or "", archive)
        return Books(path, "", text or "", archive, found["entries"], found["declared"])

    def clean_ups(self) -> list[dict]:
        """The open clean-up entries, the oldest id first."""
        name, value = CLEAN_UP
        return sorted((e for e in self.entries if value_of(e, name) == value), key=lambda e: int(e["id"].partition("-")[2]))

    def usual_fields(self) -> list[tuple[str, str]]:
        """The Type and Owner the repo's open build entries carry most, and their Kind, so that whoever takes those takes this."""
        builds = [e for e in self.entries if value_of(e, "Kind") == "build"]
        owners = Counter(value_of(e, "Owner") for e in builds)
        types = Counter(e["type"] for e in builds)   # derived: an entry with none is debt
        return [("Type", types.most_common(1)[0][0] if types else "debt"),
                ("Owner", owners.most_common(1)[0][0] if owners else ""),
                ("Kind", "build")]


def value_of(e: dict, name: str) -> str:
    """An entry's field as the ledger's readers take it: its first word, in lower case; "" where it has none."""
    import ledger
    return ledger.LB.first_word(e["fields"].get(ledger.LB.field_key(name)))


def clean_up_entry(spec: dict, lint: dict, held: list[Fault], tier: str, piece: list[Fault], books: Books
                   ) -> tuple[str, list[tuple[str, str]], list[tuple[str, str]]]:
    """(title, header fields, sections) of the entry that files this piece."""
    import ledger
    head = entry(tier, piece)
    rows: dict[str, dict[str, list[int]]] = {}
    for f in piece:
        rows.setdefault(f.path, {}).setdefault(f.code, []).append(f.row)
    where = [f"- `{path}`: " + "; ".join(f"{code} on line{'s' * (len(at) > 1)} {', '.join(map(str, at))}" for code, at in sorted(codes.items()))
             for path, codes in rows.items()]
    cures = []
    for code in sorted({f.code for f in piece}):
        text = text_for(code, spec) or {}
        said = " ".join(filter(None, [text.get("lead"), f"Cure: {text['cure']}" if "cure" in text else ""]))
        cures.append(f"- {code}: {said or f'`ruff rule {code}` explains it.'}")
    named = not CODE_RE.fullmatch(piece[0].code)   # a rule of ESLint's; a piece holds one tool's faults
    typed = tier == "checker"
    place = f"in {TYPES_RECORD}" if typed else f"in {SUPPRESSIONS}, a count for each file and rule," if named else "on its line"
    why = (f"This repo took the lint set {lint['set']} when its code already held faults. Each was recorded {place} and fails nothing, "
           f"so it stays until somebody cures it (cadence.md §4.12.14). This is the next piece; the faults on record when it was cut: {len(held)}.")
    hints = "A function whose code you change needs its type hints too, where they are recorded as missing."
    fix = "\n".join([f"Cure these recorded faults. The lines are those of {ledger._today(None)}.", "", *where, "", "What cures each rule:", "", *cures, "",
                     "Where a rule is wrong at a line, write `# pyright: ignore[<rule>] <why>` there, with a real reason. " + hints if typed else
                     "Where a rule is wrong at a line, write `// eslint-disable-next-line <rule> -- <why>` above it, with a real reason." if named else
                     "Where a rule is wrong at a line, take the `[cadence-baseline: …]` marker off it and write a real reason after the "
                     "excuse's codes. " + hints])
    done = ("each fault above is cured, or excused with a real reason where the rule is wrong there; `lint.py --fix-stale` has taken the "
            f"{'cured ones out of the record' if typed or named else 'markers of the cured ones away'}; and, unless nothing is recorded any more, the same pull request files the next clean-up entry, "
            "which `lint.py --next` prints.")
    sections = [("Why", why), ("Fix", fix), ("Done when", done)]
    fields = [("Priority", head["priority"]), *books.usual_fields(), CLEAN_UP, ("Location", "; ".join(head["paths"]))]
    try:
        trial = ledger.LB.entry_text(ledger.I.spell(1), head["title"], fields, sections)
    except ledger.LB.Refused as e:   # a path an entry cannot hold
        raise CannotRun("", f"the next piece ({some(head['paths'])}) cannot be written as a ledger entry: {e}") from None
    if ledger.ungated_waits(trial, books.text + "\n" + books.archive):   # an Owner who is a person needs a gate, and this has none
        fields = [f for f in fields if f[0] != "Owner"]
    return head["title"], [f for f in fields if f[1]], sections


def filing(books: Books, title: str, fields: list[tuple[str, str]], sections: list[tuple[str, str]]) -> list[str]:
    """The lines that file the entry: a command for a shell, or, with no ledger it can write, the text to add by hand."""
    import ledger
    if not books.path:
        text = ledger.LB.entry_text(ledger.I.spell(1), title, [*fields, ("Added", str(ledger._today(None))), ("Status", "Open")], sections)
        return [f"{books.why}, so add this by hand, its id from `ledger_next_id.py` (cadence.md §2.10):", "",
                text.replace(f"## {ledger.I.spell(1)}:", "## TD-NNN:", 1).rstrip()]
    out = []
    missing = [f"`{n} = {v}`" for n, v in fields if n in ("Owner", "Kind", CLEAN_UP[0])
               and books.declared and v not in books.declared.get(ledger.LB.field_key(n), [])]
    if missing:
        out = [f"First put {' and '.join(missing)} on the `Fields:` line of {ledger.LEDGER_DIR_REL}/README.md, or the command is refused "
               "(cadence.md §2.12.1).", ""]
    command = ["python3", os.path.join(os.path.dirname(os.path.abspath(__file__)), "ledger.py"), "new", "--ledger", books.path, "--title", title]
    for name, value in fields:
        command += ["--field", f"{name}={value}"] if name == CLEAN_UP[0] else [f"--{name.lower()}", value]
    out += ["File it with:", "", "d=$(mktemp -d)"]
    given = ""
    for name, body in sections:
        part = name.lower().replace(" ", "-")
        out += [f"cat > \"$d/{part}\" <<'END'", body, "END"]
        given += f' --{part} "$d/{part}"'
    return [*out, f'{shlex.join(command)}{given}; r=$?; rm -rf "$d"; (exit $r)']


def check_clean_up(held: list[Fault], books: Books, title: str) -> int:
    """The sweep's one line; 1 where there is something for it to do."""
    import ledger
    count = f"recorded faults: {len(held)}"
    if not books.path:
        print(f"lint.py: stranded: {count}; {books.why}, so no clean-up entry can be read. The next piece: {title}; `lint.py --next` prints it")
        return 1
    found = books.clean_ups()
    if not found:
        print(f"lint.py: stranded: {count}, and no clean-up entry is open: file the one `lint.py --next` prints")
        return 1
    e = found[0]
    try:
        age = (date.fromisoformat(str(ledger._today(None))) - date.fromisoformat(value_of(e, "Added"))).days
    except ValueError:
        age = None
    waits = [*e["blocked_by"], *(f"its part {t}" for t in e["parts_open"])] if not e["pickable"] else []
    wrong = [f"waits on {', '.join(waits) or 'something ledger.py --pickable names'}"] if not e["pickable"] else []
    if age is None:
        wrong.append("has an Added that is no date")
    elif age > STALLED_DAYS:
        wrong.append(f"has been open over {STALLED_DAYS} days")
    said = f"{e['id']} ({e['priority']}{f', {age} days old' if age is not None else ''})"
    raised = f"; raise it: `ledger.py set {e['id']} --priority Medium`" if wrong and e["priority"].lower() == "low" else ""
    second = f"; {some([x['id'] for x in found[1:]])} is open beside it: close the newer, and file no next for it" if len(found) > 1 else ""
    if wrong or second:
        print(f"lint.py: stranded: {said} {' and '.join(wrong) or 'is open'}; {count}{raised}{second}")
        return 1
    print(f"lint.py: all is well: {said} is open; {count}")
    return 0


def no_piece(lint: dict, held: list[Fault], beside: list[str], books: Books) -> bool:
    """Whether there is no piece to cut, and then its one line: nothing is recorded, or the repo has turned the clean-up off
    (TD-425). `beside` is the ids of the clean-up entries still open."""
    if not held:
        off = [t for t in cadence_config.LINT_TIERS if t not in lint["tiers"]]
        print("lint.py: the clean-up is finished: no fault is recorded"
              + (f"; the tiers still off: {', '.join(off)}" if off else "")
              + (f"; {some(beside)} is still open: archive it" if beside else ""))
        return True
    if lint["clean-up"] == "on":
        return False
    more = ""
    if beside:
        more = (f"; {some(beside)} is still open: archive it with `ledger.py archive TD-n --dropped --why \"the clean-up was turned off\"`, "
                "or, where somebody is working it, finish it and file no next")
    elif books.one_file:
        more = f"; {books.why}, so an open clean-up entry there is not named"
    print(f"lint.py: the clean-up is turned off here: {' '.join(lint['clean-up-why'].split())}; recorded faults: {len(held)}{more}")
    return True


def all_recorded(root: str, tool: Ruff | None, js: Eslint | None, report: Report) -> list[Fault]:
    """Every fault on record, ruff's, the type checker's and ESLint's, each tool's record in force. `tool` is None where there is no Python."""
    held = tool.on_record() if tool else []
    types = types_on_record(root) if tool else []
    if types and tool and tool.lint["type-checker"] != "on":
        raise CannotRun("types-stale", f"{TYPES_RECORD}: the type checker is off, so none of this record is in force")
    counted = [Fault(path, 1, 1, code, "recorded") for path, rules in read_suppressions(root).items() for code, n in rules.items() for _ in range(n)]
    if counted and not (js and js.runs):
        raise CannotRun("suppressions-stale", f"{SUPPRESSIONS}: ESLint is not run here, so none of this record is in force")
    ran = {**({"ruff": tool.version} if tool else {}), **({cadence_config.CHECKER: ""} if types else {}), **({Eslint.name: ""} if counted else {})}
    if ran:
        check_record(root, ran, report)
    if report.refused:
        raise CannotRun(*report.refused[0])
    return [*held, *types, *counted]


def step_of(tool: Ruff, js: Eslint | None, code: str) -> str:
    """The step of the clean-up a recorded fault is in."""
    named = js.spec["rule"].get(code, {}).get("tier") if js else None
    return named or tool.tier_of(code) or "checker"


def next_piece(root: str, check: bool) -> int:
    """--next, and --next --check."""
    try:
        table = cadence_config.load(os.path.join(root, cadence_config.REPO_FILE)) or {}
    except cadence_config.ConfigError as e:
        raise CannotRun("settings", str(e)) from None
    if cadence_config.LINT_TABLE not in table:
        print(f"lint.py: {cadence_config.REPO_FILE} has no `[lint]`, so this repo has no clean-up")
        return 0
    lint = settings(root)
    if no_set(lint):
        return 0
    spec, tool, js = make_tools(root, lint)
    report = Report()
    held = all_recorded(root, tool if tool.has_code() else None, js, report)
    books = Books.read(root)
    beside = [e["id"] for e in books.clean_ups()]
    if no_piece(lint, held, beside, books):
        return 0
    steps = {t: [f for f in held if step_of(tool, js, f.code) == t] for t in STEPS}
    tier = next(t for t, faults in steps.items() if faults)
    # a piece holds one tool's faults, and a step ruff's first
    first = [f for f in steps[tier] if not js or f.code not in js.spec["rule"]]
    if tier == "checker" and not check:
        first = Basedpyright(tool).find_recorded()
    elif not first and js and not check:
        first = [f for f in js.find_recorded() if step_of(tool, js, f.code) == tier]
    piece = next(pieces(first or steps[tier]))
    title, fields, sections = clean_up_entry(spec, lint, held, tier, piece, books)
    if check:
        return check_clean_up(held, books, title)
    print(f"recorded faults: {len(held)} ({', '.join(f'{t} {len(f)}' for t, f in steps.items() if f)})")
    print(f"the next piece, {tier}: {title}")
    rows = Counter((f.path, f.code) for f in piece)
    for path in dict.fromkeys(f.path for f in piece):
        print(f"  {path}: {by_code(Counter({c: n for (p, c), n in rows.items() if p == path}))}")
    print("".join(f"{note}\n" for note in report.notes))
    if beside:
        print(f"{some(beside)} is open, and one is enough: file this in the pull request that closes it.\n")
    print("\n".join(filing(books, title, fields, sections)))
    return 0


def expand(families: list[str]) -> int:
    """The stable codes of each family, never a preview or removed one: what a new generation writes out."""
    tool = Ruff(os.getcwd(), {"rule": {}, "tool": {"ruff": {"install": "pip install ruff"}}}, {"drops": [], "tiers": []})
    for family in families:
        codes, said = tool.enabled("--select", family)
        if not codes:
            raise CannotRun("", f"{family}: {said.strip() or 'ruff holds no stable rule under it'}")
        for code, name in codes.items():
            print(f"{code}  {name}")
    return 0


def read_args(ap: argparse.ArgumentParser, argv: list[str]) -> argparse.Namespace:
    """The options, those that go together checked."""
    a = ap.parse_args(argv)
    if a.measure is None and (a.generation or a.files or a.json or a.no_checker or a.repo_config):
        ap.error("--set, --files, --json, --no-checker and --repo-config go with --measure")
    if a.base and (a.baseline or a.fix_stale or a.args or a.expand or a.measure is not None or a.next):
        ap.error("--base goes with a run, or with --fix-renames")
    if a.check and not a.next:
        ap.error("--check goes with --next")
    return a


def run_on(root: str, a: argparse.Namespace) -> int:
    if a.args:
        return print_args(root)
    if a.fix_renames:
        return fix_renames(root, a.base)
    return update(root, a.baseline) if a.baseline or a.fix_stale else lint_repo(root, a.base)


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    what = ap.add_mutually_exclusive_group()
    what.add_argument("--baseline", action="store_true")
    what.add_argument("--fix-stale", action="store_true")
    what.add_argument("--args", action="store_true")
    what.add_argument("--expand", nargs="+", metavar="FAMILY")
    what.add_argument("--fix-renames", action="store_true")
    what.add_argument("--measure", nargs="?", const="", metavar="PATH")
    what.add_argument("--next", action="store_true")
    ap.add_argument("--base", metavar="BRANCH")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--repo")
    ap.add_argument("--set", dest="generation", metavar="GENERATION")
    ap.add_argument("--files", action="store_true")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--no-checker", action="store_true")
    ap.add_argument("--repo-config", action="store_true")
    a = read_args(ap, argv)
    try:
        if a.expand:
            return expand(a.expand)
        start = os.path.join(a.repo or ".", a.measure or "")
        if a.measure and not os.path.exists(start):
            raise CannotRun("", f"{start}: no such file or folder")
        root = cadence_config.repo_root(os.path.dirname(start) or "." if os.path.isfile(start) else start)
        if root is None:
            raise CannotRun("", f"{a.repo or a.measure or 'the current directory'} is not in a git repository")
        named = os.fsencode(root).decode("utf-8", "replace")
        refuse_unnameable(named, named)
        if a.measure is not None:
            return measure_repo(root, a)
        if a.next:
            return next_piece(root, a.check)
        return run_on(root, a)
    except CannotRun as e:
        with redirect_stdout(sys.stderr if a.json else sys.stdout):   # a program reads no half answer
            refuse([(e.key, line) for line in e.line.splitlines()] if e.key in ("settings", "checker-config") else [(e.key, e.line)])
            print(f"\nlint.py: {'nothing was written' if a.baseline or a.fix_stale or a.fix_renames else 'not measured' if a.measure is not None else 'not checked'}")
        return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
