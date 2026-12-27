#!/usr/bin/env bash
# check_secrets.py --ask, and the session-start line, in a repo whose ledger declares `Ledgerboard: 4` (TD-435): the question
# about a scanner that is not installed is an entry of its own, asked once for the machine, and ended once the person has
# answered and the scanner is found or the search is set off. A repo that has not moved is tests/test_secrets_ask.sh's. Offline.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
export TZ=UTC
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
. "$DC/tests/fixtures/secrets_repo.sh"
. "$DC/tests/fixtures/secrets_ask.sh"
LED="$S/ledger.py"
moved() {   # <repo>...: its ledger declares Ledgerboard: 4, at origin
    local r; for r in "$@"; do mkdir -p "$r/docs/ledger/archive"; touch "$r/docs/ledger/archive/.gitkeep"
        printf '# Ledger\n\nLedgerboard: %s\nPeople: %s\n' "${LEDGERBOARD:-4}" "${PEOPLE:-Pat}" > "$r/docs/ledger/README.md"; land "$r" moved; done
}
live() { ls "$1/docs/ledger" | grep -v 'README\|archive' | tr '\n' ' ' | sed 's/ $//'; }
gone() { ls "$1/docs/ledger/archive" | tr '\n' ' ' | sed 's/ $//'; }
checks() { (cd "$1" && python3 "$LED" --check --since origin/main) > "$TMP/chk" 2>&1; }
# says <repo> <id> <answer> <days ago>: the person's answer, by ledgerboard's own writer, at origin
says() {
    python3 - "$S" "$1/docs/ledger" "$2" "$3" "$(ago "$4")" <<'PY' || bad "fixture: says $3"
import sys
sys.path.insert(0, sys.argv[1])
from ledgerboard import ledger as LBL
led, tid, words, day = sys.argv[2:]
LBL.apply(LBL.plan_answer(LBL.Ledger.open(led), tid, words, "Pat", today=day))
PY
    land "$1" answered
}
# entry_state <label> <repo> <live entries after> <archived after> <file|close|none>: --due-only's line and --ask agree
entry_state() {
    local said=none; line "$2"; ask "$2"
    grep -q "Run \`.*--ask\` to ask the person, and carry the ledger entry in your pull request" <<< "$ln" && said=file
    grep -q "question about betterleaks on this repo's ledger is settled. Run \`.*--ask\` to close it" <<< "$ln" && said=close
    [ "$rc" = 0 ] && [ "$(live "$2")" = "$3" ] && [ "$(gone "$2")" = "$4" ] && [ $said = "$5" ] && [ "$(nitems "$2")" = 0 ] && checks "$2" \
      && ok "$1" || bad "$1: live '$(live "$2")', archived '$(gone "$2")', the line says $said (rc=$rc) $out / $ln / $(cat "$TMP/chk")"
}
asked() { fresh; moved "$A" "$B"; ask "$A"; land "$A" asked; E="$A/docs/ledger/TD-001.md"; }

fresh; moved "$A" "$B"; printf 'host-alias = "blue-box"\n' > "$C/reg/cadence.toml"
entry_state "1 a moved repo: one entry is filed, and no board item" "$A" TD-001.md "" file; E="$A/docs/ledger/TD-001.md"
grep -qF "**Ask:** Will you install the free program" "$E" && grep -qF "**Blocked by:** decision (Pat)" "$E" && grep -qF "**Due:** $(date -d '7 days' +%F)" "$E" && grep -qF "blue-box" "$E" \
  && grep -qF "**Answers:** $INST (default) — you install one program" "$E" && grep -qF "**Lifts:** $OFFA" "$E" && grep -q '^\*\*Id take:\*\*' "$E" && [ "$(git -C "$A" rev-parse HEAD)" = "$(git -C "$A" rev-parse origin/main)" ] \
  && ok "1b ... with the question, its answers and the computer's alias, not committed" || bad "1b $(cat "$E")"
[ "$(listed)" = TD-001 ] && grep -qF "\"root\": \"$A\"" "$REC" && ok "1c ... its id in the machine's record" || bad "1c $(cat "$REC")"
entry_state "1d a second repo of the machine files nothing, before the first is merged" "$B" "" "" none
land "$A" asked; entry_state "1e ... nor after" "$B" "" "" none; entry_state "1f ... nor the first again" "$A" TD-001.md "" none
PATH="$WITH:$BARE" entry_state "1g the program found, the question unanswered: it is the person's, and stays" "$A" TD-001.md "" none
grep -q "TD-001 stays until the person answers it" <<< "$out" && ok "1h ... and --ask says so" || bad "1h $out"

says "$A" TD-001 "$INST" 3; entry_state "1i answered, the program not there yet: left" "$A" TD-001.md "" none
PATH="$WITH:$BARE" entry_state "1j ... and there: the entry is archived" "$A" "" TD-001.md close
E="$A/docs/ledger/archive/TD-001.md"; grep -q "gate applied: decision (Pat) — by check_secrets.py; betterleaks is installed" "$E" && grep -q "^\*\*Status:\*\* Resolved" "$E" && ok "1k ... its gate taken off by the answer, and resolved" || bad "1k $(cat "$E")"
git -C "$A" add -A; git -C "$A" commit -qm closed; PATH="$WITH:$BARE" entry_state "1l ... and nothing more" "$A" "" TD-001.md none

asked; says "$A" TD-001 "$OFFA" 2; grep -q '^\*\*Blocked by:\*\*' "$E" && bad "1m the answer lifts" || ok "1m 'Turn the search off' lets a session take the entry"
PATH="$WITH:$BARE" entry_state "1n ... which stays while it is not carried out" "$A" TD-001.md "" none
echo 'secret-scan = "off"' > "$A/docs/cadence.toml"; entry_state "1o ... and is archived once the search is off" "$A" "" TD-001.md close
asked; says "$A" TD-001 "$INST" 2; echo 'secret-scan = "off"' > "$A/docs/cadence.toml"; entry_state "1p any answer, the repo since off: archived" "$A" "" TD-001.md close

asked; says "$A" TD-001 "$INST" 29; entry_state "1q 'I'll install it' 29 days ago: nothing elsewhere" "$B" "" "" none
asked; says "$A" TD-001 "$INST" 30; entry_state "1r ... 30 days ago: asked again there, in one run" "$A" TD-002.md TD-001.md file
[ "$(listed)" = "TD-001 TD-002" ] && ok "1s ... the old one listed until origin has it archived" || bad "1s $(listed)"
asked; says "$A" TD-001 "$INST" 30; entry_state "1t ... or in another repo, the first left alone" "$B" TD-001.md "" file; [ -z "$(dirty "$A")" ] || bad "1t the other repo was touched"
asked; says "$A" TD-001 "Not yet" 40; entry_state "1u 'Not yet' asks again on its own entry: nothing filed elsewhere" "$B" "" "" none; entry_state "1v ... nor there" "$A" TD-001.md "" none
asked; says "$A" TD-001 "Not clear" 3; PATH="$WITH:$BARE" entry_state "1w 'Not clear' is no answer to end it on" "$A" TD-001.md "" none

# a checkout older than the answer; an entry the writer refuses; two people; a ledger too new
asked; W="$C/a-wt"; git -C "$A" worktree add -q -b older "$W" origin/main; says "$A" TD-001 "$INST" 2; PATH="$WITH:$BARE" ask "$W"
[ "$rc" = 0 ] && grep -qF "is not on this checkout's ledger yet, or not its answer: merge the default branch" <<< "$out" && [ -z "$(dirty "$W")" ] && ok "1x a checkout older than the answer is told to merge first" || bad "1x rc=$rc $out"
fresh; moved "$A"; sed -i '/^People:/d' "$A/docs/ledger/README.md"; land "$A"; ask "$A"
[ "$rc" = 4 ] && grep -q "could not write the question" <<< "$out" && [ -z "$(dirty "$A")" ] && [ ! -e "$REC" ] && ok "1y a refused entry: said, and nothing recorded" || bad "1y rc=$rc $out"
fresh; PEOPLE="Sam, Pat" moved "$A"; git -C "$A" config user.name pat; ask "$A"; grep -qF "**Blocked by:** decision (Pat)" "$A/docs/ledger/TD-001.md" && ok "1z of two people, the one git names here" || bad "1z $out"
asked; sed -i 's/^Ledgerboard: 4/Ledgerboard: 9/' "$A/docs/ledger/README.md"; land "$A"; unknown "another repo's ledger in a newer format" "$B" "a's ledger"

# --- 2) a repo that moved after it was asked: its item is found as the entry the move filed
fresh; question "$A" 40; LEDGERBOARD=3.6 moved "$A"
(cd "$A" && python3 "$LED" migrate-body --moved-from && sed -i 's/^Ledgerboard: 3.6/Ledgerboard: 4/' docs/ledger/README.md && python3 "$LED" migrate-body && python3 "$LED" take-board) > "$TMP/take" 2>&1 \
  || bad "fixture: the move $(cat "$TMP/take")"; land "$A" taken
entry_state "2 a question moved onto the ledger is still open, and not asked again" "$A" TD-001.md "" none
says "$A" TD-001 "$INST" 1; PATH="$WITH:$BARE" entry_state "2b ... and its entry is ended once the program is found" "$A" "" TD-001.md close

# --- 3) an answer put off, a question asked again, and what each failure leaves
asked; says "$A" TD-001 "$INST" 40; says "$A" TD-001 "Not yet" 1; entry_state "3 'Not yet' after an old answer: the entry asks again itself" "$A" TD-001.md "" none; entry_state "3b ... and no other repo asks" "$B" "" "" none
says "$A" TD-001 "$INST" 30; entry_state "3c ... until it is answered anew, 30 days ago" "$B" TD-001.md "" file
asked; says "$A" TD-001 "$OFFA" 2; sed -n '/^\*\*\(Ask\|Lifts\|Answers\):/{p;s/.*//;p}' "$E" > "$C/q"
(cd "$A" && python3 "$LED" ask TD-001 --file "$C/q" --session s) > "$TMP/again" 2>&1 || bad "fixture: ask again $(cat "$TMP/again")"; land "$A" again
echo 'secret-scan = "off"' > "$A/docs/cadence.toml"; entry_state "3d asked again: the answer before it ends nothing" "$A" TD-001.md "" none
asked; echo 'secret-scan = "off"' > "$A/docs/cadence.toml"; entry_state "3e the search off, the question unanswered: it stays" "$A" TD-001.md "" none
fresh; moved "$A" "$B"; ask "$A"; sed -i "s/$(ago 0)/$(ago 40)/" "$REC"; entry_state "3f filed 40 days ago and never committed: found in the main checkout" "$B" "" "" none
fresh; git -C "$A" rm -rq docs/user_attention docs/user_attention.md; moved "$A"; entry_state "3g a moved repo with no board is asked" "$A" TD-001.md "" file
fresh; moved "$A"; mkdir -p "$A/docs/ledger/archive"; printf '## TD-001: x\n' | tee "$A/docs/ledger/TD-001.md" > "$A/docs/ledger/TD-01.md"; land "$A"; ask "$A"
[ "$rc" = 4 ] && grep -q "docs/ledger. cannot be read" <<< "$out" && [ ! -e "$REC" ] && ok "3h a ledger that cannot be read is said to be" || bad "3h rc=$rc $out"
fresh; moved "$A"; (cd "$A" && python3 - "$S" <<'PY') > "$TMP/roll" 2>&1; rc=$?
import sys
sys.path.insert(0, sys.argv[1])
import check_secrets as K
real, n = K._save, []
def full(path, asked):   # the second write, with the entry's id, meets a full disk
    n.append(1)
    if len(n) == 2:
        raise OSError("no space left")
    real(path, asked)
K._save = full
sys.exit(K.ask())
PY
[ "$rc" = 4 ] && grep -q "no space left" "$TMP/roll" && [ -z "$(live "$A")" ] && [ ! -e "$REC" ] && ok "3i a record that cannot be written takes the entry back" || bad "3i rc=$rc $(cat "$TMP/roll")"

# --- 4) the merge gate's own rule on a person's gate takes each way an entry ends
gate_takes() {   # <label> <repo>: ledgerboard's tripwire from origin/main to the working tree
    python3 - "$S" "$2" > "$TMP/trip" 2>&1 <<'PY' && ok "$1" || bad "$1: $(cat "$TMP/trip")"
import subprocess, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
import ledgerboard as LB
root = Path(sys.argv[2])
def git(*a): return subprocess.run(["git", "-C", str(root), *a], capture_output=True, text=True, check=True).stdout
base = {p: git("show", f"origin/main:{p}") for p in git("ls-tree", "-r", "--name-only", "origin/main", "docs").split()}
head = {str(p.relative_to(root)): p.read_text() for p in (root / "docs").rglob("*") if p.is_file()}
assert "docs/ledger/TD-001.md" in base and "docs/ledger/archive/TD-001.md" in head, "not archived"
got = LB.tripwire(base, head, "x", "a")
sys.exit(print(got) or 1 if got else 0)
PY
}
asked; says "$A" TD-001 "$INST" 2; PATH="$WITH:$BARE" ask "$A"; gate_takes "4 the merge gate takes an answered entry's end" "$A"
asked; says "$A" TD-001 "$OFFA" 2; echo 'secret-scan = "off"' > "$A/docs/cadence.toml"; ask "$A"; gate_takes "4b ... and that of one whose answer lifted it" "$A"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
