#!/usr/bin/env bash
# post-merge (TD-058): on a host without coreutils `timeout` the hook used to do nothing on
# every pull — `timeout 20 … 2>/dev/null` failed with "command not found", hidden. It must
# run the reaper unbounded there instead, and still exit 0.
#
# Offline: a fixture repo with the hook and a stub reaper; the no-`timeout` case runs under
# a minimal PATH of symlinked tools. The bound (TD-304) is read off a `timeout` shim's argument, and
# the kill line is exercised at 1 s.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
unset CLAUDE_CONFIG_DIR CODEX_HOME GEMINI_CLI_HOME GROK_HOME CLAUDECODE  # a session on a second login has one of the first four set, and the real sessions there would be read; CLAUDECODE says "in a session" (TD-493)
unset CADENCE_POST_MERGE_TIMEOUT
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" AGENT_CADENCE_REG_DIR="$TMP/reg" XDG_CONFIG_HOME="$TMP/xdg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

R="$TMP/repo"; git init -q -b main "$R"; mkdir -p "$R/scripts/git-hooks"
cp "$DC/files/scripts/git-hooks/post-merge" "$R/scripts/git-hooks/"
printf '#!/usr/bin/env bash\necho "reaper ran: $*"\n' > "$R/scripts/reap_worktrees.sh"
chmod +x "$R/scripts/git-hooks/post-merge" "$R/scripts/reap_worktrees.sh"

out=$(cd "$R" && scripts/git-hooks/post-merge 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q "reaper ran: --quiet" <<< "$out" && ok "with timeout: the reaper runs, exit 0" || bad "with timeout (rc=$rc): $out"

MIN="$TMP/min"; mkdir -p "$MIN"
for t in bash env git dirname; do p=$(command -v "$t") && ln -sf "$p" "$MIN/$t"; done
[ ! -e "$MIN/timeout" ] || bad "fixture: timeout leaked into the minimal PATH"
out=$(cd "$R" && PATH="$MIN" scripts/git-hooks/post-merge 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q "reaper ran: --quiet --limit 20" <<< "$out" && ok "no timeout on the host: the reaper still runs (was: nothing, silently), exit 0" || bad "no timeout (rc=$rc): $out"

# TD-304: the bound is 20 s unless CADENCE_POST_MERGE_TIMEOUT is a whole number of seconds, 1 or more
SHIM="$TMP/shim"; mkdir -p "$SHIM"
printf '#!/usr/bin/env bash\necho "bound $1"\nshift; exec "$@"\n' > "$SHIM/timeout"; chmod +x "$SHIM/timeout"
out=$(cd "$R" && PATH="$SHIM:$PATH" scripts/git-hooks/post-merge 2>&1)
[ "$out" = "bound 20"$'\n'"reaper ran: --quiet --limit 20" ] && ok "the default bound is 20 s" || bad "default bound: $out"
out=$(cd "$R" && CADENCE_POST_MERGE_TIMEOUT=600 PATH="$SHIM:$PATH" scripts/git-hooks/post-merge 2>&1)
[ "$out" = "bound 600"$'\n'"reaper ran: --quiet --limit 600" ] && ok "CADENCE_POST_MERGE_TIMEOUT is the bound" || bad "env bound: $out"
for v in "" 0 -5 1.5 junk; do
    out=$(cd "$R" && CADENCE_POST_MERGE_TIMEOUT="$v" PATH="$SHIM:$PATH" scripts/git-hooks/post-merge 2>&1)
    [ "$out" = "bound 20"$'\n'"reaper ran: --quiet --limit 20" ] && ok "CADENCE_POST_MERGE_TIMEOUT='$v': the default bound" || bad "bound '$v': $out"
done
printf '#!/usr/bin/env bash\nsleep 60\necho "reaper ran: $*"\n' > "$R/scripts/reap_worktrees.sh"
out=$(cd "$R" && CADENCE_POST_MERGE_TIMEOUT=1 scripts/git-hooks/post-merge 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q "stopped after 1 s" <<< "$out" && ! grep -q "reaper ran" <<< "$out" \
    && ok "a reaper past the bound is stopped, the message names the bound, exit 0" || bad "past the bound (rc=$rc): $out"
# TD-362: the line says it was a report, that nothing was removed, and the command — as the report names
# it, never the path this hook ran, which in a pinned repo is in the launcher's cache
says() { grep -q "nothing was removed" <<< "$1" && grep -q "run: $2\$" <<< "$1" && ! grep -qF "$R" <<< "$1"; }
says "$out" "scripts/reap_worktrees.sh" && ok "the stop line: a report, nothing removed, run scripts/reap_worktrees.sh" || bad "stop line: $out"
out=$(cd "$R" && CADENCE_REPO_ROOT="$R" CADENCE_POST_MERGE_TIMEOUT=1 scripts/git-hooks/post-merge 2>&1)
says "$out" "agent-cadence run reap_worktrees.sh" && ok "the stop line in a pinned repo: agent-cadence run reap_worktrees.sh, no path" || bad "pinned stop line: $out"
out=$(cd "$R" && CADENCE_REPO_ROOT=$' \t' CADENCE_POST_MERGE_TIMEOUT=1 scripts/git-hooks/post-merge 2>&1)
says "$out" "scripts/reap_worktrees.sh" && ok "the stop line with a blank CADENCE_REPO_ROOT: scripts/reap_worktrees.sh (TD-476)" || bad "blank stop line: $out"

echo; echo "$PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
