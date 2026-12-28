#!/usr/bin/env bash
# TD-358 (cadence.md §2.2): a repo gives its entries a short name of its own in place of TD, and every tool reads both.
# Over a scratch repo with `Ledgerboard: 4` and `Prefix: SL`, holding TD-003 and SL-004 open and TD-001 and SL-002
# archived: the counter's takes, `--show` and `--claim`; the ledger's own commands; the cadence check's `ledger` and
# `reach` rows; the in-flight search; a gate's lift; a review record's verdict; another
# repo's `<repo>#SL-004`; `ledger.py prefix`, its refusals and its two warnings. `adopt --prefix` is tests/test_adopt.sh's.
# Offline: origins are local bare repos, `gh` a PATH shim, HOME/XDG and the roster temp dirs. Dates derive from today.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
export TZ=UTC   # the board's and the ledger's dates agree
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$DC/files/scripts"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" XDG_CACHE_HOME="$TMP/cache" AGENT_CADENCE_REG_DIR="$TMP/reg"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 PYTHONDONTWRITEBYTECODE=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR" "$TMP/bin"
unset SHIFTLEAD_SESSION CADENCE_FORGE CLAUDE_CODE_SESSION_ID CLAUDE_CODE_REMOTE CADENCE_REPO_ROOT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
TODAY=$(date -u +%F); DUE=$(date -u -d "+7 days" +%F 2>/dev/null || date -u -v+7d +%F)
cat > "$TMP/bin/gh" <<'SHIM'
#!/usr/bin/env bash
echo "$*" >> "$GH_LOG"
[ "$1 $2" = "pr list" ] && { cat "$GH_PRS"; exit 0; }
echo "gh-shim: unhandled: $*" >&2; exit 64
SHIM
chmod +x "$TMP/bin/gh"; export PATH="$TMP/bin:$PATH" GH_LOG="$TMP/gh.log" GH_PRS="$TMP/prs.json"; echo '[]' > "$GH_PRS"

# entry <repo> <id> <header line, or ""> [archived] [Id take]
entry() {
  local st="Open" d="$1/docs/ledger"; [ "${4:-}" = archived ] && { st="Resolved $TODAY"; d="$d/archive"; }
  { printf '## %s: a fixture\n\n**Priority:** Low\n**Added:** %s\n**Status:** %s\n' "$2" "$TODAY" "$st"
    [ -n "${5:-}" ] && printf '**Id take:** %s\n' "$5"
    [ -n "$3" ] && printf '%s\n' "$3"
    printf '\n**Why:** a fixture.\n'
    [[ "$3" == *decision* ]] && printf '\n**Ask:** go?\n'
    [ "$st" = Open ] || printf '\n**Resolved:** %s — done\n' "$TODAY"; } > "$d/$2.md"
}
readme() { printf '# Technical Debt\n\nLedgerboard: %s\n%b\nWords.\n' "$2" "${3:+\n$3\n}" > "$1/docs/ledger/README.md"; }
mk() {  # mk <name> <major> [Prefix line]: a bare origin and a clone on the roster
  git init -q --bare -b main "$TMP/$1.git"; git clone -q "$TMP/$1.git" "$TMP/$1" 2>/dev/null
  mkdir -p "$TMP/$1/docs/ledger/archive"; readme "$TMP/$1" "$2" "${3:-}"; echo "$TMP/$1" >> "$AGENT_CADENCE_REG_DIR/repos.txt"
}
push() { git -C "$1" add -A; git -C "$1" commit -qm "${2:-fixture}"; git -C "$1" push -q origin HEAD:main 2>/dev/null; git -C "$1" fetch -q; git -C "$1" remote set-head origin -a >/dev/null 2>&1; }
py() { local r=$1 s=$2; shift 2; (cd "$r" && python3 "$S/$s" "$@" 2>"$TMP/err"); }
reset() { git -C "$1" checkout -q main 2>/dev/null; git -C "$1" reset -q --hard origin/main; git -C "$1" clean -fdq; }

mk sl 4 "Prefix: SL\nPeople: Robin"; W="$TMP/sl"; L="$W/docs/ledger"
entry "$W" TD-003 ""; entry "$W" SL-004 "**Blocked by:** decision (Robin)"
entry "$W" TD-001 "" archived; entry "$W" SL-002 "" archived
mkdir -p "$W/docs/user_attention" "$W/docs/reviews"
printf '# Board\n\nLedgerboard: 3\n\nPeople: Robin\n' > "$W/docs/user_attention/README.md"
PYTHONPATH="$S" python3 - "$W/docs" "$TODAY" "$DUE" <<'EOF'
import sys, ledgerboard as LB
docs, today, due = sys.argv[1:]
open(f"{docs}/user_attention.md", "w").write(LB.board_stub("Board", "user_attention"))
with LB.prefixed(("SL", "TD")):
    open(f"{docs}/user_attention/{today}-00000001.md", "w").write(LB.item_file(
        "Go on this one?", due, today, None, None, "SL-004 decision (Robin)", kind="decide", answers=["Go", "Not yet"], default=0,
        detail={"context": "a fixture", "question": "go?", "recommended": "go"}))
EOF
printf '# Review record: x\n\n**Design:** docs/plans/x.md\n**Class:** in-repo\n**Decided:** pending\n**Source:** rounds\n**Reach:** far-reaching — x\n**Go by:** pending\n\n' > "$W/docs/reviews/SL-004.md"
cat >> "$W/docs/reviews/SL-004.md" <<EOF
| review | round | role | model | tokens | date |
|---|---|---|---|---|---|
| R1 | 1 | design | m | 10 | $TODAY |

| id | round | by | topic | finding | class | status |
|---|---|---|---|---|---|---|
| F1 | 1 | R1 | t | x | minor | open |
EOF
push "$W"

# --- 1. the counter
out=$(py "$W" ledger_next_id.py --by me); rc=$?
[ $rc = 0 ] && [ "$out" = SL-005 ] && [ "$(git -C "$TMP/sl.git" log -1 --format=%s cadence/ledger-ids)" = "SL-005 [skip ci]" ] \
  && [ "$(git -C "$TMP/sl.git" show cadence/ledger-ids:LAST)" = 5 ] && ok "a take gives SL-005, recorded so; LAST stays a number" || bad "take rc=$rc: $out $(cat "$TMP/err")"
out=$(py "$W" ledger_next_id.py --count 2 --by me | tr '\n' ' ')
[ "$out" = "SL-006 SL-007 " ] && [ "$(git -C "$TMP/sl.git" log -1 --format=%s cadence/ledger-ids)" = "SL-006..SL-007 [skip ci]" ] && ok "two at once are a range" || bad "range: $out"
a=$(py "$W" ledger_next_id.py --show SL-005 --by me); b=$(py "$W" ledger_next_id.py --show TD-5 --by me); c=$(py "$W" ledger_next_id.py --show sl-005 --by me)
[ -n "$a" ] && [ "$a" = "$b" ] && [ "$a" = "$c" ] && grep -q '^\*\*Id take:\*\* [0-9a-f]\{32\}$' <<< "$a" && ok "--show takes either form, in any case" || bad "show: $a / $b / $c $(cat "$TMP/err")"
py "$W" ledger_next_id.py --show XY-5 --by me >/dev/null; rc=$?
[ $rc = 2 ] && grep -q "XY is no prefix of this ledger, which has SL, TD" "$TMP/err" && ok "--show refuses a prefix the repo never had, naming its own" || bad "show XY rc=$rc: $(cat "$TMP/err")"
out=$(py "$W" ledger_next_id.py --claim TD-9 --by me); rc=$?
[ $rc = 0 ] && [ "$out" = SL-009 ] && out=$(py "$W" ledger_next_id.py --claim SL-010 --by me) && [ "$out" = SL-010 ] && ok "--claim takes either form, and gives the current one" || bad "claim rc=$rc: $out $(cat "$TMP/err")"
py "$W" ledger_next_id.py --claim SL-9 --by me >/dev/null; rc=$?; e1=$(cat "$TMP/err")
py "$W" ledger_next_id.py --claim TD-4 --by me >/dev/null; e2=$(cat "$TMP/err"); py "$W" ledger_next_id.py --claim XY-40 >/dev/null; e3=$(cat "$TMP/err")
[ $rc = 2 ] && grep -q "SL-009 was already handed out" <<< "$e1" && grep -q "SL-004 is already on origin/main" <<< "$e2" && grep -q "XY is no prefix" <<< "$e3" \
  && ok "a claim refused names the id as it is spelled" || bad "claim refusals rc=$rc: $e1 / $e2 / $e3"

# --- 2. the ledger's commands, by either form
out=$(py "$W" ledger.py note TD-4 "a note"); rc=$?
[ $rc = 0 ] && grep -q "a note" "$L/SL-004.md" && [ ! -e "$L/TD-004.md" ] && py "$W" ledger.py note sl-3 "another" >/dev/null && grep -q another "$L/TD-003.md" \
  && ok "note finds SL-004 from TD-4 and TD-003 from sl-3" || bad "note rc=$rc: $out $(cat "$TMP/err")"
py "$W" ledger.py note XY-4 "x" >/dev/null; rc=$?
[ $rc = 2 ] && grep -q "XY is no prefix of this ledger, which has SL, TD" "$TMP/err" && ok "a typed XY-4 is refused, naming the prefixes there are" || bad "XY rc=$rc: $(cat "$TMP/err")"
py "$W" ledger.py set TD-003 --blocked-by "TD-4" >/dev/null && grep -qx '\*\*Blocked by:\*\* SL-004' "$L/TD-003.md" && ok "a blocker is written as its entry spells it" || bad "set: $(cat "$TMP/err" "$L/TD-003.md")"
py "$W" ledger.py edit SL-3 --section Why --from - <<< "see UTF-8, SHA-256 and LB-4" >/dev/null; rc=$?
out=$(py "$W" ledger.py --check); [ $rc = 0 ] && grep -q "0 error" <<< "$out" && ! grep -q "UTF\|SHA\|LB-4" <<< "$out" && ok "UTF-8, SHA-256 and a bare LB-4 are words to the check" || bad "words rc=$rc: $out $(cat "$TMP/err")"
reset "$W"
out=$(printf 'a reason' | py "$W" ledger.py new --title "a new one" --priority Low --why -); rc=$?
[ $rc = 0 ] && [ "$out" = "$L/SL-011.md" ] && grep -q '^## SL-011: a new one' "$out" && ok "new files SL-011" || bad "new rc=$rc: $out $(cat "$TMP/err")"
out=$(printf 'a reason' | py "$W" ledger.py new --id td-5 --title "a taken one" --priority Low --why -); rc=$?
[ $rc = 0 ] && [ "$out" = "$L/SL-005.md" ] && ok "new --id td-5 files it as its take is spelled, SL-005" || bad "new --id rc=$rc: $out $(cat "$TMP/err")"
py "$W" ledger.py fmt TD-4 --check >/dev/null; r1=$?; py "$W" ledger.py archive sl-3 --why done >/dev/null; r2=$?; e=$(cat "$TMP/err"); [ -e "$L/archive/TD-003.md" ]; r3=$?
py "$W" ledger.py reopen SL-3 --why again >/dev/null; r4=$?
[ "$r1$r2$r3$r4" = 0000 ] && [ -e "$L/TD-003.md" ] && ok "fmt, archive and reopen find an entry by its number and keep its own id" || bad "move: $r1$r2$r3$r4 $e $(cat "$TMP/err")"
git -C "$W" add -A; git -C "$W" commit -qm wip
py "$W" ledger.py renumber TD-011 SL-12 >/dev/null; rc=$?
[ $rc = 0 ] && [ -e "$L/SL-012.md" ] && [ ! -e "$L/SL-011.md" ] && ok "renumber takes either form" || bad "renumber rc=$rc: $(cat "$TMP/err")"
reset "$W"

# --- 3. a lift: at `Ledgerboard: 4` it is written on the entry, and no board item is (TD-394)
out=$(cd "$W" && python3 "$DC/launcher/words.py" lift td-4 --answer Go 2>"$TMP/err"); rc=$?
[ $rc = 0 ] && ! grep -q "Blocked by" "$L/SL-004.md" && grep -q 'gate lifted: decision (Robin) — by Robin; answer "Go"$' "$L/SL-004.md" \
  && [ -z "$(git -C "$W" status --porcelain docs/user_attention)" ] \
  && ok "a lift typed as td-4 lifts SL-004's gate, and the board is not written" || bad "lift rc=$rc: $out $(cat "$TMP/err" "$L/SL-004.md")"
reset "$W"
out=$(cd "$W" && python3 "$S/gate_sweep.py" 2>&1); grep -q "nothing to file" <<< "$out" && ok "the gate sweep sees that item cover the gate" || bad "sweep: $out"
out=$(cd "$W" && python3 "$S/nudge_user_attention.py" --report --board docs/user_attention.md 2>&1); grep -q "refs: SL-004 open" <<< "$out" && ok "the board report states the entry the item names" || bad "report: $out"

# --- 4. a review record, by either form
a=$(py "$W" review_stats.py --verdict SL-4 --repo "$W"); b=$(py "$W" review_stats.py --verdict TD-004 --repo "$W"); e=$(cat "$TMP/err")
[ -n "$a" ] && [ "$a" = "$b" ] && grep -q "^SL-004 (in-repo" <<< "$a" && ok "a record's verdict is found by either form" || bad "verdict: $a / $b $e"
py "$W" review_stats.py --tally XY-4 --repo "$W" >/dev/null; rc=$?; [ $rc = 2 ] && grep -q "XY is no prefix" "$TMP/err" && ok "a record asked for as XY-4 is refused" || bad "tally XY rc=$rc $(cat "$TMP/err")"

# --- 5. the cadence check
row() {  # row <rule> <title>: the row on HEAD as an open PR, in the scope check_pr() opens
  python3 - "$W" "$S" "$1" "$2" <<'EOF'
import sys
root, s, rule, title = sys.argv[1:]
sys.path.insert(0, s)
import check_cadence as C, forge as F, ledger_next_id as X
class Forge(F.GitHub):
    def missing(self): return ""
    def open_prs(self, *a): return []
C.F, C.FORGE = F, Forge("o/sl", cwd=root)
C.fetch_once(root)
sha = C.git(["rev-parse", "HEAD"], cwd=root).strip()
files = C.git(["diff", "--name-only", "origin/main...HEAD"], cwd=root).split()
pr = {"number": 9, "ref": "#9", "url": "u", "state": "open", "title": title, "files": files, "head_sha": sha, "head": "x"}
C.pr_at = lambda *a: (pr, None)
r = next(r for r in C.check_pr(9, root, (rule,))["rows"] if r["rule"] == rule)
print(f"{r['status']}|{r['detail']}")
EOF
}
nonce() { py "$W" ledger_next_id.py --show "$1" --by me | sed 's/.* //'; }
git -C "$W" checkout -q -b work; entry "$W" SL-005 "" "" "$(nonce 5)"; git -C "$W" add -A; git -C "$W" commit -qm x
out=$(row ledger "SL-005: a fix"); [ "${out%%|*}" = pass ] && grep -q "SL-005 named; touches docs/ledger/SL-005.md" <<< "$out" && ok "the ledger row reads the title's SL-005 and its file" || bad "ledger row: $out"
out=$(row ledger "UTF-8, SHA-256 and LB-4 in a title"); grep -q "^na|no TD named in the title" <<< "$out" && ok "UTF-8, SHA-256 and a bare LB-4 name no entry in a title" || bad "title words: $out"
out=$(row ledger "TD-4: x"); grep -q "SL-004 named" <<< "$out" && ok "a title's TD-4 is SL-004" || bad "title TD-4: $out"
git -C "$W" mv docs/ledger/SL-005.md docs/ledger/TD-005.md; sed -i 's/^## SL-005/## TD-005/' "$L/TD-005.md"; git -C "$W" commit -qam y
out=$(row ledger x); grep -q "^fail|.*TD-005 is spelled otherwise: its take is SL-005" <<< "$out" && ok "a new entry spelled otherwise than its take fails" || bad "respelled: $out"
reset "$W"; git -C "$W" checkout -q -B work; entry "$W" TD-020 ""; git -C "$W" add -A; git -C "$W" commit -qm z
out=$(row ledger x); grep -q "^fail|.*TD-020 is spelled otherwise: it has no take, and the current prefix is SL" <<< "$out" && ok "one with no take and not the current prefix fails" || bad "no take: $out"
# a take made before the repo had the name: its entry stays TD-012
reset "$W"; readme "$W" 4; push "$W" unnamed; out=$(py "$W" ledger_next_id.py --claim 30 --by me); readme "$W" 4 "Prefix: SL"; push "$W" named
git -C "$W" checkout -q -B work; entry "$W" TD-030 "" "" "$(nonce 30)"; git -C "$W" add -A; git -C "$W" commit -qm w
r=$(row ledger x); [ "$out" = TD-030 ] && [ "${r%%|*}" != fail ] && ok "a TD- take made before the name keeps its TD- entry" || bad "old take: $out / $r"
reset "$W"; out=$(printf 'a reason' | py "$W" ledger.py new --id SL-30 --title "an old take" --priority Low --why -)
[ "$out" = "$L/TD-030.md" ] && ok "new files under it as TD-030, however it is typed" || bad "old take new: $out $(cat "$TMP/err")"
reset "$W"; git -C "$W" checkout -q main; printf '[far-reaching]\npaths = ["src/*"]\n' > "$W/docs/cadence.toml"; entry "$W" SL-005 "**Part of:** SL-004" "" "$(nonce 5)"; push "$W" part
git -C "$W" checkout -q -B work; mkdir -p "$W/src"; echo x > "$W/src/a"; git -C "$W" add -A; git -C "$W" commit -qm v
out=$(row reach "SL-005: build"); grep -q "^fail|.*design SL-004's Go is by pending" <<< "$out" && ok "the reach row finds the design's record, docs/reviews/SL-004.md" || bad "reach: $out"
reset "$W"

# --- 6. in flight
flight() { (cd "$W" && python3 "$S/forge.py" in-flight "$1" 2>&1); }
a=$(flight TD-4); rc=$?; b=$(flight sl-004)
[ $rc = 0 ] && [ "$a" = "$b" ] && grep -q "SL-004: nothing in flight" <<< "$a" && grep -q '"SL-004" in:title,body' "$GH_LOG" && grep -q '"TD-4" in:title,body' "$GH_LOG" \
  && ok "in-flight finds SL-004 from TD-4 and asks the forge for both spellings" || bad "in-flight rc=$rc: $a / $b"
echo '[{"number":3,"state":"OPEN","title":"SL-4: x","body":"","headRefName":"b","url":"u","mergeCommit":null},{"number":4,"state":"OPEN","title":"x","body":"other#SL-4 and SL-40","headRefName":"c","url":"u","mergeCommit":null}]' > "$GH_PRS"
out=$(flight TD-4); rc=$?; [ $rc = 1 ] && grep -q "PR #3 open" <<< "$out" && ! grep -q "PR #4" <<< "$out" && ok "a title's SL-4 is in flight; other#SL-4 is another repo's" || bad "PRs rc=$rc: $out"
echo '[]' > "$GH_PRS"
flight XY-4 | grep -q "XY is no prefix" && [ "$(cd "$W" && python3 "$S/forge.py" in-flight XY-4 >/dev/null 2>&1; echo $?)" = 2 ] && ok "in-flight refuses XY-4" || bad "in-flight XY"
for b in fix-sl-9 sl-004-x; do git -C "$W" push -q origin "main:refs/heads/$b" 2>/dev/null; done
git -C "$W" checkout -q -b sl-010-build; entry "$W" SL-010 "" "" "$(nonce 10)"; git -C "$W" add -A; git -C "$W" commit -qm t; git -C "$W" push -q origin sl-010-build 2>/dev/null; reset "$W"
n9=$(flight TD-9); n4=$(flight 'TD-4'); n10=$(flight SL-10)
! grep -q "^branch" <<< "$n9" && grep -q "^branch origin/sl-004-x" <<< "$n4" && grep -q "^branch origin/sl-010-build" <<< "$n10" && [ -z "$(git -C "$W" for-each-ref refs/cadence/in-flight)" ] \
  && ok "fix-sl-9 names nothing; sl-004-x names main's entry, and sl-010-build the one its own tree holds" || bad "branches: $n9 / $n4 / $n10"

# --- 7. from a repo with no name of its own
mk plain 2; P="$TMP/plain"; entry "$P" TD-001 "**Blocked by:** sl#SL-002"; entry "$P" TD-002 "**Blocked by:** sl#TD-2"; entry "$P" TD-003 "**Blocked by:** sl#XY-2"; entry "$P" TD-004 "**Blocked by:** sl#SL-004"; push "$P"
out=$(py "$P" ledger.py --list --json --pickable yes | python3 -c 'import json,sys; d=json.load(sys.stdin); print(*sorted(e["id"] for e in (d["entries"] if isinstance(d, dict) else d)))')
[ "$out" = "TD-001 TD-002" ] && ok "sl#SL-002 and sl#TD-2 resolve to the archived entry; sl#XY-2 and the open sl#SL-004 hold" || bad "cross-repo: $out $(cat "$TMP/err")"
out=$(py "$P" ledger.py --check); grep -q "sl#XY-2.*XY is no prefix of sl, which has SL, TD" <<< "$out" && ok "sl#XY-2 is unresolved, naming the prefixes sl has" || bad "xrepo check: $out"
py "$P" ledger.py note SL-1 x >/dev/null; rc=$?; [ $rc = 2 ] && grep -q "SL is no prefix of this ledger, which has TD" "$TMP/err" && ok "a repo with no name refuses a typed SL-1" || bad "plain SL rc=$rc $(cat "$TMP/err")"
py "$P" ledger.py set TD-004 --blocked-by "sl#XY-4" >/dev/null; rc=$?; [ $rc = 1 ] && grep -q "XY is no prefix of sl" "$TMP/err" && ok "set refuses a blocker with a prefix its repo lacks" || bad "set XY rc=$rc $(cat "$TMP/err")"

# --- 8. ledger.py prefix
mk nam 2; N="$TMP/nam"; entry "$N" TD-001 ""; push "$N"; cp "$N/docs/ledger/README.md" "$TMP/was"
py "$N" ledger.py prefix NM >/dev/null; rc=$?; e=$(cat "$TMP/err")
[ $rc = 1 ] && grep -q "refused — .*Ledgerboard: 4" <<< "$e" && cmp -s "$TMP/was" "$N/docs/ledger/README.md" && ok "refused while the ledger declares 2, nothing written" || bad "prefix v2 rc=$rc: $e"
readme "$N" 4; py "$N" ledger.py prefix NM >/dev/null; rc=$?; e=$(cat "$TMP/err")
[ $rc = 1 ] && grep -q "the ledger at origin/main does not declare .Ledgerboard: 4.: move it to 4 by a pull request of its own" <<< "$e" && ! grep -q Prefix "$N/docs/ledger/README.md" \
  && ok "refused while origin's default branch declares 2, naming the move" || bad "prefix origin rc=$rc: $e"
git -C "$N" checkout -q docs/ledger/README.md; other="$TMP/nam2"; git clone -q "$TMP/nam.git" "$other" 2>/dev/null; readme "$other" 4; git -C "$other" commit -qam four; git -C "$other" push -q origin main 2>/dev/null
readme "$N" 4; for bad_name in nm N TD UTF TOOLONGX; do py "$N" ledger.py prefix "$bad_name" >/dev/null; rc=$?; [ $rc = 1 ] || bad "prefix $bad_name rc=$rc"; done
out=$(py "$N" ledger.py prefix NM); rc=$?
[ $rc = 0 ] && grep -qx "Prefix: NM" "$N/docs/ledger/README.md" && [ "$(grep -v '^Prefix' "$N/docs/ledger/README.md" | cat -s)" = "$(printf '# Technical Debt\n\nLedgerboard: 4\n\nWords.')" ] && [ ! -s "$TMP/err" ] \
  && ok "origin is fetched and read again: written once it has the move, the line alone, the version as it was" || bad "prefix rc=$rc: $out $(cat "$TMP/err" "$N/docs/ledger/README.md")"
py "$N" ledger.py prefix NB >/dev/null && grep -qx "Prefix: NB, NM" "$N/docs/ledger/README.md" && ok "a second name goes first, the old one kept" || bad "rename: $(cat "$N/docs/ledger/README.md")"
# the warnings: the name is sl's too; and `waits`, whose open entry waits on nam, pins a tree that reads 2, then none here, then 4
mk waits 2; Q="$TMP/waits"; entry "$Q" TD-001 "**Blocked by:** nam#TD-001"
pin=$(printf 'a%.0s' {1..40}); printf '[agent-cadence]\nsource = "/nowhere"\nref = "%s"\n' "$pin" > "$Q/docs/cadence.toml"; push "$Q"
readme "$N" 4; py "$N" ledger.py prefix SL >/dev/null; rc=$?; e=$(cat "$TMP/err")
[ $rc = 0 ] && grep -qx "Prefix: SL" "$N/docs/ledger/README.md" && grep -q "warning — sl on this machine's roster has the name SL too" <<< "$e" && ok "a name another repo has is warned of and written" || bad "same name rc=$rc: $e"
grep -q "warning — waits's open TD-001 (nam#TD-001) waits on this repo, and the agent-cadence it pins cannot be read on this machine" <<< "$e" && ok "a waiter whose pin cannot be read here is said to be so" || bad "unread pin: $e"
tree="$TMP/cache/agent-cadence/trees/$pin/files/scripts/ledgerboard"; mkdir -p "$tree"; echo "FORMAT_MAJOR = 2" > "$tree/__init__.py"
readme "$N" 4; py "$N" ledger.py prefix NM >/dev/null; rc=$?
[ $rc = 0 ] && grep -qx "Prefix: NM" "$N/docs/ledger/README.md" && grep -q "waits's open TD-001 .* the agent-cadence it pins does not read a ledger with a name" "$TMP/err" && ok "a waiter whose pin reads less than 4 is warned of, and the line is written" || bad "old pin rc=$rc: $(cat "$TMP/err")"
echo "FORMAT_MAJOR = 4" > "$tree/__init__.py"; readme "$N" 4; py "$N" ledger.py prefix NM >/dev/null && [ ! -s "$TMP/err" ] && ok "one whose pin reads 4 is not" || bad "new pin: $(cat "$TMP/err")"

echo "FORMAT_MAJOR = 2" > "$tree/__init__.py"; echo "no heading" > "$Q/docs/ledger/TD-001.md"; push "$Q"; readme "$N" 4; py "$N" ledger.py prefix NM >/dev/null; rc=$?
[ $rc = 0 ] && grep -q "warning — waits's ledger cannot be read .* so whether it waits on this repo is not known" "$TMP/err" && ok "one on an old pin whose ledger cannot be read is warned of (TD-457)" || bad "unread ledger rc=$rc: $(cat "$TMP/err")"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
