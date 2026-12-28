#!/usr/bin/env bash
# TD-465: the board_edit.py commands that the cadence check's `board` and `gates` rows print run as printed, only their
# <placeholders> filled, and doing what the line says makes the row pass. Each case runs in both forms a command is
# printed in: scripts/ where the repo has the scripts, the launcher's word in a pinned repo.
# Offline: temp git repos; HOME/XDG_CONFIG_HOME are temp; dates derive from the run date (TD-24).
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
export TZ=UTC
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$DC/files/scripts"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR" "$TMP/launcher"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

# a stub launcher that runs this checkout's scripts
printf '#!/bin/sh\n[ "$1" = run ] || exit 2\nname=$2; shift 2\nexec "%s/$name" "$@"\n' "$S" > "$TMP/launcher/agent-cadence"
chmod +x "$TMP/launcher/agent-cadence"
export PATH="$TMP/launcher:$PATH"
P=$(date -d "3 days ago" +%F); F=$(date -d "9 days" +%F); T=$(date +%F)
B=docs/user_attention; ID="$P-0000000a"; NEW="$P-0000000b"; ARC="$B/archive/${T:0:7}"

mkrepo() {  # a v3 board with one open decide, on main; a topic branch checked out
  R=$(mktemp -d "$TMP/r.XXXXXX"); git init -q -b main "$R"; mkdir -p "$R/$B"
  printf '# board\n\nLedgerboard: 3\n\nPeople: Pat\n' > "$R/$B/README.md"
  item "$ID" "TD-1"
  [ "$FORM" = scripts/ ] && ln -s "$S" "$R/scripts"
  commit base; git -C "$R" update-ref refs/remotes/origin/main HEAD; git -C "$R" switch -q -c topic
}
item() {  # <id> <context>: a new decide, as the writer writes it
  "$S/board_edit.py" add --board "$R/$B" --id "$1" --today "$P" --kind decide --text "Pick one?" --context "$2" --due "$F" \
    --answer "a — a session does it" --answer "b — nothing changes, as you choose" --lift a \
    --detail '{"context": ["c."], "question": "q?", "recommended": "x."}' --no-commit > /dev/null
}
commit() { git -C "$R" add -A; git -C "$R" commit -qm "$1"; }
edit() { "$S/board_edit.py" "$1" --board "$R/$B" "${@:2}" --no-commit > /dev/null; }
check() {  # python on check_cadence as C, run as a repo of the form under test runs it
  local env=(-u CADENCE_REPO_ROOT); [ "$FORM" = scripts/ ] || env=(CADENCE_REPO_ROOT="$R")
  env "${env[@]}" python3 - "$S" "$R" "$@"
}
row() {  # the board row on topic's head
  check <<'PY'
import sys
s, root = sys.argv[1:]
sys.path.insert(0, s)
import check_cadence as C
sha = C.git(["rev-parse", "HEAD"], cwd=root).strip()
files = C.git(["diff", "--name-only", "--no-renames", "origin/main..HEAD"], cwd=root).split()
r = C.row_board({"state": "open", "head_sha": sha, "merge_sha": None, "files": files}, root)
print(r["status"], r["detail"])
PY
}
commands() { grep -o '`[^`]*board_edit\.py [^`]*`' <<< "$1" | tr -d '`'; }  # the commands a message prints, one a line
fill() {  # <command>: its placeholders filled; one this does not know is left, and run() refuses it
  local c=$1
  c=${c//<answer>/b}; c=${c//<person>/Pat}; c=${c//<why>/settled}; c=${c//<its Context>/$CONTEXT}; c=${c//<its new id>/${MADE:-}}
  c=${c//<the Ask: one question>/Pick one?}; c=${c//<date>/$F}; c=${c//<who acts>/a session does it}; c=${c//<a>/Keep both}
  c=${c//<b>/Drop one}; c=${c//<what happened>/It\\u0027s up.}; c=${c//<the question>/Which one?}
  c=${c//<the answer you recommend, and why>/Keep both, as it is cheap.}
  printf '%s' "$c"
}
run() {  # <command as printed>: fill it and run it in the repo; its output, its exit
  local c; c=$(fill "$1")
  case "$c" in "${FORM}board_edit.py "*) ;; *) echo "not opened as $FORM: $c"; return 1 ;; esac
  case "$c" in *"<"*|*"..."*) echo "a placeholder left: $c"; return 1 ;; esac
  (cd "$R" && bash -c "$c" 2>&1)
}
runs() {  # <name> <command>
  local got
  if [ -n "$2" ] && got=$(run "$2"); then ok "$FORM: $1 runs as printed"; else bad "$FORM: $1: ${2:-no command printed}: $(tail -n1 <<< "${got:-}")"; fi
}
fails_with() { case "$st" in "fail "*"$2"*) ok "$FORM: $1" ;; *) bad "$FORM: $1: $st" ;; esac; }
passes() { st=$(row); case "$st" in "pass "*) ok "$FORM: $1: the row then passes" ;; *) bad "$FORM: $1, then the row: $st" ;; esac; }
made() { git -C "$R" ls-files -o --exclude-standard "$B" | sed -n 's|.*/\([^/]*\)\.md$|\1|p'; }  # the item add just wrote

cases() {  # every case, in the form FORM
  CONTEXT="TD-2"; MADE=""
  # an open item answered by someone who is not on People:, and one whose answer names nobody
  for by in " by Sam" ""; do
    mkrepo; edit decide --id "$ID" --answer a --by Pat; sed -i "s/^\(\*\*Decided:\*\* [0-9-]*\) by Pat/\1$by/" "$R/$B/$ID.md"; commit "by hand"
    st=$(row); fails_with "a Decided:${by:- by nobody} fails" "its Decided: "
    runs "the decide for a Decided:${by:- by nobody}" "$(commands "$st")"; passes "a Decided:${by:- by nobody}"
  done
  # an answer in the person's own words takes the option the line names, and a delegate's answer keeps its delegate
  mkrepo; edit decide --id "$ID" --answer "do it on Friday" --own-words --by Pat; sed -i "s/ by Pat/ by Sam/" "$R/$B/$ID.md"; commit "by hand"
  st=$(row); fails_with "own words by Sam fail, naming the option they need" "add \`--own-words\` where the answer is none the item offers"
  cmd=$(commands "$st"); runs "the decide with --own-words" "${cmd/<answer>/do it on Friday} --own-words"; passes "own words"
  mkrepo; item "$NEW" "TD-2"; sed -i "s/^\*\*Due:/**Scope:** cost\n&/; s/^\*\*Lifts:.*/&\n**Decided:** $T by Bob for Sam (cost) — a/" "$R/$B/$NEW.md"; commit "by hand"
  st=$(row); fails_with "a delegate's answer for Sam fails, its command naming the delegate" '--by "<person>" --delegate "Bob"`'
  # one that lifts a gate is the person's to write, which decide holds an unattended session to
  mkrepo; item "$NEW" "TD-2 decision (Pat)"; sed -i "s/^\*\*Lifts:.*/&\n**Decided:** $T by Sam — a/" "$R/$B/$NEW.md"; commit "by hand"
  st=$(row); fails_with "a gate's answer by Sam fails, saying whose the lift is" "one that lifts the gate is theirs to write"
  # the same on an item the pull request also closes: decide takes no closed item, so it is opened first
  mkrepo; edit decide --id "$ID" --answer a --by Pat; edit done --id "$ID" --why x; sed -i "s/ by Pat/ by Sam/" "$R/$ARC/$ID.md"; commit "by hand"
  st=$(row); fails_with "a closed item's Decided: by Sam fails, saying to open it first" "move its file back to $B/$ID.md without its Closed: line"
  mapfile -t cmds < <(commands "$st")
  mv "$R/$ARC/$ID.md" "$R/$B/$ID.md"; sed -i '/^\*\*Closed:/d' "$R/$B/$ID.md"; commit "opened again"
  runs "the decide for a closed item" "${cmds[0]:-}"; runs "the done after it" "${cmds[1]:-}"; passes "a closed item's Decided:"
  # and on one the pull request adds and closes
  mkrepo; item "$NEW" "TD-2"; edit decide --id "$NEW" --answer a --by Pat; edit done --id "$NEW" --why x; sed -i "s/ by Pat/ by Sam/" "$R/$ARC/$NEW.md"; commit "by hand"
  st=$(row); fails_with "an added and closed item's Decided: by Sam fails, saying to open it first" "move its file back to $B/$NEW.md without its Closed: line"
  # a new question without its detail block; one whose Context names a gate says which answer lifts it
  for CONTEXT in "TD-2" "TD-2 decision (Pat)"; do
    mkrepo; item "$NEW" "$CONTEXT"; sed -i '/^- \*\*/d' "$R/$B/$NEW.md"; sed -i -e :a -e '/^\n*$/{$d;N;ba' -e '}' "$R/$B/$NEW.md"; commit "by hand"
    st=$(row); fails_with "a question without its block fails ($CONTEXT)" "without its detail block's Context, Question, Recommended"
    git -C "$R" rm -q "$B/$NEW.md"; runs "the add for it ($CONTEXT)" "$(commands "$st")"
    MADE=$(made); lifts=$(grep -c '^\*\*Lifts:\*\* Keep both$' "$R/$B/$MADE.md")
    [ "$lifts" = "$([ "$CONTEXT" = TD-2 ] && echo 0 || echo 1)" ] && ok "$FORM: it names a lifting answer only for a gate ($CONTEXT)" || bad "$FORM: Lifts ($CONTEXT): $lifts"
    commit "written again"; passes "a question without its block ($CONTEXT)"
  done
  # the same, added and closed in one pull request
  CONTEXT="TD-2"; mkrepo; item "$NEW" "$CONTEXT"; edit done --id "$NEW" --why x; sed -i '/^- \*\*/d' "$R/$ARC/$NEW.md"
  sed -i -e :a -e '/^\n*$/{$d;N;ba' -e '}' "$R/$ARC/$NEW.md"; commit "by hand"
  st=$(row); fails_with "a closed question without its block fails" "without its detail block's"
  mapfile -t cmds < <(commands "$st"); git -C "$R" rm -q "$ARC/$NEW.md"
  runs "the add for a closed question" "${cmds[0]:-}"; MADE=$(made); commit "written again"
  runs "the done after that add" "${cmds[1]:-}"; passes "a closed question without its block"
  # the gates row's cure for a decision with no board item
  mkrepo; st=$(check <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import check_cadence as C
print(C.gate_fix("decision-uncovered", "TD-9 gains decision (Pat) and no open decide item names it"))
PY
)
  runs "the gates row's add" "$(commands "$st")"; MADE=$(made)
  grep -qxF "**Context:** TD-9 decision (Pat)" "$R/$B/$MADE.md" && grep -qxF "**Lifts:** Keep both" "$R/$B/$MADE.md" \
    && grep -qF "It's up." "$R/$B/$MADE.md" \
    && ok "$FORM: the gates row's add writes the gate's item" || bad "$FORM: the gate's item: $(cat "$R/$B/$MADE.md")"
  # a moved repo's board takes no question, so the line names the ledger's command and no add
  mkrepo; mkdir "$R/docs/ledger"; printf '# ledger\n\nLedgerboard: 4\n\nPeople: Pat\n' > "$R/docs/ledger/README.md"; commit moved
  git -C "$R" update-ref refs/remotes/origin/main HEAD
  sed '/^- \*\*/d' "$R/$B/$ID.md" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' > "$R/$B/$NEW.md"; commit "by hand"
  st=$(row); fails_with "a question on a moved repo's board fails, naming ledger.py ask" "put the question on its entry with ledger.py ask"
  [ -z "$(commands "$st")" ] && ok "$FORM: a moved repo is given no board command" || bad "$FORM: moved: $st"
  mkdir -p "$R/$ARC"; git -C "$R" mv "$B/$NEW.md" "$ARC/$NEW.md"; sed -i "0,/^\*\*Answers:/s//**Closed:** $T — x\n&/" "$R/$ARC/$NEW.md"; commit "closed by hand"
  st=$(row); fails_with "the same, closed too, names ledger.py ask" "put the question on its entry with ledger.py ask"
  [ -z "$(commands "$st")" ] && ok "$FORM: nor for a closed one" || bad "$FORM: moved, closed: $st"
}

# the two forms share nothing, so they run at once; each one's PASS and FAIL lines are counted from its output, and
# a form that stopped before its last case is a failure
n=0
for FORM in "scripts/" "agent-cadence run "; do n=$((n+1)); { cases; echo "END"; } > "$TMP/out.$n" 2>&1 & done
wait
for i in 1 2; do
  grep -v '^END$' "$TMP/out.$i"
  PASS=$((PASS + $(grep -c '^PASS: ' "$TMP/out.$i"))); FAIL=$((FAIL + $(grep -c '^FAIL: ' "$TMP/out.$i")))
  [ "$(tail -n1 "$TMP/out.$i")" = END ] || bad "form $i stopped before its last case"
done

echo; echo "$PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
