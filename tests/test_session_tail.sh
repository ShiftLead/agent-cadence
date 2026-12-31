#!/usr/bin/env bash
# TD-510: list_sessions.py --tail (session_tail.py), what the deep sweep reads of a past session:
# its last messages WHOLE and the steps its tool kept, from a session of each tool. A fixture
# session of each ends with a long message whose last words are the unfinished step, which the
# blurbs cut off. Offline: HOME is a temp dir. The Gemini and Grok shapes were read off live runs
# (0.68.0, 1.0.92) on 2026-12-31; Codex's plan call was not seen live.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
unset CLAUDE_CONFIG_DIR CLAUDECODE CADENCE_AGENTS CODEX_HOME GROK_HOME
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$DC/files/scripts"
TMP=$(mktemp -d)
trap 'chmod -R u+rwx "$TMP"; rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME" "$AGENT_CADENCE_REG_DIR"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
R="$TMP/repo"; git init -q -b main "$R"; git -C "$R" commit -q --allow-empty -m init

cat > "$TMP/fixtures.py" <<'PY'
import json, os, sys, urllib.parse
from datetime import datetime, timezone
from pathlib import Path
sys.path.insert(0, sys.argv[2])
from agent_sessions import munge
repo, home = sys.argv[1], Path.home()
now = datetime.now(timezone.utc)
iso, epoch = now.strftime("%Y-%m-%dT%H:%M:%S.000Z"), int(now.timestamp())

def write(path, rows):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("".join(json.dumps(r, separators=(",", ":")) + "\n" for r in rows) + '{"half a li')

def last(tool):  # far past the blurb's 160 characters, over two lines
    return f"{tool} closing report. " + "All of this is done. " * 20 + f"\n● Next step, held for your review: {tool} migration"

# Claude Code: tasks, a TodoWrite, a refused reply
def cl(kind, content, **kw):
    return {"type": kind, "timestamp": iso, "message": {"content": content}, **kw}
def use(i, name, **args):
    return cl("assistant", [{"type": "tool_use", "id": i, "name": name, "input": args}])
def res(i, text, **kw):
    err = kw.pop("is_error", False)
    return cl("user", [{"type": "tool_result", "tool_use_id": i, "content": text, "is_error": err}], **kw)
write(home / ".claude/projects" / munge(Path(repo)) / "c1a0de00-0000-0000-0000-000000000001.jsonl", [
    cl("user", "claude first prompt"), cl("assistant", [{"type": "text", "text": "an early reply"}]),
    cl("user", "skill text", isMeta=True), cl("assistant", [{"type": "text", "text": "a side agent"}], isSidechain=True),
    use("t1", "TaskCreate", subject="claude step one"), res("t1", "Task #1 created successfully", toolUseResult={"task": {"id": "1"}}),
    use("t2", "TaskCreate", subject="claude step two"), res("t2", "Task #2 created successfully: claude step two"),
    use("t3", "TaskCreate", subject="claude refused step"), res("t3", "no", is_error=True),
    use("t4", "TaskCreate", subject="claude deleted step"), res("t4", "Task #4 created successfully"),
    use("t5", "TaskUpdate", taskId="1", status="completed"), use("t6", "TaskUpdate", taskId="2", status="in_progress"),
    use("t7", "TaskUpdate", taskId="4", status="deleted"),
    use("t8", "TodoWrite", todos=[{"content": "claude todo", "status": "pending"}]),
    cl("assistant", [{"type": "text", "text": last("claude")}, {"type": "text", "text": "second block"}]),
    cl("user", "<command-name>/clear</command-name>"), cl("user", "claude last prompt"),
    cl("assistant", [{"type": "text", "text": "usage limit reached"}], isApiErrorMessage=True)])

# Gemini CLI: a message written again under its id, a patch, a rewind of the unanswered prompt
gm = {"id": "g2", "timestamp": iso, "type": "gemini", "content": ""}
write(home / ".gemini/tmp/repo/chats/session-a-1.jsonl", [
    {"sessionId": "6e000000-0000-0000-0000-000000000001", "startTime": iso, "lastUpdated": iso, "kind": "main"},
    {"id": "p", "type": "user", "content": [{"text": "<session_context>\nThis is the Gemini CLI."}]},
    {"id": "u", "type": "user", "content": [{"text": "gemini first prompt"}]},
    {"id": "g1", "type": "gemini", "content": "gemini before the patch"},
    {"$patch": {"updates": [{"id": "g1", "content": [{"text": "gemini thinking", "thought": True}, {"text": "gemini patched"}]}]}},
    gm, {**gm, "content": last("gemini")},
    {**gm, "content": last("gemini"), "toolCalls": [{"id": "x", "name": "write_todos", "args": {"todos": [
        {"description": "gemini step one", "status": "completed"}, {"description": "gemini step two", "status": "pending"}]}}]},
    {"id": "r", "type": "user", "content": [{"functionResponse": {"id": "x"}}]},
    {"id": "i", "type": "info", "content": "update available"},
    {"id": "u2", "type": "user", "content": [{"text": "gemini unanswered prompt"}]},
    {"id": "e", "type": "error", "content": "gemini quota error"}, {"$rewindTo": "u2"}])
(home / ".gemini/tmp/repo/.project_root").write_text(repo)

# Codex: a plan replaced by a later one, the closing message written twice, an error
def cx(kind, **p):
    return {"timestamp": iso, "type": kind, "payload": p}
def msg(role, text):
    return cx("response_item", type="message", role=role, content=[{"type": "x", "text": text}])
def plan(*steps):
    return cx("response_item", type="function_call", name="update_plan",
              arguments=json.dumps({"plan": [{"step": s, "status": st} for s, st in steps]}))
def rollout(n, *rows):
    sid = f"0c000000-0000-0000-0000-00000000000{n}"
    write(home / ".codex/sessions/2026/01/01" / f"rollout-2026-01-01T00-00-00-{sid}.jsonl",
          [cx("session_meta", id=sid, timestamp=iso, cwd=repo), *rows])
rollout(1, msg("user", "# AGENTS.md instructions for x"), msg("user", "codex first prompt"),
        plan(("codex old step", "pending")), plan(("codex step one", "completed"), ("codex step two", "in_progress")),
        msg("assistant", last("codex")), cx("event_msg", type="task_complete", last_agent_message=last("codex")),
        cx("event_msg", type="error", message="codex usage error"), cx("event_msg", type="turn_aborted", reason="interrupted"))
rollout(2, msg("user", "codex code mode"),
        cx("response_item", type="custom_tool_call", name="exec", input='await tools.update_plan({plan: [{step: "codex js step"}]})'))

# Grok Build: a reply in pieces, a plan, a prompt that got only an error
def gk(kind, **u):
    return {"timestamp": epoch, "method": "session/update", "params": {"update": {"sessionUpdate": kind, **u}}}
def chunk(who, text):
    return gk(f"{who}_message_chunk", content={"type": "text", "text": text})
t = last("grok")
d = home / ".grok/sessions" / urllib.parse.quote(repo, safe="") / "96000000-0000-0000-0000-000000000001"
write(d / "updates.jsonl", [
    chunk("user", "grok first prompt"), gk("plan", entries=[{"content": "grok old step", "status": "pending"}]),
    chunk("agent", t[:50]), chunk("agent", t[50:300]), chunk("agent", t[300:]),
    gk("plan", entries=[{"content": "grok step one", "status": "completed"}, {"content": "grok step two", "status": "pending"}]),
    chunk("user", "grok last prompt"), gk("retry_state", type="retrying", reason="grok retrying"),
    gk("retry_state", type="exhausted", reason="grok rate limited"), gk("retry_state", type="failed", message="grok balance exhausted")])
(d / "summary.json").write_text(json.dumps({"created_at": iso}))
PY
python3 "$TMP/fixtures.py" "$R" "$S" || bad "fixtures"
ls_() { (cd "$R" && CADENCE_AGENTS="${AGENTS:-claude,gemini,codex,grok}" python3 "$S/list_sessions.py" "$@" 2>&1); }
block() { awk -v id="$2" '/^● /{on=index($2,id)==1} on' <<< "$1"; }   # one session's lines
has() { local b="$1" w; shift; for w in "$@"; do grep -qF -- "$w" <<< "$b" || { echo "missing: $w"; return 1; }; done; }
hasnt() { local b="$1" w; shift; for w in "$@"; do ! grep -qF -- "$w" <<< "$b" || { echo "there: $w"; return 1; }; done; }
check() { local what="$1" why; shift; if why=$("$@"); then ok "$what"; else bad "$what: $why"; fi; }

# --- 1) each tool: the unfinished step at the end of a long message comes out whole; the blurbs cut it off
out=$(ls_ --tail 5); blurbs=$(ls_)
for t in claude:c1a0de00 gemini:6e000000 codex:0c000000-0000-0000-0000-000000000001 grok:96000000; do
    tool=${t%%:*}; b=$(block "$out" "${t#*:}")
    check "1 $tool: the unfinished step comes out whole" has "$b" "[$tool," "  | ● Next step, held for your review: $tool migration" "$tool closing report."
    check "1 $tool: the blurb alone does not show it" hasnt "$blurbs" "review: $tool migration"
    [ "$(grep -c "$tool closing report" <<< "$b")" = 1 ] && ok "1 $tool: a message is printed once" || bad "1 $tool: once: $b"
done

# --- 2) what each tool's reader takes and leaves
b=$(block "$out" c1a0de00)
check "2a claude: its tasks and todos as they last stood" has "$b" "steps (2 of 3 not done)" "[completed] claude step one" "[in_progress] claude step two" "[pending] claude todo"
check "2b claude: a refused or deleted task, a side agent, harness text: left out" hasnt "$b" "refused step" "deleted step" "a side agent" "skill text" "/clear"
check "2c claude: every text block, and a refused reply is an error" has "$b" "second block" "claude last prompt" "  error:" "usage limit reached"
b=$(block "$out" 6e000000)
check "2d gemini: write_todos' list; the prompt a rewind took back; its error" has "$b" "steps (1 of 2 not done)" "[pending] gemini step two" "user (taken back):" "gemini unanswered prompt" "  error (taken back):" "gemini quota error"
check "2e gemini: a patched message, without the model's thinking" has "$b" "gemini patched"
check "2e' ... and none of what is not said" hasnt "$b" "gemini thinking" "before the patch" "update available" "session_context"
b=$(block "$out" 0c000000-0000-0000-0000-000000000001)
check "2f codex: the last plan, the error, the aborted turn" has "$b" "steps (1 of 2 not done)" "[in_progress] codex step two" "codex usage error" "turn aborted: interrupted"
check "2f' ... not the plan it replaced, nor the preamble" hasnt "$b" "codex old step" "AGENTS.md"
check "2g codex: a plan made in code mode is given as its call" has "$(block "$out" 0c000000-0000-0000-0000-000000000002)" 'codex js step' "[?]"
b=$(block "$out" 96000000)
check "2h grok: the last plan; a prompt that got only an error" has "$b" "steps (1 of 2 not done)" "[pending] grok step two" "grok last prompt" "grok rate limited" "grok balance exhausted"
check "2h' ... not the plan it replaced, nor a retry" hasnt "$b" "grok old step" "grok retrying"

# --- 3) N, the head count, and the counts by tool
[ "$(grep -c '^● ' <<< "$out")" = 5 ] && ok "3a a message line that opens with ● is no session's head" || bad "3a: $out"
b=$(block "$(ls_ --tail 1)" 96000000)
check "3b --tail 1: the last message alone, and how many there are" has "$b" "last 1 of 5 message(s)" "balance exhausted"
check "3b' ... not the one before" hasnt "$b" "rate limited"
check "3c how many of each tool were printed" has "$out" "5 session(s) printed: claude 1, codex 2, gemini 1, grok 1."
o=$(ls_ --tail 1 --limit 1)
check "3d --limit counts each tool's directory, and what it leaves out is said" has "$o" "4 session(s) printed: claude 1, codex 1, gemini 1, grok 1." "Left out by --limit, older ones of a directory: codex 1."
ls_ --tail 0 >/dev/null; [ $? = 2 ] && ok "3e --tail 0 is refused" || bad "3e"
ls_ --tail 3 --format md >/dev/null; [ $? = 2 ] && ok "3f --tail with --format md is refused" || bad "3f"

# --- 4) what was not read is said
o=$(AGENTS=claude,othertool ls_ --tail 1)
check "4a a tool with no backend is named" has "$o" "cannot see othertool transcripts: no backend for othertool"
o=$(cd "$R" && PYTHONPATH="$S" python3 -c 'import session_tail as T; from pathlib import Path; print(*T.tail_lines("claude", Path("/nowhere/x.jsonl"), 3)); print(*T.tail_lines("newtool", Path("/x"), 3))')
[ "$(grep -c "NOT READ" <<< "$o")" = 2 ] && ok "4b a transcript that cannot be read, and a tool with no reader: NOT READ" || bad "4b: $o"
[ "$(PYTHONPATH="$S" python3 -c 'import agent_sessions as A, session_tail as T; print(set(A.BACKENDS) == set(T.READERS))')" = True ] \
    && ok "4c every backend has a reader" || bad "4c"

# --- 5) --mentioning: a session of each tool in another repo, found by the path its command names, printed whole
O="$TMP/other"; git init -q -b main "$O"; git -C "$O" commit -q --allow-empty -m init
printf '%s\n' "$R" > "$AGENT_CADENCE_REG_DIR/repos.txt"
[ "$(ls_ --roster --mentioning "$O" --tail 3 | grep -c '^● ')" = 0 ] && ok "5a none names the other repo yet" || bad "5a"
for f in "$HOME"/.claude/projects/*/*.jsonl "$HOME"/.gemini/tmp/repo/chats/*.jsonl "$HOME"/.codex/sessions/*/*/*/*1.jsonl "$HOME"/.grok/sessions/*/*/updates.jsonl; do
    printf '\n{"tool":{"command":"git -C %s status"}}\n' "$O" >> "$f"
done
o=$(ls_ --roster --mentioning "$O" --tail 3)
check "5b the sessions of all four tools that name it, and their last messages" has "$o" "4 session(s) printed: claude 1, codex 1, gemini 1, grok 1." "via:     names its path" "grok balance exhausted"

# ... and a transcript or a directory that cannot be read is named, with --mentioning too, never left out in silence
CF=$(ls "$HOME"/.claude/projects/*/*.jsonl); GD=$(ls -d "$HOME"/.grok/sessions/*/*/)
chmod 000 "$CF" "$GD"
if [ -r "$CF" ]; then ok "5c, 5d unreadable: skipped (running as root)"; else
    want=("NOT READ: claude $CF: Permission denied" "NOT READ: grok ${GD%/}: Permission denied" "NOT READ: 2, named at the top.")
    check "5c an unreadable transcript, and an unreadable session directory, are named" has "$(ls_ --tail 1)" "${want[@]}"
    check "5d ... with --mentioning" has "$(ls_ --roster --mentioning "$O" --tail 1)" "${want[@]}"
fi
mv "$HOME/.gemini" "$HOME/.grok" "$TMP/"; chmod 700 "$CF" "$GD" 2>/dev/null; chmod 000 "$CF"; mv "$HOME/.codex" "$TMP/"
if [ -r "$CF" ]; then ok "5c' skipped (running as root)"; else
    o=$(ls_ --tail 1); rc=$?; [ $rc = 0 ] && check "5c' the only transcript is unreadable: said, not 'none found'" has "$o" "NOT READ: claude $CF" "0 session(s) printed: none." || bad "5c' rc $rc: $o"
fi
chmod 700 "$CF"; mv "$TMP/.gemini" "$TMP/.grok" "$TMP/.codex" "$HOME/"; chmod 700 "$GD"
CR=$(ls "$HOME"/.codex/sessions/*/*/*/*1.jsonl); chmod 000 "$CR"
[ -r "$CR" ] && ok "5c'' skipped (running as root)" || check "5c'' an unreadable Codex rollout is named where agents does not list codex" has "$(AGENTS=claude ls_ --tail 1)" "NOT READ: codex $CR"
H2="$TMP/home2"; mkdir -p "$H2"; cp -rp "$HOME/.codex" "$H2/" 2>/dev/null; mkdir -p "$H2/.codex/sessions/2026/01/02"; chmod 000 "$H2/.codex/sessions/2026/01/02"; rm -f "$H2"/.codex/sessions/*/*/01/*
if [ -r "$H2/.codex/sessions/2026/01/02" ]; then ok "5c3 skipped (running as root)"; else
    o=$(HOME="$H2" AGENTS=claude ls_ --tail 1); rc=$?
    [ $rc = 0 ] && [ "$(grep -c '^NOT READ: [a-z]' <<< "$o")" = 1 ] && ok "5c3 nothing found and a store unreadable: said, and no tool that is not installed is" || bad "5c3 rc $rc: $o"
fi
chmod 700 "$CR"
[ "$(PYTHONPATH="$S" python3 -c 'import session_tail as T; from pathlib import Path; print(T.unreadable("claude", Path("/"), [Path("/gone.jsonl")]), T.stores_unread())')" = "[] []" ] \
    && ok "5d' a file gone meanwhile, and stores that can be read: nothing to say" || bad "5d'"

# --- 5e) the main listing's flags, limits and days hold in this mode
WT="$(dirname "$CF")--claude-worktrees-w1"; mkdir -p "$WT"
one() { printf '{"type":"user","timestamp":"2026-01-01T00:00:00Z","message":{"content":"%s"}}\n' "$2" > "$WT/$1.jsonl"; }
one w1000000-0 "worktree new"; one w2000000-0 "worktree old"; touch -d '9 days ago' "$WT/w2000000-0.jsonl"
o=$(ls_ --tail 1 --limit 1)
check "5e --limit 1 takes one of each directory of a tool" has "$o" "claude 2, " "worktree new" "directory: claude 1, codex 1."
check "5f --days leaves the old ones out" hasnt "$(ls_ --tail 1 --days 3)" "worktree old"
check "5g each session has its resume line" has "$(block "$o" w1000000)" "resume:" "--resume w1000000-0"

# --- 5h) the readers' cases, on a file each
cases=$(PYTHONPATH="$S" python3 - "$TMP" <<'PY'
import json, sys
from pathlib import Path
import session_tail as T
f = Path(sys.argv[1]) / "case.jsonl"
def read(tool, *rows):
    f.write_text("".join(json.dumps(r, separators=(",", ":")) + "\n" for r in rows))
    t = T.read_tail(tool, f)
    return t.messages, [(s.status, s.text) for s in t.steps]
def eq(what, got, want):
    print(f"PASS: 5h {what}" if got == want else f"FAIL: 5h {what}: {got!r}")
def cl(kind, content, **kw): return {"type": kind, "message": {"content": content}, **kw}
def use(name, i="q", **a): return cl("assistant", [{"type": "text", "text": "said first"}, {"type": "tool_use", "id": i, "name": name, "input": a}])
def res(i="q", text="chose A", **kw): return cl("user", [{"type": "tool_result", "tool_use_id": i, "content": text}], **kw)
def queued(text, mode="prompt"): return {"type": "attachment", "attachment": {"type": "queued_command", "commandMode": mode, "prompt": text}}
Q = [{"question": "Which?", "options": [{"label": "A"}, {"label": "B"}]}]
ask = "asks: Which?\n  - A\n  - B"
eq("claude: an unanswered question is the last message", read("claude", use("AskUserQuestion", questions=Q))[0], [("agent", "said first"), ("agent", ask)])
eq("claude: and its answer", read("claude", use("AskUserQuestion", questions=Q), res())[0][-1], ("user", "chose A"))
eq("claude: a plan put up for a yes", read("claude", use("ExitPlanMode", plan="do it"))[0][-1], ("agent", "asks for a yes to this plan:\ndo it"))
eq("claude: another tool's result is no message", read("claude", use("Bash"), res())[0], [("agent", "said first")])
eq("claude: a queued prompt with no user record", read("claude", queued("also migrate"), queued("a hook", "task-notification"))[0], [("user", "also migrate")])
eq("claude: a queued prompt the harness wrote is no message", read("claude", queued("<task-notification>x"))[0], [])
eq("claude: ... printed once where the record follows", read("claude", queued("x"), cl("user", "x"))[0], [("user", "x")])
eq("claude: ... or comes before", read("claude", cl("user", "x"), queued("x"))[0], [("user", "x")])
eq("claude: a real repeat is kept", read("claude", cl("user", "go on"), cl("user", "go on"))[0], [("user", "go on")] * 2)
eq("claude: a recap and a task's notice are no message", read("claude", cl("user", "recap", isCompactSummary=True), cl("user", "<task-notification>x"))[0], [])
eq("claude: the task's id from the structured result; its new subject; one made elsewhere", read("claude",
   use("TaskCreate", "a", subject="s"), res("a", "made", toolUseResult={"task": {"id": 7}}), use("TaskUpdate", "b", taskId="7", subject="s2"),
   use("TaskUpdate", "c", taskId="9"))[1], [("pending", "s2"), ("?", "task 9")])
def g(i, text, kind="user", **kw): return {"id": i, "type": kind, "content": text, **kw}
eq("gemini: a compression keeps the new order and marks what it withdrew", read("gemini", g("1", "old"), g("2", "kept"), g("3", "summary"),
   {"$patch": {"removeIds": ["1"], "orderIds": ["3", "2"]}})[0], [("user (taken back)", "old"), ("user", "summary"), ("user", "kept")])
eq("gemini: a bare patch", read("gemini", g("1", "old"), {"$patch": {"id": "1", "content": "new"}})[0], [("user", "new")])
eq("gemini: a history set anew", read("gemini", g("1", "old"), {"$set": {"messages": [g("2", "new")]}})[0], [("user (taken back)", "old"), ("user", "new")])
def todo(i, t): return g(i, "", "gemini", toolCalls=[{"name": "write_todos", "args": {"todos": [{"description": t, "status": "pending"}]}}])
eq("gemini: a list taken back does not replace one that stands", read("gemini", todo("1", "stands"), todo("2", "gone"), {"$rewindTo": "2"})[1], [("pending", "stands")])
eq("gemini: of lists all taken back, the last", read("gemini", todo("1", "old"), todo("2", "new"), {"$rewindTo": "1"})[1], [("pending", "new")])
eq("gemini: a list emptied stands over one taken back", read("gemini", todo("1", "gone"), {"$rewindTo": "1"}, g("2", "", "gemini", toolCalls=[{"name": "write_todos", "args": {"todos": []}}]))[1], [])
eq("gemini: a rewind to a message not there takes all back", read("gemini", g("1", "a"), {"$rewindTo": "x"})[0], [("user (taken back)", "a")])
eq("gemini: a message written again stands", read("gemini", g("1", "a"), {"$rewindTo": "1"}, g("1", "a"))[0], [("user", "a")])
eq("gemini: ask_user and its answer", read("gemini", g("1", "", "gemini", toolCalls=[{"name": "ask_user", "args": {"questions": Q}, "result": "B"}]))[0], [("agent", ask), ("user", "B")])
eq("gemini: a plan put up for a yes", read("gemini", g("1", "", "gemini", toolCalls=[{"name": "exit_plan_mode", "args": {"plan_filename": "p.md"}}]))[0], [("agent", "asks for a yes to its plan, in the file p.md")])
eq("claude: a prompt typed again after a reply is kept", read("claude", queued("go on"), cl("assistant", [{"type": "text", "text": "no"}]), cl("user", "go on"))[0], [("user", "go on"), ("agent", "no"), ("user", "go on")])
eq("claude: a queued prompt's record is left out once", read("claude", queued("x"), cl("user", "x"), cl("user", "x"))[0], [("user", "x")] * 2)
eq("claude: another agent's message is not the user's", [w for w, _ in read("claude", queued("<agent-message from=a>hi"), cl("user", "<cross-session-message>yo"))[0]], ["another agent"] * 2)
eq("gemini: ask_user", read("gemini", g("1", "", "gemini", toolCalls=[{"name": "ask_user", "args": {"questions": Q}}]))[0], [("agent", ask)])
def cx(kind, **p): return {"type": kind, "payload": p}
eq("codex: the closing message where it is the only copy", read("codex", cx("event_msg", type="task_complete", last_agent_message="end"))[0], [("agent", "end")])
eq("codex: a plan that does not parse is given as it is", read("codex", cx("response_item", type="function_call", name="update_plan", arguments="{bad"))[1], [("?", "{bad")])
eq("codex: a search for update_plan( is no plan", read("codex", cx("response_item", type="custom_tool_call", name="exec", input="grep 'update_plan(' x"))[1], [])
eq("codex: a question and its answer", read("codex", cx("response_item", type="function_call", name="request_user_input", call_id="c", arguments=json.dumps({"questions": Q})),
   cx("response_item", type="function_call_output", call_id="c", output="B"))[0], [("agent", ask), ("user", "B")])
def gk(kind, **u): return {"params": {"update": {"sessionUpdate": kind, **u}}}
eq("grok: a question and its answer", read("grok", gk("tool_call", toolCallId="c", title="ask_user_question", rawInput={"questions": Q}),
   gk("tool_call_update", toolCallId="c", status="completed", rawOutput={"picked": "B"}))[0], [("agent", ask), ("user", '{"picked": "B"}')])
eq("grok: a plan put up, not yet answered", read("grok", gk("tool_call", toolCallId="c", title="exit_plan_mode", rawInput={}),
   gk("tool_call_update", toolCallId="c", status="in_progress", rawOutput={"x": 1}))[0], [("agent", "asks for a yes to its plan")])
read("claude", cl("user", "half \ud83d pair"), use("TodoWrite", todos=[{"content": "c", "status": "cancelled"}, {"content": "p", "status": "pending"}]))
lines = T.tail_lines("claude", f, 5)
eq("half a surrogate pair can be printed", "\n".join(lines).encode() != b"" and "  | half ? pair" in lines, True)
eq("a cancelled step is not left undone", "  steps (1 of 2 not done):" in lines, True)
read("claude", cl("user", "no list"))
eq("no list, no steps line", [x for x in T.tail_lines("claude", f, 5) if "steps" in x], [])
PY
)
[ -n "$cases" ] || bad "5h the cases did not run"
while IFS= read -r l; do case $l in PASS:*) PASS=$((PASS+1));; *) FAIL=$((FAIL+1));; esac; echo "$l"; done <<< "$cases"

# --- 6) the sweep's procedure sends its reader here, and gives no recipe for one tool's files
P="$DC/files/docs/procedures/stranded-work.md"
check "6a the deep sweep is told the command, for this repo and for the roster" has "$(cat "$P")" "scripts/list_sessions.py --tail 5" "--roster --mentioning . --days 40 --tail 2" "NOT READ" "cannot see"
check "6b ... and no longer to cut the files by hand" hasnt "$(cat "$P")" "tail -c 200000"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
