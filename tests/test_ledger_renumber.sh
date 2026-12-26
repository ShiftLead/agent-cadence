#!/usr/bin/env bash
# TD-302: a rename that only pads ids (TD-12 to TD-012) is not an edit of the entries it renames. An open entry
# that waited on the person with no decision gate at the base (no-gate), with no **Ask:** line (no-ask), or with
# a wait in prose (prose-wait) stays standing — ℹ, never ⚠ — under `ledger.py --check --since REF` and the
# cadence check's `ledger` row, in both layouts; the base's entries are matched by number, as ledgerboard's
# entry_path() matches TD-7 to TD-007.md. A new ungated entry in the same rename still fails.
# Offline, fixture-driven: temp repos, no origin, HOME/XDG and the roster in a temp dir.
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
# ent ID TITLE EXTRA-HEADER-LINES BODY — an open entry
ent() { printf '## %s: %s\n\n**Priority:** Low\n**Added:** %s\n%b**Status:** Open\n\n**Why:** %s\n\n' "$1" "$2" "$TODAY" "$3" "$4"; }
# the cadence check's ledger row on HEAD as a merged PR (merge_sha^ is its base): "<status>|<detail>"
row() { local r=$1; shift; (cd "$DC/files/scripts" && python3 -c "
import sys; import check_cadence as K
pr = {'number': 9, 'state': 'merged', 'title': 'Ledger: pad the ids', 'files': sys.argv[3:], 'merge_sha': sys.argv[2]}
r = K.row_ledger(pr, sys.argv[1]); print(f\"{r['status']}|{r['detail']}\")" "$r" "$(git -C "$r" rev-parse HEAD)" "$@"); }
pad() { sed -E 's/TD-([0-9]{2})\b/TD-0\1/g; s/TD-([0-9])\b/TD-00\1/g' "$@"; }
# the base's three entries: TD-7 plain; TD-12 owned by the person, no gate, no Ask, naming TD-7 in its body;
# TD-15 whose Stage waits on TD-7 in prose
E7=$(ent TD-7 seven '' 'a fixture.')
E12=$(ent TD-12 twelve '**Owner:** person\n' 'it waits on the person, see TD-7.')
E15=$(ent TD-15 fifteen '**Stage:** next, waits on TD-7 first\n' 'a fixture.')

# 1. v1: one ledger file, its summary table and headings padded in one commit
V=$TMP/v1; mkdir -p "$V/docs"; git -C "$V" init -q -b main
{ printf '# Technical Debt\n\n## Summary\n\n| ID | Title | Priority | Status |\n|----|-------|----------|--------|\n'
  printf '| TD-7 | seven | Low | Open |\n| TD-12 | twelve | Low | Open |\n| TD-15 | fifteen | Low | Open |\n\n'
  printf '%s\n\n%s\n\n%s\n\n' "$E7" "$E12" "$E15"; } > "$V/docs/technical_debt.md"
printf '# Archive\n\n' > "$V/docs/technical_debt_archive.md"
git -C "$V" add -A && git -C "$V" commit -qm base && BASE=$(git -C "$V" rev-parse HEAD)
out=$(lp "$V" --check 2>&1)
grep -q "TD-12 waits on the person (Owner: person) but" <<<"$out" \
  && ok "v1 fixture: the base's TD-12 is ungated (a bare --check names it)" || bad "v1 base: $out"

git -C "$V" checkout -q -b pad
pad "$V/docs/technical_debt.md" > "$TMP/l" && mv "$TMP/l" "$V/docs/technical_debt.md"; git -C "$V" commit -qam pad
out=$(lp "$V" --check --since "$BASE" 2>&1); rc=$?
[ $rc = 0 ] && grep -q "0 error(s); 3 standing flag(s)" <<<"$out" && ! grep -q "^⚠" <<<"$out" \
  && ok "v1: --check --since reads TD-12 renamed TD-012 as standing — rc 0, its flags standing" || bad "v1 pad: rc=$rc $out"
out=$(lp "$V" --check --since "$BASE" --json 2>&1)
python3 -c "
import json, sys; d = json.loads(sys.argv[1]); f = {(r['id'], r['kind']): r for r in d['flags']}
assert d['errors'] == 0, d
assert f[('TD-012', 'no-gate')]['standing'] and f[('TD-012', 'no-gate')]['level'] == 'info', f
assert f[('TD-015', 'prose-wait')]['standing'], f" "$out" \
  && ok "v1: --json — no-gate on TD-012 and the prose wait on TD-015 (now TD-007) are standing, no errors" || bad "v1 json: $out"
out=$(cd "$V" && python3 -c "
import sys, subprocess; sys.path.insert(0, sys.argv[1]); import ledger as L
old = subprocess.run(['git', 'show', sys.argv[2] + ':docs/technical_debt.md'], capture_output=True, text=True).stdout
now = open('docs/technical_debt.md').read()
print(sorted((r['id'], r['standing']) for r in L.ask_flags(now, '', old)))" "$DC/files/scripts" "$BASE")
[ "$out" = "[('TD-012', True)]" ] \
  && ok "v1: the no-ask ℹ on TD-012 is standing — its body differs from TD-12's only in a padded id" || bad "v1 no-ask: $out"
out=$(row "$V" docs/technical_debt.md)
[ "${out%%|*}" != fail ] && ! grep -q "no decision (<person>) gate" <<<"$out" && ! grep -q "with no \*\*Ask:\*\*" <<<"$out" \
  && ok "v1: the cadence check's ledger row does not fail the rename, warning of neither standing flag" || bad "v1 row: $out"

# the same rename adding a new ungated entry: the new one still fails, the renamed one still stands
ent TD-016 sixteen '**Owner:** person\n' 'new.' >> "$V/docs/technical_debt.md"
sed -i 's/^| TD-015 | fifteen | Low | Open |$/&\n| TD-016 | sixteen | Low | Open |/' "$V/docs/technical_debt.md"
git -C "$V" commit -qam new
out=$(lp "$V" --check --since "$BASE" 2>&1); rc=$?
[ $rc = 1 ] && grep -q "^⚠ TD-016 waits on the person (Owner: person) but" <<<"$out" && ! grep -q "TD-012" <<<"$out" \
  && ok "v1: a new ungated entry beside the rename still fails (rc 1), TD-012 stays standing" || bad "v1 new: rc=$rc $out"
out=$(row "$V" docs/technical_debt.md)
[ "${out%%|*}" = fail ] && grep -q "TD-016" <<<"$out" && ! grep -q "⚠ TD-012" <<<"$out" \
  && ok "v1: the ledger row fails on TD-016 alone" || bad "v1 new row: $out"

# a new TD-007 beside a TD-7 that stays is another entry, never TD-7 renamed
out=$(cd "$DC/files/scripts" && python3 -B -c "
import ledger as L
was = '## TD-7: x\n\n**Priority:** Low\n**Owner:** person\n**Status:** Open\n\n**Why:** x.\n\n'
now = was + was.replace('TD-7', 'TD-007')
print([[r['id'] for r in f(now, '', was) if not r['standing']] for f in (L.ungated_flags, L.ask_flags)])")
[ "$out" = "[['TD-007'], ['TD-007']]" ] \
  && ok "a new TD-007 beside a standing TD-7 is not read as its rename" || bad "twin: $out"

# 2. v2: one file per entry, each file renamed with its heading (the consumer's shape)
W=$TMP/v2; L="$W/docs/ledger"; mkdir -p "$L/archive"; git -C "$W" init -q -b main
printf '# Ledger\n\nLedgerboard: 2\n' > "$L/README.md"
printf '%s\n' "$E7" > "$L/TD-7.md"; printf '%s\n' "$E12" > "$L/TD-12.md"; printf '%s\n' "$E15" > "$L/TD-15.md"
for n in 7 12 15; do lp "$W" fmt "TD-$n" >/dev/null 2>&1; done  # canonical at the base, so only the rename is judged
git -C "$W" add -A && git -C "$W" commit -qm base && BASE=$(git -C "$W" rev-parse HEAD)
git -C "$W" checkout -q -b pad
for n in 7 12 15; do
  p=$(printf 'TD-%03d.md' "$n"); git -C "$W" mv "docs/ledger/TD-$n.md" "docs/ledger/$p"
  pad "$L/$p" > "$TMP/e" && mv "$TMP/e" "$L/$p"
done
git -C "$W" add -A && git -C "$W" commit -qm pad
out=$(lp "$W" --check --since "$BASE" 2>&1); rc=$?
[ $rc = 0 ] && ! grep -q "^⚠" <<<"$out" \
  && ok "v2: --check --since reads TD-12.md renamed TD-012.md as standing — rc 0" || bad "v2 pad: rc=$rc $out"
out=$(lp "$W" --check --since "$BASE" --json 2>&1)
python3 -c "
import json, sys; d = json.loads(sys.argv[1]); f = {(r['id'], r['kind']): r for r in d['flags']}
assert d['errors'] == 0, d
assert f[('TD-012', 'no-gate')]['standing'] and f[('TD-012', 'no-gate')]['level'] == 'info', f
assert f[('TD-015', 'prose-wait')]['standing'], f" "$out" \
  && ok "v2: --json — no-gate on TD-012 and the prose wait on TD-015 are standing, no errors" || bad "v2 json: $out"
files=$(git -C "$W" diff --name-only "$BASE" HEAD | tr '\n' ' ')
# shellcheck disable=SC2086
out=$(row "$W" $files)
[ "${out%%|*}" != fail ] && ! grep -q "no decision (<person>) gate" <<<"$out" \
  && ok "v2: the cadence check's ledger row does not fail the rename" || bad "v2 row: $out"

echo; echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
