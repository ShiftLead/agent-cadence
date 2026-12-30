#!/usr/bin/env bash
# TD-179: an edit that removes an archived entry fails — `ledger.py --check --since REF` exits 1 and
# the cadence check's `ledger` row fails, naming the ids — in both layouts: a `## TD-NNN:` heading cut
# from a v1 archive, an `archive/TD-NNN.md` deleted or emptied in a v2 one. A `--split` between REF
# and the head loses nothing; an id moved from the archive back into the ledger is a reopen, named
# but never failed. TD-499: the same two fail an edit that takes an open entry away, deleted or moved out, and pass a
# split, a renumber and a number given to an entry with none. (tests/test_ledger_archive.sh is this repo's own archive; this is the check every
# repo runs.) Offline, fixture-driven: temp repos, no origin, HOME/XDG and the roster in a temp dir.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LEDGER_PY="$DC/files/scripts/ledger.py"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/roster"
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
TODAY=$(date +%F)
lp() { (cd "$1" && shift && python3 "$LEDGER_PY" "$@"); }
ent() { printf '## %s: %s\n\n**Priority:** low\n**Added:** %s\n**Status:** %s\n\n**Why:** a reason.\n\n' "$1" "$2" "$TODAY" "$3"; }
# row REPO FILE… — the cadence check's ledger row on HEAD as a merged PR (merge_sha^ is its base,
# so no origin and no forge are asked); prints "<status>|<detail>"
row() { local r=$1; shift; (cd "$DC/files/scripts" && python3 -c "
import json, sys; import check_cadence as K
pr = {'number': 9, 'state': 'merged', 'title': 'TD-002: an edit', 'files': sys.argv[3:],
      'merge_sha': sys.argv[2]}
r = K.row_ledger(pr, sys.argv[1]); print(f\"{r['status']}|{r['detail']}\")" "$r" "$(git -C "$r" rev-parse HEAD)" "$@"); }

V=$TMP/v1; mkdir -p "$V/docs"; git -C "$V" init -q -b main
{ printf '# Technical Debt\n\n## Summary\n\n| ID | Title | Priority | Status |\n|----|-------|----------|--------|\n| TD-002 | open | Low | Open |\n\n'
  ent TD-002 open Open; } > "$V/docs/technical_debt.md"
{ printf '# Archive\n\n'; ent TD-001 one "Resolved $TODAY"; ent TD-003 three "Resolved $TODAY"; } > "$V/docs/technical_debt_archive.md"
git -C "$V" add -A && git -C "$V" commit -qm base && BASE=$(git -C "$V" rev-parse HEAD)

# 1. v1: the archive truncated to its header (shiftlead #1421's shape)
git -C "$V" checkout -q -b trunc
printf '# Archive\n\n' > "$V/docs/technical_debt_archive.md"; git -C "$V" commit -qam truncate
out=$(lp "$V" --check --since "$BASE" 2>&1); rc=$?
[ $rc = 1 ] && grep -q "⚠ the archive lost TD-001, TD-003" <<<"$out" \
  && ok "v1: --check --since fails a truncated archive, naming every id it lost" || bad "v1 trunc: rc=$rc $out"
out=$(lp "$V" --check --since "$BASE" --json 2>&1)
python3 -c "import json,sys; d=json.loads(sys.argv[1]); k=[f['kind'] for f in d['flags']]; assert d['errors']==1 and k==['archive-loss'], d" "$out" \
  && ok "v1: --json names the kind archive-loss, one error" || bad "v1 json: $out"
out=$(row "$V" docs/technical_debt_archive.md)
[ "${out%%|*}" = fail ] && grep -q "the archive lost TD-001, TD-003" <<<"$out" \
  && ok "v1: the cadence check's ledger row fails a PR that touches the archive alone and loses entries" || bad "v1 row: $out"

# 2. v1: an entry moved from the archive back into the ledger is reopened, not lost
git -C "$V" checkout -q main && git -C "$V" checkout -q -b reopen
{ printf '# Archive\n\n'; ent TD-001 one "Resolved $TODAY"; } > "$V/docs/technical_debt_archive.md"
{ cat "$V/docs/technical_debt.md"; ent TD-003 three Open; } > "$TMP/l" && mv "$TMP/l" "$V/docs/technical_debt.md"
sed -i 's/^| TD-002 | open | Low | Open |$/&\n| TD-003 | three | Low | Open |/' "$V/docs/technical_debt.md"
git -C "$V" commit -qam reopen
out=$(lp "$V" --check --since "$BASE" 2>&1); rc=$?
[ $rc = 0 ] && grep -q "ℹ TD-003 left the archive for the ledger" <<<"$out" && ! grep -q "archive lost" <<<"$out" \
  && ok "v1: an id back in the ledger is named as reopened, and passes" || bad "v1 reopen: rc=$rc $out"
out=$(row "$V" docs/technical_debt.md docs/technical_debt_archive.md)
[ "${out%%|*}" = pass ] && grep -q "TD-003 left the archive" <<<"$out" \
  && ok "v1: the ledger row passes a reopen and warns of it" || bad "v1 reopen row: $out"

# 3. v1: an archive that grows passes with nothing said about it
git -C "$V" checkout -q main && git -C "$V" checkout -q -b grow
ent TD-004 four "Resolved $TODAY" >> "$V/docs/technical_debt_archive.md"; git -C "$V" commit -qam grow
out=$(lp "$V" --check --since "$BASE" 2>&1); rc=$?
[ $rc = 0 ] && ! grep -q "archive" <<<"$out" && ok "v1: an archive that only grows passes" || bad "v1 grow: rc=$rc $out"

# 3b. REF archived an entry after the branch left it: judged from the merge-base, not REF's tip
git -C "$V" checkout -q main
ent TD-005 five "Resolved $TODAY" >> "$V/docs/technical_debt_archive.md"; git -C "$V" commit -qam "main archives TD-005"
git -C "$V" checkout -q grow
out=$(lp "$V" --check --since main 2>&1); rc=$?
[ $rc = 0 ] && ! grep -q "archive lost" <<<"$out" \
  && ok "v1: an entry archived on REF after the branch forked is not this edit's loss" || bad "v1 stale: rc=$rc $out"
git -C "$V" checkout -q main && git -C "$V" reset -q --hard "$BASE"

# 4. the split itself (v1 → v2) loses nothing
git -C "$V" checkout -q main && git -C "$V" checkout -q -b split
lp "$V" --split >/dev/null 2>&1 && git -C "$V" add -A && git -C "$V" commit -qm split
[ -f "$V/docs/ledger/archive/TD-001.md" ] && [ ! -e "$V/docs/technical_debt_archive.md" ] || bad "split fixture: $(ls -R "$V/docs")"
SPLIT=$(git -C "$V" rev-parse HEAD)
out=$(lp "$V" --check --since "$BASE" 2>&1); rc=$?
[ $rc = 0 ] && ! grep -q "archive" <<<"$out" && ok "v2: --check --since across the split loses nothing" || bad "split: rc=$rc $out"
out=$(row "$V" docs/ledger/README.md docs/ledger/TD-002.md docs/ledger/archive/TD-001.md docs/ledger/archive/TD-003.md \
  docs/technical_debt.md docs/technical_debt_archive.md)
[ "${out%%|*}" = pass ] && ok "v2: the ledger row passes the split's own move" || bad "split row: $out"

# 5. v2: an archive file deleted
git -C "$V" checkout -q -b v2rm
git -C "$V" rm -q docs/ledger/archive/TD-001.md && git -C "$V" commit -qm rm
out=$(lp "$V" --check --since "$SPLIT" 2>&1); rc=$?
[ $rc = 1 ] && grep -q "⚠ the archive lost TD-001:" <<<"$out" && ok "v2: a deleted archive file fails --check --since, naming its id" \
  || bad "v2 rm: rc=$rc $out"
out=$(row "$V" docs/ledger/archive/TD-001.md)
[ "${out%%|*}" = fail ] && grep -q "the archive lost TD-001" <<<"$out" && ok "v2: the ledger row fails a deleted archive file" \
  || bad "v2 rm row: $out"

# 5b. v2: an archive file moved out of the ledger, which the forge lists by its new name alone (TD-485)
git -C "$V" checkout -q split && git -C "$V" checkout -q -b v2away
mkdir -p "$V/old" && git -C "$V" mv docs/ledger/archive/TD-001.md old/note.md && git -C "$V" commit -qm away
out=$(row "$V" old/note.md)
[ "${out%%|*}" = fail ] && grep -q "the archive lost TD-001" <<<"$out" && ok "v2: the ledger row fails an archive file moved out of the ledger" \
  || bad "v2 away row: $out"

# 5c. a commit this clone does not have: the row says a file moved away was not looked for, or, where a ledger file is
# listed, that its fields were not checked (TD-485)
lost() { (cd "$DC/files/scripts" && python3 -c "
import sys; import check_cadence as K
print(K.row_ledger({'number': 9, 'state': 'merged', 'title': 'an edit', 'files': [sys.argv[2]], 'merge_sha': '0' * 40}, sys.argv[1])['detail'])" "$V" "$1"); }
out=$(lost old/note.md); grep -q "ledger not checked: 0000000 is not in this clone, and the forge's list" <<<"$out" \
  && ok "no ledger file listed and the commit not here: the row says it was not checked" || bad "lost: $out"
out=$(lost docs/ledger/TD-002.md); grep -q "ledger fields not checked" <<<"$out" && ! grep -q "forge's list" <<<"$out" \
  && ok "... one listed: its fields not checked, said once" || bad "lost listed: $out"

# 5d. an entry the default branch archived is not one the PR moved away, though the clone's origin/main is behind (TD-485)
Q=$TMP/stale; git init -q --bare -b main "$Q.git"; git init -q -b main "$Q"; git -C "$Q" remote add origin "$Q.git"
mkdir -p "$Q/docs/ledger/archive"; printf '# Ledger\n' > "$Q/docs/ledger/README.md"; ent TD-002 two Open > "$Q/docs/ledger/TD-002.md"
git -C "$Q" add -A; git -C "$Q" commit -qm base; git -C "$Q" push -q origin main 2>/dev/null; WAS=$(git -C "$Q" rev-parse HEAD)
git -C "$Q" mv docs/ledger/TD-002.md docs/ledger/archive/TD-002.md; git -C "$Q" commit -qm archive; git -C "$Q" push -q origin main 2>/dev/null
git -C "$Q" switch -q -c topic; echo y > "$Q/y.py"; git -C "$Q" add -A; git -C "$Q" commit -qm y
git -C "$Q" update-ref refs/remotes/origin/main "$WAS"
out=$(cd "$DC/files/scripts" && python3 -c "
import sys; import check_cadence as K
print(K._with_gone({'state': 'open', 'files': ['y.py'], 'head_sha': sys.argv[2]}, sys.argv[1])[0]['files'])" "$Q" "$(git -C "$Q" rev-parse HEAD)")
[ "$out" = "['y.py']" ] && ok "an entry the default branch archived since is not read as moved away by the PR" || bad "stale: $out"

# 6. v2: an archive file emptied — the layout is faulted too, and the row names the lost id beside it
git -C "$V" checkout -q split && git -C "$V" checkout -q -b v2empty
: > "$V/docs/ledger/archive/TD-003.md"; git -C "$V" commit -qam empty
out=$(row "$V" docs/ledger/archive/TD-003.md)
[ "${out%%|*}" = fail ] && grep -q "the archive lost TD-003" <<<"$out" && grep -q "not read" <<<"$out" \
  && ok "v2: an emptied archive file fails the row, naming the lost id and the faulted file" || bad "v2 empty row: $out"

# 6b. v1: an entry archived as a row of the archive's table alone is not lost (TD-499); one with no row is
git -C "$V" checkout -q main; { sed '/^## TD-002/,$d' "$V/docs/technical_debt.md" | grep -v '^| TD-002'; } > "$TMP/l"; cp "$TMP/l" "$V/docs/technical_debt.md"
git -C "$V" commit -qam cut; out=$(row "$V" docs/technical_debt.md)
[ "${out%%|*}" = fail ] && grep -q "the ledger lost TD-002:" <<<"$out" && ok "v1: an open entry cut from the ledger fails the row" || bad "v1 cut: $out"
printf '\n| TD-002 | open | Low | done |\n' >> "$V/docs/technical_debt_archive.md"; git -C "$V" commit -qa --amend -m row
out=$(row "$V" docs/technical_debt.md docs/technical_debt_archive.md)
[ "${out%%|*}" = pass ] && ok "v1: ... archived as a table row passes" || bad "v1 table row: $out"

# 7. TD-499: an open entry taken away. Each case is one commit on `held`, judged by the command and by the row
O=$TMP/open; one() { ent "$@" | sed '$d'; }   # an entry file, in canonical form
mkdir -p "$O/docs/ledger/archive" "$O/docs/ledger/unnumbered"; git init -q -b main "$O"
printf '# Ledger\n\nLedgerboard: 4\nPeople: Pat\n' > "$O/docs/ledger/README.md"
one TD-001 one "Resolved $TODAY" > "$O/docs/ledger/archive/TD-001.md"
{ one TD-002 "two things" Open | sed '/^\*\*Status/a **Blocked by:** decision (Pat)'
  printf '\n**Ask:** Shall we?\n\n**Answers:** Go | No\n'; } > "$O/docs/ledger/TD-002.md"
one TD-003 three Open > "$O/docs/ledger/TD-003.md"
NOID=unnumbered/$TODAY-0a1b2c3d.md
one TD-000 "no number yet" Open | sed '1s/TD-000: //' > "$O/docs/ledger/$NOID"
git -C "$O" add -A; git -C "$O" commit -qm base; git -C "$O" branch held
# judged PASS|FAIL WORDS LABEL FILE… — commit what the case did, and hold both to it: WORDS is what they say was lost
judged() { local want=$1 words=$2 label=$3 out rc r; shift 3
  git -C "$O" add -A; git -C "$O" commit -qm case
  out=$(lp "$O" --check --since held 2>&1); rc=$?; r=$(row "$O" "$@")
  if [ "$want" = FAIL ]; then
    [ $rc = 1 ] && grep -qF "⚠ the ledger lost $words:" <<<"$out" && [ "${r%%|*}" = fail ] && grep -qF "this PR loses entries: the ledger lost $words:" <<<"$r"
  else
    [ $rc = 0 ] && ! grep -q "ledger lost" <<<"$out$r" && [ "${r%%|*}" != fail ] && grep -q "ledger fields checked" <<<"$r"
  fi && ok "open entry: $label" || bad "open entry: $label: rc=$rc $out / $r"
  git -C "$O" checkout -q -B main held; }
# planned CALL — a ledgerboard writer's plan over the case's tree, applied: what `renumber` and the gate sweep write
planned() { (cd "$O" && PYTHONPATH="$DC/files/scripts" python3 -c "
import ledgerboard.ledger as W
led = W.Ledger.open('docs/ledger'); W.apply($1)") || bad "planned $1"; }
D=docs/ledger
git -C "$O" rm -q $D/TD-002.md; judged FAIL TD-002 "one that waits on the person, deleted, is named" $D/TD-002.md
mkdir -p "$O/old"; git -C "$O" mv $D/TD-002.md old/note.md
judged FAIL TD-002 "one moved out of the ledger, which the forge lists by its new name alone" old/note.md
git -C "$O" rm -q $D/TD-002.md $D/TD-003.md $D/$NOID
judged FAIL "TD-002, TD-003, $NOID" "every one that went is named, one with no number by its file" $D/TD-002.md $D/TD-003.md $D/$NOID
git -C "$O" rm -q $D/TD-002.md; one TD-004 "another thing" Open > "$O/$D/TD-004.md"
judged FAIL TD-002 "a new entry of another title does not stand for it" $D/TD-002.md $D/TD-004.md
sed -i '1s/three/two things/' "$O/$D/TD-003.md"; git -C "$O" rm -q $D/TD-002.md
judged FAIL TD-002 "nor does one that was there before, given its title" $D/TD-002.md $D/TD-003.md
planned "W.plan_renumber(led, 'TD-002', 'TD-007')"
[ -f "$O/$D/TD-007.md" ] && [ ! -e "$O/$D/TD-002.md" ] || bad "renumber fixture"
judged PASS "" "a renumber passes" $D/TD-002.md $D/TD-007.md
planned "W.plan_number(led, [('$NOID', 'TD-008', None)])"
[ -f "$O/$D/TD-008.md" ] && [ ! -e "$O/$D/$NOID" ] || bad "number fixture"
judged PASS "" "a number given to an entry with none passes" $D/$NOID $D/TD-008.md
planned "W.plan_archive(led, 'TD-003', 'done')"
judged PASS "" "one archived passes" $D/TD-003.md $D/archive/TD-003.md
planned "W.plan_renumber(led, 'TD-003', 'TD-009')"; planned "W.plan_archive(led, 'TD-009', 'done')"
judged PASS "" "one renumbered and archived in one edit passes" $D/TD-003.md $D/archive/TD-009.md
planned "W.plan_reopen(led, 'TD-001', 'again')"; sed -i '1s/one/three/' "$O/$D/TD-001.md"; git -C "$O" rm -q $D/TD-003.md
judged FAIL TD-003 "one reopened does not stand for it, given its title" $D/TD-003.md $D/TD-001.md $D/archive/TD-001.md
mkdir -p "$O/old"; git -C "$O" mv $D old/ledger; git -C "$O" commit -qm whole; r=$(row "$O" old/ledger/README.md); git -C "$O" checkout -q -B main held
[ "${r%%|*}" = fail ] && grep -qF "the ledger lost TD-002, TD-003, $NOID: " <<<"$r" && grep -qF "archive\`, once it has a number" <<<"$r" \
  && ok "open entry: the whole ledger moved away fails the row, naming each" || bad "whole ledger: $r"
git -C "$O" rm -q $D/TD-002.md $D/TD-003.md $D/$NOID; git -C "$O" commit -qm "none open"; mkdir -p "$O/old"
git -C "$O" mv $D old/ledger; git -C "$O" commit -qm whole; r=$(row "$O" $D/README.md); git -C "$O" checkout -q -B main held
[ "${r%%|*}" = pass ] && ok "open entry: the whole ledger taken out with none open passes" || bad "whole, none open: $r"
# two of one title, one of them renumbered: the other is still lost
one TD-005 three Open > "$O/$D/TD-005.md"; git -C "$O" add -A; git -C "$O" commit -qm twin; git -C "$O" branch -f held
planned "W.plan_renumber(led, 'TD-003', 'TD-009')"; git -C "$O" rm -q $D/TD-005.md
judged FAIL TD-005 "one new entry stands for one that went, not for two of its title" $D/TD-003.md $D/TD-005.md $D/TD-009.md
# opened on REF after the branch forked: not this edit's loss
git -C "$O" checkout -q -b later held; one TD-006 six Open > "$O/$D/TD-006.md"; git -C "$O" add -A; git -C "$O" commit -qm later
git -C "$O" checkout -q main; out=$(lp "$O" --check --since later 2>&1); rc=$?
[ $rc = 0 ] && ! grep -q "ledger lost" <<<"$out" && ok "open entry: one opened on REF after the branch forked is not lost" || bad "open stale: rc=$rc $out"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
