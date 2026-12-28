#!/usr/bin/env bash
# adopt_repo_settings.sh's row for GitLab's automatic rebase (TD-469): read, not shown, and written once merge_method is ff.
# The attention report's line for it is tests/test_forge_gitlab.sh 8f to 8h. Offline: tests/fixtures/scanning_forge.sh.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$ROOT/files/scripts/adopt_repo_settings.sh"
. "$ROOT/tests/fixtures/scanning_forge.sh"

BASE=gitlab SLUG=gitlab.example.com/grp/sub/thing
export P=projects/grp%2Fsub%2Fthing R=automatic_rebase_enabled
export ON="PUT $P {\"$R\": true}" FF="PUT $P {\"merge_method\": \"ff\"}"
export BOTH="$FF"$'\n'"$ON"
OFF='repo["automatic_rebase_enabled"] = False;' GONE='del repo["automatic_rebase_enabled"];'
state ''; run --check
check "on is ok, and clean" 0 <<< 'row ok $R && last "clean: nothing to change"'
for flag in "" --no-scanning; do
    state "$OFF"; run --check $flag
    check "off is drift ${flag:-with every table}" 1 <<< 'row DRIFT $R && said "re-run with --apply" && nowrites'
done
run --apply
check "--apply asks before this write as before any" 2 <<< 'said "re-run with --yes" && nowrites'
run --apply --yes --no-scanning
check "--apply turns it on alone" 0 <<< '[ "$(writes)" = "$ON" ] && row ok $R && last applied'
: > "$WRITES"; run --apply --yes
check "…and writes nothing on a second run" 0 <<< 'nowrites && last "clean: nothing to change"'
state "$OFF repo['merge_method'] = 'merge'"; run --apply --yes
check "merge_method is written first, then this one" 0 <<< '[ "$(writes)" = "$BOTH" ] && last applied'
state "$OFF repo['merge_method'] = 'merge'; deny('merge', 'glab: HTTP 403', json.dumps({'message': 'you may not'}))"; run --apply --yes
check "merge_method refused: this one is not tried, and that is said" 2 <<'T'
[ "$(writes)" = "$FF" ] && said "$R: not tried, since merge_method is merge and not ff"
said "refused merge_method (" && said "; not tried: $R; applied: nothing"
T
state "$OFF repo['squash_option'] = 'default_off'; deny('merge', 'glab: HTTP 403')"; run --apply --yes
check "another setting refused, merge_method ff already: this one is tried" 2 <<< '[ "$(tail -1 "$WRITES")" = "$ON" ] && said "refused squash_option $R (" && ! said "not tried"'
state "$OFF deny('merge', 'glab: HTTP 403', json.dumps({'message': 'you may not'}))"; run --apply --yes
check "its own refusal is in GitLab's words, exit 2" 2 <<< 'said "$R: glab: HTTP 403 (you may not)" && said "refused $R ("'

state "$GONE"; run --check
check "not shown: not checked, saying where the setting is, and no drift" 0 <<< 'row not-checked $R && said "Settings, Merge requests" && last "nothing to change; not checked: $R"'
state "$GONE repo['merge_method'] = 'merge'"; run --check
check "…the others are still judged" 1 <<< 'row DRIFT merge_method && row not-checked $R && last "not checked: $R"'
run --apply --yes
check "…and written, this one not" 0 <<< '[ "$(writes)" = "$FF" ] && last "applied; not checked: $R"'
(cd "$TMP" && python3 "$ROOT/files/scripts/forge.py" set-auto-rebase "$SLUG" > "$TMP/o" 2>&1); rc=$?; out=$(cat "$TMP/o")
check "forge.py itself does not write one that is not shown" 1 <<< 'grep -q "^skipped" <<< "$out" && [ "$(writes)" = "$FF" ]'

# what cannot be read is never clean and never written; the first read is the merge settings', the second this row's
state 'repo["automatic_rebase_enabled"] = None'; run --apply --yes
check "null is neither on nor off: cannot verify" 2 <<< 'row unreadable $R && said "gives it as null" && nowrites'
for how in "deny('read', 'glab: HTTP 500')" ""; do
    state "$OFF d['bad_read'] = 2; $how"; run --apply --yes --no-scanning
    check "its read ${how:+refused}${how:-crashes forge.py}: unreadable, nothing written" 2 <<< 'row unreadable $R && said "cannot verify: $R" && nowrites'
done
state "$OFF d['bad_read'] = 3; deny('read', 'glab: HTTP 500')"; run --apply --yes --no-scanning
check "the writer's own read refused: nothing written, and no success" 2 <<< 'said "$R: glab: HTTP 500" && said "refused $R (" && nowrites'

BASE=github SLUG=o/r
state ''; run --check
check "github has no such row" 0 <<< '! said $R && last "clean: nothing to change"'

echo; echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
