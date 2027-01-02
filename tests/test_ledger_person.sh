#!/usr/bin/env bash
# TD-394: what needs the person, written on its ledger entry (files/scripts/ledger_person.py and what ledger.py, lift.py,
# board_edit.py and person_text.py do beside it), over a scratch repo whose ledger declares `Ledgerboard: 4`: ask, step,
# answer, applied, found, new's twins, set --due, archive, and each command that no longer writes a question or an answer
# by a road of its own. Each write is held against ledgerboard's own writer and the ledger check. A repo that has not moved,
# and the move itself, are tests/test_ledger_repo_move.sh's. What was done after a last step, and the parts a write drops, are TD-548.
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
cat > "$TMP/bin/ao" <<'SHIM'
#!/bin/sh
[ "$1 $2" = "status --json" ] || exit 2
case "$AO_MODE" in
  person) echo '[{"id":"s-me","by_person":true,"unattended":false,"seat":null,"controllers":[]}]' ;;
  *) echo '[{"id":"s-me","by_person":false,"unattended":true,"seat":null,"controllers":["mgr"]}]' ;;
esac
SHIM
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
W="$TMP/m"; L="$W/docs/ledger"
led() { (cd "$W" && python3 "$S/ledger.py" "$@" >"$TMP/out" 2>"$TMP/err"); }
reset() { git -C "$W" reset -q --hard origin/main; git -C "$W" clean -fdq; }
same() { [ -z "$(git -C "$W" status --porcelain)" ]; }
checks() { (cd "$W" && python3 "$S/ledger.py" --check --since origin/main >"$TMP/chk" 2>&1); }
said() { cat "$TMP/out" "$TMP/err"; }
log() { grep -qxF -- "- $TODAY: $2" "$1"; }
# refuses <what> <code> <text in stderr> <command…>: that exit, those words, nothing written
refuses() {
  local what=$1 code=$2 text=$3; shift 3
  led "$@"; local rc=$?
  [ $rc -eq "$code" ] && same && grep -qF -- "$text" "$TMP/err" && ! grep -q Traceback "$TMP/err" && ok "$what" || bad "$what (rc=$rc): $(said)"
  reset
}
# as_lb <what> <command…>: the tree the last command left is what ledgerboard's own writer makes, and the check passes
as_lb() {
  local what=$1; shift
  rm -rf "$TMP/got"; cp -r "$W/docs" "$TMP/got"; checks; local chk=$?
  reset
  (cd "$W" && PYTHONPATH="$S" python3 -m ledgerboard.ledger "$@" >/dev/null 2>"$TMP/lb")
  if [ $chk -eq 0 ] && ! same && diff -r "$W/docs" "$TMP/got" >"$TMP/diff"; then ok "$what: ledgerboard's own bytes, and the check passes"
  else bad "$what: chk=$chk $(cat "$TMP/chk" "$TMP/lb" "$TMP/diff")"; fi
  reset
}

mk m 4 "People: Robin\nLive ref: acme/app@promote/live\n"
D='**Blocked by:** decision (Robin)'; ST='**Blocked by:** step (Robin)'
Q='**Ask:** Shall we ship it?\n\n**Lifts:** Yes\n\n**Answers:** Yes — I will say so and a session ships it | No — a session stops'
ANSWERED="**Log:**\n- $AGO: gate added: decision (Robin)\n- $TODAY: answered: decision (Robin) — by Robin; answer \"No\""
NOTCLEAR="**Log:**\n- $AGO: gate added: decision (Robin)\n- $TODAY: answered: decision (Robin) — by Robin; answer \"Not clear\""
entry m TD-001
entry m TD-002 "$D" "$Q"
entry m TD-003 "$ST" "**Step:** Turn the key."
entry m TD-004 "$ST" "**Last step:** Turn the other key."
entry m TD-005 "$ST" "**Last step:** Look at the page.\n\n**Lifts:** Works\n\n**Answers:** Works | Not right: <what>"
entry m TD-006 "$D" "$Q\n\n$ANSWERED"
entry m TD-007 "$D" "$Q\n\n$NOTCLEAR"
entry m TD-010 "$D" "${Q}\n\n$ANSWERED"; sed -i 's/^\*\*Lifts:/**Covers:** TD-011, TD-012\n\n&/' "$L/TD-010.md"
entry m TD-011 "$D\n**Part of:** TD-010"
entry m TD-012 "$D\n**Part of:** TD-010"
entry m TD-013 "**Kind:** live-check\n**Blocked by:** TD-001"
entry m TD-014 "**Blocked by:** TD-004"
entry m TD-015 "$ST" "**Step:** Turn the key.\n\n**Log:**\n- $AGO: gate added: step (Robin)\n- $TODAY: answered: step (Robin) — by Robin; answer \"have a session do it\""
entry m TD-020 "$D" "${Q}"; sed -i 's/^\*\*Lifts:/**Covers:** TD-021\n\n&/' "$L/TD-020.md"
entry m TD-021 "$D\n**Part of:** TD-020"
(cd "$W" && python3 "$S/ledger.py" fmt >"$TMP/err" 2>&1) || bad "fixture: $(cat "$TMP/err")"
push "$W"
(cd "$W" && python3 "$S/ledger.py" --check >"$TMP/err" 2>&1) && ok "the fixture ledger has no error" || bad "fixture: $(cat "$TMP/err")"
ask_file() { printf '%b' "${1:-$Q}\n" > "$TMP/q"; }
ask_file

# --- 1) ask and step
led ask TD-001 --file "$TMP/q" --due "$DUE" --scope wording; rc=$?
[ $rc -eq 0 ] && log "$L/TD-001.md" "gate added: decision (Robin)" && grep -qx "\*\*Due:\*\* $DUE" "$L/TD-001.md" \
  && grep -qx '\*\*Scope:\*\* wording' "$L/TD-001.md" && [ "$(cat "$TMP/out")" = "$L/TD-001.md" ] \
  && ok "ask writes the gate, the question, its day and its scope, and prints the path" || bad "ask (rc=$rc): $(said)"
as_lb "ask" ask TD-001 --file "$TMP/q" --due "$DUE" --scope wording
printf '**Ask:** Shall we ship it now?\n\n**Lifts:** Yes\n\n**Answers:** Yes — I will say so | No — a session stops\n' > "$TMP/q2"
led ask TD-002 --file "$TMP/q2"; rc=$?
[ $rc -eq 0 ] && log "$L/TD-002.md" "asked again: decision (Robin)" && ! grep -q "Shall we ship it?" "$L/TD-002.md" \
  && ok "asked again, the earlier question is replaced whole" || bad "ask again (rc=$rc): $(said)"
as_lb "ask again" ask TD-002 --file "$TMP/q2"
led step TD-001 --step "Turn the key." --doer "team ops" --due "$DUE"; rc=$?
[ $rc -eq 0 ] && grep -qx '\*\*Step:\*\* Turn the key\.' "$L/TD-001.md" && grep -qx '\*\*Doer:\*\* team ops' "$L/TD-001.md" \
  && ! grep -q "waits on it" "$TMP/err" && ok "step writes the gate, the step and who else could do it" || bad "step (rc=$rc): $(said)"
as_lb "step" step TD-001 --step "Turn the key." --doer "team ops" --due "$DUE"
printf 'See the page.\n' > "$TMP/ctx"
led step TD-021 --last-step "Look at it." >/dev/null; led step TD-001 --last-step "Look at the page." --look --context "$TMP/ctx"; rc=$?
[ $rc -eq 0 ] && grep -qxF '**Answers:** Works | Not right: <what>' "$L/TD-001.md" && grep -qx '\*\*Context:\*\* See the page\.' "$L/TD-001.md" \
  && grep -q "open entries wait on it: TD-013" "$TMP/err" && ok "a last step that is a look: the fixed pair, and what waits on the entry is printed" || bad "last step (rc=$rc): $(said)"
as_lb "step --last-step --look" step TD-001 --last-step "Look at the page." --look --context "$TMP/ctx"
entry m TD-030 "**Part of:** TD-031"; entry m TD-031; entry m TD-032 "**Blocked by:** TD-031"
led step TD-030 --last-step "Turn the key."; rc=$?
[ $rc -eq 0 ] && grep -q "it is Part of: TD-031; open entries wait on that one: TD-032" "$TMP/err" \
  && ok "a last step names the entry's parent and what waits on that" || bad "parent (rc=$rc): $(said)"
reset
# a write over an earlier one names each part that went (TD-548); no command writes a step's Recommended or Caveats, so the fixture does
GONE="is written whole, and this call did not give what stood there"
entry m TD-033 "$ST\n**Due:** $DUE\n**Doer:** team ops" "**Step:** Turn the key.\n\n**Context:** The red one.\n\n**Recommended:** Today.\n\n**Caveats:** It sticks."
entry m TD-034 "$D\n**Due:** $DUE\n**Scope:** wording" "$Q\n\n**Context:** The red one.\n\n**Recommended:** Yes.\n\n**Caveats:** It is new."
(cd "$W" && python3 "$S/ledger.py" fmt TD-033 TD-034 >"$TMP/err" 2>&1) || bad "fixture: $(cat "$TMP/err")"; push "$W"
led step TD-033 --last-step "Turn the blue key."; rc=$?
[ $rc -eq 0 ] && grep -qF "TD-033's step $GONE: Context (--context), Recommended (its words in --context), Caveats (its words in --context), Due (--due), Doer (--doer) are gone. Where one still holds, write the step again with the option beside it" "$TMP/err" \
  && ! grep -q "Context\|Recommended\|Caveats\|Due\|Doer" "$L/TD-033.md" && ok "step over a step names each part it dropped" || bad "step drops (rc=$rc): $(said)"
reset
led step TD-033 --step "Turn the blue key." --context "$TMP/ctx" --due "$DUE"; rc=$?
[ $rc -eq 0 ] && grep -qF "$GONE: Recommended (its words in --context), Caveats (its words in --context), Doer (--doer) are gone." "$TMP/err" && ok "  ... and not one that was given" || bad "step gives some (rc=$rc): $(said)"
reset
led ask TD-034 --file "$TMP/q"; rc=$?
[ $rc -eq 0 ] && grep -qF "TD-034's ask $GONE: Context (--file), Recommended (--file), Caveats (--file), Due (--due), Scope (--scope) are gone." "$TMP/err" \
  && ok "ask over a question does the same" || bad "ask drops (rc=$rc): $(said)"
reset
printf '**Ask:** Shall we ship it?\n' > "$TMP/qbare"; led ask TD-034 --file "$TMP/qbare" --due "$DUE" --scope wording; rc=$?
[ $rc -eq 0 ] && grep "$GONE" "$TMP/err" | grep -qF "Lifts (--file), Answers (--file)" && ok "  ... its Lifts and Answers too" || bad "ask drops answers (rc=$rc): $(said)"
reset
led step TD-005 --last-step "Look at the page."; rc=$?
[ $rc -eq 0 ] && grep -qF "$GONE: Lifts (--look), Answers (--look) are gone." "$TMP/err" && ok "a look written again as a plain step names --look" || bad "look drops (rc=$rc): $(said)"
reset
led step TD-006 --step "Turn the key." --session s-1; rc=$?
[ $rc -eq 0 ] && grep -q "$GONE: Lifts, Answers are gone\.$" "$TMP/err" && ok "  ... and a step in an answered question's place offers no option it has not" || bad "question drops (rc=$rc): $(said)"
reset
led step TD-010 --step "Turn the key." --session s-1; rc=$?
[ $rc -eq 0 ] && grep -q "no longer holds TD-011, TD-012" "$TMP/err" && grep "$GONE" "$TMP/err" | grep -qv "Covers" && ok "a Covers whose parts the write lets go is said once" || bad "covers released (rc=$rc): $(said)"
reset
entry m TD-035 "$D" "$Q\n\n**Covers:** TD-013\n\n$ANSWERED"; push "$W"; led step TD-035 --step "Turn the key." --session s-1; rc=$?
[ $rc -eq 0 ] && grep "$GONE" "$TMP/err" | grep -q "Covers" && ok "  ... and one that let nothing go is named" || bad "covers dead (rc=$rc): $(said)"
reset; git -C "$W" rm -q docs/ledger/TD-035.md; push "$W"
printf '%b\n\n**Context:** Blue.\n\n**Recommended:** Yes.\n\n**Caveats:** None.\n' "$Q" > "$TMP/qfull"
for c in "step TD-003 --last-step Turn.it." "step TD-001 --step Turn.it." "ask TD-034 --file $TMP/qfull --due $DUE --scope wording" "ask TD-020 --file $TMP/q"; do
  # shellcheck disable=SC2086  # the words are split on purpose
  led $c; rc=$?
  [ $rc -eq 0 ] && ! grep -q "$GONE" "$TMP/err" && ok "${c%% --*} names none where none was dropped" || bad "$c (rc=$rc): $(said)"
  reset
done
git -C "$W" rm -q docs/ledger/TD-033.md docs/ledger/TD-034.md; push "$W"
refuses "a question beside a step with no answer is refused, naming the gate" 1 "step (Robin)" ask TD-003 --file "$TMP/q"
refuses "a step beside a question with no answer is refused" 1 "decision (Robin)" step TD-002 --step "Turn the key." --session s
refuses "a person the ledger's People: does not list is refused" 1 "Kim" ask TD-001 --file "$TMP/q" --person Kim
printf '**Ask:** Shall we ship `x.py`? It is ready.\n' > "$TMP/bad"
refuses "a question that is not one plain sentence is refused" 1 "the Ask" ask TD-001 --file "$TMP/bad"
printf '**Ask:** Shall we ship it?\n\n**Lifts:** Yes\n\n**Answers:** Yes — it ships | No — it stops\n' > "$TMP/bad"
refuses "an answer that says nobody who acts is refused" 1 "names nobody who acts" ask TD-001 --file "$TMP/bad"
printf '**Ask:** Shall we ship it?\n\n**Lifts:** Yes\n\n**Answers:** Yes — Robin ships it | No — Robin stops it\n' > "$TMP/named"
led ask TD-001 --file "$TMP/named"; rc=$?
[ $rc -eq 0 ] && ok "a name from the ledger's People: is somebody who acts" || bad "People: names (rc=$rc): $(said)"
reset
refuses "a step that is not one plain sentence is refused" 1 "the step" step TD-001 --step 'Run `x.py`. Then stop.'
printf 'It is ready. Run `x.py --go` at abc1234.\n' > "$TMP/badctx"
warns() { local what=$1 text=$2; shift 2; led "$@"; [ $? -eq 0 ] && grep -qF "warning — $text: rule 4" "$TMP/err" && ok "$what" || bad "$what: $(said)"; reset; }
warns "a step's context is held to the rules for text a person reads" "the step's context" step TD-001 --step "Turn the key." --context "$TMP/badctx"
for s in Recommended Caveats; do printf '**Ask:** Shall we ship it?\n\n**%s:** %s\n\n**Lifts:** Yes\n\n**Answers:** Yes — I will say so | No — a session stops\n' "$s" "$(cat "$TMP/badctx")" > "$TMP/bad"
warns "a question's $s is too" "the Ask" ask TD-001 --file "$TMP/bad"; done
refuses "a covered part takes no question of its own, and the refusal names what covers it" 1 "TD-020" ask TD-021 --file "$TMP/q"

# --- 2) answer, and lift: the person's own
export SHIFTLEAD_SESSION=s-me AO_MODE=grinder
refuses "answer in an unattended session: refused, nothing written" 1 "own act" answer TD-002 Yes
refuses "answer --until in an unattended session: refused, nothing written" 1 "own act" answer TD-002 "Not yet" --until "$DUE"
refuses "the session is judged before the ledger is read" 1 "own act" answer TD-002 Yes --ledger "$TMP/nowhere"
(cd "$W" && python3 "$DC/launcher/words.py" lift TD-002 --answer Yes >"$TMP/out" 2>"$TMP/err"); rc=$?
[ $rc -eq 1 ] && same && grep -q '§2\.4\.7' "$TMP/err" && ok "lift in an unattended session: refused, nothing written" || bad "lift grinder (rc=$rc): $(said)"
export AO_MODE=person
led answer TD-002 Yes; rc=$?
[ $rc -eq 0 ] && log "$L/TD-002.md" 'gate lifted: decision (Robin) — by Robin; answer "Yes"' && ! grep -q "Blocked by" "$L/TD-002.md" \
  && grep -q "this lets go: TD-002" "$TMP/err" && ok "the person's own session answers: the gate comes off, and the entry it lets go is named" || bad "answer (rc=$rc): $(said)"
as_lb "answer" answer TD-002 Yes --by Robin
(cd "$W" && python3 "$DC/launcher/words.py" lift TD-002 --answer Yes >"$TMP/out" 2>"$TMP/err"); rc=$?
[ $rc -eq 0 ] && ok "lift, in the person's own session, is taken" || bad "lift person (rc=$rc): $(said)"
as_lb "lift" answer TD-002 Yes --by Robin
led answer TD-002 "Not yet" --until "$DUE"; rc=$?
[ $rc -eq 0 ] && grep -qx "\*\*Asks again:\*\* $DUE" "$L/TD-002.md" && ok "Not yet, with a day: asked again on it" || bad "not yet (rc=$rc): $(said)"
as_lb "answer --until" answer TD-002 "Not yet" --until "$DUE" --by Robin
led answer TD-002 No; rc=$?
[ $rc -eq 0 ] && log "$L/TD-002.md" 'answered: decision (Robin) — by Robin; answer "No"' && grep -qx '\*\*Blocked by:\*\* decision (Robin)' "$L/TD-002.md" \
  && ok "an answer that does not lift stands on the gate, for a session" || bad "answered (rc=$rc): $(said)"
as_lb "answer that does not lift" answer TD-002 No --by Robin
refuses "--until with any other answer is refused" 1 "only a Not yet" answer TD-002 Yes --until "$DUE"
led answer TD-004 Done; rc=$?
[ $rc -eq 0 ] && [ -f "$L/archive/TD-004.md" ] && [ ! -e "$L/TD-004.md" ] && grep -q "this lets go: TD-014" "$TMP/err" \
  && [ "$(git -C "$W" diff --cached --no-renames --name-status | tr '\t\n' '  ')" = "D docs/ledger/TD-004.md A docs/ledger/archive/TD-004.md " ] && ok "Done on a last step archives the entry, staged as a move, and names what it lets go" || bad "done (rc=$rc): $(said)"
as_lb "answer on a last step" answer TD-004 Done --by Robin
led answer TD-020 Yes; rc=$?
[ $rc -eq 0 ] && ! grep -q "Blocked by" "$L/TD-021.md" && ok "an answer that lifts takes the covered part's gate off too" || bad "covered (rc=$rc): $(said)"
reset
unset SHIFTLEAD_SESSION AO_MODE
led answer TD-003 Done; rc=$?
[ $rc -eq 0 ] && [ -f "$L/TD-003.md" ] && ! grep -q "Blocked by" "$L/TD-003.md" && ok "a person's terminal answers; a plain step leaves the entry open" || bad "terminal (rc=$rc): $(said)"
reset

# --- 3) found and applied
led found TD-003 --why "turned, read on the panel" --session s-1; rc=$?
[ $rc -eq 0 ] && log "$L/TD-003.md" "gate found done: step (Robin) — by s-1; turned, read on the panel" && grep -q "this lets go: TD-003" "$TMP/err" \
  && ok "found ends a plain step, and names what it lets go" || bad "found (rc=$rc): $(said)"
as_lb "found" found TD-003 --why "turned, read on the panel" --session s-1
led found TD-004 --why "turned, read on the panel" --session s-1; rc=$?
[ $rc -eq 0 ] && [ -f "$L/archive/TD-004.md" ] && grep -q "this lets go: TD-014" "$TMP/err" && ok "found ends a last step, and archives the entry" || bad "found last (rc=$rc): $(said)"
as_lb "found on a last step" found TD-004 --why "turned, read on the panel" --session s-1
refuses "found is refused on a decision" 1 "is a question" found TD-002 --why x --session s-1
refuses "found is refused on a look" 1 "is a look" found TD-005 --why x --session s-1
refuses "found is refused on a step another answer stands on" 1 "an answer stands" found TD-015 --why x --session s-1
# What was done on an entry a last step archives (TD-548): found writes it, and both name the road where it is missing
printf 'The key is turned.\n\nNot done: the other lock.\n' > "$TMP/done.md"
done_in() {  # <file>: the section once, whole, and its Log line
  [ "$(grep -c '^\*\*What was done:' "$1")" = 1 ] && grep -qxF '**What was done:** The key is turned.' "$1" \
    && grep -qxF 'Not done: the other lock.' "$1" && log "$1" "what was done written"; }
NODONE='is archived with no \*What was done\* section'
led found TD-004 --why "turned" --session s-1 --what-was-done "$TMP/done.md"; rc=$?
[ $rc -eq 0 ] && [ ! -e "$L/TD-004.md" ] && done_in "$L/archive/TD-004.md" && log "$L/archive/TD-004.md" "gate found done: step (Robin) — by s-1; turned" \
  && ! grep -q "$NODONE" "$TMP/err" && checks && ok "found --what-was-done writes the section and its Log line with the archive" || bad "found done (rc=$rc): $(said; cat "$TMP/chk")"
reset
led found TD-004 --why "turned" --session s-1 --what-was-done - < "$TMP/done.md"; rc=$?
[ $rc -eq 0 ] && done_in "$L/archive/TD-004.md" && ok "  ... and reads it from standard input" || bad "found done stdin (rc=$rc): $(said)"
reset
refuses "found --what-was-done on a step that is not the last is refused" 1 "TD-003 stays open" found TD-003 --why x --session s-1 --what-was-done "$TMP/done.md"
entry m TD-041 "**Part of:** TD-004"; push "$W"
refuses "  ... and on a last step with a part still open" 1 "TD-004 stays open" found TD-004 --why x --session s-1 --what-was-done "$TMP/done.md"
git -C "$W" rm -q docs/ledger/TD-041.md; push "$W"
: > "$TMP/none"
refuses "  ... and with no words" 2 "--what-was-done is empty" found TD-004 --why x --session s-1 --what-was-done "$TMP/none"
refuses "applied takes no such option" 2 "unrecognized arguments" applied TD-006 --why x --session s-1 --what-was-done "$TMP/done.md"
# <what> <whose words> <command…>: it archives TD-004, says what is missing, and the two commands it prints, run as they stand, add it
road() {
  local what=$1 whose=$2 cmds; shift 2
  led "$@"; local rc=$?
  cmds=$(grep "$NODONE" "$TMP/err" | grep -o '`ledger.py [^`]*`' | tr -d '`')
  [ $rc -eq 0 ] && [ -f "$L/archive/TD-004.md" ] && grep "$NODONE" "$TMP/err" | grep -q "§2.8.*$whose" && [ "$(wc -l <<< "$cmds")" -eq 2 ] \
    && ok "$what archives an entry with no What was done, and says so" || bad "$what (rc=$rc): $(said)"
  push "$W"   # as after its pull request has merged
  (cd "$W" && FILE="$TMP/done.md" && while read -r c; do c=${c/ FILE/ \"\$FILE\"}; eval "python3 \"\$S/\"$c" || exit 1; done <<< "$cmds") >"$TMP/out" 2>"$TMP/err"; rc=$?
  [ $rc -eq 0 ] && [ ! -e "$L/TD-004.md" ] && done_in "$L/archive/TD-004.md" && log "$L/archive/TD-004.md" "reopened — to add what was done" && checks \
    && ok "  ... and the commands it names, run as printed, leave the entry archived with it" || bad "$what road (rc=$rc): $(said; cat "$TMP/chk")"
  git -C "$W" reset -q --hard "$START"; git -C "$W" push -qf origin HEAD:main; git -C "$W" fetch -q
}
START=$(git -C "$W" rev-parse HEAD)
road "found on a last step" "this same pull request" found TD-004 --why "turned" --session s-1
road "  with --ledger, found" "this same pull request" found TD-004 --why "turned" --session s-1 --ledger "$L"
led found TD-004 --why "turned" --session s-1 --ledger "$L"
[ "$(grep "$NODONE" "$TMP/err" | grep -oF -- " --ledger $L\`" | wc -l)" -eq 2 ] && ok "  ... and both commands carry the --ledger that was given" || bad "road ledger: $(said)"
reset
road "answer on a last step" "never in this answer's" answer TD-004 Done
led answer TD-004 Done
(cd "$W" && PYTHONPATH="$S" python3 - "$START" <<'PY') >"$TMP/out" 2>&1 && ok "an answer's pull request still passes with no review" || bad "answer verdict: $(cat "$TMP/out")"
import subprocess, sys
from pathlib import Path
import ledgerboard as LB
from ledgerboard import ledger as LBL
git = lambda *a: subprocess.run(["git", *a], check=True, capture_output=True, text=True).stdout
was = {p: git("show", f"{sys.argv[1]}:{p}") for p in git("ls-tree", "-r", "--name-only", sys.argv[1]).split()}
now = {str(p): p.read_text() for p in Path("docs").rglob("*") if p.is_file()}
got = LBL.person_pr_verdict(was, now, LB.person_subject("tool", "answer", ["TD-004"]))
print(got)
sys.exit(not got["carve_out"])
PY
reset
sed -i 's/^\*\*Last step:/**What was done:** Words it held.\n\n&/' "$L/TD-004.md"; push "$W"
for c in "found TD-004 --why turned --session s-1" "answer TD-004 Done"; do
  # shellcheck disable=SC2086  # the words are split on purpose
  led $c; rc=$?
  [ $rc -eq 0 ] && grep -qxF '**What was done:** Words it held.' "$L/archive/TD-004.md" && ! grep -q "$NODONE" "$TMP/err" \
    && ok "${c%% *} says nothing of it where the entry holds one" || bad "held ${c%% *} (rc=$rc): $(said)"
  reset
done
git -C "$W" reset -q --hard "$START"; git -C "$W" push -qf origin HEAD:main; git -C "$W" fetch -q
led answer TD-003 Done; rc=$?
[ $rc -eq 0 ] && ! grep -q "$NODONE" "$TMP/err" && ok "nor does answer where the entry stays open" || bad "answer open (rc=$rc): $(said)"
reset
helps() { led "$1" --help; tr -s ' \n' ' ' < "$TMP/out" | grep -qF -- "$2" && ok "$1 --help says it" || bad "$1 --help: $(said)"; }
helps found "written with --what-was-done; where it holds none this says so and names the commands that add it"
helps answer "holds no What was done (cadence.md §2.8) it says so and names the commands that add it"
helps step "an earlier step replaced whole: its Context, Recommended, Caveats, Due and Doer go where this call does not give them, and each that went is named"
refuses "found needs a session to record" 2 "--session" found TD-003 --why x
(cd "$W" && AGENT_NAME=agent-1 python3 "$S/ledger.py" applied TD-006 --why "stopped it" >"$TMP/out" 2>"$TMP/err"); rc=$?
[ $rc -eq 0 ] && log "$L/TD-006.md" "gate applied: decision (Robin) — by agent-1; stopped it" && ok "applied takes off an answered gate, by the environment's session" || bad "applied (rc=$rc): $(said)"
as_lb "applied" applied TD-006 --why "stopped it" --session agent-1
(cd "$W" && AGENT_NAME=agent-1 SHIFTLEAD_SESSION=s-2 python3 "$S/ledger.py" applied TD-006 --why "stopped it" >"$TMP/out" 2>"$TMP/err")
log "$L/TD-006.md" "gate applied: decision (Robin) — by s-2; stopped it" && ok "\$SHIFTLEAD_SESSION goes before \$AGENT_NAME" || bad "session: $(said)"
reset
# an answer the default branch does not hold is ended all the same, with a warning (TD-513): TD-002's and TD-020's are new here
NEW="is not on origin/main as last fetched"
answer_here() { (cd "$W" && PYTHONPATH="$S" python3 -m ledgerboard.ledger answer "$1" "$2" --by Robin >/dev/null 2>"$TMP/lb") || bad "answer $1: $(cat "$TMP/lb")"; }
answer_here TD-002 No; led applied TD-002 --why "stopped it" --session s-1; rc=$?
[ $rc -eq 0 ] && log "$L/TD-002.md" "gate applied: decision (Robin) — by s-1; stopped it" && grep -q "answer on TD-002 $NEW.*a pull request of its own" "$TMP/err" \
  && ok "applied writes and warns where the answer is not on the default branch" || bad "applied unlanded (rc=$rc): $(said)"
reset; answer_here TD-020 No; led applied TD-020 --why "stopped them" --session s-1; rc=$?
[ $rc -eq 0 ] && [ "$(grep -c "$NEW" "$TMP/err")" = 1 ] && ok "  ... once, where the question covers a part" || bad "applied unlanded cover (rc=$rc): $(said)"
reset; answer_here TD-007 No; led applied TD-007 --why "stopped it" --session s-1; rc=$?
[ $rc -eq 0 ] && grep -q "$NEW" "$TMP/err" && ok "  ... and where the default branch has Not clear" || bad "applied over Not clear (rc=$rc): $(said)"
reset; led applied TD-006 --why "stopped it" --session s-1; rc=$?
[ $rc -eq 0 ] && ! grep -q "$NEW" "$TMP/err" && ok "applied does not warn where the default branch holds the answer" || bad "applied landed (rc=$rc): $(said)"
reset; entry m TD-050 "$D" "$Q\n\n$ANSWERED"; led applied TD-050 --why "stopped it" --session s-1; rc=$?
[ $rc -eq 0 ] && log "$L/TD-050.md" "gate applied: decision (Robin) — by s-1; stopped it" && ! grep -q "$NEW\|Traceback" "$TMP/err" && ok "nor on an entry filed here" || bad "applied new entry (rc=$rc): $(said)"
reset; answer_here TD-002 No; led step TD-002 --step "Turn the key." --session s-1; rc=$?
[ $rc -eq 0 ] && grep -q "$NEW" "$TMP/err" && ok "a step in the answered question's place warns too" || bad "step unlanded (rc=$rc): $(said)"
reset; answer_here TD-002 No; led ask TD-002 --file "$TMP/q" --session s-1; rc=$?
[ $rc -eq 0 ] && ! grep -q "$NEW" "$TMP/err" && ok "  ... and the question asked again, whose gate stays, does not" || bad "ask again unlanded (rc=$rc): $(said)"
reset; led ask TD-001 --file "$TMP/q"; answer_here TD-001 No; led applied TD-001 --why "stopped it" --session s-1; rc=$?
[ $rc -eq 0 ] && ! grep -q "$NEW" "$TMP/err" && ok "nor where the question is new here too, which the merge check passes" || bad "applied new question (rc=$rc): $(said)"
reset
refuses "applied is refused where no answer stands" 1 "no answer stands" applied TD-002 --why x --session s-1
refuses "applied is refused where Not clear does" 1 "answers nothing" applied TD-007 --why x --session s-1
led applied TD-010 --why "stopped them" --session s-1; rc=$?
[ $rc -eq 0 ] && grep -q "covered by TD-010; stopped them" "$L/TD-011.md" && ! grep -q "Blocked by" "$L/TD-011.md" "$L/TD-012.md" \
  && grep -q "no longer holds TD-011, TD-012" "$TMP/err" && ok "applied takes the covered parts' gates off, and names them" || bad "applied covers (rc=$rc): $(said)"
as_lb "applied over covered parts" applied TD-010 --why "stopped them" --session s-1
led ask TD-010 --file "$TMP/q" --release TD-012 --session s-1; rc=$?
[ $rc -eq 0 ] && grep -q "Blocked by" "$L/TD-011.md" && ! grep -q "Blocked by" "$L/TD-012.md" && grep -q "no longer holds TD-012" "$TMP/err" \
  && ok "ask --release lets one part go after an answer" || bad "release (rc=$rc): $(said)"
as_lb "ask --release" ask TD-010 --file "$TMP/q" --release TD-012 --session s-1
refuses "--release is refused where no answer stands" 1 "no answer" ask TD-020 --file "$TMP/q" --release TD-021 --session s-1

# --- 4) new, with its question, its step, or no number
printf 'It is needed.\n' > "$TMP/why"; printf 'Do it.\n' > "$TMP/fix"; printf 'It is done.\n' > "$TMP/dw"
new() { led new --title "A key is to be turned" --why "$TMP/why" "$@"; }
new --last-step "Turn the key." --due "$DUE"; rc=$?; f=$(cat "$TMP/out")
[ $rc -eq 0 ] && grep -qx '\*\*Priority:\*\* Medium' "$f" && grep -qx '\*\*Type:\*\* debt' "$f" && grep -qx '\*\*Blocked by:\*\* step (Robin)' "$f" \
  && grep -q '^\*\*Id take:\*\* ' "$f" && checks && ok "new --last-step needs a title, a why and the step alone" || bad "new last step (rc=$rc): $(said) $(cat "$TMP/chk")"
reset
new --last-step "Look at the page." --look; rc=$?
[ $rc -eq 0 ] && grep -qxF '**Answers:** Works | Not right: <what>' "$(cat "$TMP/out")" && ok "new --last-step --look files a look" || bad "new look (rc=$rc): $(said)"
reset
new --priority Low --step "Turn the key." --fix "$TMP/fix" --done-when "$TMP/dw" --context "$TMP/ctx"; rc=$?; f=$(cat "$TMP/out")
[ $rc -eq 0 ] && grep -qx '\*\*Step:\*\* Turn the key\.' "$f" && grep -q '^\*\*Context:\*\* See the page' "$f" && checks && ok "new --step files a step with work after it" || bad "new step (rc=$rc): $(said)"
reset
new --priority Low --question "$TMP/q" --fix "$TMP/fix" --done-when "$TMP/dw" --scope wording --person robin; rc=$?; f=$(cat "$TMP/out")
[ $rc -eq 0 ] && grep -qx '\*\*Ask:\*\* Shall we ship it?' "$f" && grep -qx '\*\*Scope:\*\* wording' "$f" && checks && ok "new --question files the entry with its question" || bad "new question (rc=$rc): $(said)"
reset
before=$(git -C "$TMP/m.git" for-each-ref | sha256sum)
refuses "new --step with no Fix and Done when is refused" 1 "needs its Fix and its Done when" new --title "A key is to be turned" --why "$TMP/why" --priority Low --step "Turn the key."
refuses "new --question with a question that is no plain sentence is refused" 1 "the Ask" new --title "A key is to be turned" --why "$TMP/why" --priority Low --fix "$TMP/fix" --done-when "$TMP/dw" --question <(printf '**Ask:** Ship `x.py`? Now.\n')
[ "$before" = "$(git -C "$TMP/m.git" for-each-ref | sha256sum)" ] && ok "  ... and neither refusal took an id" || bad "a refusal took an id"
new --unnumbered --last-step "Turn the key."; rc=$?; f=$(cat "$TMP/out")
[ $rc -eq 0 ] && [[ "$f" =~ /unnumbered/$TODAY-[0-9a-f]{8}\.md$ ]] && head -1 "$f" | grep -qx '## A key is to be turned' && ! grep -q "Id take" "$f" && checks \
  && [ "$before" = "$(git -C "$TMP/m.git" for-each-ref | sha256sum)" ] && ok "new --unnumbered writes the entry whole with no number, and takes none" || bad "unnumbered (rc=$rc): $(said) $(cat "$TMP/chk")"
push "$W"; led note TD-001 "a word"; rc=$?
[ $rc -eq 0 ] && ok "a write beside an unnumbered file origin has goes through" || bad "beside unnumbered (rc=$rc): $(said)"
git -C "$W" rm -qr docs/ledger/unnumbered; git -C "$W" checkout -q -- . ; push "$W"

# --- 5) one writer for a question and one for an answer
refuses "new --ask is refused, naming --question" 1 "new --question FILE" new --title "A key" --why "$TMP/why" --priority Low --ask "$TMP/ctx" --blocked-by "decision (Robin)"
refuses "new --blocked-by with a gate alone is refused, naming the same" 1 "new --question FILE" new --title "A key" --why "$TMP/why" --priority Low --blocked-by "decision (Robin)"
for f in --ask --answers --lifts --context; do refuses "set $f is refused, naming ask" 1 "ledger.py ask TD-002 --file" set TD-002 $f "$TMP/ctx"; done
refuses "set --blocked-by that gains a decision is refused, naming ask" 1 "ledger.py ask TD-001 --file" set TD-001 --blocked-by "decision (Robin)"
refuses "set --blocked-by that gains a step is refused, naming step" 1 "ledger.py step TD-001" set TD-001 --blocked-by "step (Robin)"
refuses "set --blocked-by that drops a decision is refused, naming answer" 1 "ledger.py answer TD-002" set TD-002 --blocked-by ""
refuses "set --blocked-by that drops a step is refused, naming found" 1 "ledger.py found TD-003" set TD-003 --blocked-by ""
refuses "set --by is refused, naming answer" 1 "ledger.py answer TD-002" set TD-002 --blocked-by "" --by Robin --answer Yes
refuses "set --override is refused" 1 "no gate is overridden" set TD-002 --blocked-by "" --by Robin --override "it is late"
refuses "the reassign is refused" 1 "handed to another person" set TD-002 --blocked-by "decision (Sam)" --by Robin --why "Sam knows"
refuses "the gate's own fields are not --field's" 1 "ledger.py answer" set TD-002 --field "Asks again=$DUE"
refuses "nor is the scope" 1 "--scope" set TD-002 --field "Scope=wording"
for s in Ask Answers Lifts Context "Last step" "Ask:" $'Ask: :\n'; do refuses "edit --section $(printf %q "$s") is refused, naming the one writer" 1 "written whole" edit TD-002 --section "$s" --from "$TMP/ctx"; done
for f in Lifts Answers Context Recommended Caveats Covers Step "Last step"; do refuses "$f is no header field" 1 "is a section" set TD-002 --field "$f=x"; done
refuses "the refused override names a command that can be pasted" 1 '`ledger.py answer TD-002 "Lift the hold"`' set TD-002 --blocked-by "" --by Robin --override x
refuses "lift --gate with a decision names answer" 2 "by its person: ledger.py answer" lift TD-002 --gate "decision (Robin)" --by h
refuses "edit --remove of a part of a standing question is refused" 1 "without it" edit TD-002 --section Answers --remove
for s in Recommended Caveats Context Fix; do refuses "edit --remove of a $s a gated entry does not have says it has none" 1 "TD-003 has no section named '$s'" edit TD-003 --section $s --remove; done
refuses "edit --remove of a standing step is refused as part of what is asked" 1 "is part of what Robin is asked" edit TD-003 --section Step --remove
led set TD-002 --blocked-by "TD-001, decision (Robin)"; rc=$?
[ $rc -eq 0 ] && grep -qx '\*\*Blocked by:\*\* TD-001, decision (Robin)' "$L/TD-002.md" && ok "set still changes the other blockers beside a gate it keeps" || bad "set keeps (rc=$rc): $(said)"
reset
led edit TD-002 --section Fix --from "$TMP/fix"; rc=$?
[ $rc -eq 0 ] && ok "edit still writes any other section" || bad "edit Fix (rc=$rc): $(said)"
reset
led set TD-002 --due "$DUE"; rc=$?
[ $rc -eq 0 ] && grep -qx "\*\*Due:\*\* $DUE" "$L/TD-002.md" && led set TD-002 --due "" && ! grep -q "Due:" "$L/TD-002.md" && ok "set --due gives a question its day, and takes it off" || bad "due (rc=$rc): $(said)"
reset
refuses "set --due with no person's gate is refused" 1 "waits on no person" set TD-001 --due "$DUE"
refuses "set --due on a covered part is refused, naming what covers it" 1 "TD-020" set TD-021 --due "$DUE"
refuses "set --due takes a real day" 1 "YYYY-MM-DD" set TD-002 --due 2026-02-31

# --- 6) archive
for how in "" "--dropped" "--superseded-by TD-001"; do
  # shellcheck disable=SC2086  # the words are split on purpose
  refuses "archive ${how:-as resolved} over a gate with no answer is refused, saying what ends it" 1 "end the gate first" archive TD-002 --why x $how
done
refuses "archive over Not clear is refused" 1 "no answer of the person" archive TD-007 --why x
refuses "archive of a covered part is refused, naming what covers it" 1 "TD-020" archive TD-021 --why x
for t in TD-021 TD-010; do led archive $t --why x; rc=$?
[ $rc -eq 1 ] && same && ! grep -q "end the gate first\|Traceback" "$TMP/err" && ok "  ... and $t's refusal gives no advice that would be refused" || bad "advice $t (rc=$rc): $(said)"; reset; done
led archive TD-006 --why "stopped it"; rc=$?
[ $rc -eq 0 ] && ! grep -q "$NEW" "$TMP/err" && ok "archive over an answered gate is taken, with no warning where the default branch holds the answer" || bad "archive answered (rc=$rc): $(said)"
reset
answer_here TD-002 No; led archive TD-002 --why "stopped it"; rc=$?
[ $rc -eq 0 ] && [ -f "$L/archive/TD-002.md" ] && grep -q "answer on TD-002 $NEW.*a pull request of its own" "$TMP/err" \
  && ok "archive writes and warns where it does not" || bad "archive unlanded (rc=$rc): $(said)"
reset
led archive TD-001 --why "built"; rc=$?
[ $rc -eq 0 ] && grep -qx '\*\*Blocked by:\*\* event (live-td001)' "$L/TD-013.md" && grep -q 'file-contains acme/app@promote/live docs/ledger/TD-013.md' "$L/TD-013.md" \
  && grep -q "waits until the build is live: TD-013" "$TMP/err" && checks && ok "an archive gates the live check that waited, by the Live ref: line" || bad "live (rc=$rc): $(said)"
reset
sed -i '/^Live ref:/d' "$L/README.md"; led archive TD-001 --why "built"; rc=$?
[ $rc -eq 0 ] && grep -q "live checks let go: TD-013" "$TMP/err" && ok "with no Live ref: line the checks it lets go are printed" || bad "let go (rc=$rc): $(said)"
reset

entry m TD-040 "**Owner:** Robin"; (cd "$W" && python3 "$S/ledger.py" --check --json >"$TMP/out" 2>"$TMP/err")
! grep -qE '"kind": "(no-gate|no-ask)"' "$TMP/out" && ok "an Owner, or an Answers with a step, asks for no gate or Ask there" || bad "flags: $(said)"
reset
printf 'See [it](TD-004.md).\n' > "$W/docs/x.md"; sed -i 's/TD-004.md/ledger\/TD-004.md/' "$W/docs/x.md"; git -C "$W" add docs/x.md
led found TD-004 --why "turned" --session s-1; grep -q "a link to the moved file.*x.md" "$TMP/err" && ok "a link to a moved entry is named" || bad "link: $(said)"
git -C "$W" reset -q --hard; reset

# --- 7) the board takes notes alone
mkdir -p "$W/docs/user_attention"; printf '# Board\n\nLedgerboard: 3\n' > "$W/docs/user_attention/README.md"
PYTHONPATH="$S" python3 -c 'import ledgerboard as LB; print(LB.board_stub("Board", "user_attention"), end="")' > "$W/docs/user_attention.md"
badd() { (cd "$W" && python3 "$S/board_edit.py" add --board docs/user_attention.md --no-commit "$@" >"$TMP/out" 2>"$TMP/err"); }
for k in "--kind decide" "--kind act" "--kind watch" "--kind look" ""; do
  # shellcheck disable=SC2086  # the words are split on purpose
  badd $k --text "x"; rc=$?
  [ $rc -eq 1 ] && grep -q "ledger.py ask" "$TMP/err" && [ "$(wc -l < "$TMP/err")" -eq 1 ] && ok "board_edit.py add ${k:-with no kind} is refused in one line, naming ledger.py ask" || bad "board ${k:-none} (rc=$rc): $(said)"
done
badd --kind fyi --text "a note"; rc=$?
[ $rc -eq 0 ] && ok "a note is taken" || bad "fyi (rc=$rc): $(said)"
printf '## (n/a) — typo date.\n\n**Added:** %s\n**Due:** 2026-9-5\n' "$TODAY" > "$W/docs/user_attention/$TODAY-0000000a.md"
(cd "$W" && python3 "$S/nudge_user_attention.py" --report --board docs/user_attention.md >"$TMP/out" 2>"$TMP/err")
grep -q "unparseable due date.*ledger.py ask" "$TMP/out" && ok "the report sends an item with a bad date to the ledger" || bad "report: $(said)"
reset

# --- 8) a ledger that keeps its Ask in the header (ledgerboard v4.2): the question is free words
for v in 2 4; do
  mk "h$v" "$v" "People: Robin\nFields: Ask = text; Owner = grinder | person; Kind = build | live-check\n"; W="$TMP/h$v"; L="$W/docs/ledger"
  entry "h$v" TD-001 "**Owner:** grinder\n**Kind:** build"; push "$W"
  if [ "$v" = 4 ]; then led ask TD-001 --file "$TMP/q"; else led set TD-001 --blocked-by "decision (Robin)" --field "Ask=Shall we ship it?"; fi; rc=$?
  [ $rc -eq 0 ] && grep -qx '\*\*Ask:\*\* Shall we ship it?' "$L/TD-001.md" && checks && ok "at $v, a declared Ask takes any question, and the check passes" || bad "declared Ask at $v (rc=$rc): $(said; cat "$TMP/chk")"
done
W="$TMP/h2"; L="$W/docs/ledger"; reset; echo "It is wanted." > "$TMP/why"
led new --title "Ship the key" --why "$TMP/why" --priority Low --type debt --field "Owner=grinder" --field "Kind=build" --field "Blocked by=decision (Robin)" --field "Ask=Shall we ship it?"; rc=$?
[ $rc -eq 0 ] && grep -qx '\*\*Ask:\*\* Shall we ship it?' "$L/TD-002.md" && checks && ok "and so does new's" || bad "new with a declared Ask (rc=$rc): $(said; cat "$TMP/chk")"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
