#!/usr/bin/env bash
# The line each suite run leaves of what it used (TD-360): suite_slot.py's use.jsonl, written by precheck.py for
# its command and by a holder that called take() itself; and `suite_slot.py usage`, which reads it.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
unset CLAUDE_CONFIG_DIR CODEX_HOME GEMINI_CLI_HOME GROK_HOME  # each names a real login's folder, which would be read (TD-512)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPTS="$DC/files/scripts"
TMP=$(mktemp -d)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$TMP"' EXIT
export CADENCE_PRECHECK_DIR="$TMP/pre"; mkdir -p "$CADENCE_PRECHECK_DIR"   # TD-306: never the machine's /var/tmp
export HOME="$TMP/home" CADENCE_SUITE_DIR="$TMP/suites"
unset CADENCE_SUITE_SLOT CADENCE_SUITE_SID CADENCE_SUITE_UNATTENDED
export AGENT_CADENCE_REG_DIR="$TMP/reg"; mkdir -p "$AGENT_CADENCE_REG_DIR"   # the machine's cadence.toml (TD-328)
mkdir -p "$HOME"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
py() { PYTHONPATH="$SCRIPTS" python3 -c "$@"; }

cat > "$TMP/hold.py" <<'EOF'
import sys, time, suite_slot as S
S.room = lambda others: None   # a holder's own take of a higher slot never waits on this machine's memory
s = S.take("PR 1", repo="r", sid="sess-1")
open(sys.argv[2], "w").write("none" if s is None else f"{s.n} {s.env()['CADENCE_SUITE_SLOT']}")
time.sleep(float(sys.argv[1]))
EOF
hold() { PYTHONPATH="$SCRIPTS" python3 "$TMP/hold.py" "$1" "$2" & }
waitfor() { for _ in $(seq 1 300); do [ -s "$1" ] && return 0; sleep 0.1; done; return 1; }

nwait() { PYTHONPATH="$SCRIPTS" python3 -c 'import suite_slot as S; print(len(S.waiters()))'; }
until_n() { for _ in $(seq 1 300); do [ "$(nwait)" = "$1" ] && return 0; sleep 0.1; done; return 1; }

# a bare origin, PR 7, a docs-only head for it, gh a shim (as test_suite_slot.sh)
export XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t PRECHECK_HEAD_WAIT=0
unset CADENCE_FORGE
FAKE="$TMP/fake"; BIN="$TMP/bin"; mkdir -p "$FAKE" "$BIN"
cat > "$BIN/gh" <<'SHIM'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view") echo x >> "$FAKE_DIR/views"
    # TD-357: from the second read on, what the PR has become (`fail`: the forge does not answer)
    if [ "$(wc -l < "$FAKE_DIR/views")" -gt 1 ] && [ -e "$FAKE_DIR/pr2.json" ]; then
      grep -qx fail "$FAKE_DIR/pr2.json" && { echo "HTTP 502" >&2; exit 1; }
      cat "$FAKE_DIR/pr2.json"
    else cat "$FAKE_DIR/pr.json"; fi ;;
  "api repos/"*) exit 0 ;;
  "api -X") printf '%s\n' "$*" >> "$FAKE_DIR/posts"; echo '{}' ;;
  *) exit 64 ;;
esac
SHIM
chmod +x "$BIN/gh"; export FAKE_DIR="$FAKE" PATH="$BIN:$PATH"
R="$TMP/repo"
git init -q --bare -b main "$R.git"; git clone -q "$R.git" "$R" 2>/dev/null
git -C "$R" checkout -q -b main 2>/dev/null; echo b > "$R/b"; git -C "$R" add -A; git -C "$R" commit -qm b; git -C "$R" push -q -u origin main
SHA=$(git -C "$R" rev-parse HEAD); git -C "$R" push -q origin "HEAD:refs/pull/7/head"
printf '{"number":7,"url":"u","state":"OPEN","title":"t","body":"","baseRefName":"main","headRefName":"t","headRefOid":"%s","files":[],"isCrossRepository":false}' "$SHA" > "$FAKE/pr.json"
mkdir -p "$R/docs"
cfg() { printf 'precheck = "%s"\n' "$1" > "$R/docs/cadence.toml"; }
run() { ( cd "$R" && python3 "$SCRIPTS/precheck.py" "$@" 2>&1 ); }

git -C "$R" checkout -q -b docs; echo n > "$R/docs/note.md"; git -C "$R" add docs/note.md; git -C "$R" commit -qm d
DSHA=$(git -C "$R" rev-parse HEAD); git -C "$R" checkout -q main; mkdir -p "$R/docs" "$CADENCE_SUITE_DIR"
paths='[precheck-paths]\n"docs/*.md" = "echo NARROW"\n'

# --- TD-360: each run leaves one line of what it used in use.jsonl
USE="$CADENCE_SUITE_DIR/use.jsonl"
cat > "$TMP/last.py" <<'PY'
# last.py EXPR: the lines are `ls`, the last is `r`; prints OK, or the line when EXPR is false
import json, os, sys, time
ls = [json.loads(x) for x in open(os.environ["CADENCE_SUITE_DIR"] + "/use.jsonl")]; r = ls[-1]
print("OK" if eval('(' + sys.argv[1] + ')') else json.dumps(ls))
PY
last() { python3 "$TMP/last.py" "$1" 2>&1; }
KEYS='set(r) == set("at repo what cmd scope commit ended waited_s ran_s cpu_s peak_mem mem_by others limit unattended cores".split())'
# burns CPU for about a second, with 60 MB held
printf 'import time\nx = bytearray(60 << 20)\nfor i in range(0, len(x), 4096): x[i] = 1\nt = time.process_time()\nwhile time.process_time() - t < 1: pass\n' > "$TMP/burn.py"

# 1. a precheck that passes: every field, and the command is its child
cfg "python3 $TMP/burn.py"
out=$(CADENCE_SUITE_UNATTENDED=1 run --pr 7 --no-record); rc=$?
got=$(last "len(ls) == 1 and $KEYS and r['repo'] == 'repo' and r['what'] == 'PR 7' and r['commit'] == '$SHA' and r['scope'] == 'full'
  and r['cmd'].startswith('[cmd ') and len(r['cmd']) == 18 and r['ended'] == 'passed' and r['waited_s'] < 5 and r['ran_s'] >= 1 and r['cpu_s'] >= 0.9
  and r['mem_by'] in ('pss', 'cgroup') and r['peak_mem'] > 60 << 20 and r['others'] == 0 and r['limit'] >= 1 and r['unattended'] is True
  and r['cores'] > 0 and abs(time.time() - r['at']) < 60" | tr '\n' ' ')
[ $rc -eq 0 ] && [ "$got" = "OK " ] && ok "1 a precheck leaves its line, every field set" || bad "1 rc=$rc $got $out"

# 2. a failed one, one ended at the bound (its CPU too, which nobody waited for), and one stopped by a signal
cfg 'exit 3'; run --pr 7 --no-record >/dev/null; rc=$?; a=$(last "len(ls) == 2 and r['ended'] == 'failed'")
cfg "python3 -c 'while True: pass' & wait"; CADENCE_SUITE_MAX=3 run --pr 7 >/dev/null; rc2=$?
b=$(last "len(ls) == 3 and r['ended'] == 'bound' and r['ran_s'] >= 3 and r['cpu_s'] >= 1")
rm -f "$TMP/started"; cfg "touch $TMP/started; echo > $TMP/started; sleep 60"
( cd "$R" && exec python3 "$SCRIPTS/precheck.py" --pr 7 ) > "$TMP/err" 2>&1 & P=$!; waitfor "$TMP/started"; kill $P; wait $P; rc3=$?
c=$(last "len(ls) == 4 and r['ended'] == 'stopped' and r['ran_s'] is not None")
[ "$rc $rc2 $rc3 $a $b $c" = "1 124 143 OK OK OK" ] && ok "2 failed, bound and stopped runs say so" || bad "2 rc=$rc $rc2 $rc3 a=$a b=$b c=$c" "$(tail -5 "$TMP/err")"

# 3. stopped while it waits: the wait, and no run; a PR that changed meanwhile: not-run
echo 1 > "$CADENCE_SUITE_DIR/limit"; cfg 'echo ran'; rm -f "$TMP/h27"
hold 90 "$TMP/h27"; H=$!; waitfor "$TMP/h27"
( cd "$R" && exec python3 "$SCRIPTS/precheck.py" --pr 7 ) > "$TMP/err" 2>&1 & P=$!; until_n 1; sleep 1; kill $P; wait $P; rc=$?
kill -9 $H; wait $H 2>/dev/null
a=$(last "len(ls) == 5 and r['ended'] == 'stopped' and r['waited_s'] >= 0.5 and r['ran_s'] is r['cpu_s'] is r['peak_mem'] is None and r['limit'] == 1")
sed "s/OPEN/MERGED/" "$FAKE/pr.json" > "$FAKE/pr2.json"; rm -f "$TMP/h27" "$FAKE/views"
hold 90 "$TMP/h27"; H=$!; waitfor "$TMP/h27"
run --pr 7 > "$TMP/o27" & P=$!; until_n 1; sleep 1.5; kill -9 $H; wait $H 2>/dev/null; wait $P; rc2=$?
b=$(last "len(ls) == 6 and r['ended'] == 'not-run' and r['waited_s'] >= 1 and r['ran_s'] is None")
rm -f "$FAKE/pr2.json"
[ "$rc $rc2 $a $b" = "143 2 OK OK" ] && ok "3 a run stopped in line, or overtaken, leaves its wait; a killed holder leaves nothing" || bad "3 rc=$rc $rc2 a=$a b=$b"

# 4. a docs-only run takes no slot and leaves a line with no wait
git -C "$R" push -q -f origin "$DSHA:refs/pull/7/head"; cp "$FAKE/pr.json" "$TMP/pr.keep"; sed -i "s/$SHA/$DSHA/" "$FAKE/pr.json"
printf "precheck = \"echo FULL\"\n$paths" > "$R/docs/cadence.toml"
run --pr 7 --no-record >/dev/null; rc=$?
a=$(last "len(ls) == 7 and $KEYS and r['scope'] == 'docs-only' and r['ended'] == 'passed' and r['waited_s'] is None and r['ran_s'] is not None and r['commit'] == '$DSHA'")
cp "$TMP/pr.keep" "$FAKE/pr.json"; git -C "$R" push -q -f origin "$SHA:refs/pull/7/head"
[ "$rc $a" = "0 OK" ] && ok "4 a docs-only run leaves a line with no wait" || bad "4 rc=$rc $a"

# 5. a holder that called take() is the suite. ended() writes its line once and keeps the slot; it may move HOME
# and the slots first; a fork of it writes nothing, and no thread or child of ours is there (Python 3.12 warns of a fork beside a thread)
cat > "$TMP/suite.py" <<'PY'
import os, subprocess, sys, time, suite_slot as S
s = S.take("by hand", repo="r2", unattended=False)
os.environ["CADENCE_SUITE_DIR"] = os.environ["HOME"] = sys.argv[2]
import threading
assert threading.active_count() == 1
try:
    os.waitpid(-1, os.WNOHANG); sys.exit("a child that is not the suite's own")
except ChildProcessError:
    pass
pid = os.fork()
if pid == 0:
    sys.exit(0)   # runs this process's atexit too
os.waitpid(pid, 0)
subprocess.run([sys.executable, sys.argv[3]], check=True)
if sys.argv[1] != "-":
    s.ended(sys.argv[1]); s.ended("failed")
    print("held", os.fstat(s.fd).st_size > 0)
if sys.argv[1] == "failed":
    s.release()
PY
suite() { PYTHONPATH="$SCRIPTS" python3 -W error "$TMP/suite.py" "$1" "$TMP/else" "$TMP/burn.py" 2>&1; }
o=$(suite passed); a=$(last "len(ls) == 8 and $KEYS and r['what'] == 'by hand' and r['repo'] == 'r2' and r['ended'] == 'passed' and r['cpu_s'] >= 0.9
  and r['peak_mem'] > 60 << 20 and r['waited_s'] is not None and r['cmd'] is r['commit'] is r['scope'] is None and r['unattended'] is False" | tr '\n' ' ')
o2=$(suite failed); b=$(last "len(ls) == 9 and r['ended'] == 'failed'")
o3=$(suite -); c=$(last "len(ls) == 10 and r['ended'] is None and r['cpu_s'] >= 0.9")
[ "$o|$o2|$o3|$a|$b|$c" = "held True|held True||OK |OK|OK" ] && [ ! -e "$TMP/else/use.jsonl" ] \
  && ok "5 a take() holder's line: by ended(), or at its exit with ended null" || bad "5 o=$o o2=$o2 o3=$o3 a=$a b=$b c=$c" "$(tail -5 "$TMP/err")"

# 6. a run nested in a holder leaves nothing: take(), a full precheck and a docs-only one
rm -f "$TMP/h30"; hold 90 "$TMP/h30"; H=$!; waitfor "$TMP/h30"; line=$(cat "$TMP/h30"); n0=$(wc -l < "$USE")
CADENCE_SUITE_SLOT="${line#* }" py 'import suite_slot as S; S.take("x"); u = S.Use("y"); u.begin(); u.finish("passed")'
cfg 'echo ran'; CADENCE_SUITE_SLOT="${line#* }" run --pr 7 --no-record >/dev/null; rc=$?
kill -9 $H; wait $H 2>/dev/null
[ $rc -eq 0 ] && [ "$(wc -l < "$USE")" = "$n0" ] && ok "6 a nested run leaves no line" || bad "6 rc=$rc $n0 -> $(wc -l < "$USE")"

# 7. what cannot be written or measured changes no verdict or exit code
rm -f "$FAKE/posts"; r=""
for d in /proc/nope "$TMP/afile" "$TMP/blocked"; do
  echo x > "$TMP/afile"; mkdir -p "$TMP/blocked/use.jsonl"   # a directory where the file goes
  cfg 'exit 0'; CADENCE_SUITE_DIR="$d" run --pr 7 --no-reuse > "$TMP/o31" 2>&1; r+="$? "
  cfg 'exit 3'; CADENCE_SUITE_DIR="$d" run --pr 7 --no-reuse >> "$TMP/o31" 2>&1; r+="$? "
done
CADENCE_SUITE_DIR="$TMP/blocked" py 'import sys, suite_slot as S; S.take("x"); sys.exit(5)' 2>/dev/null; r+="$? "
py 'import sys, suite_slot as S
def no(*a): raise RuntimeError("no")
S.Use._sampler = S._procs = S._rusage = S._cores = S._own_cgroup = no
s = S.take("blind"); s.ended("passed"); sys.exit(6)' 2>/dev/null; r+="$?"
a=$(last "r['what'] == 'blind' and r['ended'] == 'passed' and r['cpu_s'] is r['peak_mem'] is r['mem_by'] is r['cores'] is None and r['ran_s'] is not None")
[ "$r $a" = "0 1 0 1 0 1 5 6 OK" ] && [ "$(grep -c "state=success" "$FAKE/posts")" = 3 ] && grep -q "is not recorded" "$TMP/o31" \
  && ok "7 an unwritable directory or an unreadable figure changes no verdict or exit code" || bad "7 r=$r a=$a $(cat "$TMP/o31")"

# 7b. a signal while the record is being started: the run's own exit code stands, and the line is written
out=$(py 'import suite_slot as S
def sig(): raise SystemExit(143)
for name in ("_rusage", "_own_cgroup", "_cores", "limit"):
    was = getattr(S, name); u = S.Use(name); setattr(S, name, lambda *a: sig())
    try: u.begin(1)
    except SystemExit as e: setattr(S, name, was); u.end("stopped"); u.finish("stopped"); print(e.code, S.read_use()[-1]["what"] == name, S.read_use()[-1]["ended"])' 2>&1 | sort | uniq -c | tr -s ' ')
[ "$out" = " 4 143 True stopped" ] && ok "7b a signal at any step of the record's start keeps the exit code and the line" || bad "7b $out"

# 7c. a stop while the holder forks is never lost, and the sampler ends with it. Suites of this tree run beside this
# one, with samplers of their own (TD-375): only those of the holders started here count, by the pid each watches
cat > "$TMP/forks.py" <<'PY'
import os, signal, sys, time, suite_slot as S
def stop(*a): raise SystemExit(143)
signal.signal(signal.SIGTERM, stop)
s = S.take("forks"); open(sys.argv[1], "w").write("x"); end = time.time() + 20
while time.time() < end:
    pid = os.fork()
    if pid == 0: os._exit(0)
    os.waitpid(pid, 0)
PY
samplers() {   # samplers PID...: the live samplers of this tree that watch one of PID...
  ps -A -o args= | awk -v me="$SCRIPTS/suite_slot.py" -v pids="$*" 'BEGIN { n = split(pids, a, " ") }
    { for (i = 1; i <= n; i++) if (index($0, me " _watch " a[i] " ")) print "sampler of " a[i] }'
}
rm -f "$TMP/h7"; CADENCE_SUITE_DIR="$TMP/other" hold 90 "$TMP/h7"; H=$!; waitfor "$TMP/h7"   # another suite, alive throughout
r=""; own=""; for i in 1 2 3 4 5 6; do rm -f "$TMP/f7"; PYTHONPATH="$SCRIPTS" python3 "$TMP/forks.py" "$TMP/f7" 2>/dev/null & P=$!; own+="$P "; waitfor "$TMP/f7"; sleep 0.3; kill $P; wait $P; r+="$? "; done
left=x; for _ in $(seq 100); do left=$(samplers $own); [ -z "$left" ] && break; sleep 0.1; done
other=$(samplers $H)   # found while its holder lives, so one left by the six would be found too
kill -9 $H; wait $H 2>/dev/null
[ "$r" = "143 143 143 143 143 143 " ] && [ -z "$left" ] && [ "$other" = "sampler of $H" ] \
  && ok "7c a stop while the suite forks stands, and no sampler of it is left, another suite's beside it" \
  || bad "7c r=$r started=$own left=$left; the other suite's ($H): $other; all: $(ps -A -o pid=,ppid=,etimes=,stat=,args= | grep -F "$SCRIPTS/suite_slot.py _watch" | grep -v grep)"

# 7d. a precheck stopped, or failing, between its slot and its run still leaves its line, and its error
pc() { ( cd "$R" && PYTHONPATH="$SCRIPTS" python3 -c 'import os, signal, sys, precheck as P
def stop(): os.kill(os.getpid(), signal.SIGTERM)
def full(*a, **k): raise OSError(28, "no space")
if sys.argv[1] == "stop": P.tree_dir = stop
else: P.tempfile.mkdtemp = full
sys.exit(P.main(["--pr", "7"]))' "$1" ) >/dev/null 2>&1; }
cfg 'echo ran'; n0=$(wc -l < "$USE")
pc stop; r=$?; a=$(last "len(ls) == $n0 + 1 and r['ended'] == 'stopped' and r['ran_s'] is None and r['waited_s'] is not None")
pc full; r2=$?; b=$(last "len(ls) == $n0 + 2 and r['ended'] == 'not-run' and r['ran_s'] is None")
[ "$r $r2 $a $b" = "143 1 OK OK" ] && ok "7d stopped or failing before its run, a precheck leaves its line" || bad "7d r=$r $r2 a=$a b=$b"

# 7e. TD-413: stopped after its command started and before the record's begin(), a run has its time, and null for what was
# not measured; a command that could not be started never ran. `begin` stops in begin(), `thread` just after the Popen,
# `popen`, `int` (a Ctrl-C) and `hup` inside the Popen call, once the process is there. TD-449: each leaves no process of the command
early() { rm -f "$TMP/started" "$TMP/pid"; ( cd "$R" && PYTHONPATH="$SCRIPTS" python3 -c 'import os, signal, subprocess, sys, time, precheck as P
how, started = sys.argv[1:]
rmtree = P.T.force_rmtree
def slow(*a, **k):   # the cleanup takes a second, which is no part of the run
    open(started + ".cleanup", "w").write(str(time.time())); time.sleep(1); return rmtree(*a, **k)
P.T.force_rmtree = slow
def stop(*a, **k):
    end = time.monotonic() + 30
    while not os.path.exists(started) and time.monotonic() < end: time.sleep(0.05)
    time.sleep(0.3)   # so that the time it ran is over 0 when rounded
    os.kill(os.getpid(), {"int": signal.SIGINT, "hup": signal.SIGHUP}.get(how, signal.SIGTERM))
real = subprocess.Popen
class Inside(real):
    def _execute_child(self, args, *a, **k):
        super()._execute_child(args, *a, **k)
        if args[:2] == ["bash", "-c"]: stop()
def popen(cmd, *a, **k):
    if cmd[:2] == ["bash", "-c"]: raise OSError(11, "no process")
    return real(cmd, *a, **k)
if how == "begin": P.S.Use.begin = stop
elif how == "thread": P.threading.Thread = stop
elif how in ("popen", "int", "hup"):
    signal.signal(signal.SIGHUP, signal.SIG_DFL)   # the suite itself may run under nohup
    signal.signal(signal.SIGINT, signal.default_int_handler)   # a suite run in the background is started with it ignored
    subprocess.Popen = Inside
else: subprocess.Popen = popen
sys.exit(P.main(["--pr", "7"]))' "$1" "$TMP/started" ) >"$TMP/early.out" 2>&1; }
gone() { local p; p=$(cat "$TMP/pid") && [ -n "$p" ] && ! ps -A -o pgid=,stat= | awk -v g="$p" '$1 == g && $2 !~ /^Z/ { f = 1 } END { exit !f }'; }   # its group is its pid
cfg "echo \$\$ > $TMP/pid; echo > $TMP/started; sleep 60; true"; n0=$(wc -l < "$USE"); r=""; left=""
for how in begin thread popen int hup; do
  early $how; r+="$? $(last "len(ls) == $n0 + 1 and r['ended'] == 'stopped' and r['ran_s'] is not None and 0.2 <= r['ran_s'] and r['cpu_s'] is r['peak_mem'] is r['mem_by'] is None
    and r['others'] == 0 and r['limit'] >= 1 and r['cores'] > 0 and r['at'] <= float(open('$TMP/started.cleanup').read()) + 0.1" | tr '\n' ' ')"; n0=$((n0+1))
  gone || { left+="$how "; kill -9 -- "-$(cat "$TMP/pid")" 2>/dev/null; }
done
early fail; r+="$? $(tail -n 1 "$TMP/early.out" | grep -c '^BlockingIOError: .*no process') $(last "len(ls) == $n0 + 1 and r['ended'] == 'not-run' and r['ran_s'] is r['cpu_s'] is r['peak_mem'] is r['mem_by'] is r['others'] is r['cores'] is None")"
[ "$r" = "143 OK 143 OK 143 OK 130 OK 129 OK 1 1 OK" ] && ok "7e a run stopped as it starts has its time, the cleanup left out; one that could not start has none" || bad "7e $r"
[ -z "$left" ] && ok "7f a run stopped as it starts leaves no process of its command" || bad "7f a process of the command was left, stopped at: $left"

# 7g. TD-468: a second stop changes nothing the first began. The first comes in begin(), or the run ends at its bound or by
# an error of its own; then one more comes at each kill of the command's group, just before it. `clean`: at the cleanup's start,
# and `add` the same with the first inside `git worktree add`, before any command. `lost`: the first was swallowed, as a hook
# or a `__del__` does, so the second counts. SIGINT is the caller's again afterwards, or the run exits 9
twice() { rm -f "$TMP/started" "$TMP/pid" "$TMP/second"; ( cd "$R" && PYTHONPATH="$SCRIPTS" python3 -c 'import os, signal, sys, time, precheck as P
how, second, started, sent = sys.argv[1:]
signal.signal(signal.SIGHUP, signal.SIG_DFL)   # as 7e
signal.signal(signal.SIGINT, signal.default_int_handler)
def stop(sig):
    end = time.monotonic() + 30
    while not os.path.exists(started) and time.monotonic() < end: time.sleep(0.05)
    os.kill(os.getpid(), sig)
def again():
    open(sent, "a").write("x"); stop(getattr(signal, second))
def begin(*a):
    if how == "error": raise RuntimeError("its own")
    if how == "lost":
        try: stop(signal.SIGTERM)
        except SystemExit: again()
    if how in ("stop", "clean"): stop(signal.SIGTERM)
P.S.Use.begin = begin
kill, handle, git = os.killpg, signal.signal, P.git
def add(*a, **k):
    out = git(*a, **k)
    if a[:2] == ("worktree", "add"): open(started, "w").write("x"); stop(signal.SIGTERM)
    return out
def killpg(*a): again(); return kill(*a)
def ignore(sig, h):
    if h is signal.SIG_IGN and not os.path.exists(sent): again()
    return handle(sig, h)
if how == "add": P.git = add
if how in ("clean", "add"): signal.signal = ignore
elif how != "lost": os.killpg = killpg
try: sys.exit(P.main(["--pr", "7", "--no-record"]))
finally:
    if signal.getsignal(signal.SIGINT) is not signal.default_int_handler: os._exit(9)' "$1" "$2" "$TMP/started" "$TMP/second" ) >"$TMP/twice.out" 2>&1; }
r=""; left=""; trees=$(git -C "$R" worktree list | wc -l)
for how in "stop SIGHUP" "stop SIGTERM" "stop SIGINT" "bound SIGTERM" "error SIGHUP" "clean SIGHUP" "add SIGHUP" "lost SIGHUP"; do
  CADENCE_SUITE_MAX=$([ "${how% *}" = bound ] && echo 2 || echo 20) twice $how; r+="$? "
  [ -s "$TMP/second" ] || left+="$how: no second stop; "
  [ "$how" = "add SIGHUP" ] || gone || { left+="$how: a process; "; kill -9 -- "-$(cat "$TMP/pid")" 2>/dev/null; }
  [ "$(git -C "$R" worktree list | wc -l)" = "$trees" ] && [ -z "$(ls -A "$CADENCE_PRECHECK_DIR")" ] || { left+="$how: its worktree; "; rm -rf "$CADENCE_PRECHECK_DIR"/*; git -C "$R" worktree prune; }
done
[ "$r" = "143 143 143 143 1 143 143 129 " ] && [ -z "$left" ] && ok "7g a second stop, just before the kill or the cleanup, leaves no process and no worktree" || bad "7g r=$r left=$left $(tail -n 3 "$TMP/twice.out")"

# 7h. TD-550: stopped inside `git worktree add`, before any command, by a signal or a Ctrl-C, a run is written as stopped, at
# the time it was stopped: the cleanup after it, made to take 2 s here, is no part of it
cfg 'echo ran'; r=""
for sig in SIGTERM SIGINT; do
  rm -f "$TMP/cleanup"; n0=$(wc -l < "$USE")
  ( cd "$R" && PYTHONPATH="$SCRIPTS" python3 -c 'import os, signal, sys, time, precheck as P
signal.signal(signal.SIGINT, signal.default_int_handler)   # as 7e
git, rmtree = P.git, P.T.force_rmtree
def add(*a, **k):
    out = git(*a, **k)
    if a[:2] == ("worktree", "add"): os.kill(os.getpid(), getattr(signal, sys.argv[2]))
    return out
def slow(*a, **k):
    open(sys.argv[1], "w").write(str(time.time())); time.sleep(2); return rmtree(*a, **k)
P.git, P.T.force_rmtree = add, slow
sys.exit(P.main(["--pr", "7", "--no-record"]))' "$TMP/cleanup" $sig ) > "$TMP/h.out" 2>&1
  r+="$? $(last "len(ls) == $n0 + 1 and r['ended'] == 'stopped' and r['ran_s'] is None and r['at'] <= float(open('$TMP/cleanup').read()) + 0.1") "
done
[ "$r" = "143 OK 130 OK " ] && ok "7h stopped while its worktree is made, a run is written as stopped, before the cleanup" || bad "7h $r $(tail -n 3 "$TMP/h.out")"

# 7i. TD-550: a run whose PR changed while it waited puts the caller's signal handlers back, as one that ran does
( cd "$R" && PYTHONPATH="$SCRIPTS" python3 -c 'import signal, sys, precheck as P
sigs = (signal.SIGTERM, signal.SIGHUP, signal.SIGINT)
def mine(*a): pass
for s in sigs: signal.signal(s, mine)
take, during = P.S.take, []
def waited(*a, **k):
    during.extend(signal.getsignal(s) is mine for s in sigs)
    slot = take(*a, **k); slot.waited = 2.0; return slot
P.S.take, P.overtaken = waited, lambda *a: "the PR changed"
rc = P.main(["--pr", "7", "--no-record"])
print(rc, during, [signal.getsignal(s) is mine for s in sigs])' ) > "$TMP/i.out" 2>&1
[ "$(tail -n 1 "$TMP/i.out")" = "2 [False, False, False] [True, True, True]" ] \
  && ok "7i a run overtaken in line puts the signal handlers back" || bad "7i $(cat "$TMP/i.out")"

# 7j. TD-550: a holder that called take() itself and is stopped in line leaves its line: stopped, with its wait and no run
rm -f "$TMP/h7j"; echo 1 > "$CADENCE_SUITE_DIR/limit"; hold 90 "$TMP/h7j"; H=$!; waitfor "$TMP/h7j"; n0=$(wc -l < "$USE"); r=""
for e in KeyboardInterrupt SystemExit; do
  out=$(py 'import builtins, sys, time, suite_slot as S
stop = getattr(builtins, sys.argv[1])
def sleep(_): time.sleep(1); raise stop(7)
try: S.take("in line", repo="r3", say=lambda s: None, sleep=sleep)
except stop: print("raised")' $e 2>&1)
  n0=$((n0+1)); r+="$out $(last "len(ls) == $n0 and r['what'] == 'in line' and r['ended'] == 'stopped' and r['waited_s'] >= 1 and r['ran_s'] is None") "
done
kill -9 $H; wait $H 2>/dev/null
[ "$r" = "raised OK raised OK " ] && ok "7j a take() stopped in line leaves its line, with its wait" || bad "7j $r"

# 8. the file keeps its newest lines, a torn line is closed and passed over, and runs ending together keep theirs
out=$(CADENCE_SUITE_DIR="$TMP/bound" py '
import json, subprocess, sys, suite_slot as S
from pathlib import Path
p = S.slot_dir() / S.USE_FILE
for i in range(3): S._append(p, {"n": i})
with open(p, "ab") as f: f.write(b"{\"n\": 9, \"to")
S._append(p, {"n": 4})
print([r["n"] for r in S.read_use()])
ps = [subprocess.Popen([sys.executable, "-c", "import sys, suite_slot as S\nfor i in range(20): S._append(S.slot_dir() / S.USE_FILE, {\"n\": sys.argv[1]})", str(k)]) for k in range(6)]
print([x.wait() for x in ps], len(S.read_use()))
S.USE_LINES = 10
for i in range(100, 106): S._append(p, {"n": i})
with open(p, "ab") as f: f.write(b"{\"to")   # torn at the bound
S._append(p, {"n": 106}); print(S.read_use()[-1]["n"])
for i in range(107, 125): S._append(p, {"n": i})
print([r["n"] for r in S.read_use()] == list(range(115, 125)), sorted(x.name for x in p.parent.iterdir()))' 2>&1 | tr '\n' ' ')
[ "$out" = "[0, 1, 2, 4] [0, 0, 0, 0, 0, 0] 124 106 True ['.use.lock', 'use.jsonl'] " ] \
  && ok "8 the file is bounded, oldest lines dropped first; runs ending together keep theirs" || bad "8 $out"

# 9. a cgroup of the run's own gives its CPU and its peak; a peak from before the run does not count; one shared
# with a process that is not the run's is not its own
out=$(py '
import os, sys, suite_slot as S
from pathlib import Path
cg = Path(sys.argv[1]); cg.mkdir()
S._cgroup_of = lambda pid="self": cg
def put(pids, cpu, peak): (cg / "cgroup.procs").write_text(pids); (cg / "cpu.stat").write_text(f"usage_usec {cpu}\nuser_usec 1\n"); (cg / "memory.peak").write_text(str(peak))
def go(pids, peak2):
    put(pids, 1000000, 500); u = S.Use("x"); u.begin(); u.look(); put(pids, 8500000, peak2); u.end("passed")
    return u.rec["cpu_s"], u.rec["mem_by"], u.rec["peak_mem"] == peak2
me = str(os.getpid())
print(go(me, 900), go(me, 500)[:2], go(f"{me}\n{os.getppid()}", 900)[1], go(f"{me}\n0", 900)[1])
def sampler(self): put(f"{me}\n{os.getppid()}", 1000000, 500)   # it joins the cgroup, and is not a child of the run
S.Use._sampler = sampler; print(go(me, 900)[1])
S._cgroup_of = lambda pid="self": cg if pid == "self" else cg.parent
u = S.Use("x"); u.begin(os.getppid()); print(u.cg)' "$TMP/cg" 2>&1)
[ "$out" = "(7.5, 'cgroup', True) (7.5, 'pss') pss pss
cgroup
None" ] && ok "9 a cgroup of the run's own is read, a shared one or the caller's is not" || bad "9 $out"

# 9z. TD-529: with the docstrings stripped there is no help to print, and --help still ends well
out=$(python3 -OO "$SCRIPTS/suite_slot.py" --help 2>&1); r=$?
[ $r = 0 ] && [ -z "$out" ] && ok "9z --help under python3 -OO: no traceback" || bad "9z rc=$r: $out"

# 10. usage: median and 90th percentile per repo and command, as text and --json
rm -rf "$TMP/u"; mkdir "$TMP/u"
py 'import json, sys
for i in range(1, 11): print(json.dumps({"repo": "a", "what": f"PR {i}", "cmd": "[cmd 0123456789ab]", "scope": "full", "ended": "passed", "waited_s": i, "ran_s": 10 * i, "cpu_s": 20 * i, "peak_mem": i << 30}))
print(json.dumps({"repo": "a", "what": "by hand", "cmd": None, "ended": None, "waited_s": 3, "ran_s": None, "cpu_s": None, "peak_mem": None}))' > "$TMP/u/use.jsonl"
j=$(CADENCE_SUITE_DIR="$TMP/u" python3 "$SCRIPTS/suite_slot.py" usage --json); t=$(CADENCE_SUITE_DIR="$TMP/u" python3 "$SCRIPTS/suite_slot.py" usage)
e=$(CADENCE_SUITE_DIR="$TMP/none" python3 "$SCRIPTS/suite_slot.py" usage)
c=$(python3 -c 'import json, sys
a, b = json.loads(sys.argv[1])
print(a["runs"], a["waited_s"], a["ran_s"], a["cores_used"], [x >> 30 if isinstance(x, int) else x / 2**30 for x in a["peak_mem"]], a["ended"], b["command"], b["runs"], b["waited_s"], b["ran_s"], b["ended"])' "$j")
[ "$c" = "10 [5.5, 9] [55.0, 90] [2.0, 2.0] [5.5, 9] {'passed': 10} by hand 1 [3.0, 3] None {'unsaid': 1}" ] \
  && grep -qE '^a +\[cmd 0123456789ab\] full +10 +6s / 9s +55s / 90s +2\.0 / 2\.0 +5\.50 GB / 9\.00 GB +10 passed$' <<< "$t" && grep -q "no runs recorded" <<< "$e" \
  && ok "10 usage prints the figures per repo and command" || bad "10 $c / $t / $e"

echo
# TD-387: each printed column is as wide as its own widest cell
got=$(python3 - "$DC/files/scripts" <<'P'
import sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
import suite_slot as S
r = {"repo": "a-long-repo-name", "command": "c", "scope": "", "runs": 1, "waited_s": None, "ran_s": None, "cores_used": None, "peak_mem": None, "ended": {"passed": 1}}
S.print_usage([r], Path("x"))
P
)
grep -qE '^repo {14}command  runs' <<< "$got" && grep -qE '^a-long-repo-name  c {8}1 ' <<< "$got" && ok "TD-387 the usage table's columns line up" || bad "TD-387 usage table: $got"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
