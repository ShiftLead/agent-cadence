#!/usr/bin/env bash
# The rulebook read by its numbers (TD-318, ADR docs/plans/2026-12-17-role-guides-and-rule-pages.md,
# decisions 1, 3, 5 and 7).
#
# Asserts, of the real files/docs/cadence.md:
#   - every rule prints by its number, through cadence_rule.py and the launcher's word `rule`
#   - tests/fixtures/rule_numbers.txt lists exactly the rules there are: a listed number with no
#     rule fails (a number never moves and is never reused), and so does a rule not listed
#   - tests/fixtures/rule_sizes.txt holds the rules over a page's 2,500 characters: one over the
#     limit and not listed fails, one larger than its line fails, one that now fits fails
#   - the numbering has no problem (`--check`: no number twice, each in its own section, each
#     sub-rule after its parent)
#   - every §N.M or §N.M.K written in files/, launcher/, README.md and CLAUDE.md names a rule,
#     but for the exceptions below (another document's sections)
#   - the guides (TD-319, decisions 4 and 5): each rule line is its rule's lead, each guide is within
#     4,000 characters and holds its four parts and nothing else, a copied lead has a lead's form,
#     and guides/README.md lists each guide and, once each, rules that are in none
# and, of a fixture rulebook, what the real one does not have yet: sub-rules, fences, `###`,
# the appendix, a rule with no bold phrase, and a number with no rule.
#
# Offline: reads this repo's files; HOME is a temp dir.
set -u
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg"; mkdir -p "$HOME"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
S="$DC/files/scripts/cadence_rule.py"
R() { python3 "$S" "$@"; }
LIMIT=2500

# --- the real rulebook -------------------------------------------------------------------------
R --sizes > "$TMP/sizes"
cut -d' ' -f1 "$TMP/sizes" > "$TMP/numbers"
missing=$(grep -vxFf "$TMP/numbers" "$DC/tests/fixtures/rule_numbers.txt")
[ -z "$missing" ] && ok "every listed number has its rule" \
  || bad "listed numbers with no rule (a number never moves and is never reused; a retired rule keeps its line): $missing"
unlisted=$(grep -vxFf "$DC/tests/fixtures/rule_numbers.txt" "$TMP/numbers")
[ -z "$unlisted" ] && ok "every rule is listed in rule_numbers.txt" \
  || bad "rules not in tests/fixtures/rule_numbers.txt (add the new number there): $unlisted"
[ "$(wc -l < "$TMP/numbers")" -ge 93 ] && ok "at least the 93 rules of 2026-12-17 are read" || bad "only $(wc -l < "$TMP/numbers") rules read"

out=$(R --check); rc=$?
[ $rc -eq 0 ] && [ -z "$out" ] && ok "--check: the numbering has no problem" || bad "--check rc=$rc: $out"

n=0; badpages=""
while read -r num; do
  page=$(R "$num" 2>&1) && [[ "$page" == "- **§$num** "* ]] || badpages+=" $num"
  n=$((n+1))
done < "$TMP/numbers"
[ -z "$badpages" ] && ok "each of the $n rules prints its page by its number" || bad "pages that did not print:$badpages"
out=$(R "§4.8"); [[ "$out" == "- **§4.8** "* ]] && ok "a § before the number is allowed" || bad "§4.8: ${out:0:80}"
out=$(python3 "$DC/launcher/words.py" rule 2.9 2>&1); rc=$?
[ $rc -eq 0 ] && [[ "$out" == "- **§2.9** "* ]] && ok "the launcher's word rule prints a page" || bad "words.py rule: rc=$rc ${out:0:80}"
out=$(R 4.99 2>"$TMP/err"); rc=$?
[ $rc -eq 2 ] && [[ "$out" == "§4 "* ]] && [[ "$out" == *"  §4.8 "* ]] && grep -q "no rule §4.99" "$TMP/err" \
  && ok "a number with no rule: exit 2, its section's list" || bad "4.99: rc=$rc $(cat "$TMP/err") ${out:0:80}"
out=$(R 12.1 2>/dev/null); rc=$?
[ $rc -eq 2 ] && [[ "$out" == *"§9 Machine scope"* ]] && ok "a number in no section: exit 2, the sections" || bad "12.1: rc=$rc ${out:0:80}"
out=$(R); [[ "$out" == "§1 "* ]] && [[ "$out" == *$'\n§A Appendix'* ]] && ok "no number: every section, the appendix as A" || bad "sections: $out"

# sizes: the fixture names the rules over the limit, each at most its line's size
python3 - "$TMP/sizes" "$DC/tests/fixtures/rule_sizes.txt" "$LIMIT" > "$TMP/sz" <<'PY'
import sys
sizes = dict(l.split() for l in open(sys.argv[1]))
listed = dict(l.split() for l in open(sys.argv[2]) if l.strip())
limit = int(sys.argv[3])
for n, c in sizes.items():
    if int(c) > limit and n not in listed:
        print(f"§{n} is {c} characters, over the {limit} limit, and not in rule_sizes.txt: divide it (a split), never add a line")
for n, c in listed.items():
    if n not in sizes:
        print(f"rule_sizes.txt lists §{n}, which has no rule")
    elif int(sizes[n]) > int(c):
        print(f"§{n} is {sizes[n]} characters, larger than rule_sizes.txt's {c}: a rule over the limit only shrinks")
    elif int(sizes[n]) <= limit:
        print(f"§{n} is {sizes[n]} characters, now within the limit: take its line out of rule_sizes.txt")
PY
[ ! -s "$TMP/sz" ] && ok "rule_sizes.txt holds every rule over $LIMIT characters, none grown, none fitting" || bad "sizes: $(cat "$TMP/sz")"

# citations: every §N.M and §N.M.K names a rule (decision 7). An exception is a path and a
# number, for a reference to another document's section.
EXCEPT=$'files/scripts/ledgerboard/board.py 6.2'   # ledgerboard's target design §6.2, not cadence.md's
( cd "$DC" && grep -rnoIE '§[0-9A]+(\.[0-9]+)+' files launcher README.md CLAUDE.md ) > "$TMP/cites"
python3 - "$TMP/cites" "$TMP/numbers" "$EXCEPT" > "$TMP/cbad" <<'PY'
import sys
nums = set(open(sys.argv[2]).read().split())
exc = {tuple(l.split()) for l in sys.argv[3].splitlines() if l.strip()}
for l in open(sys.argv[1]):
    path, line, cite = l.rstrip("\n").split(":", 2)
    num = cite[1:]
    if num not in nums and (path, num) not in exc:
        print(f"{path}:{line}: §{num} names no rule of cadence.md")
PY
[ ! -s "$TMP/cbad" ] && ok "every § citation in files/, launcher/, README.md and CLAUDE.md names a rule ($(wc -l < "$TMP/cites") read)" \
  || bad "citations: $(cat "$TMP/cbad")"
[ "$(wc -l < "$TMP/cites")" -gt 500 ] && ok "the citation scan reads the payload" || bad "only $(wc -l < "$TMP/cites") citations read"

# --- the guides ----------------------------------------------------------------------------------
out=$(R --guides --check 2>&1); rc=$?
[ $rc -eq 0 ] && [ -z "$out" ] && ok "--guides --check: every rule line of every guide is its rule's lead" || bad "guides: rc=$rc $out"
PYTHONPATH="$DC/files/scripts" python3 - "$DC/files/docs" > "$TMP/gbad" 2>&1 <<'PY'
import glob, os, re, sys
import cadence_rule as CR
docs = sys.argv[1]
rules = {r.number: r for r in CR.parse(open(f"{docs}/cadence.md", encoding="utf-8").read())[1]}
index = open(f"{docs}/guides/README.md", encoding="utf-8").read()
guides = [g for g in sorted(glob.glob(f"{docs}/guides/*.md")) if not g.endswith("/README.md")]
if not guides:
    print("no guides read")
placed = set()
for g in guides:
    name, text = os.path.basename(g), open(g, encoding="utf-8").read()
    if len(text) > 4000:
        print(f"{name} is {len(text)} characters, over a guide's 4,000")
    if f"]({name})" not in index:
        print(f"guides/README.md does not list {name}")
    body = re.sub(r"\A<!-- SYNCED FILE.*?-->\s*", "", text, flags=re.S)
    parts = re.split(r"(?m)^(#{1,2} .*)$", body)
    heads, texts = parts[1::2], [t.strip() for t in parts[2::2]]
    if parts[0].strip() or not heads or not heads[0].startswith("# Guide: "):
        print(f"{name} does not open with its title, `# Guide: …`"); continue
    if heads.count("## Read the page when") != 1:
        print(f"{name} has no one `## Read the page when`"); continue
    when = heads.index("## Read the page when")
    if not any(CR.GUIDE_LINE_RE.match(l) for t in texts[1:when] for l in t.splitlines()):
        print(f"{name} copies no rule's lead")
    for h, t in zip(heads[1:when], texts[1:when]):
        for l in t.splitlines():
            m = CR.GUIDE_LINE_RE.match(l)
            if not m:
                print(f"{name}, {h}: not a rule line: {l}"); continue
            placed.add(m.group(1))
            r = rules.get(m.group(1))
            lead = r.lead if r else ""
            if f"** **{lead}**" not in (r.page if r else "") or len(lead) > CR.LEAD_MAX or not lead.endswith(".") or re.search(r"TD-\d", lead):
                print(f"§{m.group(1)}, copied by {name}, has no lead of the right form (one bold sentence, at most {CR.LEAD_MAX} characters, a full stop, no ledger id): {lead}")
    for l in texts[when].splitlines():
        if not re.fullmatch(r"- [^§]+: (?:§[0-9A]+(?:\.[0-9]+)+|`procedures/[a-z-]+\.md` step \d+)(?:, (?:§[0-9A]+(?:\.[0-9]+)+|`procedures/[a-z-]+\.md` step \d+))*", l):
            print(f"{name}, Read the page when: not `- <when>: §N.M, §N.M`: {l}")
        placed |= set(re.findall(r"§([0-9A]+(?:\.[0-9]+)+)", l))
    for h in heads[when + 1:]:
        if not h.startswith("## Example"):
            print(f"{name}: a part after Read the page when that is no example: {h}")
none = index.partition("## Rules in no guide")[2]
listed = []
for l in [l for l in none.splitlines() if l.startswith("-")]:
    m = re.fullmatch(r"- §([0-9A]+(?:\.[0-9]+)+): \S.*", l)
    if not m:
        print(f"guides/README.md: not `- §N.M: <why>`: {l}"); continue
    listed.append(m.group(1))
if not listed or len(set(listed)) != len(listed):
    print(f"guides/README.md lists no rule, or one twice: {listed}")
for n in listed:
    if n in placed:
        print(f"guides/README.md says §{n} is in no guide, and a guide has it")
PY
[ ! -s "$TMP/gbad" ] && ok "the guides' shape, size and leads, and the list of rules in no guide" || bad "guides: $(cat "$TMP/gbad")"

u=""; for n in 4.8.2 4.8.3 4.8.4 4.8.10 4.9 4.9.1; do grep -q "^- \*\*§$n\*\* " "$DC/files/docs/guides/reviewer.md" || u+=" §$n"; done
[ -z "$u" ] && ok "reviewer.md has each rule its role follows every time (the design's draft)" || bad "reviewer.md lacks:$u"

u=""; for n in 1.1 2.9 4.1 1.3 2.1 2.12 3.6 7.9 7.10 4.12 4.8 2.6 4.11; do grep -q "^- \*\*§$n\*\* " "$DC/files/docs/guides/builder.md" || u+=" §$n"; done
[ -z "$u" ] && ok "builder.md has each rule its role follows every time (the design's draft)" || bad "builder.md lacks:$u"
# its example titles go to the reader of titles: the good one passes, the bad one is refused (TD-320)
out=$(PYTHONPATH="$DC/files/scripts" python3 - "$DC/files/docs/guides/builder.md" 2>&1 <<'PY'
import re, sys
import person_text as P
ex = open(sys.argv[1], encoding="utf-8").read().partition("## Example: an entry's title")[2]
good, bad = (re.search(rf"- \*\*{w}:\*\* \*(.+?)\*(?: |$)", ex, re.M).group(1) for w in ("Good", "Bad"))
print("ok" if not P.title_problems(good) and P.title_problems(bad) else f"good: {P.title_problems(good)}; bad: {P.title_problems(bad)}")
PY
)
[ "$out" = ok ] && ok "builder.md's good title passes the title check and its bad one is refused" || bad "builder.md's example: $out"
# §4.14 is the opening's two binding pieces, which the opening no longer holds (decision 1)
out=$(R 4.14); open14=$(sed '/^## 1\. /q' "$DC/files/docs/cadence.md")
[[ "$out" == *"A rule names the action"*"Repo-specific commands are marked"* ]] && [[ "$open14" != *"names the action"* && "$open14" != *"Repo-specific commands"* ]] \
  && grep -q 'cadence.md §4.14' "$DC/files/docs/procedures/cadence.md" && ok "§4.14 holds what bound in the opening, and the procedure points to it" || bad "§4.14: ${out:0:200}"

# a copied lead that changes fails, and --write cures it: on a copy of the real rulebook and guides
G="$TMP/g"; mkdir -p "$G"; cp -r "$DC/files/docs/cadence.md" "$DC/files/docs/guides" "$G/"
sed -i 's/^- \*\*§4\.8\.2\*\* \*\*[^*]*\*\*/- **§4.8.2** **Read it somewhere else.**/' "$G/cadence.md"
out=$(R --file "$G/cadence.md" --guides --check); rc=$?
[ $rc -eq 1 ] && [ "$(grep -c . <<< "$out")" = 1 ] && [[ "$out" == "guides/reviewer.md:"*"§4.8.2 is not its rule's lead"*"Read it somewhere else."*"--guides --write"* ]] \
  && cmp -s "$G/guides/reviewer.md" "$DC/files/docs/guides/reviewer.md" && ok "a changed lead fails --check, naming the line and the cure, and writes nothing" || bad "changed lead: rc=$rc $out"
out=$(R --file "$G/cadence.md" --guides --write); rc=$?
[ $rc -eq 0 ] && [ "$out" = "wrote guides/reviewer.md" ] && R --file "$G/cadence.md" --guides --check \
  && [ "$(diff "$DC/files/docs/guides/reviewer.md" "$G/guides/reviewer.md" | grep '^>')" = "> - **§4.8.2** Read it somewhere else." ] \
  && ok "--write puts the new lead on that line and touches nothing else" || bad "--write: rc=$rc $out"
printf -- '````\n```\n- **§4.8.2** an example in a fence\n````\n- **§4.99** x\n- **§4.8.3**\n' >> "$G/guides/reviewer.md"
out=$(R --file "$G/cadence.md" --guides --write); rc=$?
[ $rc -eq 1 ] && [[ "$out" == *"§4.99 names no rule"* ]] && grep -qx -- '- \*\*§4.99\*\* x' "$G/guides/reviewer.md" && grep -qx -- '- \*\*§4.8.2\*\* an example in a fence' "$G/guides/reviewer.md" \
  && [[ "$(tail -1 "$G/guides/reviewer.md")" == "- **§4.8.3** Check code"* ]] \
  && ok "--write fills a bare number, leaves a fenced line (a shorter fence inside does not close it), and names and leaves a line whose number is no rule" || bad "--write 4.99: rc=$rc $out"
u=""; for args in "--guides" "--write" "--guides --check --write" "--guides --check 4.8"; do
  # shellcheck disable=SC2086
  R $args >/dev/null 2>&1; [ $? -eq 2 ] || u+=" [$args]"; done
[ -z "$u" ] && ok "--guides and --write refuse a use that means nothing" || bad "accepted:$u"
grep -q 'agent-cadence path guides/reviewer.md' "$DC/files/docs/procedures/cadence.md" && [ "$(python3 "$DC/launcher/words.py" path guides/reviewer.md)" -ef "$DC/files/docs/guides/reviewer.md" ] \
  && ok "the procedure's reviewer prompt names the guide, and the launcher prints its path" || bad "the procedure does not name guides/reviewer.md"

# --- a fixture rulebook: the shapes the real one does not have yet -------------------------------
F="$TMP/rules.md"
cat > "$F" <<'EOF'
# Title

Opening paragraph, no rule.

## 1. First

Text between a heading and the first rule: no rule.

- **§1.1** **Do the first thing.** Then more
  on an indented line.

  | a | b |
  |---|---|
- **§1.2** **Parent rule.** Its own text.
```
- **§1.9** inside a fence is no rule
## nor is this heading
```
- **§1.2.1** **First sub-rule.** One.
- **§1.2.2** No bold phrase here, so the lead is the start of the text, which is long enough to be cut at two hundred characters because it goes on and on and on and on and on and on and on and on and on and on and on and on and on and on.
- **§1.3** **Third.** Ends at the subheading.

### A subheading
Not part of §1.3.
- **§1.4** **Fourth.** Still section 1.

## Appendix: extras

- **§A.1** **Appendix rule.** Text.
EOF
out=$(R --file "$F" --check); [ -z "$out" ] && ok "fixture: --check is clean" || bad "fixture check: $out"
out=$(R --file "$F" --sizes | cut -d' ' -f1 | tr '\n' ' ')
[ "$out" = "1.1 1.2 1.2.1 1.2.2 1.3 1.4 A.1 " ] && ok "fixture: rules in order, none read in a fence" || bad "fixture numbers: $out"
out=$(R --file "$F" 1.1)
[ "$out" = $'- **§1.1** **Do the first thing.** Then more\n  on an indented line.\n\n  | a | b |\n  |---|---|' ] \
  && ok "fixture: a page keeps its indented lines and table, trailing blanks dropped" || bad "1.1 page: $out"
out=$(R --file "$F" 1.2)
exp=$'- **§1.2** **Parent rule.** Its own text.\n```\n- **§1.9** inside a fence is no rule\n## nor is this heading\n```\n\nSub-rules (read each by its number):\n  §1.2.1 First sub-rule.\n  §1.2.2 No bold phrase'
[[ "$out" == "$exp"* ]] && ok "fixture: a parent's page keeps its fence and lists its sub-rules' leads" || bad "1.2 page: $out"
lead=$(R --file "$F" 1.2 | tail -1)
[ "$(python3 -c 'import sys; print(len(sys.argv[1]))' "$lead")" -eq $((2 + 7 + 200)) ] && [[ "$lead" == *"…" ]] && ok "fixture: no bold phrase: the text's start, cut at 200 with …" || bad "cut lead (${#lead}): $lead"
out=$(R --file "$F" --whole 1.2)
[[ "$out" == *"Its own text."*$'\n\n- **§1.2.1** **First sub-rule.** One.\n\n- **§1.2.2** No bold'* ]] && [[ "$out" != *"Sub-rules"* ]] \
  && ok "fixture: --whole prints the sub-rules' pages" || bad "--whole: $out"
out=$(R --file "$F" 1.3); [ "$out" = "- **§1.3** **Third.** Ends at the subheading." ] && ok "fixture: ### ends a rule" || bad "1.3: $out"
out=$(R --file "$F" 1)
exp=$'§1 First\n  §1.1 Do the first thing.\n  §1.2 Parent rule.\n    §1.2.1 First sub-rule.\n    §1.2.2 No bold'
[[ "$out" == "$exp"* ]] && [[ "$out" == *$'\n  §1.4 Fourth.' ]] && ok "fixture: a section lists its rules, sub-rules indented, past a ###" || bad "section 1: $out"
out=$(R --file "$F" a.1); [ "$out" = "- **§A.1** **Appendix rule.** Text." ] && ok "fixture: the appendix is A" || bad "A.1: $out"
out=$(R --file "$F" 1.1 1.3 9.9 2>/dev/null); rc=$?
[ $rc -eq 2 ] && [[ "$out" == *"Then more"*"Ends at"*"§1 First"* ]] && ok "fixture: several numbers, one missing: the rest print, exit 2" || bad "mixed: rc=$rc $out"
n=$(R --file "$F" --sizes | awk '$1=="1.3"{print $2}')
[ "$n" -eq "$(python3 -c 'print(len("- **§1.3** **Third.** Ends at the subheading."))')" ] \
  && ok "fixture: a page's size is its characters" || bad "size of 1.3: $n"

cat > "$TMP/broken.md" <<'EOF'
## 1. One
- **§1.1** **A.** a
- **§1.1** **B.** again
- **§2.1** **C.** out of its section
- **§1.5.1** **D.** no parent
EOF
out=$(R --file "$TMP/broken.md" --check); rc=$?
[ $rc -eq 1 ] && [[ "$out" == *"§1.1 is used again"* ]] && [[ "$out" == *"§2.1 stands in section 1"* ]] && [[ "$out" == *"§1.5.1 does not follow its parent §1.5"* ]] \
  && ok "--check names a number used twice, one out of its section, and an orphan sub-rule" || bad "broken check: rc=$rc $out"

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
