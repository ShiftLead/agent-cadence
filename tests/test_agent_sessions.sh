#!/usr/bin/env bash
# TD-100: the session adapter (files/scripts/agent_sessions.py). Every safety net that asks
# about sessions — the anchor guard, the reaper's idle gate, the session index, the sweep
# row — gets "cannot see <tool>" when a tool the repo lists (the `agents` setting) cannot be
# looked at, never "nobody here". Offline: HOME is a temp dir; no real registry is read.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
unset CLAUDE_CONFIG_DIR CODEX_HOME GEMINI_CLI_HOME GROK_HOME CLAUDECODE  # a session on a second login has one of the first four set, and the real sessions there would be read; CLAUDECODE says "in a session" (TD-493)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$DC/files/scripts"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset CADENCE_AGENTS CODEX_HOME GROK_HOME
mkdir -p "$HOME" "$AGENT_CADENCE_REG_DIR"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

R="$TMP/repo"; git init -q -b main "$R"; git -C "$R" commit -q --allow-empty -m init
hook() { (cd "$R" && echo '{"session_id":"me","cwd":"'"$R"'"}' | python3 "$S/check_anchor.py" --hook 2>&1); }
# /proc is the machine's: a real session elsewhere is in live() too, so only this run's directories count
seen() { (cd "$R" && PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; s = A.live(); print(len([i for i in s.items if i["cwd"].startswith(sys.argv[1])]), "|", "; ".join(s.blind))' "$TMP" 2>&1); }

# --- 1) no Claude state at all: the processes answer, so nobody here is an answer (TD-493)
out=$(hook)
[ -z "$out" ] && ok "anchor guard, no registry: silent, since the processes answered" || bad "no registry: '$out'"
out=$(cd "$R" && python3 "$S/check_anchor.py" 2>&1)
grep -q "this session is the anchor" <<< "$out" && ok "standalone, no registry: this session is the anchor" || bad "standalone: '$out'"
# ... but a listed tool with no backend is never "you are the anchor"
out=$(cd "$R" && CADENCE_AGENTS="claude, othertool" python3 "$S/check_anchor.py" 2>&1)
grep -q "cannot see othertool sessions" <<< "$out" && ! grep -q "this session is the anchor" <<< "$out" \
    && ok "standalone, a tool it cannot see: no 'you are the anchor'" || bad "standalone, unseen: '$out'"

# --- 2) an empty registry is a real answer: nobody else here, and the hook stays silent
mkdir -p "$HOME/.claude/sessions"
out=$(hook)
[ -z "$out" ] && ok "an empty registry: the hook is silent (seen, nobody here)" || bad "empty registry: '$out'"
[ "$(seen)" = "0 | " ] && ok "live(): empty and not blind" || bad "live empty: $(seen)"

# --- 3) a tool with no backend, listed in agents: blind, by name — env and the repo's file
out=$(cd "$R" && echo '{"session_id":"me","cwd":"'"$R"'"}' | CADENCE_AGENTS="claude, othertool" python3 "$S/check_anchor.py" --hook 2>&1)
grep -q "cannot see othertool sessions: no backend for othertool" <<< "$out" \
    && ok "agents names a tool with no backend: the guard names it" || bad "unknown tool: '$out'"
mkdir -p "$R/docs"; printf 'agents = "claude,othertool"\n' > "$R/docs/cadence.toml"
grep -q "othertool sessions: no backend" <<< "$(seen)" && ok "agents read from docs/cadence.toml" || bad "repo file: $(seen)"
rm "$R/docs/cadence.toml"

# --- 3b) an unreadable settings file is blind, not a quiet fallback to claude alone
printf 'agents = "claude, othertool\n' > "$R/docs/cadence.toml"
grep -q "the agents setting could not be read" <<< "$(seen)" && ok "a malformed docs/cadence.toml: named as blind" || bad "bad toml: $(seen)"
rm "$R/docs/cadence.toml"
# --- 3c) a partial sync (no agent_sessions.py beside the guard): one line, no traceback
P="$TMP/partial"; mkdir -p "$P"; cp "$S/check_anchor.py" "$P/"
out=$(cd "$R" && echo '{}' | python3 "$P/check_anchor.py" --hook 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q "agent_sessions.py is missing" <<< "$out" && ! grep -q Traceback <<< "$out" \
    && ok "agent_sessions.py missing: one line, exit 0" || bad "partial: rc=$rc '$out'"

# --- 4) a tool not listed and absent is not required: no Claude state, agents = othertool only
rm -rf "$HOME/.claude"
out=$(cd "$R" && CADENCE_AGENTS=othertool PYTHONPATH="$S" python3 -c 'import agent_sessions as A; print("; ".join(A.live().blind))')
grep -q "othertool" <<< "$out" && ! grep -q "claude" <<< "$out" \
    && ok "claude unlisted and absent: not blind for claude, still blind for the listed tool" || bad "unlisted: '$out'"

# --- 5) an unreadable registry is blind, not empty (the reaper's old listdir lesson)
mkdir -p "$HOME/.claude/sessions"; echo '{"sessionId":"x","pid":1,"cwd":"/"}' > "$HOME/.claude/sessions/1.json"
chmod 000 "$HOME/.claude/sessions"
if [ -r "$HOME/.claude/sessions" ]; then
    ok "unreadable registry: skipped (running as root, chmod does not bite)"
else
    grep -q "unreadable" <<< "$(seen)" && ok "unreadable registry: blind, not empty" || bad "unreadable: $(seen)"
fi
chmod 755 "$HOME/.claude/sessions"; rm -rf "$HOME/.claude"

# --- 6) the session index says the same: a listed tool it cannot see is named, not skipped
mkdir -p "$HOME/.claude/projects"
out=$(cd "$R" && CADENCE_AGENTS="claude, othertool" python3 "$S/list_sessions.py" --repo "$R" 2>&1)
grep -q "cannot see othertool transcripts: no backend" <<< "$out" \
    && ok "list_sessions: a blind tool named" || bad "list_sessions: '$out'"

# --- 7) the reaper: a listed tool it cannot see reaps nothing, even a landed worktree
mkdir -p "$HOME/.claude/sessions"
W="$TMP/rr"; git init -q --bare -b main "$W.git"; git clone -q "$W.git" "$W" 2>/dev/null
( cd "$W" && git checkout -q -b main 2>/dev/null; mkdir -p scripts
  cp "$S/check_anchor.py" "$S/agent_sessions.py" "$S/session_homes.py" "$S/cadence_config.py" "$S/reap_worktrees.sh" scripts/
  echo b > b.txt; git add .; git commit -qm b; git push -q -u origin main
  git worktree add -q -b wt .claude/worktrees/wt origin/main
  ( cd .claude/worktrees/wt && echo w >> b.txt && git commit -qam w )
  git merge -q --squash wt >/dev/null && git commit -qm "wt (#1)" && git push -q origin main && git fetch -q origin )
out=$(cd "$W" && CADENCE_AGENTS="claude, othertool" scripts/reap_worktrees.sh --reap 2>&1)
grep -q "warn: cannot see othertool sessions: no backend for othertool.* not reaping anything" <<< "$out" && [ -d "$W/.claude/worktrees/wt" ] \
    && ok "the reaper with an unseen tool: warns, reaps nothing" || bad "reaper unseen: $out"
out=$(cd "$W" && scripts/reap_worktrees.sh --reap 2>&1)
[ ! -d "$W/.claude/worktrees/wt" ] && ok "the same worktree with every listed tool seen: reaped" || bad "reaper seen: $out"
rm -rf "$HOME/.claude"

# --- 8) resume advice comes from the backend
[ "$(PYTHONPATH="$S" python3 -c 'import agent_sessions as A; print(A.resume_hint("abc"))')" = "claude --resume abc" ] \
    && ok "resume_hint: claude's" || bad "resume_hint"

# --- 8b) a second login's own folder (CLAUDE_CONFIG_DIR): ~/.claude-* and the variable's own are read beside ~/.claude
CH="$TMP/clauderepo"; mkdir -p "$CH"; ALT="$HOME/.claude-alt"; ELSE="$TMP/elsewhere"
MD=$(PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; print(A.munge(sys.argv[1]))' "$CH")
csession() { mkdir -p "$1"; printf '{"type":"user","timestamp":"%s","cwd":"%s","message":{"role":"user","content":"%s"}}\n' "$(date -u +%FT%TZ)" "$CH" "$3" > "$1/$2.jsonl"; }
cq() { (cd "$CH" && PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A
h = A.history_dirs(sys.argv[1]); print(A.ever_ran(sys.argv[1]), [(str(d).split("/projects/")[0], w) for _, d, w in h.items], h.blind)' "${1:-$CH}" 2>&1); }
mkdir -p "$HOME/.claude/projects" "$HOME/.claude/sessions" "$TMP/neverran"
[ "$(cq)" = "False [] []" ] && ok "8b no other home: never ran, not blind" || bad "8b: $(cq)"
csession "$ALT/projects/$MD" aaaa "from the second login"
csession "$ALT/projects/$MD--claude-worktrees-wx" bbbb "from its worktree"
[ "$(cq)" = "True [('$ALT', None), ('$ALT', 'wx')] []" ] && ok "8b' a ~/.claude-* home: its sessions are the repo's, worktrees too" || bad "8b': $(cq)"
[ "$(cq "$TMP/neverran")" = "False [] []" ] && ok "8b'' a repo no home holds a session of: never ran" || bad "8b'': $(cq "$TMP/neverran")"
out=$(python3 "$S/list_sessions.py" --repo "$CH" 2>&1)
grep -q "started: from the second login" <<< "$out" && grep -q "resume: *CLAUDE_CONFIG_DIR=$ALT claude --resume aaaa" <<< "$out" \
    && ok "8c list_sessions shows it, and resumes it in its own home" || bad "8c: $out"
csession "$HOME/.claude/projects/$MD" cccc "from the first login"
grep -q "resume: *claude --resume cccc" <<< "$(python3 "$S/list_sessions.py" --repo "$CH" 2>&1)" && ok "8c' one in ~/.claude is resumed as before" || bad "8c'"
grep -q "resume: *env -u CLAUDE_CONFIG_DIR claude --resume cccc" <<< "$(CLAUDE_CONFIG_DIR="$ALT" python3 "$S/list_sessions.py" --repo "$CH" 2>&1)" && ok "8c'' and from a shell on the second login, without its CLAUDE_CONFIG_DIR" || bad "8c''"
hint() { PYTHONPATH="$S" python3 -c 'import sys, pathlib, agent_sessions as A; print(A.resume_hint("u", "claude", pathlib.Path(sys.argv[1])))' "$1/projects/p/u.jsonl"; }
ln -s "$HOME/.claude" "$TMP/mainlink"
[ "$(hint "$TMP/a b")" = "CLAUDE_CONFIG_DIR='$TMP/a b' claude --resume u" ] && [ "$(hint "$TMP/mainlink")" = "claude --resume u" ] \
    && ok "8c3 a home with a space is quoted, and a link to ~/.claude is ~/.claude" || bad "8c3: $(hint "$TMP/a b") / $(hint "$TMP/mainlink")"
rm -rf "$HOME/.claude/projects/$MD"
# CLAUDE_CONFIG_DIR anywhere else is read by a session that runs in it; one that names a ~/.claude-* home, or a link to it, once
csession "$ELSE/projects/$MD" dddd "from elsewhere"
[ "$(CLAUDE_CONFIG_DIR="$ELSE" cq)" = "True [('$ELSE', None), ('$ALT', None), ('$ALT', 'wx')] []" ] && ok "8d \$CLAUDE_CONFIG_DIR is a home" || bad "8d: $(CLAUDE_CONFIG_DIR="$ELSE" cq)"
ln -s "$ALT" "$HOME/.claude-link"
[ "$(CLAUDE_CONFIG_DIR="$ALT" cq)" = "True [('$ALT', None), ('$ALT', 'wx')] []" ] && ok "8d' a home named twice is read once" || bad "8d': $(CLAUDE_CONFIG_DIR="$ALT" cq)"
[ "$(PYTHONPATH="$S" python3 -c 'import agent_sessions as A; print(len(A.claude_homes()))')" = 2 ] && ok "8d'' a link to a home is that home" || bad "8d''"
rm "$HOME/.claude-link"
mkdir "$HOME/.claude-shares"; ln -s "$ALT/projects" "$HOME/.claude-shares/projects"
[ "$(cq)" = "True [('$ALT', None), ('$ALT', 'wx')] []" ] && ok "8d3 two homes that share one projects/ are read once" || bad "8d3: $(cq)"
rm -r "$HOME/.claude-shares"; touch "$HOME/.claude-file"
[ "$(cq)" = "True [('$ALT', None), ('$ALT', 'wx')] []" ] && ok "8d4 a ~/.claude-* that is a file is no home" || bad "8d4: $(cq)"
rm "$HOME/.claude-file"
grep -q "^True .*claude transcripts: CLAUDE_CONFIG_DIR is a relative path (rel)" <<< "$(CLAUDE_CONFIG_DIR=rel cq)" && ok "8d5 a relative CLAUDE_CONFIG_DIR: cannot see, by name" || bad "8d5: $(CLAUDE_CONFIG_DIR=rel cq)"
# ~/.claude there without its registry: blind only where there is no /proc to ask, whatever empty folder another home has
mkdir -p "$ALT/sessions"; mv "$HOME/.claude/sessions" "$TMP/sessions.off"
noproc() { (cd "$R" && PYTHONPATH="$S" python3 -c 'import agent_sessions as A; A.procfs_available = lambda: False; print(A.live().blind)' 2>&1); }
[ "$(seen)" = "0 | " ] && grep -q "claude sessions: no .*/.claude/sessions" <<< "$(noproc)" \
    && ok "8d6 ~/.claude without sessions/: seen by the processes; with no /proc, blind beside another home's empty one" || bad "8d6: $(seen) / $(noproc)"
mv "$TMP/sessions.off" "$HOME/.claude/sessions"
# a home under a directory that cannot be searched: named, never a crash (root can search any)
if [ "$(id -u)" != 0 ]; then
    mkdir -p "$TMP/shut/h"; ln -s "$TMP/shut/h" "$HOME/.claude-shut"; chmod 000 "$TMP/shut"
    grep -q "^True .*claude transcripts: .*/.claude-shut unreadable" <<< "$(cq)" && ok "8d7 a home that cannot be reached: cannot see" || bad "8d7: $(cq)"
    chmod 755 "$TMP/shut"; rm "$HOME/.claude-shut"
fi
# no ~/.claude at all, but another home: seen, not blind. One home unreadable: blind by name, the others still read.
mv "$HOME/.claude" "$TMP/claude.off"
[ "$(cq)" = "True [('$ALT', None), ('$ALT', 'wx')] []" ] && ok "8e no ~/.claude: the other home answers" || bad "8e: $(cq)"
mv "$TMP/claude.off" "$HOME/.claude"
mkdir -p "$HOME/.claude-bad"; touch "$HOME/.claude-bad/projects" "$HOME/.claude-bad/sessions"
grep -q "^True .*$ALT.*claude transcripts: .*/.claude-bad/projects unreadable" <<< "$(cq)" && grep -q "^None " <<< "$(cq "$TMP/neverran")" \
    && grep -q "claude sessions: .*/.claude-bad/sessions unreadable" <<< "$(seen)" \
    && ok "8e' an unreadable home: cannot see, never 'never ran', and the others still count" || bad "8e': $(cq) / $(cq "$TMP/neverran") / $(seen)"
rm -rf "$HOME/.claude-bad"
# live: a session registered in the second login's home holds its worktree against the reaper, and is named to the anchor guard
( cd "$W" && git worktree add -q -b wt2 .claude/worktrees/wt2 origin/main
  ( cd .claude/worktrees/wt2 && echo v >> b.txt && git commit -qam v )
  git merge -q --squash wt2 >/dev/null && git commit -qm "wt2 (#2)" && git push -q origin main && git fetch -q origin )
# the process works there: a row that names a directory its process is not in says nothing (TD-493)
at() { (cd "$1" && exec sleep 300) & LP=$!; for _ in {1..100}; do [ "$(cat "/proc/$LP/comm" 2>/dev/null)" = sleep ] && break; sleep 0.1; done; }
mkdir -p "$ALT/sessions"
reg() { printf '{"pid":%s,"sessionId":"eeee","cwd":"%s","procStart":"%s","startedAt":%s000}\n' "$LP" "$1" "$(awk '{print $22}' "/proc/$LP/stat")" "$(date +%s)" > "$ALT/sessions/$LP.json"; }
if [ -r /proc/self/stat ]; then
    at "$W/.claude/worktrees/wt2"; reg "$W/.claude/worktrees/wt2"
    out=$(cd "$W" && scripts/reap_worktrees.sh --reap 2>&1)
    [ -d "$W/.claude/worktrees/wt2" ] && grep -q "wt2.*idle=no" <<< "$out" && ok "8f the reaper keeps a worktree the second login's session is in" || bad "8f: $out"
    kill "$LP"; wait "$LP" 2>/dev/null; at "$R"; reg "$R"
    grep -q "eeee" <<< "$(hook)" && ok "8f' the anchor guard names it" || bad "8f': $(hook)"
    mkdir -p "$HOME/.claude-bad"; touch "$HOME/.claude-bad/sessions"
    grep -q "^1 | claude sessions: .*/.claude-bad/sessions unreadable" <<< "$(seen)" && ok "8f'' and another home unread does not hide it" || bad "8f'': $(seen)"
    rm -r "$HOME/.claude-bad"
fi
kill "$LP" 2>/dev/null; wait "$LP" 2>/dev/null
# the format canary judges each home's registry
echo '{"new":"shape"}' > "$ALT/sessions/1.json"; touch -d '-1 minute' "$ALT/sessions/1.json"; rm -f "$ALT/sessions/$LP.json"
grep -q "$ALT/sessions/1.json" <<< "$(PYTHONPATH="$S" python3 -c 'import agent_sessions as A; print(A.registry_format_note())')" && ok "8g the canary reads the second login's registry" || bad "8g"
rm -rf "$HOME/.claude" "$ALT" "$ELSE"

# started: wait until each fake tool (sections 9 to 11) has written its file, at most 60 s each — never a
# fixed sleep, which a busy machine outlasts (TD-304, TD-311). The fakes' own 300 s bound outlives the
# waits and the cases after them. FAKE_DELAY=<s> starts each Gemini and Codex fake that much later.
started() {  # file...
    local f _
    for f in "$@"; do
        for _ in {1..600}; do [ -s "$f" ] && continue 2; sleep 0.1; done
        bad "fixture: no process wrote $(basename "$f") within 60 s"
    done
}

# --- 9) the Gemini CLI backend (TD-109): a fixture ~/.gemini in the shapes read off 0.64.0
G="$HOME/.gemini"; NOW=$(date -u +%Y-%m-%dT%H:%M:%S.000Z); SID=11111111-2222-4333-8444-555555555555
mkdir -p "$G/tmp/repo/chats" "$G/tmp/wt1/chats" "$G/tmp/other/chats" "$HOME/.claude/sessions" "$HOME/.claude/projects"
printf '{\n  "projects": {\n    "%s": "repo",\n    "%s/.claude/worktrees/wt1": "wt1",\n    "/elsewhere": "other"\n  }\n}' "$R" "$R" > "$G/projects.json"
printf '%s' "$R" > "$G/tmp/repo/.project_root"
gchat() {  # file sessionId first-user reply
    { printf '{"sessionId":"%s","projectHash":"x","startTime":"%s","lastUpdated":"%s","kind":"main"}\n' "$2" "$NOW" "$NOW"
      printf '{"id":"p","timestamp":"%s","type":"user","content":[{"text":"<session_context>\\nThis is the Gemini CLI."}]}\n' "$NOW"
      printf '{"$set":{"lastUpdated":"%s"}}\n' "$NOW"
      printf '{"id":"u","timestamp":"%s","type":"user","content":[{"text":"%s"}]}\n' "$NOW" "$3"
      printf '{"id":"g","timestamp":"%s","type":"gemini","content":"%s","model":"m"}\n' "$NOW" "$4"
      printf '{"$set":{"summary":"the summary"}}\n'; } > "$1"
}
gchat "$G/tmp/repo/chats/session-a-11111111.jsonl" "$SID" "fix the ledger" "done, PR open"
gchat "$G/tmp/wt1/chats/session-b-11111111.jsonl" 11111111-0000-0000-0000-000000000000 "in the worktree" "ok"
gchat "$G/tmp/other/chats/session-c-22222222.jsonl" 22222222-0000-0000-0000-000000000000 "elsewhere" "no"
out=$(cd "$R" && CADENCE_AGENTS="claude,gemini" python3 "$S/list_sessions.py" --repo "$R" 2>&1)
grep -q "^● $SID" <<< "$out" && grep -q "started: fix the ledger" <<< "$out" && grep -q "ended:   done, PR open" <<< "$out" \
    && grep -q "resume:  gemini --resume $SID" <<< "$out" && grep -q "summary: the summary" <<< "$out" \
    && ok "9a list_sessions: a Gemini session, its preamble skipped, its resume line" || bad "9a: $out"
grep -q "in the worktree" <<< "$out" && grep -qF "[$R/.claude/worktrees/wt1]" <<< "$out" && ! grep -q elsewhere <<< "$out" \
    && ok "9b list_sessions: the worktree's Gemini session, another project's left out" || bad "9b: $out"
[ "$(PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; print(A.ever_ran(sys.argv[1]))' "$R")" = True ] \
    && ok "9c ever_ran: a Gemini history counts" || bad "9c ever_ran"
rm "$G/projects.json"
grep -q "fix the ledger" <<< "$(cd "$R" && CADENCE_AGENTS=gemini python3 "$S/list_sessions.py" --repo "$R" 2>&1)" \
    && ok "9d without projects.json the slug is found by .project_root" || bad "9d"
echo '{"projects": []}' > "$G/projects.json"
grep -q "Gemini CLI's session files have moved on.*projects.json is not" <<< "$(hook)" \
    && ok "9e the canary names a projects.json of another shape" || bad "9e: $(hook)"
rm "$G/projects.json"
# TD-528: a part whose text is empty or no string is left out; the message's other parts are its text
for v in 5 true '["x"]' '{"a":1}' null '""'; do
    printf '%s\n' '{"sessionId":"n","startTime":"'"$NOW"'","lastUpdated":"'"$NOW"'","kind":"main"}' \
        '{"type":"user","content":[{"text":"asked"},{"text":'"$v"'},{"text":"for this"}]}' \
        '{"type":"gemini","content":[{"text":'"$v"'},{"text":"answered"}]}' > "$TMP/part.jsonl"
    out=$(PYTHONPATH="$S" python3 -c 'import sys, pathlib, agent_sessions as A; i = A.gemini_scan(pathlib.Path(sys.argv[1])); print([i["first_user"], i["last_assistant"]])' "$TMP/part.jsonl" 2>&1)
    [ "$out" = "['asked\nfor this', 'answered']" ] && ok "9e' a Gemini part whose text is $v: the other parts are read" || bad "9e' text $v: $out"
done
# TD-531: a chat whose id is no string is no session, and the good one beside it is still listed
NUMCHAT="$G/tmp/repo/chats/session-n-55555555.jsonl"; touch -d '2 minutes ago' "$G"/tmp/*/chats/session-[abc]-*.jsonl
for v in 5 true '["x"]' '{"a":1}' '""'; do
    printf '%s\n' '{"sessionId":'"$v"',"startTime":"'"$NOW"'","lastUpdated":"'"$NOW"'","kind":"main"}' \
        '{"type":"user","content":[{"text":"no usable id"}]}' > "$NUMCHAT"
    out=$(cd "$R" && CADENCE_AGENTS=gemini python3 "$S/list_sessions.py" --repo "$R" 2>&1); rc=$?
    [ $rc -eq 0 ] && grep -q "^● $SID" <<< "$out" && ! grep -q "no usable id" <<< "$out" \
        && ok "9j a Gemini chat whose id is $v: left out, the good session listed" || bad "9j id $v: rc=$rc $out"
    touch -d '1 minute ago' "$NUMCHAT"  # settled, so the canary judges it
    grep -q "Gemini CLI's session files have moved on.*$NUMCHAT" <<< "$(hook)" \
        && ok "9k the canary names a newest chat whose id is $v" || bad "9k id $v: $(hook)"
done
printf '%s\n' '{"sessionId":"n","startTime":5,"lastUpdated":"'"$NOW"'","kind":"main"}' > "$NUMCHAT"; touch -d '1 minute ago' "$NUMCHAT"
grep -q "Gemini CLI's session files have moved on.*$NUMCHAT" <<< "$(hook)" \
    && ok "9l the canary names a newest chat whose start time is a number (TD-537)" || bad "9l: $(hook)"
rm "$NUMCHAT"
# live: a process named node running .../bin/gemini, which relaunches itself as a child (the npm
# shim's pair) — one session, cwd in the main checkout. node here is python3 under that name.
# /proc is the machine's: a real session elsewhere is in live() too, so only this run's cwds count.
NB="$TMP/npm/bin"; mkdir -p "$NB"; ln -s "$(command -v python3)" "$NB/node"
cat > "$NB/gemini" <<'PY'
import os, subprocess, sys, time
if len(sys.argv) < 2:
    subprocess.Popen([os.path.join(os.path.dirname(__file__), "node"), "-u", __file__, "child"])
    with open(os.environ["PIDFILE"], "w") as f:  # Popen returned, so the child has exec'd: both are up
        f.write(str(os.getpid()))
time.sleep(300)
PY
(cd "$R" && sleep "${FAKE_DELAY:-0}" && PIDFILE="$TMP/gemini.pid" exec timeout 300 "$NB/node" "$NB/gemini") & GP=$!
started "$TMP/gemini.pid"
out=$(cd "$R" && CADENCE_AGENTS="claude,gemini" PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; s = A.live(); print([(x["tool"], x["cwd"]) for x in s.items if x["tool"] == "gemini" and x["cwd"].startswith(sys.argv[1])], "|", s.blind)' "$TMP")
[ "$out" = "[('gemini', '$R')] | []" ] && ok "9f live(): the node/gemini pair is one session, its cwd read" || bad "9f: $out"
out=$(cd "$R" && echo '{"session_id":"me","cwd":"'"$R"'"}' | CADENCE_AGENTS="claude,gemini" python3 "$S/check_anchor.py" --hook 2>&1)
grep -q "ANCHOR CONFLICT" <<< "$out" && grep -q "gemini session gemini:" <<< "$out" \
    && ok "9g the anchor guard reports a Gemini session in the main checkout" || bad "9g: $out"
kill "$GP" 2>/dev/null; wait "$GP" 2>/dev/null
# the reaper: a landed worktree with a Gemini session in it is not idle
( cd "$W" && git worktree add -q -b wt2 .claude/worktrees/wt2 origin/main
  ( cd .claude/worktrees/wt2 && echo x >> b.txt && git commit -qam x )
  git merge -q --squash wt2 >/dev/null && git commit -qm "wt2 (#2)" && git push -q origin main && git fetch -q origin )
(cd "$W/.claude/worktrees/wt2" && sleep "${FAKE_DELAY:-0}" && PIDFILE="$TMP/gemini2.pid" exec timeout 300 "$NB/node" "$NB/gemini") & GP=$!
started "$TMP/gemini2.pid"
out=$(cd "$W" && CADENCE_AGENTS="claude,gemini" scripts/reap_worktrees.sh --reap 2>&1)
[ -d "$W/.claude/worktrees/wt2" ] && grep -q "wt2.*idle=no" <<< "$out" \
    && ok "9g' the reaper holds off a worktree a Gemini session is in" || bad "9g': $out"
kill "$GP" 2>/dev/null; wait "$GP" 2>/dev/null
mv "$G" "$G.off"
out=$(cd "$R" && CADENCE_AGENTS="claude,gemini" PYTHONPATH="$S" python3 -c 'import agent_sessions as A; print(A.live().blind, A.history_dirs(".").blind)' 2>&1)
grep -q "^\[\] .*gemini transcripts: no .*/.gemini" <<< "$out" \
    && ok "9h agents lists gemini and there is no ~/.gemini: cannot see its past sessions; the processes show the live ones" || bad "9h: $out"
[ "$(PYTHONPATH="$S" python3 -c 'import agent_sessions as A; print(A.resume_hint("u", "gemini"))')" = "gemini --resume u" ] \
    && ok "9i resume_hint: gemini's" || bad "9i"
mv "$G.off" "$G"

# --- 10) the Codex backend (TD-102): a fixture CODEX_HOME in the shapes read off codex-cli 0.163.0
export CODEX_HOME="$TMP/codexhome"; DAY=$(date -u +%Y/%m/%d); STAMP=$(date -u +%Y-%m-%dT%H-%M-%S)
CS="$CODEX_HOME/sessions/$DAY"; mkdir -p "$CS"
# A stand-in holds these two open, and live sessions are the whole machine's: another run's must not have the same ids (TD-532)
CID=$(python3 -c 'import uuid; print(uuid.uuid4())'); CID2=$(python3 -c 'import uuid; print(uuid.uuid4())')
crollout() {  # uuid cwd first-user reply
    { printf '{"timestamp":"%s","ordinal":0,"type":"session_meta","payload":{"session_id":"%s","id":"%s","timestamp":"%s","cwd":"%s","originator":"codex_exec","cli_version":"0.163.0","git":{}}}\n' "$NOW" "$1" "$1" "$NOW" "$2"
      printf '{"timestamp":"%s","ordinal":1,"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"# AGENTS.md instructions for %s\\n\\nRun the wake-up."},{"type":"input_text","text":"<environment_context>\\n  <cwd>%s</cwd>\\n</environment_context>"}]}}\n' "$NOW" "$2" "$2"
      printf '{"timestamp":"%s","ordinal":2,"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"<environment_context>\\n  <cwd>%s</cwd>\\n</environment_context>"}]}}\n' "$NOW" "$2"
      printf '{"timestamp":"%s","ordinal":3,"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"%s"}]}}\n' "$NOW" "$3"
      printf '{"timestamp":"%s","ordinal":4,"type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"%s"}]}}\n' "$NOW" "$4"
      printf '{"timestamp":"%s","ordinal":5,"type":"event_msg","payload":{"type":"task_complete","last_agent_message":null}}\n' "$NOW"
    } > "$CS/rollout-$STAMP-$1.jsonl"
}
crollout "$CID" "$R" "fix the ledger from codex" "done from codex"
crollout 33333333-0000-0000-0000-000000000000 "$R/.claude/worktrees/cw1/" "in a codex worktree" "ok"  # a trailing / still matches
crollout 44444444-0000-0000-0000-000000000000 /elsewhere "codex elsewhere" "no"
out=$(cd "$R" && CADENCE_AGENTS="claude,codex" python3 "$S/list_sessions.py" --repo "$R" 2>&1)
grep -q "^● $CID" <<< "$out" && grep -q "started: fix the ledger from codex" <<< "$out" \
    && grep -q "ended:   done from codex" <<< "$out" && grep -q "resume:  CODEX_HOME=$CODEX_HOME codex resume $CID" <<< "$out" \
    && ok "10a list_sessions: a Codex rollout found by its cwd, AGENTS.md and context skipped, its resume line" || bad "10a: $out"
grep -q "in a codex worktree" <<< "$out" && grep -qF "[$R/.claude/worktrees/cw1]" <<< "$out" && ! grep -q "codex elsewhere" <<< "$out" \
    && ok "10b list_sessions: the worktree's Codex session, another cwd's left out" || bad "10b: $out"
[ "$(PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; print(A.ever_ran(sys.argv[1]))' "$R")" = True ] \
    && ok "10c ever_ran: a Codex rollout counts" || bad "10c ever_ran"
R2="$TMP/repo2"; mkdir -p "$R2"; crollout 77777777-0000-0000-0000-000000000000 "$R2/sub" "in a subdir" "ok"
[ "$(cd "$R2" && CADENCE_AGENTS=codex PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; print(A.ever_ran(sys.argv[1]))' "$R2")" = True ] \
    && ok "10c' ever_ran: a rollout from a subdirectory of the repo counts" || bad "10c'"
FRESH="$CS/rollout-$STAMP-88888888-0000-0000-0000-000000000000.jsonl"
echo '{"timestamp":"x","type":"turn_context","payload":{}}' > "$FRESH"
! grep -q "Codex's session files have moved on" <<< "$(hook)" \
    && ok "10e' a rollout still being written is not judged by the canary" || bad "10e': $(hook)"
rm "$FRESH"
[ "$(PYTHONPATH="$S" python3 -c 'import agent_sessions as A; print(A.resume_hint("u", "codex"))')" = "codex resume u" ] \
    && ok "10d resume_hint: codex's" || bad "10d"
BAD="$CS/rollout-$STAMP-55555555-0000-0000-0000-000000000000.jsonl"
echo '{"timestamp":"x","type":"turn_context","payload":{}}' > "$BAD"; touch -d '1 minute ago' "$BAD"
grep -q "Codex's session files have moved on" <<< "$(hook)" \
    && ok "10e the canary names a rollout that does not open with session_meta" || bad "10e: $(hook)"
rm "$BAD"
# TD-531: a rollout whose ids are no strings is no session, and the good one beside it is still listed
NUMROLL="$CS/rollout-$STAMP-66666666-0000-0000-0000-000000000000.jsonl"
numroll() {  # id session_id
    printf '%s\n' '{"timestamp":"'"$NOW"'","type":"session_meta","payload":{"id":'"$1"',"session_id":'"$2"',"timestamp":"'"$NOW"'","cwd":"'"$R"'"}}' \
        '{"timestamp":"'"$NOW"'","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"a rollout with a number"}]}}' > "$NUMROLL"
    touch -d '1 minute ago' "$NUMROLL"  # settled, so the canary judges it
}
touch -d '2 minutes ago' "$CS"/rollout-*.jsonl
for v in 5 true '["x"]' '{"a":1}'; do
    numroll "$v" "$v"
    out=$(cd "$R" && CADENCE_AGENTS=codex python3 "$S/list_sessions.py" --repo "$R" 2>&1); rc=$?
    [ $rc -eq 0 ] && grep -q "^● $CID" <<< "$out" && ! grep -q "a rollout with a number" <<< "$out" \
        && ok "10m a Codex rollout whose ids are $v: left out, the good session listed" || bad "10m id $v: rc=$rc $out"
done
grep -q "Codex's session files have moved on.*$NUMROLL" <<< "$(hook)" \
    && ok "10n the canary names a newest rollout whose ids are no strings" || bad "10n: $(hook)"
for v in '5 "66666666-0000-0000-0000-000000000000"' '"" "66666666-0000-0000-0000-000000000000"' '"66666666-0000-0000-0000-000000000000" "another"'; do
    numroll "${v% *}" "${v#* }"
    out=$(cd "$R" && CADENCE_AGENTS=codex python3 "$S/list_sessions.py" --repo "$R" 2>&1)
    grep -q "^● 66666666-0000-0000-0000-000000000000" <<< "$out" && ! grep -q "Codex's session files have moved on" <<< "$(hook)" \
        && ok "10o a Codex id and session_id of $v: listed by the first usable one, the canary silent" || bad "10o $v: $out"
done
rm "$NUMROLL"
# TD-537: a past session of any tool whose start time is no string is listed with ? for its start, and a Claude Code one
# whose slug is no string with no slug, beside a good session, in the text and in the markdown
RS="$TMP/starts"; GS="$G/tmp/starts"; mkdir -p "$RS" "$GS/chats"; printf '%s' "$RS" > "$GS/.project_root"
PS="$HOME/.claude/projects/$(PYTHONPATH="$S" python3 -c 'import sys, pathlib, agent_sessions as A; print(A.munge(pathlib.Path(sys.argv[1])))' "$RS")"; mkdir -p "$PS"
cline() { printf '{"type":"user","timestamp":%s,"gitBranch":"main","slug":%s,"message":{"content":"%s"}}\n' "$1" "$2" "$3"; }
IDG=a1111111-0000-0000-0000-000000000000; IDC=a2222222-0000-0000-0000-000000000000; IDT=a3333333-0000-0000-0000-000000000000
IDS=a4444444-0000-0000-0000-000000000000; IDL=a5555555-0000-0000-0000-000000000000; IDOK=a6666666-0000-0000-0000-000000000000
DAY_HM="${NOW:0:10} ${NOW:11:5}"
cline "\"$NOW\"" '"good-slug"' "a good session" > "$PS/$IDOK.jsonl"
for v in 5 true '["x"]' '{"a":1}'; do
    printf '%s\n' '{"sessionId":"'$IDG'","startTime":'"$v"',"lastUpdated":"'"$NOW"'","kind":"main"}' \
        '{"type":"user","content":[{"text":"gemini work"}]}' > "$GS/chats/session-s-a1111111.jsonl"
    printf '%s\n' '{"timestamp":'"$v"',"type":"session_meta","payload":{"id":"'$IDC'","timestamp":'"$v"',"cwd":"'"$RS"'"}}' \
        '{"timestamp":"'"$NOW"'","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"codex work"}]}}' > "$CS/rollout-$STAMP-$IDC.jsonl"
    cline "$v" '"start-slug"' "claude work" > "$PS/$IDT.jsonl"
    cline "\"$NOW\"" "$v" "slug work" > "$PS/$IDS.jsonl"
    # a slug first met past the 200 lines whose fields are all read is taken at another place, where a nested one leads to it
    { for _ in {1..201}; do cline "\"$NOW\"" null "late slug work"; done
      echo '{"type":"x","slug":'"$v"',"was":{"slug":"nested"}}'; } > "$PS/$IDL.jsonl"
    txt=$(cd "$RS" && CADENCE_AGENTS="claude,gemini,codex" python3 "$S/list_sessions.py" --repo "$RS" 2>&1); rct=$?
    md=$(cd "$RS" && CADENCE_AGENTS="claude,gemini,codex" python3 "$S/list_sessions.py" --repo "$RS" --format md 2>&1); rcm=$?
    miss=""
    for row in "$IDG||?" "$IDC||?" "$IDT|start-slug|?" "$IDS||$DAY_HM" "$IDL||$DAY_HM" "$IDOK|good-slug|$DAY_HM"; do
        IFS='|' read -r id slug start <<< "$row"
        grep -A1 "^● $id${slug:+ ($slug)}  \[" <<< "$txt" | grep -qF "  $start → " || miss+=" text:$id"
        grep -F "| [\`${id:0:8}\`](" <<< "$md" | grep -qF " | ${slug:-—} | $start | " || miss+=" md:$id"
        grep -qxF "### ${id:0:8}${slug:+ — $slug}" <<< "$md" || miss+=" md-details:$id"
    done
    [ "$rct$rcm" = 00 ] && [ -z "$miss" ] && ok "10p a start time or a slug of $v: every session listed, in the text and the markdown" \
        || bad "10p $v: rc=$rct,$rcm missing:$miss $txt $md"
done
# a start that is a number in the payload alone is read from the record around it
printf '%s\n' '{"timestamp":"'"$NOW"'","type":"session_meta","payload":{"id":"'$IDC'","timestamp":5,"cwd":"'"$RS"'"}}' \
    '{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"codex work"}]}}' > "$CS/rollout-$STAMP-$IDC.jsonl"
out=$(cd "$RS" && CADENCE_AGENTS=codex python3 "$S/list_sessions.py" --repo "$RS" 2>&1)
grep -A1 "^● $IDC" <<< "$out" | grep -qF "  $DAY_HM → " && ok "10q a Codex start that is a number: the record's own time is taken" || bad "10q: $out"
# TD-540: half of a surrogate pair in what is printed is a ?, and a line with a number too long to read is passed over, in
# every tool's file: each session is listed beside the good one, in the text, the markdown and --tail
BIG=$(printf '9%.0s' {1..5000}); HALF='half \ud83d pair'
GK="$TMP/oddgrok"; IDK=a7777777-0000-0000-0000-000000000000; KS="$GK/sessions/odd/$IDK"; mkdir -p "$KS"; printf '%s' "$RS" > "$GK/sessions/odd/.cwd"
odd() {  # format and the rest of list_sessions' options: the list over the four tools
    (cd "$RS" && GROK_HOME="$GK" CADENCE_AGENTS="claude,gemini,codex,grok" python3 "$S/list_sessions.py" --repo "$RS" "$@" 2>&1); }
odd_files() {  # the slug, the text, and a line to go ahead of the messages
    { echo "$3"; cline "\"$NOW\"" "\"$1\"" "$2"
      printf '{"type":"assistant","message":{"content":[{"type":"text","text":"%s"}]}}\n' "$2"; } > "$PS/$IDT.jsonl"
    { printf '{"sessionId":"%s","startTime":"%s","kind":"main"}\n' "$IDG" "$NOW"; echo "$3"
      printf '{"id":"m1","type":"user","content":[{"text":"%s"}]}\n{"id":"m2","type":"gemini","content":"%s"}\n{"$set":{"summary":"%s"}}\n' "$2" "$2" "$2"; } > "$GS/chats/session-s-a1111111.jsonl"
    { printf '{"timestamp":"%s","type":"session_meta","payload":{"id":"%s","cwd":"%s"}}\n' "$NOW" "$IDC" "$RS"; echo "$3"
      for role in user assistant; do printf '{"type":"response_item","payload":{"type":"message","role":"%s","content":[{"type":"input_text","text":"%s"}]}}\n' "$role" "$2"; done; } > "$CS/rollout-$STAMP-$IDC.jsonl"
    { echo "$3"
      for who in user agent; do printf '{"timestamp":1,"params":{"update":{"sessionUpdate":"%s_message_chunk","content":{"type":"text","text":"%s"}}}}\n' "$who" "$2"; done; } > "$KS/updates.jsonl"
    printf '{"created_at":"%s","session_summary":"%s"}\n' "$NOW" "$2" > "$KS/summary.json"
}
odd_check() {  # name, the slug and the text as printed: every session in each of the three forms
    local miss="" id txt md tail rcs
    txt=$(odd); rcs=$?; md=$(odd --format md); rcs+=$?; tail=$(odd --tail 2); rcs+=$?
    for id in "$IDT" "$IDG" "$IDC" "$IDK"; do
        block=$(sed -n "/^● $id/,/^\$/p" <<< "$txt")
        grep -qxF "  started: $3" <<< "$block" && grep -qxF "  ended:   $3" <<< "$block" || miss+=" text:$id"
        block=$(sed -n "/^### ${id:0:8}/,/resume:/p" <<< "$md")
        grep -qxF -- "- **started:** $3" <<< "$block" && grep -qxF -- "- **ended:** $3" <<< "$block" && grep -qF "| [\`${id:0:8}\`](" <<< "$md" || miss+=" md:$id"
        [ "$(sed -n "/^● $id/,/^\$/p" <<< "$tail" | grep -cxF "  | $3")" = 2 ] || miss+=" tail:$id"
    done
    grep -q "^● $IDT ($2)" <<< "$txt" && grep -qxF "### ${IDT:0:8} — $2" <<< "$md" || miss+=" slug"
    grep -q "^● $IDOK (good-slug)" <<< "$txt" && grep -qxF "### ${IDOK:0:8} — good-slug" <<< "$md" && grep -q "^● $IDOK" <<< "$tail" || miss+=" good"
    [ "$rcs" = 000 ] && [ -z "$miss" ] && ok "$1" || bad "$1: rc=$rcs missing:$miss $txt $md $tail"
}
odd_files 'half-\ud83d-slug' "$HALF" '{}'
odd_check "10r half of a surrogate pair in each tool's texts and a slug: a ? in its place, every session listed" 'half-?-slug' 'half ? pair'
odd_files big-slug "a number" '{"type":"user","slug":"lost","n":'"$BIG"'}'
odd_check "10s a line with a number of 5000 digits in each tool's file: that line alone is passed over" big-slug "a number"
# the same number in a running session's registry row, which the list reads to mark it
mkdir -p "$HOME/.claude/sessions"; echo '{"sessionId":"x","pid":'"$BIG"'}' > "$HOME/.claude/sessions/1.json"; touch -d '1 minute ago' "$HOME/.claude/sessions/1.json"
odd_check "10t a registry row with a number of 5000 digits: every session listed" big-slug "a number"
grep -q "session registry (.*1.json) does not read as a session" <<< "$(hook)" && ok "10u ... and the registry canary names the row" || bad "10u: $(hook)"
# TD-544: a value nested too deep for json.loads, which raises RecursionError and no ValueError
DEEP=$(printf '[%.0s' {1..100000})$(printf ']%.0s' {1..100000})
odd_files big-slug "a number" '{"type":"user","slug":"lost","n":'"$DEEP"'}'
echo '{"sessionId":"x","pid":'"$DEEP"'}' > "$HOME/.claude/sessions/1.json"; touch -d '1 minute ago' "$HOME/.claude/sessions/1.json"
odd_check "10v a line nested 100000 deep in each tool's file, and such a registry row: each alone is passed over" big-slug "a number"
out=$(PYTHONPATH="$S" python3 - 2>&1 <<'PY'
import session_tail as T
deep = "[" * 100_000 + "]" * 100_000
print(T._args(deep), T._codex_plan({"type": "function_call", "name": "update_plan", "arguments": deep}) == [T.Step("?", deep)])
PY
)
[ "$out" = "{} True" ] && ok "10w a Codex call's arguments nested 100000 deep: none read, and a plan shown as it was written" || bad "10w: ${out:0:500}"
grep -n "json\.loads\?(" "$S/check_anchor.py" "$S/list_sessions.py" "$S/session_tail.py" "$S/agent_sessions.py" "$S/session_homes.py" > "$TMP/loads"
[ "$(wc -l < "$TMP/loads")" = 1 ] && grep -q "return json.loads(text)" "$TMP/loads" && ok "10x the five scripts read JSON through read_json() alone" || bad "10x: $(cat "$TMP/loads")"
rm -r "$GS" "$PS" "$GK" "$HOME/.claude/sessions" "$CS/rollout-$STAMP-$IDC.jsonl"
# live: a process named codex (python3 under that name) holding its rollout open, and a codex
# child of it (folded in) — the native binary the npm shim starts. One session, its id the rollout's.
ln -s "$(command -v python3)" "$NB/codex"
cat > "$NB/codex-main.py" <<'PY'
import os, subprocess, sys, time
f = open(sys.argv[1])
g = [open(a) for a in sys.argv[2:] if a.endswith(".jsonl")]  # a later rollout too (a sub-agent's)
if "child" not in sys.argv:
    subprocess.Popen([os.path.join(os.path.dirname(__file__), "codex"), __file__, sys.argv[1], "child"])
    with open(os.environ["PIDFILE"], "w") as p:  # Popen returned, so the child has exec'd: both are up
        p.write(str(os.getpid()))
time.sleep(300)
PY
LATER="$CS/rollout-9999-99-99T99-99-99-99999999-0000-0000-0000-000000000000.jsonl"; touch "$LATER"
(cd "$R" && sleep "${FAKE_DELAY:-0}" && PIDFILE="$TMP/codex.pid" exec timeout 300 "$NB/codex" "$NB/codex-main.py" "$CS/rollout-$STAMP-$CID.jsonl" "$LATER") & GP=$!
started "$TMP/codex.pid"
out=$(cd "$R" && CADENCE_AGENTS="claude,codex" PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; s = A.live(); print([(x["tool"], x["id"], x["cwd"]) for x in s.items if x["tool"] == "codex" and x["cwd"].startswith(sys.argv[1])], "|", s.blind)' "$TMP")
[ "$out" = "[('codex', '$CID', '$R')] | []" ] && ok "10f live(): one Codex session, its id the oldest rollout it holds open" || bad "10f: $out"
out=$(cd "$R" && echo '{"session_id":"me","cwd":"'"$R"'"}' | CADENCE_AGENTS="claude,codex" python3 "$S/check_anchor.py" --hook 2>&1)
grep -q "ANCHOR CONFLICT" <<< "$out" && grep -q "codex session ${CID:0:8}" <<< "$out" \
    && ok "10g the anchor guard reports a Codex session in the main checkout" || bad "10g: $out"
out=$(cd "$R" && CADENCE_AGENTS="claude,codex" python3 "$S/list_sessions.py" --repo "$R" 2>&1)
grep -A4 "^● $CID" <<< "$out" | grep -q "ACTIVE NOW" && ok "10h list_sessions marks the live Codex session ACTIVE NOW" || bad "10h: $out"
kill "$GP" 2>/dev/null; wait "$GP" 2>/dev/null; rm -f "$LATER"
# the self walk stops at our own codex: a Codex session (inner, in a subdir) started from
# another one's shell (outer, in the checkout) runs the hook — outer is another session
# in this checkout, not us, and inner is not folded into it (another cwd)
crollout "$CID2" "$R/sub" "inner" "ok"
cat > "$NB/codex-nest.py" <<'PY'
import json, os, subprocess, sys, time
f = open(sys.argv[1])
if sys.argv[2] == "outer":
    os.makedirs(sys.argv[4], exist_ok=True)
    subprocess.Popen([os.path.join(os.path.dirname(__file__), "codex"), __file__, sys.argv[3], "inner"], cwd=sys.argv[4])
    time.sleep(300)
else:
    r = subprocess.run(["python3", os.environ["HOOK"], "--hook"], capture_output=True, text=True,
                       input=json.dumps({"session_id": "me", "cwd": os.getcwd()}))
    open(os.environ["HOOK_OUT"], "w").write(r.stdout + r.stderr)
    time.sleep(300)  # still live while the test reads live()
PY
(cd "$R" && sleep "${FAKE_DELAY:-0}" && HOOK="$S/check_anchor.py" HOOK_OUT="$TMP/nest.out" CADENCE_AGENTS="claude,codex" exec timeout 300 "$NB/codex" "$NB/codex-nest.py" \
    "$CS/rollout-$STAMP-$CID.jsonl" outer "$CS/rollout-$STAMP-$CID2.jsonl" "$R/sub") & GP=$!
started "$TMP/nest.out"
out=$(cat "$TMP/nest.out" 2>/dev/null)
grep -q "ANCHOR CONFLICT" <<< "$out" && grep -q "codex session ${CID:0:8}" <<< "$out" && ! grep -q "codex session ${CID2:0:8}" <<< "$out" \
    && ok "10g' a Codex session's hook: its own codex is self, the codex it was started from is another session" || bad "10g': $out"
out=$(cd "$R" && CADENCE_AGENTS="claude,codex" PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; print(*sorted(x["id"] for x in A.live().items if x["tool"] == "codex" and x["cwd"].startswith(sys.argv[1])))' "$TMP")
[ "$out" = "$(printf '%s\n' "$CID" "$CID2" | LC_ALL=C sort | paste -sd' ')" ] && ok "10g'' a codex started by a codex in another cwd is a session of its own" || bad "10g'': $out"
kill "$GP" 2>/dev/null; wait "$GP" 2>/dev/null
# the reaper: a landed worktree with a Codex session in it is not idle
( cd "$W" && git worktree add -q -b wt3 .claude/worktrees/wt3 origin/main
  ( cd .claude/worktrees/wt3 && echo y >> b.txt && git commit -qam y )
  git merge -q --squash wt3 >/dev/null && git commit -qm "wt3 (#3)" && git push -q origin main && git fetch -q origin )
(cd "$W/.claude/worktrees/wt3" && sleep "${FAKE_DELAY:-0}" && PIDFILE="$TMP/codex2.pid" exec timeout 300 "$NB/codex" "$NB/codex-main.py" "$CS/rollout-$STAMP-$CID.jsonl") & GP=$!
started "$TMP/codex2.pid"
out=$(cd "$W" && CADENCE_AGENTS="claude,codex" scripts/reap_worktrees.sh --reap 2>&1)
[ -d "$W/.claude/worktrees/wt3" ] && grep -q "wt3.*idle=no" <<< "$out" \
    && ok "10i the reaper holds off a worktree a Codex session is in" || bad "10i: $out"
kill "$GP" 2>/dev/null; wait "$GP" 2>/dev/null
mv "$CODEX_HOME" "$CODEX_HOME.off"
out=$(cd "$R" && CADENCE_AGENTS="claude,codex" PYTHONPATH="$S" python3 -c 'import agent_sessions as A; print(A.live().blind, A.history_dirs(".").blind)')
grep -q "^\[\] .*codex transcripts: no .*/codexhome" <<< "$out" \
    && ok "10j agents lists codex and there is no CODEX_HOME: cannot see its past sessions; the processes show the live ones" || bad "10j: $out"
mkdir -p "$CODEX_HOME"
out=$(cd "$R" && CADENCE_AGENTS="claude,codex" PYTHONPATH="$S" python3 -c 'import agent_sessions as A; h = A.history_dirs("."); print(h.blind, [i for i in h.items if i[0] == "codex"])')
[ "$out" = "[] []" ] && ok "10k a CODEX_HOME with no sessions/ yet: empty, not blind" || bad "10k: $out"
rm -rf "$CODEX_HOME"; mv "$CODEX_HOME.off" "$CODEX_HOME"
# an unreadable day dir, sessions/ or rollout is blind, never "never ran" (glob() would swallow it)
for target in "$CS" "$CODEX_HOME/sessions" "$CS/rollout-$STAMP-$CID.jsonl"; do
    chmod 000 "$target"
    if [ -r "$target" ]; then
        ok "10l unreadable $(basename "$target"): skipped (running as root)"
    else
        # asked of a repo with no session: one that is found still says "ran", and which are found turns on the ids' order
        out=$(cd "$R2" && CADENCE_AGENTS=codex PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; print(A.ever_ran(sys.argv[1]), A.history_dirs(sys.argv[1]).blind)' "$TMP/neverran")
        grep -q "^None .*codex transcripts: .*unreadable" <<< "$out" \
            && ok "10l unreadable $(basename "$target"): blind, not empty" || bad "10l $(basename "$target"): $out"
    fi
    chmod u+rwx "$target"
done
chmod 644 "$CS/rollout-$STAMP-$CID.jsonl"

# --- 11) the Grok Build backend (TD-252): a fixture GROK_HOME in the shapes read off grok 1.0.77
export GROK_HOME="$TMP/grokhome"; GS="$GROK_HOME/sessions"; mkdir -p "$GS"
# GID and PGID are in rows a running stand-in is named by, so they are this run's own, as CID is
GID=$(python3 -c 'import uuid; print(uuid.uuid4())'); PGID=$(python3 -c 'import uuid; print(uuid.uuid4())')
TS=$(date -u +%s); CREATED=$(date -u +%Y-%m-%dT%H:%M:%S.341299772Z)
enc() { python3 -c 'import sys, urllib.parse as u; print(u.quote(sys.argv[1], safe=""))' "$1"; }
gsession() {  # uuid cwd first-user reply [group dir name]
    local d="$GS/${5:-$(enc "$2")}/$1"; mkdir -p "$d"
    printf '{"created_at":"%s","last_active_at":"%s","session_summary":"","num_messages":1,"current_model_id":"grok-4.7","grok_home":"%s"}\n' "$CREATED" "$CREATED" "$GROK_HOME" > "$d/summary.json"
    { printf '{"timestamp":%s,"method":"_x.ai/session/update","params":{"sessionId":"%s","update":{"sessionUpdate":"hook_execution"}}}\n' "$TS" "$1"
      printf '{"timestamp":%s,"method":"session/update","params":{"sessionId":"%s","update":{"sessionUpdate":"user_message_chunk","content":{"type":"text","text":"%s"}}}}\n' "$TS" "$1" "$3"
      printf '{"timestamp":%s,"method":"session/update","params":{"sessionId":"%s","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"%s"}}}}\n' "$TS" "$1" "$4"
      printf '{"timestamp":%s,"method":"session/update","params":{"sessionId":"%s","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":" (cont.)"}}}}\n' "$TS" "$1"
    } > "$d/updates.jsonl"
}
gsession "$GID" "$R" "fix the ledger from grok" "done from grok"
gsession 01a1de5e-0000-7000-8000-000000000002 "$R/.claude/worktrees/gw1" "in a grok worktree" "ok"
gsession 01a1de5e-0000-7000-8000-000000000003 /elsewhere "grok elsewhere" "no"
# a long cwd: a slug and a hash for the group's name, the path in its .cwd file
gsession 01a1de5e-0000-7000-8000-000000000004 "$R/.claude/worktrees/gw2" "a long-named group" "ok" "gw2-slug-0123abcd"
echo "$R/.claude/worktrees/gw2" > "$GS/gw2-slug-0123abcd/.cwd"
touch -d '1 minute ago' "$GS"/*/*
out=$(cd "$R" && CADENCE_AGENTS="claude,grok" python3 "$S/list_sessions.py" --repo "$R" 2>&1)
grep -q "^● $GID" <<< "$out" && grep -q "started: fix the ledger from grok" <<< "$out" \
    && grep -q "ended:   done from grok (cont.)" <<< "$out" && grep -q "resume:  GROK_HOME=$GROK_HOME grok --resume $GID" <<< "$out" \
    && ok "11a list_sessions: a Grok session found by its group's cwd, its chunks joined, its resume line" || bad "11a: $out"
grep -qF "[$R/.claude/worktrees/gw1]" <<< "$out" && grep -q "a long-named group" <<< "$out" && ! grep -q "grok elsewhere" <<< "$out" \
    && ok "11b list_sessions: the worktrees' Grok sessions (a .cwd group too), another cwd's left out" || bad "11b: $out"
R3="$TMP/repo3"; mkdir -p "$R3"; gsession 01a1de5e-0000-7000-8000-000000000005 "$R3/sub" "in a subdir" "ok"
[ "$(cd "$R3" && CADENCE_AGENTS=grok PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; print(A.ever_ran(sys.argv[1]))' "$R3")" = True ] \
    && ok "11c ever_ran: a Grok session from a subdirectory of the repo counts" || bad "11c"
[ "$(PYTHONPATH="$S" python3 -c 'import agent_sessions as A; print(A.resume_hint("u", "grok"))')" = "grok --resume u" ] \
    && ok "11d resume_hint: grok's" || bad "11d"
! grep -q "Grok Build's session files have moved on" <<< "$(hook)" && ok "11e the canary is quiet on the shapes read" || bad "11e: $(hook)"
mkdir -p "$GS/no-cwd-here/01a1de5e-0000-7000-8000-000000000006"; touch -d '1 minute ago' "$GS/no-cwd-here"/*
grep -q "Grok Build's session files have moved on" <<< "$(hook)" \
    && ok "11e' the canary names a group with no cwd and a session with no summary.json" || bad "11e': $(hook)"
rm -rf "$GS/no-cwd-here"
# live: a process named grok (python3 under that name) and a grok child in the same cwd (folded
# in); one started with --cwd (and --cwd=, relative) counts where it says; one by the binary's
# own name (comm grok-linux-x86_) counts; `grok leader …` is a tool, no session; a leader
# (`grok agent leader`) makes the answer blind. That one is no process: the command line of a running stand-in
# is read as a leader's, in this run's look alone, since a running leader blinds every look on the machine (TD-532).
ln -s "$(command -v python3)" "$NB/grok"; ln -s "$(command -v python3)" "$NB/grok-linux-x86_64"
cat > "$NB/grok-main.py" <<'PY'
import os, subprocess, sys, time
pidfile = os.environ.pop("PIDFILE")  # the first of a pair writes it: the one active_sessions.json's row names
if not any(a in ("child", "--cwd", "list") or a.startswith("--cwd=") for a in sys.argv[1:]):
    subprocess.Popen([os.path.join(os.path.dirname(__file__), "grok"), __file__, "child"],
                     env={**os.environ, "PIDFILE": os.devnull})  # returns once the child has exec'd
with open(pidfile, "w") as f:  # last: started() reads it as "the process, and its child, are up"
    time.sleep(float(os.environ.get("PIDDELAY", 0)))
    f.write(str(os.getpid()))
time.sleep(300)
PY
mkdir -p "$TMP/elsewhere/sub" "$TMP/tooldir" "$R/.claude/worktrees/gw3" "$R/.claude/worktrees/gw5"
cp "$NB/grok-main.py" "$TMP/tooldir/leader"
(cd "$R" && PIDFILE="$TMP/gp1" exec timeout 300 "$NB/grok" "$NB/grok-main.py") & GP=$!
(cd "$TMP/elsewhere" && PIDFILE="$TMP/gp2" exec timeout 300 "$NB/grok" "$NB/grok-main.py" --cwd "$R/.claude/worktrees/gw3") & GP2=$!
(cd "$TMP/elsewhere" && PIDFILE="$TMP/gp3" exec timeout 300 "$NB/grok" "$NB/grok-main.py" --cwd=sub) & GP3=$!
(cd "$R/.claude/worktrees/gw5" && PIDFILE="$TMP/gp4" exec timeout 300 "$NB/grok-linux-x86_64" "$NB/grok-main.py" child) & GP4=$!
(cd "$TMP/tooldir" && PIDFILE="$TMP/gp5" exec timeout 300 "$NB/grok" leader list) & GP5=$!
started "$TMP/gp1" "$TMP/gp2" "$TMP/gp3" "$TMP/gp4" "$TMP/gp5"
# as_leaders(pids): from here on this one python process reads those pids' command lines as a leader's
cat > "$TMP/fakeleader.py" <<'PY'
import agent_sessions as A
def as_leaders(pids):
    argv = A._grok_argv
    A._grok_argv = lambda pid: ["grok", "agent", "leader"] if pid in pids else argv(pid)
    procs, leaders = A._grok_procs()
    assert all(p in leaders and p not in procs for p in pids), f"{pids} not read as leaders"
PY
# gl [pid]: with a pid, that process's command line is read as a leader's. A real grok on the host adds its own home, whose
# rows are not this run's, and may be a leader: only the fixture's count, any of its stand-ins read as a leader among them
cat > "$TMP/gl.py" <<'PY'
import sys, agent_sessions as A
from fakeleader import as_leaders
tmp, led = sys.argv[1], [int(p) for p in sys.argv[2:]]
mine = [int(open(f"{tmp}/gp{i}").read()) for i in range(1, 6)]
as_leaders(led)
s = A.live()
def ours(b):
    if "a leader (pid" in b:
        return any(f"(pid {p})" in b for p in mine)
    return "active_sessions.json" not in b or tmp in b
print(sorted((x["tool"], x["cwd"]) for x in s.items if x["tool"] == "grok" and x["cwd"].startswith(tmp)), "|", [b for b in s.blind if ours(b)])
PY
gl() { (cd "$R" && CADENCE_AGENTS="claude,grok" PYTHONPATH="$S" python3 "$TMP/gl.py" "$TMP" "$@"); }
out=$(gl)
[ "$out" = "[('grok', '$TMP/elsewhere/sub'), ('grok', '$R'), ('grok', '$R/.claude/worktrees/gw3'), ('grok', '$R/.claude/worktrees/gw5')] | []" ] \
    && ok "11f live(): a Grok session (its child folded in), --cwd and --cwd= ones, one by the binary's name, no tool" || bad "11f: $out"
out=$(cd "$R" && echo '{"session_id":"me","cwd":"'"$R"'"}' | CADENCE_AGENTS="claude,grok" python3 "$S/check_anchor.py" --hook 2>&1)
grep -q "ANCHOR CONFLICT" <<< "$out" && grep -q "grok session grok:" <<< "$out" \
    && ok "11g the anchor guard reports a Grok session in the main checkout" || bad "11g: $out"
lead=$(cat "$TMP/gp4"); out=$(gl "$lead")
grep -q "grok sessions: a leader (pid $lead) is running" <<< "$out" && ! grep -qF "'$R/.claude/worktrees/gw5'" <<< "$out" \
    && ok "11m a running leader: cannot see, and it is no session" || bad "11m: $out"
kill "$GP" "$GP2" "$GP3" "$GP4" "$GP5" 2>/dev/null; wait "$GP" "$GP2" "$GP3" "$GP4" "$GP5" 2>/dev/null
out=$(PYTHONPATH="$S" python3 -c 'import agent_sessions as A; print([A._grok_role(a) for a in (["grok", "-p", "leader"], ["grok", "agent", "leader"], ["grok", "leader", "list"], ["grok", "agent", "stdio"])])')
[ "$out" = "['session', 'leader', 'tool', 'session']" ] && ok "11n a prompt that is the word leader is a session" || bad "11n: $out"
# grok's own list of open sessions: a row naming no process /proc shows is blind; an empty list is not.
# "No grok process" is pinned by stubbing the scan, never by hoping the machine runs none: a real
# grok session on the host running the suite made 11o fail in a precheck (TD-276's #230).
gn() { CADENCE_AGENTS="claude,grok" PYTHONPATH="$S" python3 -c 'import agent_sessions as A; A._grok_argv = lambda pid: None; s, b = A.grok_live(); print(s, "|", b)'; }
# A row is {session_id, pid, pid_start, cwd, opened_at}, as read on a live TUI (TD-278).
grow() {  # session-id pid pid-start cwd: one active_sessions.json row
    printf '{"session_id":"%s","pid":%s,"pid_start":%s,"cwd":"%s","opened_at":"%s"}' "$1" "$2" "$3" "$4" "$CREATED"; }
pstart() { awk '{sub(/.*\) /, ""); print $20}' "/proc/$1/stat"; }
echo "[$(grow 01a1de5e-dead-7000-8000-000000000001 999999999 1 "$R")]" > "$GROK_HOME/active_sessions.json"
grep -q "active_sessions.json lists session 01a1de5e-dead-7000-8000-000000000001 (pid 999999999), which /proc does not show running" <<< "$(gn)" \
    && ok "11o active_sessions.json names a session /proc cannot find: cannot see" || bad "11o: $(gn)"
echo '[{"id":"x"}]' > "$GROK_HOME/active_sessions.json"
grep -q "active_sessions.json holds a row naming no pid and pid_start" <<< "$(gn)" && ok "11o' a row in another shape: cannot see" || bad "11o': $(gn)"
echo '{}' > "$GROK_HOME/active_sessions.json"
grep -q "active_sessions.json is not a list of open sessions" <<< "$(gn)" && ok "11o'' a file that is not a list: cannot see" || bad "11o'': $(gn)"
echo '[]' > "$GROK_HOME/active_sessions.json"
[ "$(gn)" = "[] | []" ] && ok "11p an empty active_sessions.json and no process: nobody" || bad "11p: $(gn)"
# a live session its home's row names (pid and pid_start) has the row's id and cwd, so it matches its
# transcript; the pair's child folds in; a row naming the pid with another start (a reused pid) is blind
# (its pid file stays empty for 3 s, as on a busy machine: TD-304). The process's own home is another, so that no other
# run on the machine reads these rows: a blind one would stop its reaper (TD-532)
rm -f "$TMP/grok.pid"; (cd "$R" && GROK_HOME="$TMP/quiet-grok" PIDDELAY=3 PIDFILE="$TMP/grok.pid" exec timeout 300 "$NB/grok" "$NB/grok-main.py") & GP=$!
started "$TMP/grok.pid"; GPID=$(cat "$TMP/grok.pid")
echo "[$(grow "$GID" "$GPID" "$(pstart "$GPID")" "$R")]" > "$GROK_HOME/active_sessions.json"
gi() { (cd "$R" && CADENCE_AGENTS="claude,grok" PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; s, b = A.grok_live(); print(sorted((x["id"], x["cwd"]) for x in s if x["cwd"].startswith(sys.argv[1])), "|", [x for x in b if sys.argv[1] in x])' "$TMP"); }
[ "$(gi)" = "[('$GID', '$R')] | []" ] && ok "11r a live Grok session takes its id and cwd from its active_sessions.json row" || bad "11r: $(gi)"
out=$(cd "$R" && echo '{"session_id":"me","cwd":"'"$R"'"}' | CADENCE_AGENTS="claude,grok" python3 "$S/check_anchor.py" --hook 2>&1)
grep -q "grok session ${GID:0:8} " <<< "$out" && ok "11r' the anchor guard names the Grok session by its real id" || bad "11r': $out"
# one TUI may hold several sessions: every row of the process counts, and /proc's cwd stays with them
echo "[$(grow "$GID" "$GPID" "$(pstart "$GPID")" "$R/.claude/worktrees/gw7"),$(grow second "$GPID" "$(pstart "$GPID")" "$R/.claude/worktrees/gw8")]" > "$GROK_HOME/active_sessions.json"
[ "$(gi)" = "[('$GID', '$R/.claude/worktrees/gw7'), ('grok:$GPID', '$R'), ('second', '$R/.claude/worktrees/gw8')] | []" ] \
    && ok "11r'' two rows on one process: both sessions, and the process's own directory beside them" || bad "11r'': $(gi)"
echo "[$(grow "$GID" "$GPID" 1 "$R")]" > "$GROK_HOME/active_sessions.json"
grep -q "^\[('grok:$GPID', '$R')\] | \[.*lists session $GID (pid $GPID), which /proc does not show running" <<< "$(gi)" \
    && ok "11s a row naming a reused pid (another start): the process is grok:<pid>, the row blind" || bad "11s: $(gi)"
kill "$GP" 2>/dev/null; wait "$GP" 2>/dev/null
rm "$GROK_HOME/active_sessions.json"
# a ShiftLead profile's grok runs with its own GROK_HOME: its transcripts and its open-session row are read
# there while it runs, beside the default home's; once it quits, only the machine's grok-homes names it (TD-301, 11v)
PH="$TMP/profilehome"; GS0="$GS"; GS="$PH/sessions"
gsession "$PGID" "$R/.claude/worktrees/gw6" "from a profile" "ok"; GS="$GS0"
# gh6 [pid]: with a pid, that process's command line is read as a leader's, in this run's look alone (as gl does, above)
cat > "$TMP/gh6.py" <<'PY'
import sys, agent_sessions as A
from fakeleader import as_leaders
tmp, led = sys.argv[1], [int(p) for p in sys.argv[2:]]
as_leaders(led)
h = A.history_dirs(".")
print([b for b in h.blind if tmp in b], [str(i[1]) for i in h.items if i[0] == "grok" and i[2] == "gw6"])
PY
gh6() { (cd "$R" && CADENCE_AGENTS="claude,grok" PYTHONPATH="$S" python3 "$TMP/gh6.py" "$TMP" "$@"); }
[ "$(gh6)" = "[] []" ] && ok "11t a profile's home with no grok running: not read" || bad "11t: $(gh6)"
mkdir -p "$R/.claude/worktrees/gw6"; rm -f "$TMP/grok.pid"
(cd "$R/.claude/worktrees/gw6" && GROK_HOME="$PH" PIDFILE="$TMP/grok.pid" exec timeout 300 "$NB/grok" "$NB/grok-main.py" child) & GP=$!
started "$TMP/grok.pid"; GPID=$(cat "$TMP/grok.pid")
# every run on the machine that lists grok reads this home: the rows are put there whole, and go before the process does
echo "[$(grow "$PGID" "$GPID" "$(pstart "$GPID")" "$R/.claude/worktrees/gw6")]" > "$PH/rows"; mv "$PH/rows" "$PH/active_sessions.json"
[ "$(gh6)" = "[] ['$PH/sessions/$(enc "$R/.claude/worktrees/gw6")']" ] \
    && ok "11t' a running grok's own GROK_HOME (from /proc/<pid>/environ): its transcripts are read" || bad "11t': $(gh6)"
[ "$(gi)" = "[('$PGID', '$R/.claude/worktrees/gw6')] | []" ] \
    && ok "11t'' and its open-session row there gives it its id" || bad "11t'': $(gi)"
out=$(cd "$R" && CADENCE_AGENTS="claude,grok" python3 "$S/list_sessions.py" --repo "$R" 2>&1)
grep -q "started: from a profile" <<< "$out" && ok "11t''' list_sessions shows the profile's session" || bad "11t''': $out"
# a leader's own home is read too, though the leader is no session: the sessions it held are history there (TD-535)
[ "$(gh6 "$GPID")" = "[] ['$PH/sessions/$(enc "$R/.claude/worktrees/gw6")']" ] \
    && ok "11t4 a running leader's own GROK_HOME: its transcripts are read" || bad "11t4: $(gh6 "$GPID")"
# the live look reads the list of open sessions there as well. Which homes it asks for is looked at, not a bad row put
# there: that would blind every other run on the machine (TD-532)
out=$(cd "$R" && CADENCE_AGENTS="claude,grok" PYTHONPATH="$S:$TMP" python3 - "$PH" "$GPID" <<'PY'
import sys, agent_sessions as A
from fakeleader import as_leaders
as_leaders([int(sys.argv[2])])
asked, rows = [], A._grok_open_rows
A._grok_open_rows = lambda homes: (asked.extend(map(str, homes)), rows(homes))[1]
A.grok_live()
print(asked.count(sys.argv[1]))
PY
)
[ "$out" = 1 ] && ok "11t5 a running leader's own GROK_HOME: its list of open sessions is read" || bad "11t5: $out"
rm "$PH/active_sessions.json"
kill "$GP" 2>/dev/null; wait "$GP" 2>/dev/null
# a process's home: GROK_HOME (a relative one from its cwd), else HOME/.grok
mkdir -p "$TMP/rel"; rm -f "$TMP/grok.pid"
(cd "$TMP/rel" && GROK_HOME=gh PIDFILE="$TMP/grok.pid" exec timeout 300 "$NB/grok" "$NB/grok-main.py" child) & GP=$!
rm -f "$TMP/grok2.pid"; (cd "$TMP/rel" && unset GROK_HOME && HOME="$TMP/rel" PIDFILE="$TMP/grok2.pid" exec timeout 300 "$NB/grok" "$NB/grok-main.py" child) & GP2=$!
started "$TMP/grok.pid" "$TMP/grok2.pid"
out=$(PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; print(A._grok_proc_home(int(sys.argv[1])), A._grok_proc_home(int(sys.argv[2])))' "$(cat "$TMP/grok.pid")" "$(cat "$TMP/grok2.pid")")
ln -s "$GROK_HOME" "$TMP/rel/.grok"
out2=$(TMP_REL="$TMP/rel/.grok" PYTHONPATH="$S" python3 -c 'import agent_sessions as A; print([str(h) for h in A.grok_homes()].count(A.os.environ["GROK_HOME"]), [str(h) for h in A.grok_homes()].count(A.os.environ["TMP_REL"]))' 2>&1)
rm "$TMP/rel/.grok"
[ "$out" = "$TMP/rel/gh $TMP/rel/.grok" ] && ok "11u a process's Grok home: a relative GROK_HOME from its cwd, else HOME/.grok" || bad "11u: $out"
[ "$out2" = "1 0" ] && ok "11u' a process's home that links to the default home is read once" || bad "11u': $out2"
kill "$GP" "$GP2" 2>/dev/null; wait "$GP" "$GP2" 2>/dev/null
# a process whose home is not there (no HOME/.grok yet) holds no history, and hides no other home's
mkdir -p "$TMP/nohome"; rm -f "$TMP/grok.pid"
(cd "$TMP/nohome" && unset GROK_HOME && HOME="$TMP/nohome" PIDFILE="$TMP/grok.pid" exec timeout 300 "$NB/grok" "$NB/grok-main.py" child) & GP=$!
started "$TMP/grok.pid"
out=$(cd "$R" && CADENCE_AGENTS="claude,grok" PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; h = A.history_dirs("."); print([b for b in h.blind if sys.argv[1] in b], any(i[0] == "grok" for i in h.items), A.ever_ran("."))' "$TMP/nohome")
[ "$out" = "[] True True" ] && ok "11u'' a running grok whose home is not there: the other homes' history stands" || bad "11u'': $out"
kill "$GP" 2>/dev/null; wait "$GP" 2>/dev/null
# TD-301: grok-homes in the machine's cadence.toml names the profiles' homes, read with no grok running: a
# path, a ~/ path or a glob. Stubbing the process scan pins "no grok running" whatever the host runs.
MT="$AGENT_CADENCE_REG_DIR/cadence.toml"; R4="$TMP/repo4"; mkdir -p "$R4" "$TMP/emptyrepo" "$HOME/.config/grok-a" "$HOME/.config/grok-b"
GS="$HOME/.config/grok-b/sessions"; gsession 01a1de5e-0000-7000-8000-000000000008 "$R4" "from a quit profile" "ok"; GS="$GS0"
touch "$HOME/.config/grok-file"
cat > "$TMP/gq.py" <<'PY'
import sys, agent_sessions as A
A._grok_argv = lambda pid: None
h = A.history_dirs(sys.argv[1])
print(A.ever_ran(sys.argv[1]), len([i for i in h.items if i[0] == "grok"]), [b for b in h.blind if b.startswith("grok")])
PY
gq() { (cd "$1" && CADENCE_AGENTS="${2:-grok}" PYTHONPATH="$S" python3 "$TMP/gq.py" "$1" 2>&1); }
rm -f "$MT"
[ "$(gq "$R4")" = "False 0 []" ] && ok "11v grok-homes unset: a quit profile's sessions are not seen" || bad "11v: $(gq "$R4")"
f11v=0
for homes in '"~/.config/grok-*"' '"~/.config/grok-b"' "\"$HOME/.config/grok-b/\"" '"~/.config/grok-*", "~/.config/grok-b"'; do
    echo "grok-homes = [$homes]" > "$MT"
    [ "$(gq "$R4")" = "True 1 []" ] || { bad "11v' $homes: $(gq "$R4")"; f11v=1; }
done
[ "$f11v" = 0 ] && ok "11v' grok-homes (a glob, ~/, absolute, one home named twice): ever_ran and history_dirs count it once"
echo 'grok-homes = ["~/.config/grok-*"]' > "$MT"
out=$(cd "$R4" && CADENCE_AGENTS="claude,grok" python3 "$S/list_sessions.py" --repo "$R4" 2>&1)
grep -q "started: from a quit profile" <<< "$out" && ok "11v'' list_sessions shows the quit profile's session" || bad "11v'': $out"
[ "$(gq "$TMP/emptyrepo")" = "False 0 []" ] && ok "11v3 a repo no home holds a session of: never ran, not blind" || bad "11v3: $(gq "$TMP/emptyrepo")"
# an entry where nothing is, or a value that cannot be read: cannot see, and the homes that are read still count
f11w=0
ln -s "$TMP/not-there" "$HOME/.config/dangling"
for line in 'grok-homes = ["~/.config/grok-gone", "~/.config/grok-b"]' 'grok-homes = ["~/.config/dangling", "~/.config/grok-b"]' 'grok-homes = ["~/.config/nope-*", "~/.config/grok-b"]'; do
    echo "$line" > "$MT"
    grep -q "^True 1 \['grok transcripts: grok-homes names .*no directory is there'\]" <<< "$(gq "$R4")" \
        && grep -q "^None 0 \['grok transcripts: grok-homes names" <<< "$(gq "$TMP/emptyrepo")" \
        && [ "$(gq "$TMP/emptyrepo" claude | cut -d' ' -f2-)" = "0 []" ] || { bad "11w $line: $(gq "$R4") / $(gq "$TMP/emptyrepo")"; f11w=1; }
done
# a file where a home should be: blind, by name
echo 'grok-homes = ["~/.config/grok-file", "~/.config/grok-b"]' > "$MT"
grep -q "^True 1 \['grok transcripts: .*/grok-file unreadable" <<< "$(gq "$R4")" || { bad "11w a file: $(gq "$R4")"; f11w=1; }
[ "$f11w" = 0 ] && ok "11w an entry that names no directory: blind where grok is listed, and the other homes still read"
echo 'grok-homes = "~/.config/grok-b"' > "$MT"
grep -q "^None 0 \[.*the grok-homes setting could not be read (.*grok-homes must be an array" <<< "$(gq "$R4")" \
    && ok "11w' a malformed grok-homes: cannot see, never 'never ran'" || bad "11w': $(gq "$R4")"
rm -f "$MT" "$HOME/.config/grok-file"
# a long-named group whose .cwd is gone could be anyone's: blind, never "never ran"
mv "$GS/gw2-slug-0123abcd/.cwd" "$TMP/cwd.off"
out=$(cd "$R3" && CADENCE_AGENTS=grok PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; print(A.ever_ran(sys.argv[2]), A.ever_ran(sys.argv[1]), A.history_dirs(sys.argv[2]).blind)' "$R3" "$TMP/emptyrepo")
grep -q "^None True .*grok transcripts: .*gw2-slug-0123abcd names no working directory" <<< "$out" \
    && ok "11q a group with no .cwd: blind, not empty; a session found elsewhere still counts" || bad "11q: $out"
mv "$TMP/cwd.off" "$GS/gw2-slug-0123abcd/.cwd"
# the reaper: a landed worktree with a Grok session in it is not idle
( cd "$W" && git worktree add -q -b wt4 .claude/worktrees/wt4 origin/main
  ( cd .claude/worktrees/wt4 && echo z >> b.txt && git commit -qam z )
  git merge -q --squash wt4 >/dev/null && git commit -qm "wt4 (#4)" && git push -q origin main && git fetch -q origin )
rm -f "$TMP/grok.pid"; (cd "$W/.claude/worktrees/wt4" && PIDFILE="$TMP/grok.pid" exec timeout 300 "$NB/grok" "$NB/grok-main.py" child) & GP=$!
started "$TMP/grok.pid"
out=$(cd "$W" && CADENCE_AGENTS="claude,grok" scripts/reap_worktrees.sh --reap 2>&1)
[ -d "$W/.claude/worktrees/wt4" ] && grep -q "wt4.*idle=no" <<< "$out" \
    && ok "11h the reaper holds off a worktree a Grok session is in" || bad "11h: $out"
kill "$GP" 2>/dev/null; wait "$GP" 2>/dev/null
mv "$GROK_HOME" "$GROK_HOME.off"
out=$(cd "$R" && CADENCE_AGENTS="claude,grok" PYTHONPATH="$S" python3 -c 'import agent_sessions as A; print(A.live().blind, A.history_dirs(".").blind)')
! grep -q "grok sessions: no " <<< "$out" && grep -q "grok transcripts: no .*/grokhome" <<< "$out" \
    && ok "11i agents lists grok and there is no GROK_HOME: cannot see its past sessions; the processes show the live ones" || bad "11i: $out"
mkdir -p "$GROK_HOME"
out=$(cd "$R" && CADENCE_AGENTS="claude,grok" PYTHONPATH="$S" python3 -c 'import agent_sessions as A; h = A.history_dirs("."); print(h.blind, [i for i in h.items if i[0] == "grok"])')
[ "$out" = "[] []" ] && ok "11j a GROK_HOME with no sessions/ yet: empty, not blind" || bad "11j: $out"
rm -rf "$GROK_HOME"; mv "$GROK_HOME.off" "$GROK_HOME"
# an unreadable GROK_HOME, sessions/, group or session is blind, never "never ran"
G3="$GS/$(enc "$R3/sub")"
for target in "$GROK_HOME" "$GS" "$G3" "$G3/01a1de5e-0000-7000-8000-000000000005"; do
    chmod 000 "$target"
    if [ -r "$target" ]; then
        ok "11k unreadable $(basename "$target"): skipped (running as root)"
    else
        out=$(cd "$R3" && CADENCE_AGENTS=grok PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; print(A.ever_ran(sys.argv[1]))' "$R3")
        [ "$out" = None ] && ok "11k unreadable $(basename "$target"): blind, not empty" || bad "11k $(basename "$target"): $out"
    fi
    chmod u+rwx "$target"
done
unset GROK_HOME

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
