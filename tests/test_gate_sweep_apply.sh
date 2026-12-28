#!/usr/bin/env bash
# TD-219 (slice 3), TD-384: gate_sweep.py --apply and ledger.py lift. A pass's lifts are one PR, in one commit on
# lifts/<the pass's UTC time>: a gate an open PR already lifts is left out, and so is a lift the writer or the check
# after it refuses, with an act item that asks. test_sweep_lifts_row.sh has the merge check's reading of that PR. This repo's own board items and closes
# are one sweep PR on sweep/<date>; another roster repo's board gets one PR in that repo, on
# notices/<repo>-sweep-<date> (TD-229), never on a board more visible than this repo. A person's Go a review record lacks is one PR on
# record/TD-n/go-<date> (TD-344). The checkout is left as it was.
#
# Offline: origin's fetch URL is only named (never fetched); its push URL is a bare repo here. `gh` is a PATH
# shim: `api` answers from fixture files, `pr list|diff|create` from $FIX and a log.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$DC/files/scripts"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t CADENCE_HOST=testhost TMPDIR="$TMP"
unset CADENCE_FORGE SHIFTLEAD_SESSION
mkdir -p "$HOME" "$AGENT_CADENCE_REG_DIR"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

BIN="$TMP/bin"; FIX="$TMP/fix"; mkdir -p "$BIN" "$FIX"
cat > "$BIN/gh" <<'SHIM'
#!/usr/bin/env bash
pre=""; case "$PWD" in "$OTH"|"$OTH"/*) pre=oth_ ;; esac   # gh run in the other repo's clone
echo "${pre:+oth: }$*" >> "$GH_LOG"
k() { printf %s "$1" | tr '/?=' '___'; }
case "$1 $2" in
  "api --paginate") p=${3#repos/\{owner\}/\{repo\}/}; cat "$FIX/repos__o_r__$(k "$p")"; exit $? ;;
  "api "*)
    [ -e "$FIX/$(k "$2").404" ] && { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
    [ -e "$FIX/$(k "$2")" ] && { cat "$FIX/$(k "$2")"; exit 0; } ;;
  "pr list")
    if [ "$5" = --search ]; then [ -e "$FIX/search_fail" ] && { echo "API rate limit exceeded" >&2; exit 1; }; cat "$FIX/search.json" 2>/dev/null || echo '[]'; exit 0; fi
    if [ "$3" = --head ]; then cat "$FIX/head_$(k "$4")" 2>/dev/null || echo '[]'; else cat "$FIX/${pre}open.json" 2>/dev/null || echo '[]'; fi
    exit 0 ;;
  "pr diff") cat "$FIX/diff_$3"; exit $? ;;
  "pr create")
    [ -e "$FIX/create_fail" ] && { echo "pull request create failed: GraphQL: boom" >&2; exit 1; }
    n=$(( $(grep -c 'pr create' "$GH_LOG") + 100 )); r=own; [ -n "$pre" ] && r=oth; echo "https://github.com/o/$r/pull/$n"; exit 0 ;;
esac
echo "gh-shim: unhandled: $*" >&2; exit 64
SHIM
chmod +x "$BIN/gh"
OTH="$TMP/oth"
export PATH="$BIN:$PATH" GH_LOG="$TMP/gh.log" FIX OTH
fx() { printf '%s' "$2" > "$FIX/$(printf %s "$1" | tr '/?=' '___')"; }
fx user me
fx repos/o/own '{"visibility":"private","default_branch":"main"}'
fx repos/o/oth '{"visibility":"private","default_branch":"main"}'
fx repos/o/oth/pulls/3 '{"state":"closed","merged":true}'

TODAY=$(date -u +%F)
PAST=$(python3 -c 'import datetime as d, sys; print(d.date.fromisoformat(sys.argv[1]) - d.timedelta(days=3))' "$TODAY")
# A v3 board (ledgerboard v3.0, TD-263): board <repo> <people> writes docs/user_attention/README.md and the stub,
# with no item; item <repo> … adds one item file (mkitem.py below), and prints its id.
board() {
  rm -rf "$1/docs/user_attention" "$1/docs/user_attention.md" "$1/docs/user_attention_archive.md"
  mkdir -p "$1/docs/user_attention"
  printf '# Attention\n\nLedgerboard: 3\n\nPeople: %s\n' "$2" > "$1/docs/user_attention/README.md"
  PYTHONPATH="$S" python3 -c 'import ledgerboard as LB; print(LB.board_stub("Attention", "user_attention"), end="")' > "$1/docs/user_attention.md"
}
cat > "$TMP/mkitem.py" <<'PY'
# mkitem.py <board dir> sweep <tid> <ref> <gate> <ask> <title> [edit] | act <words> <context> [edit]
# edit: done | decide:<answer>:<by> | close:<answer>:<by> (a decide that closes) — the item file as the writers make it
import datetime as d, os, secrets, sys
import ledgerboard as LB
board, mode, *a = sys.argv[1:]
t = d.date.today()
if mode == "sweep":
    it = LB._sweep_item("uncovered", a[0], a[1], a[2], ask=a[3], title=a[4])
    text, ctx, rest = it.pop("text"), it.pop("context"), a[5:]
    f = LB.item_file(text, t.isoformat(), t.isoformat(), "s", None, ctx, **it)
else:
    f = LB.item_file(a[0], t.isoformat(), t.isoformat(), "s", None, a[1], kind="act")
    rest = a[2:]
for e in rest:
    if e == "done":
        f = LB.edit_item(f, "done", why="seen", today=t)
    else:
        how, ans, by = e.split(":")
        f = LB.edit_item(f, "decide", answer=ans, by=by, today=t, close=how == "close")
iid = f"{t.isoformat()}-{secrets.token_hex(4)}"
shut = LB.parse_item(f).closed
path = os.path.join(board, LB.item_path(iid, shut[0].isoformat() if shut else None))
os.makedirs(os.path.dirname(path), exist_ok=True)
open(path, "w").write(f)
print(iid)
PY
item() { local r="$1"; shift; PYTHONPATH="$S" python3 "$TMP/mkitem.py" "$r/docs/user_attention" "$@"; }
# bshow <bare> <ref>: the board under docs/user_attention/ at <ref>, one line per item file, its path first
bshow() { local f; for f in $(git -C "$1" ls-tree -r --name-only "$2" -- docs/user_attention 2>/dev/null); do
  printf '%s: %s\n' "${f#docs/user_attention/}" "$(git -C "$1" show "$2:$f" | tr '\n' ' ')"; done; }
# boardonly <bare> <a> <b>: the diff between two refs touches files under docs/user_attention/ alone, and some
boardonly() { local d; d=$(git -C "$1" diff --name-only "$2" "$3"); [ -n "$d" ] && ! grep -qv '^docs/user_attention/' <<< "$d"; }
entry() {   # entry <dir> <n> <blocked by or -> [more body]
  { printf '## TD-%03d: entry %s\n\n**Priority:** Medium\n**Added:** 2026-01-01\n**Status:** Open\n' "$2" "$2"
    [ "$3" != - ] && printf '**Blocked by:** %s\n' "$3"
    printf '**Location:** x\n\n**Why:** y\n'
    [ -n "${4:-}" ] && printf '\n%s\n' "$4"
  } > "$1/docs/ledger/TD-$(printf %03d "$2").md"
}
mkrepo() {
  git init -q -b main "$1"; git -C "$1" remote add origin "$2"
  mkdir -p "$1/docs/ledger/archive"; printf '# Ledger\n' > "$1/docs/ledger/README.md"
  echo "$1" >> "$AGENT_CADENCE_REG_DIR/repos.txt"
}
publish() { git -C "$1" add -A && git -C "$1" commit -qm fixture && git -C "$1" update-ref refs/remotes/origin/main HEAD; }
OWN="$TMP/own"; mkrepo "$OWN" https://github.com/o/own.git
BARE="$TMP/own.git"; git init -q --bare "$BARE"; git -C "$OWN" remote set-url --push origin "$BARE"
mkrepo "$OTH" https://github.com/o/oth.git
OBARE="$TMP/oth.git"; git init -q --bare "$OBARE"; git -C "$OTH" remote set-url --push origin "$OBARE"
board "$OTH" sam; item "$OTH" act "Lift of event (gone) on o/own#TD-007 was closed" "o/own#TD-007 event (gone) lift" >/dev/null
board "$OWN" alex; item "$OWN" act "Lift of event (gone) on TD-007 was closed" "TD-007 event (gone) lift" >/dev/null
entry "$OWN" 1 "decision (alex)" '**Ask:** Ship the thing?'
entry "$OWN" 2 "decision (sam)" "$(printf '%s\n\n%s\n\n%s\n\n%s' \
  '**Ask:** Rename it, as TD-002 says in docs/plans/TD-002-name.md and a/TD-002/b, or as TD-002.?' \
  '**Context:** TD-005 decided the name (docs/plans/TD-005-name.md), and o/oth#TD-006 uses it, as SL-007 does; UTF-8 is a word.' \
  '**Answers:** Rename as TD-005 — you follow TD-005 | Drop TD-008 — nothing is renamed | Not yet' '**Lifts:** Rename as TD-005 | Drop TD-008')"
entry "$OWN" 3 "until $PAST"
entry "$OWN" 4 "event (landed)" "$(printf '**Event (landed):** the PR lands.\ncheck: pr-merged o/oth#3')"
entry "$OWN" 7 -
printf 'Prefix: SL\n' >> "$OWN/docs/ledger/README.md"   # a prefix of its own beside TD
publish "$OWN"; publish "$OTH"; git -C "$OTH" push -q "$OBARE" HEAD:refs/heads/main
git -C "$OWN" push -q "$BARE" HEAD:refs/heads/main
before=$(git -C "$OWN" rev-parse HEAD); : > "$GH_LOG"

out=$(cd "$OWN" && python3 "$S/gate_sweep.py" --apply 2>&1); rc=$?
has() { grep -qF -- "$1" <<< "$out"; }
[ "$rc" = 0 ] && has "— applied" && ok "1a --apply: exit 0" || bad "1a rc=$rc: $out"
shown() { git -C "$BARE" show "$1" 2>/dev/null; }
lifts() { git -C "$BARE" branch --format='%(refname:short)' --list 'lifts/*'; }
nolift() { [ -z "$(git -C "$BARE" branch --list 'lift/*')" ]; }   # the head of a lift to itself, gone since TD-384
wipe() { local b; for b in $(git -C "$BARE" branch --format='%(refname:short)' --list 'lift*/*' 'sweep/*' 'record/*'); do git -C "$BARE" branch -q -D "$b"; done; }
at() { shown "$(lifts):docs/ledger/TD-$1.md"; }   # an entry as the one lifts PR leaves it
LB=$(lifts)
grep -qE "^lifts/($TODAY|$(date -u +%F))T[0-9]{4}Z$" <<< "$LB" && [ "$(grep -c '^pr create --head lift' "$GH_LOG")" = 1 ] && nolift \
  && ok "2a a pass's lifts are one PR, on lifts/<the pass's UTC time>" || bad "2a: $LB / $out"
t3=$(at 003)
! grep -q 'Blocked by' <<< "$t3" && grep -q "gate lifted: until $PAST — by testhost; date reached" <<< "$t3" \
  && ok "2b an until reached: the gate gone and logged" || bad "2b: $t3 / $out"
grep -q "gate lifted: event (landed) — by testhost; pr-merged passed; o/oth#3" <<< "$(at 004)" \
  && ok "2c a passed event beside it, the evidence logged" || bad "2c: $(at 004)"
[ "$(git -C "$BARE" diff --name-only main "$LB" | tr '\n' ' ')" = "docs/ledger/TD-003.md docs/ledger/TD-004.md " ] \
  && [ "$(git -C "$BARE" rev-list --count "main..$LB")" = 1 ] && ok "2d the lifts PR is one commit and changes its entries alone" || bad "2d: $(git -C "$BARE" diff --name-only main "$LB")"
grep -q "^pr create --head $LB --base main --title ledger: gate sweep $TODAY — 2 gates lifted --body - lift: TD-003 until $PAST — date reached$" "$GH_LOG" \
  && grep -qx -- '- lift: TD-004 event (landed) — o/oth#3' "$GH_LOG" && has "lifts: opened https://github.com/o/own/pull/" && has "no review where its review row passes" \
  && ok "2e its title counts the gates, its body has a line for each, and the run says how to merge it" || bad "2e: $(grep 'pr create' "$GH_LOG") / $out"
b=$(bshow "$BARE" "sweep/$TODAY")
grep -q 'Ship the thing?.*Context:\*\* TD-001 decision (alex)' <<< "$b" && ok "3a the sweep PR files this board's decide item" || bad "3a: $b / $out"
grep -q '^archive/.*Lift of event (gone) on TD-007 was closed.*Closed:\*\* .* the gate sweep' <<< "$b" \
  && ok "3b ... and closes an item whose gate is gone" || bad "3b: $b"
ob=$(bshow "$OBARE" "notices/o-own-sweep-$TODAY")
! grep -q 'Rename it' <<< "$b" && grep -qF 'Rename it, as o/own#TD-002 says in docs/plans/TD-002-name.md and a/TD-002/b, or as o/own#TD-002.?' <<< "$ob" && grep -q 'Context:\*\* o/own#TD-002 decision (sam)' <<< "$ob" \
  && has "board github.com/o/oth: opened https://github.com/o/oth/pull/" \
  && ok "3c another repo's board: its item in a PR there, on notices/o-own-sweep-<date>, the entry named o/own#TD-n — a path's id left as written (TD-274)" || bad "3c: $out / $ob"
grep -qF 'o/own#TD-005 decided the name (docs/plans/TD-005-name.md), and o/oth#TD-006 uses it, as o/own#SL-007 does; UTF-8 is a word' <<< "$ob" \
  && grep -qF '**Answers:** Rename as o/own#TD-005 — you follow o/own#TD-005 | Drop o/own#TD-008 — nothing is renamed | Not yet **Lifts:** Rename as o/own#TD-005 | Drop o/own#TD-008 ' <<< "$ob" \
  && ok "3g ... and so is every other entry its words, its context and its answers name (TD-420)" || bad "3g: $ob"
grep -q "^oth: pr create --head notices/o-own-sweep-$TODAY --base main --title board: o/own's gate sweep $TODAY — 1 filed" "$GH_LOG" \
  && boardonly "$OBARE" main "notices/o-own-sweep-$TODAY" \
  && [ "$(git -C "$OTH" worktree list | wc -l)" = 1 ] && [ -z "$(git -C "$OTH" branch --list 'notices/*')" ] \
  && grep -q '^archive/.*Lift of event (gone) on o/own#TD-007 was closed.*Closed:\*\* .* the gate sweep of o/own' <<< "$ob" \
  && ok "3e ... opened on that repo's forge, its board alone (a close there too), its clone left as it was" || bad "3e: $(grep 'oth:' "$GH_LOG") / $(git -C "$OTH" worktree list)"
boardonly "$BARE" main "sweep/$TODAY" && ok "3d the sweep PR changes the board alone" || bad "3d"
t=$(grep "^pr create --head sweep/$TODAY " "$GH_LOG" | sed 's/.* --title //; s/ --body .*//')
[ "$t" = "board: gate sweep $TODAY — 1 filed, 1 closed" ] && ! grep -qE 'TD-[0-9]' <<< "$t" \
  && ok "3f the own-board sweep PR's title names no TD, so the cadence check's ledger row reads it NA (TD-276)" || bad "3f: $t"
[ "$(git -C "$OWN" rev-parse HEAD)" = "$before" ] && [ -z "$(git -C "$OWN" status --porcelain)" ] \
  && [ "$(git -C "$OWN" worktree list | wc -l)" = 1 ] && [ -z "$(git -C "$OWN" branch --list 'lift*/*' 'sweep/*')" ] \
  && [ -z "$(ls "$TMP" | grep gate-sweep-)" ] \
  && ok "4a the checkout as it was: no commit, no edit, no worktree, branch or temp dir left" || bad "4a: $(git -C "$OWN" worktree list; git -C "$OWN" branch)"

# TD-382 (cadence.md §2.2): bare <text> names each bare TD-n in it that is no entry of the fixture's own ledger: this
# repo's own id, which the repo that reads it takes for its entry. bare_oth <text>: any bare id at all, since
# another repo's board and PR name none of the swept repo's bare either. An id in a path or a branch is no bare id.
ids() { grep -oP '(?<![#\w/.-])TD-\d+(?![\w/-]|\.\w)' <<< "$1" | sort -u; }
bare() { local i; for i in $(ids "$1"); do [ -n "$(find "$OWN/docs/ledger" -name "$i.md")" ] || echo "$i"; done; }
bare_oth() { ids "$1"; }
prs() { awk -v p="$1" '/^(oth: )?(pr|api) /{on = index($0, p) == 1} on' "$GH_LOG"; }   # the logged PRs, body and all, opened by a command that starts so
mine=$(prs "pr create"); theirs=$(prs "oth: pr create")
grep -qF 'The gate sweep (agent-cadence#TD-219; ledgerboard' <<< "$mine" \
  && [ -z "$(bare "$mine$b")" ] && ok "4b the lift and sweep PRs and the board hold no bare id of this repo's (TD-382)" || bad "4b: $(bare "$mine$b") in $mine / $b"
grep -qF 'names the person (agent-cadence#TD-229)' <<< "$theirs" && grep -qF 'file: [decide] Rename it, as o/own#TD-002 says' <<< "$theirs" \
  && [ -z "$(bare_oth "$theirs$ob")" ] && ok "4c another repo's PR and board hold no bare id, the swept repo's included (TD-382)" || bad "4c: $(bare_oth "$theirs$ob") in $theirs / $ob"

# 5. idempotent: the PRs open, a second run opens nothing
# pr <number> <head> [author] [fork: true|false] [body] [entry whose file it changes]: one open PR as gh lists it
pr() { python3 -c 'import json,sys; n,h,a,f,b,e=(sys.argv[1:]+["me","false","",""][len(sys.argv)-3:])[:6]; print(json.dumps({"number":int(n),"headRefName":h,"author":{"login":a},"isCrossRepository":f=="true","body":b,"files":[{"path":f"docs/ledger/{e}.md"}] if e else []}))' "$@"; }
opened() { local IFS=,; printf '[%s]' "$*" > "$FIX/open.json"; }
sweep() { out=$(cd "$OWN" && python3 "$S/gate_sweep.py" --apply 2>&1); rc=$?; }
LINES="- lift: TD-003 until $PAST — date reached
- lift: TD-004 event (landed) — o/oth#3"
opened "$(pr 100 "$LB" me false "$LINES")" "$(pr 102 "sweep/$TODAY")"
printf '[{"number":55,"headRefName":"notices/o-own-sweep-%s","files":[]}]' "$TODAY" > "$FIX/oth_open.json"
n0=$(grep -c '^pr create' "$GH_LOG"); m0=$(grep -c '^oth: pr create' "$GH_LOG")
out=$(cd "$OWN" && python3 "$S/gate_sweep.py" --apply 2>&1)
[ "$(grep -c '^oth: pr create' "$GH_LOG")" = "$m0" ] && has "board github.com/o/oth: an earlier sweep PR #55 from this repo is open there" \
  && ok "5b an earlier sweep PR from this repo open on the other repo: nothing opened there, said" || bad "5b: $out"
[ "$(grep -c '^pr create' "$GH_LOG")" = "$n0" ] && has "lift TD-003 until $PAST: PR #100 already lifts it — nothing to do" \
  && has "board: an earlier sweep PR #102 is open" && ok "5a a second run: nothing opened, each open PR named" || bad "5a: $out"

# 6. what holds a gate back: an open PR of this repo's own login that lifts it, and nothing else
wipe
logs() { printf -- '--- a/docs/ledger/TD-%s.md\n+++ b/docs/ledger/TD-%s.md\n+- %s: gate lifted: %s — by elsewhere; pr-merged passed; o/oth#3\n' "$1" "$1" "$TODAY" "$2" > "$FIX/diff_$3"; }
logs 004 "event (landed)" 7; opened "$(pr 7 lift/TD-004/landed me false "" TD-004)"; sweep
has "lift TD-004 event (landed): PR #7 already lifts it — nothing to do" && [ -z "$(at 004 | grep 'gate lifted')" ] && grep -q 'gate lifted' <<< "$(at 003)" \
  && ok "6a an old lift/ PR's diff lifts one gate: that one is left out, the other lifted" || bad "6a: $out"
wipe; opened "$(pr 8 lifts/2026-01-01T0000Z me false "- lift: TD-003 until $PAST — date reached")"; sweep
has "lift TD-003 until $PAST: PR #8 already lifts it" && [ -z "$(at 003 | grep 'gate lifted')" ] && grep -q 'gate lifted' <<< "$(at 004)" && ! grep -q '^pr diff 8' "$GH_LOG" \
  && ok "6b an open lifts/ PR holds each gate of its lines, whatever its commit now holds" || bad "6b: $out"
wipe; logs 004 "event (landed)" 9
opened "$(pr 9 theirs them false "" TD-004)" "$(pr 10 lifts/a them false "$LINES")" "$(pr 11 lifts/b me true "$LINES")"; sweep
grep -q 'gate lifted' <<< "$(at 003)" && grep -q 'gate lifted' <<< "$(at 004)" && ok "6c another login's PR and a fork's hold nothing back, by their diff or their body" || bad "6c: $out"
wipe; rm "$FIX/user"; opened "$(pr 12 lifts/a them false "- lift: TD-003 until $PAST — date reached")" "$(pr 11 lifts/b me true "$LINES")"; sweep
[ -z "$(at 003 | grep 'gate lifted')" ] && grep -q 'gate lifted' <<< "$(at 004)" && ok "6d a login the forge does not name: a branch of this repo holds its gate, a fork's does not" || bad "6d: $out"
fx user me; wipe
printf -- '--- a/docs/ledger/TD-003.md\n+++ b/docs/ledger/TD-003.md\n+- %s: a note\n--- a/docs/ledger/TD-009.md\n+++ b/docs/ledger/TD-009.md\n+- %s: gate lifted: until %s — by x; date reached\n' "$TODAY" "$TODAY" "$PAST" > "$FIX/diff_13"
opened "$(pr 13 someone me false "" TD-003)"; sweep
grep -q 'gate lifted' <<< "$(at 003)" && ok "6e a PR that changes the entry and lifts a gate of that name from another: this one is lifted" || bad "6e: $out"
wipe; rm "$FIX/diff_13"; sweep
[ "$rc" = 1 ] && has "lift TD-003 until $PAST: not done — " && [ -z "$(at 003 | grep 'gate lifted')" ] && grep -q 'gate lifted' <<< "$(at 004)" \
  && ok "6f a PR whose diff cannot be read holds back its entry's lift alone, said, exit 1" || bad "6f rc=$rc: $out"
wipe; opened
printf '[{"number":14,"state":"CLOSED","headRefName":"lifts/2026-01-01T0000Z","body":"- lift: TD-003 until %s — date reached"}]' "$PAST" | tee "$FIX/search.json" > "$FIX/head_lift_TD-003_until-$PAST"; sweep
grep -q 'gate lifted' <<< "$(at 003)" && ! grep -q 'Lift of until' <<< "$(bshow "$BARE" "sweep/$TODAY")" && ! grep -qE '^pr (close|edit|merge)' "$GH_LOG" && nolift \
  && ok "6g a closed one holds nothing: lifted again, nobody asked; and the sweep closes none" || bad "6g: $out"
rm "$FIX/search.json" "$FIX/head_lift_TD-003_until-$PAST"
# TD-456: a PR of more files than gh lists. big <n> <files it changes> <files the REST list gives> [entry, last in that list]
big() { python3 - "$FIX/repos__o_r__pulls_$1_files_per_page_100" "$@" <<'PY'
import json, sys
at, n, count, listed, *e = sys.argv[1:]
names = [f"a/{i:04}" for i in range(int(listed) - len(e))] + [f"docs/ledger/{x}.md" for x in e]
json.dump([{"filename": x} for x in names], open(at, "w"))
print(json.dumps({"number": int(n), "headRefName": f"big{n}", "author": {"login": "me"}, "isCrossRepository": False, "body": "",
                  "changedFiles": int(count), "files": [{"path": x} for x in names[:100]]}))
PY
}
wipe; opened "$(big 15 350 350 TD-003)"; sweep
[ "$rc" = 1 ] && has "lift TD-003 until $PAST: not done — " && [ -z "$(at 003 | grep 'gate lifted')" ] && grep -q 'gate lifted' <<< "$(at 004)" && ! has "could not all be read" \
  && ok "6h an entry's file past the first 100, the diff refused: that lift alone is left undone" || bad "6h rc=$rc: $out"
wipe; opened "$(big 16 3500 3000)"; sweep
[ "$rc" = 1 ] && has "note: #16's changed files could not all be read: GitHub lists 3000 and counts 3500" \
  && has "lift TD-003 until $PAST: not done — #16's changed files" && has "lift TD-004 event (landed): not done — #16's changed files" && [ -z "$(lifts)" ] && has "board: opened " \
  && ok "6i a list cut and the diff refused: it may hold any entry, so no lift, said, and the sweep's other writes go on" || bad "6i rc=$rc: $out"
wipe; logs 004 "event (landed)" 16; sweep
has "lift TD-004 event (landed): PR #16 already lifts it" && grep -q 'gate lifted' <<< "$(at 003)" && ok "6j ... its diff readable: the gate it lifts is left out, the other lifted" || bad "6j: $out"
rm "$FIX/diff_16"; opened

# 8. a lift that cannot be written is taken back out, the rest go on, and the board asks once
wipe; cp "$OWN/docs/ledger/TD-003.md" "$TMP/td3"; cp "$OWN/docs/ledger/TD-004.md" "$TMP/td4"
entry "$OWN" 3 "until $PAST" '**Ask:** Should it wait?'                    # an old fault only --check --since reports
entry "$OWN" 5 "until $PAST"; sed -i 's/^\*\*Why:\*\* y/**Why:** y\n\n**Log:**\n- 2026-01-02: one\n\n**Log:**\n- 2026-01-03: two/' "$OWN/docs/ledger/TD-005.md"   # two Logs: the writer refuses
publish "$OWN"; git -C "$OWN" push -q -f "$BARE" HEAD:refs/heads/main
grep -q '⚠ TD-003' <<< "$(cd "$OWN" && python3 "$S/ledger.py" --check 2>&1)" && bad "8 the plain check calls TD-003's fault an error too"
sweep
[ "$rc" = 1 ] && has "lift TD-005 until $PAST: not done — ledger.py lift: " && has "lift TD-003 until $PAST: not done — ledger.py --check: " \
  && [ "$(git -C "$BARE" diff --name-only main "$(lifts)")" = docs/ledger/TD-004.md ] && grep -q "title ledger: gate sweep $TODAY — 1 gate lifted " <<< "$(grep '^pr create --head lifts' "$GH_LOG" | tail -1)" \
  && ok "8a one the writer refuses and one the check after it refuses: left out and said, the third lands" || bad "8a rc=$rc: $out"
b=$(bshow "$BARE" "sweep/$TODAY")
[ "$(grep -c "\[act\]\|Kind:\*\* act" <<< "$b")" -ge 2 ] && grep -q "Lift of until $PAST on TD-003 could not be written: ledger.py --check: .*Context:\*\* TD-003 until $PAST lift" <<< "$b" \
  && grep -q "Lift of until $PAST on TD-005 could not be written: ledger.py lift: .*Context:\*\* TD-005 until $PAST lift" <<< "$b" \
  && ok "8b an act item asks about each, in the words of the refusal or the error" || bad "8b: $b"
printf '[{"number":120,"state":"MERGED","headRefName":"sweep/%s","body":"- file: [act] x — Context: TD-003 until %s lift\\n- file: [act] y — Context: TD-005 until %s lift"}]' "$TODAY" "$PAST" "$PAST" > "$FIX/search.json"
wipe; sweep
has "lift TD-003 until $PAST: asked about already" && ! grep -q "Lift of until" <<< "$(bshow "$BARE" "sweep/$TODAY")" && ok "8c asked in a sweep PR this clone has not fetched the merge of: tried again, not asked again" || bad "8c: $out"
sed -i 's/MERGED/CLOSED/' "$FIX/search.json"; wipe; sweep
grep -q "Lift of until $PAST on TD-003" <<< "$(bshow "$BARE" "sweep/$TODAY")" && ok "8h asked in a sweep PR since closed: asked again" || bad "8h: $out"
wipe; : > "$FIX/search_fail"; sweep; rm "$FIX/search_fail"
[ "$rc" = 1 ] && has "lifts: opened https://github.com/o/own/pull/" && has "lift TD-005 until $PAST: not done — ledger.py lift: " \
  && has "lift TD-005 until $PAST: not asked about, left for the next sweep — " && has "board: opened " \
  && ok "8i a search the forge refuses costs that item alone: the lifts PR is said and the board's items still go" || bad "8i rc=$rc: $out"
rm "$FIX/search.json"; wipe; sweep   # the sweep PR that asks, landed here
git -C "$OWN" fetch -q "$BARE" "sweep/$TODAY" && git -C "$OWN" merge -q --ff-only FETCH_HEAD && git -C "$OWN" update-ref refs/remotes/origin/main HEAD
wipe; sweep
has "lift TD-005 until $PAST: asked about already" && ! grep -q "Lift of until" <<< "$(bshow "$BARE" "sweep/$TODAY")" && ok "8d the items on the board: not filed again" || bad "8d: $out"
cp "$TMP/td3" "$OWN/docs/ledger/TD-003.md"; entry "$OWN" 5 "until $PAST"; publish "$OWN"; wipe; sweep
[ "$rc" = 0 ] && grep -q 'gate lifted' <<< "$(at 003)" && grep -q 'gate lifted' <<< "$(at 005)" && grep -q 'gate lifted' <<< "$(at 004)" \
  && ok "8e the entries mended: the next pass lifts them" || bad "8e rc=$rc: $out"
said=$(cd "$S" && python3 - <<'PY'
import json, subprocess
from pathlib import Path
import gate_sweep as G
def answers(rc, out):
    G._ledger_py = lambda wt, *a: subprocess.CompletedProcess(a, rc, out, "boom")
    try:
        return sorted(G._check_errors(Path("."), "x").values())
    except RuntimeError:
        return "raised"
f = lambda kind, level: {"id": "TD-1", "kind": kind, "level": level, "text": kind}
print(answers(2, ""), answers(0, "no json"), answers(1, json.dumps({"flags": [f("cross-repo", "error"), f("bad", "error"), f("info", "info")]})))
PY
)
[ "$said" = "raised raised ['bad']" ] && ok "8j a check that cannot run is an error, never no faults; a cross-repo fault is left out" || bad "8j: $said"
said=$(cd "$S" && python3 - "$PAST" <<'PY'
import sys
import gate_sweep as G, ledgerboard as LB
x = {"id": "TD-003", "gate": f"until {sys.argv[1]}"}
for why in ("a plain reason.", "`half a code span", "x " * 900, "two\nlines", "", "Context: y. Due: z. Decided: q"):
    it = G._lift_item(x, why)
    LB.item_file(it["text"], sys.argv[1], sys.argv[1], None, None, it["context"], kind="act")
print("all")
PY
)
[ "$said" = all ] && ok "8f whatever the refusal says, the item can be written, so no other item waits on it" || bad "8f: $said"
printf '# Ledger\n\nLedgerboard: 4\nPeople: alex, sam\n' > "$OWN/docs/ledger/README.md"; entry "$OWN" 3 "until $PAST" '**Ask:** Should it wait?'; publish "$OWN"; wipe; sweep
has "lift TD-003 until $PAST: not done — " && ! grep -q "Lift of until" <<< "$(bshow "$BARE" "sweep/$TODAY")" && grep -q 'gate lifted' <<< "$(at 004)" \
  && ok "8g a ledger at 4, whose board holds notes: no item, the rest lifted (its entry instead: test_gate_sweep_moved.sh)" || bad "8g: $out"
git -C "$OWN" reset -q --hard "$before"; git -C "$OWN" update-ref refs/remotes/origin/main HEAD; git -C "$OWN" push -q -f "$BARE" HEAD:refs/heads/main

# 9. a PR the forge will not open, and a branch left on origin with no PR
wipe; : > "$FIX/create_fail"; sweep
[ "$rc" = 1 ] && has "lifts: not done — pull request create failed: GraphQL: boom — the PR was not opened; lifts/" && has "was deleted from origin again" \
  && [ -z "$(lifts)" ] && ok "9a create fails after the push: the branch is taken back, exit 1" || bad "9a rc=$rc: $out / $(git -C "$BARE" branch)"
rm "$FIX/create_fail"; wipe
x=$(git -C "$OWN" commit-tree "$before^{tree}" -p "$before" -m "someone's")
for m in 0 1 2 3; do git -C "$OWN" push -q "$BARE" "$x:refs/heads/lifts/$(date -u -d "+$m min" +%FT%H%MZ)"; done; sweep   # the minute may turn before it reads the clock
has "lifts: not done — git push lifts/" && has "delete it there (git push origin --delete lifts/" && [ "$(for b in $(lifts); do git -C "$BARE" rev-parse "$b"; done | sort -u)" = "$x" ] \
  && ok "9b a branch on origin with no PR: never forced over, named to delete" || bad "9b: $out"
wipe
[ "$(git -C "$OWN" worktree list | wc -l)" = 1 ] && [ -z "$(git -C "$OWN" branch --list 'lift*/*' 'sweep/*')" ] && [ -z "$(ls "$TMP" | grep gate-sweep-)" ] \
  && ok "9c after the failures: no worktree, branch or temp dir left" || bad "9c: $(git -C "$OWN" worktree list; git -C "$OWN" branch)"

# 10. a board more visible than this repo is never written: its items carry this repo's entries' words
git -C "$OBARE" branch -q -D "notices/o-own-sweep-$TODAY"
# ... and first: `ledger.py set`'s notices PR of a repo named own-sweep is no earlier sweep PR
printf '[{"number":56,"headRefName":"notices/o-own-sweep-TD-005-sam","files":[]}]' > "$FIX/oth_open.json"
out=$(cd "$OWN" && python3 "$S/gate_sweep.py" --apply 2>&1)
has "board github.com/o/oth: opened https://github.com/o/oth/pull/" && ok "10b a set notices branch sharing the prefix does not block the sweep's PR" || bad "10b: $out"
rm -f "$FIX/oth_open.json"; git -C "$OBARE" branch -q -D "notices/o-own-sweep-$TODAY"
fx repos/o/oth '{"visibility":"public","default_branch":"main"}'
m0=$(grep -c '^oth: pr create' "$GH_LOG")
out=$(cd "$OWN" && python3 "$S/gate_sweep.py" --apply 2>&1)
has "board github.com/o/oth: not written — o/oth is public, more visible than this repo (private)" \
  && [ "$(grep -c '^oth: pr create' "$GH_LOG")" = "$m0" ] && [ -z "$(git -C "$OBARE" branch --list 'notices/*')" ] \
  && ok "10a a public repo's board, a private repo's sweep: not written, said" || bad "10a: $out"
fx repos/o/oth '{"visibility":"private","default_branch":"main"}'

# 12. another roster repo's board still v2 (TD-263): read, but never written — the skip names its split
wipe
git -C "$OBARE" branch -q -D "notices/o-own-sweep-$TODAY" 2>/dev/null
rm -rf "$OTH/docs/user_attention"; printf '# Attention\n\nPeople: sam\n\n## Needs the user\n\n- (none)\n' > "$OTH/docs/user_attention.md"
publish "$OTH"; git -C "$OTH" push -q -f "$OBARE" HEAD:refs/heads/main
m0=$(grep -c '^oth: pr create' "$GH_LOG")
out=$(cd "$OWN" && python3 "$S/gate_sweep.py" --apply 2>&1)
has "board github.com/o/oth: not done — github.com/o/oth's board cannot be written: a v2 board (split first: board.py split) — github.com/o/oth splits its board first, in its own v3.0 bump" \
  && [ "$(grep -c '^oth: pr create' "$GH_LOG")" = "$m0" ] && [ -z "$(git -C "$OBARE" branch --list 'notices/*')" ] \
  && ok "12a a v2 board on the roster: read, not written, the skip naming its split" || bad "12a: $out"

# 7. ledger.py lift: a host's lift only
W="$TMP/w"; git clone -q -b main "$BARE" "$W" 2>/dev/null
out=$(cd "$W" && python3 "$S/ledger.py" lift TD-001 --gate "decision (alex)" --by testhost 2>&1); rc=$?
[ "$rc" = 2 ] && grep -q "a decision is lifted by its person" <<< "$out" && ok "7a ledger.py lift refuses a decision" || bad "7a rc=$rc: $out"
out=$(cd "$W" && python3 "$S/ledger.py" lift TD-004 --gate "event (landed)" --by testhost --evidence o/oth#4 2>&1); rc=$?
[ "$rc" = 1 ] && grep -q "refused, nothing written" <<< "$out" && [ -z "$(git -C "$W" status --porcelain)" ] \
  && ok "7b ... and evidence that is not its own check's" || bad "7b rc=$rc: $out"

# 13. a person's Go pressed in a tool reaches the design's review record (TD-344): one PR of its own on
# record/TD-n/go-<date>. Each design below has a review record and an answered board item; what differs is said.
wipe; rm -f "$OWN"/docs/ledger/TD-00*.md; mkdir -p "$OWN/docs/reviews"; board "$OWN" "Alex, sam"
read -r LOCAL BEFORE AFTER <<< "$(python3 -c 'import datetime as d; t = d.date.today(); print(t, t - d.timedelta(days=2), t + d.timedelta(days=2))')"
cat > "$TMP/rounds.py" <<'PY'
# rounds.py <board dir> <context> <answer> <by> <decided> [start]: a closed decide item — an end-of-rounds one, or
# with `start` one offering Go | Not yet; its detail and answers as the writers make them
import datetime as d, os, secrets, sys
import ledgerboard as LB
board, ctx, ans, by, day, *start = sys.argv[1:]
day = d.date.fromisoformat(day)
offered = ["Go — a session builds it", "Not yet — nobody picks it until you say"] if start else \
    ["Go — a session builds it", "One more round — a session runs one more", "Hold: <note> — a session revises it"]
f = LB.item_file("Build the design?", day.isoformat(), day.isoformat(), "s", None, ctx, kind="decide", answers=offered,
                 default=0, detail={"context": ["c"], "question": "Build it?", "recommended": "r.", "otherwise": "o."})
f = LB.edit_item(f, "decide", answer=ans, by=by, today=day, close=ans == "Go")
if ans != "Go":   # a work order: a session acts on it, then closes it
    f = LB.edit_item(f, "done", why="acted on", today=day)
path = os.path.join(board, LB.item_path(f"{day.isoformat()}-{secrets.token_hex(4)}", day.isoformat()))
os.makedirs(os.path.dirname(path), exist_ok=True)
open(path, "w").write(f)
PY
rounds() { PYTHONPATH="$S" python3 "$TMP/rounds.py" "$OWN/docs/user_attention" "$@" || bad "13 fixture: $*"; }
rec() {   # rec <n> <decided> <go by, or - for no such line> [its review's date]
  { printf '# Review record: TD-%03d\n\n<!--\n**Decided:** pending\n**Go by:** pending\n-->\n**Design:** docs/plans/x.md\n**Class:** in-repo\n**Decided:** %s\n**Source:** rounds\n**Reach:** far-reaching — r\n' "$1" "$2"
    [ "$3" = - ] || printf '**Go by:** %s\n' "$3"
    printf '**Holds:** none\n\n| review | round | role | model | tokens | date |\n|---|---|---|---|---|---|\n| R1 | 1 | design | m | 1 | %s |\n' "${4:-$BEFORE}"
  } > "$OWN/docs/reviews/TD-$(printf %03d "$1").md"
}
lifted() { printf '**Log:**\n- %s: gate added: decision (Alex)\n- %s: gate lifted: decision (Alex) — by %s; answer "%s"' "$BEFORE" "$LOCAL" "${2:-Alex}" "${1:-Go}"; }
design() { entry "$OWN" "$1" "${2:--}" "${3:-$(lifted)}"; }   # design <n> [blocked by] [log]
go() { rounds "TD-$(printf %03d "$1") decision (Alex)" "${2:-Go}" "${3:-Alex}" "${4:-$LOCAL}"; }
design 30; rec 30 pending pending; go 30
sed -i -e '/^\*\*Design:/s/$/ (on `<!--`)/' -e '$s/$/\n\nand `-->`/' "$OWN/docs/reviews/TD-030.md"   # quoted marks hide no header line (TD-354)
design 31; rec 31 pending -; go 31; mv "$OWN/docs/ledger/TD-031.md" "$OWN/docs/ledger/archive/"   # no Go by: line; the entry archived
design 32 "decision (Alex)"; rec 32 pending pending; go 32                       # gated still
design 33 - "$(lifted 'Back to Design')"; rec 33 pending pending; go 33          # another answer lifted it
design 34; rec 34 pending pending; go 34 Go Alex "$BEFORE"; go 34 "One more round"   # answered again since
design 35; rec 35 pending pending "$AFTER"; go 35                                # reviewed since
design 36; rec 36 pending judge; go 36                                           # the judge's Go
design 37; rec 37 pending pending; rounds "TD-037 decision (Alex)" Go Alex "$LOCAL" start   # the Go to start it
design 38 - "$(lifted Go sam)"; rec 38 pending pending; go 38 Go sam             # not the gate's person
design 39 - "$(lifted; printf '\n- %s: gate added: decision (Alex)\n- %s: gate lifted: decision (Alex) — by sam; override: away' "$LOCAL" "$LOCAL")"
rec 39 pending pending; go 39                                                    # gated again, then overridden
design 40; rec 40 "$LOCAL" Alex; go 40                                           # written already
design 41 - "$(lifted; printf '\n- %s: gate lift skipped: TD-031 no longer carries decision (Alex)' "$LOCAL")"
rec 41 pending pending; go 41                                                    # its lift skipped a part: still its Go
L0=$(python3 -c 'import datetime as d; print(d.date.today() - d.timedelta(days=9))')
design 42 - "$(printf '**Log:**\n- %s: gate added: decision (Alex)\n- %s: gate lifted: decision (Alex) — by Alex; answer "Go"\n- %s: gate added: decision (Alex)\n- %s: gate lifted: decision (Alex) — by Alex; answer "Go"' "$L0" "$L0" "$L0" "$LOCAL")"
rec 42 pending pending "$L0"; go 42 Go Alex "$L0"                                # gated again that day, lifted days later: another Go
design 43; rec 43 "$LOCAL" -; go 43                                              # Decided: written, no Go by: line
publish "$OWN"; git -C "$OWN" push -q -f "$BARE" HEAD:refs/heads/main; echo "[]" > "$FIX/open.json"
js=$(cd "$OWN" && python3 "$S/gate_sweep.py" --json 2>&1)
got=$(python3 -c 'import json,sys; print(" ".join("%s/%s/%s" % (r["id"], r["person"], r["date"]) for r in json.loads(sys.argv[1])["records"]))' "$js" 2>&1)
[ "$got" = "TD-030/Alex/$LOCAL TD-031/Alex/$LOCAL TD-041/Alex/$LOCAL TD-043/Alex/$LOCAL" ] \
  && ok "13a the plan names a lifted Go its record lacks (a live entry's, an archived one's, one whose lift skipped a part, one half written) and no other: gated still, lifted by another answer, answered again, reviewed since, the judge's, a Go to start, not the gate's person's, overridden since, written already, lifted by a later Go" || bad "13a: $got / $js"
cat > "$TMP/unread.py" <<'PY'
import datetime as d, sys
from pathlib import Path
import gate_sweep as G
real = G.read
def read(io, path, where):
    if path.endswith("reviews/TD-030.md"):
        raise G.Unreadable("TD-030 boom")
    return real(io, path, where)
G.read = read
p = G.plan(Path("."), [], G.E.Runner(Path(".")), today_utc=d.date.today(), today_local=d.date.today())
print(p["records_unread"], [r["id"] for r in p["records"]])
PY
u=$(cd "$OWN" && PYTHONPATH="$S" python3 "$TMP/unread.py" 2>&1)
[ "$u" = "['TD-030 boom'] ['TD-031', 'TD-041', 'TD-043']" ] && ok "13j a record that cannot be read is named, and the rest of the plan stands" || bad "13j: $u"
[ -z "$(git -C "$BARE" branch --list 'record/*')" ] && ok "13b the plan writes nothing" || bad "13b"
: > "$GH_LOG"; out=$(cd "$OWN" && python3 "$S/gate_sweep.py" --apply 2>&1); rc=$?
B30="record/TD-030/go-$LOCAL"
d=$(git -C "$BARE" diff -U0 main "$B30" | grep -E '^[-+][^-+]')
[ "$rc" = 0 ] && has "record TD-030 Go by Alex: opened" && [ "$(git -C "$BARE" diff --name-only main "$B30")" = docs/reviews/TD-030.md ] \
  && [ "$d" = "$(printf -- '-**Decided:** pending\n+**Decided:** %s\n-**Go by:** pending\n+**Go by:** Alex' "$LOCAL")" ] \
  && ok "13c --apply: a PR of its own changes those two lines alone, a form in a comment left as it is" || bad "13c rc=$rc: $out / $d"
grep -A1 '^\*\*Reach' <<< "$(shown "record/TD-031/go-$LOCAL:docs/reviews/TD-031.md")" | grep -qx '\*\*Go by:\*\* Alex' \
  && ok "13d a record with no Go by: line gains one after its Reach:" || bad "13d: $(shown "record/TD-031/go-$LOCAL:docs/reviews/TD-031.md")"
t=$(grep "^pr create --head $B30 " "$GH_LOG" | sed 's/.* --title //; s/ --body .*//')
[ "$t" = "review record: Alex's Go of $LOCAL, as the board holds it (gate sweep)" ] && ok "13e its title names no TD (TD-276)" || bad "13e: $t"
p=$(prs "pr create --head record/")
grep -qF 'nothing else (agent-cadence#TD-344)' <<< "$p" && [ -z "$(bare "$p")" ] && ok "13n a Go's PR holds no bare id of this repo's (TD-382)" || bad "13n: $(bare "$p") in $p"
[ -z "$(git -C "$OWN" status --porcelain)" ] && [ "$(git -C "$OWN" worktree list | wc -l)" = 1 ] && [ -z "$(git -C "$OWN" branch --list 'record/*')" ] \
  && ok "13f the checkout as it was" || bad "13f"

# ... and the reach row, which failed the design's far-reaching build, passes on the record as written
cat > "$TMP/reach.py" <<'PY'
import subprocess
import check_cadence as K
sha = lambda r: subprocess.check_output(["git", "rev-parse", r], text=True).strip()
K.pr_ends = lambda pr, root: (sha("HEAD~1"), sha("HEAD"), None)
print(K.row_reach({"state": "open", "title": "TD-050: build", "files": ["files/a"]}, "."))
PY
reach() {   # reach <a branch of $BARE>: the row for a build of TD-030 cut from it
  local w="$TMP/rw"; rm -rf "$w"; git clone -q -b "$1" "$BARE" "$w" 2>/dev/null || return 1
  mkdir -p "$w/files"; printf '[far-reaching]\npaths = ["files/**"]\n' > "$w/docs/cadence.toml"
  entry "$w" 50 -; sed -i 's/^\*\*Status:\*\* Open$/&\n**Part of:** TD-030/' "$w/docs/ledger/TD-050.md"
  git -C "$w" add -A; git -C "$w" commit -qm base; echo x > "$w/files/a"; git -C "$w" add -A; git -C "$w" commit -qm build
  (cd "$w" && PYTHONPATH="$S" python3 "$TMP/reach.py")
}
a=$(reach main 2>&1); b=$(reach "$B30" 2>&1)
grep -q "'fail'" <<< "$a" && grep -q "Go is by pending" <<< "$a" && grep -q "'pass'" <<< "$b" && grep -q "Go is by Alex" <<< "$b" \
  && ok "13g the reach row fails the build before that PR and passes it after" || bad "13g: $a / $b"

# idempotent: the PR open, another open PR on the record, one closed or merged
n0=$(grep -c '^pr create --head record/TD-03[01]/' "$GH_LOG"); wipe
printf '[{"number":70,"headRefName":"%s","files":[]},{"number":71,"headRefName":"revise","files":[{"path":"docs/reviews/TD-031.md"}]}]' "$B30" > "$FIX/open.json"
out=$(cd "$OWN" && python3 "$S/gate_sweep.py" --apply 2>&1)
has "record TD-030 Go by Alex: PR #70 is open" && has "record TD-031 Go by Alex: PR #71 is open" && [ "$(grep -c '^pr create --head record/TD-03[01]/' "$GH_LOG")" = "$n0" ] \
  && ok "13h an open PR, the sweep's or anyone's on that record: nothing opened" || bad "13h: $out"
# TD-456: ... one whose files GitHub does not list whole is read by its diff, and where that is refused no Go is written
opened "$(big 73 3500 3000)"; printf -- '--- a/docs/reviews/TD-030.md\n+++ b/docs/reviews/TD-030.md\n' > "$FIX/diff_73"; sweep
has "record TD-030 Go by Alex: PR #73 is open and changes docs/reviews/TD-030.md" && has "record TD-031 Go by Alex: opened " && ok "13p a cut list: the PR's diff says which record it changes" || bad "13p: $out"
for d in "--- a/docs/reviews/TD-030.md\n+++ /dev/null" "rename from docs/reviews/TD-030.md\nrename to docs/reviews/old.md"; do
  printf -- "$d\n" > "$FIX/diff_73"; wipe; sweep
  has "record TD-030 Go by Alex: PR #73 is open and changes" && ok "13p ... by ${d%% docs*} too" || bad "13p $d: $out"
done
rm "$FIX/diff_73"; wipe; n0=$(grep -c '^pr create --head record/TD-03[01]/' "$GH_LOG"); sweep
has "record TD-030 Go by Alex: not done — #73's changed files could not all be read" && [ "$(grep -c '^pr create --head record/TD-03[01]/' "$GH_LOG")" = "$n0" ] && ok "13q ... and refused too, the Go waits, said" || bad "13q: $out"
wipe; echo "[]" > "$FIX/open.json"; k=$(printf %s "$B30" | tr '/?=' '___')
printf '[{"number":70,"state":"CLOSED"}]' > "$FIX/head_$k"; printf '[{"number":72,"state":"MERGED"}]' > "$FIX/head_${k/030/031}"
out=$(cd "$OWN" && python3 "$S/gate_sweep.py" --apply 2>&1)
has "record TD-030 Go by Alex: its PR #70 was closed unmerged — not reopened" && has "record TD-031 Go by Alex: its PR #72 merged and origin/main still lacks it — fetch, then sweep" \
  && [ "$(grep -c '^pr create --head record/TD-03[01]/' "$GH_LOG")" = "$n0" ] && ok "13i its PR closed or merged: not opened again, said" || bad "13i: $out"

# a Reviews row that is not read may be a review later than the Go: named, never recorded over (TD-349)
sed -i 's/^| R1 .*/&\n| R2 | 2 | design | m | an extra cell | 1 | x |/' "$OWN/docs/reviews/TD-041.md" "$OWN/docs/reviews/TD-039.md"   # 39's Go is not recorded anyway: not named
publish "$OWN"; git -C "$OWN" push -q -f "$BARE" HEAD:refs/heads/main
js=$(cd "$OWN" && python3 "$S/gate_sweep.py" --json 2>&1)
got=$(python3 -c 'import json,sys; p=json.loads(sys.argv[1]); print(" ".join(r["id"] for r in p["records"]), len(p["records_unread"]), p["records_unread"][0])' "$js" 2>&1)
[[ "$got" == "TD-030 TD-031 TD-043 1 "*"TD-041.md: Reviews row 'R2 "*"7 cells where its header has 6"* ]] \
  && ok "13k a record with a Reviews row that is not read is named, and its Go waits" || bad "13k: $got / $js"

# ... and so may one with no opening or closing pipe (TD-364)
for cut in 's/ |$//' 's/^| //'; do
  sed -i -e "/R2 | 2 /c| R2 | 2 | design | m | 1 | x |" "$OWN/docs/reviews/TD-041.md"; sed -i -e "/^| R2 /$cut" "$OWN/docs/reviews/TD-041.md"
  publish "$OWN"; git -C "$OWN" push -q -f "$BARE" HEAD:refs/heads/main
  js=$(cd "$OWN" && python3 "$S/gate_sweep.py" --json 2>&1)
  got=$(python3 -c 'import json,sys; p=json.loads(sys.argv[1]); print(" ".join(r["id"] for r in p["records"]), len(p["records_unread"]), p["records_unread"][0])' "$js" 2>&1)
  [[ "$got" == "TD-030 TD-031 TD-043 1 "*"TD-041.md: Reviews row '"*"R2 "*"it has no "*"ing |"* ]] \
    && ok "13l a Reviews row cut by $cut: the record is named, and its Go waits" || bad "13l $cut: $got / $js"
done

# ... and a header with no opening or closing pipe hides every review, or every finding (TD-371)
sed -i '/R2 | 2 /d' "$OWN/docs/reviews/TD-041.md" "$OWN/docs/reviews/TD-039.md"
printf '\n| id | round | by | topic | finding | class | status |\n|---|---|---|---|---|---|---|\n' >> "$OWN/docs/reviews/TD-041.md"
cp "$OWN/docs/reviews/TD-041.md" "$TMP/041"; sed -i '/^| review /s/ |$//' "$OWN/docs/reviews/TD-039.md"   # 39's Go is not recorded anyway: not named
for first in review id; do for cut in 's/ |$//' 's/^| //'; do
  sed "/^| $first /$cut" "$TMP/041" > "$OWN/docs/reviews/TD-041.md"
  publish "$OWN"; git -C "$OWN" push -q -f "$BARE" HEAD:refs/heads/main
  js=$(cd "$OWN" && python3 "$S/gate_sweep.py" --json 2>&1)
  got=$(python3 -c 'import json,sys; p=json.loads(sys.argv[1]); print(" ".join(r["id"] for r in p["records"]), len(p["records_unread"]), p["records_unread"][0])' "$js" 2>&1)
  [[ "$got" == "TD-030 TD-031 TD-043 1 "*"TD-041.md: the "*" table's header '"*"$first "*"has no "*"ing |"* ]] \
    && ok "13m the $first header cut by $cut: the record is named, and its Go waits" || bad "13m $first $cut: $got / $js"
done; done

echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
