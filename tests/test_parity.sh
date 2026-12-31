#!/usr/bin/env bash
# Parity pairs (cadence.md §7, TD-045): a format written in one place and parsed in another.
# Every other suite feeds its reader a HAND-TYPED fixture, so a format change on either
# side passes them all. This one takes the WRITER's own literal example — the line a
# session copies — and runs it through the READER's own regex, imported from the script.
# Change either side alone and this fails until both move.
#
# The registry of pairs is the table in files/docs/parity-pairs.md (cadence.md §7.9); a row there whose
# test column names this file has a case here, and case 0 checks the table says so.
#
# Offline, no git, no network: reads files in this repo only. HOME is a temp dir.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg"; mkdir -p "$HOME"

out=$(cd "$DC" && PYTHONPATH="$DC/files/scripts" python3 - <<'PY' 2>&1
import datetime as dt, re, sys
import nudge_user_attention as N, check_cadence as K, cadence_changes as C, list_sessions as L, ledger as LG

import cadence_rule as CR
PAGES = {r.number: r.page for r in CR.parse(open("files/docs/cadence.md", encoding="utf-8").read())[1]}
today = dt.date.today().isoformat()          # never a hardcoded calendar date (TD-24)
import os
# the seed's board and this repo's own: a v3 board's preamble is its directory's README.md (TD-263)
BOARD_READMES = ["files/docs/user_attention/README.md", "docs/user_attention/README.md"]
res = []
def check(name, cond, detail=""):
    res.append(("PASS" if cond else "FAIL") + ": " + name + ("" if cond else f" — {detail}"))

def fill(tmpl, **kw):
    """A writer's template with its placeholders filled the way a session fills them."""
    s = tmpl.replace("YYYY-MM-DD", today)
    for k, v in kw.items():
        s = s.replace(k, v)
    return s

def read(p):
    return open(p, encoding="utf-8").read()

# --- 1) sweep stamps: the stranded-work procedure (writer, TD-093) -> SWEEP_RE / SWEEP_DEEP_RE / sweep_mode
skill = read("files/docs/procedures/stranded-work.md")
m = re.search(r"`(Swept: YYYY-MM-DD \([^`]*\))`", skill)
check("stranded-work procedure states the Swept: template", m, "no `Swept: YYYY-MM-DD (...)` literal")
if m:
    for mode in ("quick", "deep"):
        line = fill(m.group(1), **{"<host>": "testhost", "quick|deep": mode})
        g = N.SWEEP_RE.search(line)
        check(f"Swept: ({mode}) — SWEEP_RE reads the date", g and g.group("date") == today, line)
        check(f"Swept: ({mode}) — sweep_mode reads '{mode}'", g and N.sweep_mode(g.group("meta")) == mode, line)
m = re.search(r"`(Swept-deep: YYYY-MM-DD[^`]*)`", skill)
check("stranded-work procedure states the Swept-deep: template", m, "no `Swept-deep: YYYY-MM-DD` literal")
if m:
    g = N.SWEEP_DEEP_RE.search(fill(m.group(1)))
    check("Swept-deep: — SWEEP_DEEP_RE reads the date", g and g.group("date") == today, m.group(1))
check("the procedure's modes are the reader's SWEEP_MODES",
      set(N.SWEEP_MODES) == {"quick", "deep"} and "quick|deep" in skill, str(N.SWEEP_MODES))

# --- 2) the review comment: the cadence procedure (writer, TD-093) -> REVIEW_RE
cskill = read("files/docs/procedures/cadence.md")
lines = [l.strip() for l in cskill.splitlines() if l.strip().startswith("cadence-review:")]
check("cadence procedure shows a cadence-review: example", lines)
for l in lines:
    g = K.REVIEW_RE.match(l)
    check(f"REVIEW_RE reads the procedure's example '{l}'", g and g.group("verdict").upper() in ("SHIP", "FIXED", "BLOCK"), l)
forms = list(re.finditer(r"`(cadence-review: ([A-Z |]+?) · [^`]*)`", read("files/docs/cadence.md")))
check("cadence.md §4 states the cadence-review: template", forms, "no `cadence-review: SHIP | FIXED | BLOCK · …` literal")
check("  ... in one form wherever it does (§4.9's lead and its text)", len({m.group(1) for m in forms}) == 1, {m.group(1) for m in forms})
for m in forms[:1]:
    for v in [x.strip() for x in m.group(2).split("|")]:
        line = m.group(1).replace(m.group(2), v).replace("<reviewer model>", "sonnet").replace("<code|docs>", "code").replace("<n>", "2")
        g = K.REVIEW_RE.match(line)
        check(f"REVIEW_RE reads cadence.md's template with verdict {v}", g and g.group("verdict").upper() == v, line)

# --- 3) the board (ledgerboard v3.0, TD-263): the item file's forms are the module's, pinned by its fixtures;
#        what stays here is each board README's Kinds: line against the reader's KINDS, and the seed stub,
#        a static file, against board_stub() so it cannot drift from the module
import ledgerboard as LBM
for board in BOARD_READMES:
    fk = re.search(r"^Kinds: `([^`]+)`", read(board), re.M)
    check(f"{board}: states a Kinds: line", fk)
    if fk:
        kinds = tuple(k.strip() for k in fk.group(1).split("|"))
        check(f"{board}: Kinds: matches the reader's KINDS", sorted(kinds) == sorted(LBM.KINDS), str(kinds))
    check(f"{board}: declares Ledgerboard: 3", re.search(r"^Ledgerboard: 3$", read(board), re.M))
check("the seed stub files/docs/user_attention.md is board_stub()'s bytes for the skeleton's title",
      read("files/docs/user_attention.md") == LBM.board_stub("User Attention Board", "user_attention"),
      read("files/docs/user_attention.md")[:120])
check("the seed README is the skeleton the stub names (its title the stub's)",
      read("files/docs/user_attention/README.md").startswith("# User Attention Board\n"))
for f in ("files/docs/cadence.md", "files/docs/procedures/stranded-work.md", "files/docs/user_attention/README.md"):
    check(f"{f} names no retired archive threshold (ARCHIVE_AT went with ledgerboard v3.0)",
          not re.search(r"\d+ or more closed", read(f)), "a '<N> or more closed' phrase")

# --- 3b) TD-064 Blocked by: the seed template's field line and §2's example -> ledger.py
tmpl = read("files/docs/ledger/README.md")   # the ledger seed since TD-299: a split ledger's preamble
g = LG.BLOCKED_RE.search(tmpl)
check("seed ledger template carries a **Blocked by:** line BLOCKED_RE reads", g, "no **Blocked by:** line")
sec2 = read("files/docs/cadence.md")
m = re.search(r"comma-separated entry IDs \(`([^`]+)`", sec2)
check("cadence.md §2 gives a Blocked by ID example", m, "no `(TD-…, TD-…)` example")
if m:
    ids, who, bad = LG.parse_blocked(m.group(1) + ", decision (Alex)")   # v3.0: the gate is the whole item, no pointer
    check("§2's example parses: its IDs, one decision, nothing unreadable",
          ids == [x.strip() for x in m.group(1).split(",")] and who == ["Alex"] and not bad, (ids, who, bad))

m = re.search(r"In `([^`]+)`, `<repo>` is a roster path", PAGES["2.4.2"])
check("cadence.md §2.4.2 gives a <repo>#TD-NNN example", m, "no `<repo>#TD-NNN` example")
if m:
    ids, who, bad = LG.parse_blocked(m.group(1))
    check("§2.4.2's cross-repo example parses as one XREPO item", ids == [m.group(1)] and LG.XREPO_ITEM_RE.match(ids[0]) and not bad, (ids, bad))
g0 = LG.BLOCKED_RE.search(tmpl)
check("the seed template's Blocked by line names the <repo>#TD-NNN form", g0 and "<repo>#TD-NNN" in g0.group(1), g0.group(1) if g0 else "no line")

# --- 3c) §2.11 Type: the seed template's field line and §2.11's vocabulary -> ledger.py
g = LG.TYPE_RE.search(tmpl)
check("seed ledger template carries a **Type:** line TYPE_RE reads", g, "no **Type:** line")
if g:
    check("the template's Type line names exactly TYPES", all(t in g.group(1) for t in LG.TYPES), g.group(1))
m = re.search(r"\*\*§2\.11\*\*.*?`\*\*Type:\*\* ([a-z |]+)`", sec2)
check("cadence.md §2.11 names the Type vocabulary TYPES", m and [x.strip() for x in m.group(1).split("|")] == list(LG.TYPES),
      m.group(1) if m else "no §2.11 `**Type:** …` phrase")

# --- 3c2) §2.12 header block: the cadence's field list and the seed template -> ledger.py
m = re.search(r"The cadence defines `([^`]+)`", PAGES["2.12.1"])
check("cadence.md §2.12.1 names exactly CADENCE_FIELDS", m and [LG.field_key(x) for x in m.group(1).split(",")] == list(LG.CADENCE_FIELDS),
      m.group(1) if m else "no §2.12.1 'The cadence defines `…`' phrase")
g = re.search(r"^.*<!-- Entry template:\n\n## TD-001:[^\n]*\n\n(.*?)\n\n", tmpl, re.S | re.M)
fields = LG.header_block(g.group(1)) if g else {}
# Id take is written only by the counter's take (TD-188), so a new entry's template leaves it out;
# Tracker (ledgerboard v4.0) is an importer's, so it is left out too; Escaped from (TD-204) is in it, marked optional; Location is a body section from ledgerboard v2.7 (TD-256)
OPTIONAL = {"id take", "location", "tracker"}
check("the seed template's header block reads as exactly CADENCE_FIELDS but Id take, Location and Tracker",
      sorted(fields) == sorted(set(LG.CADENCE_FIELDS) - OPTIONAL) and OPTIONAL <= set(LG.CADENCE_FIELDS), sorted(fields))
check("the seed template carries **Location:** as a body section after the Why",
      re.search(r"^\*\*Why:\*\*.*?^\*\*Location:\*\* ", tmpl, re.S | re.M) is not None, "no Location section after the Why")
m = re.search(r"`(Fields: [^`]+)`", tmpl)
vocab, bad = LG.declared(m.group(1) + "\n") if m else ({}, ["no example"])
check("the seed template's Fields: example parses", vocab and not bad, (vocab, bad))
m = re.search(r"\(`(Fields: [^`]+)`\)", PAGES["2.12.1"])
vocab, bad = LG.declared(m.group(1) + "\n") if m else ({}, ["no example"])
check("cadence.md §2.12.1's Fields: example parses", vocab and not bad, (vocab, bad))

# --- 3d) every rule number in cadence.md is used once (a new rule takes the next free number),
#         sub-rules' §N.M.K included (TD-318). The rule grammar is cadence_rule.py's alone: its
#         parse is the reader, never a second regex here (cadence.md §7.9).
from collections import Counter
dups = [n for n, c in Counter(r.number for r in CR.parse(sec2)[1]).items() if c > 1]
check("cadence.md rule numbers are unique", not dups, dups)

# --- 3e) TD-084: §3.3.6's item-file example (writer) reads back through ledgerboard's parse_item() with
# the detail block's labels in order, and its Due:, Answers: and (default) read from the header block
LABELS = ["Context", "Question", "Caveats", "Recommended"]
m = re.search(r"```\n(.*?)\n\s*```", PAGES["3.3.6"], re.S)
check("cadence.md §3.3.6 shows an item-file example", m)
if m:
    ex = "\n".join(ln[2:] for ln in fill(m.group(1), **{"<id>": "0a1b2c3d", "<host>": "testhost"}).splitlines()) + "\n"
    it = LBM.parse_item(ex, f"{today}-0a1b2c3d.md")
    got = [re.match(r"- \*\*(\w+):\*\*", d).group(1) for d in (it.detail if it else []) if re.match(r"- \*\*(\w+):\*\*", d)]
    check("§3.3.6's example: the detail block reads the labels in order", got == LABELS, got)
    check("§3.3.6's example: Due:, Answers: and (default) read from the header block",
          it and it.due and it.default == "Nightly" and len(it.answers) == 3, it)

# --- 4) cadence-changes.md: every heading is one HEADING_RE reads (an entry typed with '-'
#        or '###' silently merges into the entry above and never prints), newest first,
#        and at most three lines per entry (the file's own header rule)
text = read("files/docs/cadence-changes.md")
heads = [l for l in text.splitlines() if l.startswith("## ")]
bad = [h for h in heads if not C.HEADING_RE.match(h)]
check(f"cadence-changes.md: all {len(heads)} '## ' headings match HEADING_RE", heads and not bad, "; ".join(bad))
odd = [l for l in text.splitlines() if re.match(r"^#{3,} \d{4}-", l) or re.match(r"^## \d{4}-\d{2}-\d{2} [-–] ", l)]
check("cadence-changes.md: no near-miss heading ('###' or a hyphen/en dash for the em dash)", not odd, "; ".join(odd))
entries = C.parse(text)
dates = [e["date"] for e in entries]
check("cadence-changes.md: newest first", dates == sorted(dates, reverse=True),
      next((f"{a} before {b}" for a, b in zip(dates, dates[1:]) if a < b), ""))
long_ = [f"{e['date']} {e['title'][:40]}… ({len(e['body'].splitlines())} lines)" for e in entries if len(e["body"].splitlines()) > 3]
check("cadence-changes.md: every entry is at most 3 lines", not long_, "; ".join(long_))

# --- 5) TD-069: the ADR template (writer's shape) and cadence.md §7's ADR rule name the same
#        Status states and the same sections
tpl = read("files/docs/adr-template.md")
rule = PAGES.get("7.5", "")
check("cadence.md §7.5 states the ADR rule", "docs/adr-template.md" in rule, rule[:100])
heads = re.findall(r"^## (.+)$", tpl.partition("<!-- A design that goes through")[0], re.M)
check("adr-template.md has the five sections, in order (the review record is docs/reviews/, TD-204)",
      heads == ["Context", "Options", "Decision", "Consequences", "Revisit triggers"], str(heads))
for h in heads:
    check(f"  ... and §7 names **{h}**", f"**{h}**" in rule, rule[:100])
st = re.search(r"^\*\*Status:\*\* (.+)$", tpl, re.M)
check("adr-template.md has a Status line", st)
for state in ("proposed", "decided YYYY-MM-DD by <who>", "superseded by"):
    check(f"  ... naming '{state}', as §7 does", st and state in st.group(1) and state in rule, state)

# --- 5b) TD-249: a design's synopsis — its path and its four sections, in order, in the template's closing
#         comment (the form a session copies) and in cadence.md §4.8.9; the procedure's two steps that use it
syn = PAGES.get("4.8.9", "")
check("cadence.md §4.8.9 states the synopsis rule", "docs/synopses/" in syn, syn[:100])
form = tpl.partition("The same design keeps a synopsis")[2]
sections = re.findall(r"^## (.+)$", form, re.M)
check("adr-template.md's synopsis form has four sections", len(sections) == 4, str(sections))
check("  ... which §4.8.9 names in the same order", sections and ", ".join(f"*{h}*" for h in sections) in syn, str(sections))
check("  ... under the same length and width", all(re.search(r"at most 40\s+non-blank lines of at most 120 columns", t) for t in (syn, form)))
proc3 = cskill.partition("**Ending a design's rounds")[2].partition("**The judge's prompt is fixed**")[0]
for name, t, path in (("§4.8.9", syn, "docs/synopses/TD-<design>.md"), ("adr-template.md", form, "docs/synopses/TD-NNN.md"),
                      ("the procedure's step 3", proc3, "docs/synopses/TD-<n>.md")):
    check(f"  ... and {name} names its path", path in t, path)
check("§4.8.9: the closing fact-check reads it against the design", "**The closing fact-check reads it whole against the design:**" in syn)
item = PAGES.get("4.8.19", "")
check("§4.8.19: the end-of-rounds item names it", "names the design's synopsis first, by its path" in item)
steps = dict(re.findall(r"^   (\d)\. (.*?)(?=^   \d\. |\Z)", proc3, re.M | re.S))
check("the procedure's closing fact-check is given it", "synopsis" in steps.get("2", ""), str(sorted(steps)))
check("  ... and its item step opens with its path", "synopsis's path" in steps.get("3", "").partition("- `item`")[2].partition("- `revise`")[0])

# --- 5c) TD-314: one rule has one home — §7.9 opens with it, §4.8.4 has a code review look for a second copy
#         and sends the reader to §7.9, and the procedure's reviewer prompt asks it by citing both (§7.4)
sec79 = PAGES["7.9"].partition("- **§7.9** ")[2]
check("cadence.md §7.9 opens with the rule, before the parity remedy",
      sec79.startswith("**Find the rule, check or parser that exists and use it") and "**Parity rules get written down once.**" in sec79, sec79[:80])
home = sec79.partition("**Parity rules get written down once.**")[0]
for what, phrase in (("asks a second copy for its reason", "**A second copy needs a reason, written beside it**"),
                     ("asks for a test", "A test then fails when the two differ"),
                     ("says what is no copy", "**Not a second copy**")):
    check(f"  ... and {what}", phrase in home, home[-200:])
check("  ... and the list is parity-pairs.md", "](parity-pairs.md)" in sec79, sec79[-300:])
ask48 = PAGES.get("4.8.4", "")
check("cadence.md §4.8.4 has a code review look for a second copy, by §7.9", "§7.9" in ask48, ask48[:120])
check("  ... with a rule altered in one copy altered in all", "alters in one of its copies is altered in all of them here" in ask48, ask48[-300:])
check("  ... and any other copy an entry of its own", "Any other copy the reviewer meets is an entry of its own" in ask48, ask48[-160:])
ask3 = re.search(r"a code PR's prompt also says \*([^*]+)\*", re.sub(r"\s+", " ", read("files/docs/procedures/cadence.md")))
check("the procedure's code-review prompt asks it, citing §4.8.4 and §7.9",
      ask3 and "second copy" in ask3.group(1) and "§4.8.4" in ask3.group(1) and "§7.9" in ask3.group(1), ask3 and ask3.group(1))

# --- 5d) TD-367: the three faults code reviews keep finding — the procedure's reviewer prompt asks for them in
#         words and cites §4.8.23, which sends the reader to the three rules; the builder's and the reviewer's
#         guides carry the leads (that a line IS its rule's lead is `cadence_rule.py --guides --check`'s)
prompt = re.search(r"a code PR's prompt also says \*[^*]+\* \(TD-314\), and \*([^*]+)\*", re.sub(r"\s+", " ", cskill))
prompt = prompt.group(1) if prompt else ""
for what, phrase in (("has the change broken and its tests run", "break the change, run the tests that cover it and name each break none catches"),
                     ("never runs a fork's pull request", "(never on a fork's pull request, which is read and not run, §4.12.3)"),
                     ("asks for a failure that reads as success, and for what is stale", "look for a failure that reads as success and for anything left stale"),
                     ("cites §4.8.23", "as cadence.md §4.8.23 says"),
                     ("labels a fix with no test, with the rule's exception", "a bug's fix with no test that fails without it is `build-changing` "
                      "unless the pull request says why no test can hold it and how it was checked")):
    check(f"the procedure's code-review prompt {what}", phrase in prompt, prompt or "no second prompt text")
ask23 = PAGES.get("4.8.23", "")
for n in ("7.15", "7.16", "7.17", "4.12.3"):
    check(f"cadence.md §4.8.23 cites §{n}", re.search(rf"§{re.escape(n)}(?![\d.]*\d)", ask23), ask23[:200])
# the prompt is a second copy of §4.8.23 in words (§7.9), so the rule must go on saying what the prompt says
for phrase in ("break the change in your own tree", "run the tests that cover it", "name each break that no test catches",
               "A fork's pull request is read and never run", "a failure that reads as success", "the change left stale",
               "A bug's fix with no test that fails without it is `build-changing`, unless the pull request says why no test can hold it and how it was checked"):
    check(f"  ... and §4.8.23 says it too: {phrase[:50]}", phrase in ask23, ask23[:200])
check("cadence.md §7.18 sends its check to §4.12.15 and takes *not checked* for an answer (TD-373)",
      "The check is §4.12.15's; *not checked*, said in the pull request, is an answer." in PAGES["7.18"], PAGES["7.18"][-200:])
check("  ... and the adoption checklist sends a forge that refuses no push for a secret there",
      re.search(r"(?m)^4\. \*\*Gate merges.*where the forge refuses no push for a secret: §4\.12\.15\)", read("files/docs/cadence.md")), "step 4")
for guide, line in (("reviewer", "- the change is code: §4.8.23, §7.15, §7.16, §7.17, §7.21"), ("builder", "- you add a boundary, or add or upgrade a dependency: §7.10.1, §4.12.15, §7.18"),
                    ("designer", "- the design states a boundary: §7.10.1"), ("auditor", "- you audit code: §4.12.15"),
                    ("auditor", "- you audit tests or checks: §7.10, §7.10.1, §7.11, §7.12, §7.14")):
    check(f"guides/{guide}.md says when to read the page: {line[2:]}", line in read(f"files/docs/guides/{guide}.md").splitlines())
for guide, nums in (("builder", ("7.15", "7.16", "7.17", "7.19", "7.21")), ("reviewer", ("4.8.23", "7.21"))):
    lines_ = [CR.GUIDE_LINE_RE.match(l) for l in read(f"files/docs/guides/{guide}.md").splitlines()]
    have = {m.group(1) for m in lines_ if m}
    for n in nums:
        check(f"guides/{guide}.md carries §{n}'s lead", n in have, sorted(have))
# TD-428: a guide carries the lead alone, so §7.21's lead holds the three figures and says that it is advice; its
# page keeps a reviewer from blocking on it
size = PAGES.get("7.21", "")
lead21 = re.match(r"- \*\*§7\.21\*\* \*\*([^*]+)\*\*", size)
lead21 = lead21.group(1) if lead21 else ""
for phrase in ("function past 40 lines", "one past 100", "file past 1,000 lines", "this is advice and blocks no merge"):
    check(f"cadence.md §7.21's lead says: {phrase}", phrase in lead21, lead21 or "no lead")
check("  ... and its page has a reviewer label it `minor` and never block on it alone",
      "labelled `minor` (§4.8.10), and never blocks on it alone" in size, size[-300:])

# --- 5e) TD-511: a removal needs the person's yes by name. A guide carries the lead alone, so the lead says both what a designer
#         may not do and what a reviewer calls it; the rules a designer follows to the person's Go each send them to it
gone = PAGES.get("7.23", "")
lead23 = re.match(r"- \*\*§7\.23\*\* \*\*(.+?)\*\* ", gone)
lead23 = lead23.group(1) if lead23 else ""
for phrase in ("Remove nothing a user can see or use", "the person's yes to that removal by name", "a reviewer calls one with no yes or open question `build-changing`"):
    check(f"cadence.md §7.23's lead says: {phrase}", phrase in lead23, lead23 or "no lead")
for what, phrase in (("a Go is no yes to a removal its question did not name", "is no such yes, unless the person gave it and its question named the removal"),
                     ("an example of a removal", "goes with it*: a removal, which needs its own yes"),
                     ("an example of none", "does the same there*: none, and nobody is asked"),
                     ("the gate that keeps the Go from the judge", "the design's entry carries `decision (<person>)`, so its Go is the person's and not the judge's (§4.8.15)"),
                     ("what it covers", "a page or a thing it shows, a control, a command, its option or what it prints, a setting, a file format"),
                     ("who a user is", "not the person alone: those who install it, and a program outside the repo"),
                     ("dead code as none", "dead code, which no user can reach, and what a change replaces (§7.17) where the user can still do all they could"),
                     ("an old name that stops as a removal", "So is an old name that stops working"),
                     ("a changed default and a revert as none", "Nor is a changed default the user can set back, new wording that says the same, or a revert that puts a fault right"),
                     ("a designer's part", "**A designer** names each removal, with what is lost, in the question"),
                     ("a change with no design its road", "asks the person the same way (§3.3), and does not merge before the yes"),
                     ("a reviewer's part, in a design and in code", "looks for a removal that no yes or open question names, in a design and in a code change alike"),
                     ("an open question as no finding", "One whose question is still open is no finding"),
                     ("a yes already given holds", "**A yes already given to the same removal by name holds**"),
                     ("the person's own request as a yes", "and so does the person's own request for it")):
    check(f"  ... and its page gives {what}", phrase in gone, gone[:200] or "no page")
for n, phrase in (("4.8.9", "*What you will see* names each removal in plain words, with what is lost (§7.23)"),
                  ("4.8.15", "and §7.23 for a removal with no yes"),
                  ("4.8.19", "each removal that has no yes yet, by name, with what is lost (§7.23)"),
                  ("7.17", "Where a user would lose something by it, §7.23 comes first")):
    check(f"cadence.md §{n} sends its reader to §7.23", phrase in PAGES.get(n, ""), PAGES.get(n, "")[-200:])
check("  ... and the synopsis's form in adr-template.md says it as §4.8.9 does", "*What you will see* names each removal in plain words, with what is lost (§7.23)" in read("files/docs/adr-template.md"), "not there")
check("cadence-changes.md tells sessions of §7.23", re.search(r"(?m)^See: cadence\.md §7\.23,", read("files/docs/cadence-changes.md")), "no entry")
for guide in ("designer", "reviewer"):
    lines_ = [CR.GUIDE_LINE_RE.match(l) for l in read(f"files/docs/guides/{guide}.md").splitlines()]
    check(f"guides/{guide}.md carries §7.23's lead", any(m and m.group(1) == "7.23" for m in lines_), "no such line")
for guide, line in (("reviewer", "- the change is a design, or takes something away: §7.23"), ("builder", "- a user loses something: §7.23"),
                    ("session", "- a user loses something: §7.23")):
    check(f"guides/{guide}.md says when to read the page: {line[2:]}", line in read(f"files/docs/guides/{guide}.md").splitlines())

# --- 6) TD-093: every skill is a pointer to its procedure doc, which syncs — the
#        procedure is the writer the pairs above read, so a step added back into a SKILL.md
#        would be a second copy no test reads. Two pointer sets (TD-127): `.claude/skills/`
#        for Claude Code, `.agents/skills/` for Codex and Gemini CLI.
import glob, os
sync_sh = read("sync.sh")
skills = sorted(glob.glob("files/.claude/skills/*/SKILL.md") + glob.glob("files/.agents/skills/*/SKILL.md"))
check("there are skills to check", skills)
for sk in skills:
    name = sk.split("/")[-2]
    tooldir = sk.split("/")[1]
    proc = f"docs/procedures/{name}.md"
    body = read(sk).split("\n---\n", 1)[-1]
    rest = re.sub(r"\A\s*<!-- SYNCED FILE.*?-->\s*", "", body, flags=re.S)   # the provenance header only
    lines = [l for l in rest.splitlines() if l.strip()]
    check(f"{sk} names {proc}", proc in body, body[:120])
    link = re.search(r"\]\(([^)]*docs/procedures/[^)]+)\)", rest)
    check(f"  ... and links it by a path that resolves from {tooldir}/skills/{name}/",
          link and os.path.normpath(os.path.join(tooldir, "skills", name, link.group(1))) == proc, link.group(1) if link else "no link")
    check(f"  ... which exists and is in SYNC_FILES", glob.glob("files/" + proc) and f'"{proc}"' in sync_sh, proc)
    check(f"  ... and holds no step of its own (a title and one two-line paragraph)",
          len(lines) == 3 and lines[0].startswith("# ") and not any(l.lstrip().startswith(("#", "-", "*", "1.", "```")) for l in lines[1:]), len(lines))

# --- 6c) TD-125: the Harvested: stamp — memory_harvest.py writes it with the reader's own HARVEST_RE,
#         the reader warns on it past HARVEST_STALE_DAYS and is silent when fresh, and the layer
#         reader never takes it for a rule
import memory_harvest as MH, cadence_layer as CL
check("memory_harvest.py imports the reader's HARVEST_RE, never a copy", MH.HARVEST_RE is N.HARVEST_RE)
line = MH.stamp_line(dt.date.today().isoformat(), "testhost", 7)
hm = N.HARVEST_RE.match(line)
check("  ... the writer's stamp_line() parses with the reader's HARVEST_RE", hm and hm.group("date") == dt.date.today().isoformat() and hm.group("meta") == "testhost, 7 repos", line)
check("  ... a fresh stamp is silent", N.harvest_note(line, dt.date.today()) is None)
# the threshold as the docs say it (cadence.md §7.13: "past 30 days"), a literal on purpose — a
# test derived from the constant could never fail when the constant moved
age = lambda d: MH.stamp_line((dt.date.today() - dt.timedelta(days=d)).isoformat(), "h", 1)
check("  ... 30 days old is silent and 31 warns (cadence.md §7.13's 30 days)",
      N.harvest_note(age(30), dt.date.today()) is None and "last memory harvest 31d ago" in (N.harvest_note(age(31), dt.date.today()) or ""),
      N.HARVEST_STALE_DAYS)
check("  ... and §7.13 says the same number", f"past {N.HARVEST_STALE_DAYS} days" in read("files/docs/cadence.md"), N.HARVEST_STALE_DAYS)
check("  ... the layer reader skips it", CL.rules("# t\n\n" + line + "\n\nrule one\n") == [{"line": 5, "sec": None, "verb": None, "text": "rule one"}], CL.rules(line))
check("  ... and SWEEP_RE cannot match it", N.SWEEP_RE.search(line) is None)
# TD-418: asked directly, since the report can drop an error raised here and say nothing, as a fresh stamp does
example = "# t\n\n```\nHarvested: 2020-01-01 (example)\n```\n\n"
check("  ... a fresh stamp under an old example in a fence is silent", N.harvest_note(example + line + "\n", dt.date.today()) is None)
check("  ... an example in a fence alone is no stamp", N.harvest_stamp(example.splitlines()) is None)
two = N.harvest_stamp([line, age(31)])
check("  ... of two stamps outside a fence the first is the one read and replaced", two is not None and two[0] == 0, two)

# --- 6b) TD-127: the two pointer sets are one pair — every procedure has both, and each
#         `.agents` pointer is its `.claude` twin byte for byte apart from the header's own path,
#         so a description or body changed in one set and not the other fails here
#         lift-allow-rules is the one page there no agent runs (TD-342): the person sets it up by hand,
#         and a skill would offer it to every session, unattended ones too — so it must have none
BY_HAND = {"lift-allow-rules"}
for proc in sorted(glob.glob("files/docs/procedures/*.md")):
    name = os.path.basename(proc)[:-3]
    if name in BY_HAND:
        check(f"{proc} is the person's to follow by hand: no skill points to it", not glob.glob(f"files/.*/skills/{name}"), name)
        continue
    cl, ag = f"files/.claude/skills/{name}/SKILL.md", f"files/.agents/skills/{name}/SKILL.md"
    check(f"{proc} has a Claude Code pointer and a .agents pointer", os.path.isfile(cl) and os.path.isfile(ag), name)
    if os.path.isfile(cl) and os.path.isfile(ag):
        twin = read(cl).replace(cl, ag, 1)
        check(f"  ... and {ag} is {cl} apart from the header's path", read(ag) == twin, name)
        check(f"  ... and both are in SYNC_FILES", f'"{cl[6:]}"' in sync_sh and f'"{ag[6:]}"' in sync_sh, name)

# --- 6d) TD-129: the [agent-cadence] pin — adopt (writer) appends it under the header the shims and
#         the seeded SessionStart line grep for, and refuses a pin they could not see; the launcher's
#         read_pin() and words.py agree on what a source and a ref are
import json, subprocess
sys.path.insert(0, "launcher")
import words as W, agent_cadence as D
check("words.py's SOURCE_RE and COMMIT_RE are the launcher's", W.SOURCE_RE.pattern == D.SOURCE_RE.pattern and W.COMMIT_RE.pattern == D.COMMIT_RE.pattern,
      (W.SOURCE_RE.pattern, D.SOURCE_RE.pattern))
sys.path.insert(0, "files/scripts")
import cadence_changes as CC
check("cadence_changes.py's SOURCE_RE and COMMIT_RE are the launcher's (TD-250: it reads origin's pin)",
      CC.SOURCE_RE.pattern == D.SOURCE_RE.pattern and CC.COMMIT_RE.pattern == D.COMMIT_RE.pattern,
      (CC.SOURCE_RE.pattern, D.SOURCE_RE.pattern))
lsrc = read("launcher/agent_cadence.py")
check("  ... and its cache path is the launcher's (cache_dir(), sources/<sha256(source)[:16]>.git, trees/<ref>)",
      CC.cache_dir() == D.cache_dir() and CC.source_bare("s").endswith("/sources/" + __import__("hashlib").sha256(b"s").hexdigest()[:16] + ".git")
      and 'hashlib.sha256(source.encode()).hexdigest()[:16] + ".git"' in lsrc and '"trees", ref' in lsrc, CC.source_bare("s"))
shim = re.search(r"grep -qsE '([^']+)'", read("files/scripts/install_git_hooks.sh"))
seed = re.search(r"grep -qsE '([^']+)'", json.load(open("files/.claude/settings.json"))["hooks"]["SessionStart"][0]["hooks"][0]["command"])
# the shim's pattern sits in a double-quoted bash string, so its \\[ and \$ are unescaped once
shim_ere = shim.group(1).replace("\\\\", "\\").replace("\\$", "$") if shim else None
check("the shims and the seeded SessionStart line grep for the same pin header", shim and seed and shim_ere == seed.group(1), (shim_ere, seed and seed.group(1)))
samples = ["[agent-cadence]", "  [agent-cadence]   # pinned", "[agent-cadence]\r", "\t[agent-cadence]", "[ agent-cadence ]",
           '["agent-cadence"]', "[agent-cadence.x]", "# [agent-cadence]", "[agent-cadence] x", "[[agent-cadence]]"]
for smp in samples:
    g = subprocess.run(["grep", "-qsE", seed.group(1)], input=smp + "\n", text=True).returncode == 0 if seed else None
    check(f"  ... adopt's PIN_HEADER_RE and the hooks' grep agree on {smp!r}", bool(W.PIN_HEADER_RE.search(smp + "\n")) == g, g)
block = re.search(r'block = \((.*?)\n        after = ', read("launcher/words.py"), re.S)
check("adopt writes the header as the hooks detect it", block and '[agent-cadence]\\nsource = ' in block.group(1), block and block.group(1)[-200:])

# --- 0) the registry: parity-pairs.md's table (cadence.md §7.9) names this test on the pairs above
sect = read("files/docs/parity-pairs.md")
for key in ("Swept:", "cadence-review:", "Kinds:", "cadence-changes.md", "CADENCE_HOOK_LINE", "cadence_rule.py --guides", "Harvested:", "[agent-cadence]"):
    row = next((l for l in sect.splitlines() if l.lstrip().startswith("|") and key in l), "")
    check(f"parity-pairs.md has a row for {key}", row, "row missing")
for key in ("Swept:", "cadence-review:", "Kinds:", "cadence-changes.md", "Harvested:", "[agent-cadence]"):
    row = next((l for l in sect.splitlines() if l.lstrip().startswith("|") and key in l), "")
    check(f"  ... and that row names tests/test_parity.sh", "test_parity.sh" in row, row[:120])

print("\n".join(res))
PY
)
echo "$out"
PASS=$(grep -c '^PASS' <<< "$out"); FAIL=$(grep -c '^FAIL' <<< "$out")
if ! grep -q '^PASS' <<< "$out"; then FAIL=$((FAIL+1)); echo "FAIL: the parity check did not run"; fi
echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
