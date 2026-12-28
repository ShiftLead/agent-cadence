#!/usr/bin/env bash
# What waits on the person, read from the ledger (TD-393): the session-start line, /attention and --json over a repo
# that has not moved (its board may ask an entry's question) and one that has (Ledgerboard: 4: the entry is the one
# place, the board holds notes or is not there). Offline: fixture repos with no origin, so each ledger is read from its tree.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
export TZ=UTC
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
N="$DC/files/scripts/nudge_user_attention.py"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME" "$AGENT_CADENCE_REG_DIR" "$TMP/bin"
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/gh"; printf '#!/bin/sh\n' > "$TMP/bin/betterleaks"; chmod +x "$TMP/bin/"*
export PATH="$TMP/bin:$PATH" ATTENTION_DUE_LEDGER_BUDGET=600   # a busy machine: the budget has a case of its own
unset USER_ATTENTION_BOARD CADENCE_REPO_ROOT CADENCE_HOME SHIFTLEAD_SESSION CADENCE_ATTENTION_SCOPE
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
d() { date -d "$1" +%F; }
REG="$AGENT_CADENCE_REG_DIR/repos.txt"

ledger() { # $1 repo, $2 the format, $3 more preamble
    git init -q -b main "$TMP/$1"; mkdir -p "$TMP/$1/docs/ledger/archive"
    printf '# Ledger\n\nLedgerboard: %s\nPeople: Alex\n%b\n' "$2" "${3:-}" > "$TMP/$1/docs/ledger/README.md"
}
entry() { # $1 repo, $2 id, $3 priority, $4 more header lines, $5 the body
    printf '## %s: title-of-%s\n\n**Priority:** %s\n**Type:** debt\n**Added:** %s\n**Status:** Open\n%b\n**Why:** x.\n\n%b' \
        "$2" "$2" "$3" "$(d '60 days ago')" "$4" "$5" > "$TMP/$1/docs/ledger/$2.md"
}
board() { # $1 repo
    mkdir -p "$TMP/$1/docs/user_attention"
    printf '# board\n\nLedgerboard: 3\nSwept: %s (h, quick)\nSwept-deep: %s\nPeople: Alex\n' "$(d today)" "$(d today)" > "$TMP/$1/docs/user_attention/README.md"
    PYTHONPATH="$DC/files/scripts" python3 -c 'import ledgerboard as LB; print(LB.board_stub("board", "user_attention"), end="")' > "$TMP/$1/docs/user_attention.md"
}
add() { local r=$1; shift; (cd "$DC/files/scripts" && python3 -m ledgerboard.board add "$@" --session s --host h --board "$TMP/$r/docs/user_attention.md" --json) >/dev/null; }
start() { local r=$1; shift; (cd "$TMP/$r" && python3 "$N" --report --due-only --own-board "$TMP/$r/docs/user_attention.md" "$@" 2>&1); }
full() { local r=$1; shift; (cd "$TMP/$r" && python3 "$N" --report --own-board "$TMP/$r/docs/user_attention.md" "$@" 2>&1); }
ASK='**Ask:** %s?\n\n**Answers:** Go (default) — I will go | No — I will stop\n\n**Lifts:** Go\n\n'
ask() { printf "$ASK" "$1"; }
G='**Blocked by:** decision (Alex)\n'
S='**Blocked by:** step (Alex)\n'

# --- 1) a repo that has not moved: its gates beside the board -------------------------------------------
ledger old 2; board old
entry old TD-001 Low "$G" "$(ask bare-question)\n"
entry old TD-002 High "$G" "$(ask covered-question)\n"
entry old TD-003 High "$G" "$(ask undue-question)\n"
entry old TD-004 High "$G" "$(ask put-off)\n\n**Log:**\n- $(d '9 days ago'): kept waiting: decision (Alex) — by Alex; answer \"Not yet\"\n"
entry old TD-005 High "$G" "$(ask asked-again)\n\n**Log:**\n- $(d '31 days ago'): kept waiting: decision (Alex) — by Alex; answer \"Not yet\"\n"
DET='{"context": "c", "question": "q?", "recommended": "only you know"}'
add old --kind decide --text "covered-question?" --due "$(d today)" --context "TD-002 decision (Alex)" --answer "Go — I will go" --answer "No — I will stop" --lift Go --detail "$DET"
add old --kind decide --text "undue-question?" --due "$(d '9 days')" --context "TD-003 decision (Alex)" --answer "Go — I will go" --answer "No — I will stop" --lift Go --detail "$DET"
echo "$TMP/old" > "$REG"
out=$(start old)
grep -qF "  • old: TD-001 (question for Alex · Low) bare-question?" <<< "$out" && ok "not moved: a gate with no board item is printed" || bad "bare gate: $out"
[ "$(grep -c "covered-question" <<< "$out")" = 1 ] && grep -q "due today.*covered-question" <<< "$out" && ok "not moved: a gate an open board item covers is printed once, as the item" || bad "covered: $out"
! grep -q "undue-question" <<< "$out" && ok "not moved: a covered gate waits for its item's own day" || bad "undue: $out"
! grep -q "put-off" <<< "$out" && grep -qxF "ℹ 1 more on the ledger in old put off with Not yet" <<< "$out" && ok "not moved: a Not yet under 30 days old is only counted" || bad "put off: $out"
[ "$(grep -n "asked-again" <<< "$out" | cut -d: -f1)" -lt "$(grep -n "bare-question" <<< "$out" | cut -d: -f1)" ] \
  && ok "not moved: one over 30 days old is asked again, and High stands before Low" || bad "asked again: $out"
out=$(start old --unattended)
[ "$out" = "ℹ 1 due item(s) and 2 on the ledger in old wait on the person, not on this session (decide 1; question 2) — cadence.md §3.9.3" ] \
  && ok "not moved, unattended: the one count line takes in the gates no item covers, and names none" || bad "unattended old: $out"
out=$(full old)
grep -q "bare-question" <<< "$out" && [ "$(grep -c '(due.*covered-question?' <<< "$out")" = 1 ] && ! grep -q "TD-002 (question" <<< "$out" \
  && grep -q "^Attention report .*, 2 on the ledger waiting on the person$" <<< "$out" && ok "not moved, /attention: the same, beside the board in full" || bad "full old: $out"
chk=$(python3 "$N" --report --json --board "$TMP/old/docs/user_attention.md" | python3 -c '
import json, sys
led = json.load(sys.stdin)["boards"][0]["ledger"]
by = {r["id"]: r for r in led["needs"]}
assert not led["moved"] and led["problem"] is None and led["source"] == "working tree", led
assert sorted(by) == ["TD-001", "TD-002", "TD-003", "TD-004", "TD-005"], sorted(by)
assert by["TD-002"]["covered_by"]["id"] and by["TD-001"]["covered_by"] is None and by["TD-004"]["state"] == "waiting", by
assert by["TD-001"]["priority"] == "Low" and by["TD-001"]["title"] == "title-of-TD-001", by
print("ok")' 2>&1)
[ "$chk" = ok ] && ok "--json: every record, a covered one with its item" || bad "json old: $chk"

# --- 2) a moved repo, with no board ----------------------------------------------------------------------
ledger new 4 "Swept: $(d '40 days ago') (h, quick)\n"
entry new TD-010 High "$G" "$(ask high-question)\n"
entry new TD-011 Low "$S**Due:** $(d '3 days ago')\n" "**Last step:** late-step.\n\n"
entry new TD-012 Low "$G**Due:** $(d '5 days')\n" "$(ask soon-question)\n\n**Context:** what-it-rests-on\n\n"
entry new TD-013 High "$G**Asks again:** $(d '12 days')\n" "$(ask far-question)\n"
entry new TD-014 High "$G**Asks again:** $(d '6 days')\n" "$(ask near-question)\n"
entry new TD-015 High "$G" "$(ask fresh-answer)\n\n**Log:**\n- $(d yesterday): answered: decision (Alex) — by Alex; answer \"do the first half\"\n"
entry new TD-016 High "$G" "$(ask stale-answer)\n\n**Log:**\n- $(d '8 days ago'): answered: decision (Alex) — by Alex; answer \"ask the other team\"\n"
mkdir -p "$TMP/new/docs/ledger/unnumbered"; U="$(d today)-0a1b2c3d.md"
printf '## title-of-the-unnumbered\n\n**Priority:** Medium\n**Type:** debt\n**Added:** %s\n**Status:** Open\n\n**Why:** x.\n' "$(d today)" > "$TMP/new/docs/ledger/unnumbered/$U"
echo "$TMP/new" > "$REG"
at() { grep -n "$1" <<< "$out" | head -1 | cut -d: -f1; }
out=$(start new)
[ "$(at late-step)" -lt "$(at soon-question)" ] && [ "$(at soon-question)" -lt "$(at high-question)" ] \
  && grep -q "TD-011 (step for Alex · 3d overdue · Low)" <<< "$out" && ok "moved: what has a due day first, the earliest leading, then by priority" || bad "order: $out"
grep -qxF "ℹ 2 more on the ledger in new put off with Not yet; the next asks again $(d '6 days')" <<< "$out" && ! grep -qE "far-question|near-question" <<< "$out" \
  && ok "moved: what is waiting is one count line, with the next day one asks again" || bad "waiting: $out"
grep -qF "TD-015 (answered $(d yesterday) by Alex) “do the first half” — to: fresh-answer?" <<< "$out" && grep -qF "unnumbered/$U — title-of-the-unnumbered" <<< "$out" \
  && [ "$(at 'put off')" -lt "$(at TD-015)" ] && [ "$(at TD-015)" -lt "$(at "$U")" ] \
  && grep -q "TD-016 (question for Alex · answered .* no session has taken it up · High) stale-answer" <<< "$out" \
  && ok "moved: then the answers waiting for a session, then the files; one that came back is the person's again" || bad "answers: $out"
grep -qF "⚠ 4 on the ledger in new need the person (question 3, step 1; 1 past its due day)" <<< "$out" && ok "moved: the counts by kind and past due" || bad "counts: $out"
out=$(start new --unattended)
! grep -qE "high-question|late-step|soon-question|TD-01[01234]|title-of" <<< "$out" \
  && grep -qxF "ℹ 4 on the ledger in new wait on the person, not on this session (question 3, step 1; 1 past its due day) — cadence.md §3.9.3" <<< "$out" \
  && ok "moved, unattended: no question or step that waits on the person is named; one line counts them by kind and past due" || bad "unattended new: $out"
grep -q "TD-015 .*do the first half" <<< "$out" && grep -q "TD-016 .*with the person again too.*ask the other team" <<< "$out" && grep -q "$U" <<< "$out" \
  && ok "moved, unattended: an answered gate, a returned one and an unnumbered file are listed" || bad "unattended lists: $out"
for i in $(seq 21 31); do entry new "TD-0$i" Medium "$G" "$(ask "many-$i")\n"; done
out=$(start new)
[ "$(grep -c 'question for\|step for' <<< "$out")" = 12 ] && grep -qxF "  … and 3 more — run /attention" <<< "$out" && ok "moved: twelve at most, the others a count" || bad "cap: $out"
out=$(full new)
[ "$(grep -c 'question for\|step for' <<< "$out")" = 15 ] && grep -q "Context: what-it-rests-on" <<< "$out" && grep -q "Answers: Go (default) — I will go | No" <<< "$out" \
  && grep -q "do the first half" <<< "$out" && grep -q "$U" <<< "$out" && ok "moved, /attention: the whole list, with what each is decided from" || bad "full new: $out"
grep -q "last sweep 40d ago" <<< "$out" && ! grep -q "no board" <<< "$out" && ok "moved: the sweep's stamp is read from the ledger, and no board is no warning" || bad "stamp: $out"
printf '%s\n' "$TMP/new" > "$REG"; rm "$REG"   # no roster at all
out=$(cd "$TMP/new" && CADENCE_REPO_ROOT="$TMP/new" python3 "$N" --report --due-only 2>&1); rc=$?
[ $rc = 0 ] && grep -q "high-question" <<< "$out" && ! grep -qi "no attention board" <<< "$out" && ok "moved, no roster and no board: still read" || bad "no roster (rc=$rc): $out"
board new; sed -i "/^Swept/d" "$TMP/new/docs/user_attention/README.md"; add new --kind fyi --text "a-note"
echo "$TMP/new" > "$REG"; out=$(full new)
grep -q "last sweep 40d ago" <<< "$out" && ! grep -q "never swept" <<< "$out" && grep -q "a-note" <<< "$out" && ok "moved, a board of notes: its stamp is not asked for" || bad "notes: $out"
chk=$(python3 "$N" --report --json | python3 -c '
import json, sys
row = json.load(sys.stdin)["boards"][0]; led = row["ledger"]
by = {r["id"]: r for r in led["needs"]}
assert led["moved"] and len(by) == 18 and "last sweep 40d" in row["sweep"] and row["note"] is None, (len(by), row["sweep"], row["note"])
assert by["TD-015"]["state"] == "answered" and by["TD-016"]["state"] == "returned" and by["TD-012"]["context"] == "what-it-rests-on"
assert [f["title"] for f in led["unnumbered"]] == ["title-of-the-unnumbered"], led["unnumbered"]
print("ok")' 2>&1)
[ "$chk" = ok ] && ok "moved, --json: every record and file, and the stamp" || bad "json new: $chk"

# --- 3) other repos, and a ledger that cannot be read ----------------------------------------------------
ledger here 4; printf '%s\n%s\n%s\n' "$TMP/here" "$TMP/old" "$TMP/new" > "$REG"
out=$(start here --unattended)
grep -qxF "ℹ 1 due and 17 on the ledger waiting on the person in 2 other repo(s) (most overdue: new 3d) — /attention all for every repo (cadence.md §3.9)" <<< "$out" \
  && [ "$(wc -l <<< "$out")" = 1 ] && ok "another repo's are one count, a covered one counted once" || bad "elsewhere: $out"
out=$(full here); grep -qxF "  2 open, 1 due, 2 on the ledger waiting on the person — /attention old for its items" <<< "$out" && ok "/attention folds another repo's to its count" || bad "folded: $out"
out=$(ATTENTION_DUE_LEDGER_BUDGET=0 start here)
grep -q "ledger not read.*old (no time left at session start); new (no time left" <<< "$out" && ok "a ledger there was no time for is named, never counted as empty" || bad "budget: $out"
ledger newer 9; printf '%s\n%s\n' "$TMP/here" "$TMP/newer" > "$REG"
for m in start full; do for a in "" --unattended; do
  [ "$m$a" = full--unattended ] && continue
  out=$($m here $a)
  grep -q "^ *⚠ ledger not read.*newer (.*newer than this" <<< "$out" && ok "an unreadable ledger elsewhere is named ($m $a)" || bad "unreadable $m $a: $out"
done; done
chk=$(python3 "$N" --report --json | python3 -c 'import json,sys; print("newer than this" in json.load(sys.stdin)["boards"][1]["ledger"]["problem"])' 2>&1)
[ "$chk" = True ] && ok "--json: its problem" || bad "json unreadable: $chk"
printf '## not closed <!-- x\n' > "$TMP/new/docs/ledger/unnumbered/$(d today)-ffffffff.md"; echo "$TMP/new" > "$REG"; out=$(start new)
grep -q "high-question" <<< "$out" && grep -q "ledger not read, or not all of it.*ffffffff" <<< "$out" && grep -q "ffffffff.md — not an entry as it stands" <<< "$out" \
  && ok "one malformed file is named, and the rest is still read" || bad "partial: $out"
chmod 000 "$TMP/new/docs/ledger/TD-010.md"
if [ -r "$TMP/new/docs/ledger/TD-010.md" ]; then ok "an unreadable entry file (skipped: this user reads everything)"; else
  grep -q "ledger not read.*TD-010.md is there and could not be read" <<< "$(start new)" && ok "an entry file that cannot be read is named" || bad "chmod: $(start new)"; fi
chmod 644 "$TMP/new/docs/ledger/TD-010.md"

# --- 4) the count of another repo leaves the archive out: the same number either way ---------------------
ledger wait 2; board wait; entry wait TD-001 Low "**Blocked by:** decision (Alex), TD-002\n" "$(ask early-one)\n"
printf '## TD-002: gone\n\n**Priority:** Low\n**Status:** Superseded by TD-003\n\n**Why:** x.\n' > "$TMP/wait/docs/ledger/archive/TD-002.md"
entry wait TD-003 Low "" ""; echo "$TMP/wait" > "$REG"
grep -q "not pressing yet.*early-one" <<< "$(start wait)" && ok "a blocker superseded by an open entry: not pressing yet, through the archive" || bad "early: $(start wait)"
printf '%s\n%s\n' "$TMP/here" "$TMP/wait" > "$REG"
grep -q "^ℹ 1 on the ledger waiting on the person in 1 other repo(s) (none overdue)" <<< "$(start here)" && ok "...and from another repo it counts the same" || bad "early count: $(start here)"
# origin's default branch is read, not a branch's unmerged question
git -C "$TMP/old" add -A; git -C "$TMP/old" commit -qm x; git init -q --bare -b main "$TMP/old.git"; git -C "$TMP/old" remote add origin "$TMP/old.git"; git -C "$TMP/old" push -q origin main 2>/dev/null
entry old TD-006 High "$G" "$(ask unmerged-question)\n"; echo "$TMP/old" > "$REG"
out=$(start old); grep -q "bare-question" <<< "$out" && ! grep -q "unmerged-question" <<< "$out" && ok "the ledger is origin's default branch, so a branch's question is not asked yet" || bad "origin: $out"

# --- 5) the review of PR #509: each break it made that no case above caught ------------------------------
ledger fam 2 "Prefix: FM\n"; board fam
entry fam FM-007 High "$G" "$(ask parent-question)\n"
entry fam FM-008 High "$G**Part of:** FM-007\n" "$(ask part-question)\n"
entry fam FM-009 High "$G" "$(ask decided-question)\n"
add fam --kind decide --text "parent-question?" --due "$(d today)" --context "FM-007 decision (Alex)" --part FM-008 --answer "Go — I will go" --answer "No — I will stop" --lift Go --detail "$DET"
add fam --kind decide --text "decided-question?" --due "$(d today)" --context "FM-009 decision (Alex)" --answer "Go — I will go" --answer "No — I will stop" --lift Go --detail "$DET"
f=$(grep -l "decided-question" "$TMP/fam/docs/user_attention/"2*.md)
(cd "$DC/files/scripts" && python3 -m ledgerboard.board decide --id "$(basename "$f" .md)" --answer No --by Alex --board "$TMP/fam/docs/user_attention.md") >/dev/null
echo "$TMP/fam" > "$REG"; out=$(start fam)
grep -q "decided: No.*decided-question" <<< "$out" && grep -q "parent-question" <<< "$out" && ! grep -q "on the ledger" <<< "$out" \
  && ok "a part its parent's item lists, a decided item, and a repo's own prefix: each covered" || bad "fam: $out"
due=$(cd "$TMP/fam" && python3 "$N" --report --json --due-only | python3 -c 'import json,sys; print(len(json.load(sys.stdin)["boards"][0]["ledger"]["needs"]))')
[ "$due" = 0 ] && ok "--json --due-only leaves a covered one to its item" || bad "json due-only: $due"
git clone -q "$TMP/old.git" "$TMP/old2" 2>/dev/null; printf '%s\n%s\n' "$TMP/old" "$TMP/old2" > "$REG"
[ "$(python3 "$N" --report --json 2>/dev/null | python3 -c 'import json,sys; print([sum(r["covered_by"] is not None for r in b["ledger"]["needs"]) for b in json.load(sys.stdin)["boards"]])')" = "[2, 2]" ] \
  && ok "two clones of one repo: each gate covered by its board, once" || bad "two clones"
out=$(cd "$TMP" && ATTENTION_DUE_LEDGER_BUDGET=0 python3 "$N" --report --due-only 2>&1)
grep -q "ledger not read.*no time left" <<< "$out" && ok "the machine-wide line keeps to the budget too" || bad "machine budget: $out"
mkdir -p "$TMP/part"; cp -R "$DC/files/scripts/nudge_user_attention.py" "$DC/files/scripts/entry_id.py" "$DC/files/scripts/ledgerboard" "$TMP/part/"
out=$(cd "$TMP/old" && python3 "$TMP/part/nudge_user_attention.py" --report --due-only --own-board "$TMP/old/docs/user_attention.md" 2>/dev/null)
grep -q "ledger not read.*old (ModuleNotFoundError" <<< "$out" && ok "an install without the reader says the ledger was not read" || bad "no module: $out"
printf '## TD-005: odd\n\n**Priority:** Low\n**Status:** Open\n**Blocked-by:** decision (Alex)\n\n**Why:** x.\n' > "$TMP/wait/docs/ledger/archive/TD-005.md"
echo "$TMP/wait" > "$REG"; grep -q "TD-005 (question" <<< "$(start wait)" && ok "a file in the archive whose Status is still Open is read as ledgerboard reads it" || bad "odd archive: $(start wait)"
ledger many 4; mkdir -p "$TMP/many/docs/ledger/unnumbered"
for i in $(seq 10 23); do printf '## t%s\n\n**Priority:** Low\n**Status:** Open\n\n**Why:** x.\n' "$i" > "$TMP/many/docs/ledger/unnumbered/$(d today)-000000$i.md"; done
printf '%s\n' "$TMP/many" > "$REG"; out=$(start many --unattended)
[ "$(grep -c '^  • ' <<< "$out")" = 12 ] && grep -q "… and 2 more" <<< "$out" && ok "the answers and files are twelve at most too" || bad "file cap: $out"
entry many TD-001 High "$G" "$(ask long-one)\n\n**Context:** a\n$(seq -f '- line %g' 1 30)\n\n"
printf '%s\n%s\n' "$TMP/here" "$TMP/many" > "$REG"
grep -q "more line(s) — --json has them all" <<< "$(full many)" && ok "a long context is cut in the text" || bad "detail cap: $(full many)"
grep -qxF "  1 on the ledger waiting on the person — /attention many for its items" <<< "$(full here)" && ok "a moved repo with no board keeps its count when folded" || bad "folded moved: $(full here)"
F="$TMP/many/docs/ledger/unnumbered/$(d today)-00000010.md"; chmod 000 "$F"
if [ -r "$F" ]; then ok "an unreadable unnumbered file (skipped: this user reads everything)"; else
  grep -q "ledger not read.*00000010.md is there and could not be read" <<< "$(start many)" && ok "an unnumbered file that cannot be read is named" || bad "unnumbered chmod: $(start many)"; fi
chmod 644 "$F"
touch "$TMP/many/docs/cadence-sync.lock"; git -C "$TMP/many" add -A; git -C "$TMP/many" commit -qm x; git init -q --bare -b main "$TMP/many.git"
git -C "$TMP/many" remote add origin "$TMP/many.git"; git -C "$TMP/many" push -q origin main 2>/dev/null
grep -q "still carries synced cadence copies" <<< "$(full many --fetch)" && ok "a moved repo with no board still has its pin judged" || bad "pin: $(full many --fetch)"

# --- 6) the pushed message (TD-434) ----------------------------------------------------------------------
push() { local r=$1; shift; (cd "$TMP" && python3 "$N" --board "$TMP/$r/docs/user_attention.md" --dry-run "$@" 2>&1); }
ledger sent 4; entry sent TD-001 High "$G**Due:** $(d '2 days ago')\n" "$(ask past-question)\n"
out=$(push sent); rc=$?
[ $rc = 0 ] && [ "$(grep -c "TD-001 (question for Alex · 2d overdue · High) past-question?" <<< "$out")" = 1 ] && ! grep -qi "no attention board\|snooze" <<< "$out" && grep -q "ledger.py answer" <<< "$out" \
  && ok "push: a moved repo with no board names a question past its due day, and exits 0" || bad "push moved (rc=$rc): $out"
printf '#!/bin/sh\ncat > "%s"\n' "$TMP/got" > "$TMP/bin/send"; chmod +x "$TMP/bin/send"
(cd "$TMP" && NUDGE_COMMAND=send python3 "$N" --board "$TMP/sent/docs/user_attention.md" 2>/dev/null); rc=$?
[ $rc = 0 ] && grep -q "past-question" "$TMP/got" && ok "push: it is delivered" || bad "push deliver rc=$rc"
entry sent TD-002 High "$G**Due:** $(d today)\n" "$(ask today-question)\n"
entry sent TD-003 High "$G**Due:** $(d '4 days')\n" "$(ask later-question)\n"
entry sent TD-004 High "$G" "$(ask dayless-question)\n"
entry sent TD-005 High "$G**Asks again:** $(d '6 days')\n" "$(ask put-off-question)\n"
out=$(push sent --force-weekly)
for w in past today later dayless; do [ "$(grep -c "$w-question" <<< "$out")" = 1 ] || bad "push weekly $w: $out"; done
grep -q "On the ledger, 4 need you (question 4; 1 past its due day)" <<< "$out" && ! grep -q "put-off-question" <<< "$out" && grep -q "1 more on the ledger put off with Not yet" <<< "$out" \
  && ok "push, Mondays: all that waits, each once, and the count put off" || bad "push weekly: $out"
# the ordinary day, whatever day this runs on: the script's own weekday is held off Monday, the ledger's day is the real one
weekday() { (cd "$TMP" && python3 - "$DC/files/scripts" --board "$TMP/$1/docs/user_attention.md" --dry-run 2>&1 <<'P'
import datetime, sys
sys.path.insert(0, sys.argv.pop(1))
import nudge_user_attention as N
class D(datetime.date):
    @classmethod
    def today(cls):
        t = datetime.date.today()
        return t + datetime.timedelta(days=t.weekday() == 0)
N.date = D
sys.exit(N.main())
P
); }
out=$(weekday sent); grep -q "today-question" <<< "$out" && ! grep -qE "later-question|dayless-question|put-off|put off" <<< "$out" \
  && ok "push, other days: only what is on or past its due day" || bad "push daily: $out"
ledger calm 4; entry calm TD-001 High "$G" "$(ask dayless-question)\n"
out=$(weekday calm); rc=$?; [ $rc = 0 ] && ! grep -q "dayless-question\|📌" <<< "$out" && ok "push, other days: nothing due, nothing sent" || bad "push calm (rc=$rc): $out"
printf '## not closed <!-- x\n' > "$TMP/calm/docs/ledger/TD-002.md"; out=$(weekday calm)
grep -q "ledger not read, or not all of it.*TD-002" <<< "$out" && ! grep -q "ledger.py answer" <<< "$out" && ok "push: a ledger read in part is said on any day, with nothing to answer" || bad "push partial: $out"
out=$(CADENCE_REPO_ROOT="$TMP/none" python3 "$N" --board "$TMP/sent/docs/user_atention.md" --dry-run 2>&1); rc=$?
[ $rc = 1 ] && grep -q "No attention board found" <<< "$out" && ok "push: a mistyped board path is an error, not a repo with no board" || bad "push typo (rc=$rc): $out"
board sent; sed -i 's/^Ledgerboard: 3/Ledgerboard: 9/' "$TMP/sent/docs/user_attention/README.md"; out=$(push sent); rc=$?
[ $rc = 0 ] && grep -q "past-question" <<< "$out" && grep -q "^⚠ board not read: .*Ledgerboard: 9" <<< "$out" && ok "push: a moved repo's board in a newer format is said, and its questions are still sent" || bad "push new board (rc=$rc): $out"
ledger ahead 4; entry ahead TD-001 High "$G**Due:** $(d '2 days ago')\n" "$(ask upstream-question)\n"
git -C "$TMP/ahead" add -A; git -C "$TMP/ahead" commit -qm x; git init -q --bare -b main "$TMP/ahead.git"; git -C "$TMP/ahead" remote add origin "$TMP/ahead.git"; git -C "$TMP/ahead" push -q origin main 2>/dev/null
sed -i 's/^Ledgerboard: 4/Ledgerboard: 2/' "$TMP/ahead/docs/ledger/README.md"; out=$(CADENCE_REPO_ROOT="$TMP/none" push ahead); rc=$?
[ $rc = 0 ] && grep -q "upstream-question" <<< "$out" && ok "push: a repo moved at origin and not yet on disk needs no board" || bad "push ahead (rc=$rc): $out"
out=$(push old --force-weekly); wk=$(sed -n '/On the ledger/,$p' <<< "$out")
[ "$(sed '/Weekly board review/,$d' <<< "$out" | grep -c "covered-question")" = 1 ] && ! grep -q "covered-question\|undue-question" <<< "$wk" && grep -q "TD-001 .*bare-question" <<< "$wk" \
  && ! grep -q "ledger.py answer" <<< "$out" && ok "push, not moved: a covered question is sent as its item alone; a bare one is there on Mondays" || bad "push old: $out"
ledger badpush 9; out=$(push badpush); rc=$?
[ $rc = 0 ] && grep -q "ledger not read.*badpush (.*newer than this" <<< "$out" && ok "push: a ledger that cannot be read is said in the message" || bad "push unread (rc=$rc): $out"
ledger bare 2; out=$(CADENCE_REPO_ROOT="$TMP/bare" push bare); rc=$?
[ $rc = 1 ] && grep -q "No attention board found" <<< "$out" && ok "push: a repo that has not moved still needs its board" || bad "push no board (rc=$rc): $out"

# Telegram refuses a message over 4096 characters (TD-439): the whole run, with its one network call replaced
ledger long 4; for i in $(seq 101 130); do entry long "TD-$i" High "$G**Due:** $(d '2 days ago')\n" "$(ask "long-question-$i $(printf 'word %.0s' $(seq 34))end")\n"; done
cat > "$TMP/tg.py" <<'P'
import io, json, sys, urllib.error, urllib.parse, urllib.request
sys.path.insert(0, sys.argv.pop(1)); fails, how = int(sys.argv.pop(1)), sys.argv.pop(1)
import nudge_user_attention as N
texts = []
def urlopen(req, timeout):
    if "api.telegram.org" not in req.full_url:
        raise OSError("offline")
    texts.append(urllib.parse.parse_qs(req.data.decode())["text"][0])
    if len(texts) == fails and how == "http":
        raise urllib.error.HTTPError("u", 400, "Bad Request", {}, None)
    r = io.BytesIO(); r.status = 500 if len(texts) == fails else 200
    return r
urllib.request.urlopen = urlopen
rc = N.main()
print(json.dumps(texts)); sys.exit(rc)
P
telegram() { # $1 repo, $2 which send fails (0: none), $3 how: http | status; prints the texts sent, as one JSON line
    (cd "$TMP" && env -u NUDGE_COMMAND TELEGRAM_BOT_TOKEN=x TELEGRAM_CHAT_ID=y python3 "$TMP/tg.py" "$DC/files/scripts" "$2" "$3" --board "$TMP/$1/docs/user_attention.md" 2>"$TMP/tg.err")
}
telegram long 0 - > "$TMP/tg"; rc=$?; (cd "$TMP" && python3 "$N" --board "$TMP/long/docs/user_attention.md" --dry-run > "$TMP/whole" 2>/dev/null)
python3 - "$TMP/tg" "$TMP/whole" <<'P' && [ $rc = 0 ] && ok "push, Telegram: a long message goes in parts within the limit, cut between lines, with nothing lost" || bad "telegram parts (rc=$rc): $(cat "$TMP/tg.err" "$TMP/tg")"
import json, sys
parts, whole = json.load(open(sys.argv[1])), open(sys.argv[2]).read()
lines = lambda t: [x for x in t.split("\n") if x.strip()]
assert len(whole) > 4096 and len(parts) > 1 and all(0 < len(p) <= 4096 for p in parts), [len(p) for p in parts]
assert [x for p in parts for x in lines(p)] == lines(whole)
assert all(len(a) + 1 + len(lines(b)[0]) > 4096 for a, b in zip(parts, parts[1:])), "a part had room for the next line"
P
for how in http status; do for n in 1 2; do
    telegram long $n $how > "$TMP/tg1"; rc=$?
    [ $rc = 1 ] && cmp -s "$TMP/tg" "$TMP/tg1" && grep -q "Telegram took .* of the message's .* parts" "$TMP/tg.err" && ok "push, Telegram: part $n fails ($how): the run fails and the rest are still sent" || bad "telegram failed part $n $how (rc=$rc): $(cat "$TMP/tg.err")"
done; done
telegram sent 0 - > "$TMP/tg"; rc=$?
[ $rc = 0 ] && [ "$(python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1]))))' "$TMP/tg")" = 1 ] && ok "push, Telegram: a short message is one" || bad "telegram short (rc=$rc): $(cat "$TMP/tg.err" "$TMP/tg")"
out=$(PYTHONPATH="$DC/files/scripts" python3 - 2>&1 <<'P'
from nudge_user_attention import telegram_parts as parts
units = lambda p: len(p.encode("utf-16-le")) // 2
long = "a" + "\U0001f4cc" * 5000   # each is two units, and the odd start puts the cut inside one
got = parts("first\n" + long + "\nlast")
assert all(0 < units(p) <= 4096 for p in got) and "".join(got).replace("\n", "") == "first" + long + "last", [units(p) for p in got]
assert parts("x" * 4096) == ["x" * 4096]
assert parts("x" * 4096 + "\n\n \n" + "y") == ["x" * 4096, "y"]   # no blank piece
assert parts("h\n" + "b" * 4094 + "\nc") == ["h\n" + "b" * 4094, "c"]   # a line that ends at the limit stays
P
) && ok "Telegram's parts: a line over the limit is cut inside, no emoji is split, no part is blank" || bad "telegram_parts: $out"

echo; echo "$PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
