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
