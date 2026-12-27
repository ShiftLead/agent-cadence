#!/usr/bin/env bash
# check_secrets.py --ask, and the lines the attention report prints about a scanner that is not installed (TD-378,
# cadence.md §7.20; the table is section 3 of docs/plans/2026-12-23-a-push-is-searched-for-secrets.md): one question for a
# machine, on the board of whichever repo's session came first. Each state below is a made board and a made record, its days
# counted back from today; for each, --due-only has a line exactly when --ask has something to do. Offline.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
export TZ=UTC
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
. "$DC/tests/fixtures/secrets_repo.sh"
if [ -e /.dockerenv ] || [ -e /run/.containerenv ]; then echo "SKIP: --ask does nothing in a container"; echo "---- 0 passed, 0 failed"; exit 0; fi
EDIT="$S/board_edit.py"; NUDGE="$S/nudge_user_attention.py"
ago() { date -d "$1 days ago" +%F; }
INST="I'll install it"; OFFA="Turn the search off for this repo"; LATER="Not yet"
export PATH="$BARE"   # no scanner, but where a case says so

mkboard() {   # <dir>: a repo with a v3 board, on a bare origin
    git init -q --bare -b main "$1.git"; git clone -q "$1.git" "$1" 2>/dev/null; git -C "$1" checkout -q -b main 2>/dev/null
    mkdir -p "$1/docs/user_attention"
    printf '# board\n\nLedgerboard: 3\n\nPeople: Pat\n' > "$1/docs/user_attention/README.md"
    printf '# board\n\nLedgerboard: 3\n\nThis board is the directory [user_attention/](user_attention/), one file per item (ledgerboard v3.0).\n' > "$1/docs/user_attention.md"
    git -C "$1" add -A; git -C "$1" commit -qm base; git -C "$1" push -q origin main 2>/dev/null
}
mkboard "$TMP/tmpl"
# fresh: a new pair of repos, a and b, with a roster that lists them and no record; each case has its own directory
nth=0
fresh() {
    local x; nth=$((nth+1)); C="$TMP/case$nth"; A="$C/a"; B="$C/b"
    export AGENT_CADENCE_REG_DIR="$C/reg"; REC="$C/reg/secrets-asked.json"; mkdir -p "$C/reg"
    for x in a b; do cp -r "$TMP/tmpl" "$C/$x"; cp -r "$TMP/tmpl.git" "$C/$x.git"; git -C "$C/$x" remote set-url origin "$C/$x.git"; done
    printf '%s\n%s\n' "$A" "$B" > "$C/reg/repos.txt"
}
ask() { out=$(cd "$1" && "$CS" --ask 2>&1); rc=$?; }
line() { ln=$(cd "$1" && python3 "$NUDGE" --report --due-only --own-board docs/user_attention.md "${@:2}" 2>/dev/null | grep -i betterleaks); }
nitems() { [ ! -d "$1/docs/user_attention" ] && echo 0 || find "$1/docs/user_attention" -maxdepth 1 -name '20*.md' | wc -l; }
item_of() { find "$1/docs/user_attention" -maxdepth 1 -name '20*.md'; }
dirty() { git -C "$1" status --porcelain; }
land() { git -C "$1" add -A; git -C "$1" commit -qm "${2:-board}" >/dev/null; git -C "$1" push -q origin HEAD:main 2>/dev/null; git -C "$1" fetch -q; }
# question <repo> <days ago filed> [<answer> <days ago>] : one on its board at origin, in the record; sets id
question() {
    id="$(ago "$2")-$(printf '%08x' $((RANDOM * 65536 + RANDOM)))"
    "$EDIT" add --board "$1/docs/user_attention.md" --no-commit --id "$id" --today "$(ago "$2")" --kind decide --text "**Install it?**" --context "cadence.md §7.20" \
        --due "$(ago "$2")" --answer "$INST — you install it" --answer "$OFFA — a session turns it off" --answer "$LATER — a session asks again" --default 0 \
        --detail '{"context": "c.", "question": "q?", "recommended": "r."}' >/dev/null || bad "fixture: add"
    [ $# -lt 3 ] || "$EDIT" decide --board "$1/docs/user_attention.md" --no-commit --id "$id" --answer "$3" --by Pat --today "$(ago "$4")" >/dev/null || bad "fixture: decide"
    land "$1"; record "$1" "$id" "$(ago "$2")"
}
close() { "$EDIT" done --board "$1/docs/user_attention.md" --no-commit --id "$2" --today "$(ago "$3")" >/dev/null || bad "fixture: done"; land "$1"; }
record() {
    python3 - "$REC" "$@" <<'PY'
import json, os, sys
p, root, i, filed = sys.argv[1:]
d = json.load(open(p)) if os.path.exists(p) else {"questions": []}
d["questions"].append({"root": root, "id": i, "filed": filed})
json.dump(d, open(p, "w"))
PY
}
listed() { python3 -c 'import json,sys; print(" ".join(q["id"] for q in json.load(open(sys.argv[1]))["questions"]))' "$REC"; }
isopen() { [ -f "$1/docs/user_attention/$2.md" ]; }
# state <label> <repo> <file|close|both|none> [<id to close>]: --due-only and --ask agree, and --ask does that and no more
state() {
    local label="$1" r="$2" want="$3" i="${4:-}" n0 n1 did=none had=0 said=none
    line "$r"; [ -n "$i" ] && isopen "$r" "$i" && had=1
    n0=$(nitems "$r"); ask "$r"; n1=$(nitems "$r")
    if [ $had = 1 ] && ! isopen "$r" "$i"; then did=close; n0=$((n0 - 1)); fi
    [ "$n1" -gt "$n0" ] && { [ $did = close ] && did=both || did=file; }
    grep -q "^⚠ pushes here are not searched for secrets: betterleaks is not installed on this machine. Run \`.*check_secrets.py --ask\` to ask the person, and carry the board item in your pull request (cadence.md §7.20).$" <<< "$ln" && said=file
    grep -q "^ℹ the question about betterleaks on this repo's board is settled. Run \`.*check_secrets.py --ask\` to close it, and carry the edit in your pull request (cadence.md §7.20).$" <<< "$ln" && said=close
    [ "$want" = both ] && [ $said = file ] && said=both
    [ "$rc" = 0 ] && [ $did = "$want" ] && [ $said = "$want" ] && ok "$label: $want, and the line says so" || bad "$label: wanted $want, did $did, the line says $said (rc=$rc) $out / $ln"
}

# --- 1) nothing asked yet: it files, commits nothing, and records the main checkout
fresh; W="$C/a-wt"; git -C "$A" worktree add -q -b wt "$W" origin/main
printf 'host-alias = "blue-box"\n' > "$C/reg/cadence.toml"
state "1 no question on this machine" "$W" file
item=$(item_of "$W"); q=$(basename "$item" .md)
[ "$(listed)" = "$q" ] && grep -qF "\"root\": \"$A\"" "$REC" && [ "$(git -C "$W" rev-parse HEAD)" = "$(git -C "$A" rev-parse origin/main)" ] && [ -z "$(dirty "$A")" ] \
  && ok "1b recorded by the main checkout's root; nothing committed, the main checkout untouched" || bad "1b $(cat "$REC")"
grep -qF "Will you install the free program that searches each push for keys and passwords on this computer?" "$item" \
  && grep -qF "**Kind:** decide" "$item" && grep -qF "**Context:** cadence.md §7.20" "$item" && grep -qF "**Due:** $(date -d '7 days' +%F)" "$item" \
  && grep -qF "$INST (default) — you install one program" "$item" && grep -qF "$OFFA — a session turns it off here" "$item" && grep -qF "$LATER — nobody does anything" "$item" \
  && grep -q "blue-box" "$item" && grep -qF "https://github.com/betterleaks/betterleaks/releases" "$item" && ok "1c the item: a decide due in 7 days with the three answers, naming the alias" || bad "1c $(cat "$item")"
(cd "$W" && "$EDIT" fmt --board docs/user_attention) | grep -q "rewrote 0 item(s).*kept 0" && ok "1d the item is as the writer writes it" || bad "1d $(cd "$W" && "$EDIT" fmt --board docs/user_attention)"
state "1e asked here, not merged" "$W" none
state "1f ... so a second repo files nothing" "$B" none
git -C "$W" add -A; git -C "$W" commit -qm q; git -C "$W" push -q origin wt:main 2>/dev/null; git -C "$A" worktree remove --force "$W"; git -C "$A" fetch -q
state "1g merged and open, its worktree gone: found, and nothing to do elsewhere" "$B" none
git -C "$A" merge -q --ff-only origin/main; state "1h ... nor here" "$A" none
PATH="$WITH:$BARE" state "1i the program found: closed, though filed from a worktree now gone" "$A" close "$q"

# --- 2) the item where no alias is set
fresh; CADENCE_HOST="$(hostname)" ask "$A"; item=$(item_of "$A")
grep -q "no name set" "$item" && ! grep -qiF "$(hostname)" "$item" && ok "2 no alias: it says so, and never names the host" || bad "2 $(cat "$item")"

# --- 3) the rows of an open question on this repo's board
fresh; question "$A" 40; state "3 open and unanswered, however old" "$A" none
fresh; question "$A" 40 "$INST" 29; state "3b answered 29 days ago" "$A" none
fresh; question "$A" 40 "$INST" 30; state "3c 'I'll install it' 30 days ago" "$A" both "$id"
[ "$(listed | wc -w)" = 2 ] && grep -q "$id" <<< "$(listed)" && ok "3d the old one stays listed until origin's board has it closed" || bad "3d $(listed)"
state "3e run again there: nothing more" "$A" none
fresh; question "$A" 40 "$LATER" 30; state "3f 'Not yet' 30 days ago" "$A" both "$id"
fresh; question "$A" 90 "$OFFA" 60; state "3g 'Turn the search off', not carried out" "$A" none
PATH="$WITH:$BARE" state "3h ... nor closed when the program is there" "$A" none "$id"
echo 'secret-scan = "off"' > "$A/docs/cadence.toml"; state "3i ... closed once the repo sets it off" "$A" close "$id"
fresh; question "$A" 5 "$LATER" 3; echo 'secret-scan = "off"' > "$A/docs/cadence.toml"; state "3j any answer, the repo since off" "$A" close "$id"
fresh; question "$A" 5; PATH="$WITH:$BARE" state "3k unanswered, the program installed" "$A" close "$id"
PATH="$WITH:$BARE" state "3l ... already closed in this checkout" "$A" none "$id"

# --- 4) an open question on another repo's board
fresh; question "$A" 40 "$INST" 29; state "4 answered elsewhere 29 days ago" "$B" none
for w in "$INST" "$OFFA" "$LATER"; do fresh; question "$A" 60 "$w" 30; state "4b answered elsewhere 30 days ago ($w)" "$B" file; isopen "$A" "$id" && [ -z "$(dirty "$A")" ] || bad "4b the other repo was touched"; done
land "$B"; new=$(listed | cut -d' ' -f2)
PATH="$WITH:$BARE" state "4c ... the old one is closed there once the program is found" "$A" close "$id"
PATH="$WITH:$BARE" state "4d ... and the new one here" "$B" close "$new"

# --- 5) a closed one, by its answer's day, else its closing's; one on no board
fresh; question "$A" 50 "$LATER" 30; close "$A" "$id" 2; state "5 closed, answered 30 days ago" "$B" file
fresh; question "$A" 90 "$LATER" 60; close "$A" "$id" 50; question "$A" 50 "$LATER" 30; state "5b the one before it closed long ago" "$B" file
[ "$(listed | wc -w)" = 2 ] && ok "5c one read as closed leaves the record" || bad "5c $(listed)"
fresh; question "$A" 50 "$LATER" 29; close "$A" "$id" 2; state "5d closed, answered 29 days ago" "$A" none
fresh; question "$A" 50; close "$A" "$id" 30; state "5e closed with no answer 30 days ago" "$A" file
fresh; question "$A" 50; close "$A" "$id" 29; state "5f closed with no answer 29 days ago" "$A" none
fresh; record "$A" "$(ago 30)-0000000a" "$(ago 30)"; state "5g on no board, filed 30 days ago" "$B" file
fresh; record "$A" "$(ago 29)-0000000a" "$(ago 29)"; state "5h on no board, filed 29 days ago" "$B" none
fresh; record "$C/gone" "$(ago 31)-0000000a" "$(ago 31)"; state "5i its repo gone from the disk" "$B" file
# merged after a newer one was filed: both are listed, and each is closed once the program is found
fresh; question "$A" 40; late=$id; git -C "$A" push -q --force origin HEAD~1:main 2>/dev/null; git -C "$A" fetch -q; git -C "$A" branch -q late; git -C "$A" reset -q --hard origin/main
state "5j the first never merged: asked again elsewhere" "$B" file
git -C "$A" merge -q late; land "$A"; PATH="$WITH:$BARE" state "5k ... the first, merged after it, is still closed" "$A" close "$late"

# --- 6) nothing to do: the program there, the search off, no board, a cloud session, a container
fresh; PATH="$WITH:$BARE" state "6 the program is installed" "$A" none
echo 'secret-scan = "off"' > "$A/docs/cadence.toml"; state "6b the search is off here" "$A" none
fresh; echo 'ledger-ids-host = "off"' > "$A/docs/cadence.toml"; line "$A" --unattended; [ -n "$ln" ] && ok "6c an unattended session, in a repo with ledger-ids-host off, is told too" || bad "6c"
CLAUDE_CODE_REMOTE=true state "6d a cloud session" "$A" none
CADENCE_REPO_ROOT="$A" python3 - "$S" "$A" <<'PY' && ok "6e a container counts as one, and is asked nothing" || bad "6e"
import os, sys
sys.path.insert(0, sys.argv[1])
from datetime import date
from pathlib import Path
import check_secrets as K
import ledger_next_id as I
real, a = os.path.exists, Path(sys.argv[2])
assert K.plan(a, a, date.today()).file
assert not I.cloud_or_container()
for marker in ("/.dockerenv", "/run/.containerenv"):
    os.path.exists = lambda p, m=marker: p == m or real(p)
    assert I.cloud_or_container(), marker
    assert not K.plan(a, a, date.today()).file, marker
PY
N="$TMP/noboard"; git init -q -b main "$N"; git -C "$N" commit -q --allow-empty -m x; ask "$N"; o=$out; line "$N"
[ "$rc" = 0 ] && grep -q "nothing to ask or close: this repo has no board" <<< "$o" && [ -z "$ln" ] && [ ! -e "$N/docs" ] && ok "6f a repo with no board" || bad "6f $o / $ln"

# --- 7) what cannot be read is said by both, and nothing is filed or closed
unknown() {   # <label> <repo> <fixed string>
    local n0; n0=$(nitems "$2"); line "$2"; ask "$2"
    [ "$rc" = 4 ] && grep -qF "$3" <<< "$out" && grep -qF "cannot be read" <<< "$out" && grep -qF "⚠ not known whether the person was asked about betterleaks on this machine: " <<< "$ln" && grep -qF "$3" <<< "$ln" \
      && [ "$(nitems "$2")" = "$n0" ] && [ -z "$(dirty "$2")" ] && ok "7 $1: said by both, nothing written" || bad "7 $1: rc=$rc $out / $ln"
}
fresh; echo '{"questions": [' > "$REC"; unknown "a record that is no JSON" "$A" "$REC"
echo '{"questions": [{"root": "/x"}]}' > "$REC"; unknown "a record of another shape" "$A" "$REC"
fresh; question "$A" 40 "$INST" 30; sed -i 's/^Ledgerboard: 3/Ledgerboard: 9/' "$A/docs/user_attention/README.md"; land "$A"; unknown "another repo's board in a newer format" "$B" "a's board"
fresh; git -C "$A" rm -rq docs/user_attention; printf '# b\n\n- [ ] 2026-08-01 (n/a) — a thing.\n' > "$A/docs/user_attention.md"; land "$A"; unknown "a board the writer cannot write" "$A" "docs/user_attention.md"

# --- 8) a checkout older than the item to close: told to merge, nothing written
fresh; W="$C/a-wt"; git -C "$A" worktree add -q -b older "$W" origin/main; question "$A" 40 "$LATER" 30; before=$(cat "$REC"); ask "$W"
[ "$rc" = 0 ] && grep -qF "merge the default branch into this branch, then run this again. Nothing was written." <<< "$out" && [ -z "$(dirty "$W")" ] && [ "$(cat "$REC")" = "$before" ] \
  && ok "8 an older checkout is told to merge first" || bad "8 rc=$rc $out"

# --- 9) two at once file one: the second reads the record and the boards only once it has the lock
fresh; mkfifo "$C/go"; ( exec 9>"$C/reg/secrets-asked.lock"; flock 9; echo held > "$C/held"; read -r _ < "$C/go" ) & holder=$!
for _ in $(seq 100); do [ -s "$C/held" ] && break; sleep 0.1; done
(cd "$B" && "$CS" --ask > "$C/second" 2>&1) & asker=$!; bg="$holder $asker"
sleep 2; n=$(nitems "$B"); question "$A" 1; echo > "$C/go"; wait "$asker"; r=$?; wait "$holder"
[ "$r" = 0 ] && [ "$n" = 0 ] && [ "$(nitems "$B")" = 0 ] && [ "$(listed)" = "$id" ] && ok "9 a run waits for another's, then sees what that one asked and files nothing" || bad "9 $r $n $(nitems "$B") $(cat "$C/second" "$REC")"

# --- 10) the full report's line: once for the machine, and never the session-start one
full() { fl=$(cd "$TMP" && python3 "$NUDGE" --report "$@" 2>/dev/null | grep -c "pushes from this machine are not searched for secrets: install betterleaks"); }
fresh; full; a=$fl; PATH="$WITH:$BARE" full; b=$fl; echo 'secret-scan = "off"' > "$A/docs/cadence.toml"; full; c=$fl; cp "$A/docs/cadence.toml" "$B/docs/"; full; d=$fl
[ "$a$b$c$d" = 1010 ] && ok "10 the full report: one line, none with the program there or with every repo off" || bad "10 $a$b$c$d"
fresh; full --json; j=$fl; full --due-only; [ "$j$fl" = 10 ] && ok "10b in --json too, and never in --due-only" || bad "10b $j$fl"

# --- 11) a repo whose ledger holds what needs the person: its board takes notes alone, so nothing is filed there (TD-394)
fresh; mkdir -p "$A/docs/ledger"; printf '# Ledger\n\nLedgerboard: 4\nPeople: Pat\n' > "$A/docs/ledger/README.md"; land "$A" moved
state "11 a moved repo's board" "$A" none
grep -q "nothing to ask.*takes notes alone.*ledger.py new --question" <<< "$out" && ok "11b ... and --ask names the ledger's road" || bad "11b $out"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
