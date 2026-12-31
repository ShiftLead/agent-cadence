#!/usr/bin/env bash
# TD-198: `ledger.py new` files one entry in a v2 ledger from flags, its id from the counter.
# Asserts: an entry from flags is written in canonical form, passes `--check --since` and
# `fmt --check`, and carries the take's nonce as `Id take` (TD-188; never `Taken by`, and a take with no
# nonce is refused); two news take two ids; a body from stdin works;
# what the gate would fail is refused before any take (an unknown Type, a prose wait), and so is a
# cross-repo blocker its roster repo does not have; --id files under a taken id and refuses an
# untaken one; a v1 ledger, two stdin sections and missing --priority/--why are usage errors.
# One run names every refusal, and --help says the rules it refuses on (TD-313) and the values Type and
# Priority take; a refusal under --id names that id (TD-350).
# A run judges each different ledger once and parses each text once (TD-353).
# Offline: origin is a local bare repo, the roster a temp dir; HOME/XDG are temp dirs.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LEDGER_PY="$DC/files/scripts/ledger.py"
NEXT="$DC/files/scripts/ledger_next_id.py"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset CLAUDE_CODE_REMOTE CADENCE_FORGE
export CLAUDE_CODE_SESSION_ID=fixture-session LEDGER_IDS_RACE_SECONDS=20
BY=$(printf %s fixture-session | sha256sum | cut -c1-12)
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
TODAY=$(date -u +%F)   # new writes Added as the UTC day (TD-216)

# origin (bare) seeded with a v2 ledger: TD-001 open, TD-002 archived; then a clone of it at $2.
mkrepo() {  # $1 origin dir, $2 clone dir
  rm -rf "$1" "$2" "$TMP/seed"; git init -q --bare -b main "$1"
  git init -q -b main "$TMP/seed"; mkdir -p "$TMP/seed/docs/ledger/archive"
  printf '# Ledger\n\nLedgerboard: 2\n' > "$TMP/seed/docs/ledger/README.md"
  printf '## TD-001: open one\n\n**Priority:** Low\n**Added:** %s\n**Status:** Open\n\n**Why:** a fixture.\n' "$TODAY" \
    > "$TMP/seed/docs/ledger/TD-001.md"
  printf '## TD-002: archived one\n\n**Priority:** Low\n**Status:** Resolved %s\n\n**Why:** a fixture.\n\n**Resolved:** %s\n' \
    "$TODAY" "$TODAY" > "$TMP/seed/docs/ledger/archive/TD-002.md"
  git -C "$TMP/seed" add -A; git -C "$TMP/seed" commit -qm seed
  git -C "$TMP/seed" push -q "$1" main; rm -rf "$TMP/seed"
  git clone -q "$1" "$2"; git -C "$2" config user.email t@t
}
last() { git -C "$1" show refs/heads/cadence/ledger-ids:LAST 2>/dev/null; }   # $1 origin
nonce() { git -C "$1" log -1 --format=%b refs/heads/cadence/ledger-ids | sed -n 's/^take: //p'; }   # the newest take's
lp()   { (cd "$W" && python3 "$LEDGER_PY" "$@"); }
O="$TMP/o"; W="$TMP/w"; mkrepo "$O" "$W"
printf 'Filing goes wrong by hand.\n\nA second paragraph.\n' > "$TMP/why.md"
printf -- '- one step\n- another\n' > "$TMP/fix.md"

# --- 1) A full entry from flags: written in canonical form, with the take's nonce as Id take.
out=$(lp new --title "a filed entry" --priority Medium --type debt --owner grinder --kind build \
      --location "x.py" --field "Area=ledger" --why "$TMP/why.md" --fix "$TMP/fix.md" 2>"$TMP/err"); rc=$?
f="$W/docs/ledger/TD-003.md"; N1=$(nonce "$O")
want="## TD-003: a filed entry

**Priority:** Medium
**Type:** debt
**Added:** $TODAY
**Owner:** grinder
**Kind:** build
**Status:** Open
**Id take:** $N1
**Area:** ledger

**Why:** Filing goes wrong by hand.

A second paragraph.

**Location:** x.py

**Fix:**
- one step
- another"
if [ $rc -eq 0 ] && [ "$out" = "$f" ] && [ "$(cat "$f" 2>/dev/null)" = "$want" ] && [ "$(last "$O")" = 3 ] \
   && [ ${#N1} -eq 32 ] && ! grep -q 'Taken by' "$f"; then
  ok "new writes the entry in canonical form under the taken id, its Id take the take's nonce (no Taken by), and prints its path"
else
  bad "new (rc=$rc) out=$out: $(cat "$TMP/err") --- $(cat "$f" 2>/dev/null)"
fi
c=$(lp --check --since origin/main 2>&1); rc1=$?
lp fmt --check >/dev/null 2>&1; rc2=$?
[ $rc1 -eq 0 ] && [ $rc2 -eq 0 ] && ok "the new entry passes --check --since (ids judged) and fmt --check with no hand edit" \
  || bad "check rc=$rc1 fmt rc=$rc2: $c"
[ -z "$(git -C "$W" log origin/main..HEAD --oneline)" ] && [ "$(git -C "$W" status --porcelain)" = "?? docs/ledger/TD-003.md" ] \
  && ok "new commits nothing" || bad "git state: $(git -C "$W" status --porcelain)"

# --- 2) A second new takes the next id; its Why from stdin.
out=$(printf 'From stdin.\n' | lp new --title second --priority low --why - 2>"$TMP/err"); rc=$?
if [ $rc -eq 0 ] && [ "$out" = "$W/docs/ledger/TD-004.md" ] && grep -qx '\*\*Why:\*\* From stdin.' "$W/docs/ledger/TD-004.md" \
   && grep -qx '\*\*Status:\*\* Open' "$W/docs/ledger/TD-004.md" && [ "$(last "$O")" = 4 ]; then
  ok "two news take two ids; --why - reads stdin; Status defaults to Open"
else
  bad "second new (rc=$rc) out=$out: $(cat "$TMP/err")"
fi

# --- 3) What the gate fails is refused before any take: nothing written, the counter unmoved.
n_before=$(ls "$W/docs/ledger" | wc -l)
lp new --title bad --priority Low --type nonsense --why "$TMP/why.md" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && grep -q 'refused' "$TMP/err" && [ "$(last "$O")" = 4 ] && [ "$(ls "$W/docs/ledger" | wc -l)" = "$n_before" ] \
  && ok "an unknown Type is refused before the take: nothing written, no id spent" \
  || bad "bad Type (rc=$rc): $(cat "$TMP/err")"
lp new --title waits --priority Low --field "Stage=next, waits on TD-001" --why "$TMP/why.md" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && grep -q 'refused — .*waits on TD-001' "$TMP/err" && [ "$(last "$O")" = 4 ] \
  && ok "a wait written in prose is refused (name it in Blocked by), before the take" \
  || bad "prose wait (rc=$rc): $(cat "$TMP/err")"
lp new --title person --priority Low --owner person --why "$TMP/why.md" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && grep -q 'refused — ⚠ TD-.* waits on the person (Owner: person) but its Blocked by has no decision' "$TMP/err" \
  && [ "$(last "$O")" = 4 ] && ok "an entry owned by the person with no decision gate is refused (TD-264), before the take" \
  || bad "ungated person (rc=$rc): $(cat "$TMP/err")"
printf '**Bold** opens a section.\n\n**Another:** lead\n' > "$TMP/boldy.md"
lp new --title bold --priority Low --why "$TMP/boldy.md" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && grep -q 'refused' "$TMP/err" && [ "$(last "$O")" = 4 ] \
  && ok "a section ledgerboard would not read back as given is refused" || bad "bold section (rc=$rc): $(cat "$TMP/err")"

# --- 4) A cross-repo blocker its roster repo does not have is refused; one it has is written.
O2="$TMP/o2"; R2="$TMP/other"; mkrepo "$O2" "$R2"
echo "$R2" > "$AGENT_CADENCE_REG_DIR/repos.txt"
lp new --title xrepo --priority Low --blocked-by "other#TD-099" --why "$TMP/why.md" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && grep -q 'Blocked by other#TD-099: other has no TD-099' "$TMP/err" && grep -q 'fetch' "$TMP/err" \
  && [ "$(last "$O")" = 4 ] && ok "a cross-repo blocker missing from its roster repo is refused, saying to fetch there" \
  || bad "xrepo missing (rc=$rc): $(cat "$TMP/err")"
out=$(lp new --title xrepo --priority Low --blocked-by "other#TD-001" --why "$TMP/why.md" 2>"$TMP/err"); rc=$?
[ $rc -eq 0 ] && grep -qx '\*\*Blocked by:\*\* other#TD-001' "$out" \
  && ok "a cross-repo blocker its repo holds is written" || bad "xrepo present (rc=$rc): $(cat "$TMP/err")"
: > "$AGENT_CADENCE_REG_DIR/repos.txt"

# --- 5) --id: a taken id is filed with its take's by; an untaken one is refused.
t=$(cd "$W" && python3 "$NEXT" --by someone-else 2>/dev/null)
out=$(lp new --id "$t" --title "by id" --priority Low --why "$TMP/why.md" 2>"$TMP/err"); rc=$?
Nt=$(nonce "$O")
[ $rc -eq 0 ] && grep -qx "\*\*Id take:\*\* $Nt" "$out" && ! grep -q 'Taken by' "$out" && grep -q "^## $t: by id" "$out" \
  && ok "--id files under an id already taken, its Id take that take's nonce" || bad "--id taken (rc=$rc): $(cat "$TMP/err")"
t2=$(cd "$W" && python3 "$NEXT" 2>/dev/null)
out=$(lp new --id "TD-$((10#${t2#TD-}))" --title unpadded --priority Low --why "$TMP/why.md" 2>"$TMP/err"); rc=$?
[ $rc -eq 0 ] && [ "$out" = "$W/docs/ledger/$t2.md" ] && grep -q "^## $t2: unpadded" "$out" \
  && ok "--id TD-n is written at §2.2's width, as the counter gave it" || bad "--id unpadded (rc=$rc) out=$out: $(cat "$TMP/err")"
lp new --id TD-90 --title untaken --priority Low --why "$TMP/why.md" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && grep -q 'refused' "$TMP/err" && [ ! -e "$W/docs/ledger/TD-90.md" ] \
  && ok "--id with an id no take gave is refused (the gate's id check)" || bad "--id untaken (rc=$rc): $(cat "$TMP/err")"
lp new --id TD-001 --title dup --priority Low --why "$TMP/why.md" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 2 ] && grep -q 'already' "$TMP/err" && ok "--id of an id the ledger holds is refused" || bad "--id dup (rc=$rc)"

# --- 6) Usage: v1 ledger, two stdin sections, no --priority, no --why.
printf '# L\n' > "$TMP/technical_debt.md"
python3 "$LEDGER_PY" new --ledger "$TMP/technical_debt.md" --title x --priority Low --why "$TMP/why.md" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 2 ] && grep -q -- '--split` first' "$TMP/err" && ok "a v1 ledger is refused: split first" || bad "v1 (rc=$rc): $(cat "$TMP/err")"
lp new --title x --priority Low --why - --fix - </dev/null >/dev/null 2>&1; r1=$?
lp new --title x --why "$TMP/why.md" >/dev/null 2>&1; r2=$?
lp new --title x --priority Low >/dev/null 2>&1; r3=$?
lp new --title x --priority Low --why - </dev/null >/dev/null 2>&1; r4=$?
[ $r1 -eq 2 ] && [ $r2 -eq 2 ] && [ $r3 -eq 2 ] && [ $r4 -eq 2 ] && [ "$(last "$O")" = "$((10#${t2#TD-}))" ] \
  && ok "two stdin sections, no --priority, no --why and an empty Why are usage errors, before any take" || bad "usage: $r1 $r2 $r3 $r4"

# --- 7) A take with no nonce (made before the counter wrote one): no Id take can name it, so --id is refused (TD-188 step 4).
tip=$(git -C "$O" rev-parse refs/heads/cadence/ledger-ids)
blob=$(echo 90 | git -C "$O" hash-object -w --stdin)
tree=$(printf '100644 blob %s\tLAST\n' "$blob" | git -C "$O" mktree)
c=$(printf 'TD-090 [skip ci]\n\nby: old-take\n' | git -C "$O" commit-tree "$tree" -p "$tip")
git -C "$O" update-ref refs/heads/cadence/ledger-ids "$c" "$tip"
out=$(lp new --id TD-090 --title "old take" --priority Low --why "$TMP/why.md" 2>"$TMP/err"); rc=$?
[ $rc -eq 1 ] && [ -z "$out" ] && grep -q 'no \*\*Id take:\*\* on TD-090' "$TMP/err" && grep -q 'nothing was written' "$TMP/err" \
  && ok "--id under a take with no nonce is refused (the gate requires Id take), writing nothing" \
  || bad "no-nonce take (rc=$rc): out=$out $(cat "$TMP/err")"

# ledgerboard v3.2 (TD-272): an entry that waits on the person is filed with its gate and its Ask in one write
printf 'Should it go ahead?\n' > "$TMP/ask.md"; : > "$TMP/empty.md"; was=$(last "$O")
lp new --title asked --priority Low --why "$TMP/why.md" --ask "$TMP/ask.md" >/dev/null 2>"$TMP/err"; r1=$?
lp new --title asked --priority Low --blocked-by "decision (Alex)" --why "$TMP/why.md" --ask "$TMP/empty.md" >/dev/null 2>"$TMP/err2"; r2=$?
[ $r1 -eq 1 ] && grep -q 'refused' "$TMP/err" && [ $r2 -eq 2 ] && grep -q -- '--ask is empty' "$TMP/err2" && [ "$(last "$O")" = "$was" ] \
  && ok "new refuses an Ask with no decision gate, and an empty --ask, before the take" \
  || bad "new ask refusals (r1=$r1 r2=$r2): $(cat "$TMP/err" "$TMP/err2")"
out=$(lp new --title asked --priority Low --blocked-by "decision (Alex)" --why "$TMP/why.md" --ask "$TMP/ask.md" 2>"$TMP/err"); rc=$?
[ $rc -eq 0 ] && grep -qx '\*\*Blocked by:\*\* decision (Alex)' "$out" && grep -qx '\*\*Ask:\*\* Should it go ahead?' "$out" \
  && ok "new --ask files the entry with its decision gate and its Ask" || bad "new --ask (rc=$rc): $(cat "$TMP/err")"
# TD-284 (ledgerboard v3.3): the Ask is one line, its context a **Context:** section right after it (--context)
printf 'The reader is `cache.py`, which runs nightly.\n\nA second paragraph.\n' > "$TMP/ctx.md"
out=$(lp new --title asked --priority Low --blocked-by "decision (Alex)" --why "$TMP/why.md" --ask "$TMP/ask.md" \
      --context "$TMP/ctx.md" --fix "$TMP/why.md" 2>"$TMP/err"); rc=$?
[ $rc -eq 0 ] && grep -A1 -x '\*\*Ask:\*\* Should it go ahead?' "$out" | tail -1 | grep -qx '' \
  && [ "$(grep -n '^\*\*Ask:\*\*' "$out" | cut -d: -f1)" -lt "$(grep -n '^\*\*Context:\*\*' "$out" | cut -d: -f1)" ] \
  && [ "$(grep -n '^\*\*Context:\*\*' "$out" | cut -d: -f1)" -lt "$(grep -n '^\*\*Fix:\*\*' "$out" | cut -d: -f1)" ] \
  && grep -qx '\*\*Context:\*\* The reader is `cache.py`, which runs nightly.' "$out" && grep -qx 'A second paragraph.' "$out" \
  && grep -q 'warning — the Ask: rule 4: .*cache.py' "$TMP/err" \
  && [ -z "$(python3 "$DC/files/scripts/ledger.py" --check --ledger "$(dirname "$out")" --json | python3 -c 'import json,sys; print(" ".join(f["id"] for f in json.load(sys.stdin)["flags"] if f["kind"]=="field-lines"))')" ] \
  && ok "new --ask --context writes a one-line Ask, its Context right after it (before the Fix), rule 4 warning on its code, no field-lines" \
  || bad "new --context (rc=$rc): $(cat "$TMP/err"; cat "$out" 2>/dev/null)"
was=$(last "$O")
lp new --title asked --priority Low --blocked-by "decision (Alex)" --why "$TMP/why.md" --context "$TMP/ctx.md" >/dev/null 2>"$TMP/err"; r1=$?
lp new --title asked --priority Low --blocked-by "decision (Alex)" --why "$TMP/why.md" --ask "$TMP/ask.md" --context "$TMP/empty.md" >/dev/null 2>"$TMP/err2"; r2=$?
lp new --title asked --priority Low --blocked-by "decision (Alex)" --why "$TMP/why.md" --ask - --context - </dev/null >/dev/null 2>"$TMP/err3"; r3=$?
[ $r1 -eq 2 ] && grep -q -- '--context is an Ask.s context: give it with --ask' "$TMP/err" && [ $r2 -eq 2 ] && grep -q -- '--context is empty' "$TMP/err2" \
  && [ $r3 -eq 2 ] && grep -q 'only one section can come from stdin' "$TMP/err3" \
  && [ "$(last "$O")" = "$was" ] && ok "new refuses --context without --ask, an empty --context, and --ask and --context both from stdin, before the take" \
  || bad "new context refusals (r1=$r1 r2=$r2 r3=$r3): $(cat "$TMP/err" "$TMP/err2" "$TMP/err3")"
# TD-285: new --answers/--lifts file the entry's own answers with its gate and Ask, one line each, after the Context
out=$(lp new --title asked --priority Low --blocked-by "decision (Alex)" --why "$TMP/why.md" --ask "$TMP/ask.md" \
      --context "$TMP/ctx.md" --answers "Works (default) — a session archives it | Not right — a session files a fix" \
      --lifts "Works" --fix "$TMP/why.md" 2>"$TMP/err"); rc=$?
ln() { grep -n "^\*\*$1:\*\*" "$out" | cut -d: -f1; }
got=$(cd "$DC/files/scripts" && python3 -c 'import sys, ledgerboard as LB; print(LB.entry_answers(open(sys.argv[1]).read()))' "$out" 2>&1)
[ $rc -eq 0 ] && [ "$(ln Context)" -lt "$(ln Answers)" ] && [ "$(ln Answers)" -lt "$(ln Lifts)" ] && [ "$(ln Lifts)" -lt "$(ln Fix)" ] \
  && [ "$got" = "{'answers': ['Works — a session archives it', 'Not right — a session files a fix'], 'default': 0, 'lifts': ['Works']}" ] \
  && ok "new --answers --lifts writes them after the Context, before the Fix, read back by entry_answers()" || bad "new answers (rc=$rc): $(cat "$TMP/err") $got"
was=$(last "$O")
lp new --title asked --priority Low --blocked-by "decision (Alex)" --why "$TMP/why.md" --ask "$TMP/ask.md" \
   --answers "Works — a session archives it | Not right — a session files a fix" >/dev/null 2>"$TMP/err"; r1=$?
[ $r1 -eq 1 ] && grep -q 'answers-unusable' "$TMP/err" && [ "$(last "$O")" = "$was" ] \
  && ok "new refuses answers the sweep cannot offer (no Go, no Lifts), before the take" || bad "new unusable (r1=$r1): $(cat "$TMP/err")"
# TD-268: a title is plain words and an Ask a question, judged before the take
was=$(last "$O")
lp new --title "TD-12 follow-up" --priority Low --why "$TMP/why.md" >/dev/null 2>"$TMP/err"; r1=$?
printf 'Say Go to build it.\n' > "$TMP/stmt.md"
lp new --title asked --priority Low --blocked-by "decision (Alex)" --why "$TMP/why.md" --ask "$TMP/stmt.md" >/dev/null 2>"$TMP/err2"; r2=$?
[ $r1 -eq 1 ] && grep -q 'refused — the title: rule 3: .*TD-12' "$TMP/err" && [ $r2 -eq 1 ] && grep -q 'refused — the Ask: rule 1' "$TMP/err2" \
  && [ "$(last "$O")" = "$was" ] && ok "new refuses a title holding an id (rule 3) and an Ask that is a statement (rule 1), before the take" \
  || bad "new person text (r1=$r1 r2=$r2): $(cat "$TMP/err" "$TMP/err2")"

# TD-313: one run names every refusal, before the counter is read; --help says the rules
t3=$(cd "$W" && python3 "$NEXT" 2>/dev/null); was=$(last "$O"); n_before=$(ls "$W/docs/ledger" | wc -l)
printf 'Plain.\n\n**Bold** opens this one.\n' > "$TMP/boldwhy.md"
echo "$R2" > "$AGENT_CADENCE_REG_DIR/repos.txt"
lp new --id "$t3" --title "files/scripts/ledger.py stops early" --priority Low --why "$TMP/boldwhy.md" --field "Id take=abc" \
  >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && grep -q 'refused — the title: rule 3' "$TMP/err" && grep -q 'refused — .*lead is not a strict' "$TMP/err" \
  && grep -q 'refused — --field "Id take=' "$TMP/err" && ! grep -q 'no id was taken' "$TMP/err" \
  && [ ! -e "$W/docs/ledger/$t3.md" ] && [ "$(last "$O")" = "$was" ] \
  && ok "one run names a path in the title, a Why paragraph opening in bold and an Id take field beside --id" \
  || bad "three at once (rc=$rc): $(cat "$TMP/err")"
lp new --title "TD-12 follow-up" --priority Low --type nonsense --owner person --field "Stage=next, waits on TD-001" \
  --blocked-by "other#TD-098, other#TD-099" --why "$TMP/boldwhy.md" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && grep -q 'the title: rule 3' "$TMP/err" && grep -q 'other has no TD-098' "$TMP/err" && grep -q 'other has no TD-099' "$TMP/err" \
  && grep -q 'lead is not a strict' "$TMP/err" && grep -q 'refused — .*nonsense' "$TMP/err" && grep -q 'refused — .*waits on TD-001' "$TMP/err" \
  && grep -q 'refused — .*has no decision' "$TMP/err" && grep -q 'no id was taken and nothing was written' "$TMP/err" && [ "$(last "$O")" = "$was" ] \
  && ok "one run names both missing cross-repo blockers and the ledger's own flags beside a Why it cannot write" \
  || bad "all at once (rc=$rc): $(cat "$TMP/err")"
: > "$AGENT_CADENCE_REG_DIR/repos.txt"
lp new --title typed --priority Low --type nonsense --field "Stage=next, waits on TD-001" --why "$TMP/why.md" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && [ "$(grep -c nonsense "$TMP/err")" = 1 ] && grep -q 'refused — .*waits on TD-001' "$TMP/err" \
  && ok "a flag the package refused is said once, beside this script's own" || bad "said once (rc=$rc): $(cat "$TMP/err")"
lp new --title "an id take" --priority Low --field "id TAKE=abc" --why "$TMP/why.md" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && grep -q 'new writes the Id take line itself' "$TMP/err" && [ "$(last "$O")" = "$was" ] \
  && [ "$(ls "$W/docs/ledger" | wc -l)" = "$n_before" ] \
  && ok "an Id take field without --id is refused before the take, in any spelling" || bad "Id take field (rc=$rc): $(cat "$TMP/err")"
h=$(COLUMNS=2000 lp new --help)
grep -q -- '--title .*plain words.*no file path, code name.*such as "' <<< "$h" && grep -q -- '--id .*Id take line is written from that take' <<< "$h" \
  && [ "$(grep -cE -- '--(why|fix|done-when) FILE .*no paragraph after its first may open in bold' <<< "$h")" = 3 ] \
  && ok "new --help states the title's rule, the bold rule and that --id writes Id take" || bad "help: $h"

# TD-350: a refusal names the id --id gave, and a provisional one only without it; --help names the values
was=$(last "$O")
lp new --id TD-900 --title typed --priority Low --type bug --why "$TMP/why.md" >/dev/null 2>"$TMP/err"; r1=$?
lp new --id TD-77 --title typed --priority Low --type bug --why "$TMP/why.md" >/dev/null 2>"$TMP/err2"; r2=$?
[ $r1 -eq 1 ] && [ "$(grep -oE 'TD-[0-9]+' "$TMP/err" | sort -u)" = TD-900 ] && grep -q "TD-900: unknown Type 'bug'" "$TMP/err" \
  && ! grep -q provisional "$TMP/err" && grep -q 'nothing was written' "$TMP/err" \
  && [ $r2 -eq 1 ] && [ "$(grep -oE 'TD-[0-9]+' "$TMP/err2" | sort -u)" = TD-077 ] && [ "$(last "$O")" = "$was" ] \
  && ok "a refusal under --id names that id, at §2.2's width, and no other, and calls it provisional nowhere" \
  || bad "--id refusal (r1=$r1 r2=$r2): $(cat "$TMP/err" "$TMP/err2")"
lp new --title typed --priority Low --type bug --why "$TMP/why.md" >/dev/null 2>"$TMP/err"; r1=$?
p=$(sed -n "s/.*refused — ⚠ \(TD-[0-9]*\): unknown Type 'bug'.*/\1/p" "$TMP/err")
lp new --id TD-001 --title typed --priority Low --type bug --why "$TMP/why.md" >/dev/null 2>"$TMP/err2"; r2=$?
[ $r1 -eq 1 ] && [ -n "$p" ] && grep -q "no id was taken and nothing was written ($p above is provisional)" "$TMP/err" \
  && [ $r2 -eq 2 ] && grep -q 'TD-001 is in the ledger' "$TMP/err2" && grep -q "$p: unknown Type" "$TMP/err2" \
  && grep -q "($p above is provisional)" "$TMP/err2" && [ "$(last "$O")" = "$was" ] \
  && ok "without --id, or with one the ledger holds, the refusal names a provisional id and says so" \
  || bad "provisional (r1=$r1 r2=$r2 p=$p): $(cat "$TMP/err" "$TMP/err2")"
lp new --id TD-000 --title typed --priority Low --why "$TMP/why.md" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 2 ] && grep -q "id is TD-n, n from 1, not 'TD-000'" "$TMP/err" && ! grep -q Traceback "$TMP/err" \
  && ok "--id TD-000 is a usage error, not a traceback" || bad "TD-000 (rc=$rc): $(cat "$TMP/err")"
for c in new set; do
  h=$(COLUMNS=2000 lp "$c" --help)
  grep -q -- '--priority PRIORITY .*High, Medium or Low' <<< "$h" && grep -q -- '--type TYPE .*debt or feature' <<< "$h" \
    && ok "$c --help names the values Priority and Type take" || bad "$c help: $h"
done

# --- TD-353: one run judges each different ledger once and parses each text once. Counted inside the package, below its
# run's memory: a refused new reads two ledgers (before and after), one that files three (after under the provisional id
# and under the real one), a set two. A second resolver object, day or run would double them.
cat > "$TMP/count.py" <<'PY'
import sys
from collections import Counter
sys.path.insert(0, sys.argv[1])
import ledger as L
judged, parsed = [], Counter()
judge, parse = L.LB._judge, L.LB._parse_entries
def _judge(*a, **k):
    judged.append(a[0])
    return judge(*a, **k)
def _parse(text):
    parsed[text] += 1
    return parse(text)
L.LB._judge, L.LB._parse_entries = _judge, _parse
rc = L.main(sys.argv[2:])
again = sum(n - 1 for n in parsed.values())
print(f"rc={rc} judged={len(judged)} different={len(set(judged))} parsed={'some' if parsed else 'none'} again={again}")
PY
count() { (cd "$W" && python3 "$TMP/count.py" "$DC/files/scripts" "$@" 2>"$TMP/err" | tail -1); }
got=$(count new --title counted --priority Low --type bug --why "$TMP/why.md")
[ "$got" = "rc=1 judged=2 different=2 parsed=some again=0" ] && grep -q "unknown Type 'bug'" "$TMP/err" \
  && ok "a refused new judges two ledgers, each once, and parses no text twice" || bad "refused new: $got: $(cat "$TMP/err")"
got=$(count new --title counted --priority Low --blocked-by "ghost#TD-001" --why "$TMP/why.md")
[ "$got" = "rc=0 judged=3 different=3 parsed=some again=0" ] \
  && [ "$(grep -c 'note — ℹ .*ghost#TD-001 is not checked — ' "$TMP/err")" = 1 ] \
  && ok "a new that files judges three ledgers, each once, parses no text twice, and still notes a blocker whose repo is not here" \
  || bad "filing new: $got: $(cat "$TMP/err")"
got=$(count set TD-001 --priority High)
[ "$got" = "rc=0 judged=2 different=2 parsed=some again=0" ] \
  && ok "a set judges two ledgers, each once, and parses no text twice" || bad "set: $got: $(cat "$TMP/err")"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
