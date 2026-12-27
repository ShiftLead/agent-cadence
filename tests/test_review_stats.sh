#!/usr/bin/env bash
# TD-204 (ADR 2026-10-30-review-outcomes rule 4, tests rule 7): review_stats.py rebuilds the review
# outcomes from the roster's docs/reviews/ records and ledgers. Offline: two fixture repos on a
# temporary roster; HOME/XDG_CONFIG_HOME/AGENT_CADENCE_REG_DIR are temp dirs. Dates derive from today.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RS="$DC/files/scripts/review_stats.py"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg"
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR"
unset CADENCE_DESIGN_ROUNDS CADENCE_DESIGN_ROUNDS_WIDE
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
day() { python3 -c "import datetime,sys; print(datetime.date.today() - datetime.timedelta(days=int(sys.argv[1])))" "$1"; }
TODAY=$(day 0); OLD=$(day 30); RECENT=$(day 2)
A="$TMP/repos/alpha"; B="$TMP/repos/beta"
mkdir -p "$A/docs/reviews" "$B/docs/reviews"
printf '%s\n%s\n' "$A" "$B" > "$AGENT_CADENCE_REG_DIR/repos.txt"

rec() {  # $1 path, $2 class, $3 decided, $4 source, then the tables on stdin
  { printf '# Review record: x\n\n**Design:** docs/plans/x.md\n**Class:** %s\n**Decided:** %s\n**Source:** %s\n\n' "$2" "$3" "$4"; cat; } > "$1"
}
rec "$A/docs/reviews/TD-001.md" in-repo "$OLD" rounds <<'EOF'
| review | round | role | model | tokens | date |
|---|---|---|---|---|---|
| R1 | 1 | fact-check | claude-sonnet-5-5 | 100 | x |
| R2 | 1 | design | claude-sonnet-5-5 | 200 | x |
| R3 | 1 | design | claude-fable-5-1 | 300 | x |
| R4 | 2 | design | claude-sonnet-5-5 | 50 | x |
| R5 | 2 | design | claude-fable-5-1 | 60 | x |
| R6 | 2 | fact-check | claude-sonnet-5-5 | 10 | x |

| id | round | by | topic | finding | class | status |
|---|---|---|---|---|---|---|
| F1 | 1 | R1 | t | a false claim | build-changing | applied |
| F2 | 1 | R2 | t | a gap | build-changing | applied |
| F3 | 1 | R3 | t | wording | minor | applied |
| F4 | 2 | R4 | t | wording | minor | applied |
EOF
rec "$A/docs/reviews/TD-002.md" wide pending rounds <<'EOF'
| review | round | role | model | tokens | date |
|---|---|---|---|---|---|
| R1 | 1 | design | sonnet? | ? | x |
| R2 | 1 | design | claude-fable-5-1 | 400 | x |

| id | round | by | topic | finding | class | status |
|---|---|---|---|---|---|---|
| F1 | 1 | R1 | t | a gap | build-changing | open |
EOF
rec "$A/docs/reviews/TD-003.md" in-repo "$RECENT" backfill <<'EOF'
| review | round | role | model | tokens | date |
|---|---|---|---|---|---|
| R1 | 1 | design | sonnet? | ? | x |

| id | round | by | topic | finding | class | status |
|---|---|---|---|---|---|---|
| F1 | 1 | R1 | ? | (not recorded) | unlabelled | ? |
| F2 | 1 | R1 | ? | (not recorded) | unlabelled | ? |
| F3 | 1 | R1 | ? | (not recorded) | unlabelled | ? |
EOF
rec "$A/docs/reviews/TD-004.md" in-repo "$OLD" backfill <<'EOF'
| review | round | role | model | tokens | date |
|---|---|---|---|---|---|
| R1 | 1 | design | sonnet? | ? | x |
EOF
rec "$B/docs/reviews/TD-005.md" wide "$OLD" rounds <<'EOF'
| review | round | role | model | tokens | date |
|---|---|---|---|---|---|
| R1 | 1 | design | claude-sonnet-5-5 | 1000 | x |
| R2 | 2 | design | claude-sonnet-5-5 | 500 | x |

| id | round | by | topic | finding | class | status |
|---|---|---|---|---|---|---|
| F1 | 1 | R1 | t | x | build-changing | applied |
| F2 | 1 | R1 | t | x | build-changing | applied |
| F3 | 1 | R1 | t | x | minor | applied |
EOF

ent() {  # $1 id, $2 added, then extra header lines and body on stdin
  printf '\n## %s: entry %s\n\n**Priority:** Low\n**Added:** %s\n' "$1" "$1" "$2"; cat; printf '\n'
}
{ printf '# ledger\n'
  ent TD-001 "$OLD" <<< $'**Status:** Open.\n\n**Why:** the design.'
  ent TD-002 "$OLD" <<< $'**Status:** Open.\n\n**Why:** the wide design.'
  ent TD-003 "$OLD" <<< $'**Status:** Open.\n\n**Why:** a backfilled design.'
  ent TD-010 "$TODAY" <<< $'**Escaped from:** TD-001 (missed the case)\n\n**Why:** broke.'
  ent TD-011 "$TODAY" <<< $'**Escaped from:** TD-009\n\n**Why:** broke.'
  ent TD-012 "$TODAY" <<< $'**Escaped from:** gamma#TD-1\n\n**Why:** broke.'
  ent TD-013 "$TODAY" <<< $'**Escaped from:** `BETA#td-5`\n\n**Why:** broke.'
  ent TD-014 "$TODAY" <<< $'**Status:** Open.\n\n**Why:** the build of TD-001 fails on a case.'
  ent TD-015 "$TODAY" <<< $'**Status:** Open.\n\n**Why:** TD-016 left a hole.'
  ent TD-016 "$TODAY" <<< $'**Part of:** TD-001\n\n**Why:** a build.'
  ent TD-017 "$OLD" <<< $'**Status:** Open.\n\n**Why:** an old one citing TD-001.'
  ent TD-018 "$TODAY" <<< $'**Escaped from:** nonsense!\n\n**Why:** broke.'
  ent TD-021 "$TODAY" <<< $'**Status:** Open.\n\n**Why:** a quoted `<!--` hides\nTD-001 from the search, up to `-->`.\n<!-- never TD-002,\nin a comment -->'
  ent TD-019 "$TODAY" <<< $'**Escaped from:** TD-004\n\n**Why:** broke.'
} > "$A/docs/technical_debt.md"
printf '# archive\n' > "$A/docs/technical_debt_archive.md"
mkdir -p "$B/docs/ledger/archive"   # beta's ledger is v2: one file per entry
printf '# ledger\n' > "$B/docs/ledger/README.md"
ent TD-020 "$TODAY" <<< $'**Escaped from:** alpha#TD-002\n**Resolved:** '"$TODAY"$'\n\n**Why:** broke.' | sed '1d' > "$B/docs/ledger/archive/TD-020.md"

snap() { find "$TMP/repos" -type f -exec sha256sum {} + | sort; }
before=$(snap)
OUT="$AGENT_CADENCE_REG_DIR/review-stats"
J="$OUT/design-rounds.json"
q() { python3 -c "import json,sys; D=json.load(open(sys.argv[1])); R={(r['repo'], r['td']): r for r in D}; print($1)" "$J"; }

# 1. a run over the roster writes beside it, and nothing into a repo
out=$(python3 "$RS" 2>&1); rc=$?
[ "$rc" = 0 ] && [ -f "$J" ] && [ -f "$OUT/design-rounds.md" ] && [ -f "$OUT/trial.md" ] && [ "$(snap)" = "$before" ] \
  && ok "1 output lands in review-stats/ beside the roster; no repo file changes" || bad "1 rc=$rc $out"
[ "$(q 'len(D)')" = 5 ] && ok "1b one row per record over both repos" || bad "1b $(q 'len(D)')"

# 2. a record's tables: design reviews, fact-checks apart, a clean review, build-changing per round
[ "$(q "R['alpha','TD-001']['reviews'], R['alpha','TD-001']['fact_checks'], R['alpha','TD-001']['rounds']")" = "4 2 2" ] \
  && ok "2 design reviews and fact-checks counted apart, rounds from the table" || bad "2 $(q "R['alpha','TD-001']")"
[ "$(q "R['alpha','TD-001']['build_changing_per_round']")" = "{'reviews': [1, 0], 'fact_checks': [1, 0], 'closing_reads': [0, 0], 'judges': [0, 0]}" ] \
  && ok "2b build-changing per round, reviews' and fact-checks' apart" || bad "2b $(q "R['alpha','TD-001']['build_changing_per_round']")"
[ "$(q "[x['total_findings'] for x in R['alpha','TD-001']['reviews_detail']]")" = "[1, 1, 1, 0]" ] \
  && ok "2c a review with no findings rows is clean" || bad "2c"
[ "$(q "R['alpha','TD-001']['tokens_by_model']")" = "{'claude-sonnet-5-5': 360, 'claude-fable-5-1': 360}" ] \
  && [ "$(q "R['alpha','TD-002']['tokens_unknown']")" = 1 ] \
  && ok "2d tokens summed by model, an unknown one counted apart" || bad "2d $(q "R['alpha','TD-001']['tokens_by_model']")"

# 3. unlabelled rows: the proxy only
[ "$(q "R['alpha','TD-003']['reviews_detail'][0]['build_changing'], R['alpha','TD-003']['reviews_detail'][0]['total_findings'], R['alpha','TD-003']['build_changing_per_round']['reviews']")" = "None 3 [0]" ] \
  && ok "3 unlabelled rows count toward the total-findings proxy, never as build-changing" || bad "3"

# 4. Decided: a date, and pending
[ "$(q "R['alpha','TD-001']['decided'], R['alpha','TD-001']['aged'], R['alpha','TD-002']['decided'], R['alpha','TD-002']['aged'], R['alpha','TD-003']['aged']")" = "$OLD True pending False False" ] \
  && ok "4 Decided read as a date or pending; pending and young designs are not aged" || bad "4"

# 5. Escaped from: resolved (bare and a mixed-case <repo>#), unresolved, out of scope
md="$OUT/design-rounds.md"
grep -qF '| alpha#TD-010 | `TD-001` | resolved | alpha#TD-001 |' "$md" \
  && grep -qF '| alpha#TD-013 | `BETA#td-5` | resolved | beta#TD-005 |' "$md" \
  && ok "5 Escaped from: resolves for TD-NNN and a mixed-case <repo>#TD-NNN" || bad "5 $(grep '^| alpha#' "$md")"
grep -qF '| alpha#TD-011 | `TD-009` | unresolved |' "$md" && grep -qF '| alpha#TD-012 | `gamma#TD-1` | out of scope |' "$md" \
  && grep -qF '| alpha#TD-018 | `nonsense!` | unresolved |' "$md" \
  && ok "5b an unresolved, an unreadable and an out-of-scope value are each listed" || bad "5b"
[ "$(q "[d['where'] for d in R['alpha','TD-001']['post_build_defects']], [d['where'] for d in R['beta','TD-005']['post_build_defects']], [d['where'] for d in R['alpha','TD-002']['post_build_defects']]")" \
  = "['alpha#TD-010'] ['alpha#TD-013'] ['beta#TD-020']" ] \
  && ok "5c only resolved escapes attach to designs, archived defects in a v2 ledger included" || bad "5c"

# 6. escape rates: aged rounds designs only; pending/young and backfill listed apart
grep -qF '| in-repo | 1 | 1 | 1/1 (100%) | 0 | 2 |' "$md" && grep -qF '| wide | 1 | 1 | 1/1 (100%) | 1 | 0 |' "$md" \
  && ok "6 escape rate over aged rounds designs; a pending design and an aged backfill record with an escape are not rated" || bad "6 $(grep -A4 '^## Escapes' "$md")"

# 7. --candidates: a citing defect, the Part of: hop, a design with no record; --since compares Added:
c=$(python3 "$RS" --candidates --json)
cq() { python3 -c "import json,sys; c=json.loads(sys.argv[1]); print($1)" "$c"; }
[ "$(cq "sorted((x['id'], x['design'], x['where'], x['via']) for x in c['cites'] if x['id'] in ('TD-014', 'TD-015'))")" \
  = "[('TD-014', 'alpha#TD-001', 'Why', None), ('TD-015', 'alpha#TD-001', 'Why', 'TD-016 (Part of: TD-001)')]" ] \
  && ok "7 a defect citing a design, and one citing a build whose Part of: names it (the hop shown)" || bad "7 $(cq "c['cites']")"
[ "$(cq "[(x['id'], x['where']) for x in c['cites'] if x['id'] == 'TD-016']")" = "[('TD-016', 'Part of')]" ] \
  && ok "7a a citation in a header field names the field" || bad "7a"
[ "$(cq "[x['id'] for x in c['cites'] if x['id'] in ('TD-010', 'TD-013')]")" = "[]" ] \
  && ok "7b an entry already carrying Escaped from: is no candidate" || bad "7b"
[ "$(cq "[(x['id'], x['design']) for x in c['designs_without_record']]")" = "[('TD-011', 'alpha#TD-009')]" ] \
  && ok "7c an Escaped from: design with no record file is listed" || bad "7c $(cq "c['designs_without_record']")"
[ "$(cq "[(x['id'], x['design']) for x in c['cites'] if x['id'] == 'TD-021']")" = "[('TD-021', 'alpha#TD-001')]" ] \
  && ok "7e a citation between two quoted comment marks is found, one in a comment is not (TD-354)" || bad "7e $(cq "c['cites']")"
c=$(python3 "$RS" --candidates --since "$(day 29)" --json)
[ "$(cq "'TD-017' in [x['id'] for x in c['cites']], 'TD-014' in [x['id'] for x in c['cites']]")" = "False True" ] \
  && c=$(python3 "$RS" --candidates --since "$OLD" --json) && [ "$(cq "'TD-017' in [x['id'] for x in c['cites']]")" = True ] \
  && ok "7d --since keeps entries Added on or after the date, the day itself included" || bad "7d"

# 8. --repo limits the scope
python3 "$RS" --repo "$A" >/dev/null 2>&1
[ "$(q 'len(D)')" = 4 ] && grep -qF '| alpha#TD-013 | `BETA#td-5` | out of scope |' "$md" \
  && ok "8 --repo reads one repo; another repo's design is out of scope" || bad "8 $(q 'len(D)')"

# 9. stateless: an Escaped from: added after a run is counted by the next
python3 - "$A/docs/technical_debt.md" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
s = s.replace("**Added:** %s\n**Status:** Open.\n\n**Why:** the build of TD-001" % s.split("## TD-014")[1].split("**Added:** ")[1][:10],
              "**Added:** %s\n**Escaped from:** TD-001\n\n**Why:** the build of TD-001" % s.split("## TD-014")[1].split("**Added:** ")[1][:10])
open(p, "w").write(s)
PY
grep -q '^\*\*Escaped from:\*\* TD-001$' "$A/docs/technical_debt.md" || bad "9 the fixture edit did not apply"
python3 "$RS" >/dev/null 2>&1
[ "$(q "[d['where'] for d in R['alpha','TD-001']['post_build_defects']]")" = "['alpha#TD-010', 'alpha#TD-014']" ] \
  && ok "9 an Escaped from: added since the last run is counted by the next" || bad "9 $(q "R['alpha','TD-001']['post_build_defects']")"

# 10. the port matches the frozen aggregate.py and trial_rules.py over the same json (run from a copy)
F="$TMP/frozen"; mkdir -p "$F"
cp "$DC/docs/review-data/aggregate.py" "$DC/docs/review-data/trial_rules.py" "$F/"
cp "$J" "$F/design-rounds.json"
(cd "$F" && python3 aggregate.py >/dev/null && python3 trial_rules.py >/dev/null) || bad "10 the frozen scripts did not run"
agg() { grep -E '^\| (in-repo|wide) \| [0-9]+ \| [^|]+ / [^|]+ / [^|]+ \| [^|]+ / [^|]+ / [^|]+ \|$|^- \*\*(Distribution of|In-repo rounds within|Wide rounds within)' "$1"; }
l3()  { grep '^- \*\*Median last review' "$1" | sed 's/.*): in-repo/in-repo/'; }
[ -n "$(agg "$md")" ] && [ "$(agg "$md")" = "$(agg "$F/design-rounds.md")" ] \
  && [ "$(l3 "$md")" = "$(l3 "$F/design-rounds.md")" ] \
  && ok "10 the aggregates match aggregate.py's" || bad "10 port:
$(agg "$md"; l3 "$md")
frozen:
$(agg "$F/design-rounds.md"; l3 "$F/design-rounds.md")"
cols() { awk -F'|' -v n="$2" 'NF == n + 2 && $2 !~ /^-/ && $2 !~ /class|cap/' "$1"; }
for n in 13 11 9; do
  p=$(cols "$OUT/trial.md" $n); f=$(cols "$F/trial-rev18.md" $n)
  [ "$n" = 9 ] && f=$(grep -E '^\| [0-9] \| (primary|strict) \|' "$F/trial-rev18.md") && p=$(grep -E '^\| [0-9] \| (primary|strict) \|' "$OUT/trial.md")
  [ -n "$p" ] && [ "$p" = "$f" ] && ok "10b the trial's $n-column table matches trial_rules.py's" || bad "10b $n columns: port:
$p
frozen:
$f"
done

# 10c. Age is strictly more than --aged days (TD-001 was Decided 30 days ago)
python3 "$RS" --aged 30 >/dev/null 2>&1; a30=$(q "R['alpha','TD-001']['aged']")
python3 "$RS" --aged 29 >/dev/null 2>&1; a29=$(q "R['alpha','TD-001']['aged']")
[ "$a30 $a29" = "False True" ] && ok "10c a design Decided exactly --aged days ago is not aged yet" || bad "10c $a30 $a29"

# 10d. each repo's caps: beta's design-rounds-wide 1 ends TD-005 at the cap; alpha keeps the defaults
printf 'design-rounds-wide = 1\ndesign-rounds = "x"\n' > "$B/docs/cadence.toml"
python3 "$RS" >/dev/null 2>&1
[ "$(q "R['beta','TD-005']['caps'], R['alpha','TD-001']['caps']")" = "{'in-repo': 4, 'wide': 1} {'in-repo': 4, 'wide': 6}" ] \
  && grep -qE '^\| wide \| TD-005 [^|]*\| 2 \| 1 \| 2 \| cap \| 1 \|' "$OUT/trial.md" \
  && ok "10d the trial runs each design at its repo's caps; a bad key falls back alone" || bad "10d $(q "R['beta','TD-005']['caps']") $(grep TD-005 "$OUT/trial.md")"
rm "$B/docs/cadence.toml"

# 10e. bad input is reported, never a crash: a Decided that is no date, a round 0 row, a repeated
# review id, an unreadable record an escape names; and --repo resolves its own <repo># off the roster
X="$TMP/repos/delta"; mkdir -p "$X/docs/reviews"
rec "$X/docs/reviews/TD-001.md" in-repo 2026-13-45 rounds <<'EOF'
| review | round | role | model | tokens | date |
|---|---|---|---|---|---|
| R1 | 0 | design | m | 5 | x |
| R2 | 1 | design | m | 7 | x |
| R2 | 1 | design | m | 1000 | x |
EOF
printf '# Review record\n\n**Class:**\n' > "$X/docs/reviews/TD-002.md"
{ printf '# ledger\n'; ent TD-010 "$TODAY" <<< $'**Escaped from:** delta#TD-1'; ent TD-011 "$TODAY" <<< $'**Escaped from:** TD-002'; } > "$X/docs/technical_debt.md"
out=$(python3 "$RS" --repo "$X" 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$(q "R['delta','TD-001']['decided'], R['delta','TD-001']['reviews'], R['delta','TD-001']['tokens_by_model']")" = "pending 1 {'m': 7}" ] \
  && grep -q "is no date" "$OUT/design-rounds.md" && grep -q "twice" "$OUT/design-rounds.md" && grep -q "R1 | 0 |" "$OUT/design-rounds.md" \
  && ok "10e a bad date, a round 0 and a repeated review id are reported, the rest read" || bad "10e rc=$rc $out"
grep -qF '| delta#TD-010 | `delta#TD-1` | resolved | delta#TD-001 |' "$OUT/design-rounds.md" \
  && grep -qF '| delta#TD-011 | `TD-002` | unresolved |' "$OUT/design-rounds.md" \
  && ok "10f --repo resolves its own <repo># off the roster; an escape naming an unreadable record is unresolved" || bad "10f $(grep '^| delta' "$OUT/design-rounds.md")"

# 12. TD-432: a pull request and `unknown` are states of their own, looked up nowhere, and rate no design
python3 "$RS" >/dev/null 2>&1
rates() { sed -n '/^## Escapes/,/^## Build-changing/p' "$md"; }
states() { python3 -c "import json,sys; print(json.dumps(json.loads(sys.argv[1])['escapes'], sort_keys=True))" "$(python3 "$RS" --json)"; }
rates0=$(rates); des0=$(q "[(r['td'], r['post_build_defects']) for r in D]"); st0=$(states)
cp "$A/docs/technical_debt.md" "$TMP/ledger.before"
n=30
for v in '#123 (its build)' 'beta#45' '`!67`' 'gamma!89' 'group/sub/proj!9' 'unknown' 'Unknown, the file is new' 'unknwon' '#12x' 'PR#7x' '#0' '(see#12' '..#TD-1'; do
  ent "TD-0$n" "$TODAY" <<< "**Escaped from:** $v"$'\n\n**Why:** TD-001 broke.' >> "$A/docs/technical_debt.md"; n=$((n+1))
done
st1=$(states)
row() { grep -F "| alpha#$1 | \`$2\` | $3 |" "$md"; }
[ "$(row TD-030 '#123' 'pull request')" = '| alpha#TD-030 | `#123` | pull request | - | - |' ] && [ -n "$(row TD-031 'beta#45' 'pull request')" ] \
  && [ -n "$(row TD-032 '!67' 'pull request')" ] && [ -n "$(row TD-033 'gamma!89' 'pull request')" ] && [ -n "$(row TD-034 'group/sub/proj!9' 'pull request')" ] \
  && ok "12 #n, <repo>#n, !n and <repo>!n are listed as pull requests, a repo off the roster (gamma) too" || bad "12 $(grep '^| alpha#TD-03' "$md")"
[ -n "$(row TD-035 unknown unknown)" ] && [ -n "$(row TD-036 Unknown unknown)" ] && ok "12b unknown is listed as unknown, in any case" || bad "12b $(grep '^| alpha#TD-03' "$md")"
[ -n "$(row TD-037 unknwon unresolved)" ] && [ -n "$(row TD-038 '#12x' unresolved)" ] && [ -n "$(row TD-039 'PR#7x' unresolved)" ] && [ -n "$(row TD-040 '#0' unresolved)" ] \
  && [ -n "$(row TD-041 '(see#12' unresolved)" ] && [ -n "$(row TD-042 '..#TD-1' unresolved)" ] \
  && [ "$({ row TD-037 unknwon unresolved; row TD-042 '..#TD-1' unresolved; } | grep -cF 'write #n, <repo>#n, !n or <repo>!n (a pull request), TD-NNN or <repo>#TD-NNN (a design), or unknown')" = 2 ] \
  && ok "12c a misspelled value stays unresolved, and is told every form" || bad "12c $(grep -E '^\| alpha#TD-0(3|4)' "$md")"
python3 - "$st0" "$st1" <<'PY' && grep -q '^\*\*By state:\*\* .*pull request 5, .*unknown 2, unresolved ' "$md" && ok "12d each state is counted apart, in the summary and the page" || bad "12d $st0 -> $st1 $(grep 'By state' "$md")"
import collections, json, sys
a, b = (collections.Counter(json.loads(x)) for x in sys.argv[1:])
sys.exit(b - a != {"pull request": 5, "unknown": 2, "unresolved": 6} or a["pull request"] or a["unknown"])
PY
[ -n "$rates0" ] && [ "$(rates)" = "$rates0" ] && [ "$(q "[(r['td'], r['post_build_defects']) for r in D]")" = "$des0" ] \
  && ok "12e the design escape rate, and each design's defects, are the same with and without them" || bad "12e $(rates)"
c=$(python3 "$RS" --candidates --json)
[ "$(cq "[x['id'] for k in ('cites', 'designs_without_record') for x in c[k] if 'TD-030' <= x['id'] <= 'TD-042']")" = "[]" ] \
  && [ "$(cq "[(x['id'], x['design']) for x in c['designs_without_record']]")" = "[('TD-011', 'alpha#TD-009')]" ] \
  && ok "12f --candidates: an entry with any value is no candidate, and none names a design with no record" || bad "12f $c"
mv "$TMP/ledger.before" "$A/docs/technical_debt.md"

# 11. usage: no roster, a --repo that is no directory
AGENT_CADENCE_REG_DIR="$TMP/none" python3 "$RS" >/dev/null 2>&1; rc1=$?
python3 "$RS" --repo "$TMP/nope" >/dev/null 2>&1; rc2=$?
[ "$rc1" = 2 ] && [ "$rc2" = 2 ] && ok "11 no roster or a missing --repo exits 2" || bad "11 rc=$rc1/$rc2"

# TD-387: the per-round column is reviews / fact-checks / closing reads, a round a group; an older record has no closing reads
got=$(python3 - "$DC/files/scripts" <<'P'
import sys
sys.path.insert(0, sys.argv[1])
import review_stats as S
r = dict.fromkeys(("repo", "plan", "class", "source", "decided"), "x") | dict.fromkeys(("reviews", "fact_checks", "rounds"), 2)
r |= {"age_days": None, "tokens_by_model": {}, "post_build_defects": []}
for per in ({"reviews": [1, 2], "fact_checks": [3, 4], "closing_reads": [5, 6]}, {"reviews": [1, 2], "fact_checks": [3, 4]}):
    print(S.per_design_lines([r | {"build_changing_per_round": per}])[3].split(" | ")[11])
P
)
[ "$got" = "$(printf '%s\n' '1/3/5 2/4/6' '1/3/0 2/4/0')" ] && ok "TD-387 the per-round column's order" || bad "TD-387 per-round column: $got"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
