#!/usr/bin/env bash
# TD-218: the cadence check's `gates` row — ledgerboard v2.4's tripwire() and uncovered_decisions() over a PR's
# merge-base and head (check_cadence.py row_gates). The verdicts' own cases are ledgerboard's fixtures
# (tests/ledgerboard/verdict, run by test_ledgerboard_fixtures.sh); this suite lays a few of them into a git
# repo and reads the row: what fails it, what is a ⚠, and that it reads commits, not the working tree.
# Offline: temp git repos with a bare origin; HOME/XDG_CONFIG_HOME are temp. The fixtures' dates are
# ledgerboard's own and are not judged by these two verdicts (no date window), so they do not rot (TD-24).
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
export TZ=UTC
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$DC/files/scripts"
V="$DC/tests/ledgerboard/verdict"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

R="$TMP/widgets"; git init -q --bare -b main "$R.git"; git init -q -b main "$R"; git -C "$R" remote add origin "$R.git"
cp -r "$V/base/docs" "$R/docs"; echo x > "$R/other.txt"
git -C "$R" add -A; git -C "$R" commit -qm base; git -C "$R" push -q origin main 2>/dev/null

row() {  # $1 = state (open|merged): the row on HEAD
  python3 - "$R" "$1" "$S" <<'EOF'
import sys
root, state, s = sys.argv[1:]
sys.path.insert(0, s)
import check_cadence as C
sha = C.git(["rev-parse", "HEAD"], cwd=root).strip()
base = C.git(["rev-parse", "origin/main"], cwd=root).strip()
rng = f"{sha}^..{sha}" if state == "merged" else f"{base}..{sha}"
files = sorted(set(C.git(["diff", "--name-only", rng], cwd=root).split()))
pr = {"state": state, "head_sha": sha, "merge_sha": sha, "files": files}
r = C.row_gates(pr, root)
print(r["status"], r["detail"])
EOF
}
case_pr() {  # $1 = a verdict case's name, $2 = the commit's subject: a topic branch off main carrying its head
  git -C "$R" switch -q -C topic origin/main
  cp -r "$V/cases/$1/head/docs/." "$R/docs/"
  git -C "$R" add -A; git -C "$R" commit -qm "$2"
}

# a decide lift — the board's Decided: and the ledger's answer line in one commit — passes
case_pr "a lift, closed in the same write" "board: decide Warm the cache nightly?: Go (session w-1)"
st=$(row open); [ "${st%% *}" = pass ] && ok "a decide lift passes the row" || bad "decide lift: $st"

# a gate removed by hand fails, naming the entry and the gate; the same PR merged fails too
case_pr "a gate removed by hand" "ledger: set TD-150 (session w-1)"
st=$(row open); [ "${st%% *}" = fail ] && echo "$st" | grep -q "TD-150 drops decision (pat) with no answer logged" \
  && ok "a gate removed with no answer fails the row, named" || bad "hand removal: $st"
git -C "$R" switch -q main; git -C "$R" merge -q --squash topic >/dev/null 2>&1; git -C "$R" commit -qm "ledger: set TD-150 (#5)"
st=$(row merged); [ "${st%% *}" = pass ] && echo "$st" | grep -q "⚠ TD-150 drops decision (pat)" \
  && ok "the same change merged is a ⚠, read off its merge commit against its parent (a sweep never fails history)" || bad "merged: $st"
git -C "$R" reset -q --hard origin/main
# it reads commits, not the disk: the working tree put back to the base leaves the verdict the commit's
case_pr "a gate removed by hand" "ledger: set TD-150 (session w-1)"
git -C "$R" show origin/main:docs/ledger/TD-150.md > "$R/docs/ledger/TD-150.md"
st=$(row open); [ "${st%% *}" = fail ] && ok "the row judges the commit, not the working tree" || bad "disk read: $st"
git -C "$R" checkout -q -- docs

# an open PR is judged on its merge-base, not its last commit: the gate dropped in commit 1, an unrelated commit 2
case_pr "a gate removed by hand" "ledger: set TD-150 (session w-1)"
echo z >> "$R/other.txt"; git -C "$R" commit -qam "unrelated"
st=$(row open); [ "${st%% *}" = fail ] && echo "$st" | grep -q "TD-150 drops" \
  && ok "a two-commit PR is judged from its merge-base (the gate dropped in its first commit fails)" || bad "two-commit: $st"

# the one-time migrate commit is exempt, by its subject alone
case_pr "a gate removed by hand" "ledger: migrate v2.4 (9 entries)"
st=$(row open); [ "${st%% *}" = pass ] && ok "a gate removed in the migrate commit passes (exempt by subject)" || bad "migrate: $st"

# a lift by someone other than the gate's person is review's to decide: a ⚠, never a fail
case_pr "a lift by someone other than the gate's person, owner board" "ledger: set TD-150 (session w-1)"
st=$(row open); [ "${st%% *}" = pass ] && echo "$st" | grep -q "⚠ TD-150 lifts decision (pat) by sam" \
  && ok "a lift by another than the gate's person is a ⚠ (review decides)" || bad "tripwire-by: $st"

# a decision added with no board item is refused; one filed with its item passes
case_pr "a new decision with no item" "ledger: set TD-160 (session w-1)"
st=$(row open); [ "${st%% *}" = fail ] && echo "$st" | grep -q "TD-160 gains decision (pat) and no open decide item" \
  && ok "a decision added with no board item fails the row" || bad "uncovered: $st"
echo "$st" | grep -qF 'board_edit.py add --board docs/user_attention --kind decide --context "TD-160 decision (pat)"' \
  && echo "$st" | grep -qF -- "--no-commit\`, with a \`--lift\` for each answer that ends the wait, an apostrophe in --detail as \\u0027 (cadence.md §3.4.3)" \
  && ok "the uncovered refusal prints the command that files its item (TD-244; test_board_row_commands.sh runs it)" || bad "uncovered fix: $st"
case_pr "a new decision, its item filed with it" "ledger: set TD-160 (session w-1)"
st=$(row open); [ "${st%% *}" = pass ] && ok "a decision added with its board item passes" || bad "covered: $st"
# a new gate item none of whose answers lifts is refused
case_pr "a new decision item with no lifting answer" "board: add (session w-1)"
st=$(row open); [ "${st%% *}" = fail ] && echo "$st" | grep -q "none of its answers lifts it" \
  && ok "a new gate item with no lifting answer fails the row" || bad "no-lift: $st"
echo "$st" | grep -qF 'give it `--lift <the answer that ends the wait>`' && ok "the no-lift refusal names its cure (TD-244)" || bad "no-lift fix: $st"
# a person this repo's board does not list: coverage rests on another board — a ⚠, never a fail
case_pr "a new decision covered on another repo's board" "ledger: set TD-170 (session w-1)"
st=$(row open); [ "${st%% *}" = pass ] && echo "$st" | grep -q "⚠ TD-170 gains decision (kim)" \
  && ok "a decision for someone this board does not list is a ⚠" || bad "elsewhere: $st"

# TD-295 (ledgerboard v3.5, TD-150): a decision added beside a blocker in flight is deferred — the sweep asks it
# later — so the row flags it as a ⚠ and passes, where the same decision with no blocker fails as uncovered
case_pr "deferred: beside a live id" "ledger: set TD-161 (session w-1)"
st=$(row open); [ "${st%% *}" = pass ] && echo "$st" | grep -q "⚠ TD-161 gains decision (pat), deferred behind TD-162" \
  && ok "a decision deferred behind a live blocker is a ⚠, never a fail" || bad "deferred: $st"

# na on a PR that touches neither the ledger nor the board
git -C "$R" switch -q -C topic origin/main; echo y >> "$R/other.txt"; git -C "$R" commit -qam other
st=$(row open); [ "${st%% *}" = na ] && ok "the row is na on a PR touching neither ledger nor board" || bad "na: $st"

# TD-485: an entry's file moved out of docs/ is listed by its new name alone, and the row judges the change all the same
git -C "$R" switch -q -C topic origin/main; mkdir -p "$R/old"
git -C "$R" mv docs/ledger/TD-150.md old/note.md; git -C "$R" commit -qm "move an entry out"
st=$(row open); [ "${st%% *}" = pass ] && ok "an entry's file moved out of the ledger is judged, not na (TD-485)" || bad "moved out: $st"
git -C "$R" switch -q -C topic origin/main; mkdir -p "$R/old"
git -C "$R" mv "$(git -C "$R" ls-files docs/user_attention | grep -v README | head -1)" "$R/old/item.md"; git -C "$R" commit -qm "move an item out"
st=$(row open); [ "${st%% *}" = pass ] && ok "... and so is a board item's file moved out of the board" || bad "item moved out: $st"
unseen() {  # $1 = state: the row on a commit this clone does not have, whose listed files are none of the ledger's or the board's
  python3 - "$R" "$1" "$S" <<'EOF'
import sys
root, state, s = sys.argv[1:]
sys.path.insert(0, s)
import check_cadence as C
r = C.row_gates({"state": state, "head_sha": "0" * 40, "merge_sha": "0" * 40, "files": ["docs/x.md"]}, root)
print(r["status"], r["detail"])
EOF
}
st=$(unseen open); [ "${st%% *}" = unknown ] && grep -q "0000000 is not in this clone" <<<"$st" \
  && ok "no ledger or board file listed, and the head not here: unknown, saying why (TD-485)" || bad "unseen open: $st"
st=$(unseen merged); [ "${st%% *}" = na ] && grep -q "not checked" <<<"$st" && ok "... merged: na, saying it was not checked" || bad "unseen merged: $st"

# check_pr carries the row
grep -q '("gates", lambda: row_gates(pr, root))' "$S/check_cadence.py" && ok "check_pr runs the gates row" || bad "check_pr has no gates row"

echo "test_gates_row.sh: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
