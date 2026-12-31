#!/usr/bin/env bash
# TD-394: a repo's move to a ledger that holds what needs the person, and a repo that has not moved
# (files/scripts/ledger_person.py; the commands of a moved repo are tests/test_ledger_person.sh's). Not moved: each new
# command and flag refused, naming the move, and the old roads as they were. A move: migrate-body and take-board, each run
# twice, an item left for the session, and --put-back after a rebase.
# Offline: origins are local bare repos, `ao` and `gh` PATH shims, HOME/XDG and the roster temp dirs. Dates derive from today.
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
unset SHIFTLEAD_SESSION AGENT_NAME CADENCE_FORGE CLAUDE_CODE_SESSION_ID CLAUDE_CODE_REMOTE CADENCE_REPO_ROOT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
TODAY=$(date -u +%F)
in_days() { date -u -d "$1 days" +%F 2>/dev/null || date -u -v"$1"d +%F; }
DUE=$(in_days +7); AGO=$(in_days -5)
printf '#!/bin/sh\n[ "$1 $2" = "pr list" ] && { echo "[]"; exit 0; }\nexit 64\n' > "$TMP/bin/gh"
printf '#!/bin/sh\nexit 2\n' > "$TMP/bin/ao"
chmod +x "$TMP/bin/"*; export PATH="$TMP/bin:$PATH"

mk() {  # mk <name> <format> [more preamble]: a bare origin and a clone
  git init -q --bare -b main "$TMP/$1.git"; git clone -q "$TMP/$1.git" "$TMP/$1" 2>/dev/null
  mkdir -p "$TMP/$1/docs/ledger/archive"; touch "$TMP/$1/docs/ledger/archive/.gitkeep"
  printf '# Ledger\n\nLedgerboard: %s\n%b\nWords.\n' "$2" "${3:-}" > "$TMP/$1/docs/ledger/README.md"
}
entry() {  # entry <repo> <id> [header lines] [body sections]
  { printf '## %s: a fixture\n\n**Priority:** Low\n**Type:** debt\n**Added:** %s\n**Status:** Open\n' "$2" "$AGO"
    [ -n "${3:-}" ] && printf '%b\n' "$3"
    printf '\n**Why:** a fixture.\n'
    [ -n "${4:-}" ] && printf '\n%b\n' "$4"; } > "$TMP/$1/docs/ledger/$2.md"
}
push() { git -C "$1" add -A; git -C "$1" commit -qm fixture; git -C "$1" push -q origin HEAD:main 2>/dev/null; git -C "$1" fetch -q; git -C "$1" remote set-head origin -a >/dev/null 2>&1; }
led() { (cd "$W" && python3 "$S/ledger.py" "$@" >"$TMP/out" 2>"$TMP/err"); }
reset() { git -C "$W" reset -q --hard origin/main; git -C "$W" clean -fdq; }
same() { [ -z "$(git -C "$W" status --porcelain)" ]; }
checks() { (cd "$W" && python3 "$S/ledger.py" --check --since origin/main >"$TMP/chk" 2>&1); }
said() { cat "$TMP/out" "$TMP/err"; }
# refuses <what> <code> <text in stderr> <command…>: that exit, those words, nothing written
refuses() {
  local what=$1 code=$2 text=$3; shift 3
  led "$@"; local rc=$?
  [ $rc -eq "$code" ] && same && grep -qF -- "$text" "$TMP/err" && ! grep -q Traceback "$TMP/err" && ok "$what" || bad "$what (rc=$rc): $(said)"
  reset
}
D='**Blocked by:** decision (Robin)'
Q='**Ask:** Shall we ship it?\n\n**Lifts:** Yes\n\n**Answers:** Yes — I will say so and a session ships it | No — a session stops'
printf '%b\n' "$Q" > "$TMP/q"; printf 'It is needed.\n' > "$TMP/why"

# --- 1) a repo that has not moved: each new command and flag refused, naming the move
mk o 2; W="$TMP/o"; L="$W/docs/ledger"
entry o TD-001; entry o TD-002 "$D" "$Q"; (cd "$W" && python3 "$S/ledger.py" fmt >/dev/null); push "$W"
M='A repo moves in one pull request of its own, after one before it that moves its agent-cadence pin'
refuses "not moved: ask"        1 "$M" ask TD-001 --file "$TMP/q"
refuses "not moved: step"       1 "$M" step TD-001 --step "Turn the key."
refuses "not moved: answer"     1 "$M" answer TD-002 Yes
refuses "not moved: applied"    1 "$M" applied TD-002 --why x --session s
refuses "not moved: found"      1 "$M" found TD-002 --why x --session s
refuses "not moved: take-board" 1 "$M" take-board
refuses "not moved: set --due"  1 "$M" set TD-002 --due "$DUE"
for f in "--last-step x" "--step x" "--question $TMP/q" "--unnumbered" "--due $DUE" "--person Robin" "--look" "--doer x" "--scope x"; do
  # shellcheck disable=SC2086  # the words are split on purpose
  refuses "not moved: new ${f%% *}" 1 "$M" new --title "A key" --why "$TMP/why" --priority Low $f
done
led set TD-001 --blocked-by "decision (Robin)" --ask <(echo "Shall we ship it?"); rc=$?
[ $rc -eq 0 ] && ok "not moved: set still writes a decision and its Ask" || bad "old set (rc=$rc): $(said)"
reset
led archive TD-002 --why x --dropped; rc=$?
[ $rc -eq 0 ] && ok "not moved: archive takes an entry with a decision, as before" || bad "old archive (rc=$rc): $(said)"
reset
led migrate-body; rc=$?
[ $rc -eq 0 ] && [ "$(cat "$TMP/out")" = "ledger migrate-body: 2 entries, 0 migrated, 0 refused" ] && [ ! -s "$TMP/err" ] && same && ok "not moved: migrate-body says what it said" || bad "old migrate (rc=$rc): $(said)"

# --- 2) a repo's move
mk v 2; W="$TMP/v"; L="$W/docs/ledger"; B="$W/docs/user_attention"; mkdir -p "$B"
printf '# Board\n\nLedgerboard: 3\nPeople: Robin, Sam\nSwept: %s (h, quick)\n' "$TODAY" > "$B/README.md"
PYTHONPATH="$S" python3 -c 'import ledgerboard as LB; print(LB.board_stub("Board", "user_attention"), end="")' > "$W/docs/user_attention.md"
entry v TD-001 '**Blocked by:** decision (Robin), decision (Sam)' "$Q"
entry v TD-002 "$D" "$Q"
entry v TD-003
item() { (cd "$S" && python3 -m ledgerboard.board add --board "$W/docs/user_attention.md" --session s --host h --id "$TODAY-0000000$1" "${@:2}") >"$TMP/err" 2>&1 || bad "item $1: $(cat "$TMP/err")"; }
DET='{"context": "c", "question": "q?", "recommended": "only you know"}'
item 1 --kind fyi --text "a note"
item 2 --kind act --text "**Turn the key.** Now." --due "$DUE" --context TD-003
item 3 --kind decide --text "Is it ready to go out?" --due "$DUE" --context "TD-002 decision (Robin)" --answer "Yes — I will go" --answer "No — a session stops" --lift Yes --detail "$DET"
sed -i 's/^\*\*Kind:\*\* act$/&\n**Colour:** red/' "$B/$TODAY-00000002.md"   # a header line no reader takes anything from
grep -q '^\*\*Colour' "$B/$TODAY-00000002.md" || bad "fixture: no header line added"
(cd "$W" && python3 "$S/ledger.py" fmt >/dev/null); push "$W"; BASE=$(git -C "$W" rev-parse HEAD)
git -C "$W" checkout -qb move
led migrate-body --moved-from; rc=$?
[ $rc -eq 0 ] && grep -qx "Moved from: $BASE" "$L/README.md" && grep -q "next, declare \`Ledgerboard: 4\`" "$TMP/err" && ok "migrate-body --moved-from names where the branch left the default branch, and what comes next" || bad "moved-from (rc=$rc): $(said)"
sed -i 's/^Ledgerboard: 2/Ledgerboard: 4/' "$L/README.md"
led take-board; rc=$?
[ $rc -eq 1 ] && grep -q "migrate-body still has" "$TMP/err" && [ -z "$(git -C "$W" status --porcelain docs/user_attention)" ] && ok "take-board is refused before migrate-body is done" || bad "order (rc=$rc): $(said)"
refs=$(git -C "$TMP/v.git" for-each-ref | sha256sum)
led migrate-body --check; rc=$?
[ $rc -eq 1 ] && [ "$refs" = "$(git -C "$TMP/v.git" for-each-ref | sha256sum)" ] && [ ! -e "$L/TD-004.md" ] && ok "migrate-body --check says what would change, and takes no id" || bad "migrate check (rc=$rc): $(said)"
cp "$L/README.md" "$TMP/readme"; sed -i '/^Ledgerboard: 4/a People: Kim' "$L/README.md"; led migrate-body --board docs/user_attention; rc=$?
[ $rc -eq 1 ] && grep -q "refused, nothing was written" "$TMP/err" && ! grep -q Traceback "$TMP/err" && ok "People: lines that differ are refused in words" || bad "people (rc=$rc): $(said)"
cp "$TMP/readme" "$L/README.md"
if [ "$(id -u)" != 0 ]; then
  chmod a-w "$L"; led migrate-body; rc=$?; chmod u+w "$L"
  [ $rc -eq 4 ] && grep -q "for the next run: --id TD-004" "$TMP/err" && ok "a write that fails names the id it took" || bad "failed write (rc=$rc): $(said)"
  set -- --id TD-004
fi
led migrate-body "$@"; rc=$?
[ $rc -eq 0 ] && grep -qx '\*\*Blocked by:\*\* decision (Robin)' "$L/TD-001.md" && grep -qx '\*\*Blocked by:\*\* decision (Sam)' "$L/TD-004.md" \
  && grep -q '^\*\*Id take:\*\*' "$L/TD-004.md" && grep -q "TD-001 waited on two people: Sam's question is now on TD-004" "$TMP/err" \
  && ok "migrate-body parts two people's gates, under an id it takes" || bad "part (rc=$rc): $(said)"
cp -r "$W/docs" "$TMP/once"; led migrate-body; rc=$?
[ $rc -eq 0 ] && diff -r "$W/docs" "$TMP/once" >/dev/null && ok "run again, migrate-body changes nothing" || bad "migrate twice (rc=$rc): $(said)"
led take-board --person Robin; rc=$?
[ $rc -eq 1 ] && grep -qx "People: Robin, Sam" "$L/README.md" && grep -q "^Swept: $TODAY" "$L/README.md" && ! grep -q "^People:" "$B/README.md" \
  && grep -qx '\*\*Last step:\*\* .*Turn the key.*' "$L/TD-005.md" && [ -f "$B/$TODAY-00000003.md" ] && [ -f "$B/$TODAY-00000001.md" ] && [ ! -e "$B/$TODAY-00000002.md" ] \
  && grep -q "$TODAY-00000003: left on the board" "$TMP/err" && ok "take-board moves the lines and the step, leaves the note, and fails while an item is listed" || bad "take-board (rc=$rc): $(said)"
grep -q "The board item's header line, not read: \*\*Colour:\*\* red" "$L/TD-005.md" && ok "  ... and keeps a header line it does not read on the entry (ledgerboard v4.2)" || bad "header line: $(cat "$L/TD-005.md")"
cp "$B/$TODAY-00000003.md" "$TMP/item3"; sed -i 's/^\*\*Kind:\*\* decide$/&\n**Closed:** some day/' "$B/$TODAY-00000003.md"; led take-board; rc=$?
[ $rc -eq 1 ] && grep -q "$TODAY-00000003: left on the board.*its Closed does not read as a close" "$TMP/err" && grep -q "Closed:.* some day" "$B/$TODAY-00000003.md" \
  && ok "take-board lists an item whose Closed does not read, and writes nothing over it (ledgerboard v4.2)" || bad "unread Closed (rc=$rc): $(said)"
cp "$TMP/item3" "$B/$TODAY-00000003.md"
rm -rf "$TMP/once"; cp -r "$W/docs" "$TMP/once"; refs=$(git -C "$TMP/v.git" for-each-ref | sha256sum); led take-board; rc=$?
[ $rc -eq 1 ] && diff -r "$W/docs" "$TMP/once" && [ "$refs" = "$(git -C "$TMP/v.git" for-each-ref | sha256sum)" ] && ok "run again it gives the same tree, takes no id, and still fails" || bad "take-board twice (rc=$rc): $(said)"
if [ "$(id -u)" != 0 ]; then
  chmod a-w "$B"; led take-board --own "$TODAY-00000003"; rc=$?; chmod u+w "$B"
  [ $rc -eq 4 ] && grep -q "for the next run: --id TD-006" "$TMP/err" && ok "take-board's failed write names the id it took" || bad "failed take-board (rc=$rc): $(said)"
  set -- --id TD-006
fi
led take-board --board docs/user_attention.md --own "$TODAY-00000003" "$@"; rc=$?
[ $rc -eq 0 ] && grep -q "Is it ready to go out" "$L/TD-006.md" && grep -q "the board holds notes alone" "$TMP/err" && ok "take-board --own files the listed item as an entry of its own, and it exits 0" || bad "own (rc=$rc): $(said)"
checks && ok "the ledger check passes on the moved repo" || bad "check: $(cat "$TMP/chk")"
rm -rf "$TMP/once"; cp -r "$W/docs" "$TMP/once"; led take-board; rc=$?
[ $rc -eq 0 ] && diff -r "$W/docs" "$TMP/once" && ok "run once more, a finished move changes nothing" || bad "take-board done (rc=$rc): $(said)"
git -C "$W" add -A; git -C "$W" commit -qm move
# the default branch gains an item meanwhile
git -C "$W" checkout -q main; item 4 --kind act --text "**Turn the other key.** Now." --due "$DUE" --context TD-003; push "$W"; NEW=$(git -C "$W" rev-parse HEAD)
git -C "$W" checkout -q move; git -C "$W" rebase -q main >/dev/null 2>&1 || bad "rebase"
led take-board --put-back --person Robin; rc=$?
[ $rc -eq 2 ] && grep -q "takes --board alone" "$TMP/err" && ok "--put-back takes no other flag" || bad "put-back flags (rc=$rc): $(said)"
led take-board --put-back --board "$TMP"; rc=$?
[ $rc -eq 2 ] && grep -q "is not in this repo" "$TMP/err" && ok "--put-back with a board outside the repo is refused in words" || bad "put-back outside (rc=$rc): $(said)"
cp "$L/README.md" "$TMP/readme"; sed -i "s/^Moved from: .*/Moved from: $(printf '0%.0s' $(seq 40))/" "$L/README.md"; led take-board --put-back; rc=$?; cp "$TMP/readme" "$L/README.md"
[ $rc -eq 2 ] && grep -q "fetch it" "$TMP/err" && ok "--put-back says to fetch a commit git does not have" || bad "put-back commit (rc=$rc): $(said)"
(cd "$L" && python3 "$S/ledger.py" take-board --put-back >"$TMP/out" 2>"$TMP/err"); rc=$?
[ $rc -eq 0 ] && grep -qx "Moved from: $NEW" "$L/README.md" && grep -q "added item $TODAY-00000004" "$TMP/err" && ! git -C "$W" diff --cached --quiet && git -C "$W" diff --quiet && ok "take-board --put-back sets the move back for what the default branch changed" || bad "put-back (rc=$rc): $(said)"
led migrate-body && led take-board --person Robin; rc=$?
[ $rc -eq 0 ] && grep -lq "Turn the other key" "$L"/TD-*.md && ok "  ... and the two commands then make the rest of it again" || bad "again (rc=$rc): $(said)"

# --- 3) TD-509: an entry renumbered within the move (ledgerboard v4.3). Its other person is asked once, on the part the
#        move made, and --put-back gives it its old number again, in a file with no number and in `TD-1` as in `TD-001`
mk n 2; W="$TMP/n"; L="$W/docs/ledger"; B="$W/docs/user_attention"; mkdir -p "$B"
printf '# Board\n\nLedgerboard: 3\nPeople: Robin, Sam\n' > "$B/README.md"
PYTHONPATH="$S" python3 -c 'import ledgerboard as LB; print(LB.board_stub("Board", "user_attention"), end="")' > "$W/docs/user_attention.md"
entry n TD-001 '**Blocked by:** decision (Robin), decision (Sam)' "$Q"
entry n TD-002 '**Blocked by:** TD-001'
item 5 --kind decide --text "Shall we ship it?" --due "$DUE" --context "TD-001 decision (Sam)" --answer "Yes — I will go" --answer "No — a session stops" --lift Yes \
  --detail '{"context": "c", "question": "Shall we ship it?", "recommended": "only you know"}'
(cd "$W" && python3 "$S/ledger.py" fmt >/dev/null); push "$W"; git -C "$W" checkout -qb move
led migrate-body --moved-from; sed -i 's/^Ledgerboard: 2/Ledgerboard: 4\nPeople: Robin, Sam/' "$L/README.md"; led migrate-body; rc=$?
[ $rc -eq 0 ] && grep -qx '\*\*Blocked by:\*\* decision (Sam)' "$L/TD-003.md" || bad "fixture: no part made (rc=$rc): $(said)"
mkdir -p "$L/unnumbered"; NONE="$L/unnumbered/$TODAY-0123abcd.md"   # an entry filed with no number, waiting on the one renumbered
sed 's/^## TD-002: /## /' "$L/TD-002.md" > "$NONE"; grep -qx '\*\*Blocked by:\*\* TD-001' "$NONE" || bad "fixture: no unnumbered entry"
led renumber TD-001; rc=$?
[ $rc -eq 0 ] && [ ! -e "$L/TD-001.md" ] && [ -f "$L/TD-004.md" ] && grep -qx '\*\*Blocked by:\*\* TD-004' "$NONE" || bad "fixture: no renumber (rc=$rc): $(said)"
sed -i 's/^\*\*Context:\*\* TD-001/**Context:** TD-004/' "$B/$TODAY-00000005.md"   # the item names it as it now is
led take-board; rc=$?
[ $rc -eq 0 ] && [ "$(ls "$L" | grep -c '^TD-')" = 3 ] && [ "$(grep -lx '\*\*Blocked by:\*\* decision (Sam)' "$L"/TD-*.md)" = "$L/TD-003.md" ] \
  && ok "after a renumber, take-board asks the second person once, on the part the move made" || bad "asked twice (rc=$rc): $(said) $(ls "$L")"
sed -i 's/^\*\*Blocked by:\*\* TD-004$/**Blocked by:** TD-4/' "$L/TD-002.md"; grep -qx '\*\*Blocked by:\*\* TD-4' "$L/TD-002.md" || bad "fixture: no id spelled by hand"
git -C "$W" add -A; git -C "$W" commit -qm move
# the default branch changes the entry's question meanwhile, so its part of the move is put back
git -C "$W" checkout -q main; sed -i 's/^\*\*Ask:\*\* Shall we ship it?/**Ask:** Shall we ship it now?/' "$L/TD-001.md"; push "$W"
git -C "$W" checkout -q move; git -C "$W" rebase -q -Xfind-renames=20% main >"$TMP/rebase" 2>&1 || bad "fixture: rebase: $(cat "$TMP/rebase")"
led take-board --put-back; rc=$?
[ $rc -eq 0 ] && [ -f "$L/TD-001.md" ] && [ ! -e "$L/TD-003.md" ] && [ ! -e "$L/TD-004.md" ] && [ -f "$B/$TODAY-00000005.md" ] \
  && grep -qx '\*\*Blocked by:\*\* TD-001' "$NONE" && ! grep -rqE "TD-0*4\b" "$L" && ok "--put-back gives the renumbered entry its old number, wherever the new one was written" \
  || bad "put-back after a renumber (rc=$rc): $(said) $(ls "$L") $(grep -rnE 'TD-0*4' "$L")"

# --- 4) TD-509: what a move keeps of an item, and what it says of one it leaves (ledgerboard v4.3)
mk k 2; W="$TMP/k"; L="$W/docs/ledger"; B="$W/docs/user_attention"; mkdir -p "$B"
printf '# Board\n\nLedgerboard: 3\nPeople: Robin\n' > "$B/README.md"; entry k TD-001
PYTHONPATH="$S" python3 -c 'import ledgerboard as LB; print(LB.board_stub("Board", "user_attention"), end="")' > "$W/docs/user_attention.md"
item 6 --kind act --text "Turn the key." --due "$DUE" --context TD-001
sed -i 's/^\*\*Kind:\*\* act$/&\n**Lifts:** keep \\| drop/' "$B/$TODAY-00000006.md"; grep -qF 'Lifts:** keep \| drop' "$B/$TODAY-00000006.md" || bad "fixture: no Lifts"
item 7 --kind act --text "Turn theirs." --due "$DUE" --context "other#TD-009"
(cd "$W" && python3 "$S/ledger.py" fmt >/dev/null); push "$W"; git -C "$W" checkout -qb move
led migrate-body --moved-from; sed -i 's/^Ledgerboard: 2/Ledgerboard: 4/' "$L/README.md"; led migrate-body || bad "fixture: migrate-body: $(said)"
led take-board --person Robin; rc=$?
grep -rqF "The board item's Lifts: keep \| drop" "$L" && ok "take-board keeps a label that holds a bar as one label" || bad "kept Lifts (rc=$rc): $(said) $(cat "$L"/TD-*.md)"
[ $rc -eq 1 ] && grep -q "$TODAY-00000007: left on the board.*file it in that repo's ledger" "$TMP/err" && ! grep -q "ao td" "$TMP/err" \
  && ok "take-board says to file another repo's item in that repo's ledger, and names no other tool's command" || bad "another repo's (rc=$rc): $(said)"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
