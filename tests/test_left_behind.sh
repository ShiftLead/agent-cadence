#!/usr/bin/env bash
# TD-457 (cadence.md §2.12.7): a ledger may not declare a newer format while another repo on this machine's roster waits
# on it with a pin that does not read that format. `ledger.py --check --since`, the cadence check's `ledger` row on an
# open and on a merged pull request, and a writer on the moving branch, which is not refused for it.
# Offline: origins are local bare repos, HOME/XDG and the roster temp dirs. Dates derive from today.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
export TZ=UTC
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$DC/files/scripts"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" XDG_CACHE_HOME="$TMP/cache" AGENT_CADENCE_REG_DIR="$TMP/reg"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 PYTHONDONTWRITEBYTECODE=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR"
unset SHIFTLEAD_SESSION CADENCE_FORGE CLAUDE_CODE_SESSION_ID CLAUDE_CODE_REMOTE CADENCE_REPO_ROOT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
TODAY=$(date -u +%F)
ROSTER="$AGENT_CADENCE_REG_DIR/repos.txt"

entry() {  # entry <repo> <id> [header line] [archived]
  local st=Open d="$TMP/$1/docs/ledger"; [ "${4:-}" = archived ] && { st="Resolved $TODAY"; d="$d/archive"; }
  { printf '## %s: a fixture\n\n**Priority:** Low\n**Type:** debt\n**Added:** %s\n**Status:** %s\n' "$2" "$TODAY" "$st"
    [ -n "${3:-}" ] && printf '%s\n' "$3"
    printf '\n**Why:** a fixture.\n'
    [ "$st" = Open ] || printf '\n**Resolved:** %s — done\n' "$TODAY"; } > "$d/$2.md"
}
declares() { printf '# Ledger\n\nLedgerboard: %s\n\nWords.\n' "$2" > "$TMP/$1/docs/ledger/README.md"; }
mk() { git init -q --bare -b main "$TMP/$1.git"; git clone -q "$TMP/$1.git" "$TMP/$1" 2>/dev/null; mkdir -p "$TMP/$1/docs/ledger/archive"; declares "$1" 2; echo "$TMP/$1" >> "$ROSTER"; }
push() { git -C "$1" add -A; git -C "$1" commit -qm fixture; git -C "$1" push -q origin HEAD:main; git -C "$1" fetch -q; git -C "$1" remote set-head origin -a >/dev/null; }
pins() { printf '[agent-cadence]\nsource = "/nowhere"\nref = "%s"\n' "$2" > "$TMP/$1/docs/cadence.toml"; }
reads() { mkdir -p "$TMP/cache/agent-cadence/trees/$1/files/scripts/ledgerboard"; echo "FORMAT_MAJOR = $2" > "$TMP/cache/agent-cadence/trees/$1/files/scripts/ledgerboard/__init__.py"; }
OLD=$(printf 'a%.0s' {1..40}); NEW=$(printf 'b%.0s' {1..40}); GONE=$(printf 'c%.0s' {1..40}); reads "$OLD" 2; reads "$NEW" 4

chk() { (cd "$M" && python3 "$S/ledger.py" --check --since origin/main "$@" 2>&1); }
row() {  # row <open|merged> <sha>: "<status>|<detail>", then a line of the other repos' clones fetched (its own is, for its base, TD-485)
  (cd "$M" && python3 - "$S" "$1" "$2" 2>&1 <<'PY'
import os, sys
sys.path.insert(0, sys.argv[1])
import check_cadence as C
real, fetched = C.run, []
def run(cmd, cwd=None, env=None, **more):
    if "fetch" in cmd and os.path.realpath(cwd) != os.path.realpath(os.getcwd()):
        fetched.append(os.path.basename(cwd))
    return real(cmd, cwd=cwd, env=env, **more)
C.run = run
C.ledger_ids_check = lambda pr, root: ([], [])   # the counter's, tests/test_ledger_next_id.sh's
sha = {"head_sha": sys.argv[3]} if sys.argv[2] == "open" else {"merge_sha": sys.argv[3]}
r = C.row_ledger({"state": sys.argv[2], "number": 1, "title": "TD-001: move", "files": ["docs/ledger/README.md"], **sha}, os.getcwd())
print(f"{r['status']}|{r['detail']}")
print("fetched:", *sorted(fetched))
PY
)
}
# both <label> <words…>: the check and the open pull request's row refuse the move with each of these words
both() {
  local l=$1 out rc r w miss=""; shift; out=$(chk); rc=$?; r=$(row open "$(git -C "$M" rev-parse HEAD)")
  [ $rc = 1 ] || miss+=" check rc=$rc"; [ "${r%%|*}" = fail ] || miss+=" row not fail"
  for w in "$@"; do grep -qF -- "$w" <<< "$out" || miss+=" check lacks '$w'"; grep -qF -- "$w" <<< "$r" || miss+=" row lacks '$w'"; done
  [ -z "$miss" ] && ok "$l" || bad "$l:$miss / $out / $r"
}
neither() {  # neither <label>: both pass, and name nobody
  local out rc r; out=$(chk); rc=$?; r=$(row open "$(git -C "$M" rev-parse HEAD)")
  [ $rc = 0 ] && [ "${r%%|*}" = pass ] && ! grep -q "left behind" <<< "$out$r" && ok "$1" || bad "$1: rc=$rc $out / $r"
}

mk mover; M="$TMP/mover"; entry mover TD-001; entry mover TD-002 "" archived; push "$M"
mk waits; W="$TMP/waits"; entry waits TD-007 "**Blocked by:** mover#TD-001"; pins waits "$OLD"; push "$W"
mk idle; entry idle TD-001; pins idle "$OLD"; push "$TMP/idle"               # an old pin, and nothing that waits
mkdir -p "$TMP/bare"; printf '%s\n' "$TMP/bare" "$TMP/removed" >> "$ROSTER"     # no ledger; a clone that is gone
git -C "$M" checkout -qb move; declares mover 4; git -C "$M" commit -qam "declare 4"

# --- 1. the move is refused while a waiter's pin reads 2
both "a move to 4 is refused while a repo on a pin that reads 2 waits on it" "left behind: waits — its open TD-007 (mover#TD-001) waits on this repo" \
  "reads no ledger format past 2" "agent-cadence bump" 'Left behind by this move: waits — <the entry'
out=$(chk); grep -qF "git -C $W fetch origin" <<< "$out" && ! grep -q "idle\|bare\|removed" <<< "$out" && ok "the check names the fetch, and no repo that does not wait, has no ledger or is gone" || bad "fetch hint: $out"
chk --json | python3 -c 'import json,sys; f=[x for x in json.load(sys.stdin)["flags"] if x["kind"]=="left-behind"]; assert len(f)==1 and f[0]["level"]=="error", f' && ok "its kind is left-behind" || bad "kind"
r=$(row open "$(git -C "$M" rev-parse HEAD)"); grep -qx "fetched: idle waits" <<< "$r" && ! grep -q "fetch origin" <<< "$r" && ok "the row fetches each other repo of the roster, and does not ask for it" || bad "row fetches: $r"
(cd "$M" && python3 "$S/ledger.py" note TD-001 "a note" >/dev/null 2>"$TMP/err"); rc=$?
[ $rc = 0 ] && grep -q "a note" "$M/docs/ledger/TD-001.md" && ! grep -q "left behind" "$TMP/err" && ok "a write on the moving branch is not refused for it" || bad "writer rc=$rc: $(cat "$TMP/err")"
git -C "$M" checkout -q docs
git -C "$M" worktree add -q "$TMP/elsewhere" move --force 2>/dev/null; out=$(cd "$TMP/elsewhere" && python3 "$S/ledger.py" --check --since origin/main 2>&1)
grep -q "left behind: waits" <<< "$out" && ok "a worktree with another name is known as the same repo" || bad "worktree: $out"
git -C "$M" worktree remove --force "$TMP/elsewhere"

# --- 2. the blocker archived in the moving repo still counts; the waiting entry archived, or the blocker off, clears it
entry waits TD-007 "**Blocked by:** mover#TD-002"; push "$W"
both "a blocker archived in the moving repo still leaves the waiter behind" "TD-007 (mover#TD-002)"
entry waits TD-007; push "$W"; neither "the blocker taken off: it passes"
entry waits TD-007 "**Blocked by:** mover#TD-001"; push "$W"
rm "$W/docs/ledger/TD-007.md"; entry waits TD-007 "**Blocked by:** mover#TD-001" archived; push "$W"; neither "the waiting entry archived: it passes"
rm "$W/docs/ledger/archive/TD-007.md"; entry waits TD-007 "**Blocked by:** mover#TD-001"

# --- 2b. the moving repo by whatever name the waiter gives it: off the roster, there twice, or in a directory of another name
push "$W"; cp "$ROSTER" "$TMP/full"; url=$(git -C "$M" remote get-url origin); sed -i '/mover$/d' "$ROSTER"
out=$(chk); grep -q "left behind: waits" <<< "$out" && ok "a moving repo that is not on the roster is known by its directory" || bad "off roster: $out"
echo "$TMP/old/mover" >> "$ROSTER"; out=$(chk); grep -q "left behind: waits" <<< "$out" && ok "  ... and a removed clone's line of that name does not hide it" || bad "removed clone: $out"
git -C "$M" remote set-url origin https://github.com/t/hosted.git
for n in hosted t/hosted github.com/t/hosted; do entry waits TD-007 "**Blocked by:** $n#TD-001"; push "$W"; out=$(chk)
  grep -q "left behind: waits — its open TD-007 ($n#TD-001)" <<< "$out" && ok "  ... and as $n, by its origin" || bad "origin $n: $out"; done
entry waits TD-007 "**Blocked by:** osted#TD-001"; push "$W"; out=$(chk); ! grep -q "left behind" <<< "$out" && ok "  ... and part of a name is another repo" || bad "part name: $out"
mkdir -p "$TMP/twin/a" "$TMP/twin/b"; for t in a b; do git clone -q "$TMP/mover.git" "$TMP/twin/$t/hosted"; git -C "$TMP/twin/$t/hosted" remote set-url origin git@github.com:t/hosted.git; echo "$TMP/twin/$t/hosted" >> "$ROSTER"; done
for n in hosted t/hosted; do entry waits TD-007 "**Blocked by:** $n#TD-001"; push "$W"; out=$(chk)
  grep -q "left behind: waits — its open TD-007 ($n#TD-001)" <<< "$out" && ok "two clones of it on the roster: $n is still it" || bad "twins $n: $out"; done
git -C "$TMP/twin/a/hosted" remote set-url origin git@github.com:u/hosted.git; sed -i '/twin.b/d' "$ROSTER"; entry waits TD-007 "**Blocked by:** hosted#TD-001"; push "$W"; out=$(chk)
! grep -q "left behind" <<< "$out" && ok "a roster repo of that name with another origin is not it" || bad "namesake: $out"
git -C "$M" remote set-url origin "$url"; cp "$TMP/full" "$ROSTER"; entry waits TD-007 "**Blocked by:** mover#TD-001"

# --- 3. the waiter's pin
pins waits "$NEW"; push "$W"; neither "the waiter's pin reads 4: it passes"
pins waits "$GONE"; push "$W"; both "a pin this machine has not fetched is named as such" "cannot be read, so it counts as one that does not read" "has not fetched the commit it pins, ccccccc" "agent-cadence path cadence.md" "If that does not settle it, merge an"
bare="$TMP/cache/agent-cadence/sources/$(printf /nowhere | sha256sum | cut -c1-16).git"; git init -q --bare "$bare"
both "  ... and where the cache has its source, the fetch is given" "git --git-dir $bare fetch origin"
mkdir -p "$TMP/cache/agent-cadence/trees/$GONE"; both "a pinned commit that is here and has no ledgerboard is not said to be unfetched" "it names no ledger format that it reads"
printf 'not toml\n' > "$W/docs/cadence.toml"; push "$W"; both "a pin file that is no TOML is named as such" "its docs/cadence.toml is no TOML"
rm "$W/docs/cadence.toml"; push "$W"; both "a repo with no pin is named as such" "it has no pin, and no ledgerboard of its own"

# --- 4. a waiter whose ledger cannot be read
pins waits "$OLD"; cp "$W/docs/ledger/TD-007.md" "$TMP/entry"; echo "no heading" > "$W/docs/ledger/TD-007.md"; push "$W"
both "a ledger that cannot be read, on an old pin, is an error" "left behind: waits — its ledger cannot be read" "so whether it waits on this repo is not known"
pins waits "$NEW"; push "$W"; neither "  ... and on a pin that reads 4 it is not"
cp "$TMP/entry" "$W/docs/ledger/TD-007.md"; pins waits "$OLD"; push "$W"
mkdir "$TMP/bin"; printf '#!/bin/sh\ncase "$*" in "-C %s ls-tree "*) exit 1 ;; esac\nexec %s "$@"\n' "$W" "$(command -v git)" > "$TMP/bin/git"; chmod +x "$TMP/bin/git"
out=$(PATH="$TMP/bin:$PATH" chk); rc=$?
[ $rc = 1 ] && grep -q "left behind: waits — its ledger cannot be read (git could not list origin/main)" <<< "$out" && ok "a clone git cannot list is an error, never a repo with no ledger" || bad "unlisted rc=$rc: $out"

# --- 5. what the row could not fetch, two at once, and no roster
mk second; entry second TD-003 "**Blocked by:** mover#TD-001"; entry second TD-004 "**Blocked by:** mover#TD-002"; pins second "$OLD"; push "$TMP/second"
both "every repo left behind is named, with each entry that waits" "left behind: waits — " "left behind: second — its open TD-003 (mover#TD-001), TD-004 (mover#TD-002) wait on"
mv "$TMP/idle.git" "$TMP/idle.away"; r=$(row open "$(git -C "$M" rev-parse HEAD)")
grep -q "idle could not be fetched (.*): judged as last read" <<< "$r" && ok "a failed row says which repo it could not fetch" || bad "unfetched, failing: $r"
cp "$ROSTER" "$TMP/roster"; grep -v "/waits$\|/second$" "$TMP/roster" > "$ROSTER"; r=$(row open "$(git -C "$M" rev-parse HEAD)")
[ "${r%%|*}" = pass ] && grep -q "idle could not be fetched" <<< "$r" && ok "  ... and so does one that passes" || bad "unfetched, passing: $r"
mv "$TMP/idle.away" "$TMP/idle.git"
rm "$ROSTER"; neither "a move on a machine with no roster passes"
mkdir "$TMP/reg2"; printf '/a\0b\n' > "$TMP/reg2/repos.txt"; out=$(AGENT_CADENCE_REG_DIR="$TMP/reg2" chk); rc=$?
[ $rc = 1 ] && grep -q "left behind: this machine's roster cannot be read" <<< "$out" && ok "a roster that cannot be read is an error, never an empty one" || bad "bad roster rc=$rc: $out"
cp "$TMP/roster" "$ROSTER"; sed -i '/second$/d' "$ROSTER"
printf '%s\n' "$TMP/v1" "$TMP/lone" >> "$ROSTER"   # a one-file ledger git cannot read; a clone with no origin
git init -q -b main "$TMP/v1"; mkdir "$TMP/v1/docs"; printf '# L\n' > "$TMP/v1/docs/technical_debt.md"; pins v1 "$OLD"; git -C "$TMP/v1" add -A; git -C "$TMP/v1" commit -qm v1
git -C "$TMP/v1" update-ref refs/remotes/origin/main HEAD; git init -q -b main "$TMP/lone"; mkdir -p "$TMP/lone/docs/ledger"; declares lone 2; entry lone TD-009 "**Blocked by:** mover#TD-001"; pins lone "$OLD"; git -C "$TMP/lone" add -A; git -C "$TMP/lone" commit -qm lone
printf '#!/bin/sh\ncase "$*" in "-C %s cat-file "*) exit 1 ;; esac\nexec %s "$@"\n' "$TMP/v1" "$(command -v git)" > "$TMP/bin/git"; out=$(PATH="$TMP/bin:$PATH" chk)
grep -q "left behind: v1 — its ledger cannot be read (git cannot read docs/technical_debt.md at origin/main)" <<< "$out" && ok "a one-file ledger that is there and cannot be read is an error" || bad "v1: $out"
grep "left behind: lone" <<< "$out" | grep -qv "last fetched" && ok "a clone with no origin is not said to be as last fetched" || bad "lone: $out"
sed -i '/v1$/d;/lone$/d' "$ROSTER"
sed -i 's/^\*\*Type:\*\* debt/**Type:** chore/' "$M/docs/ledger/TD-001.md"; git -C "$M" commit -qam bad; r=$(row open "$(git -C "$M" rev-parse HEAD)"); git -C "$M" reset -q --hard HEAD^
grep -q "left behind: waits.*; also 1 other error(s): ⚠ TD-001: unknown Type" <<< "$r" && ok "the row names another error beside it" || bad "also: $r"
(cd "$M" && python3 - "$S" <<'PY') && ok "a one-file ledger's archive may declare the version, on either side" || bad "archive version"
import sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
import ledger as L
four = "# A\n\nLedgerboard: 4\n"
assert L.left_behind_flags(Path.cwd(), ("# L\n", four), ("# L\n", ""))
assert not L.left_behind_flags(Path.cwd(), (four, ""), ("# L\n", four))
PY
mk fresh; entry waits TD-007 "**Blocked by:** fresh#TD-001"; push "$W"; git -C "$TMP/fresh" commit -q --allow-empty -m none; git -C "$TMP/fresh" push -q origin HEAD:main
git -C "$TMP/fresh" checkout -qb first; declares fresh 4; entry fresh TD-001; git -C "$TMP/fresh" add -A; git -C "$TMP/fresh" commit -qm first
M="$TMP/fresh"; neither "a ledger that was not there before has not moved"; M="$TMP/mover"
sed -i '/fresh$/d' "$ROSTER"; entry waits TD-007 "**Blocked by:** mover#TD-001"; push "$W"

# --- 6. a clone as last fetched: the check reads the old pin, the row fetches the new one
git clone -q "$TMP/waits.git" "$TMP/w2"; sed -i "s/$OLD/$NEW/" "$TMP/w2/docs/cadence.toml"; git -C "$TMP/w2" commit -qam bump; git -C "$TMP/w2" push -q origin main
out=$(chk); rc=$?; r=$(row open "$(git -C "$M" rev-parse HEAD)")
[ $rc = 1 ] && grep -q "judged as last fetched" <<< "$out" && [ "${r%%|*}" = pass ] && ok "a bump merged since: the check says it reads the last fetch, and the row sees the bump" || bad "stale rc=$rc: $out / $r"

# --- 7. a version that is not raised, and a merged move
git -C "$M" checkout -qb plain origin/main; entry mover TD-003; git -C "$M" add -A; git -C "$M" commit -qm plain
pins waits "$OLD"; git -C "$W" pull -q origin main 2>/dev/null; pins waits "$OLD"; push "$W"
out=$(cd "$M" && python3 "$S/ledger.py" --check --since origin/main 2>&1); r=$(row open "$(git -C "$M" rev-parse HEAD)")
! grep -q "left behind" <<< "$out$r" && [ "${r%%|*}" = pass ] && grep -qx "fetched:" <<< "$r" && ok "a ledger whose version is not raised is not checked for this, and nothing is fetched" || bad "not raised: $out / $r"
entry waits TD-007; push "$W"; git -C "$M" checkout -q move; git -C "$M" push -q origin move:main; git -C "$M" fetch -q; SQ=$(git -C "$M" rev-parse HEAD)
r=$(row merged "$SQ"); [ "${r%%|*}" = pass ] && ok "a merged move that left nobody behind passes" || bad "merged clean: $r"
git clone -q "$TMP/waits.git" "$TMP/w3"; sed -i 's/^\*\*Status:\*\* Open$/&\n**Blocked by:** mover#TD-001/' "$TMP/w3/docs/ledger/TD-007.md"; git -C "$TMP/w3" commit -qam blocker; git -C "$TMP/w3" push -q origin main
r=$(row merged "$SQ"); [ "${r%%|*}" = fail ] && grep -q "left behind: waits — its open TD-007" <<< "$r" && ok "a blocker added before the merged move is checked is named" || bad "merged late blocker: $r"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
