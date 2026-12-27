#!/usr/bin/env bash
# TD-259/TD-254, on ledgerboard v3.0 (TD-263): through board_edit.py — `add --doer` writes an act's Doer:, `decide`
# fills a form answer (`Hold: <note>`) and refuses an unfilled one, and a `reply` whose words begin with a form's
# head on an open decide or look item is that form's press (ShiftLead TD-1557 §4.4). A form that a rule recommends is
# never the default: cadence.md §4.8.19's answers go through both writers (TD-398).
# Offline: a throwaway git repo per case; HOME/XDG_CONFIG_HOME are temp dirs. Dates derive from the run date (TD-24).
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
export TZ=UTC
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EDIT="$DC/files/scripts/board_edit.py"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset SHIFTLEAD_SESSION
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
TODAY=$(date +%F); PAST=$(date -d "3 days ago" +%F); FUT=$(date -d "10 days" +%F)
D1="$PAST-000000d1"; L1="$PAST-000000a1"; A1="$PAST-000000c1"; K1="$PAST-000000b1"; W1="$PAST-000000e1"

# item <dir> <id> <kind> <title> <answers> [extra header lines…]: one open item file, Added $PAST, Due $FUT
item() {
  local d=$1 id=$2 kind=$3 title=$4 answers=$5; shift 5
  { printf '## %s\n\n**Kind:** %s\n**Added:** %s\n**Due:** %s\n**Answers:** %s\n' "$title" "$kind" "$PAST" "$FUT" "$answers"
    for x in "$@"; do printf '%s\n' "$x"; done; } > "$d/$id.md"
}
# A v3 board whose People: is Pat: a decide with a form, a look with the live pair, an act with a form among its
# answers (not a press), a decide already decided, a watch with the live pair.
mkrepo() {  # $1 = dir
  rm -rf "$1"; git init -q -b main "$1"; local d="$1/docs/user_attention"; mkdir -p "$d"
  printf '# board\n\nLedgerboard: 3\n\nPeople: Pat\n' > "$d/README.md"
  item "$d" "$D1" decide "end the rounds?" "Go | One more round | Hold: <note>"
  item "$d" "$L1" look "look at #5" "Works | Not right: <what>"
  item "$d" "$A1" act "rotate the key" "Done | Hold: <note>"
  item "$d" "$K1" decide "keep it?" "Yes | Hold: <note>" "**Decided:** $PAST by Pat — Yes"
  item "$d" "$W1" watch "watch #6" "Works | Not right: <what>"
  git -C "$1" add -A; git -C "$1" commit -qm base
}
R="$TMP/r"; B="$R/docs/user_attention"
field() { grep -m1 "^\*\*$2:\*\*" "$B/$1.md" 2>/dev/null; }  # <id> <field>: the item file's header line

# --- 1) add --doer: a repo and a team, on an act
mkrepo "$R"
id=$("$EDIT" add --board "$B" --kind act --text "**Bump the pin.**" --context TD-9 --due "$FUT" --doer shiftlead --no-commit --json 2>/dev/null \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])')
[ "$(field "$id" Doer)" = "**Doer:** shiftlead" ] && [ "$(field "$id" Context)" = "**Context:** TD-9" ] \
  && ok "add --doer <repo>: an act's Doer:" || bad "add --doer <repo>: $(cat "$B/$id.md" 2>&1)"
id=$("$EDIT" add --board "$B" --kind act --text "**Run the sweep.**" --context TD-9 --due "$FUT" --doer "team ac-grind" --no-commit --json 2>/dev/null \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])')
[ "$(field "$id" Doer)" = "**Doer:** team ac-grind" ] && ok "add --doer 'team <name>'" || bad "add --doer team: $(cat "$B/$id.md" 2>&1)"

# --- 2) add --doer refused: on decide, look and fyi; a bad value; with --decided — nothing written
mkrepo "$R"; before=$(ls "$B" | sha256sum)
for k in decide look fyi; do
  extra=(); [ $k = fyi ] || extra=(--due "$FUT"); [ $k = decide ] && extra+=(--answer "a — a session does it" --answer "b — you do it")
  t="a $k."; [ $k = decide ] && t="Should a session ship it?"   # passes the person-text rules (TD-268): the doer rule refuses
  "$EDIT" add --board "$B" --kind $k --text "$t" "${extra[@]}" --doer shiftlead --no-commit >/dev/null 2>"$TMP/err" \
    && bad "add --doer on $k: accepted" || { grep -qi "act" "$TMP/err" && ! grep -q "rule [0-9]" "$TMP/err" && ok "add --doer on $k: refused, an act's alone" || bad "add --doer on $k: refused for another reason: $(cat "$TMP/err")"; }
done
"$EDIT" add --board "$B" --kind act --text "**Fix it.**" --due "$FUT" --doer "shiftlead." --no-commit >/dev/null 2>"$TMP/err"
[ $? -ne 0 ] && grep -qi "doer" "$TMP/err" && ok "add --doer: a repo ending in . refused, by the doer rule" \
  || bad "add --doer 'shiftlead.': $(cat "$TMP/err")"
"$EDIT" add --board "$B" --text "x." --context TD-9 --answer Go --answer No --decided Go --by Pat --doer shiftlead --no-commit >/dev/null 2>"$TMP/err"
[ $? -ne 0 ] && grep -qi "doer" "$TMP/err" && ok "add --doer with --decided: refused, by the doer rule" \
  || bad "add --doer --decided: $(cat "$TMP/err")"
[ "$(ls "$B" | sha256sum)" = "$before" ] && ok "refused --doer adds wrote nothing" || bad "a refused --doer add wrote the board"

# --- 3) decide fills a form; a form as written, its head alone, or a bare placeholder is refused
mkrepo "$R"
"$EDIT" decide --board "$B" --id "$D1" --answer "hold: until the bump lands" --no-commit >/dev/null 2>&1 \
  && [ "$(field "$D1" Decided)" = "**Decided:** $TODAY by Pat — Hold: until the bump lands" ] && ok "decide: a form filled, head as offered" \
  || bad "decide fill: $(field "$D1" Decided)"
for said in "Hold: <note>" "Hold:" "HOLD:   <words>"; do
  mkrepo "$R"
  out=$("$EDIT" decide --board "$B" --id "$D1" --answer "$said" --no-commit 2>&1); rc=$?
  [ $rc = 1 ] && grep -q "Hold needs its words" <<<"$out" && [ -z "$(field "$D1" Decided)" ] \
    && ok "decide '$said': refused, Hold needs its words" || bad "decide '$said': rc=$rc $out"
done
mkrepo "$R"
"$EDIT" decide --board "$B" --id "$D1" --answer "Go" --no-commit >/dev/null 2>&1 \
  && [ "$(field "$D1" Decided)" = "**Decided:** $TODAY by Pat — Go" ] && ok "decide: a complete answer as before" || bad "decide Go: $(field "$D1" Decided)"

# --- 4) reply: a form's head on an open decide or look (or a watch with the pair) decides; else a reply
mkrepo "$R"
"$EDIT" reply --board "$B" --id "$D1" --text "Hold: wait for the bump" --no-commit >/dev/null 2>&1 \
  && [ "$(field "$D1" Decided)" = "**Decided:** $TODAY by Pat — Hold: wait for the bump" ] \
  && ! grep -q "^- $TODAY: Pat:" "$B/$D1.md" && ok "reply 'Hold: …' on a decide: the form's press, no reply" \
  || bad "reply press on decide: $(cat "$B/$D1.md")"
mkrepo "$R"
"$EDIT" reply --board "$B" --id "$L1" --text "not right: the toast never shows" --no-commit >/dev/null 2>&1 \
  && [ "$(field "$L1" Decided)" = "**Decided:** $TODAY by Pat — Not right: the toast never shows" ] && ok "reply 'not right: …' on a look decides" \
  || bad "reply press on look: $(field "$L1" Decided)"
mkrepo "$R"
"$EDIT" reply --board "$B" --id "$W1" --text "Not right: flaky" --no-commit >/dev/null 2>&1 \
  && [ "$(field "$W1" Decided)" = "**Decided:** $TODAY by Pat — Not right: flaky" ] && ok "reply on a watch with the look's pair decides" \
  || bad "reply press on watch: $(field "$W1" Decided)"
mkrepo "$R"; before=$(cat "$B/$D1.md")
out=$("$EDIT" reply --board "$B" --id "$D1" --text "Hold: <note>" --no-commit 2>&1); rc=$?
[ $rc = 1 ] && grep -q "Hold needs its words" <<<"$out" && [ "$(cat "$B/$D1.md")" = "$before" ] \
  && ok "reply 'Hold: <note>': refused, never a reply" || bad "reply unfilled: rc=$rc $out"
mkrepo "$R"
"$EDIT" reply --board "$B" --id "$D1" --text "hold off until Monday" --no-commit >/dev/null 2>&1 \
  && grep -qx -- "- $TODAY: Pat: hold off until Monday" "$B/$D1.md" && [ -z "$(field "$D1" Decided)" ] \
  && ok "reply without a form's head and colon: a reply in the Log" || bad "plain reply: $(cat "$B/$D1.md")"
mkrepo "$R"
"$EDIT" reply --board "$B" --id "$A1" --text "Hold: later" --no-commit >/dev/null 2>&1 \
  && grep -qx -- "- $TODAY: Pat: Hold: later" "$B/$A1.md" && [ -z "$(field "$A1" Decided)" ] \
  && ok "reply 'Hold: …' on an act: a reply" || bad "reply on act: $(cat "$B/$A1.md")"
mkrepo "$R"
"$EDIT" reply --board "$B" --id "$K1" --text "Hold: actually wait" --no-commit >/dev/null 2>&1 \
  && grep -qx -- "- $TODAY: Pat: Hold: actually wait" "$B/$K1.md" && [ "$(field "$K1" Decided)" = "**Decided:** $PAST by Pat — Yes" ] \
  && ok "reply 'Hold: …' on a decided item: a reply" || bad "reply on decided: $(cat "$B/$K1.md")"

# --- 5) a raw label with a consequence; a committed press's subject; a press on a gated item keeps decide's lift refusal
mkrepo "$R"
sed -i "s/^\*\*Answers:\*\* Works | Not right: <what>$/**Answers:** Works — fine | Not right: <what> — say what/" "$B/$W1.md"; git -C "$R" commit -qam consequence
"$EDIT" reply --board "$B" --id "$W1" --text "not right: slow" --no-commit >/dev/null 2>&1 \
  && [ "$(field "$W1" Decided)" = "**Decided:** $TODAY by Pat — Not right: slow" ] && ok "reply press: answers with consequences" \
  || bad "reply press with consequences: $(cat "$B/$W1.md")"
mkrepo "$R"
out=$("$EDIT" reply --board "$B" --id "$D1" --text "Hold: wait" 2>&1); rc=$?
[ $rc = 0 ] && [ "$(git -C "$R" log -1 --format=%s)" = "board_edit: decide $D1 end the rounds?: Hold: wait (session n/a)" ] \
  && ok "a committed press commits as a decide" || bad "press commit (rc=$rc): $(git -C "$R" log -1 --format=%s) $out"
mkdir -p "$TMP/bin"; printf '#!/usr/bin/env bash\necho %s\n' "'[{\"id\":\"s-me\",\"by_person\":false,\"unattended\":true,\"seat\":null,\"controllers\":[\"mgr\"]}]'" > "$TMP/bin/ao"; chmod +x "$TMP/bin/ao"
rm -rf "$R"; git init -q -b main "$R"; mkdir -p "$B" "$R/docs/ledger"
printf '# board\n\nLedgerboard: 3\n\nPeople: Pat\n' > "$B/README.md"
item "$B" "$D1" decide "end the rounds?" "Go | Hold: <note>" "**Context:** TD-001 decision (Pat)" "**Lifts:** Go"
printf '## TD-001: a plan\n\n**Priority:** Low\n**Added:** %s\n**Status:** Open\n**Blocked by:** decision (Pat)\n\n**Why:** x.\n\n**Ask:** go?\n\n**Fix:** y.\n' "$PAST" > "$R/docs/ledger/TD-001.md"
git -C "$R" add -A; git -C "$R" commit -qm gated; before=$(cat "$B/$D1.md" "$R/docs/ledger/TD-001.md" | sha256sum)
out=$(PATH="$TMP/bin:$PATH" SHIFTLEAD_SESSION=s-me "$EDIT" reply --board "$B" --id "$D1" --text "Hold: later" --no-commit 2>&1); rc=$?
[ $rc = 1 ] && grep -q "the answer lifts TD-001: " <<<"$out" && [ "$(cat "$B/$D1.md" "$R/docs/ledger/TD-001.md" | sha256sum)" = "$before" ] \
  && ok "a press on a gated item from an unattended session: decide's refusal, nothing written" || bad "gated press (rc=$rc): $out"

# --- 6) TD-398: a design's end-of-rounds question as cadence.md §4.8.19 words it, for each verdict it may recommend,
#        given to both writers: `board_edit.py add`, and `ledger.py ask` in a moved repo (Ledgerboard: 4)
gated() {  # $1 = dir, $2 = the ledger's format, $3 = its entries' gate line: a design TD-001 and its held build TD-002
  rm -rf "$1"; git init -q -b main "$1"; mkdir -p "$1/docs/ledger/archive" "$1/docs/user_attention"
  printf '# ledger\n\nLedgerboard: %s\nPeople: Pat\n' "$2" > "$1/docs/ledger/README.md"
  printf '# board\n\nLedgerboard: 3\n\nPeople: Pat\n' > "$1/docs/user_attention/README.md"
  local n part
  for n in 1 2; do
    part=; [ $n = 1 ] || part=$'**Part of:** TD-001\n'
    printf '## TD-00%s: The plan\n\n**Priority:** Low\n**Type:** debt\n**Added:** %s\n**Status:** Open\n%s%s\n**Why:** x.\n\n%s**Fix:** y.\n\n**Done when:** z.\n' \
      $n "$PAST" "$part" "$3" "${3:+$'**Ask:** Shall the plan be built?\n\n'}" > "$1/docs/ledger/TD-00$n.md"
  done
  git -C "$1" add -A; git -C "$1" commit -qm gated
}
# rounds <verdict>: the rule's answers with the recommended first, one a line in $TMP/answers, and in $TMP/marked
# `yes` where the rule marks it the default. Fails where the rule no longer says how that verdict is written.
rounds() {
  (cd "$DC/files/scripts" && python3 - "$1" "$TMP" <<'PY'
import re, sys
import cadence_rule as CR
want, tmp = sys.argv[1:]
rule = {r.number: r.page for r in CR.parse(open("../docs/cadence.md", encoding="utf-8").read())[1]}["4.8.19"]
said = re.search(r"`Answers:` `([^`]+)`, the recommended first\.", rule)
if not said:
    sys.exit("§4.8.19 states no `Answers:` with the recommended first")
answers = said.group(1).split(" | ")
first = [a for a in answers if a.split(" — ")[0].split(":")[0] == want]
if len(first) != 1:
    sys.exit(f"§4.8.19 offers {len(first)} answers named {want}")
marked = re.search(r"A recommended ([^.]*) is marked ` \(default\)`", rule)
bare = re.search(r"A recommended ([^.]*?) stands first with no default", rule)
why = re.search(r"\*\*Recommended:\*\* opens by naming it: `(Hold — )<why>`", rule)
if want == "Hold" and not why:
    sys.exit("§4.8.19 does not say how Recommended names a Hold")
open(f"{tmp}/why", "w").write((why.group(1) if want == "Hold" else "") + "Two findings are open.")
label = f"`{first[0].split(' — ')[0]}`"
inn = [bool(m and label in m.group(1)) for m in (marked, bare)]
if sum(inn) != 1:
    sys.exit(f"§4.8.19 does not say once whether a recommended {label} is marked")
open(f"{tmp}/answers", "w").write("\n".join(first + [a for a in answers if a not in first]) + "\n")
open(f"{tmp}/marked", "w").write("yes" if inn[0] else "no")
PY
  )
}
# put <board|ledger> <mark the first: yes|no>: writes the question in $TMP/answers, by that writer
put() {
  local -a ans=() opt=(); local line
  while IFS= read -r line; do ans+=("$line"); done < "$TMP/answers"
  if [ "$1" = board ]; then
    [ "$2" = no ] || opt=(--default 0)
    for line in "${ans[@]}"; do opt+=(--answer "$line"); done
    gated "$R" 2 $'**Blocked by:** decision (Pat)\n'
    "$EDIT" add --board "$B" --kind decide --text "Shall the plan be built as it stands?" --context "TD-001 decision (Pat)" --parts TD-002 \
      --due "$FUT" "${opt[@]}" --detail '{"context": "The rounds ended.", "question": "Shall it be built?", "recommended": "'"$(cat "$TMP/why")"'"}' --no-commit
  else
    gated "$R" 4 ""
    [ "$2" = no ] || ans[0]=${ans[0]/ — / (default) — }
    { printf '**Ask:** Shall the plan be built as it stands?\n\n**Context:** The rounds ended.\n\n**Recommended:** %s\n\n**Lifts:** Go\n\n**Covers:** TD-002\n\n**Answers:** ' "$(cat "$TMP/why")"
      printf '%s | %s | %s\n' "${ans[@]}"; } > "$TMP/question.md"
    (cd "$R" && "$DC/files/scripts/ledger.py" ask TD-001 --file "$TMP/question.md")
  fi
}
for v in Go "One more round" Hold; do
  if ! out=$(rounds "$v" 2>&1); then bad "§4.8.19, $v recommended: $out"; continue; fi
  mark=$(cat "$TMP/marked"); first=$(head -n1 "$TMP/answers"); [ "$mark" = no ] || first=${first/ — / (default) — }
  said=$(cat "$TMP/why")
  for w in board ledger; do
    rec=$said; [ "$w$mark" != boardyes ] || rec="$v — $said"   # the board's writer opens it with the default's label
    out=$(put $w "$mark" 2>&1); rc=$?
    [ $rc = 0 ] && grep -rqF -- "**Answers:** $first | " "$R/docs" && grep -rqF -- "**Recommended:** $rec" "$R/docs" \
      && ok "§4.8.19, $v recommended: the $w's writer takes it as the rule writes it" || bad "§4.8.19, $v recommended, $w (rc=$rc): $out"
  done
done
if rounds Hold >/dev/null 2>&1; then
  for w in board ledger; do   # the reason for the rule: were a form ever taken as the default, §3.5 would be wrong
    out=$(put $w yes 2>&1); rc=$?
    [ $rc != 0 ] && grep -q "a form cannot be the default" <<<"$out" \
      && ok "a recommended Hold marked as the default: the $w's writer refuses it" || bad "Hold marked, $w (rc=$rc): $out"
  done
fi

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
