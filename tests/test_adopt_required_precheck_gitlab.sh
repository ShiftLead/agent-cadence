#!/usr/bin/env bash
# adopt_repo_settings.sh's last row, required_precheck (TD-427), on GitLab (*Pipelines must succeed*) and on a host no
# backend reads. GitHub's is tests/test_adopt_required_precheck.sh. Offline: tests/fixtures/scanning_forge.sh.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$ROOT/files/scripts/adopt_repo_settings.sh"
. "$ROOT/tests/fixtures/scanning_forge.sh"

sets

# --- GitLab: as the trial on a project of ours found (the entry's Log) -----------------------
BASE=gitlab SLUG=gitlab.example.com/grp/sub/thing P=projects/grp%2Fsub%2Fthing
origin https://gitlab.example.com/grp/sub/thing.git
M="PUT $P {\"allow_merge_on_skipped_pipeline\": false, \"only_allow_merge_if_pipeline_succeeds\": true}"; export M
state 'free(); nofile()'; here --check --no-scanning
check "gitlab: no pipeline of its own and the setting off is drift" 1 <<< 'row DRIFT required_precheck && said "only_allow_merge_if_pipeline_succeeds is false" && nowrites'
here --apply --yes --no-scanning
check "gitlab: --apply sets the two, saying what will be refused" 0 <<< '[ "$(writes)" = "$M" ] && said "GitLab will refuse to merge" && last applied'
: > "$WRITES"; here --apply --yes --no-scanning
check "gitlab: …and nothing on a second run" 0 <<< 'nowrites && row ok required_precheck'
state 'free(); nofile(); repo["only_allow_merge_if_pipeline_succeeds"] = True; repo["allow_merge_on_skipped_pipeline"] = True'; here --check --no-scanning
check "gitlab: a skipped pipeline counted as a success is drift" 1 <<< 'said "allow_merge_on_skipped_pipeline is true"'
state 'free(); nofile(); repo["only_allow_merge_if_pipeline_succeeds"] = True'; here --check --no-scanning
check "gitlab: a skipped pipeline never set (null) is off" 0 <<< 'row ok required_precheck'
state 'free(); nofile(); del repo["only_allow_merge_if_pipeline_succeeds"]'; here --check --no-scanning
check "gitlab: a setting this token is not shown is unreadable" 2 <<< 'row unreadable required_precheck && said "does not show only_allow_merge_if_pipeline_succeeds"'
state 'free(); deny("lint", "glab: HTTP 403")'; here --check --no-scanning
check "gitlab: so is a pipeline that cannot be read" 2 <<< 'row unreadable required_precheck'
for kind in 'jobs("test")' 'nofile(); repo["auto_devops_enabled"] = True'; do
    state "free(); $kind"; here --apply --yes --no-scanning
    check "gitlab: a project with a pipeline of its own ($kind) is not checked and nothing is written" 0 <<< 'row not-checked required_precheck && said "does not require $PC" && nowrites && last "nothing to change; not checked: required_precheck"'
done
state 'free(); nofile(); deny("merge", "glab: HTTP 403", json.dumps({"message": "you may not"}))'; here --apply --yes --no-scanning
check "gitlab: a refused write is exit 2, in GitLab's words" 2 <<< 'said "you may not" && said "refused required_precheck ("'

# --- any other host ----------------------------------------------------------------------
SLUG=bitbucket.org/a/b; : > "$CALLS"; origin https://bitbucket.org/a/b.git
for flag in "" --no-scanning; do
    here --check $flag
    check "another host, from origin ${flag:-with both}: told that this was not checked" 2 <<< 'said "required_precheck: not checked on bitbucket.org: " && [ ! -s "$CALLS" ]'
    out=$(bash "$S" --check $flag "$SLUG" 2>&1); rc=$?
    check "another host, by name ${flag:-with both}: the same" 2 <<< 'said "required_precheck: not checked on bitbucket.org: "'
done
here --check --no-required-precheck
check "another host: the flag leaves that line out" 2 <<< '! said required_precheck && said "scanning: not checked"'

echo; echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
