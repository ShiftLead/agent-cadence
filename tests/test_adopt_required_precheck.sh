#!/usr/bin/env bash
# adopt_repo_settings.sh's last row, required_precheck (TD-427): whether the forge refuses a merge with no passing
# cadence/precheck, with nobody let past: GitHub's rulesets and branch protection. GitLab's
# and other hosts' are tests/test_adopt_required_precheck_gitlab.sh. Offline: tests/fixtures/scanning_forge.sh.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$ROOT/files/scripts/adopt_repo_settings.sh"
. "$ROOT/tests/fixtures/scanning_forge.sh"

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
for level in "'some'" "'off'" None; do
    blind "branch protection that holds for $level" "protect($level, 'cadence/precheck')" "does not say of whom"
done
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
check "github: a refused ruleset is exit 2 in the forge's words, the rest still applied" 2 <<< 'said "Name must be unique" && said "mend or delete that one" && said "refused required_precheck (" && said "applied: dependency_alerts"'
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

# a forge.py that dies, or says nothing, is never read as a row that is well
D="$TMP/dying"; cp -r "$ROOT/files/scripts" "$D"; mv "$D/forge.py" "$D/forge_real.py"
cat > "$D/forge.py" <<'PY'
import os, runpy, sys
if sys.argv[1] == "required-precheck" and ("--refuses" in sys.argv) == (os.environ["DIES"] == "refuses"):
    sys.exit(int(os.environ["DIES_RC"]))
runpy.run_path(os.path.join(os.path.dirname(os.path.abspath(__file__)), "forge_real.py"), run_name="__main__")
PY
for rc_ in 1 0; do
    state 'ruleset(1, "cadence/precheck")'
    out=$(cd "$G" && DIES=row DIES_RC=$rc_ bash "$D/adopt_repo_settings.sh" --check 2>&1); rc=$?
    check "a row forge.py never gave (its exit $rc_) is unreadable, never clean" 2 <<< 'row unreadable required_precheck && ! said clean'
    state ''
    out=$(cd "$G" && DIES=refuses DIES_RC=$rc_ bash "$D/adopt_repo_settings.sh" --apply --yes 2>&1); rc=$?
    check "…and --apply writes nothing when it cannot say what will be refused (exit $rc_)" 2 <<< 'nowrites && said "did not say what"'
done

# the flag
state ''; here --check --no-required-precheck
check "github: --no-required-precheck leaves the row out of the check" 0 <<< '! said required_precheck && last "clean: nothing to change" && ! grep -q "rules\|branches" "$CALLS"'
state 'd["alerts"] = 404'; here --apply --yes --no-required-precheck
check "github: …and out of the apply" 0 <<< '[ "$(writes)" = "PUT $R/vulnerability-alerts {}" ] && ! said "will refuse"'
state 'd["alerts"] = 404'; here --check --no-scanning
check "github: --no-scanning leaves the row in" 1 <<< 'row DRIFT required_precheck && ! said dependency_alerts'

echo; echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
