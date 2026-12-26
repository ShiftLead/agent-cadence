#!/usr/bin/env bash
# TD-075: what nudge_user_attention.py --report --json gives a tool, so that no tool parses a
# board line or a fetch_note sentence itself — per item `session`, `host`, `refs`; per board
# `fetch_case` (one of FETCH_CASES) and `fetch_why`; and the SessionStart line keeps a reply
# tail whole past the clip.
#
# Offline: every origin is a local bare repo (or a path that does not exist); HOME,
# XDG_CONFIG_HOME and AGENT_CADENCE_REG_DIR are temp; dates derive from the run date (TD-24).
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
export TZ=UTC  # TD-209: `date -d 'N days'` from now is N×24h, an hour short across DST; UTC has none, and the scripts under test inherit it
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
N="$DC/files/scripts/nudge_user_attention.py"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME" "$AGENT_CADENCE_REG_DIR"
mkdir -p "$TMP/scanner"; printf '#!/bin/sh\n' > "$TMP/scanner/betterleaks"; chmod +x "$TMP/scanner/betterleaks"
export PATH="$TMP/scanner:$PATH"   # the secret scanner counts as installed, so no line asks for it (TD-378)
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
T0=$(date +%F); RAISED=$(date -d '2 days ago' +%F)

# --- 1) per item: session, host, refs ------------------------------------------------
B="$TMP/r/docs/user_attention.md"; mkdir -p "$(dirname "$B")"
cat > "$B" <<BOARD
# board

## Needs the user

- [ ] decide $RAISED (session abcdef12 on testhost) — pick one. Context: TD-036 / PR #184 / td036-answers. Due: $T0. Answers: a | b.
- [ ] watch $RAISED (session \`grinder-y-2\` on \`testhost\`, branch x) — look. Context: TD-250 (archived), PR #871, PR #873. Due: $T0.
- [ ] $RAISED (session \`c0ffee01\` / \`grinder-x-2\` on testhost) — two names. Context: agent-cadence#TD-071 / branch \`td437-x\` / TD-071. Due: $T0.
- [ ] $RAISED (n/a) — no session, no context. Due: $T0.
- [ ] act $RAISED (session c0ffee02 on devcontainer \`ab01\`; updated) — prose says session zz on elsewhere. Context: n/a. Due: $T0.
- [ ] $RAISED (the anchor session on testhost) — not the documented head. Context: PR #5 and PR #5 again, TD-9. Due: $T0.
- [ ] $RAISED (session n/a on n/a) — the Format line's n/a. Context: PRs #12/#13, PR #14, #15 and #16. Due: $T0.
- [ ] $RAISED (session ab12cd34 on testhost) — not branches. Context: none / shiftlead / docs/plans/x.md / c0ffee03 / branch main. Due: $T0.
BOARD
got=$(python3 "$N" --report --json --board "$B" | python3 -c '
import json, sys
b = json.load(sys.stdin)["boards"][0]
assert b["fetch_case"] is None and b["fetch_why"] is None, b   # no --fetch: no case
it = b["items"]
f = lambda i: (i["session"], i["host"], i["refs"])
assert f(it[0]) == ("abcdef12", "testhost", ["TD-036", "PR #184", "branch td036-answers"]), f(it[0])
assert f(it[1]) == ("grinder-y-2", "testhost", ["TD-250", "PR #871", "PR #873"]), f(it[1])
assert f(it[2]) == ("c0ffee01", "testhost", ["agent-cadence#TD-071", "branch td437-x", "TD-071"]), f(it[2])
assert f(it[3]) == (None, None, []), f(it[3])
assert f(it[4]) == ("c0ffee02", "devcontainer", []), f(it[4])
assert f(it[5]) == (None, None, ["PR #5", "TD-9"]), f(it[5])
assert f(it[6]) == (None, None, ["PR #12", "PR #13", "PR #14", "PR #15", "PR #16"]), f(it[6])
assert f(it[7]) == ("ab12cd34", "testhost", ["branch main"]), f(it[7])   # a word, a file, an id: not a branch; "branch main" says so
print("ok")' 2>&1)
[ "$got" = ok ] && ok "--json items: session and host from the head, refs from Context: (TD, PR, branch), null/empty when absent" || bad "item fields: $got"

# --- 2) per board: fetch_case, one word per case ---------------------------------------
# mk <name>: a clone of a bare origin with a board on main; prints nothing
mk() {
  git init -q --bare -b main "$TMP/$1.git"; git clone -q "$TMP/$1.git" "$TMP/$1" 2>/dev/null
  ( cd "$TMP/$1" && git checkout -q -b main 2>/dev/null; mkdir -p docs \
    && printf '# board\n\n## Needs the user\n\n- [ ] %s (session abcdef12 on h) — base item. Due: %s.\n' "$RAISED" "$T0" > docs/user_attention.md \
    && git add -A && git commit -qm board && git push -q -u origin main ) 2>/dev/null
}
add() { printf -- '- [ ] %s (n/a) — %s. Due: %s.\n' "$RAISED" "$2" "$T0" >> "$1/docs/user_attention.md"; }
# another clone pushes a board edit, so origin moves without this clone knowing
push_from_elsewhere() {
  git clone -q "$TMP/$1.git" "$TMP/$1.other" 2>/dev/null
  ( cd "$TMP/$1.other" && add . "origin item" && git commit -qam other && git push -q origin HEAD:main ) 2>/dev/null
}
mk matches
mk behind;  push_from_elsewhere behind
mk local;   add "$TMP/local" "local item"; git -C "$TMP/local" commit -qam local
mk both;    push_from_elsewhere both; add "$TMP/both" "local item"; git -C "$TMP/both" commit -qam local
mk none;    ( cd "$TMP/none" && git rm -q docs/user_attention.md && git commit -qm "no board" && git push -q origin main \
              && printf '# board\n\n## Needs the user\n\n- [ ] %s (n/a) — only here. Due: %s.\n' "$RAISED" "$T0" > docs/user_attention.md ) 2>/dev/null
mk unrelated; ( cd "$TMP/unrelated" && git checkout -q --orphan fresh && add . "orphan item" && git add -A && git commit -qm orphan ) 2>/dev/null
mk skipped; git -C "$TMP/skipped" remote set-url origin "$TMP/no-such-origin.git"
args=(); for r in matches behind local both none unrelated skipped; do args+=(--board "$TMP/$r/docs/user_attention.md"); done
got=$(python3 "$N" --report --json --fetch "${args[@]}" 2>/dev/null | python3 -c '
import json, sys
sys.path.insert(0, sys.argv[1]); import nudge_user_attention as NA
rows = {r["label"]: r for r in json.load(sys.stdin)["boards"]}
want = ["matches", "behind", "local", "both", "none", "unrelated", "skipped"]
assert sorted(want) == sorted(NA.FETCH_CASES), ("the suite covers every FETCH_CASES word", NA.FETCH_CASES)
for name in want:
    r = rows[name]
    assert r["fetch_case"] == name, (name, r["fetch_case"], r["fetch_note"])
    assert (r["fetch_why"] is not None) == (name == "skipped"), (name, r["fetch_why"])
    assert r["fetch_note"], name                       # the sentence stays, for people
assert rows["skipped"]["fetch_why"] in rows["skipped"]["fetch_note"], rows["skipped"]
assert rows["behind"]["source"] == "origin/main" and any("origin item" in i["text"] for i in rows["behind"]["items"]), rows["behind"]
print("ok")' "$DC/files/scripts" 2>&1)
[ "$got" = ok ] && ok "--json --fetch: fetch_case is one word per case (all of FETCH_CASES), fetch_why only on a skip, fetch_note kept" || bad "fetch cases: $got"

# --- 3) the SessionStart line keeps a reply tail whole past the clip ---------------------
# v3.0 (TD-263): a v3 board's directory, its items written by ledgerboard's own board writer; an item's replies
# are its Log's lines, printed whole after the clipped words.
LONG=$(printf 'word %.0s' $(seq 1 80))   # 400 chars: well past MAX_ITEM_CHARS
TAILTXT="— Alex, $T0: yes, but only the second half — and keep the old name. — Alex, $T0: also tell the techlead"
V="$TMP/v3/docs/user_attention.md"; mkdir -p "$TMP/v3/docs/user_attention"
printf '# board\n\nLedgerboard: 3\nPeople: Alex\n' > "$TMP/v3/docs/user_attention/README.md"
PYTHONPATH="$DC/files/scripts" python3 -c 'import ledgerboard as LB; print(LB.board_stub("board", "user_attention"), end="")' > "$V"
lb() { (cd "$DC/files/scripts" && python3 -m ledgerboard.board "$@" --board "$V" --json) | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])'; }
I1=$(lb add --kind act --text "first ${LONG}end-of-prose" --due "$T0" --session abcdef12 --host testhost --context TD-1)
lb reply --id "$I1" --by Alex --text "yes, but only the second half — and keep the old name." >/dev/null
lb reply --id "$I1" --by Alex --text "also tell the techlead" >/dev/null
I2=$(lb add --kind act --text "second ${LONG}no-reply-here" --due "$T0" --session abcdef12 --host testhost)
I3=$(lb add --kind act --text "short." --due "$T0" --session abcdef12 --host testhost)
lb reply --id "$I3" --by Alex --text "fine" >/dev/null
I4=$(lb add --kind act --text "looks-like-a-reply — Merged, $T0: ${LONG}prose-end" --due "$T0" --session abcdef12 --host testhost)
out=$(python3 "$N" --report --due-only --board "$V" 2>&1)
l1=$(grep "first word" <<< "$out"); l2=$(grep "second word" <<< "$out"); l3=$(grep "short\." <<< "$out")
grep -qF "… $TAILTXT" <<< "$l1" && ! grep -q "end-of-prose" <<< "$l1" && ok "due-only: a clipped item prints its reply tails whole after the clipped head" || bad "reply tail: $l1"
[ -n "$l2" ] && ! grep -q "no-reply-here" <<< "$l2" && [[ "$l2" == *"…" ]] && ok "due-only: an item with no reply is clipped as before" || bad "plain clip: $l2"
grep -qF "short. — Alex, $T0: fine" <<< "$l3" && ok "due-only: a short item with a reply is printed as written" || bad "short reply: $l3"

chk=$(python3 "$N" --report --json --board "$V" 2>&1 | python3 -c '
import json, sys
t0, i1, i2, i3, i4 = sys.argv[1:]
it = json.load(sys.stdin)["boards"][0]["items"]
by = {i["id"]: i["replies"] for i in it}
assert by[i1] == [{"by": "Alex", "date": t0, "text": "yes, but only the second half — and keep the old name."},
                  {"by": "Alex", "date": t0, "text": "also tell the techlead"}], by[i1]
assert by[i2] == [] and by[i4] == [], (by[i2], by[i4])
assert by[i3] == [{"by": "Alex", "date": t0, "text": "fine"}], by[i3]
print("ok")' "$T0" "$I1" "$I2" "$I3" "$I4" 2>&1)
[ "$chk" = ok ] && ok "--json: replies (by, date, text) in order, by item id; none for a plain item or for words shaped like a reply" || bad "replies json: $chk"

l4=$(grep "looks-like-a-reply" <<< "$out")
! grep -q "prose-end" <<< "$l4" && [[ "$l4" == *"…" ]] && ok "due-only: words shaped like a reply do not defeat the clip" || bad "false reply: ${l4:0:300}"

# --- 3b) TD-351: --unattended lists what a session can act on, and counts what waits on the person ------
W="$TMP/un/docs/user_attention.md"; mkdir -p "$TMP/un/docs/user_attention"; cp "$TMP/v3/docs/user_attention/README.md" "$TMP/un/docs/user_attention/"; cp "$V" "$W"
printf '%s\n' "$TMP/un" > "$AGENT_CADENCE_REG_DIR/repos.txt"; git init -q -b main "$TMP/un"
wb() { (cd "$DC/files/scripts" && python3 -m ledgerboard.board "$@" --board "$W" --json) | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])'; }
un() { python3 "$N" --report --due-only --unattended --own-board "$W" 2>&1; }
DET='{"context": "c", "question": "q?", "recommended": "only you know"}'; OLD=$(date -d '20 days ago' +%F); SOON=$(date -d '9 days' +%F)
[ -z "$(un)" ] && ok "unattended: silent when nothing is due" || bad "unattended empty: $(un)"
wb add --kind act --text "future-act" --due "$SOON" --session s --host h >/dev/null
[ -z "$(un)" ] && ok "unattended: silent with only a future item" || bad "unattended future: $(un)"
wb add --kind decide --text "old-question?" --due "$OLD" --session s --host h --answer "Yes — I'll go" --answer "No — I'll stop" --detail "$DET" >/dev/null
wb add --kind act --text "plain-act" --due "$T0" --session s --host h >/dev/null
out=$(un)
[ "$out" = "ℹ 2 due item(s) in un wait on the person, not on this session (decide 1, act 1; 1 past escalate-overdue-days) — cadence.md §3.9.3" ] \
  && ok "unattended: only the person's items due — the one count line, nothing else" || bad "unattended counts: $out"
D=$(wb add --kind decide --text "answered-question?" --due "$SOON" --session s --host h --answer "Yes — I'll go" --answer "No — I'll stop" --detail "$DET")
(cd "$DC/files/scripts" && python3 -m ledgerboard.board decide --id "$D" --answer Yes --by Alex --board "$W") >/dev/null
R=$(wb add --kind act --text "replied ${LONG}cut-off" --due "$OLD" --session s --host h); wb reply --id "$R" --by Alex --text "do the second half" >/dev/null
wb add --kind watch --text "late-watch" --due "$OLD" --session s --host h >/dev/null
wb add --kind watch --text "future-watch" --due "$SOON" --session s --host h >/dev/null
X=$(wb add --kind act --text "unreadable-date" --due "$T0" --session s --host h)
sed -i 's/^\*\*Due:\*\* .*/**Due:** someday/' "$TMP/un/docs/user_attention/$X.md"
out=$(un)
grep -q "decided: Yes on .*answered-question" <<< "$out" && grep -q "20d overdue.*replied word.*— Alex, $T0: do the second half" <<< "$out" \
  && grep -q "check 20d overdue) late-watch" <<< "$out" && grep "unreadable-date" <<< "$out" | grep -q "add. it again with --due YYYY-MM-DD" \
  && ok "unattended: a decided item, a reply (whole), a due watch and an unreadable date are listed" || bad "unattended listed: $out"
! grep -qE "old-question|plain-act|future-|cut-off" <<< "$out" && grep -qF "ℹ 2 due item(s) in un wait on the person" <<< "$out" \
  && grep -qF "1 attention item(s) due with a reply (act 1) and 1 decided item(s)" <<< "$out" \
  && ok "unattended: the person's items stay counts beside the listed ones" || bad "unattended beside: $out"
! grep -q "ledger.py new" <<< "$out" && ok "unattended: an overdue item is never told to be filed and closed" || bad "unattended advice: $out"
full=$(python3 "$N" --report --due-only --own-board "$W" 2>&1)
grep -q "old-question" <<< "$full" && grep -q "plain-act" <<< "$full" && grep -q "overdue 20d — .ledger.py new" <<< "$full" && grep -q "^⚠ 3 item(s) overdue past" <<< "$full" \
  && ! grep -q "wait on the person" <<< "$full" && ok "without --unattended: every item, the escalation tag and line, as before" || bad "own list: $full"
for i in $(seq 1 14); do wb add --kind watch --text "many-$i" --due "$T0" --session s --host h >/dev/null; done
out=$(un); full=$(python3 "$N" --report --due-only --own-board "$W" 2>&1)
[ "$(grep -c '^  • ' <<< "$out")" = 12 ] && grep -qF "… and 6 more" <<< "$out" && ! grep -q "triage" <<< "$out" && grep -q "board-size-warn — triage" <<< "$full" \
  && ok "unattended: the cap of twelve stays, and a big board is not told to be triaged" || bad "unattended cap: $out"
mkdir -p "$TMP/nw/docs"; git init -q -b main "$TMP/nw"; printf '# b\n\nLedgerboard: 99\n\n## Needs the user\n' > "$TMP/nw/docs/user_attention.md"
out=$(python3 "$N" --report --due-only --unattended --own-board "$TMP/nw/docs/user_attention.md" 2>&1)
grep -q "nw: not read" <<< "$out" && ok "unattended: a board in a newer format is still named" || bad "unattended newer: $out"
grep -qE "ℹ [0-9]+ due in 1 other repo" <<< "$out" && ok "unattended: the other repos' count line stays" || bad "unattended elsewhere: $out"
rc=0; python3 "$N" --report --due-only --unattended --board "$W" >/dev/null 2>&1 || rc=$?
[ "$rc" = 2 ] && ok "--unattended without --own-board is refused" || bad "unattended alone rc=$rc"
rm -f "$AGENT_CADENCE_REG_DIR/repos.txt"

# --- 4) TD-152: each ref's state, stated and never judged — a bare TD is the board's own repo's
# (archived, with its Resolved date; open; unresolved), a PR is asked of the forge only under --fetch
O4="$TMP/o4.git"; R4="$TMP/r4"; git init -q --bare -b main "$O4"; git clone -q "$O4" "$R4" 2>/dev/null
mkdir -p "$R4/docs"
printf '# ledger\n\n## TD-050: an open one\n\n**Priority:** low\n**Status:** Open\n' > "$R4/docs/technical_debt.md"
printf '# archive\n\n## TD-275: done\n\n**Priority:** low\n\n**Why:** x.\n\n**Resolved:** %s (PR #9). Done.\n\n## TD-276: no date\n\n**Why:** y.\n' "$RAISED" > "$R4/docs/technical_debt_archive.md"
cat > "$R4/docs/user_attention.md" <<BOARD
# board

## Needs the user

- [ ] act $RAISED (session s1 on testhost) — refs. Context: TD-275 / TD-050 / TD-999 / TD-276 / PR #784 / branch td-x. Due: $T0.
BOARD
git -C "$R4" add -A && git -C "$R4" commit -qm seed && git -C "$R4" push -q origin main 2>/dev/null
states() { python3 -c '
import json, sys
it = json.load(sys.stdin)["boards"][0]["items"][0]
print("|".join("%s=%s:%s" % (r["ref"], r["state"], r["resolved"] or "") for r in it["ref_states"]))
print(next(r["why"] for r in it["ref_states"] if r["ref"] == "PR #784"))'; }
got=$(cd "$R4" && python3 "$N" --report --json --board "$R4/docs/user_attention.md" | states)
want="TD-275=archived:$RAISED|TD-050=open:|TD-999=unresolved:|TD-276=archived:|PR #784=None:
not looked up (no --fetch)"
[ "$got" = "$want" ] && ok "TD-152 --json: archived with its date, open, unresolved, archived without one; a PR not looked up without --fetch; a branch left out" || bad "ref states: $got"
mkdir -p "$TMP/bin4"
cat > "$TMP/bin4/gh" <<'SHIM'
#!/usr/bin/env bash
case "$1 $2 $3" in
  "pr view 784") st=MERGED; [ "$PWD" = "$R5" ] && st=OPEN
                 echo '{"number":784,"url":"u","state":"'"$st"'","title":"t","body":"","baseRefName":"main","headRefName":"x","headRefOid":"0000000000000000000000000000000000000000","files":[]}' ;;
  *) echo '[]' ;;
esac
SHIM
chmod +x "$TMP/bin4/gh"
got=$(cd "$R4" && PATH="$TMP/bin4:$PATH" CADENCE_FORGE=github python3 "$N" --report --json --fetch --board "$R4/docs/user_attention.md" | states | head -1)
[[ "$got" == *"|PR #784=merged:" ]] && ok "TD-152 --json --fetch: the PR's state from the forge" || bad "ref states fetch: $got"
R5="$TMP/r5"; git clone -q "$O4" "$R5" 2>/dev/null; export R5
got=$(cd "$TMP" && PATH="$TMP/bin4:$PATH" CADENCE_FORGE=github python3 "$N" --report --json --fetch \
      --board "$R4/docs/user_attention.md" --board "$R5/docs/user_attention.md" | python3 -c '
import json, sys
print(" ".join(next(r["state"] for r in b["items"][0]["ref_states"] if r["ref"] == "PR #784") for b in json.load(sys.stdin)["boards"]))')
[ "$got" = "merged open" ] && ok "TD-152 --fetch over two boards: each PR asked of its own board's repo" || bad "two repos: $got"
out=$(cd "$R4" && python3 "$N" --report --board "$R4/docs/user_attention.md")
grep -qF "      refs: TD-275 archived $RAISED · TD-050 open · TD-999 unresolved (r4 has no TD-999 in its ledger or archive (origin/main)) ⚠ not this repo's: write \`<repo>#TD-999\` · TD-276 archived · PR #784 state unknown (not looked up (no --fetch))" <<< "$out" \
  && ok "TD-152 text report: a refs: line under the item" || bad "refs line: $(grep refs: <<< "$out")"

# TD-153: a bare TD neither the ledger nor the archive has is warned about; one it has, or one unreadable, is not
got=$(cd "$R4" && python3 "$N" --report --json --board "$R4/docs/user_attention.md" | python3 -c '
import json, sys
print("|".join("%s=%s" % (r["ref"], r.get("warning")) for r in json.load(sys.stdin)["boards"][0]["items"][0]["ref_states"]))')
[ "$got" = 'TD-275=None|TD-050=None|TD-999=not this repo'"'"'s: write `<repo>#TD-999`|TD-276=None|PR #784=None' ] \
  && ok "TD-153 --json: a bare id the ledger and archive lack carries the warning; the others carry none" || bad "warning: $got"
R6="$TMP/r6"; mkdir -p "$R6/docs"; cp "$R4/docs/user_attention.md" "$R6/docs/"
got=$(cd "$R6" && python3 "$N" --report --json --board "$R6/docs/user_attention.md" | python3 -c '
import json, sys
print(next(r.get("warning") for r in json.load(sys.stdin)["boards"][0]["items"][0]["ref_states"] if r["ref"] == "TD-999"))')
[ "$got" = None ] && ok "TD-153: no warning when the board's ledger cannot be read (it may well have the id)" || bad "unreadable ledger warned: $got"

echo; echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
