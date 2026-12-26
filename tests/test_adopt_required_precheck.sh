#!/usr/bin/env bash
# adopt_repo_settings.sh's last row, required_precheck (TD-427): whether the forge refuses a merge with no passing
# cadence/precheck, with nobody let past. GitHub's rulesets and branch protection, GitLab's *Pipelines must succeed*, and
# a host no backend reads. Offline: tests/fixtures/scanning_forge.sh.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$ROOT/files/scripts/adopt_repo_settings.sh"
. "$ROOT/tests/fixtures/scanning_forge.sh"

G="$TMP/clone"; git init -q "$G"; mkdir -p "$G/docs"
origin() { git -C "$G" remote remove origin 2>/dev/null; git -C "$G" remote add origin "$1"; }
sets() { printf 'precheck = "make check"\n' > "$G/docs/cadence.toml"; }
here() { out=$(cd "$G" && bash "$S" "$@" 2>&1 </dev/null); rc=$?; }   # the checkout's own repo
PC=cadence/precheck

# --- GitHub ------------------------------------------------------------------------------
BASE=github SLUG=tester/thing R=repos/tester/thing
origin https://github.com/tester/thing.git; sets
state ''; here --check
check "github: nothing requires it: drift, exit 1, nothing written" 1 <<< 'row DRIFT required_precheck && said "nothing on main requires $PC" && nowrites'
state 'ruleset(1); ruleset(2, "ci"); protect("everyone", "ci")'; here --check
check "github: rules that require something else are drift too" 1 <<< 'said "nothing on main requires $PC"'
state 'ruleset(1, "cadence/precheck", enforcement="evaluate")'; here --check
check "github: a ruleset that is not active is no rule" 1 <<< 'said "nothing on main requires $PC"'
state 'ruleset(1, "ci", "cadence/precheck")'; here --check
check "github: a ruleset with nobody let past is ok" 0 <<< 'row ok required_precheck && last "clean: nothing to change"'
state 'protect("everyone", "cadence/precheck")'; here --check
check "github: so is branch protection that holds for admins" 0 <<< 'row ok required_precheck'
state 'protect("non_admins", "cadence/precheck")'; here --check
check "github: branch protection that lets the admins past is drift and says so" 1 <<< 'row DRIFT required_precheck && said "the repo'"'"'s admins (branch protection)"'
state 'ruleset(1, "cadence/precheck", name="gate", bypass=[{"actor_id": 5, "actor_type": "RepositoryRole", "bypass_mode": "always"}, {"actor_id": 77, "actor_type": "Team", "bypass_mode": "pull_request"}, {"actor_id": None, "actor_type": "OrganizationAdmin", "bypass_mode": "always"}])'; here --check
check "github: a ruleset with a bypass is drift, and names each who may use it" 1 <<'T'
row DRIFT required_precheck && said "the repo's admin role (ruleset gate)" && said "Team 77 (ruleset gate)" && said "the organization's admins (ruleset gate)"
T
B='bypass=[{"actor_id": 5, "actor_type": "RepositoryRole", "bypass_mode": "always"}]'
state "ruleset(1, $B); ruleset(2, 'cadence/precheck')"; here --check
check "github: a bypass on another rule is not this row's" 0 <<< 'row ok required_precheck'
state "ruleset(1, 'cadence/precheck', $B); ruleset(2, 'cadence/precheck'); protect('non_admins', 'cadence/precheck')"; here --check
check "github: one rule that lets nobody past is enough" 0 <<< 'row ok required_precheck'

# not judged
rm "$G/docs/cadence.toml"; state ''; here --check
check "github: a repo that sets no precheck is n/a, and no rule is read" 0 <<< 'row n/a required_precheck && last "clean: nothing to change" && ! grep -q "rules\|branches" "$CALLS"'
printf 'precheck = 3\n' > "$G/docs/cadence.toml"; state ''; here --check
check "github: a settings file that cannot be read is unreadable, not unset" 2 <<< 'row unreadable required_precheck'
sets
PLAN='gh: Upgrade to GitHub Pro or make this repository public to enable this feature. (HTTP 403)'
state "repo['visibility'] = 'private'; deny('rules', '$PLAN')"; here --check
check "github: a private repo whose plan has no rulesets is n/a" 0 <<< 'row n/a required_precheck && last "clean: nothing to change"'
state "deny('rules', '$PLAN'); deny('branches', '$PLAN')"; here --check
check "github: …with the same 403 on the branch as well" 0 <<< 'row n/a required_precheck'
out=$(cd "$G" && : > "$CALLS" && bash "$S" --check tester/thing 2>&1); rc=$?
check "github: a repo given by name is not checked, in a checkout of it too" 0 <<< 'row not-checked required_precheck && last "nothing to change; not checked: required_precheck" && ! grep -q "rules\|branches" "$CALLS"'

# not readable: exit 2, and --apply writes nothing, a drifted merge setting beside it included
blind() {  # NAME STATE WORDS
    export WORDS="$3"
    state "repo['allow_merge_commit'] = True; $2"; here --check
    check "github: $1 is unreadable, exit 2" 2 <<< 'row unreadable required_precheck && said "$WORDS" && said "cannot verify"'
    here --apply --yes
    check "github: …and --apply writes nothing ($1)" 2 <<< nowrites
}
blind "a ruleset whose answer leaves out its bypass list" "ruleset(1, 'cadence/precheck'); del d['rulesets']['1']['bypass_actors']" "ruleset mine does not say who may bypass it"
blind "a ruleset this login cannot read" "ruleset(1, 'cadence/precheck'); deny('rulesets/1', 'gh: Not Found (HTTP 404)')" "HTTP 404"
blind "the rules refused" "deny('rules', 'gh: Server Error (HTTP 500)')" "the rules on main: gh: Server Error (HTTP 500)"
blind "the branch refused" "deny('branches', 'gh: Server Error (HTTP 500)')" "branch protection: gh: Server Error (HTTP 500)"
blind "the branch refused beside a rule with a bypass" "ruleset(1, 'cadence/precheck', $B); deny('branches', 'gh: Server Error (HTTP 500)')" "branch protection: "
blind "branch protection that does not say whom it holds" "protect('some', 'cadence/precheck')" "does not say of whom (some)"
for also in "ruleset(1, 'cadence/precheck'); del d['rulesets']['1']['bypass_actors']" "deny('branches', 'gh: Server Error (HTTP 500)')"; do
    state "$also; ruleset(2, 'cadence/precheck')"; here --check
    check "github: …but another rule that qualifies makes it ok ($also)" 0 <<< 'row ok required_precheck'
done
state "deny('rules', 'gh: Server Error (HTTP 500)'); protect('everyone', 'cadence/precheck')"; here --check
check "github: …as branch protection does where the rules are refused" 0 <<< 'row ok required_precheck'

# --apply
export RULE='{"bypass_actors": [], "conditions": {"ref_name": {"exclude": [], "include": ["~DEFAULT_BRANCH"]}}, "enforcement": "active", "name": "cadence/precheck required", "rules": [{"parameters": {"required_status_checks": [{"context": "cadence/precheck"}], "strict_required_status_checks_policy": false}, "type": "required_status_checks"}], "target": "branch"}'
state "ruleset(1, 'cadence/precheck', $B)"; here --apply
check "github: --apply with no terminal says what the rule will refuse, and writes nothing" 2 <<< 'said "GitHub will refuse, from everyone, a direct push" && said "re-run with --yes" && nowrites'
here --apply --yes
check "github: --apply --yes says it too, and sends one ruleset of its own beside the one with a bypass" 0 <<'T'
said "a sweep's stamp" && said "a service account's append, §4.4" && said "a tool's direct edit, §4.5" && said "the merge of any pull request whose head has none"
[ "$(writes)" = "POST $R/rulesets $RULE" ]
last applied && tail -3 <<< "$out" | grep -qE "^  ok +required_precheck "
T
: > "$WRITES"; here --apply --yes
check "github: a second run writes nothing and warns of nothing" 0 <<< 'nowrites && last "clean: nothing to change" && ! said "will refuse"'
state 'd["alerts"] = 404; repo["allow_merge_commit"] = True'; here --apply --yes
check "github: beside other drift it is written last" 0 <<< '[ "$(wc -l < "$WRITES")" = 3 ] && [ "$(tail -1 "$WRITES")" = "POST $R/rulesets $RULE" ] && last applied'
state 'd["alerts"] = 404'; run --apply --yes; out=$(cd "$G" && bash "$S" --check 2>&1); rc=$?
check "github: --apply without the row leaves it as drift for a run that has it" 1 <<< 'row DRIFT required_precheck && ! grep -q rulesets "$WRITES"'
state 'd["alerts"] = 404; deny("gate", "gh: Validation Failed: Name must be unique (HTTP 422)")'; here --apply --yes
check "github: a refused ruleset is exit 2 in the forge's words, the rest still applied" 2 <<< 'said "Name must be unique" && said "refused required_precheck (" && said "applied: dependency_alerts"'
state 'd["gate_sticks"] = False'; here --apply --yes
check "github: a ruleset the read-back never shows did not stick" 1 <<< 'said "did not stick"'
state 'd["garbage"] = ["gate"]'; here --apply --yes
check "github: a writer that dies is a refusal, exit 2" 2 <<< 'said "refused required_precheck ("'
state 'ruleset(1, "cadence/precheck")'
out=$(cd "$G" && python3 "$ROOT/files/scripts/forge.py" require-precheck 2>&1); rc=$?
check "github: forge.py require-precheck itself writes nothing where it is ok" 0 <<< 'nowrites'
rm "$G/docs/cadence.toml"; state ''
out=$(cd "$G" && python3 "$ROOT/files/scripts/forge.py" require-precheck 2>&1); rc=$?
check "github: …and refuses where the repo sets no precheck" 1 <<< 'said refused && said "n/a" && nowrites'
sets

# the flag
state ''; here --check --no-required-precheck
check "github: --no-required-precheck leaves the row out of the check" 0 <<< '! said required_precheck && last "clean: nothing to change" && ! grep -q "rules\|branches" "$CALLS"'
state 'd["alerts"] = 404'; here --apply --yes --no-required-precheck
check "github: …and out of the apply" 0 <<< '[ "$(writes)" = "PUT $R/vulnerability-alerts {}" ] && ! said "will refuse"'
state 'd["alerts"] = 404'; here --check --no-scanning
check "github: --no-scanning leaves the row in" 1 <<< 'row DRIFT required_precheck && ! said dependency_alerts'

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
