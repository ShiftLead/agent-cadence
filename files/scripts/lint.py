#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/lint.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""Run the recommended lint set a repo has taken, and say how to cure what fails (TD-317, cadence.md §4.12.13).

    lint.py                     run the set over this repo; each rule that fails is taught once, after the faults
    lint.py --args              print the commands it would run, for a person or an editor, and run nothing
    lint.py --expand <family>…  the stable codes the installed ruff holds of each family, for writing a new set
    --repo DIR                  DIR's repo instead of the current directory's

It writes nothing. A repo takes a set in docs/cadence.toml (`cadence_config.py --check` checks the table):

    [lint]
    set = "2026-12"       # the generation, files/lint/<language>-<set>.toml here; or "none", with `none-why`
    tiers = "all"         # or by name: bug, dead, types, complexity, style, format; left out, all but format
    type-checker = "off"  # no type checker is run yet
    exempt = ["tests/**", "**/test_*.py", "**/conftest.py"]   # no `types` and no `complexity` here (the default)
    skip = []             # never read: vendored code
    [lint.drop]           # a code of the set turned off, and why; or in the files a glob names alone
    "B008" = "FastAPI's Depends() is a call in a default by design"
    "F401 @ **/__init__.py" = "a package's re-exports"

The globs are ruff's: `**` is any depth, `*` stops at `/`.

What decides, between the set and the repo's own ruff config (ruff.toml, .ruff.toml or pyproject.toml at the root):
    - The set's codes, and the settings its file holds (a complexity of 10), win over the config's.
    - `extend-select` is what the repo runs beyond the set, or of a tier it keeps off. A drop wins over it.
    - `select` is the editor's alone. So is `ignore`: one naming a code that is on gets a warning.
    - `per-file-ignores` and `extend-per-file-ignores` naming a code that is on fail: a drop gives the reason.
    - A second ruff config that git tracks fails, unless `skip` covers it: ruff obeys the nearest one.
    - The rest (line length, `exclude`, the Python version) is the repo's.
    - With no config at the root ruff is run as if there were none anywhere, so that one above the repo, or the
      person's own, never decides; the Python version is then `requires-python`'s.
RUF100, an excuse that excuses nothing, always runs. An excuse for a code this run does not ask about is left alone, and
with the `dead` tier off only an excuse the baseline wrote (`[cadence-baseline: …]`) is reported.
Notebooks are not read, since an excuse cannot be written into one, and the format check leaves Markdown out.

Exit codes: 0 passed, or the repo takes no set, or has no code; 1 faults, or a ruff config that would hide some;
2 not checked: no `set`, settings that cannot be read, ruff missing, too old, or without a code of the set.
Needs Python >= 3.11 (tomllib). Stdlib only.
"""

from __future__ import annotations

import argparse
import io
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tokenize
from dataclasses import dataclass, field

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cadence_config

TEACHING = ("lead", "why", "cure", "example", "excuse-when")   # a text's keys, in the order they are printed
MARKER_RE = re.compile(r"\[cadence-baseline: [^\]]*\]")        # the excuse a baseline writes (TD-331)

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
        "lead": "Install the linter this repo's set needs.",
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
    "invalid-syntax": {
        "lead": "Make the file one that Python can parse.",
        "why": "no rule can read it, so nothing else in it was checked, and no excuse can cover this."},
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


class CannotRun(Exception):
    """The tool, or its config, stops the run: a key of OWN ("" for a line that says it all), and the line."""

    def __init__(self, key: str, line: str) -> None:
        super().__init__(line)
        self.key, self.line = key, line


def git_files(root: str, *args: str) -> list[str]:
    p = subprocess.run(["git", "-C", root, "ls-files", "-z", *args], capture_output=True, text=True, check=False)
    if p.returncode:
        raise CannotRun("", f"git ls-files failed: {p.stderr.strip()}")
    return sorted({f for f in p.stdout.split("\0") if f})


# ---- ruff ------------------------------------------------------------------------------------------------
# All that is ruff's own is in this part: its arguments, its output, its excuses and its config. The rest of the
# script sees a Report, so that another tool can be added beside it.

CONFIG_NAMES = (".ruff.toml", "ruff.toml", "pyproject.toml")   # in the order ruff looks for them
ENABLED_RE = re.compile(r"linter\.rules\.enabled = \[(.*?)\]", re.S)
CODE_RE = re.compile(r"\b[A-Z]+[0-9]+\b")
UNREAD = ["*.ipynb"]                     # what the set never reads; the format check leaves *.md out too


def toml_value(v: object) -> str:
    """A bool, a number, a string, or a list or table of strings, as TOML on one line."""
    if isinstance(v, dict):
        return "{" + ", ".join(f"{json.dumps(k)} = {toml_value(x)}" for k, x in v.items()) + "}"
    return json.dumps(v)


@dataclass
class RuffConfig:
    """What this script needs of the repo's own ruff config, its `extend` chain followed."""
    name: str | None = None                                   # the root's config; None: there is none
    extend_select: list[str] = field(default_factory=list)
    ignore: list[tuple[str, str, list[str]]] = field(default_factory=list)               # (file, key, codes)
    per_file: list[tuple[str, str, str, list[str]]] = field(default_factory=list)        # (file, key, glob, codes)


class Ruff:
    language = "python"

    def __init__(self, root: str, spec: dict, lint: dict) -> None:
        self.root, self.spec, self.lint = root, spec, lint
        self.rules = {c: r["tier"] for c, r in spec["rule"].items()}
        self.dropped = {c for c, glob, _ in lint["drops"] if glob is None}
        self.asked = {c for c, t in self.rules.items() if t in lint["tiers"]} - self.dropped | {cadence_config.LINT_ALWAYS}

    def run(self) -> Report:
        """Run the set over the repo."""
        self.version = self.check_version()
        self.check_codes()
        report = Report()
        config = self.read_config()
        on, extended = self.codes_on(config)
        self.check_ignores(config, on, report)
        self.check_one_config(config, report)
        books = self.outside_skip(git_files(self.root, "-co", "--exclude-standard", "--", "*.ipynb"))
        if books:
            report.notes.append(f"{len(books)} notebook(s) not read ({books[0]}…): an excuse cannot be written into one")
        all_stale = "dead" in self.lint["tiers"] or cadence_config.LINT_ALWAYS in extended
        if not self.reads_any(config):
            report.notes.append("warning: ruff found no file to read: if there is code here, `[lint] skip` or the ruff config leaves it out")
        found = self.ask(["check", "--no-cache", "--output-format", "json", *self.check_args(config), "."])
        report.faults = [f for f in map(self.judge_excuse, found) if f and (all_stale or not self.is_authors_stale(f))]
        if "format" in self.lint["tiers"]:
            seen = {f.path for f in report.faults if f.code == "invalid-syntax"}
            found = self.ask(["format", "--check", "--no-cache", "--output-format", "json", *self.format_args(config), "."])
            report.faults += [f for f in found if f.path not in seen]
        return report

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
            target = self.requires_python()
            out += ["--isolated", *(["--config", f"target-version = {toml_value(target)}"] if target else [])]
        return out

    def format_args(self, config: RuffConfig) -> list[str]:
        return self.base_args(config, [*UNREAD, "*.md"])

    def check_args(self, config: RuffConfig) -> list[str]:
        # A config's `fix` or `fix-only` would rewrite the files and report what is left, so a fault would pass.
        out = ["--no-fix", "--no-fix-only", "--select", ",".join(sorted(self.asked))]
        if config.extend_select:
            out += ["--extend-select", ",".join(config.extend_select)]
        if self.dropped:
            out += ["--ignore", ",".join(sorted(self.dropped))]
        for key, value in self.spec["setting"].items():
            out += ["--config", f"{key} = {toml_value(value)}"]
        off: dict[str, set[str]] = {}
        for glob in self.lint["exempt"]:
            off.setdefault(glob, set()).update(c for c, t in self.rules.items() if t in ("types", "complexity"))
        for code, glob, _ in self.lint["drops"]:
            if glob is not None:
                off.setdefault(glob, set()).add(code)
        if off:
            out += ["--config", f"lint.extend-per-file-ignores = {toml_value({g: sorted(c) for g, c in off.items()})}"]
        return out + self.base_args(config, UNREAD)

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

    def ask(self, args: list[str]) -> list[Fault]:
        p = self.call(*args)
        try:
            found = json.loads(p.stdout)
            # `ruff format` exits 2 for a file it cannot parse and reports it like any other fault; any other 2 is a failed run.
            if p.returncode not in (0, 1) and not any(d["code"] == "invalid-syntax" for d in found):
                raise ValueError
        except ValueError:
            said = p.stderr.strip() or p.stdout.strip()[:500] or "it said nothing"
            raise CannotRun("", f"ruff {args[0]} failed (exit {p.returncode}): {said}") from None
        return [Fault(os.path.relpath(d["filename"], self.root), (d["location"] or {}).get("row", 1),
                      (d["location"] or {}).get("column", 1), d["code"] or "invalid-syntax", d["message"]) for d in found]

    def check_version(self) -> str:
        p = self.call("--version")
        m = re.search(r"\d+\.\d+\.\d+", p.stdout)
        if p.returncode or not m:
            raise CannotRun("", f"`ruff --version` gave no version (exit {p.returncode}): {(p.stderr or p.stdout).strip()}")
        tool = self.spec["tool"]["ruff"]
        if [int(n) for n in m[0].split(".")] < [int(n) for n in tool["least"].split(".")]:
            raise CannotRun("tool-missing", f"ruff {m[0]} is older than {tool['least']}, the least this set needs: {tool['install']}")
        return m[0]

    def enabled(self, *args: str) -> tuple[dict[str, str], str]:
        """({code: name} for the rules ruff would run under these arguments alone, what it said on stderr). Empty
        when ruff refuses them."""
        p = self.call("check", "--isolated", *args, "--show-settings", os.path.abspath(__file__))
        if p.returncode:
            return {}, p.stderr
        m = ENABLED_RE.search(p.stdout)
        if not m:
            raise CannotRun("", f"`ruff check --show-settings` no longer lists its rules as this script reads them (exit {p.returncode})")
        return {c: n for n, c in re.findall(r"(\S+) \(([A-Z]+[0-9]+)\)", m[1])}, p.stderr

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

    def reads_any(self, config: RuffConfig) -> bool:
        """Whether ruff finds a file of code here; it lists the TOML files it reads beside them."""
        p = self.call("check", *self.check_args(config), "--show-files", ".")
        return p.returncode != 0 or any(not line.endswith(".toml") for line in p.stdout.splitlines())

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

    def judge_excuse(self, f: Fault) -> Fault | None:
        """A RUF100 less its *non-enabled* codes, the excuses for rules this run did not ask about: they are no stale
        excuse here. None when it named nothing else; any other fault as it is."""
        m = re.search(r"\(([^()]*)\)$", f.message) if f.code == cadence_config.LINT_ALWAYS else None
        if not m:
            return f
        kinds = [k for k in m[1].split("; ") if not k.startswith("non-enabled: ")]
        return Fault(f.path, f.row, f.col, f.code, f"{f.message[:m.start()]}({'; '.join(kinds)})") if kinds else None

    def is_authors_stale(self, f: Fault) -> bool:
        """Whether this is a stale excuse a person wrote, not a baseline's. One that cannot be read is not."""
        if f.code != cadence_config.LINT_ALWAYS:
            return False
        try:
            with open(os.path.join(self.root, f.path), "rb") as fh:
                comment = next((t.string for t in tokenize.tokenize(io.BytesIO(fh.read()).readline)
                                if t.type == tokenize.COMMENT and t.start[0] == f.row), "")
        except (OSError, SyntaxError, tokenize.TokenError):
            return False
        return not MARKER_RE.search(comment)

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

    def requires_python(self) -> str | None:
        """ruff's name for the oldest Python the root's pyproject.toml supports, 3.7 at the least, which is the oldest
        ruff knows; None where it does not say."""
        path = os.path.join(self.root, "pyproject.toml")
        try:
            project = (cadence_config.load(path) or {}).get("project", {})
        except cadence_config.ConfigError as e:
            raise CannotRun("config-unreadable", f"pyproject.toml: {e}") from None
        spec = project.get("requires-python") if isinstance(project, dict) else None
        m = re.search(r"(?:>=|~=|==)\s*3\.(\d+)", spec) if isinstance(spec, str) else None
        return f"py3{max(int(m[1]), 7)}" if m else None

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
            out.extend_select, out.ignore = [], []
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
                report.refused.append(("per-file-ignore", f"{shown}{self.line_of(shown, glob)}: `{key}` turns off {some(hidden)} in {glob}"))
        for shown, key, selectors in config.ignore:
            hidden = sorted(self.covered(selectors, f"{shown}: {key}") & on)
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


# ---- the rest: any tool's faults --------------------------------------------------------------------------

def some(codes: list[str]) -> str:
    return ", ".join(codes[:5]) + (f" and {len(codes) - 5} more" if len(codes) > 5 else "")


def text_for(code: str, spec: dict) -> dict | None:
    """The teaching text of a code: its own, else its family's, the longest name that opens it. A family's letters
    are the code's own (`S` is not `SIM`'s). None for a code the set does not hold."""
    if code == "unformatted":
        return spec["format"]
    rule = spec["rule"].get(code)
    if rule is None:
        return OWN.get(code)
    if "lead" in rule:
        return rule
    letters = code.rstrip("0123456789")
    families = [f for f in spec["family"] if f.rstrip("0123456789") == letters and code.startswith(f)]
    return spec["family"][max(families, key=len)] if families else None


def teach(name: str, text: dict) -> list[str]:
    head = f"{name} — {text['lead']}" if name else text["lead"]
    return [head] + [f"  {k.replace('-', ' ')}: {text[k]}" for k in TEACHING[1:] if k in text]


def show(report: Report, spec: dict) -> None:
    faults = sorted(report.faults)
    for f in faults:
        print(f"{f.path}:{f.row}:{f.col}: {f.code} {f.message}")
    for code in sorted({f.code for f in faults}):
        text = text_for(code, spec)
        print("\n".join(["", *(teach(code, text) if text else
                               [f"{code} — not a rule of the set: this repo's own `extend-select` asks for it; `ruff rule {code}` explains it."])]))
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
        return cadence_config.lint_settings([(cadence_config.REPO_FILE, table)])
    except cadence_config.ConfigError as e:
        raise CannotRun("settings", str(e)) from None


def lint_repo(root: str, args_only: bool) -> int:
    lint = settings(root)
    if lint["set"] == "none":
        print(f"lint.py: this repo takes no lint set: {lint['none-why']}")
        return 0
    spec = cadence_config.lint_generation(lint["set"])[Ruff.language]
    tool = Ruff(root, spec, lint)
    if args_only:
        for command in tool.commands():
            print(shlex.join(command))
        return 0
    if not tool.has_code():
        print("lint.py: passed: no Python files here, so ruff was not run")
        return 0
    report = tool.run()
    show(report, spec)
    failed = bool(report.faults or report.refused)
    if failed:
        print()
    print(f"lint.py: {'failed: ' + str(len(report.faults) + len(report.refused)) + ' to cure' if failed else 'passed'} "
          f"(set {lint['set']}: {', '.join(lint['tiers'])}; ruff {tool.version})")
    return 1 if failed else 0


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


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--args", action="store_true")
    ap.add_argument("--expand", nargs="+", metavar="FAMILY")
    ap.add_argument("--repo")
    a = ap.parse_args(argv)
    if a.args and a.expand:
        ap.error("--args and --expand do not go together")
    try:
        if a.expand:
            return expand(a.expand)
        root = cadence_config.repo_root(a.repo or ".")
        if root is None:
            raise CannotRun("", f"{a.repo or 'the current directory'} is not in a git repository")
        return lint_repo(root, a.args)
    except CannotRun as e:
        refuse([(e.key, line) for line in e.line.splitlines()] if e.key == "settings" else [(e.key, e.line)])
        print("\nlint.py: not checked")
        return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
