#!/usr/bin/env bash
# adopt_repo_settings.sh's scanning table on GitLab (TD-372; TD-327's design, *On GitLab*): push protection with Ultimate
# alone, the pipeline's jobs, Auto DevOps, and what --apply writes. Offline: tests/fixtures/scanning_forge.sh.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$ROOT/files/scripts/adopt_repo_settings.sh"
. "$ROOT/tests/fixtures/scanning_forge.sh"

# --- GitLab ------------------------------------------------------------------------------
BASE=gitlab SLUG=gitlab.example.com/grp/sub/thing
P=projects/grp%2Fsub%2Fthing
state ''; run --check
check "gitlab: Ultimate with all three is clean" 0 <<'T'
row ok secret_push_protection && row ok secret_detection && row ok dependency_scanning
last "clean: nothing to change"
grep -q "path=grp/sub/thing" "$CALLS" && ! grep "^glab" "$CALLS" | grep -vq -- "--hostname gitlab.example.com"
T
state 'd["security"]["secret_push_protection_enabled"] = False; jobs("test", "dependency-scanning")'; run --check
check "gitlab: Ultimate, push protection off and no secrets job: both drift" 1 <<< 'row DRIFT secret_push_protection && row DRIFT secret_detection && nowrites'
check "gitlab: …and --check names beside it what --apply never writes" 1 <<< 'said "re-run with --apply" && last "left: secret_detection is a line in the repo'"'"'s own file (the cure is above), which --apply never writes"'
run --apply --yes
check "gitlab: --apply turns on push protection alone, after which the missing job is n/a" 0 <<'T'
[ "$(writes)" = "PUT $P/security_settings {\"secret_push_protection_enabled\": true}" ]
tail -4 <<< "$out" | grep -qE "^  n/a +secret_detection "
last applied
T
state 'd["security"]["secret_push_protection_enabled"] = False; jobs("test")'; run --apply --yes
check "gitlab: push protection written, a dependency job still missing: exit 1 with its cure" 1 <<'T'
[ "$(wc -l < "$WRITES")" = 1 ] && said "Jobs/Dependency-Scanning.v2.gitlab-ci.yml"
last "left: dependency_scanning is a line in the repo's own file (the cure is above), which --apply never writes"
T
state 'free(); d["security"]["secret_push_protection_enabled"] = False; jobs("test")'; run --check
check "gitlab: without Ultimate the flag is never read, both its rows are n/a, a missing secrets job is drift with its cure" 1 <<'T'
row n/a secret_push_protection && row n/a dependency_scanning && row DRIFT secret_detection
said "needs GitLab Ultimate" && ! grep -q security_settings "$CALLS"
grep -qx "        - template: Jobs/Secret-Detection.gitlab-ci.yml" <<< "$out" && said "AST_ENABLE_MR_PIPELINES"
! said "re-run with --apply"
T
run --apply
check "gitlab: --apply with only a missing job asks nothing and writes nothing" 1 <<< '! said "no terminal" && ! said "apply these" && nowrites && ! grep -q security_settings "$CALLS"'
(cd "$TMP" && python3 "$ROOT/files/scripts/forge.py" set-scanning "$SLUG" secret_push_protection secret_detection > "$TMP/o" 2>&1); rc=$?; out=$(cat "$TMP/o")
check "gitlab: forge.py set-scanning itself refuses the flag below Ultimate, and a job" 1 <<< '[ "$(grep -c ^refused <<< "$out")" = 2 ] && nowrites'
state 'free(); jobs("test"); repo["squash_option"] = "default_off"'; run --apply --yes
check "gitlab: a merge setting is applied and the job still left, exit 1" 1 <<< '[ "$(writes)" = "PUT $P {\"squash_option\": \"always\"}" ] && said "left: secret_detection"'

# GitLab works the pipeline out, so a template's, a component's and the repo's own job read alike: by name
for names in '"secret_detection", "gemnasium-dependency_scanning"' '"secret_detection", "gemnasium-python-dependency_scanning"' '"build", "secret_detection", "dependency-scanning"'; do
    state "d['security']['secret_push_protection_enabled'] = True; jobs($names)"; run --check
    check "gitlab: jobs $names read ok" 0 <<< 'row ok secret_detection && row ok dependency_scanning'
done
for include in '{"type": "template", "location": "Jobs/Secret-Detection.gitlab-ci.yml"}' '{"type": "component", "location": "gitlab.com/components/secret-detection/secret-detection@1"}' '{"type": "local", "location": "ci/scan.yml"}'; do
    state "free(); jobs('secret_detection'); d['lint']['includes'] = [$include]"; run --check
    check "gitlab: the secrets job brought by $include reads ok" 0 <<< 'row ok secret_detection'
done
state 'free(); jobs("my-secret_detection", "dependency_scanning_x")'; run --check
check "gitlab: a job of a like name is not the secrets job" 1 <<< 'row DRIFT secret_detection'
state 'jobs("secret_detection", "dependency_scanning_x")'; run --check
check "gitlab: …nor the dependency job" 1 <<< 'row DRIFT dependency_scanning'

state 'free(); nofile()'; run --check
check "gitlab: no pipeline file is a missing job" 1 <<< 'row DRIFT secret_detection'
state 'free(); nofile(); repo["auto_devops_enabled"] = True'; run --check
check "gitlab: …under Auto DevOps it is not checked, which is no drift and never clean" 0 <<'T'
row not-checked secret_detection && said "Auto DevOps chooses the jobs"
last "nothing to change; not checked: secret_detection" && ! said clean
T
state 'nofile(); repo["auto_devops_enabled"] = True; d["security"]["secret_push_protection_enabled"] = False'; run --check
check "gitlab: …and drift beside one that is not checked names both" 1 <<< 'said "re-run with --apply" && last "not checked: secret_detection dependency_scanning"'
run --apply --yes
check "gitlab: …and an apply that leaves one says so" 0 <<< 'last "applied; not checked: dependency_scanning"'

M='repo["merge_method"] = "merge";'
unreadable "a refused security_settings" secret_push_protection "$M deny('security_get', 'glab: HTTP 403', '{\"error\": \"insufficient_granular_scope\", \"error_description\": \"needs [Security Setting: Read]\"}')" "needs [Security Setting: Read]"
unreadable "…with no secrets job either, that job" secret_detection "$M jobs('test'); deny('security_get', 'glab: HTTP 403')"
unreadable "security_settings without the boolean" secret_push_protection "$M d['security'] = {}" "hold no secret_push_protection_enabled"
unreadable "a flag that is null" secret_push_protection "$M d['security']['secret_push_protection_enabled'] = None"
unreadable "a project GraphQL does not show" secret_push_protection "$M d['graphql'] = {'data': {'project': None}}" "no such project"
unreadable "a GraphQL answer with no list" secret_push_protection "$M d['graphql']['data']['project']['securityScanners'] = None" "no list of the scanners"
unreadable "a GraphQL error beside its data" secret_push_protection "$M d['graphql']['errors'] = [{'message': 'too complex'}]" "too complex"
unreadable "a refused GraphQL" secret_push_protection "$M deny('graphql', 'glab: HTTP 500')" "HTTP 500"
unreadable "a refusal that gives its words as error alone" secret_push_protection "$M deny('security_get', 'glab: HTTP 403', '{\"error\": \"not on this plan\"}')" "(not on this plan)"
unreadable "a refusal of several lines, kept to its row" secret_push_protection "$M deny('security_get', 'a notice\\nglab: HTTP 500')" "a notice glab: HTTP 500"
unreadable "an invalid pipeline" secret_detection "$M free(); d['lint'] = {'valid': False, 'errors': ['jobs config should contain at least one visible job'], 'jobs': []}" "at least one visible job"
unreadable "a refused ci/lint" secret_detection "$M free(); deny('lint', 'glab: HTTP 403', '{\"error_description\": \"needs [CI Config: Read]\"}')" "needs [CI Config: Read]"
unreadable "a pipeline with no list of jobs" secret_detection "$M free(); d['lint']['jobs'] = None"

state 'd["security"]["secret_push_protection_enabled"] = False; jobs("test")
deny("security", "glab: HTTP 403", json.dumps({"message": "403 Forbidden, says GitLab"}))'
run --apply --yes
check "gitlab: a refused PUT with a job still missing is exit 2, in GitLab's words" 2 <<< 'said "403 Forbidden, says GitLab" && said "refused secret_push_protection ("'
state 'repo["merge_method"] = "merge"; deny("merge", "glab: HTTP 403", json.dumps({"message": "you may not"}))'; run --apply --yes
check "gitlab: a refused merge setting is in GitLab's words too" 2 <<< 'said "you may not"'
state 'free(); jobs("test")'; run --check --no-scanning
check "gitlab: --no-scanning reads none of it" 0 <<< '! grep -qE "graphql|security_settings|ci/lint" "$CALLS" && last "clean: nothing to change"'

echo; echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
