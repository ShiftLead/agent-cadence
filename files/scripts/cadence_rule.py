#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/cadence_rule.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""One rule of cadence.md, printed by its number (TD-318, ADR 2026-12-17-role-guides-and-rule-pages).

    cadence_rule.py 4.8 §2.9 …   each rule's page; a rule with sub-rules then lists each one, its
                                 number and its lead
    cadence_rule.py --whole 4.8  the page and every sub-rule's page, for a reader sent to the whole rule
    cadence_rule.py 4            a section's rules, a number and lead a line, sub-rules indented
    cadence_rule.py              every section: its number and heading (`A` is the appendix)
    cadence_rule.py --sizes      every rule's number and its page's size in characters, a line each
    cadence_rule.py --check      the numbering's problems (a number used twice, a rule in another's
                                 section, a sub-rule away from its parent); exit 1 when there are any
    cadence_rule.py --guides --check   each line `- **§N.M** …` of a role's guide (guides/*.md beside the
                                 rulebook) that is not its rule's lead; exit 1 when there are any
    cadence_rule.py --guides --write   put each rule's lead on those lines, and touch nothing else;
                                 exit 1 when a line names no rule (it is left as it is)
    --file PATH                  read PATH in place of the cadence.md beside this script

A number with no rule exits 2 and prints its section's list, so the next call can be right. It reads
the one file (with --guides, the guides beside it too) and nothing else, and never the network.

The grammar, read here alone (every test calls this script rather than parse the file itself):
a rule line starts at column 0, outside a code fence, with `- **§N.M** ` or `- **§N.M.K** `, N a
section's number or `A`; a rule runs to the next rule line or heading (`##` or `###` at column 0,
outside a fence). A section runs from `## N. ` (or `## Appendix`, which is `A`) to the next `## `.
A rule's page is its own text, without its sub-rules, with trailing blank lines and the last newline
left out. Its lead is the `**…**` phrase directly after the number, without the markers; where there
is none, the start of its text, cut at 200 characters with `…`.
"""
from __future__ import annotations

import argparse
import glob
import os
import re
import sys

DEFAULT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "docs", "cadence.md")
RULE_RE = re.compile(r"^- \*\*§([0-9]+|A)((?:\.[0-9]+)+)\*\* ")
SECTION_RE = re.compile(r"^## (?:([0-9]+)\. (.*)|(Appendix)\b:?\s*(.*))$")
HEADING_RE = re.compile(r"^#{2,3} ")
FENCE_RE = re.compile(r"^[ \t]*(`{3,}|~{3,})(.*)$")
GUIDE_LINE_RE = re.compile(r"^- \*\*§((?:[0-9]+|A)(?:\.[0-9]+)+)\*\*(?: .*)?$")
LEAD_MAX = 200


class Rule:
    def __init__(self, number: str, section: str | None, line: int) -> None:
        self.number, self.section, self.line = number, section, line
        self.lines: list[str] = []

    @property
    def page(self) -> str:
        lines = list(self.lines)
        while len(lines) > 1 and not lines[-1].strip():
            lines.pop()
        return "\n".join(lines)

    @property
    def parent(self) -> str | None:
        return self.number.rsplit(".", 1)[0] if self.number.count(".") > 1 else None

    @property
    def lead(self) -> str:
        text = " ".join(RULE_RE.sub("", self.lines[0], count=1).split()
                        + " ".join(self.lines[1:]).split())
        m = re.match(r"\*\*(.+?)\*\*", text)
        if m:
            return m.group(1)
        return text if len(text) <= LEAD_MAX else text[:LEAD_MAX - 1] + "…"


def fence_step(fence: str, line: str) -> tuple[str, bool]:
    """(the open fence after LINE, whether LINE is a fence's own or inside one); FENCE is "" when none is open."""
    f = FENCE_RE.match(line)
    if fence:
        closes = f and f.group(1)[0] == fence[0] and len(f.group(1)) >= len(fence) and not f.group(2).strip()
        return ("" if closes else fence), True
    return (f.group(1), True) if f else ("", False)


def parse(text: str) -> tuple[dict[str, str], list[Rule]]:
    """(sections, rules): sections {number: heading} in order; rules [Rule] in the file's order."""
    sections, rules = {}, []
    section, cur, fence = None, None, ""
    for n, ln in enumerate(text.splitlines(), 1):
        fence, fenced = fence_step(fence, ln)
        if fenced:
            if cur:
                cur.lines.append(ln)
            continue
        if HEADING_RE.match(ln):
            cur = None
            if ln.startswith("## "):
                m = SECTION_RE.match(ln)
                section = None
                if m:
                    section = m.group(1) or "A"
                    sections[section] = (m.group(2) if m.group(1) else ln[3:]).strip()
            continue
        m = RULE_RE.match(ln)
        if m:
            cur = Rule(m.group(1) + m.group(2), section, n)
            cur.lines.append(ln)
            rules.append(cur)
            continue
        if cur:
            cur.lines.append(ln)
    return sections, rules


def problems(sections: dict[str, str], rules: list[Rule]) -> list[str]:
    out, seen = [], {}
    for r in rules:
        if r.number in seen:
            out.append(f"line {r.line}: §{r.number} is used again (first at line {seen[r.number]}): "
                       "a new rule takes the next free number (cadence.md §7.9)")
        seen.setdefault(r.number, r.line)
        if r.section != r.number.split(".")[0]:
            out.append(f"line {r.line}: §{r.number} stands in section {r.section or '(none)'}, not its own")
    for i, r in enumerate(rules):
        if r.parent is None:
            continue
        before = [p.number for p in rules[:i] if p.number.count(".") < r.number.count(".")]
        if not before or before[-1] != r.parent:
            out.append(f"line {r.line}: sub-rule §{r.number} does not follow its parent §{r.parent}")
    return out


def norm(arg: str) -> str:
    a = arg.strip().lstrip("§").rstrip(".")
    return a[:1].upper() + a[1:] if a[:1] in ("a", "A") else a


def section_list(sections: dict[str, str], rules: list[Rule], sec: str) -> str:
    out = [f"§{sec} {sections[sec]}"]
    for r in rules:
        if r.section == sec:
            out.append("  " * (r.number.count(".")) + f"§{r.number} {r.lead}")
    return "\n".join(out)


def all_sections(sections: dict[str, str]) -> str:
    return "\n".join(f"§{n} {h}" for n, h in sections.items())


def guides(path: str, rules: list[Rule], write: bool) -> int:
    """Compare each guide's rule lines with their rules' leads, or write the leads there. A guide's
    lines are a copy so that it can be read whole with no tool (cadence.md §7.9)."""
    by = {r.number: r for r in rules}
    files = sorted(glob.glob(os.path.join(os.path.dirname(os.path.abspath(path)), "guides", "*.md")))
    if not files:
        print(f"cadence_rule: no guides/*.md beside {path}", file=sys.stderr)
        return 2
    rc = 0
    for f in files:
        name = "guides/" + os.path.basename(f)
        with open(f, encoding="utf-8", newline="") as fh:
            old = fh.read()
        lines = old.split("\n")
        fence = ""
        for n, ln in enumerate(lines):
            fence, fenced = fence_step(fence, ln)
            m = None if fenced else GUIDE_LINE_RE.match(ln)
            if not m:
                continue
            num = m.group(1)
            if num not in by:
                print(f"{name}:{n + 1}: §{num} names no rule of cadence.md: give the line a rule's number (cadence.md §7.9)")
                rc = 1
                continue
            want = f"- **§{num}** {by[num].lead}"
            if ln == want:
                continue
            if write:
                lines[n] = want
            else:
                print(f"{name}:{n + 1}: §{num} is not its rule's lead, \"{by[num].lead}\": "
                      "run cadence_rule.py --guides --write (cadence.md §7.9)")
                rc = 1
        new = "\n".join(lines)
        if new != old:
            with open(f, "w", encoding="utf-8", newline="") as fh:
                fh.write(new)
            print(f"wrote {name}")
    return rc


def descendants(rules: list[Rule], number: str) -> list[Rule]:
    return [r for r in rules if r.number.startswith(number + ".")]


def _parse_args(argv: list[str] | None) -> argparse.Namespace:
    ap = argparse.ArgumentParser(description="Print a rule of cadence.md by its number.")
    ap.add_argument("numbers", nargs="*")
    ap.add_argument("--whole", action="store_true", help="print each sub-rule's page too")
    ap.add_argument("--sizes", action="store_true", help="every rule's number and page size")
    ap.add_argument("--check", action="store_true", help="the numbering's problems; exit 1 if any")
    ap.add_argument("--guides", action="store_true", help="with --check or --write: the guides' copied leads")
    ap.add_argument("--write", action="store_true", help="with --guides: write each rule's lead into the guides")
    ap.add_argument("--file", default=DEFAULT, help="the rulebook to read (default: the pinned cadence.md)")
    a = ap.parse_args(argv)
    if a.write and not a.guides:
        ap.error("--write goes with --guides")
    if a.guides and (a.check == a.write or a.numbers or a.sizes or a.whole):
        ap.error("--guides takes one of --check and --write, and no number")
    return a


def _rule_page(rules: list[Rule], rule: Rule, whole: bool) -> str:
    """One rule's page, then its sub-rules: each one's page too with `whole`, else a list of their leads."""
    subs = descendants(rules, rule.number)
    parts = [rule.page]
    if whole:
        parts += [s.page for s in subs]
    elif subs:
        depth = rule.number.count(".")
        parts.append("\n".join(["Sub-rules (read each by its number):"]
                               + ["  " * (s.number.count(".") - depth) + f"§{s.number} {s.lead}" for s in subs]))
    return "\n\n".join(parts)


def _page(sections: dict[str, str], rules: list[Rule], num: str, whole: bool) -> tuple[str, str | None]:
    """What to print for one number, and what is wrong with it: a number that names nothing gets the nearest list."""
    if not num:
        return all_sections(sections), "an empty number; the sections are:"
    if num in sections:
        return section_list(sections, rules, num), None
    rule = {r.number: r for r in rules}.get(num)
    if rule:
        return _rule_page(rules, rule, whole), None
    sec = num.split(".")[0]
    if sec in sections:
        return section_list(sections, rules, sec), f"no rule §{num} in cadence.md; section §{sec} has these:"
    return all_sections(sections), f"no rule or section §{num} in cadence.md; its sections are:"


def _print_numbers(sections: dict[str, str], rules: list[Rule], numbers: list[str], whole: bool) -> int:
    out, rc = [], 0
    for arg in numbers:
        page, wrong = _page(sections, rules, norm(arg), whole)
        out.append(page)
        if wrong:
            print(f"cadence_rule: {wrong}", file=sys.stderr)
            rc = 2
    print("\n\n".join(out))
    return rc


def main(argv: list[str] | None = None) -> int:
    a = _parse_args(argv)
    try:
        with open(a.file, encoding="utf-8") as fh:
            text = fh.read()
    except OSError as e:
        print(f"cadence_rule: cannot read {a.file}: {e.strerror}", file=sys.stderr)
        return 2
    sections, rules = parse(text)
    if a.guides:
        return guides(a.file, rules, a.write)
    if a.check:
        found = problems(sections, rules)
        for p in found:
            print(p)
        return 1 if found else 0
    if a.sizes:
        for r in rules:
            print(f"{r.number} {len(r.page)}")
        return 0
    if not a.numbers:
        print(all_sections(sections))
        return 0
    return _print_numbers(sections, rules, a.numbers, a.whole)


if __name__ == "__main__":
    sys.exit(main())
