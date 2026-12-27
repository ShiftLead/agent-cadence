#!/usr/bin/env bash
# adopt_repo_settings.sh's second table, the forge's own scanning (TD-372; TD-327's design, section 1), on GitHub and on
# a host no backend reads: what is drift, n/a and unreadable, what --apply writes and what it never does. GitLab's is
# tests/test_adopt_scanning_gitlab.sh. Offline: the forge is tests/fixtures/scanning_forge.sh.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$ROOT/files/scripts/adopt_repo_settings.sh"
. "$ROOT/tests/fixtures/scanning_forge.sh"

# --- GitHub ------------------------------------------------------------------------------
BASE=github SLUG=tester/thing
R=repos/tester/thing
state ''; run --check
check "github: all three on is clean" 0 <<'T'
row ok secret_scanning && row ok secret_scanning_push_protection && row ok dependency_alerts
last "clean: nothing to change"
T
for one in secret_scanning secret_scanning_push_protection; do
    export ONE=$one
    state "repo['security_and_analysis']['$one']['status'] = 'disabled'"; run --check
    check "github: a public repo with $one off is drift, and --check writes nothing" 1 <<'T'
row DRIFT $ONE
nowrites
T
    run --apply --yes
    check "github: --apply turns on $one alone" 0 <<'T'
[ "$(writes)" = "PATCH $R {\"security_and_analysis\": {\"$ONE\": {\"status\": \"enabled\"}}}" ]
last applied
T
done
state 'd["alerts"] = 404'; run --check
check "github: the alerts off is drift" 1 <<< 'row DRIFT dependency_alerts && nowrites'
run --apply --yes
check "github: --apply turns on the alerts alone" 0 <<< '[ "$(writes)" = "PUT $R/vulnerability-alerts {}" ]'
state 'd["alerts"] = 404
for s in repo["security_and_analysis"].values(): s["status"] = "disabled"
repo["allow_merge_commit"] = True'
run --apply
check "github: --apply asks first, once for both tables: no terminal is a refusal" 2 <<< 'said "re-run with --yes" && nowrites'
if command -v script > /dev/null 2>&1; then
    out=$(printf 'y\n' | script -qec "bash '$S' --apply tester/thing" /dev/null 2>&1); rc=$?
    check "github: both tables, one question, the writes in order" 0 <<'T'
[ "$(grep -o "apply these to" <<< "$out" | wc -l)" = 1 ]
[ "$(sed -n 1p "$WRITES")" = "PATCH $R {\"allow_merge_commit\": false}" ]
[ "$(sed -n 2p "$WRITES")" = "PATCH $R {\"security_and_analysis\": {\"secret_scanning\": {\"status\": \"enabled\"}, \"secret_scanning_push_protection\": {\"status\": \"enabled\"}}}" ]
[ "$(sed -n 3p "$WRITES")" = "PUT $R/vulnerability-alerts {}" ] && [ "$(wc -l < "$WRITES")" = 3 ]
T
else
    echo "SKIP: no script(1) — the one question for both tables is not exercised"
fi

for vis in private internal; do
    state "repo['visibility'] = '$vis'; repo['security_and_analysis'] = None; d['alerts'] = 404"; run --check
    check "github: a repo that is $vis has the two secret settings n/a, and its alerts off is still drift" 1 <<'T'
row n/a secret_scanning && row n/a secret_scanning_push_protection && row DRIFT dependency_alerts
said "yours to turn on"
T
    run --apply --yes
    check "github: …and is never sent them ($vis)" 0 <<< '[ "$(writes)" = "PUT $R/vulnerability-alerts {}" ] && last applied'
done
state 'repo["visibility"] = "private"'; run --check
check "github: a private repo that bought them reads ok" 0 <<< 'row ok secret_scanning && row ok secret_scanning_push_protection'
state 'repo["visibility"] = "private"; repo["security_and_analysis"]["secret_scanning"]["status"] = "disabled"'; run --check
check "github: a private one with a secret setting off alone is no drift" 0 <<< 'row n/a secret_scanning && last "clean: nothing to change"'
(cd "$TMP" && python3 "$ROOT/files/scripts/forge.py" set-scanning tester/thing secret_scanning > "$TMP/o" 2>&1); rc=$?; out=$(cat "$TMP/o")
check "github: forge.py set-scanning itself refuses what is paid" 1 <<< 'said "refused" && nowrites'

M='repo["allow_merge_commit"] = True;'
unreadable "a secret setting missing on a public repo" secret_scanning "$M del repo['security_and_analysis']['secret_scanning']"
unreadable "no security_and_analysis on a public repo" secret_scanning_push_protection "$M repo['security_and_analysis'] = None"
unreadable "a secret setting of another value" secret_scanning "$M repo['security_and_analysis']['secret_scanning']['status'] = 'paused'" "paused"
unreadable "a missing visibility" secret_scanning "$M del repo['visibility']" "no visibility"
unreadable "a visibility of another value" secret_scanning "$M repo['visibility'] = 'odd'" "no visibility"
unreadable "an alerts answer of 200" dependency_alerts "$M d['alerts'] = 200" "neither 204 nor 404"
unreadable "an alerts answer of 403" dependency_alerts "$M d['alerts'] = 403" "HTTP 403"
unreadable "a 404 with no admin rights" dependency_alerts "$M d['alerts'] = 404; repo['permissions']['admin'] = False" "only to an admin"
unreadable "a 404 where the rights are not said" dependency_alerts "$M d['alerts'] = 404; del repo['permissions']" "only to an admin"
unreadable "an alerts call with no answer" dependency_alerts "$M deny('alerts_get', 'error connecting')" "error connecting"

# a refused write
state 'd["alerts"] = 404; repo["allow_merge_commit"] = True
repo["security_and_analysis"]["secret_scanning"]["status"] = "disabled"
deny("secrets", "gh: Secret scanning is not available for this repository. (HTTP 422)")'
run --apply --yes
check "github: the secret settings refused: the alerts are still turned on, the words printed, what was applied named" 2 <<'T'
said "Secret scanning is not available for this repository. (HTTP 422)"
said "refused secret_scanning (" && said "applied: allow_merge_commit dependency_alerts"
[ "$(tail -1 "$WRITES")" = "PUT $R/vulnerability-alerts {}" ]
T
state 'd["alerts"] = 404; repo["allow_merge_commit"] = True; deny("merge", "gh: Must have admin rights (HTTP 403)")'
run --apply --yes
check "github: the merge settings refused: the scanning is still written" 2 <<'T'
said "Must have admin rights (HTTP 403)" && said "refused allow_merge_commit (" && said "applied: dependency_alerts"
T
state 'd["alerts"] = 404; deny("alerts", "gh: No (HTTP 403)")'; run --apply --yes
check "github: the alerts refused, nothing applied" 2 <<< 'said "applied: nothing" && said "gh: No (HTTP 403)"'
state 'repo["security_and_analysis"]["secret_scanning"]["status"] = "disabled"; d["blind_after"] = 1'; run --apply --yes
check "github: a setting that cannot be read back after its write is exit 2" 2 <<< 'said "could not be read back" && ! said "did not stick"'
state 'repo["allow_merge_commit"] = True; d["merge_after"] = {"allow_merge_commit": None}'; run --apply --yes
check "github: a merge setting read back as null is exit 2" 2 <<< 'said "allow_merge_commit" && said "could not be read back" && ! said "did not stick"'
state 'repo["allow_merge_commit"] = True; d["deny_after"] = {"repo": {"err": "gh: gone (HTTP 502)", "out": ""}}'; run --apply --yes --no-scanning
check "github: merge settings that cannot be read back at all are exit 2" 2 <<< 'said "the merge settings could not be read back" && ! said "did not stick"'
state 'd["alerts"] = 404; d["lag"] = 1'; run --apply --yes
check "github: a read that lags the write of a scanning setting is waited for" 0 <<< 'said "applied (after 2 reads"'
state 'd["alerts"] = 404; d["garbage"] = ["alerts"]'; run --apply --yes
check "github: a writer that dies is a refusal, exit 2" 2 <<< 'said "refused dependency_alerts (" && said "applied: nothing"'
state 'd["alerts"] = 404; d["alerts_after"] = 404'; run --apply --yes
check "github: a write the read-back never shows did not stick, exit 1" 1 <<< 'said "did not stick"'

state 'd["alerts"] = 404; repo["security_and_analysis"] = None'; run --check --no-scanning
check "github: --no-scanning reads none of the three" 0 <<'T'
last "clean: nothing to change" && ! said scanning && ! said dependency_alerts
[ "$(wc -l < "$CALLS")" = 1 ] && ! grep -q vulnerability "$CALLS"
T
state 'd["alerts"] = 404; repo["allow_merge_commit"] = True'; run --apply --yes --no-scanning
check "github: …and writes none, the merge settings still applied" 0 <<< '[ "$(writes)" = "PATCH $R {\"allow_merge_commit\": false}" ] && ! grep -q vulnerability "$CALLS"'

# --- any other host ----------------------------------------------------------------------
git -C "$G" remote add origin https://example.org/a/b.git   # the fixture's checkout
other() {  # HOST WORDS, by name and from origin
    export WORDS="$2" H="$1"; : > "$CALLS"
    SLUG="$1/a/b"; run --check
    check "$1 by name: its line, exit 2, no forge called" 2 <<< 'said "scanning: not checked on $H: " && said "$WORDS" && said "osv-scanner" && [ ! -s "$CALLS" ]'
    git -C "$G" remote set-url origin "https://user:s3cr3t@$1/a/b/c.git"
    out=$(cd "$G" && bash "$S" --apply --yes 2>&1); rc=$?
    check "$1 from origin: the same" 2 <<< 'said "scanning: not checked on $H: " && said "$WORDS" && ! said s3cr3t && [ ! -s "$CALLS" ]'
}
other bitbucket.org "Atlassian's pipes"
for h in dev.azure.com ssh.dev.azure.com corp.visualstudio.com; do other "$h" "both are paid"; done
other codeberg.org "Forgejo, lists no scanning"
other git.corp.example 'set `forge` in docs/cadence.toml'
SLUG=bitbucket.org/a/b; run --check --no-scanning
check "--no-scanning leaves that line out" 2 <<< '! said "scanning:" && said "cannot verify"'
out=$(cd "$G" && git remote set-url origin https://github.com/a/b.git && CADENCE_FORGE=typo bash "$S" 2>&1); rc=$?
check "a bad forge setting on github.com is not blamed on the host" 2 <<< '! said "scanning: not checked"'
# what that line tells a GitHub under a name of its own to do works: the calls go to that host
BASE=github; state 'd["alerts"] = 404'; git -C "$G" remote set-url origin https://git.corp.example/a/b.git
out=$(cd "$G" && CADENCE_FORGE=github bash "$S" --apply --yes 2>&1); rc=$?
check "forge = github on another host: read and written there" 0 <<'T'
row ok dependency_alerts && [ "$(writes)" = "PUT repos/a/b/vulnerability-alerts {}" ]
! grep -v "^gh git.corp.example " "$CALLS"
T
out=$(cd "$G" && : > "$CALLS" && CADENCE_FORGE=github bash "$S" --check bitbucket.org/a/b 2>&1); rc=$?
check "forge = github: another host's repo of the same name, given by name, is not sent to it" 2 <<< 'said "scanning: not checked on bitbucket.org: " && [ ! -s "$CALLS" ]'

echo; echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
