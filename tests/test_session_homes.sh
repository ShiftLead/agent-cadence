#!/usr/bin/env bash
# TD-512: past sessions are looked for in every login's home (files/scripts/session_homes.py, cadence.md §9.20):
# the default, the one the tool's variable names, those a launcher lists in tool-homes.json, and the ones read beside
# them. Each row of section 3 of docs/plans/2026-12-30-a-list-of-login-folders-for-past-sessions.md has its case here,
# named by what is met. Offline: HOME, the machine's directory and every home are this run's own.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
unset CLAUDE_CONFIG_DIR CODEX_HOME GEMINI_CLI_HOME GROK_HOME XDG_CONFIG_HOME CLAUDECODE CADENCE_AGENTS  # each would bring in a real login's sessions
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$DC/files/scripts"
TMP=$(mktemp -d); TMP=$(cd "$TMP" && pwd -P)
trap 'chmod -R u+rwx "$TMP"; rm -rf "$TMP"' EXIT
export HOME="$TMP/home" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME" "$AGENT_CADENCE_REG_DIR"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
F="$AGENT_CADENCE_REG_DIR/tool-homes.json"; W="$F (written by testlaunch)"
NOW=$(date -u +%Y-%m-%dT%H:%M:%S.000Z); DAY=$(date -u +%Y/%m/%d)
R="$TMP/repo"; git init -q -b main "$R"; git -C "$R" commit -q --allow-empty -m init
ENC=$(python3 -c 'import sys, urllib.parse as u; print(u.quote(sys.argv[1], safe=""))' "$R")
MUN=$(PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; print(A.munge(sys.argv[1]))' "$R")

# lists tool=folder...: the launcher's file
lists() { python3 - "$F" "$@" <<'PY'
import json, sys
json.dump({"format": 1, "written_by": "testlaunch", "homes": [dict(zip(("tool", "folder"), a.split("=", 1))) for a in sys.argv[2:]]}, open(sys.argv[1], "w"))
PY
}
# sess tool folder id text: one past session of $R, in the login whose variable names the folder
sess() {
    local d
    case "$1" in
        claude) d="$2/projects/$MUN"; mkdir -p "$d"
            printf '{"type":"user","timestamp":"%s","cwd":"%s","message":{"role":"user","content":"%s"}}\n' "$NOW" "$R" "$4" > "$d/$3.jsonl" ;;
        gemini) d="$2/.gemini/tmp/r"; mkdir -p "$d/chats"; printf '%s' "$R" > "$d/.project_root"
            printf '{"sessionId":"%s","startTime":"%s","lastUpdated":"%s"}\n{"type":"user","content":"%s"}\n' "$3" "$NOW" "$NOW" "$4" > "$d/chats/session-$3.jsonl" ;;
        codex) d="$2/sessions/$DAY"; mkdir -p "$d"
            printf '{"timestamp":"%s","type":"session_meta","payload":{"id":"%s","timestamp":"%s","cwd":"%s"}}\n{"timestamp":"%s","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"%s"}]}}\n' \
                "$NOW" "$3" "$NOW" "$R" "$NOW" "$4" > "$d/rollout-x-$3.jsonl" ;;
        grok) d="$2/sessions/$ENC/$3"; mkdir -p "$d"; printf '{"created_at":"%s"}' "$NOW" > "$d/summary.json"
            printf '{"timestamp":%s,"params":{"update":{"sessionUpdate":"user_message_chunk","content":{"type":"text","text":"%s"}}}}\n' "$(date +%s)" "$4" > "$d/updates.jsonl" ;;
    esac
}
uid() { printf '%08d-0000-4000-8000-000000000000' "$1"; }
# No case looks at a running grok: a real one on the machine would bring in its own home
cat > "$TMP/list.py" <<'PY'
import sys, agent_sessions as A, list_sessions as L
A._grok_argv = lambda pid: None
sys.exit(L.main())
PY
list() { (cd "$R" && CADENCE_AGENTS="${AG:-claude}" PYTHONPATH="$S" python3 "$TMP/list.py" "$@" 2>&1); }
ls_() { list --repo "$R" "$@"; }
homes() { list --homes; }
# why tool: each reason, a line each, that its past sessions cannot all be seen, in a repo that lists the tool
cat > "$TMP/why.py" <<'PY'
import sys, agent_sessions as A
A._grok_argv = lambda pid: None
print(*A.history_dirs(sys.argv[1]).blind, sep="\n")
PY
why() { (cd "$R" && CADENCE_AGENTS="$1" PYTHONPATH="$S" python3 "$TMP/why.py" "$R" 2>&1); }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '$2', wanted '$3'"; }   # name got wanted
var() { case "$1" in claude) echo CLAUDE_CONFIG_DIR ;; gemini) echo GEMINI_CLI_HOME ;; codex) echo CODEX_HOME ;; grok) echo GROK_HOME ;; esac; }
in_() { case "$1" in gemini) echo "$2/.gemini" ;; *) echo "$2" ;; esac; }   # the home a folder stands for
dflt() { case "$1" in gemini) echo "$HOME" ;; *) echo "$HOME/.$1" ;; esac; }
store() { case "$1" in claude) echo projects ;; gemini) echo tmp ;; *) echo sessions ;; esac; }
fresh() { chmod -R u+rwx "$HOME" "$TMP/far" 2>/dev/null; rm -rf "$HOME" "$TMP/far" "$AGENT_CADENCE_REG_DIR"; mkdir -p "$HOME" "$TMP/far" "$AGENT_CADENCE_REG_DIR"; }
TOOLS="claude gemini codex grok"

# --- 1) a listed home that no pattern matches: its past session is listed, with a resume line that names it
fresh; n=1; args=()
for t in $TOOLS; do sess "$t" "$(dflt "$t")" "$(uid "$n")" "$t at home"; n=$((n+1)); sess "$t" "$TMP/far/my $t" "$(uid "$n")" "$t from afar"; n=$((n+1)); args+=("$t=$TMP/far/my $t"); done
AG="claude,gemini,codex,grok"; out=$(ls_)
! grep -q "from afar" <<< "$out" && ! grep -q "cannot see" <<< "$out" && [ "$(grep -c "at home" <<< "$out")" = 4 ] \
    && ok "1a no file: each tool's default home is read, no other, and nothing is said" || bad "1a: $out"
lists "${args[@]}"; out=$(ls_); n=1
! grep -q "cannot see" <<< "$out" || bad "1b: $out"
for t in $TOOLS; do
    case $t in codex) cmd="codex resume" ;; *) cmd="$t --resume" ;; esac
    grep -q "started: $t from afar" <<< "$out" && grep -qxF "  resume:  $(var $t)='$TMP/far/my $t' $cmd $(uid $((n+1)))" <<< "$out" \
        && grep -qxF "  resume:  $cmd $(uid "$n")" <<< "$out" && ok "1b $t: a session in a listed home is shown, and resumed in that home" || bad "1b $t: $out"
    o=$(export "$(var $t)=$TMP/far/my $t"; ls_)
    grep -qxF "  resume:  env -u $(var $t) $cmd $(uid "$n")" <<< "$o" && [ "$(grep -c "started: $t from afar" <<< "$o")" = 1 ] \
        && ok "1c $t: from a shell on the other login, one at home drops the variable, and a home named twice is read once" || bad "1c $t: $o"
    rm -f "$F"; o=$(export "$(var $t)=$TMP/far/my $t"; ls_); lists "${args[@]}"
    grep -q "started: $t from afar" <<< "$o" && grep -q "started: $t at home" <<< "$o" && ok "1d $t: the variable's home and the default are both read" || bad "1d $t: $o"
    n=$((n+2))
done
o=$(cd "$TMP" && CADENCE_AGENTS=claude PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; print(*A.claude_homes(), sep="|")')
is "1e claude_homes(): the default first, then the file's" "$o" "$HOME/.claude|$TMP/far/my claude"

# --- 2) the whole file: what makes it unreadable is cannot see for every tool, and none of its entries is read
good='"homes": [{"tool": "claude", "folder": "'"$TMP/far/my claude"'"}]'
faulty() {  # name contents words
    printf '%s' "$2" > "$F"; local t o bad_=0
    for t in $TOOLS; do o=$(why "$t"); grep -qF "$t transcripts: $F" <<< "$o" && grep -qF "$3" <<< "$o" || { bad "2 $1, $t: $o"; bad_=1; }; done
    o=$(AG=claude; ls_); ! grep -q "from afar" <<< "$o" && grep -q "claude at home" <<< "$o" || { bad "2 $1: read all the same, or the default not: $o"; bad_=1; }
    [ $bad_ = 0 ] && ok "2 $1: cannot see, for every tool, and the other homes are read"
}
faulty "not JSON" '{"format": 1,' "is not JSON"
faulty "nested too deep" "$(printf '[%.0s' {1..100000})" "is not JSON"
faulty "no object" '[]' "is not a JSON object"
faulty "no format" '{"written_by": "x", '"$good"'}' "(written by x) has no \`format\`"
for v in '"1"' true 1.0 0 null; do faulty "a format of $v" '{"format": '"$v"', "written_by": "x", '"$good"'}' "has no \`format\`"; done
faulty "no written_by" '{"format": 1, '"$good"'}' "has no \`written_by\`"
faulty "a written_by that is a number" '{"format": 1, "written_by": 5, '"$good"'}' "has no \`written_by\`"
faulty "no homes" '{"format": 1, "written_by": "x"}' "has no \`homes\`"
faulty "homes that is an object" '{"format": 1, "written_by": "x", "homes": {}}' "has no \`homes\`"
faulty "a higher format" '{"format": 2, "written_by": "x", '"$good"'}' "(written by x) is of format 2, and this agent-cadence reads up to 1: the file is right and the reader old, so move this repo's pin"
printf '\377' > "$F"; grep -qF "claude transcripts: $F is not JSON" <<< "$(why claude)" && ok "2 bytes that are no UTF-8: cannot see" || bad "2 no UTF-8: $(why claude)"
rm "$F"; mkdir "$F"; grep -qF "claude transcripts: $F cannot be opened" <<< "$(why claude)" && ok "2 a directory in its place: cannot see" || bad "2 dir: $(why claude)"
rmdir "$F"; ln -s "$TMP/gone" "$F"; grep -qF "claude transcripts: $F cannot be opened" <<< "$(why claude)" && ok "2 a link to nothing: cannot see" || bad "2 link: $(why claude)"
rm "$F"; lists; if [ "$(id -u)" != 0 ]; then
    chmod 000 "$F"; grep -qF "claude transcripts: $F cannot be opened (Permission denied)" <<< "$(why claude)" && ok "2 a file nobody may read: cannot see" || bad "2 mode: $(why claude)"; chmod 644 "$F"
    chmod 600 "$AGENT_CADENCE_REG_DIR"; grep -qF "claude transcripts: $F cannot be opened (Permission denied)" <<< "$(why claude)" && ok "2 a file in a directory that can only be listed: cannot see, never no file" || bad "2 dir mode: $(why claude)"
    is "2 and --homes does not say that it is there" "$(homes | head -1)" "$F: cannot be opened"; chmod 755 "$AGENT_CADENCE_REG_DIR"; fi
rm "$F"; mkfifo "$F"; o=$(CADENCE_AGENTS=claude PYTHONPATH="$S" timeout 20 python3 "$TMP/why.py" "$R" 2>&1); grep -qF "$F cannot be opened (it is no file)" <<< "$o" && ok "2 a pipe in its place is not waited on" || bad "2 pipe: $o"
rm "$F"; lists
is "2 an empty list says nothing" "$(why claude)" ""
printf '{"format": 1, "written_by": "x", "new": 5, "homes": [{"tool": "claude", "folder": "%s", "label": []}]}' "$TMP/far/my claude" > "$F"
is "2 a field it does not know is ignored" "$(why claude)$(ls_ | grep -c 'claude from afar')" "1"

# --- 3) one entry: the good ones are still read
entry() {  # entry words tools-that-are-told
    printf '{"format": 1, "written_by": "testlaunch", "homes": [%s, {"tool": "claude", "folder": "%s"}]}' "$1" "$TMP/far/my claude" > "$F"
    local t o told=""
    for t in $TOOLS; do o=$(why "$t"); [ -z "$o" ] || { told="$told$t "; grep -qF "$t transcripts: $W: entry 1$2" <<< "$o" || bad "3 $1, $t: $o"; }; done
    [ "$told" = "$3" ] && grep -q "claude from afar" <<< "$(ls_)" && ok "3 an entry of $1: told for '$3', and the next entry is read" || bad "3 $1: told for '$told', wanted '$3'"
}
entry '5' " names no tool" "$TOOLS "; entry '{"folder": "/x"}' " names no tool" "$TOOLS "; entry '{"tool": 5, "folder": "/x"}' " names no tool" "$TOOLS "
for v in '' ', "folder": 5' ', "folder": "rel"' ', "folder": "~/x"' ', "folder": "/a\u0000b"' ', "folder": "/\ud83d"'; do entry '{"tool": "codex"'"$v"'}' ", of codex, has no absolute path" "codex "; done
entry '{"tool": "claude", "folder": ""}' ", of claude, has no absolute path" "claude "
entry '{"tool": "othertool", "folder": "/x"}' "" ""
grep -q "^othertool  /x .*passed over" <<< "$(homes)" && ok "3 a tool this version does not know: --homes shows it" || bad "3 other: $(homes)"

# --- 4) a home that is missing: told where the file or the variable names it, and no other
fresh; for t in $TOOLS; do sess "$t" "$(dflt "$t")" "$(uid 1)" x; done
for t in $TOOLS; do
    gone="$TMP/far/gone-$t"
    lists "$t=$gone"; is "4a $t: a listed home that is missing" "$(why "$t")" "$t transcripts: no $(in_ "$t" "$gone"), which $W lists"
    rm "$F"; is "4b $t: the variable's home is missing" "$(export "$(var "$t")=$gone"; why "$t")" "$t transcripts: no $(in_ "$t" "$gone"), which $(var "$t") names"
    is "4c $t: a relative variable is not read, and told" "$(cd "$TMP"; export "$(var "$t")=rel"; why "$t")" "$t transcripts: $(var "$t") is a relative path (rel)"
    sess "$t" "$TMP/far/$t" "$(uid 2)" x; lists "$t=$TMP/far/$t"; mv "$(in_ "$t" "$(dflt "$t")")" "$TMP/off"
    is "4d $t: the default is missing, and another home answers: nothing" "$(why "$t")" ""
    rm "$F"; is "4e $t: no home of it is there" "$(why "$t")" "$t transcripts: no $(in_ "$t" "$(dflt "$t")")"
    mv "$TMP/off" "$(in_ "$t" "$(dflt "$t")")"
done
# a running Grok Build's home that is not there is nothing
o=$(cd "$R" && CADENCE_AGENTS=grok PYTHONPATH="$S" python3 -c 'import sys, pathlib, agent_sessions as A
A._grok_running_homes = lambda *_: [pathlib.Path("/nowhere/grok")]; print(A.history_dirs(sys.argv[1]).blind)' "$R")
is "4f a running Grok Build's home that is missing: nothing" "$o" "[]"

# --- 5) a home that is there: what of it cannot be read, and what it lacks
for t in $TOOLS; do
    h=$(in_ "$t" "$TMP/far/$t"); lists "$t=$TMP/far/$t"; st="$h/$(store "$t")"
    mv "$st" "$TMP/off"; is "5a $t: a listed home with no session folder: nothing" "$(why "$t")" ""
    ln -s "$TMP/nothing-mounted" "$st"; is "5b $t: its session folder is a link to nothing" "$(why "$t")" "$t transcripts: no $st"; rm "$st"
    touch "$st"; is "5c $t: its session folder is a file" "$(why "$t")" "$t transcripts: $st unreadable (Not a directory)"; rm "$st"; mv "$TMP/off" "$st"
    if [ "$(id -u)" != 0 ]; then
        chmod 000 "$st"; is "5d $t: its session folder cannot be read" "$(why "$t")" "$t transcripts: $st unreadable (Permission denied)"; chmod 755 "$st"
        chmod 000 "$h"; is "5e $t: nor the home" "$(why "$t")" "$t transcripts: $h unreadable (Permission denied)"; chmod 755 "$h"
        chmod 600 "$h"; is "5e' $t: nor a home that can be listed and not entered" "$(why "$t")" "$t transcripts: $st unreadable (Permission denied)"; chmod 755 "$h"
    fi
done
if [ "$(id -u)" != 0 ]; then
    d="$TMP/far/codex/sessions/$DAY"; chmod 000 "$d"; lists "codex=$TMP/far/codex"
    is "5f a part of Codex's that cannot be read" "$(why codex)" "codex transcripts: $d unreadable (Permission denied)"
    grep -q "started: x" <<< "$(AG=codex; ls_)" && ok "5f' and the other home's sessions stand beside it" || bad "5f': $(AG=codex; ls_)"
    grep -qxF "codex  $TMP/far/codex  (tool-homes.json)  $d unreadable (Permission denied)" <<< "$(homes)" && ok "5f'' --homes says it on the home's line" || bad "5f'': $(homes)"
    chmod 755 "$d"
fi
mkdir -p "$TMP/far/grok/sessions/no-cwd"; lists "grok=$TMP/far/grok"
is "5g a part of Grok Build's that names no directory" "$(why grok)" "grok transcripts: $TMP/far/grok/sessions/no-cwd names no working directory"; rmdir "$TMP/far/grok/sessions/no-cwd"

# ~/.claude with no projects/, the last rows
fresh; mkdir -p "$HOME/.claude"; bare="claude transcripts: no $HOME/.claude/projects"
is "5h ~/.claude with no projects/, alone" "$(why claude)" "$bare"
sess claude "$HOME/.claude-two" "$(uid 1)" x; is "5i and beside a ~/.claude-* that has one" "$(why claude)" "$bare"
sess claude "$TMP/far/c" "$(uid 2)" x; lists "claude=$TMP/far/c"; is "5j nothing where the file lists another that has one and not ~/.claude (a container)" "$(why claude)" ""
lists "claude=$TMP/far/c" "claude=$HOME/.claude"; is "5k but where it lists ~/.claude too" "$(why claude)" "$bare"
mkdir "$TMP/far/empty"; lists "claude=$TMP/far/empty"; is "5l and where the one it lists has none" "$(why claude)" "$bare"
rm -r "$HOME/.claude" "$HOME/.claude-two"; is "5m no home of Claude Code has a projects/" "$(why claude)" "claude transcripts: no $TMP/far/empty/projects"
mkdir "$HOME/.gemini"; rm "$F"; is "5n none of Gemini CLI's has a tmp/" "$(why gemini)" "gemini transcripts: no $HOME/.gemini/tmp"
mkdir "$HOME/.codex" "$HOME/.grok"; is "5o Codex or Grok Build installed and never run: nothing" "$(why codex)$(why grok)" ""

# --- 6) two homes that share one session folder, and a home reached by a link, are read once
fresh; sess gemini "$TMP/far/a" "$(uid 1)" once; mkdir -p "$TMP/far/b/.gemini" "$HOME/.gemini/tmp"; ln -s "$TMP/far/a/.gemini/tmp" "$TMP/far/b/.gemini/tmp"; ln -s "$TMP/far/a" "$TMP/far/c"
lists "gemini=$TMP/far/a" "gemini=$TMP/far/b" "gemini=$TMP/far/c"
is "6 a shared session folder and a link to a home: one session" "$(AG=gemini; ls_ | grep -c "started: once")" 1

is "6' --homes names the home and the link to it once" "$(AG=gemini; homes | grep -c "^gemini  $TMP/far/[ac]/")" 1
is "6'' the sweep row: a session in a listed home says that one ran" "$(cd "$R" && PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; A._grok_argv = lambda pid: None; print(A.ever_ran(sys.argv[1]))' "$R")" True
sess gemini "$HOME" "$(uid 2)" home; grep -qxF "  resume:  gemini --resume $(uid 2)" <<< "$(export GEMINI_CLI_HOME="$HOME"; AG=gemini; ls_)" && ok "6c a variable that names the default is not dropped" || bad "6c"

# --- 7) --homes: a line for each home, and a cannot-see line for each reason, whatever agents lists
fresh; sess claude "$HOME/.claude" "$(uid 1)" x; mkdir -p "$HOME/.claude-two"; AG=claude
is "7a no file: said, each home with where it was named, and no tool that is not installed" "$(homes)" "$F: not there
claude  $HOME/.claude  (the default)  read
claude  $HOME/.claude-two  (~/.claude-*)  empty"
lists "claude=$HOME/.claude" "gemini=$TMP/far/g" "gemini=$TMP/far/gone"; sess gemini "$TMP/far/g" "$(uid 1)" x
is "7b the file's homes, Gemini CLI's by its .gemini, and a tool agents leaves out" "$(export CODEX_HOME=rel; homes)" "$F: there, written by testlaunch
claude  $HOME/.claude  (the default, tool-homes.json)  read
claude  $HOME/.claude-two  (~/.claude-*)  empty
codex  $HOME/.codex  (the default)  not there
gemini  $HOME/.gemini  (the default)  not there
gemini  $TMP/far/g/.gemini  (tool-homes.json)  read
gemini  $TMP/far/gone/.gemini  (tool-homes.json)  not there
cannot see codex transcripts: CODEX_HOME is a relative path (rel)
cannot see codex transcripts: no $HOME/.codex
cannot see gemini transcripts: no $TMP/far/gone/.gemini, which $W lists"
echo '{' > "$F"; o=$(homes)
[ "$(grep -c "^cannot see claude transcripts: $F is not JSON" <<< "$o")" = 1 ] && ! grep -q "^cannot see codex" <<< "$o" && ok "7c a file that cannot be read has a line of its own" || bad "7c: $o"
rm "$F"; o=$(AG=claude,grok; homes); grep -q "^cannot see grok transcripts: no $HOME/.grok" <<< "$o" && ok "7d a tool agents lists and that is not there: told" || bad "7d: $o"

# a grok-homes entry where nothing is: told, though grok is not listed, since the person named it
echo 'grok-homes = ["/nowhere/grok"]' > "$AGENT_CADENCE_REG_DIR/cadence.toml"
grep -q "^cannot see grok transcripts: grok-homes names /nowhere/grok" <<< "$(homes)" && ok "7e a grok-homes entry that names nothing: told" || bad "7e: $(homes)"
python3 -c 'print("x = " + "[" * 100000)' > "$AGENT_CADENCE_REG_DIR/cadence.toml"
grep -q "the grok-homes setting could not be read" <<< "$(why grok)" && ! grep -q Traceback <<< "$(why grok)" && ok "7f a cadence.toml nested too deep: told, no traceback" || bad "7f: $(why grok | tail -3)"
rm "$AGENT_CADENCE_REG_DIR/cadence.toml"
# --tail's NOT READ lines: nothing of a tool that is not installed or that has kept nothing, and a listed home that is gone
mkdir -p "$HOME/.gemini"; ! grep -q "NOT READ" <<< "$(ls_ --tail 1)" && ok "7g --tail: no word of a tool with nothing kept" || bad "7g: $(ls_ --tail 1)"
echo '{' > "$F"; o=$(ls_ --tail 1); grep -q "^NOT READ: gemini $F is not JSON" <<< "$o" && ! grep -q "^NOT READ: codex" <<< "$o" && ok "7h --tail: a fault is told of an installed tool alone" || bad "7h: $o"
rm -r "$F" "$HOME/.gemini"

# --- 8) running sessions: the file is never why the reaper stops, or the live answer is short, where there is a /proc
live() { (cd "$R" && CADENCE_AGENTS="claude,codex,gemini,grok" PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A
if sys.argv[1] == "noproc": A.procfs_available = lambda: False
print(*[b for b in A.live().blind + A.working().blind if "tool-homes" in b or sys.argv[2] in b], sep="\n")' "$1" "$TMP/far" 2>&1); }
mkdir -p "$HOME/.claude/sessions"
Q="$TMP/rr"; git init -q --bare -b main "$Q.git"; git clone -q "$Q.git" "$Q" 2>/dev/null
( cd "$Q" && git checkout -q -b main 2>/dev/null; echo b > b.txt; git add .; git commit -qm b; git push -q -u origin main
  for w in w1 w2; do git worktree add -q -b $w .claude/worktrees/$w origin/main
      ( cd .claude/worktrees/$w && echo $w > $w.txt && git add . && git commit -qm $w ); git merge -q --squash $w >/dev/null && git commit -qm "$w (#1)"; done
  git push -q origin main; git fetch -q origin )
if [ -r /proc/self/stat ]; then
    for c in "a listed home that is missing:w1" "a file that cannot be read:w2"; do
        w="$Q/.claude/worktrees/${c##*:}"
        if [ "${c##*:}" = w1 ]; then lists "claude=$TMP/far/gone" "grok=$TMP/far/gone"; else echo '{' > "$F"; fi
        is "8a ${c%:*}: no word of it in a live answer" "$(live proc)" ""
        # the other worktree is held by a process, so that each case reaps its own
        [ "$w" = "$Q/.claude/worktrees/w1" ] && { (cd "$Q/.claude/worktrees/w2" && exec sleep 300) & HOLD=$!; }
        o=$(cd "$Q" && CADENCE_AGENTS=claude "$S/reap_worktrees.sh" --reap 2>&1)
        [ ! -d "$w" ] && ! grep -q "cannot see" <<< "$o" && ok "8b ${c%:*}: the reaper removes a worktree whose work has landed" || bad "8b $c: $o"
        kill "$HOLD" 2>/dev/null; wait "$HOLD" 2>/dev/null
    done
fi
echo '{' > "$F"; grep -q "claude sessions: $F is not JSON" <<< "$(live noproc)" && [ "$(live noproc | wc -l)" = 1 ] && ok "8c with no /proc a fault of the file is cannot see for Claude Code's" || bad "8c: $(live noproc)"
lists "claude=$TMP/far/gone"; is "8d but a listed home that is missing is not" "$(live noproc)" ""
# a listed login's registry gives its running session its id, and is read for no other tool
mkdir -p "$TMP/far/c/sessions"; echo '{"pid":'$$',"sessionId":"listed","cwd":"'"$R"'","procStart":"'"$(awk '{print $22}' /proc/$$/stat 2>/dev/null)"'"}' > "$TMP/far/c/sessions/1.json"; lists "claude=$TMP/far/c"
grep -q listed <<< "$(PYTHONPATH="$S" python3 -c 'import agent_sessions as A; print([s["sessionId"] for s in A.live_sessions()])')" && ok "8e a listed home's registry is read" || bad "8e"
mkdir -p "$TMP/far/g" "$HOME/.grok" "$TMP/far/env"; lists "grok=$TMP/far/g"; echo '{}' | tee "$TMP/far/g/active_sessions.json" > "$HOME/.grok/active_sessions.json"
o=$(GROK_HOME="$TMP/far/env" PYTHONPATH="$S" python3 -c 'import agent_sessions as A; A._grok_argv = lambda pid: None; print(*A.grok_homes(), A.grok_live()[1])')
is "8f Grok Build's open sessions are not read in a home that only the file or the default adds" "$o" "$TMP/far/env []"
o=$(cd "$R" && GROK_HOME=rel PYTHONPATH="$S" python3 -c 'import agent_sessions as A; A._grok_argv = lambda pid: None; print(*A.grok_homes())')
is "8f' and are in a relative GROK_HOME, as before" "$o" rel

# --- 9) the format warnings judge the newest settled session of all the homes, and the other files of its home
fresh; note() { PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; A._grok_argv = lambda pid: None; print(getattr(A, sys.argv[1] + "_format_note")())' "$1"; }
age() { find "$1" -exec touch -d "$2" {} +; }
spoil() {  # tool folder: the format moved on there
    case "$1" in gemini) echo '{"new":1}' > "$(echo "$2"/.gemini/tmp/r/chats/*.jsonl)"; echo '[]' > "$2/.gemini/projects.json" ;;
        codex) echo '{"new":1}' > "$(echo "$2"/sessions/*/*/*/*.jsonl)" ;; grok) echo '[]' > "$(echo "$2"/sessions/*/*/summary.json)" ;; esac; }
for t in gemini codex grok; do
    d=$(dflt $t); sess $t "$d" "$(uid 1)" x; sess $t "$TMP/far/$t" "$(uid 2)" x; lists "$t=$TMP/far/$t"
    spoil $t "$d"; age "$(in_ $t "$d")" '2 days ago'; age "$TMP/far/$t" '1 day ago'
    is "9a $t: an old login's old files do not warn" "$(note $t)" None
    age "$(in_ $t "$d")" '1 hour ago'; grep -qF "$(in_ $t "$d")" <<< "$(note $t)" && ok "9b $t: the newest session's do" || bad "9b $t: $(note $t)"
done
fresh; mkdir -p "$TMP/far/g/.gemini" "$HOME/.gemini"; echo '[]' > "$TMP/far/g/.gemini/projects.json"
is "9c with no session: the default's files" "$(note gemini)" None
grep -qF "$TMP/far/g/.gemini/projects.json" <<< "$(GEMINI_CLI_HOME="$TMP/far/g" note gemini)" && ok "9d or those of the home the variable names" || bad "9d"
echo '[]' > "$HOME/.gemini/projects.json"; grep -qF "$HOME/.gemini/projects.json" <<< "$(GEMINI_CLI_HOME=rel note gemini)" && ok "9e the default's where the variable is relative" || bad "9e"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
