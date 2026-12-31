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
check "2d gemini: write_todos' list; the prompt a rewind took back; its error" has "$b" "steps (1 of 2 not done)" "[pending] gemini step two" "gemini unanswered prompt" "  error:" "gemini quota error"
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

# --- 6) the sweep's procedure sends its reader here, and gives no recipe for one tool's files
P="$DC/files/docs/procedures/stranded-work.md"
check "6a the deep sweep is told the command, for this repo and for the roster" has "$(cat "$P")" "scripts/list_sessions.py --tail 5" "--roster --mentioning . --days 40 --tail 5" "NOT READ" "cannot see"
check "6b ... and no longer to cut the files by hand" hasnt "$(cat "$P")" "tail -c 200000"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
