#!/usr/bin/env bash
# TD-247: review_stats.py --tally counts a review record's findings and tokens per round from its
# tables, --write keeps them in the record, and --verdict warns when they no longer match; and the
# rule beside it (a minor-only fact-check is re-run at most once, SHIP with minors is no BLOCK) is in
# cadence.md §4.8, §4.9 and the procedure; and so is where a design's unread fixes go (TD-415). Offline: one fixture repo in a temp dir.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

R="$TMP/repo"; REC="$R/docs/reviews/TD-001.md"
mkdir -p "$R/docs/reviews" "$R/docs/ledger"; git init -q "$R"
printf '## TD-001: a design\n\n**Priority:** Low\n**Type:** feature\n**Added:** 2026-01-01\n**Status:** Open\n\n**Why:** y\n' > "$R/docs/ledger/TD-001.md"
rs() { python3 "$DC/files/scripts/review_stats.py" --repo "$R" "$@"; }
fixture() {
  cat > "$REC" <<'MD'
# Review record: TD-001

**Design:** docs/plans/x.md
**Class:** in-repo
**Decided:** pending
**Source:** rounds
**Reach:** routine — a reason

| review | round | role | model | tokens | date |
|---|---|---|---|---|---|
| R1 | 1 | fact-check | m | 100 | x |
| R2 | 1 | design | m | 1,000 | x |
| R3 | 2 | design | m | 20 | x |
| R4 | 2 | fact-check (closing) | m | ? | x |
| R5 | 2 | closing-read | m | 7 | x |
| R6 | 2 | judge | m | 3 | x |

| id | round | by | topic | finding | class | status |
|---|---|---|---|---|---|---|
| F1 | 1 | R1 | t | x | minor | applied |
| F2 | 1 | R2 | t | x | build-changing | applied |
| F3 | 1 | R2 | t | x | build-changing | applied |
| F4 | 2 | R4 | t | x | minor | applied |
| F5 | 2 | person | t | x | minor | applied |
MD
}

# 1. the counts, per round and in all
fixture; cp "$REC" "$TMP/before"
cat > "$TMP/want" <<'MD'
| in round | design reviews: findings | fact-checks: findings | closing reads: findings | judge runs | the person's findings | tokens |
|---|---|---|---|---|---|---|
| 1 | 1: 2 build-changing, 0 minor | 1: 0 build-changing, 1 minor | 0 | 0 | 0 | 1100 |
| 2 | 1: 0 build-changing, 0 minor | 1: 0 build-changing, 1 minor | 1: 0 build-changing, 0 minor | 1 | 0 build-changing, 1 minor | 30 + 1 unknown |
| all | 2: 2 build-changing, 0 minor | 2: 0 build-changing, 2 minor | 1: 0 build-changing, 0 minor | 1 | 0 build-changing, 1 minor | 1130 + 1 unknown |
MD
rs --tally TD-1 > "$TMP/out" 2>"$TMP/err"; rc=$?
[ $rc = 0 ] && cmp -s "$TMP/out" "$TMP/want" && ok "1 the counts per round, by kind and class, with tokens" || bad "1 rc=$rc $(diff "$TMP/out" "$TMP/want") $(cat "$TMP/err")"
cmp -s "$REC" "$TMP/before" && ok "1b without --write the record is untouched" || bad "1b the record changed"

# 2. --write: the block at the end, the rest byte for byte; a second run changes nothing
V0=$(rs --verdict TD-1 2>"$TMP/err0"); W0=$(grep -c tallies "$TMP/err0")
rs --tally TD-1 --write > "$TMP/out" 2>&1; rc=$?
head -c "$(wc -c < "$TMP/before")" "$REC" | cmp -s - "$TMP/before" && [ $rc = 0 ] && grep -q '^wrote the tallies' "$TMP/out" \
  && [ "$(sed -n '/^<!-- tallies:/,/^<!-- \/tallies -->/p' "$REC" | grep '^|')" = "$(cat "$TMP/want")" ] \
  && ok "2 --write appends the block and leaves the record's own text alone" || bad "2 rc=$rc $(cat "$TMP/out")"
cp "$REC" "$TMP/written"; rs --tally TD-1 --write > "$TMP/out" 2>&1
cmp -s "$REC" "$TMP/written" && grep -q 'are current' "$TMP/out" && ok "2b a rewrite with the same rows changes nothing" || bad "2b $(cat "$TMP/out")"
V1=$(rs --verdict TD-1 2>"$TMP/err1")
[ -n "$V0" ] && [ "$V0" = "$V1" ] && [ "$W0" = 0 ] && ! grep -q tallies "$TMP/err1" \
  && ok "2c --verdict reads the record the same with the block, and warns of neither none nor a current one" || bad "2c $V1 $(cat "$TMP/err0" "$TMP/err1")"

# 3. a fixed finding's row makes the block stale: --verdict says so, --write cures it in place
sed -i 's/^| F4 .*/&\n| F6 | 2 | R4 | t | x | minor | applied |/' "$REC"; echo "a line after the block" >> "$REC"
rs --verdict TD-1 2>"$TMP/err" >/dev/null; rc=$?
[ $rc = 0 ] && grep -q 'tallies are not what the rows give: run review_stats.py --tally TD-001 --write' "$TMP/err" && ok "3 --verdict warns of stale tallies" || bad "3 rc=$rc $(cat "$TMP/err")"
rs --tally TD-1 --write >/dev/null; rs --verdict TD-1 2>"$TMP/err" >/dev/null
! grep -q tallies "$TMP/err" && [ "$(grep -c '^<!-- tallies:' "$REC")" = 1 ] && grep -q '^| 2 |.*0 build-changing, 2 minor' "$REC" && [ "$(tail -1 "$REC")" = "a line after the block" ] \
  && ok "3b --write rewrites the one block where it stands" || bad "3b $(cat "$TMP/err" "$REC")"

# 4. refused, nothing written: a row the counts would miss, a broken pair, no record, bad usage
refuse() { # name, text the reason holds
  cp "$REC" "$TMP/before"; rs --tally TD-1 --write > "$TMP/out" 2>"$TMP/err"; local rc=$?
  [ $rc = 2 ] && [ ! -s "$TMP/out" ] && grep -q "$2" "$TMP/err" && cmp -s "$REC" "$TMP/before" && ok "$1: refused, nothing written" || bad "$1 rc=$rc $(cat "$TMP/out" "$TMP/err")"
}
fixture; sed -i 's/^| F2 | 1 | R2 /| F2 | 1 | R9 /' "$REC"; refuse "4 a finding by a review the table lacks" "R9"
fixture; sed -i 's/^| R3 | 2 /| R3 | two /' "$REC"; refuse "4b a Reviews row with no round" "R3"
fixture; sed -i 's/^| F5 | 2 /| F5 | ? /' "$REC"; refuse "4c a person's finding with no round" "F5"
fixture; rs --tally TD-1 --write >/dev/null; sed -i '/^<!-- \/tallies -->/d' "$REC"; refuse "4d a tallies block with no end" "not one"
rs --verdict TD-1 2>"$TMP/err" >/dev/null; grep -q 'tallies:.*not one' "$TMP/err" && ok "4e ... and --verdict warns of it" || bad "4e $(cat "$TMP/err")"
fixture; rs --tally TD-1 --write >/dev/null; sed -i '/^<!-- tallies:/d' "$REC"; refuse "4h a tallies block with no beginning" "not one"
fixture; rs --tally TD-1 --write >/dev/null; sed -i 's/^| F2 | 1 | R2 /| F2 | 1 | R9 /' "$REC"; rs --verdict TD-1 >"$TMP/out" 2>"$TMP/err"; rc=$?
[ $rc = 2 ] && [ ! -s "$TMP/out" ] && grep -q 'cannot count the verdict.*F2 names review .R9' "$TMP/err" && ok "4i an unread row: --verdict refuses, naming it (TD-349)" || bad "4i rc=$rc $(cat "$TMP/out" "$TMP/err")"
sed -i 's/^\*\*Decided:\*\* pending/**Decided:** 2026-01-02/' "$REC"; rs --verdict TD-1 >"$TMP/out" 2>"$TMP/err"; rc=$?
[ $rc = 0 ] && [ "$(tail -1 "$TMP/out")" = "next: done" ] && grep -q 'tallies cannot be checked while a row is not read: fix the row' "$TMP/err" && ok "4j ... a decided record answers done, and is told to fix the row" || bad "4j rc=$rc $(cat "$TMP/out" "$TMP/err")"
# TD-349: an escaped pipe is a cell's text; a row with more cells than its header is not read
fixture; rs --tally TD-1 >"$TMP/plain"; sed -i 's/^\(| F2 .*| \)x |/\1`a \\| b` or \\| |/' "$REC"
grep -qF '`a \| b` or \| |' "$REC" && rs --tally TD-1 >"$TMP/out" 2>"$TMP/err" && cmp -s "$TMP/out" "$TMP/plain" && [ ! -s "$TMP/err" ] && ok "4k a finding with escaped pipes tallies the same" || bad "4k $(cat "$TMP/out" "$TMP/err")"
fixture; sed -i 's/^| F2 | 1 | R2 | t |/| F2 | 1 | R2 | t | a mechanism |/' "$REC"; refuse "4l a findings row with an extra cell" "F2.*8 cells where its header has 7"
fixture; sed -i 's/^| R3 | 2 | design |/| R3 | 2 | design | extra |/' "$REC"; refuse "4m a Reviews row with an extra cell" "R3.*7 cells where its header has 6"
# TD-364: a row with no opening or closing pipe, of either table
fixture; sed -i '/^| F2 /s/ |$//' "$REC"; refuse "4o a findings row with no closing pipe" "findings row '| F2 .*it has no closing |"
fixture; sed -i '/^| F2 /s/^| //' "$REC"; refuse "4p a findings row with no opening pipe" "findings row 'F2 .*it has no opening |"
fixture; sed -i '/^| R3 /s/ |$//' "$REC"; refuse "4q a Reviews row with no closing pipe" "Reviews row '| R3 .*it has no closing |"
fixture; sed -i '/^| R3 /s/^| //' "$REC"; refuse "4r a Reviews row with no opening pipe" "Reviews row 'R3 .*it has no opening |"
# TD-371: a header with no opening or closing pipe, of either table; no findings table at all is still clean
for t in "id findings" "review Reviews"; do
  read -r first name <<< "$t"
  fixture; sed -i "/^| $first /s/ |\$//" "$REC"; refuse "4s the $name header with no closing pipe" "the $name table's header '| $first .*has no closing |"
  fixture; sed -i "/^| $first /s/^| //" "$REC"; refuse "4t the $name header with no opening pipe" "the $name table's header '$first .*has no opening |"
done
fixture; sed -i '/^| id /,$d' "$REC"; rs --tally TD-1 >"$TMP/out" 2>"$TMP/err"; rc=$?
[ $rc = 0 ] && grep -q '^| all | 2: 0 build-changing, 0 minor |' "$TMP/out" && [ ! -s "$TMP/err" ] && ok "4u no findings table at all: clean" || bad "4u rc=$rc $(cat "$TMP/out" "$TMP/err")"
# TD-354: findings that quote a comment's marks, in two rows, or the opening one alone over a tallies block
for close in '^| F4 ' '^$'; do
  fixture; rs --tally TD-1 --write >/dev/null; rs --tally TD-1 >"$TMP/plain"
  sed -i -e '/^| F2 /s/| x |/| a `<!--` mark |/' -e "/$close/s/| x |/| a \`-->\` mark |/" "$REC"; cp "$REC" "$TMP/before"
  grep -qF '| a `<!--` mark |' "$REC" && rs --tally TD-1 >"$TMP/out" 2>"$TMP/err" && cmp -s "$TMP/out" "$TMP/plain" && [ ! -s "$TMP/err" ] \
    && rs --tally TD-1 --write >/dev/null && cmp -s "$REC" "$TMP/before" && ! rs --verdict TD-1 2>&1 | grep -q tallies \
    && ok "4n quoted comment marks tally the same, and the block stays current ($close)" || bad "4n $close $(cat "$TMP/out" "$TMP/err")"
done
rs --tally TD-2 >/dev/null 2>"$TMP/err"; [ $? = 2 ] && grep -q 'no docs/reviews/TD-002.md' "$TMP/err" && ok "4f no record: exit 2" || bad "4f $(cat "$TMP/err")"
u=0
for args in "--write" "--tally nope" "--tally TD-1 --json" "--tally TD-1 --verdict TD-1" "--write --verdict TD-1" "--tally TD-1 --after-round" "--tally TD-1 --since 2026-01-01"; do
  # shellcheck disable=SC2086
  rs $args >/dev/null 2>&1; [ $? = 2 ] || { u=1; echo "  accepted: $args"; }
done
[ $u = 0 ] && ok "4g a flag that does not go with it: exit 2" || bad "4g"

# 5. the rule is written in each place a session reads it
D="$DC/files/docs"
s48=$(python3 "$DC/files/scripts/cadence_rule.py" --whole 4.8); s49=$(python3 "$DC/files/scripts/cadence_rule.py" 4.9.1)
case "$s48" in *"all minor is re-run at most once"*"over the changed lines only"*"--tally TD-<n> --write"*) ok "5 §4.8: one re-run over the changed lines, the counts generated";; *) bad "5 §4.8";; esac
case "$s48" in *"until it raises nothing"*) bad "5b §4.8 still repeats until it raises nothing";; *) ok "5b §4.8 no longer repeats until nothing is raised";; esac
case "$s49" in *"with minor findings is not a \`BLOCK\`"*) ok "5c §4.9.1: SHIP with minor findings is not a BLOCK";; *) bad "5c §4.9.1";; esac
grep -q 're-run at most once' "$D/procedures/cadence.md" && grep -q -- '--tally TD-<n> --write' "$D/procedures/cadence.md" && ! grep -q 'nothing to change' "$D/procedures/cadence.md" \
  && ok "5d the procedure says the same" || bad "5d"
# TD-415: a Go pressed in a tool sends no session, so a design's unread fixes are in its builds before the item is raised
page() { python3 "$DC/files/scripts/cadence_rule.py" "$1"; }
p20=$(page 4.8.20)
grep -q '^ *- Before you raise the item, first or later, put each fix no review has read into the Fix of the build it concerns.*take that mark off a fix a review has read since' <<< "$p20" \
  && grep -q '^ *- A question already asked.*a fix no review has read that its builds lack is put into them' <<< "$p20" \
  && ok "5g §4.8.20: the unread fixes go into the builds before the item is raised" || bad "5g §4.8.20"
go=$(page 4.8.21 | grep '^ *- `Go`:')
[ -n "$go" ] && ! grep -qiE "fix|finding" <<< "${go/; the builds already hold the fixes no review has read (§4.8.20)/}" && grep -qF 'write `Go by: <person>` and `Decided:`' <<< "$go" \
  && ok "5h §4.8.21: a Go leaves only the record's two lines to write" || bad "5h §4.8.21: $go"
item=$(sed -n '/^ *- `item` —/,/^ *- `revise` —/p' "$D/procedures/cadence.md" | tr -s ' \n' ' ')
after=$(sed -n '/After the item, the session acting/,/^$/p' "$D/procedures/cadence.md")
grep -qF 'before you ask, each fix no review has read is in the Fix of the build it concerns' <<< "$item" \
  && grep -qF 'the mark is off a fix a review has read since' <<< "$item" && grep -qF 'its builds lack such a fix, put it in now' <<< "$item" \
  && [ -n "$after" ] && ! grep -qiE 'fix|finding' <<< "$after" \
  && ok "5i the procedure puts them in at its item step, and not after the answer" || bad "5i the procedure"

T="$D/adr-template.md"
want="id round by topic finding class status"
tpl=$(sed -n 's/^| id | \(.*\) |$/id | \1/p' "$T" | sed 's/ | / /g')
rule=$(python3 - "$D/cadence.md" <<'PY'
import re, sys
s = re.search(r"The \*\*findings table\*\* has seven columns: (.*?)\.", open(sys.argv[1]).read()).group(1)
while (t := re.sub(r"\([^()]*\)", "", s)) != s:
    s = t
print(" ".join(x.strip() for x in s.split(",")))
PY
)
[ "$tpl" = "$want" ] && [ "$rule" = "$want" ] && ok "5e §4.8.18 and the template name the same seven columns" || bad "5e template: $tpl; rule: $rule"
case "$s48" in *'a pipe inside a cell as `\|`'*) grep -qF 'a pipe inside a cell as `\|`' "$T" && ok "5f ... and the escape";; *) false;; esac || bad "5f"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
