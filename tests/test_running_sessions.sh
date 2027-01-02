#!/usr/bin/env bash
# TD-493: a worktree is in use when a process works in it, and a coding tool's session is where its
# process is, whatever folder its login keeps its files in (docs/plans/2026-12-30-running-sessions-from-their-worktrees.md).
# Here: a login in a folder no name pattern matches; which processes are Claude Code; each row of the plan's
# section 4 (where the processes cannot answer), and the three signs that only part of them is seen.
#
# Offline: HOME is a temp dir. A stand-in for a session is a real process, python3 under the tool's name, started
# where the session works. None of them may blind the other suites that run beside this one: a real process that hides
# its directory is Claude Code by this run's own registry alone, and a Grok Build leader is stood in for. /proc is the machine's, so what is counted is only what works under this run's own
# directory, or names a process this run started.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
unset CLAUDE_CONFIG_DIR CLAUDECODE GEMINI_CLI_HOME CADENCE_AGENTS CODEX_HOME GROK_HOME
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$DC/files/scripts"
TMP=$(cd "$(mktemp -d)" && pwd -P)
PIDS=""
trap '[ -n "$PIDS" ] && kill $PIDS 2>/dev/null; rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME" "$AGENT_CADENCE_REG_DIR" "$TMP/bin" "$TMP/claude/versions"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
has() { grep -q -- "$2" <<< "$1"; }
if [ ! -r /proc/self/stat ]; then echo "SKIP: no /proc on this machine"; echo "---- 0 passed, 0 failed"; exit 0; fi

PY3="$(command -v python3)"
for n in claude node codex gemini grok; do ln -s "$PY3" "$TMP/bin/$n"; done
ln -s "$PY3" "$TMP/claude/versions/9.9.9"

# up <dir> <program> [arg…]: starts it working in <dir> and waits until it says it is up; its pid is in P
up() {
    local dir="$1" up="$TMP/up.$RANDOM$RANDOM"; shift
    (cd "$dir" && UP="$up" exec "$@") & P=$!; PIDS+=" $P"
    for _ in {1..600}; do [ -s "$up" ] && return; sleep 0.1; done
    bad "fixture: $* did not start within 60 s"
}
down() { local p; for p in "$@"; do kill "$p" 2>/dev/null; wait "$p" 2>/dev/null; done; }
# what a stand-in runs: with `child <program>` it starts that one first, in the same directory; with `hide` it hides its
# directory from its own user, as a process that is not dumpable does
cat > "$TMP/idle.py" <<'PY'
import ctypes, os, subprocess, sys, time
if "hide" in sys.argv:
    ctypes.CDLL(None).prctl(4, 0, 0, 0, 0)  # PR_SET_DUMPABLE
if "odd" in sys.argv:
    ctypes.CDLL(None).prctl(15, b"a\tb\nc", 0, 0, 0)  # PR_SET_NAME
if "child" in sys.argv:
    subprocess.Popen([sys.argv[sys.argv.index("child") + 1], __file__], env={**os.environ, "UP": os.devnull},
                     cwd=os.environ.get("CHILD_DIR"))
with open(os.environ["UP"], "w") as f:
    f.write("up")
time.sleep(300)
PY
idle="$TMP/idle.py"
start_of() { awk '{sub(/.*\) /, ""); print $20}' "/proc/$1/stat"; }
row() { # <registry dir> <pid> <session id> <cwd>
    mkdir -p "$1"; printf '{"sessionId":"%s","pid":%s,"cwd":"%s","procStart":"%s","startedAt":%s000}\n' "$3" "$2" "$4" "$(start_of "$2")" "$(date +%s)" > "$1/$2.json"; }

R="$TMP/repo"; git init -q -b main "$R"; git -C "$R" commit -q --allow-empty -m init
hook() { (cd "$R" && echo '{"session_id":"me","cwd":"'"$R"'"}' | python3 "$S/check_anchor.py" --hook 2>&1); }
# ask <stand-ins, python> <live|working>: the items under this run's directory as "name id-or-pid cwd", then each blind line
cat > "$TMP/ask.py" <<'PY'
import os, sys
import agent_sessions as A
def hide(*pids):
    real = A._proc_cwd
    def cwd(pid):
        if pid in pids:
            raise PermissionError(13, "Permission denied")
        return real(pid)
    A._proc_cwd = cwd
exec(sys.argv[2])
seen = getattr(A, sys.argv[1])(os.getcwd())
for i in seen.items:
    if i["cwd"].startswith(os.environ["RUN"]):
        print(i.get("tool") or i["name"], i.get("id") or i["pid"], i["cwd"])
for b in seen.blind:
    print("blind:", b)
PY
ask() { (cd "$R" && RUN="$TMP" PYTHONPATH="$S" python3 "$TMP/ask.py" "$1" "${2:-pass}" 2>&1); }

# --- the reaper's repo: a landed worktree for each case
W="$TMP/rr"; git init -q --bare -b main "$W.git"; git clone -q "$W.git" "$W" 2>/dev/null
( cd "$W" && git checkout -q -b main 2>/dev/null; mkdir -p scripts
  cp "$S/check_anchor.py" "$S/agent_sessions.py" "$S/session_homes.py" "$S/cadence_config.py" "$S/reap_worktrees.sh" scripts/
  echo b > b.txt; git add .; git commit -qm b; git push -q -u origin main )
landed() { # <topic>: a worktree whose work has landed; its path is in T
    T="$W/.claude/worktrees/$1"
    ( cd "$W" && git worktree add -q -b "$1" "$T" origin/main && ( cd "$T" && echo "$1" > "$1.txt" && git add . && git commit -qm "$1" )
      git merge -q --squash "$1" && git commit -qm "$1 (#1)" && git push -q origin main && git fetch -q origin ) >/dev/null
}
reap() { (cd "$W" && scripts/reap_worktrees.sh --reap 2>&1); }

# --- 1) a Claude Code session whose login is in a folder no pattern matches: its worktree is kept, and it is named
mkdir -p "$HOME/.claude/sessions"
landed other-login; up "$T" "$TMP/bin/claude" "$idle"
out=$(CLAUDE_CONFIG_DIR= reap)
[ -d "$T" ] && has "$out" "other-login .*idle=no" && has "$out" "^      in use by: claude (pid $P)$" \
    && ok "1a the reaper keeps the worktree of a session whose login is in no folder it knows, and names the process" || bad "1a: $out"
down "$P"; [ -d "$T" ] && reap >/dev/null; [ ! -d "$T" ] && ok "1b once it has ended, the worktree goes" || bad "1b"
landed shell; up "$T" bash -c 'echo up > "$UP"; while :; do read -r -t 5 < <(sleep 5) || :; done'
out=$(reap)
[ -d "$T" ] && has "$out" "in use by: .*bash (pid $P)" && ok "1c a plain shell keeps a worktree, and is named" || bad "1c: $out"
down "$P"

# a process may name itself anything: a tab or a line's end in it hides nothing
landed odd-name; up "$T" "$PY3" "$idle" odd
out=$(reap)
[ -d "$T" ] && has "$out" "odd-name .*idle=no" && has "$out" "in use by: a?b?c (pid $P)$" \
    && ok "1d a process whose name holds a tab and a newline keeps its worktree" || bad "1d: $out"
down "$P"
# an answer lost on the way is not nobody
landed lost; cp "$W/scripts/agent_sessions.py" "$TMP/adapter"
printf '\ndef working(_repo=None): return Seen()\n' >> "$W/scripts/agent_sessions.py"
out=$(reap); cp "$TMP/adapter" "$W/scripts/agent_sessions.py"
[ -d "$T" ] && has "$out" "^warn: the list of running processes came back empty" && has "$out" "lost .*idle=?" \
    && ok "1e no process at all: unknown, and nothing is removed" || bad "1e: $out"
# a directory that only a tool's own state names may be written through a link
ln -s "$T" "$TMP/link"; printf '\ndef working(_repo=None): return Seen([{"name": "grok", "pid": 7, "cwd": "%s"}])\n' "$TMP/link" >> "$W/scripts/agent_sessions.py"
out=$(reap); cp "$TMP/adapter" "$W/scripts/agent_sessions.py"
[ -d "$T" ] && has "$out" "in use by: grok (pid 7)" && ok "1f a directory named through a link is that directory" || bad "1f: $out"
[ -d "$T" ] && reap >/dev/null

# --- 2) with no ~/.claude/sessions/, a landed worktree with nobody in it is removed
rm -rf "$HOME/.claude"; landed nobody
out=$(reap); [ ! -d "$T" ] && ! has "$out" "warn:" && ok "2 no ~/.claude/sessions/ and nobody in it: removed" || bad "2: $out"

# --- 3) the anchor guard names the session of any login, and not a shell
up "$R" "$TMP/bin/claude" "$idle"
out=$(hook)
has "$out" "ANCHOR CONFLICT" && has "$out" "claude session claude:$P (pid $P, started 20.* in $R$" \
    && ok "3a the anchor guard names a session whose login is in no folder it knows" || bad "3a: $out"
out=$(python3 "$S/list_sessions.py" --repo "$R" 2>&1 >/dev/null)
has "$out" "a Claude Code (pid $P) is running in .*/repo, and which session it is cannot be told" \
    && ok "3b list_sessions says that one is running there, and that it cannot tell which" || bad "3b: $out"
out=$(python3 "$S/list_sessions.py" --repo "$W" 2>&1 >/dev/null)
has "$out" "(pid $P)" && bad "3c: $out" || ok "3c list_sessions says nothing of it for another repo"
row "$TMP/profile/sessions" "$P" named-by-its-row /not/where/it/is
[ "$(CLAUDE_CONFIG_DIR="$TMP/profile" ask live)" = "claude named-by-its-row $R" ] \
    && ok "3d a registry row gives its id; the directory is the process's" || bad "3d: $(CLAUDE_CONFIG_DIR="$TMP/profile" ask live)"
# TD-538: a row whose id is no usable string stops nothing: the past sessions are listed and this one is counted as
# running, with /proc and without it
PS="$HOME/.claude/projects/$(PYTHONPATH="$S" python3 -c 'import sys, pathlib, agent_sessions as A; print(A.munge(pathlib.Path(sys.argv[1])))' "$R")"
mkdir -p "$PS" "$HOME/.claude/sessions"
printf '{"type":"user","timestamp":"%s","message":{"content":"past work"}}\n' "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)" > "$PS/bbbbbbbb-0000-0000-0000-000000000000.jsonl"
cat > "$TMP/index.py" <<'PY'
import sys
import agent_sessions as A, list_sessions as L
if sys.argv.pop(1) == "no-proc":
    A.procfs_available = lambda: False
raise SystemExit(L.main())
PY
for v in '["x"]' '{"a":1}' 5 true null '""'; do
    printf '{"sessionId":%s,"pid":%s,"cwd":"%s","procStart":"%s"}\n' "$v" "$P" "$R" "$(start_of "$P")" > "$HOME/.claude/sessions/$P.json"
    for how in proc no-proc; do
        out=$(PYTHONPATH="$S" python3 "$TMP/index.py" "$how" --repo "$R" 2>&1); rc=$?
        [ "$rc" = 0 ] && has "$out" "^● bbbbbbbb-" && has "$out" "a Claude Code (pid $P) is running in .*/repo, and which session it is cannot be told" \
            && ok "3f a running session whose id is $v ($how): the list is made, and the session counted" || bad "3f $v ($how): rc=$rc $out"
    done
    [ "$(ask live)" = "claude claude:$P $R" ] && has "$(hook)" "claude session claude:$P (pid $P" \
        && ok "3g an id of $v: the session is claude:<pid>, to the anchor guard too" || bad "3g $v: $(ask live) / $(hook)"
done
for rest in "\"pid\":$P" "\"pid\":$P,\"cwd\":[\"x\"]" "\"pid\":$P,\"cwd\":7" "\"pid\":$P,\"cwd\":\"\""; do
    printf '{"sessionId":["x"],%s}\n' "$rest" > "$HOME/.claude/sessions/$P.json"
    out=$(cd "$R" && PYTHONPATH="$S" python3 "$TMP/index.py" no-proc --repo "$R" 2>&1); rc=$?
    [ "$rc" = 0 ] && has "$out" "^● bbbbbbbb-" && ! has "$out" "is running in" && ok "3h with no /proc, a row with no usable id and no usable directory ($rest): the list is made" || bad "3h $rest: rc=$rc $out"
done
printf '{"sessionId":null,"cwd":"%s"}\n' "$R" > "$HOME/.claude/sessions/$P.json"
out=$(PYTHONPATH="$S" python3 "$TMP/index.py" no-proc --repo "$R" 2>&1); rc=$?
[ "$rc" = 0 ] && has "$out" "^● bbbbbbbb-" && has "$out" "a Claude Code (pid ?) is running in .*/repo" \
    && [ "$(ask live 'A.procfs_available = lambda: False')" = "claude claude:? $R" ] \
    && ok "3i with no /proc, a row with no usable id and no pid: the list is made, and the session counted" || bad "3i: rc=$rc $out"
# TD-541: an odd number or directory in a row stops neither the list nor the anchor guard, with /proc and without it. One
# process asks both for every case, since each has its answer from the row's file alone
cat > "$TMP/odd.py" <<'PY'
import io, json, os, re, sys, traceback
from pathlib import Path
import agent_sessions as A, check_anchor as G, list_sessions as L
pid, repo, ticks = int(sys.argv[1]), sys.argv[2], sys.argv[3]
reg = Path.home() / ".claude/sessions" / f"{pid}.json"
real = A.procfs_available
def run(main, *argv, stdin=""):
    """What main() printed, or its traceback. The stream is strict UTF-8, as a terminal's is."""
    was = sys.stdin, sys.stdout, sys.stderr, sys.argv
    buf = io.BytesIO()
    out = io.TextIOWrapper(buf, encoding="utf-8", write_through=True)
    sys.stdin, sys.stdout, sys.stderr, sys.argv = io.StringIO(stdin), out, out, ["x", *argv]
    try:
        main()
        end = ""
    except Exception:
        end = traceback.format_exc()
    finally:
        sys.stdin, sys.stdout, sys.stderr, sys.argv = was
    return buf.getvalue().decode() + end
def case(name, how, want, given=None, **fields):
    row = {"sessionId": '"odd"', "pid": str(pid), "cwd": json.dumps(repo), "procStart": f'"{ticks}"', **fields}
    reg.write_text("{" + ",".join(f'"{k}":{v}' for k, v in row.items() if v) + "}")
    os.utime(reg, (1e9, 1e9))  # settled, for the canary
    A.procfs_available = real if how == "proc" else lambda: False
    listed = run(L.main, "--repo", repo)
    said = run(G.main, "--hook", stdin=given or json.dumps({"session_id": "me", "cwd": repo}))
    good = "Traceback" not in listed + said and re.search("^● bbbbbbbb-", listed, re.M) and re.search(want, said)
    print("ok" if good else "bad", f"3j {name} ({how})", "" if good else repr(listed[-500:] + " / " + said[-500:]), sep="\t")
n = lambda digits: "9" * digits
for v in ("Infinity", "-Infinity", "1e308", n(400), n(4200)):  # 4200: a path in /proc too long to ask for
    case(f"a pid of {v[:9]}", "proc", rf"claude session claude:{pid} \(pid {pid}, started 20", pid=v)
    case(f"a pid of {v[:9]}", "no-proc", r"claude session odd \(pid \S+, started \?\)", pid=v)
for how in ("proc", "no-proc"):
    case("a pid of 5000 digits", how, r"session registry \(.*\) does not read as a session", pid=n(5000))
    for v in ("Infinity", "NaN", "1e20", "1e300", "-1e18", n(400), '"soon"'):
        for ps in (f'"{ticks}"', ""):
            case(f"a start time of {v[:9]}, procStart {ps or 'missing'}", how, rf"claude session odd \(pid {pid}, started \?\)", startedAt=v, procStart=ps)
    case("a procStart of Infinity", how, rf"claude session odd \(pid {pid}", procStart="Infinity")
    case("a good start time", how, r"started 2027-01-15 08:00 UTC\)", startedAt="1800000000000")
    case("half of a surrogate pair in the id", how, r"claude session o\?d \(pid", sessionId=r'"o\ud83dd"')
unseen = r"(?m)^⚠ anchor check: cannot see claude sessions: the registry names no directory for session .* is unknown\.$"
for v in ('["x"]', '{"a":1}', "7", "null", '""', '"~nosuchuser/x"', '"."', f'"{repo}/a\\u0000b"', f'"{repo}/\\ud83d"'):
    for sid in ('"odd"', "null"):
        case(f"a directory of {v}, id {sid}", "proc", "ANCHOR CONFLICT", cwd=v, sessionId=sid)
        case(f"a directory of {v}, id {sid}", "no-proc", unseen, cwd=v, sessionId=sid)
for sid in ('"odd"', "null"):  # a byte that is no UTF-8, which a directory's name may hold and git's answer repeats (TD-545)
    for how in ("proc", "no-proc"):
        case(f"a directory with a byte that is no UTF-8, id {sid}", how, "ANCHOR CONFLICT", cwd=f'"{repo}/\\udc80"', sessionId=sid)
case("this session's own row with a list for its directory", "no-proc", r"^$", cwd='["x"]', sessionId='"me"')
deep = "[" * 100_000 + "]" * 100_000  # past what json.loads can nest (TD-544)
case("a pid nested 100000 deep", "proc", r"session registry \(.*\) does not read as a session[^$]*ANCHOR CONFLICT", pid=deep)
# what the hook is given, odd: the guard goes by the directory it runs in, and the conflict is named (TD-544)
for name, given in {"a number of 5000 digits": '{"session_id":"me","n":%s}' % n(5000), "a value nested 100000 deep": '{"session_id":"me","n":%s}' % deep,
                    "no JSON": "{", "a list": "[1]", "a number for its directory": '{"session_id":"me","cwd":7}',
                    "half of a surrogate pair in its directory": '{"session_id":"me","cwd":"/a\\ud83d"}',
                    "a NUL in its directory": '{"session_id":"me","cwd":"/a\\u0000"}'}.items():
    case(f"the hook is given {name}", "proc", rf"ANCHOR CONFLICT[^$]*claude session odd \(pid {pid}", given=given)
A.procfs_available, here = real, A._proc_cwd
def hidden(p):
    if p == pid:
        raise PermissionError(13, "Permission denied")
    return here(p)
A._proc_cwd = hidden
A._is_mine = lambda p: True
case("a process that hides its directory, and a row whose own holds a NUL", "proc", rf"the directory of claude \(pid {pid}\) cannot be read", cwd=f'"{repo}/a\\u0000b"')
print("end")
PY
out=$(cd "$R" && PYTHONPATH="$S" python3 "$TMP/odd.py" "$P" "$R" "$(start_of "$P")" 2>&1)
while IFS=$'\t' read -r verdict name why; do
    case "$verdict" in ok) ok "$name";; bad) bad "$name: $why";; end) ended=1;; *) bad "3j: $verdict $name $why";; esac
done <<< "$out"
(cd "$R" && python3 "$S/check_anchor.py" >&- 2>"$TMP/closed") && [ ! -s "$TMP/closed" ] && ok "3k the guard with its output closed ends well" || bad "3k: $(cat "$TMP/closed")"
[ "${ended:-}" = 1 ] || bad "3j: the cases did not all run"
out=$(cd "$TMP" && echo '{"session_id":"me","cwd":"'"$R"'"}' | python3 "$S/check_anchor.py" --hook 2>&1)
has "$out" "ANCHOR CONFLICT: $R already hosts" && ok "3l the directory the hook is given counts, not the one the guard runs in" || bad "3l: $out"
rm -rf "$HOME/.claude"
down "$P"; up "$R" bash -c 'echo up > "$UP"; exec sleep 300'
[ -z "$(hook)" ] && ok "3e a shell in the checkout is no second session" || bad "3e: $(hook)"
down "$P"

# --- 4) which processes are Claude Code
up "$R" "$TMP/claude/versions/9.9.9" "$idle"
[ "$(ask live)" = "claude claude:$P $R" ] && ok "4a one started by its version's path" || bad "4a: $(ask live)"
down "$P"
up "$R" bash -c 'exec -a rg "$0" "$1"' "$TMP/claude/versions/9.9.9" "$idle"
[ -z "$(ask live)" ] && ok "4b the same program run as a search tool is not one" || bad "4b: $(ask live)"
down "$P"
up "$R" "$TMP/bin/node" "$idle"
[ -z "$(ask live)" ] || bad "4c any node counts: $(ask live)"
row "$HOME/.claude/sessions" "$P" a-node-session "$R"
[ "$(ask live)" = "claude a-node-session $R" ] && ok "4c a node is one where a registry row names it, and not otherwise" || bad "4c: $(ask live)"
down "$P"
[ -z "$(ask live)" ] && ok "4d a row whose process has ended is nobody" || bad "4d: $(ask live)"
rm -rf "$HOME/.claude"
up "$R" "$TMP/bin/claude" "$idle" child "$TMP/bin/claude"
kid=$(PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; print(*[p.pid for p in A.processes() if p.ppid == int(sys.argv[1])])' "$P")
[ "$(ask live)" = "claude claude:$kid $R" ] && ok "4e a wrapper script around Claude Code is not counted beside it" || bad "4e ($P, $kid): $(ask live)"
row "$HOME/.claude/sessions" "$P" the-parent "$R"
[ "$(ask live | sort)" = "$(printf 'claude claude:%s %s\nclaude the-parent %s' "$kid" "$R" "$R")" ] \
    && ok "4f one with a row is a session, whatever it has started" || bad "4f: $(ask live)"
down "$kid" "$P"; rm -rf "$HOME/.claude"
mkdir -p "$R/other"; CHILD_DIR="$R/other" up "$R" "$TMP/bin/claude" "$idle" child "$TMP/bin/claude"
kid=$(PYTHONPATH="$S" python3 -c 'import sys, agent_sessions as A; print(*[p.pid for p in A.processes() if p.ppid == int(sys.argv[1])])' "$P")
[ "$(ask live | sort)" = "$(printf 'claude claude:%s %s\nclaude claude:%s %s/other' "$P" "$R" "$kid" "$R" | sort)" ] \
    && ok "4e' one whose child works in another directory is a session of its own" || bad "4e' ($P, $kid): $(ask live)"
down "$kid" "$P"
# two homes with a row for one pid: the row whose start is the process's
up "$R" "$TMP/bin/claude" "$idle"; f4=0
for exact in .claude .claude-b; do
    inexact=.claude; [ "$exact" = .claude ] && inexact=.claude-b
    row "$HOME/$exact/sessions" "$P" exact "$R"; mkdir -p "$HOME/$inexact/sessions"
    printf '{"sessionId":"inexact","pid":%s,"cwd":"%s"}\n' "$P" "$R" > "$HOME/$inexact/sessions/$P.json"
    [ "$(ask live)" = "claude exact $R" ] || { bad "4h exact in $exact: $(ask live)"; f4=1; }
    rm -rf "$HOME/.claude" "$HOME/.claude-b"
done
[ "$f4" = 0 ] && ok "4h of two homes' rows for one process, the one with its start time wins"
# one whose directory is gone has no repo to ask, so its path says which it is in
down "$P"; mkdir "$R/going"; up "$R/going" "$TMP/bin/claude" "$idle"; rmdir "$R/going"
out=$(python3 "$S/list_sessions.py" --repo "$R" 2>&1 >/dev/null)
has "$out" "a Claude Code (pid $P) is running in" && ok "4i list_sessions names one whose directory is gone" || bad "4i: $out"
down "$P"
# a zombie works nowhere
out=$(cd "$R" && PYTHONPATH="$S" python3 -c '
import os, time, agent_sessions as A
pid = os.fork()
if not pid: os._exit(0)
while A._proc_stat(pid)[1][0] != "Z": time.sleep(0.05)
print(pid in [p.pid for p in A.processes()], os.getpid() in [p.pid for p in A.processes()])')
[ "$out" = "False True" ] && ok "4g a zombie is passed over" || bad "4g: $out"

# --- 5) this session among its ancestors: a Claude Code whose process is named node, started from another's shell
cat > "$TMP/nest.py" <<'PY'
import json, os, subprocess, sys, time
import agent_sessions as A
if sys.argv[1] == "outer":
    subprocess.run([os.path.join(os.path.dirname(sys.argv[2]), "node"), __file__, "inner", sys.argv[2]], check=True)
else:
    me = os.getpid()
    reg = os.path.expanduser("~/.claude/sessions"); os.makedirs(reg, exist_ok=True)
    ask = ["python3", "-c", "import agent_sessions as A; p = A._ancestor_pids(); print(%d in p, %d in p, A._partial_view())" % (me, os.getppid())]
    early = subprocess.run(ask, capture_output=True, text=True, env={**os.environ, "CLAUDECODE": ""}).stdout
    with open(f"{reg}/{me}.json", "w") as f:
        json.dump({"sessionId": "inner", "pid": me, "cwd": os.getcwd(), "procStart": str(A._proc_start_ticks(me))}, f)
    late = subprocess.run(ask, capture_output=True, text=True, env={**os.environ, "CLAUDECODE": "1"})
    print(early.strip(), "/", late.stdout.strip() + late.stderr)
PY
out=$(cd "$R" && PYTHONPATH="$S" "$TMP/bin/claude" "$TMP/nest.py" outer "$TMP/bin/claude" 2>&1)
[ "$out" = "True True None / True False None" ] \
    && ok "5a a session whose process is named node finds itself, and the one it was started from is another" || bad "5a: $out"
rm -rf "$HOME/.claude"
out=$(PYTHONPATH="$S" python3 -c '
import os, agent_sessions as A
print(1 in A._ancestors())
A._ancestors = lambda: [os.getpid(), 77, 1]
A._comm = lambda pid: {1: "claude"}.get(pid, "sh")
os.environ["CLAUDECODE"] = "1"
print(A._partial_view())')
has "$out" "None" && ok "5b process 1 is asked too: a container's Claude Code can be that one" || bad "5b: $out"

# --- 6) section 4, row 1: there is no /proc
np='A.procfs_available = lambda: False'
has "$(ask working "$np")" "^blind: which process works where: there is no /proc" && ok "6a no /proc: the reaper's question is cannot see" || bad "6a: $(ask working "$np")"
has "$(ask live "$np")" "^blind: claude sessions: no .*/.claude/sessions" && ok "6b no /proc and no registry: cannot see" || bad "6b: $(ask live "$np")"
mkdir -p "$HOME/.claude/sessions"; printf '{"sessionId":"onthemac","pid":4194304,"cwd":"%s"}\n' "$R" > "$HOME/.claude/sessions/1.json"
out=$(CADENCE_AGENTS="claude,gemini" ask live "$np")
[ "$out" = "claude onthemac $R
blind: gemini sessions: no /proc to find its processes by" ] && ok "6c no /proc: Claude Code's sessions come from the registry, and a listed tool's cannot be seen" || bad "6c: $out"
rm -rf "$HOME/.claude"

# --- 7) row 2: only part of the machine's processes is seen, by each of three signs
f7=0
sign() { # <name> <stand-in> <the reason>
    local q; for q in live working; do has "$(ask $q "$2")" "^blind: every running process: .*$3" || { bad "7 $1, $q(): $(ask $q "$2")"; f7=1; }; done; }
sign "another set of process numbers" 'A._proc_self = lambda: "2"' "/proc is of another set of process numbers"
sign "/proc/self that cannot be read" 'def _s(): raise PermissionError(13, "Permission denied")
A._proc_self = _s' "/proc/self cannot be read"
sign "bwrap" 'c = A._comm; A._comm = lambda pid: "bwrap" if pid == 1 else c(pid)' "process 1 is bwrap"
alone='os.environ["CLAUDECODE"] = "1"; A._ancestors = lambda: [os.getpid(), 1]'
sign "CLAUDECODE and no Claude Code above" "$alone" "CLAUDECODE is set and no ancestor .*unset CLAUDECODE"
[ "$f7" = 0 ] && ok "7a each of the three signs: cannot see, for the reaper and the others"
[ -z "$(ask live | grep '^blind')$(ask working | grep '^blind')" ] && ok "7b with none of them: nothing is blind" || bad "7b: $(ask live) $(ask working)"
out=$(ask live "os.environ['CLAUDECODE'] = '1'; me = os.getpid(); A._ancestors = lambda: [me, 71, 72, 73]; A._comm = lambda pid: {71: 'codex', 72: 'sh', 73: 'claude'}.get(pid, '')")
has "$out" "every running process" && bad "7c: $out" || ok "7c a Codex that Claude Code started, which inherits CLAUDECODE, is looked past"
# the reaper removes nothing and gives the reason, and the guard says cannot see beside what was found
landed partial; cp "$W/scripts/agent_sessions.py" "$TMP/adapter"
printf '\n_proc_self = lambda: "2"\n' >> "$W/scripts/agent_sessions.py"
out=$(reap)
[ -d "$T" ] && has "$out" "^warn: cannot see every running process: /proc is of another set.* not reaping anything" && has "$out" "partial .*idle=?" \
    && ok "7d the reaper removes nothing, and its warning gives the reason" || bad "7d: $out"
cp "$TMP/adapter" "$W/scripts/agent_sessions.py"; reap >/dev/null
up "$R" "$TMP/bin/claude" "$idle"
out=$(ask live "$alone")
has "$out" "^claude claude:$P $R" && has "$out" "^blind: every running process" && ok "7e beside what was found" || bad "7e: $out"

# --- 8) row 3: a Claude Code process whose directory cannot be read (P is one, in the checkout)
f8=0
for q in live working; do
    out=$(ask $q "hide($P)")
    has "$out" "^blind: claude sessions: the directory of claude (pid $P) cannot be read" || { bad "8a $q(): $out"; f8=1; }
    out=$(ask $q "hide($P); A._is_mine = lambda pid: False")
    [ -z "$(grep "$P" <<< "$out")" ] || { bad "8b $q(): $out"; f8=1; }
done
out=$(CADENCE_AGENTS=gemini ask working "hide($P)"); has "$out" "(pid $P) cannot be read" || { bad "8a unlisted: $out"; f8=1; }
[ "$f8" = 0 ] && ok "8a with no row: cannot see, naming it, where it is this user's; passed over where it is not"
row "$HOME/.claude/sessions" "$P" hidden-one "$R/sub"
out=$(ask live "hide($P); A._is_mine = lambda pid: False"); out2=$(ask working "hide($P); A._is_mine = lambda pid: False" | grep "^claude")
[ "$out" = "claude hidden-one $R/sub" ] && [ "$out2" = "claude $P $R/sub" ] \
    && ok "8b its registry row gives the directory, whoever runs it" || bad "8b: $out / $out2"
down "$P"; rm -rf "$HOME/.claude"
out=$(PYTHONPATH="$S" python3 -c 'import os, agent_sessions as A; print(A._is_mine(os.getpid()), A._is_mine(1) == (os.getuid() == 0), A._is_mine(4194304))')
[ "$out" = "True True False" ] && ok "8c whose a process is: this user's, another's, and nobody's once it has ended" || bad "8c: $out"
# node, and this run's own registry says it is Claude Code: one named claude would stop every other reaper on the machine
landed hidden; up "$T" "$TMP/bin/node" "$idle" hide
mkdir -p "$HOME/.claude/sessions"; printf '{"sessionId":"h","pid":%s,"procStart":"%s"}\n' "$P" "$(start_of "$P")" > "$HOME/.claude/sessions/$P.json"
if readlink "/proc/$P/cwd" >/dev/null 2>&1; then
    ok "8d a process that hides its directory: skipped (this user can read any)"
else
    out=$(reap)
    [ -d "$T" ] && has "$out" "^warn: cannot see .*the directory of node (pid $P) cannot be read.* not reaping anything" \
        && ok "8d the reaper, with a real one: removes nothing, and names it" || bad "8d: $out"
fi
down "$P"; rm -rf "$HOME/.claude"

# --- 9) row 4: the same for the other tools, where `agents` lists them
f9=0
mkdir -p "$TMP/npm/bin"; cp "$idle" "$TMP/npm/bin/gemini"
for t in codex gemini grok; do
    if [ "$t" = gemini ]; then up "$R" "$TMP/bin/node" "$TMP/npm/bin/gemini";
    else GROK_HOME="$TMP/quiet-grok" up "$R" "$TMP/bin/$t" "$idle"; fi  # a home of its own: every run on the machine that lists grok reads a running one's
    for q in live working; do
        out=$(CADENCE_AGENTS="claude,$t" ask $q "hide($P)")
        has "$out" "^blind: $t sessions: the directory of .* (pid $P) cannot be read" || { bad "9 $t listed, $q(): $out"; f9=1; }
        out=$(CADENCE_AGENTS="claude,$t" ask $q "hide($P); A._is_mine = lambda pid: False")$(ask $q "hide($P)")
        [ -z "$(grep "$P" <<< "$out")" ] || { bad "9 $t another user's, or not listed, $q(): $out"; f9=1; }
    done
    [ "$t" = grok ] || down "$P"
done
[ "$f9" = 0 ] && ok "9a Codex, Gemini CLI and Grok Build: cannot see where listed and this user's, else passed over"
mkdir -p "$HOME/.grok"
grow() { printf '[{"session_id":"%s","pid":%s,"pid_start":%s,"cwd":"%s"}]' "$1" "$2" "$3" "$4" > "$HOME/.grok/active_sessions.json"; }
grow its-row "$P" "$(start_of "$P")" "$R/there"
out=$(CADENCE_AGENTS="claude,grok" ask live "hide($P)"); out2=$(CADENCE_AGENTS="claude,grok" ask working "hide($P)")
has "$out" "^grok its-row $R/there" && has "$out2" "^grok $P $R/there" && ! has "$out$out2" "(pid $P) cannot be read" \
    && ok "9b a Grok Build row for it is asked first" || bad "9b: $out / $out2"

# --- 10) row 5: Grok Build's own lists, for the reaper too
grow second "$P" "$(start_of "$P")" "$R/elsewhere"
has "$(ask working)" "^grok $P $R/elsewhere" && ok "10a a session it holds in another directory keeps that one" || bad "10a: $(ask working)"
# TD-545: a directory no path can hold (a NUL, half of a surrogate pair) in its row: the one /proc shows is taken. One with
# a byte that is no UTF-8 (\udc80) is a path, and is kept. The guard, the list and the reaper each do their work
n=0; mkdir -p "$PS"
printf '{"type":"user","timestamp":"%s","message":{"content":"past work"}}\n' "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)" > "$PS/bbbbbbbb-0000-0000-0000-000000000000.jsonl"
for v in "$R/a\\u0000b" "$R/\\ud83d" "$R/\\udc80"; do
    n=$((n+1)); grow odd-row "$P" "$(start_of "$P")" "$v"
    out=$(CADENCE_AGENTS="claude,grok" hook)
    has "$out" "ANCHOR CONFLICT" && has "$out" "grok session odd-row (pid $P" && ! has "$out" "Traceback" \
        && ok "10c a row's directory of $v: the guard names the session" || bad "10c guard, $v: $out"
    out=$(cd "$R" && CADENCE_AGENTS="claude,grok" python3 "$S/list_sessions.py" --repo "$R" 2>&1); rc=$?
    [ "$rc" = 0 ] && has "$out" "^● bbbbbbbb-" && ! has "$out" "Traceback" && ok "10c a row's directory of $v: the list is made" || bad "10c list, $v: rc=$rc $out"
    landed "odd-grok$n"; out=$(CADENCE_AGENTS="claude,grok" reap)
    [ ! -d "$T" ] && ! has "$out" "^warn:" && ok "10c a row's directory of $v: the reaper removes a landed worktree" || bad "10c reaper, $v: $out"
done
rm -r "$HOME/.claude"
grow odd-row "$P" "$(start_of "$P")" "$R/a\\u0000b"
out=$(CADENCE_AGENTS="claude,grok" ask live "hide($P)")
has "$out" "^blind: grok sessions: the directory of .* (pid $P) cannot be read" && ok "10d and where the process hides its own too: cannot see" || bad "10d: $out"
f10=0
blind10() { # <what> <the reason>: for both questions where grok is listed, for neither where it is not
    local q; for q in live working; do
        has "$(CADENCE_AGENTS="claude,grok" ask $q "${3:-}")" "^blind: grok sessions: .*$2" || { bad "10 $1, $q(): $(CADENCE_AGENTS="claude,grok" ask $q "${3:-}")"; f10=1; }
        has "$(ask $q "${3:-}")" "^blind" && { bad "10 $1, not listed, $q(): $(ask $q "${3:-}")"; f10=1; }; done; }
grow dead 4194304 1 "$R"; blind10 "a row naming no running process" "lists session dead (pid 4194304), which /proc does not show running"
echo '[{"id":"x"}]' > "$HOME/.grok/active_sessions.json"; blind10 "a row that cannot be used" "holds a row naming no pid and pid_start"
echo '{' > "$HOME/.grok/active_sessions.json"; blind10 "a list that cannot be read" "active_sessions.json unreadable"
down "$P"; rm -r "$HOME/.grok"
blind10 "a leader" "a leader (pid 4194304) is running" 'A._grok_procs = lambda: ({}, [4194304])'
[ "$f10" = 0 ] && ok "10b a leader, a dead row, one that cannot be used and an unreadable list: cannot see where grok is listed"

# --- 11) row 6: a tool with no backend, and settings that cannot be read
has "$(CADENCE_AGENTS="claude,othertool" ask working)" "^blind: othertool sessions: no backend for othertool" \
    && ok "11a a listed tool with no backend: the reaper cannot see" || bad "11a: $(CADENCE_AGENTS="claude,othertool" ask working)"
mkdir -p "$R/docs"; printf 'agents = "claude\n' > "$R/docs/cadence.toml"
has "$(ask working)" "^blind: the agents setting could not be read" && ok "11b settings that cannot be read: the reaper cannot see" || bad "11b: $(ask working)"
rm -r "$R/docs"

# --- 12) a login's folder that is there and cannot be read may name a session whose process is node: for the guard alone
mkdir -p "$HOME/.claude"; touch "$HOME/.claude/sessions"
has "$(ask live)" "^blind: claude sessions: .*/.claude/sessions unreadable" && [ -z "$(ask working | grep '^blind')" ] \
    && ok "12 an unreadable registry: the guard and the index cannot see, the reaper has seen every directory" || bad "12: $(ask live) / $(ask working)"
rm -r "$HOME/.claude"

# --- 13) /proc that cannot be listed is never an empty answer
lost='def none(): raise PermissionError(13, "Permission denied")
A.processes = none'
# ... and one process that cannot be read for want of anything but leave (no file descriptor left) is not one that has ended
few='def few(pid): raise OSError(24, "Too many open files")
A.%s = few'
for f in _read_stat _proc_cwd; do
    has "$(ask working "$(printf "$few" $f)")" "^blind: the running processes: /proc cannot be read (Too many open files" \
        && ok "13a $f() out of file descriptors: cannot see" || bad "13a $f: $(ask working "$(printf "$few" $f)")"
done
has "$(ask working "$(printf "$few" _proc_cwd)")" "open files, for .*, pid [0-9]*)" && ok "13b it names the process" || bad "13b: $(ask working "$(printf "$few" _proc_cwd)")"
has "$(ask working "$lost")" "^blind: the running processes: /proc cannot be read" && has "$(ask live "$lost")" "^blind: the running processes: /proc cannot be read" \
    && ok "13 /proc that cannot be listed: cannot see" || bad "13: $(ask working "$lost")"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
