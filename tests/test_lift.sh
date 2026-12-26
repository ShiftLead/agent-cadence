#!/usr/bin/env bash
# TD-340: `agent-cadence lift TD-n --answer <label>` (launcher/words.py's word, files/scripts/lift.py): the person's
# lift of their `decision (<person>)` as one narrow command. Asserts: a person's own session, and a terminal with no
# SHIFTLEAD_SESSION, lift through the word: the gate gone with Blocked by's other items kept, the same `gate lifted`
# Log line and board write `ledger.py set` makes, and the PR that carries them passes the cadence check's `gates`
# row; every session person_session_refusal() refuses is refused with one line naming the rule, before the ledger is
# read and even where the person's answer is recorded on the board (the route `set` keeps); --answer is required;
# --by picks among two people's decisions; the usage errors write nothing.
# Offline: the origin is a local bare repo, `ao` a PATH shim, HOME/XDG and the roster temp dirs.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
export TZ=UTC   # the board's and the ledger's dates agree
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$DC/files/scripts"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR" "$TMP/bin"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset SHIFTLEAD_SESSION CADENCE_REPO_ROOT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
TODAY=$(date -u +%F)
DUE=$(date -d "+7 days" +%F 2>/dev/null || date -v+7d +%F)

cat > "$TMP/bin/ao" <<'EOF'
#!/usr/bin/env bash
[ "$1 $2" = "status --json" ] || exit 2
rec() { echo "[{\"id\":\"s-me\",\"by_person\":$1,\"unattended\":$2,\"seat\":$3,\"controllers\":$4}]"; }
case "$AO_MODE" in
  person) rec true false null '[]' ;;
  grinder) rec false true null '["mgr"]' ;;
  seat) rec true false '{"trigger":"asks"}' '[]' ;;
  driven) rec true false null '["mgr"]' ;;
  unlisted) echo '[]' ;;
  down) exit 3 ;;
esac
EOF
chmod +x "$TMP/bin/ao"; export PATH="$TMP/bin:$PATH"

W="$TMP/w"; L="$W/docs/ledger"; BD="$W/docs/user_attention"; I="$TODAY-00000002"; I7="$TODAY-00000007"
git init -q --bare -b main "$TMP/o"; git init -q -b main "$W"; git -C "$W" remote add origin "$TMP/o"
mkdir -p "$L/archive" "$BD"
printf '# Ledger\n\nLedgerboard: 2\n' > "$L/README.md"
entry() {  # entry <id> <Blocked by, or nothing>
  printf '## %s: a fixture\n\n**Priority:** Low\n**Added:** %s\n**Status:** Open\n%s\n**Why:** a fixture.\n\n**Ask:** go?\n' \
    "$1" "$TODAY" "${2:+**Blocked by:** $2
}" > "$L/$1.md"; }
entry TD-001 "decision (Robin)"
entry TD-002 "TD-005, decision (Robin), until $DUE"
entry TD-003 "decision (Robin), decision (Sam)"
entry TD-005 ""
entry TD-007 "decision (Robin)"
entry TD-008 "decision (Robin)"; sed -i "s/^\*\*Status:\*\* Open/**Status:** Resolved $TODAY/" "$L/TD-008.md"; mv "$L/TD-008.md" "$L/archive/"
printf '# Board\n\nLedgerboard: 3\n\nPeople: Robin, Sam\n' > "$BD/README.md"
PYTHONPATH="$S" python3 - "$W/docs" "$I" "$I7" "$DUE" "$TODAY" <<'EOF'
import datetime as d, sys
import ledgerboard as LB
docs, iid, iid7, due, today = sys.argv[1:]
open(f"{docs}/user_attention.md", "w").write(LB.board_stub("Board", "user_attention"))
def item(ctx, **kw):
    return LB.item_file("Go on this one?", due, today, None, None, ctx, kind="decide",
                        detail={"context": "a fixture", "question": "go?", "recommended": "go"}, **kw)
open(f"{docs}/user_attention/{iid}.md", "w").write(
    item("TD-002 decision (Robin)", answers=["CSV", "JSON", "Not yet"], default=0, lifts=["CSV", "JSON"]))
# TD-007's answer is already the person's, recorded on origin's board (TD-260)
open(f"{docs}/user_attention/{iid7}.md", "w").write(LB.edit_item(
    item("TD-007 decision (Robin)", answers=["Go", "Not yet"], default=0),
    "decide", answer="Go", by="Robin", today=d.date.fromisoformat(today)))
EOF
git -C "$W" add -A; git -C "$W" commit -qm base; git -C "$W" push -q origin main 2>/dev/null

lift() { (cd "$W" && python3 "$DC/launcher/words.py" lift "$@"); }
same() { [ -z "$(git -C "$W" status --porcelain)" ]; }
reset() { git -C "$W" reset -q --hard origin/main; git -C "$W" clean -fdq; }
gates() {  # the gates row on what the lift wrote, committed as its PR would carry it
  git -C "$W" add -A; git -C "$W" commit -qm "ledger: set (session w-1)"
  python3 - "$W" "$S" <<'EOF'
import sys
root, s = sys.argv[1:]
sys.path.insert(0, s)
import check_cadence as C
sha = C.git(["rev-parse", "HEAD"], cwd=root).strip()
files = C.git(["diff", "--name-only", "origin/main..HEAD"], cwd=root).split()
r = C.row_gates({"state": "open", "head_sha": sha, "merge_sha": sha, "files": files}, root)
print(r["status"], r["detail"])
EOF
}

# --- 1) the person's own session lifts through the word, the record as `set` writes it
out=$(AO_MODE=person SHIFTLEAD_SESSION=s-me lift TD-002 --answer JSON 2>"$TMP/err"); rc=$?
got=$(ls "$BD"/archive/*/"$I.md" 2>/dev/null)
[ $rc -eq 0 ] && grep -qx "\*\*Blocked by:\*\* TD-005, until $DUE" "$L/TD-002.md" \
  && grep -qx -- "- $TODAY: gate lifted: decision (Robin) — by Robin; answer \"JSON\"" "$L/TD-002.md" \
  && grep -q 'TD-002.md$' <<< "$out" && grep -q "$I.md$" <<< "$out" \
  && ok "a person's own session lifts: the gate alone leaves Blocked by, the Log says by whom and the answer" \
  || bad "person lift (rc=$rc): $(cat "$TMP/err") | $out | $(cat "$L/TD-002.md")"
[ -n "$got" ] && grep -qx "\*\*Decided:\*\* $TODAY by Robin — JSON" "$got" && grep -qx "\*\*Closed:\*\* $TODAY — lifted" "$got" \
  && ok "the board item is answered and closed in the same write, as a press leaves it" || bad "board: $got $(cat "$got" 2>/dev/null)"
cp -r "$W/docs" "$TMP/by-lift"
st=$(gates); [ "${st%% *}" = pass ] && ! grep -q '⚠' <<< "$st" && ok "the lift passes the gates row" || bad "gates row: $st"
reset
(cd "$W" && python3 "$S/ledger.py" set TD-002 --blocked-by "TD-005, until $DUE" --by Robin --answer JSON >/dev/null 2>&1)
diff -r "$W/docs" "$TMP/by-lift" >/dev/null && ok "it writes byte for byte what ledger.py set writes" || bad "differs from set: $(diff -r "$W/docs" "$TMP/by-lift")"
reset
lift TD-001 --answer Go >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 0 ] && ! grep -q 'Blocked by' "$L/TD-001.md" && grep -q 'by Robin; answer "Go"; no board item$' "$L/TD-001.md" \
  && ok "a terminal with no SHIFTLEAD_SESSION lifts; an emptied Blocked by is removed" || bad "terminal (rc=$rc): $(cat "$TMP/err")"
reset

# --- 2) any other session: refused with one line naming the rule, nothing written
for mode in grinder driven seat unlisted down; do
  out=$(AO_MODE=$mode SHIFTLEAD_SESSION=s-me lift TD-001 --answer Go 2>"$TMP/err"); rc=$?
  [ $rc -eq 1 ] && [ -z "$out" ] && same && [ "$(wc -l < "$TMP/err")" -eq 1 ] && grep -q '^lift: refused — .*cadence\.md §2\.4' "$TMP/err" \
    && ok "refused ($mode): one line naming the rule, nothing written" || bad "refuse $mode (rc=$rc): $(cat "$TMP/err")"
done
AO_MODE=grinder SHIFTLEAD_SESSION=s-me lift TD-001 --answer Go --ledger "$TMP/nowhere" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && grep -q '§2\.4' "$TMP/err" && ok "the session is judged before the ledger is read" || bad "order (rc=$rc): $(cat "$TMP/err")"
AO_MODE=grinder SHIFTLEAD_SESSION=s-me lift TD-007 --answer Go >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && same && grep -q '§2\.4' "$TMP/err" && ok "an unattended session is refused even where the answer is recorded" \
  || bad "recorded (rc=$rc): $(cat "$TMP/err")"
(cd "$W" && AO_MODE=grinder SHIFTLEAD_SESSION=s-me python3 "$S/ledger.py" set TD-007 --blocked-by "" --by Robin --answer Go >/dev/null 2>"$TMP/err"); rc=$?
[ $rc -eq 0 ] && ok "…and that recorded answer is still applied by ledger.py set (TD-260)" || bad "set recorded (rc=$rc): $(cat "$TMP/err")"
reset

# --- 3) the arguments
lift TD-001 >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 2 ] && same && grep -q -- '--answer' "$TMP/err" && ok "--answer is required" || bad "no --answer (rc=$rc): $(cat "$TMP/err")"
lift TD-002 --answer "Not yet" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && same && ok "an answer that does not lift is refused, writing nothing" || bad "not yet (rc=$rc): $(cat "$TMP/err")"
lift TD-003 --answer Go >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 2 ] && same && grep -q 'Robin, Sam' "$TMP/err" && ok "two people's decisions: --by is asked for, both named" || bad "two (rc=$rc): $(cat "$TMP/err")"
lift TD-003 --answer Go --by "  sAm " >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 0 ] && grep -qx '\*\*Blocked by:\*\* decision (Robin)' "$L/TD-003.md" && grep -q 'decision (Sam) — by Sam' "$L/TD-003.md" \
  && ok "--by picks whose, in any case and spacing, and leaves the other's" || bad "--by (rc=$rc): $(cat "$TMP/err")"
reset
for c in "TD-001 --by Kim" "TD-001 --by=" "TD-008" "TD-005" "TD-999" "nonsense"; do
  # shellcheck disable=SC2086  # the words are split on purpose
  lift $c --answer Go >/dev/null 2>"$TMP/err"; rc=$?
  [ $rc -eq 2 ] && same && ! grep -q Traceback "$TMP/err" && ok "exit 2, nothing written: $c" || bad "$c (rc=$rc): $(cat "$TMP/err")"
done

# --- 4) the words every CLI reads say so too (TD-341): §2.4, the seeded map, a changes entry
rule=$(python3 "$S/cadence_rule.py" 2.4.7)
[[ "$rule" == *"A lift is the person's act"* && "$rule" == *'`agent-cadence lift TD-n --answer <label>`'* && "$rule" == *"The helper decides"* ]] \
  && ok "cadence.md §2.4.7: a lift is the person's act, by the helper, which decides" || bad "§2.4.7 does not carry the lift rule"
para=$(awk -v RS= "/^\*\*Lifting a person's gate is the person's act\*\*/" "$DC/files/AGENTS.md" | tr '\n' ' ')
[[ "$para" == *"(§2.4)"* && "$para" == *"Only the person's own session"* && "$para" == *'`agent-cadence lift TD-n --answer <label>`'* && "$para" == *"helper decides, and its refusal is never worked around"* && "$para" == *"An unattended session never runs it"* ]] \
  && ok "the seeded AGENTS.md carries the lift rule and its §" || bad "seed paragraph: $para"
entry=$(awk "/^## /{on=/Lifting a person's gate is the person's act/} on" "$DC/files/docs/cadence-changes.md")
[[ "$entry" == *'`agent-cadence lift TD-n --answer <label>`'* && "$entry" == *"See: cadence.md §2.4"* ]] \
  && ok "a cadence-changes entry points to the rule" || bad "changes entry: $entry"

# --- 5) the optional allow rule for each CLI (TD-342): the page's own rules, read out of its code blocks and
# matched as each CLI's docs say (Claude Code and Grok a whole-command glob, Codex an argument prefix, Gemini CLI a
# command prefix ending at a word), pass a lift and nothing else, and each block is one allow and no more; the page says optional and no guard; no seed carries one
while IFS= read -r line; do
  case "$line" in PASS:*) ok "${line#PASS: }" ;; *) bad "${line#FAIL: }" ;; esac
done < <(python3 - "$DC" 2>&1 <<'EOF'
import fnmatch, json, re, shlex, sys
dc = sys.argv[1]
page = open(f"{dc}/files/docs/procedures/lift-allow-rules.md").read()
check = lambda what, good, got="": print(f"PASS: {what}" if good else f"FAIL: {what}: {got}")
sec = {m[1]: m[2] for m in re.finditer(r"^### (.+?)\n(.*?)(?=^##|\Z)", page, re.S | re.M)}
check("the page has a rule for each of the four CLIs", list(sec) == ["Claude Code", "Codex", "Gemini CLI", "Grok Build"], list(sec))
block = {n: re.search(r"```\w+\n(.*?)```", t, re.S)[1] for n, t in sec.items()}
# whole blocks, the pattern alone left open: a second rule, another decision or another tool is a different block
shape = {"Claude Code": r'\{\s*"permissions": \{\s*"allow": \["[^"]+"\]\s*\}\s*\}\n',
         "Codex": r'prefix_rule\(pattern = \[[^\]]+\], decision = "allow"\)\n',
         "Gemini CLI": r'\[\[rule\]\]\ntoolName = "run_shell_command"\ncommandPrefix = "[^"]+"\ndecision = "allow"\npriority = \d+\n',
         "Grok Build": r'\[permission\]\nallow = \["[^"]+"\]\n'}
for n in shape:
    check(f"{n}'s block is one allow rule and no more", re.fullmatch(shape[n], block[n]) is not None and sec[n].count("```") == 2, block[n])
bash = lambda rule: (lambda pat: lambda cmd: fnmatch.fnmatchcase(cmd, pat))(re.fullmatch(r"Bash\((.+)\)", rule)[1])
claude, = json.loads(block["Claude Code"])["permissions"]["allow"]
grok, = json.loads(re.search(r"^\[permission\]\nallow = (\[.*\])$", block["Grok Build"], re.M)[1])
argv = json.loads(re.search(r"pattern = (\[.*?\])", block["Codex"])[1])
prefix = re.search(r'^commandPrefix = "(.+)"$', block["Gemini CLI"], re.M)[1]
rules = {"Claude Code": bash(claude), "Grok Build": bash(grok), "Codex": lambda c: shlex.split(c)[:len(argv)] == argv,
         "Gemini CLI": lambda c: re.match(re.escape(prefix) + r"(?=\s|$)", c) is not None}
lifts = ["agent-cadence lift TD-001 --answer Go", 'agent-cadence lift TD-12 --answer "Not that" --by Robin']
others = ['ledger.py set TD-001 --blocked-by "" --by Robin --answer Go', "agent-cadence run ledger.py set TD-001 --by Robin",
          "agent-cadence bump", "agent-cadence run lift.py TD-001", "agent-cadence liftoff TD-001"]
for name, match in rules.items():
    wrong = [c for c in lifts if not match(c)] + [c for c in others if match(c)]
    check(f"{name}'s rule allows a lift and nothing else", not wrong, wrong)
    check(f"  ... and names its source", re.search(r"^Source: ", sec[name], re.M) is not None)
check("the page says the rule is optional and no guard", "**This is optional, and it is not a guard.**" in page)
seed = json.load(open(f"{dc}/files/.claude/settings.json"))
check("the seeded .claude/settings.json allows nothing, a lift included", not seed.get("permissions", {}).get("allow"), seed.get("permissions"))
EOF
)

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
