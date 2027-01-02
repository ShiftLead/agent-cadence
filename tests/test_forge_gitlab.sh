#!/usr/bin/env bash
# TD-104: forge.py's GitLab backend. `glab` is a PATH shim answering from JSON fixtures in the
# shapes a real project returned (glab 1.123.0, gitlab.com, 2026-10-13 — the forge plan's
# *GitLab, as read*): the MR object, its diffs, its notes (system notes among them), the
# pipelines on a sha and their jobs, the project's settings. Covered: the classifier, every
# check_cadence.py row that reads the forge, the SessionStart open-MR line and settings line,
# forge.py check, adopt_repo_settings.sh's check and apply; and (TD-228, read from gitlab-org/gitlab-test 2026-11-05)
# the event checks' reads and the gate sweep's MR list, diff and create.
#
# Offline: origin names a GitLab host, but GIT_ALLOW_PROTOCOL=file stops any fetch before it
# leaves the machine; origin/main is made with update-ref. HOME, XDG_CONFIG_HOME,
# AGENT_CADENCE_REG_DIR and git config are temp. Timestamps derive from the run date (TD-24).
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
unset CLAUDE_CONFIG_DIR CODEX_HOME GEMINI_CLI_HOME GROK_HOME  # each names a real login's folder, which would be read (TD-512)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$DC/files/scripts"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export CADENCE_PRECHECK_DIR="$TMP/pre"; mkdir -p "$CADENCE_PRECHECK_DIR"   # TD-306: never the machine's /var/tmp
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t GIT_ALLOW_PROTOCOL=file
unset CADENCE_FORGE
mkdir -p "$HOME" "$AGENT_CADENCE_REG_DIR"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

# --- the glab shim: `api --hostname H <endpoint> [flags]` answered from $FAKE/<file> ---------
FAKE="$TMP/fake"; BIN="$TMP/bin"; mkdir -p "$FAKE" "$BIN"
cat > "$BIN/glab" <<'SHIM'
#!/usr/bin/env python3
import os, re, sys
a = sys.argv[1:]
open(os.environ["GLAB_LOG"], "a").write(" ".join(a) + "\n")
F = os.environ["FAKE_DIR"]
if a[:2] == ["auth", "status"]:
    sys.exit(0 if os.path.exists(f"{F}/authed") else 1)
if a[:1] != ["api"]:
    print(f"glab-shim: unhandled: {a}", file=sys.stderr); sys.exit(64)
ep = next(x for x in a[1:] if x.startswith("projects/") or x in ("user", "graphql"))
method = a[a.index("-X") + 1] if "-X" in a else "GET"
path = ep.split("?")[0]
name = {  # endpoint → fixture file
    r"graphql": "graphql.json",
    r"projects/[^/]+/ci/lint$": "lint.json",
    r"projects/[^/]+$": "project.json",
    r"projects/[^/]+/merge_requests$": "mr_create.json" if method == "POST" else "mrlist.json",
    r"projects/[^/]+/merge_requests/(\d+)$": r"mr_\1.json",
    r"projects/[^/]+/merge_requests/(\d+)/diffs$": r"diffs_\1.json",
    r"projects/[^/]+/merge_requests/(\d+)/notes$": r"note_post_\1.json" if method == "POST" else r"notes_\1.json",
    r"projects/[^/]+/merge_requests/(\d+)/commits$": r"mrcommits_\1.json",
    r"projects/[^/]+/members/all$": "members.json",
    r"projects/[^/]+/repository/commits/([\w%.-]+)$": r"commit_\1.json",
    r"projects/[^/]+/repository/commits/(\w+)/merge_requests$": r"commitmrs_\1.json",
    r"projects/[^/]+/repository/tree$": "tree_" + ep.partition("?")[2].replace("%2F", "-") + ".json",
    r"projects/[^/]+/pipelines$": "pipelines.json",
    r"projects/[^/]+/pipelines/(\d+)$": r"pipeline_\1.json",
    r"projects/[^/]+/pipelines/(\d+)/jobs$": r"jobs_\1.json",
    r"projects/[^/]+/pipelines/(\d+)/bridges$": r"bridges_\1.json",
    r"projects/[^/]+/repository/commits/(\w+)/discussions$": r"discussion_\1.json",
    r"projects/[^/]+/repository/commits/(\w+)/statuses$": r"statuses_\1.json",
    r"projects/[^/]+/statuses/(\w+)$": "status_post.json",
    r"projects/[^/]+/repository/files/([^/]+)/raw$": r"file_\1",
    r"projects/[^/]+/repository/merge_base$": "merge_base_" + ep.partition("?")[2].replace("refs%5B%5D=", "").replace("&", "_") + ".json",
}
if method == "POST" and "/statuses/" in path:
    open(f"{F}/post.args", "w").write(__import__("json").dumps(a))
if method == "POST" and path.endswith(("/notes", "/discussions")):
    open(f"{F}/comment.args", "w").write(__import__("json").dumps(a))
for pat, f in name.items():
    m = re.fullmatch(pat, path)
    if m:
        f = m.expand(f)
        if method == "PUT":
            open(f"{F}/put.args", "w").write(__import__("json").dumps(a))
        if os.path.exists(f"{F}/{f}.err"):
            print(open(f"{F}/{f}.err").read().strip(), file=sys.stderr); sys.exit(1)
        if os.path.exists(f"{F}/{f}"):
            body = open(f"{F}/{f}").read()
            q = dict(kv.split("=", 1) for kv in ep.partition("?")[2].split("&") if "=" in kv)
            if f.startswith("statuses_") and "name" in q:   # GitLab's ?name= filter
                from urllib.parse import unquote
                body = __import__("json").dumps([x for x in __import__("json").loads(body) if x["name"] == unquote(q["name"])])
            if f.startswith("jobs_"):   # a retried job's earlier tries only when asked for; a page past the first only with --paginate
                import json
                got = [j for j in json.loads(body) if q.get("include_retried") == "true" or not j.pop("retried", False)]
                n = int(q.get("per_page", 20))
                pages = [got[i:i + n] for i in range(0, len(got), n)] or [[]]
                body = "".join(json.dumps(x) for x in (pages if "--paginate" in a else pages[:1]))
            sys.stdout.write(body); sys.exit(0)
        print('{"message":"404 Not found"}glab: 404 Not found (HTTP 404)', file=sys.stderr); sys.exit(1)
print(f"glab-shim: unhandled api {ep}", file=sys.stderr); sys.exit(64)
SHIM
chmod +x "$BIN/glab"
export PATH="$BIN:$PATH" FAKE_DIR="$FAKE" GLAB_LOG="$TMP/glab.log"
touch "$FAKE/authed"

ts() { date -u -d "$1" +%Y-%m-%dT%H:%M:%S.000Z; }
MERGED=$(ts "2 hours ago"); BEFORE=$(ts "3 hours ago"); AFTER=$(ts "1 hour ago"); OLD=$(ts "5 days ago")

R="$TMP/repo"; git init -q -b main "$R"
mkdir -p "$R/docs"; echo base > "$R/base.txt"; printf '# ledger\n' > "$R/docs/technical_debt.md"
git -C "$R" add . && git -C "$R" commit -qm base
git -C "$R" remote add origin https://gitlab.example.com/grp/sub/thing.git
git -C "$R" update-ref refs/remotes/origin/main HEAD
classify() { (cd "$1" && python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import forge; print(*forge.origin_forge("."))' "$S"); }

# 1. the classifier: gitlab.com and a host whose first label is gitlab are GitLab under auto
C="$TMP/cls"; git init -q "$C"
while IFS='|' read -r url want; do
    git -C "$C" remote remove origin 2>/dev/null; git -C "$C" remote add origin "$url"
    [ "$(classify "$C")" = "$want" ] && ok "1 origin_forge: $url → $want" || bad "1 $url: got '$(classify "$C")', want '$want'"
done <<'T'
git@gitlab.com:Group/Thing.git|gitlab gitlab.com/group/thing
https://gitlab.com/group/sub/thing|gitlab gitlab.com/group/sub/thing
ssh://git@gitlab.corp.example:2222/a/b.git|gitlab gitlab.corp.example/a/b
https://code.corp.example/a/b.git|other code.corp.example
https://mygitlab.example/a/b.git|other mygitlab.example
T
git -C "$C" remote set-url origin https://code.corp.example/a/b.git
[ "$(cd "$C" && CADENCE_FORGE=gitlab classify .)" = "gitlab code.corp.example/a/b" ] && ok "1 forge=gitlab: a GitLab under any host" || bad "1 forge=gitlab: $(cd "$C" && CADENCE_FORGE=gitlab classify .)"
git -C "$C" remote set-url origin /srv/git/thing.git
out=$(cd "$C" && CADENCE_FORGE=gitlab python3 "$S/check_cadence.py" --pr 1 2>&1); rc=$?
[ "$rc" = 2 ] && grep -q "origin names no project" <<< "$out" && ok "1 forge=gitlab with a hostless origin: cannot check, saying why" || bad "1 hostless rc=$rc: $out"

# --- fixtures for check_cadence.py ---------------------------------------------------------
SQ=$(printf 'a%.0s' {1..40}); HEAD_SHA=$(printf 'b%.0s' {1..40}); MC=$(printf 'c%.0s' {1..40})
mr() {  # n state merge_commit_sha squash_commit_sha target merged_at
    cat > "$FAKE/mr_$1.json" <<J
{"iid": $1, "web_url": "https://gitlab.example.com/grp/sub/thing/-/merge_requests/$1", "state": "$2",
 "title": "topic $1", "description": "body", "source_branch": "topic$1", "target_branch": "$5",
 "sha": "$HEAD_SHA", "merged_at": $6, "merge_commit_sha": $3, "squash_commit_sha": $4,
 "updated_at": "$MERGED", "created_at": "$OLD", "draft": false, "user_notes_count": 2,
 "source_project_id": 9, "target_project_id": 9,
 "references": {"short": "!$1"}}
J
    echo '[{"old_path": "src/a.py", "new_path": "src/a.py"}]' > "$FAKE/diffs_$1.json"
}
notes() {  # n body-of-the-review created_at
    cat > "$FAKE/notes_$1.json" <<J
[{"id": 1, "body": "mentioned in commit $SQ", "author": {"username": "bot"}, "created_at": "$BEFORE", "updated_at": "$BEFORE", "system": true},
 {"id": 2, "body": "$2", "author": {"username": "rev"}, "created_at": "$3", "updated_at": "$3", "system": false}]
J
}
echo "{\"id\": \"$SQ\", \"parent_ids\": [\"$(printf 'd%.0s' {1..40})\"]}" > "$FAKE/commit_$SQ.json"
echo "{\"id\": \"$MC\", \"parent_ids\": [\"1111111111111111111111111111111111111111\", \"2222222222222222222222222222222222222222\"]}" > "$FAKE/commit_$MC.json"
pipelines() { echo "$1" > "$FAKE/pipelines.json"; }
rows() { (cd "$R" && python3 "$S/check_cadence.py" --pr "$1" --json 2>&1); }
get() { python3 -c 'import json,sys; d=json.loads(sys.stdin.read())["prs"][0]; r={x["rule"]: x for x in d["rows"]}[sys.argv[1]]; print(r["status"], r["detail"])' "$1"; }

# 2. a merged ff + always-squash MR: merge_commit_sha "" and the squash sha is what landed
mr 3 merged '""' "\"$SQ\"" main "\"$MERGED\""
notes 3 "cadence-review: SHIP · sonnet · code · 0 findings" "$BEFORE"
pipelines "[{\"id\": 7, \"status\": \"success\", \"source\": \"merge_request_event\"}]"
out=$(rows 3)
[ "$(get pr <<< "$out")" = "pass merged ${SQ:0:7}, one parent (squash inferred)" ] && ok "2a pr row: the squash_commit_sha, one parent" || bad "2a: $(get pr <<< "$out")"
get review <<< "$out" | grep -q "^pass SHIP · sonnet · code · 0 findings · 60 min before merge" && ok "2b review row: the note, system notes ignored" || bad "2b: $(get review <<< "$out")"
[ "$(get ci <<< "$out")" = "pass 1 check run(s) green on ${HEAD_SHA:0:7}" ] && ok "2c ci row: a green pipeline" || bad "2c: $(get ci <<< "$out")"
[ "$(get base <<< "$out")" = "pass base is main" ] && ok "2d base row: target_branch" || bad "2d: $(get base <<< "$out")"
python3 -c 'import json,sys; d=json.loads(sys.stdin.read())["prs"][0]; sys.exit(d["state"] != "MERGED" or not d["url"].endswith("/merge_requests/3"))' <<< "$out" \
    && ok "2e the record: state MERGED, the MR's url" || bad "2e: $out"

# 3. merge_method = merge: a two-parent merge commit fails the pr row, which names the setting
mr 4 merged "\"$MC\"" "\"$SQ\"" main "\"$MERGED\""; notes 4 "cadence-review: SHIP · sonnet · code · 0 findings" "$BEFORE"
get pr <<< "$(rows 4)" | grep -q "^fail merge commit ${MC:0:7} has 2 parents — not a squash — a merge_method = merge project" \
    && ok "3 pr row: a merge-method MR fails, naming merge_method" || bad "3: $(get pr <<< "$(rows 4)")"

# 4. a pipeline that failed with no jobs never ran: unknown, not a red build; one with jobs is red
pipelines '[{"id": 8, "status": "failed", "source": "merge_request_event"}]'; echo '[]' > "$FAKE/jobs_8.json"
echo '[]' > "$FAKE/bridges_8.json"; echo '[]' > "$FAKE/statuses_$HEAD_SHA.json"
get ci <<< "$(rows 3)" | grep -q "^unknown pipeline 8 (merge_request_event) on ${HEAD_SHA:0:7} ended failed with no jobs" \
    && ok "4a ci row: failed with no jobs is unknown" || bad "4a: $(get ci <<< "$(rows 3)")"
echo '{"id": 8, "status": "failed", "yaml_errors": "jobs config should contain at least one visible job"}' > "$FAKE/pipeline_8.json"
[ "$(get ci <<< "$(rows 3)")" = "fail not green on ${HEAD_SHA:0:7}: pipeline 8 (merge_request_event)" ] && ok "4a' ci row: no jobs but yaml_errors (a broken .gitlab-ci.yml) is red" || bad "4a': $(get ci <<< "$(rows 3)")"
rm "$FAKE/pipeline_8.json"
echo '[{"id": 1, "status": "failed"}]' > "$FAKE/jobs_8.json"
[ "$(get ci <<< "$(rows 3)")" = "fail not green on ${HEAD_SHA:0:7}: pipeline 8 (merge_request_event)" ] && ok "4b ci row: failed with jobs is red" || bad "4b: $(get ci <<< "$(rows 3)")"

# 4k. TD-470: jobs that GitLab failed before any runner had them are no red build either. Each case: what the
# pipeline's jobs, trigger jobs and statuses hold, and whether the row reads unknown or red.
J() {  # id failure_reason started_at [more fields] → one failed job
    printf '{"id": %s, "name": "j%s", "status": "failed", "allow_failure": false, "failure_reason": "%s", "started_at": %s%s}' "$1" "$1" "$2" "$3" "${4:+, $4}"
}
RAN="\"$BEFORE\""; Q=$(J 1 ci_quota_exceeded null); DONE='{"id": 5, "name": "j5", "status": "success", "allow_failure": false, "started_at": '$RAN'}'
S8() { printf '{"id": %s, "name": "%s", "status": "failed", "allow_failure": false, "pipeline_id": %s}' "$1" "$2" "$3"; }
RED="fail not green on ${HEAD_SHA:0:7}: pipeline 8 (merge_request_event)"
never() { echo "unknown on ${HEAD_SHA:0:7} GitLab never started the failed jobs of pipeline 8 (merge_request_event), for want of $1 — the person's to fix; that is no evidence, not a red build"; }
NOJOBS="unknown pipeline 8 (merge_request_event) on ${HEAD_SHA:0:7} ended failed with no jobs — it never ran (runners, or the account's CI verification); that is no evidence, not a red build"
ci_row() {  # MR 3's ci row alone, as the gate makes it: the whole gate for each case would take a minute
    (cd "$R" && python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import check_cadence as C
assert C.load_forge(".") is None; r = C.row_ci(C.FORGE.pr(3), "."); print(r["status"], r["detail"])' "$S" 2>&1)
}
case8() {  # label want jobs [triggers] [statuses]
    echo "[$3]" > "$FAKE/jobs_8.json"; echo "[${4:-}]" > "$FAKE/bridges_8.json"; echo "[${5:-}]" > "$FAKE/statuses_$HEAD_SHA.json"
    local got; got=$(ci_row)
    [ "$got" = "$2" ] && ok "4k $1" || bad "4k $1: $got"
}
case8 "ci_quota_exceeded, never started: unknown, for want of compute minutes" "$(never "compute minutes")" "$Q"
for why in stuck_pending_no_matching_runners stuck_pending_with_matching_runners stuck_or_timeout_failure no_matching_runner; do
    case8 "$why, never started: unknown, for want of a runner" "$(never "a runner")" "$(J 1 $why null)"
done
case8 "both wants, beside a job that passed: both named" "$(never "compute minutes and a runner")" "$Q, $(J 2 no_matching_runner null), $DONE"
case8 "beside a job that failed on its script: red" "$RED" "$Q, $(J 2 script_failure "$RAN")"
case8 "another reason, never started: red" "$RED" "$(J 1 runner_system_failure null)"
case8 "ci_quota_exceeded on a job that was running: red" "$RED" "$(J 1 ci_quota_exceeded "$RAN")"
case8 "stuck_or_timeout_failure on a job that ran: red" "$RED" "$(J 1 stuck_or_timeout_failure "$RAN")"
case8 "an answer that does not say whether the job started: red" "$RED" "$(sed 's/, "started_at": null//' <<< "$Q")"
case8 "an answer that is no list of jobs: red, and the row says so" "$RED; pipeline 8 (merge_request_event): what failed on it could not be read (glab gave no list of jobs)" '{"message": "x"}'
case8 "a failed job that may fail does not change it" "$(never "compute minutes")" "$Q, $(J 2 script_failure "$RAN" | sed 's/"allow_failure": false/"allow_failure": true/')"
case8 "only a job that may fail failed: red, since something else failed the pipeline" "$RED" "$(sed 's/"allow_failure": false/"allow_failure": true/' <<< "$Q")"
case8 "a retried job's earlier failure is not judged" "$(never "compute minutes")" "$(J 2 script_failure "$RAN" '"retried": true'), $Q"
case8 "a retried job's latest try is: red" "$RED" "$(J 1 ci_quota_exceeded null '"retried": true'), $(J 2 script_failure "$RAN")"
many=$(for i in $(seq 1 100); do printf '%s, ' "$(J "$i" ci_quota_exceeded null)"; done)
case8 "a real failure on the second page: red" "$RED" "$many$(J 101 script_failure "$RAN")"
case8 "101 that never started: unknown" "$(never "compute minutes")" "$many$(J 101 ci_quota_exceeded null)"
for jobs in "$Q" ""; do
    with=$([ -n "$jobs" ] && echo "with jobs" || echo "with no jobs"); unread="; pipeline 8 (merge_request_event): what failed on it could not be read (glab: 403 Forbidden (HTTP 403))"
    same=$([ -n "$jobs" ] && never "compute minutes" || echo "$NOJOBS")
    case8 "a failed trigger job, $with: red" "$RED" "$jobs" "$(J 3 downstream_pipeline_creation_failed null)"
    case8 "a trigger job that passed or may fail, $with: no change" "$same" "$jobs" "$DONE, $(J 4 script_failure null | sed 's/"allow_failure": false/"allow_failure": true/')"
    case8 "a failed commit status on it, $with: red" "$RED" "$jobs" "" "$(S8 9 other/scan 8)"
    case8 "a failed commit status on another pipeline, $with: no change" "$same" "$jobs" "" "$(S8 9 other/scan 77)"
    for f in jobs_8 bridges_8 "statuses_$HEAD_SHA"; do
        echo 'glab: 403 Forbidden (HTTP 403)' > "$FAKE/$f.json.err"
        case8 "${f%%_*} unreadable, $with: red, and the row says so" "$RED$unread" "$jobs"
        rm "$FAKE/$f.json.err"
    done
done
case8 "its own jobs, listed again among the statuses, do not count against it" "$(never "compute minutes")" "$Q" "" "$(S8 1 j1 8)"
echo '[]' > "$FAKE/jobs_9.json"; echo '[]' > "$FAKE/bridges_9.json"
pipelines '[{"id": 8, "status": "failed", "source": "merge_request_event"}, {"id": 9, "status": "failed", "source": "push"}]'
case8 "beside a pipeline with no jobs: both named" "$(never "compute minutes" | sed 's/fix; /&pipeline 9 (push) ended failed with no jobs; /')" "$Q"
echo '[]' > "$FAKE/statuses_$HEAD_SHA.json"
pipelines '[{"id": 9, "status": "running", "source": "push"}]'
get ci <<< "$(rows 3)" | grep -q "^unknown still running on ${HEAD_SHA:0:7}: pipeline 9 (push)" && ok "4c ci row: a running pipeline" || bad "4c: $(get ci <<< "$(rows 3)")"
pipelines '[]'
[ "$(get ci <<< "$(rows 3)")" = "na no check runs on the head commit" ] && ok "4d ci row: no pipeline is na" || bad "4d: $(get ci <<< "$(rows 3)")"

# 4e–4i. TD-118: precheck's cadence/precheck status, in the shapes the probe project returned
# (a scratch gitlab.com project, 2026-10-15). Posted to a commit with no pipeline it opens one
# of source "external"; posted where a pipeline ran it joins that one, whose status follows it.
st() {  # status pipeline_id → the statuses answer, the probe's fields (author left out)
    echo "[{\"id\": 17187434199, \"sha\": \"$HEAD_SHA\", \"ref\": \"main\", \"status\": \"$1\", \"name\": \"cadence/precheck\",
      \"target_url\": null, \"description\": \"passed in 3s: ./run_tests.sh\", \"allow_failure\": false, \"coverage\": null, \"pipeline_id\": $2}]" > "$FAKE/statuses_$HEAD_SHA.json"
}
mr 6 opened '""' '""' main null; notes 6 "cadence-review: SHIP · sonnet · code · 0 findings" "$BEFORE"
printf 'precheck = "./run_tests.sh"\n' > "$R/docs/cadence.toml"
pipelines '[{"id": 2948924545, "status": "success", "source": "external"}]'; st success 2948924545
[ "$(get ci <<< "$(rows 6)")" = "pass 1 check run(s) green on ${HEAD_SHA:0:7}" ] && ok "4e ci row: a precheck status in its external pipeline is read as the status, once" || bad "4e: $(get ci <<< "$(rows 6)")"
pipelines '[{"id": 2945092541, "status": "success", "source": "push"}]'; echo '[]' > "$FAKE/jobs_2945092541.json"; echo '[]' > "$FAKE/bridges_2945092541.json"
[ "$(get ci <<< "$(rows 6)")" = "pass 2 check run(s) green on ${HEAD_SHA:0:7}" ] && ok "4f ci row: a precheck status that joined a push pipeline is found by name" || bad "4f: $(get ci <<< "$(rows 6)")"
pipelines '[{"id": 2945092541, "status": "failed", "source": "push"}]'; st failed 2945092541
get ci <<< "$(rows 6)" | grep -q "^fail not green on ${HEAD_SHA:0:7}: pipeline 2945092541 (push), cadence/precheck" && ok "4g ci row: a failed precheck is red, and so is the no-jobs pipeline it joined" || bad "4g: $(get ci <<< "$(rows 6)")"
rm "$FAKE/statuses_$HEAD_SHA.json"; echo '[]' > "$FAKE/statuses_$HEAD_SHA.json"
get ci <<< "$(rows 6)" | grep -q "^unknown precheck is set (docs/cadence.toml) and ${HEAD_SHA:0:7} carries no cadence/precheck status" && ok "4h ci row: no precheck status is unknown" || bad "4h: $(get ci <<< "$(rows 6)")"
rm "$R/docs/cadence.toml"
pipelines '[{"id": 2948924546, "status": "failed", "source": "external"}]'
echo "[{\"id\": 2, \"status\": \"failed\", \"name\": \"other/scan\", \"allow_failure\": false, \"pipeline_id\": 2948924546}]" > "$FAKE/statuses_$HEAD_SHA.json"
[ "$(get ci <<< "$(rows 6)")" = "fail not green on ${HEAD_SHA:0:7}: other/scan; ⚠ no \`precheck\` in docs/cadence.toml — the merge gate is a CI run that spends the shared Actions minutes; set it (cadence.md §4.12.11)" ] && ok "4h' ci row: another integration's status is read by its name, with no precheck set" || bad "4h': $(get ci <<< "$(rows 6)")"
echo '[]' > "$FAKE/statuses_$HEAD_SHA.json"
[ "$(get ci <<< "$(rows 6)")" = "fail not green on ${HEAD_SHA:0:7}: pipeline 2948924546 (external); ⚠ no \`precheck\` in docs/cadence.toml — the merge gate is a CI run that spends the shared Actions minutes; set it (cadence.md §4.12.11)" ] && ok "4h'' an external pipeline whose statuses did not come back is kept, never dropped" || bad "4h'': $(get ci <<< "$(rows 6)")"
echo '{"id": 1, "status": "failed", "name": "cadence/precheck"}' > "$FAKE/status_post.json"
(cd "$R" && python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import forge; forge.backend(".").set_status(sys.argv[2], False, "cadence/precheck", "x" * 300)' "$S" "$HEAD_SHA") 2>&1
python3 -c 'import json,sys; a=json.load(open(sys.argv[1])); assert "-X" in a and a[a.index("-X")+1]=="POST" and f"projects/grp%2Fsub%2Fthing/statuses/{sys.argv[2]}" in a and "state=failed" in a and "name=cadence/precheck" in a and ("description=" + "x"*254 + "\u2026") in a, a' "$FAKE/post.args" "$HEAD_SHA" \
    && ok "4i set_status: POST statuses/<sha>, state=failed (GitLab's word), name, the description cut to 255 with … (TD-227)" || bad "4i: $(cat "$FAKE/post.args" 2>&1)"

# 4i2. TD-303: the link on a status, and a comment on an MR and on a commit, each answering its URL
echo '{"id": 41, "body": "b"}' > "$FAKE/note_post_6.json"; echo '{"id": "d1", "notes": [{"id": 42}]}' > "$FAKE/discussion_$HEAD_SHA.json"
out=$(cd "$R" && python3 - "$S" "$HEAD_SHA" "$FAKE" <<'PY' 2>&1
import json, sys
sys.path.insert(0, sys.argv[1])
import forge
g, sha, base = forge.backend("."), sys.argv[2], "https://gitlab.example.com/grp/sub/thing/-/"
args = lambda f: json.load(open(f"{sys.argv[3]}/{f}"))
assert g.post_pr_comment(6, "@file\nb") == base + "merge_requests/6#note_41"
a = args("comment.args"); assert "projects/grp%2Fsub%2Fthing/merge_requests/6/notes" in a and "body=@file\nb" in a and "-f" in a, a
assert g.post_commit_comment(sha, "b") == f"{base}commit/{sha}#note_42"
g.set_status(sha, False, "cadence/precheck", "d", "https://x/1"); assert "target_url=https://x/1" in args("post.args")
g.set_status(sha, False, "cadence/precheck", "d"); assert not [x for x in args("post.args") if x.startswith("target_url")]
open(f"{sys.argv[3]}/note_post_6.json", "w").write("{}")
try:
    g.post_pr_comment(6, "b"); raise SystemExit("no error on an answer with no id")
except forge.ForgeUnreadable:
    print("OK")
PY
)
[ "$out" = OK ] && ok "4i2 a status's target_url, and an MR and a commit comment each giving its URL (TD-303)" || bad "4i2: $out"

# 4j. TD-118's Done when: precheck.py --pr on a GitLab MR records cadence/precheck, and the ci
# row passes on it. A `git` shim answers only the head fetch (origin is a GitLab URL nobody
# serves here; the commit is already local) and passes everything else to git.
REAL_SHA=$(git -C "$R" rev-parse HEAD); GB="$TMP/gitbin"; mkdir -p "$GB"
printf '#!/usr/bin/env bash\nfor a; do [ "$a" = fetch ] && exit 0; done\nexec %s "$@"\n' "$(command -v git)" > "$GB/git"; chmod +x "$GB/git"
HEAD_SHA=$REAL_SHA mr 7 opened '""' '""' main null; notes 7 "cadence-review: SHIP · sonnet · code · 0 findings" "$BEFORE"
printf 'precheck = "true"\n' > "$R/docs/cadence.toml"; rm -f "$FAKE/post.args"
echo "{\"id\": 3, \"sha\": \"$REAL_SHA\", \"status\": \"success\", \"name\": \"cadence/precheck\", \"pipeline_id\": 2948924547}" > "$FAKE/status_post.json"
out=$(cd "$R" && PATH="$GB:$PATH" python3 "$S/precheck.py" --pr 7 2>&1); rc=$?
[ $rc = 0 ] && grep -q "recorded cadence/precheck = success on ${REAL_SHA:0:7}" <<< "$out" && grep -q "state=success" "$FAKE/post.args" && grep -q "statuses/$REAL_SHA" "$FAKE/post.args" \
    && ok "4j precheck.py on a GitLab MR: runs, records cadence/precheck on the head, exit 0" || bad "4j rc=$rc: $out / $(cat "$FAKE/post.args" 2>&1)"
pipelines '[{"id": 2948924547, "status": "success", "source": "external"}]'
echo "[{\"id\": 3, \"status\": \"success\", \"name\": \"cadence/precheck\", \"allow_failure\": false, \"pipeline_id\": 2948924547}]" > "$FAKE/statuses_$REAL_SHA.json"
[ "$(get ci <<< "$(rows 7)")" = "pass 1 check run(s) green on ${REAL_SHA:0:7}" ] && ok "4j' the ci row passes on the status it recorded" || bad "4j': $(get ci <<< "$(rows 7)")"
rm "$R/docs/cadence.toml"

# 5. notes a fine-grained token cannot read (403) are "unreadable", never "no review"
echo 'glab: 403 Forbidden - insufficient_granular_scope (HTTP 403)' > "$FAKE/notes_3.json.err"
get review <<< "$(rows 3)" | grep -q "^unknown comments unreadable: glab: 403" && ok "5 review row: a 403 on notes is unknown" || bad "5: $(get review <<< "$(rows 3)")"
rm "$FAKE/notes_3.json.err"

# 6. an open MR retargeted at another branch: the base row's advice is glab's
mr 5 opened '""' '""' topic3 null; notes 5 "lgtm" "$BEFORE"
get base <<< "$(rows 5)" | grep -q "glab mr update 5 --target-branch main" && ok "6 base row: the retarget hint is glab's" || bad "6: $(get base <<< "$(rows 5)")"

# 7. --branch and --since: MRs by source branch; merged_at filtered to the window
echo "[$(cat "$FAKE/mr_3.json")]" > "$FAKE/mrlist.json"
out=$(cd "$R" && python3 "$S/check_cadence.py" --branch topic3 --json 2>&1)
python3 -c 'import json,sys; sys.exit(json.loads(sys.stdin.read())["prs"][0]["pr"] != 3)' <<< "$out" && grep -q 'source_branch=topic3' "$GLAB_LOG" \
    && ok "7a --branch: the MR whose source branch it is" || bad "7a: $out"
python3 - "$FAKE/mrlist.json" "$(ts '30 days ago')" <<'PY'
import json, sys
m = json.load(open(sys.argv[1]))[0]
old = dict(m, iid=2, merged_at=sys.argv[2])     # updated in the window, merged before it
json.dump([m, old], open(sys.argv[1], "w"))
PY
out=$(cd "$R" && python3 "$S/check_cadence.py" --since 7d --json 2>&1)
python3 -c 'import json,sys; d=json.loads(sys.stdin.read()); sys.exit([r["pr"] for r in d["prs"]] != [3])' <<< "$out" \
    && ok "7b --since: an MR merged before the window is left out" || bad "7b: $out"
out=$(cd "$R" && python3 "$S/check_cadence.py" --since "$(date -u -d '7 days ago' +%F)" --json 2>&1)
python3 -c 'import json,sys; d=json.loads(sys.stdin.read()); sys.exit([r["pr"] for r in d["prs"]] != [3])' <<< "$out" \
    && ok "7c --since a bare date: compared as UTC, no traceback" || bad "7c: $out"
# glab's --paginate output joined back to back ([..][..]) still reads as one list
python3 -c 'import json,sys; m=json.load(open(sys.argv[1])); open(sys.argv[1],"w").write(json.dumps(m[:1]) + json.dumps(m[1:]))' "$FAKE/mrlist.json"
out=$(cd "$R" && python3 "$S/check_cadence.py" --since 7d --json 2>&1)
python3 -c 'import json,sys; d=json.loads(sys.stdin.read()); sys.exit([r["pr"] for r in d["prs"]] != [3])' <<< "$out" \
    && ok "7d --paginate pages back to back read as one list" || bad "7d: $out"

# 8. the nudge: the open-MR line names !N and a trusted review; the settings line
cat > "$FAKE/mrlist.json" <<J
[{"iid": 11, "title": "stale one", "state": "opened", "created_at": "$OLD", "draft": false, "user_notes_count": 1},
 {"iid": 12, "title": "fresh", "state": "opened", "created_at": "$AFTER", "draft": false, "user_notes_count": 0}]
J
notes 11 "cadence-review: FIXED · sonnet · code · 1 findings" "$BEFORE"
echo '[{"username": "rev", "access_level": 30}]' > "$FAKE/members.json"
nudge() { python3 - "$S" "$R" "$1" <<'PY'
import sys, pathlib, time
sys.path.insert(0, sys.argv[1]); import nudge_user_attention as N
root = pathlib.Path(sys.argv[2])
if sys.argv[3] == "prs":
    print("\n".join(N.open_pr_lines(root, time.monotonic() + 30)) or "NONE")
else:
    print(N.settings_line(root, {"t": 0.0, "hit": False}))
PY
}
out=$(nudge prs)
grep -q "^  • !11 stale one (5d open, reviewed FIXED — unmerged)$" <<< "$out" && ! grep -q '!12' <<< "$out" \
    && ok "8a open-MR line: !N, the trusted review marked" || bad "8a: $out"
echo '[{"username": "rev", "access_level": 20}]' > "$FAKE/members.json"
grep -q "^  • !11 stale one (5d open)$" <<< "$(nudge prs)" && ok "8b a Reporter's review line is not trusted" || bad "8b: $(nudge prs)"
# TD-546: a draft MR is named from 14 days and marked; a younger one is not
ago() { date -u -d "$1 days ago" +%Y-%m-%dT%H:%M:%SZ; }
cat > "$FAKE/mrlist.json" <<J
[{"iid": 13, "title": "forgotten", "state": "opened", "created_at": "$(ago 14)", "draft": true, "user_notes_count": 0},
 {"iid": 14, "title": "in work", "state": "opened", "created_at": "$(ago 13)", "draft": true, "user_notes_count": 0},
 {"iid": 15, "title": "ordinary", "state": "opened", "created_at": "$(ago 2)", "draft": false, "user_notes_count": 0}]
J
out=$(nudge prs)
grep -q "^  • !13 forgotten (14d open, draft)$" <<< "$out" && ! grep -q '!14' <<< "$out" && grep -q "^  • !15 ordinary (2d open)$" <<< "$out" \
    && ok "8b2 a draft MR: named and marked from 14 days, not at 13; an ordinary one from pr-stale-days" || bad "8b2: $out"
want_tpl='%{title} (%{local_reference})\n\n%{all_commits}'
proj() { printf '{"path_with_namespace": "grp/sub/thing", "default_branch": "main", "merge_method": "%s", "squash_option": "%s", "remove_source_branch_after_merge": %s, "squash_commit_template": %s}\n' "$@" > "$FAKE/project.json"; }
proj ff always true "\"$want_tpl\""
[ "$(nudge settings)" = None ] && ok "8c settings line: the cadence's settings, no line" || bad "8c: $(nudge settings)"
proj merge default_off true null
out=$(nudge settings)
grep -q "merge_method merge, squash_option default_off, squash_commit_template unset" <<< "$out" && ok "8d settings line: a new project's defaults named" || bad "8d: $out"
grep -q 'projects/grp%2Fsub%2Fthing' "$GLAB_LOG" && grep -q -- '--hostname gitlab.example.com' "$GLAB_LOG" \
    && ok "8e the project is named outright on its host" || bad "8e: $(tail -3 "$GLAB_LOG")"
rebase() { python3 - "$FAKE/project.json" "$1" <<'PY'
import json, sys
d = json.load(open(sys.argv[1])); d["automatic_rebase_enabled"] = sys.argv[2] == "on"; json.dump(d, open(sys.argv[1], "w"))
PY
}
proj ff always true "\"$want_tpl\""; rebase off
out=$(nudge settings)
grep -q "§4: automatic_rebase_enabled off — " <<< "$out" && ok "8f settings line: the automatic rebase off is named (TD-469)" || bad "8f: $out"
rebase on
[ "$(nudge settings)" = None ] && ok "8g …on, no line" || bad "8g: $(nudge settings)"
proj merge always true "\"$want_tpl\""
out=$(nudge settings)
grep -q "§4: merge_method merge — " <<< "$out" && ok "8h …not shown, the others are still named, and it is not" || bad "8h: $out"

# 9. forge.py check
rm "$FAKE/authed"
out=$(cd "$R" && python3 "$S/forge.py" check 2>&1); rc=$?
[ "$rc" = 2 ] && grep -q "glab is not authenticated" <<< "$out" && grep -q 'auth status --hostname gitlab.example.com' "$GLAB_LOG" \
    && ok "9d check: glab unauthenticated on the origin's host" || bad "9d rc=$rc: $out"
touch "$FAKE/authed"

# 10. adopt_repo_settings.sh: check, apply (the template sent intact), and from origin. Its scanning table
#     (TD-372; tests/test_adopt_scanning.sh covers it) finds nothing to change here.
echo '{"data": {"project": {"securityScanners": {"available": []}}}}' > "$FAKE/graphql.json"
echo '{"valid": true, "errors": [], "jobs": [{"name": "secret_detection"}]}' > "$FAKE/lint.json"
proj merge default_off false null
out=$(cd "$R" && bash "$S/adopt_repo_settings.sh" --check 2>&1); rc=$?
[ "$rc" = 1 ] && grep -q "repo from this checkout's origin: gitlab.example.com/grp/sub/thing" <<< "$out" \
    && grep -q "DRIFT  squash_commit_template *unset" <<< "$out" && grep -q "DRIFT  merge_method *merge" <<< "$out" \
    && ok "10a --check from origin: GitLab's four settings, drift named" || bad "10a rc=$rc: $out"
out=$(cd "$R" && bash "$S/adopt_repo_settings.sh" --apply --yes 2>&1); rc=$?
python3 - "$FAKE/put.args" <<'PY' && ok "10b --apply: one PUT, booleans typed, the template's newlines intact" || bad "10b: $(cat "$FAKE/put.args")"
import json, sys
a = json.load(open(sys.argv[1]))
pairs = [a[i + 1] for i, x in enumerate(a) if x in ("-f", "-F")]
want = ["merge_method=ff", "squash_option=always", "remove_source_branch_after_merge=true",
        "squash_commit_template=%{title} (%{local_reference})\n\n%{all_commits}"]
sys.exit(not (pairs == want and a[a.index("-F") + 1] == "remove_source_branch_after_merge=true"))
PY
out=$(bash "$S/adopt_repo_settings.sh" --check --no-auto-delete gitlab.example.com/grp/sub/thing 2>&1)
! grep -q remove_source_branch <<< "$out" && ok "10c --no-auto-delete leaves the delete-source default out" || bad "10c: $out"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); d.pop("merge_method"); json.dump(d, open(sys.argv[1],"w"))' "$FAKE/project.json"
out=$(bash "$S/adopt_repo_settings.sh" --check gitlab.example.com/grp/sub/thing 2>&1); rc=$?
[ "$rc" = 2 ] && grep -q "merge_method as null" <<< "$out" && ok "10d a setting the token cannot see: cannot verify" || bad "10d rc=$rc: $out"

printf 'a notice about glab\nglab: 500 Internal (HTTP 500)\n' > "$FAKE/project.json.err"
out=$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import forge as F; g = F.GitLab(slug="gitlab.example.com/grp/sub/thing"); print(g._call_json(g.project)[2])' "$S"); rm "$FAKE/project.json.err"
[ "$out" = "glab: 500 Internal (HTTP 500)" ] && ok "10e the remote tier's error is glab's own line, not the notice before it (TD-372)" || bad "10e: $out"

# 11. forge = "gitlab" on a host not named gitlab.*: the CLI's slug path agrees with origin
proj ff always true "\"$want_tpl\""
git -C "$R" remote set-url origin https://code.corp.example/grp/sub/thing.git
out=$(cd "$R" && CADENCE_FORGE=gitlab bash "$S/adopt_repo_settings.sh" --check 2>&1); rc=$?
[ "$rc" = 0 ] && grep -q "repo from this checkout's origin: code.corp.example/grp/sub/thing" <<< "$out" \
    && grep -q -- '--hostname code.corp.example' "$GLAB_LOG" && ok "11 forge=gitlab, any host: adopt_repo_settings.sh reads GitLab" || bad "11 rc=$rc: $out"

# --- 12) the event checks' reads and the gate sweep's MRs (TD-228), in the shapes gitlab-org/gitlab-test gave
#     (glab 1.123.0, 2026-11-05): 404 for a project/MR/commit/file not there, 400 for a ref merge_base cannot resolve
A=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; Bs=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
echo '{"visibility":"internal","default_branch":"trunk","id":7}' > "$FAKE/project.json"
echo '{"iid":5,"state":"merged"}' > "$FAKE/mr_5.json"; echo '{"iid":6,"state":"locked"}' > "$FAKE/mr_6.json"
echo '{"iid":7,"state":"closed"}' > "$FAKE/mr_7.json"
echo "{\"id\":\"$A\"}" > "$FAKE/commit_trunk.json"; echo "{\"id\":\"$Bs\"}" > "$FAKE/commit_release%2F1.0.json"
echo '[{"type":"blob","path":"docs/sub/a.md"}]' > "$FAKE/tree_path=docs-sub&ref=$A&per_page=1.json"
printf 'version "v2.4"\n' > "$FAKE/file_docs%2Fv.txt"
echo "{\"id\":\"$Bs\"}" > "$FAKE/merge_base_bbbbbbb_$A.json"            # bbbbbbb is an ancestor of A
echo "{\"id\":\"$Bs\"}" > "$FAKE/merge_base_ccccccc_$A.json"            # ccccccc is not: the base is another commit
echo 'glab: Could not find ref: ddddddd (HTTP 400)' > "$FAKE/merge_base_ddddddd_$A.json.err"
echo '[{"iid":11,"source_branch":"lifts/x","description":"- lift: TD-3","author":{"username":"me"},"source_project_id":7,"target_project_id":7},{"iid":14,"source_branch":"theirs","description":null,"author":{"username":"them"},"source_project_id":8,"target_project_id":7}]' > "$FAKE/mrlist.json"
echo '[{"old_path":"a.txt","new_path":"a.txt","diff":"@@ -1 +1 @@\n-a\n+b"},{"old_path":"docs/ledger/TD-003.md","new_path":"docs/ledger/TD-003.md","diff":"@@ -1 +1 @@\n-x\n+- 2026-01-01: gate lifted: until 2026-01-01 — by h; date reached\n"}]' > "$FAKE/diffs_11.json"
echo '[]' > "$FAKE/diffs_14.json"
echo '[{"old_path":"big.md","new_path":"big.md","diff":"","too_large":true,"collapsed":true}]' > "$FAKE/diffs_13.json"
echo '{"iid":12,"web_url":"https://gitlab.example/grp/thing/-/merge_requests/12"}' > "$FAKE/mr_create.json"
: > "$GLAB_LOG"
out=$(cd "$S" && python3 - <<'PY' 2>&1
import forge as F
g = F.GitLab(slug="gitlab.example/grp/thing"); s = "gitlab.example/grp/thing"
def err(f, *a):
    try:
        return f"ok {f(*a)!r}"
    except F.ForgeUnreadable as e:
        return f"error {e}"
print("info", g.repo_info(s))
print("pr", g.pr_state_of(s, 5), g.pr_state_of(s, 6), g.pr_state_of(s, 7), err(g.pr_state_of, s, 8))
print("ref", g.ref_sha(s, "trunk"), g.ref_sha(s, "later"), g.ref_sha(s, "release/1.0"))
print("file", repr(g.file_at(s, "docs/v.txt", "a" * 40)), g.file_at(s, "docs/none.txt", "a" * 40))
print("dir", err(g.file_at, s, "docs/sub", "a" * 40))
print("inc", g.includes(s, "a" * 40, "bbbbbbb"), g.includes(s, "a" * 40, "ccccccc"), g.includes(s, "a" * 40, "ddddddd"),
      err(g.includes, s, "a" * 40, "main"))
print("open", g.open_prs_files())
import re
d = g.pr_diff(11)
print("diff", bool(re.search(r"^\+- 2026-01-01: gate lifted: until 2026-01-01 ", d, re.M)) and "\n+b\n--- a/docs/ledger/TD-003.md\n+++ b/" in d)
print("cut", err(g.pr_diff, 13))
print("create", g.create_pr("sweep/x", "trunk", "a title", "a body"))
PY
)
has() { grep -qF -- "$1" <<< "$out"; }
has "info {'visibility': 'internal', 'default_branch': 'trunk'}" \
  && ok "12a repo_info: visibility and default branch (a 404 is an error: the MR case below)" || bad "12a: $out"
has "pr merged open closed error gitlab.example/grp/thing!8: not found" \
  && ok "12b pr_state_of: merged, locked as open, closed; an MR not found is an error" || bad "12b: $out"
has "ref $A None $Bs" && has "file 'version \"v2.4\"\\n' None" && has "dir error gitlab.example/grp/thing: docs/sub at aaaaaaaaaaaa is a directory" \
  && grep -q "repository/commits/release%2F1.0$" "$GLAB_LOG" && grep -q "files/docs%2Fv.txt/raw?ref=$A$" "$GLAB_LOG" \
  && ok "12c ref_sha (a slash ref encoded) and file_at (at the sha asked): not there yet is None; a directory is an error" || bad "12c: $out"
has "inc True False None error gitlab.example/grp/thing: 'main' is not a commit sha" && ok "12d includes: merge_base equal to the commit is an ancestor; a ref it cannot resolve (400) is None" || bad "12d: $out"
has "open [{'number': 11, 'head': 'lifts/x', 'files': ['a.txt', 'docs/ledger/TD-003.md'], 'files_cut': None, 'body': '- lift: TD-3', 'author': 'me', 'cross_repo': False}, {'number': 14, 'head': 'theirs', 'files': [], 'files_cut': None, 'body': None, 'author': 'them', 'cross_repo': True}]" && has "diff True" && has "cut error !13: GitLab left out the diff of big.md" \
  && ok "12e open_prs_files and pr_diff: the sweep finds each open MR's body, author and whether it is a fork's, and its logged lift; a left-out diff is an error" || bad "12e: $out"
has "create https://gitlab.example/grp/thing/-/merge_requests/12" \
  && grep -q -- '-X POST -f source_branch=sweep/x -f target_branch=trunk -f title=a title -f description=a body' "$GLAB_LOG" \
  && ok "12f create_pr: POST merge_requests with source, target, title, description; its web_url" || bad "12f: $out | $(grep POST "$GLAB_LOG")"

# 12g) TD-467: what a merge that is no squash is told names the settings script as the repo can run it
hint() { (cd "$S" && env "$@" python3 -c 'import forge as F; print(F.GitLab(slug="gitlab.example/grp/thing").not_squash_hint)' 2>&1); }
grep -qF "squash_option always (scripts/adopt_repo_settings.sh)" <<< "$(hint -u CADENCE_REPO_ROOT)" \
  && grep -qF "squash_option always (agent-cadence run adopt_repo_settings.sh)" <<< "$(hint CADENCE_REPO_ROOT="$TMP")" \
  && ok "12g the hint names the script in both forms" || bad "12g: $(hint -u CADENCE_REPO_ROOT) | $(hint CADENCE_REPO_ROOT="$TMP")"

# --- 13) TD-224: how many commits an MR carried, from its commits list (paginated); a record that has the
#     count is not asked again; an MR the forge cannot read is ForgeUnreadable, which check_cadence takes as None
echo '[{"id":"a"},{"id":"b"}]' > "$FAKE/mrcommits_21.json"; echo '[{"id":"a"}]' > "$FAKE/mrcommits_22.json"
echo 'glab: 404 Not Found (HTTP 404)' > "$FAKE/mrcommits_23.json.err"
: > "$GLAB_LOG"
out=$(cd "$S" && python3 - <<'PY' 2>&1
import forge as F
g = F.GitLab(slug="gitlab.example/grp/thing")
try:
    g.pr_commits({"number": 23}); gone = "no error"
except F.ForgeUnreadable:
    gone = "unreadable"
print(g.pr_commits({"number": 21}), g.pr_commits({"number": 22}), g.pr_commits({"number": 24, "commits": 3}),
      g.pr_commits({}), gone)
PY
)
[ "$out" = "2 1 3 None unreadable" ] && grep -q "merge_requests/21/commits?per_page=100 --paginate" "$GLAB_LOG" \
  && ! grep -q "merge_requests/24/commits" "$GLAB_LOG" \
  && ok "13 pr_commits: an MR's commits counted from its paginated list; a known count is not asked again" || bad "13: $out | $(cat "$GLAB_LOG")"

# --- 14) TD-424: the merged MR that holds a commit (the shape read from gitlab-org/gitlab-test, 2026-12-26)
H1=$(printf '1%.0s' {1..40}); H2=$(printf '2%.0s' {1..40}); H3=$(printf '3%.0s' {1..40}); H4=$(printf '4%.0s' {1..40}); H5=$(printf '5%.0s' {1..40})
m1() { echo "[{\"iid\": 31, \"state\": \"$1\", \"target_branch\": \"$2\", \"sha\": \"$H1\", \"merged_at\": null}]"; }
m1 merged main > "$FAKE/commitmrs_$H1.json"; m1 merged main > "$FAKE/commitmrs_$H2.json"; m1 opened main > "$FAKE/commitmrs_$H3.json"
echo "{\"id\": \"$H2\"}" > "$FAKE/merge_base_${H2}_$H1.json"
echo 'glab: 401 Unauthorized (HTTP 401)' > "$FAKE/commitmrs_$H5.json.err"
got=""; for h in $H1 $H2 $H3 $H4 $H5; do got+="$(cd "$R" && CADENCE_FORGE=gitlab python3 "$S/forge.py" merged-pr "$h" --into main 2>&1); rc=$?|"; done
[ "$got" = "!31, merged into main; rc=0|!31, merged into main; rc=0|no pull request merged into main holds its last commit (!31 is open); rc=1|the forge does not know its last commit; rc=1|the forge could not be asked: glab: 401 Unauthorized (HTTP 401); rc=2|" ] \
  && ok "14 merged-pr: an MR's head and an ancestor of it landed; an open MR, an unknown commit and a refusal did not" || bad "14: $got"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
