#!/usr/bin/env bash
# suite_worker.py (TD-401): a precheck's suite on another machine. Offline: `ssh` is a PATH shim that runs its command
# here under the worker's own HOME, `systemd-run` one that drops the unit's options, `systemctl` one that logs.
# suite_worker.py names `ssh` bare, so the shims are what it and `git push` run. No real host is ever named.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
unset CLAUDE_CONFIG_DIR CODEX_HOME GEMINI_CLI_HOME GROK_HOME  # each names a real login's folder, which would be read (TD-512)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPTS="$DC/files/scripts"
TMP=$(mktemp -d)
trap 'chmod -R u+rwX "$TMP"; rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export CADENCE_PRECHECK_DIR="$TMP/pre" CADENCE_SUITE_DIR="$TMP/slots" FAKE="$TMP/fake" FAR="$TMP/far"
unset CADENCE_FORGE CADENCE_SUITE_SLOT CADENCE_SUITE_WORKERS CADENCE_HOST CADENCE_SUITE_MAX CADENCE_SUITE_UNATTENDED
mkdir -p "$HOME" "$AGENT_CADENCE_REG_DIR" "$CADENCE_PRECHECK_DIR" "$CADENCE_SUITE_DIR" "$FAKE" "$FAR/sw" "$TMP/bin"
echo 1 > "$CADENCE_SUITE_DIR/limit"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/bin/ssh" <<'S'
#!/usr/bin/env bash
opts=
while [ "${1:-}" = -o ]; do opts="$opts $2"; shift 2; done
h=$1; shift
for o in ForwardAgent=no ForwardX11=no ClearAllForwardings=yes; do [[ " $opts " == *" $o "* ]] || echo "$o: $*" >> "$FAKE/forwarded"; done
echo "$h" >> "$FAKE/ssh"; cat /proc/self/oom_score_adj >> "$FAKE/score" 2>/dev/null
[ -e "$FAKE/down" ] && { echo "ssh: connect to host $h port 22: No route to host" >&2; exit 255; }
unset CADENCE_SUITE_DIR CADENCE_SUITE_WORKERS
export HOME="$FAR" USER=far XDG_RUNTIME_DIR="$FAR" DBUS_SESSION_BUS_ADDRESS=x
cd "$FAR" && exec bash -c "$*"
S
cat > "$TMP/bin/systemd-run" <<'S'
#!/usr/bin/env bash
printf '%s\n' "$@" | grep '^--' > "$FAKE/unit"
while [[ "$1" == --* ]]; do shift; done
[ -e "$FAKE/nostart" ] && { echo "Failed to start transient service unit" >&2; exit 1; }
# as systemd does to a unit's arguments: ${x} from the manager's environment, and $$ to $
a=(); for x in "$@"; do a+=("$(perl -pe 's/\$\$/\0/g; s/\$\{(\w+)\}/$ENV{$1} \/\/ ""/ge; s/\0/\$/g' <<< "$x")"); done; set -- "${a[@]}"
[ -e "$FAKE/newcomer" ] && printf '{"pid":%s,"start":%s,"repo":"x","what":"newcomer","since":%s,"seen":%s}' \
  $(cat "$FAKE/newcomer") "$(date +%s.%N)" $(($(date +%s) + 600)) > "$FAKE/../slots/wait-$(cut -d' ' -f1 "$FAKE/newcomer")"
[ -e "$FAKE/cut" ] && { "$@" | grep -v cadence-suite-worker; exit 255; }   # the link drops before the verdict
exec "$@"
S
printf '#!/usr/bin/env bash\necho "$*" >> "$FAKE/systemctl"\n[ "$2" = stop ] && [ -e "$FAKE/int" ] && kill -INT "$(cat "$FAKE/int")"\nexit 0\n' > "$TMP/bin/systemctl"
cat > "$TMP/bin/gh" <<'S'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view") cat "$FAKE/pr_$3.json" ;;
  "api -X") printf '%s\n' "$*" >> "$FAKE/posts"; echo '{}' ;;
  "api repos/"*) exit 0 ;;
  *) echo "gh-shim: unhandled: $*" >&2; exit 64 ;;
esac
S
chmod +x "$TMP"/bin/*; export PATH="$TMP/bin:$PATH"
# the unit's PATH leads with home/.local/bin, where a tool of the worker's own is found
mkdir -p "$FAR/sw/home/.local/bin"; printf '#!/bin/sh\necho far-tool\n' > "$FAR/sw/home/.local/bin/fartool"; chmod +x "$FAR/sw/home/.local/bin/fartool"
cp "$TMP/bin/systemctl" "$TMP/bin/systemd-run" "$FAR/sw/home/.local/bin/"   # the look at the worker sees that PATH alone

R="$TMP/repo"
git init -q --bare -b main "$R.git"; git clone -q "$R.git" "$R" 2>/dev/null; git -C "$R" checkout -q -b main 2>/dev/null
echo base > "$R/base.txt"; git -C "$R" add -A; git -C "$R" commit -qm base; git -C "$R" push -q -u origin main
git -C "$R" checkout -q -b topic; echo head > "$R/only-in-head.txt"; git -C "$R" add -A; git -C "$R" commit -qm head
SHA=$(git -C "$R" rev-parse HEAD); git -C "$R" push -q origin "HEAD:refs/pull/7/head"; git -C "$R" checkout -q main
printf '#!/bin/sh\necho "the main guard ran" >&2; exit 1\n' > "$R/.git/hooks/pre-push"; chmod +x "$R/.git/hooks/pre-push"
pr() { printf '{"number":7,"url":"u","state":"OPEN","title":"t","body":"","baseRefName":"main","headRefName":"topic","headRefOid":"%s","files":[],"isCrossRepository":%s}' "$SHA" "$1" > "$FAKE/pr_7.json"; }
pr false
cfg() { mkdir -p "$R/docs"; printf "precheck = '''%s'''\n" "$1" > "$R/docs/cadence.toml"; }
workers() { printf '[[suite-workers]]\nhost = "far1"\ndir = "sw"\nrepos = ["repo"]\nmemory = "1M"\ncpus = 3\n%s\n' "${1:-}" > "$AGENT_CADENCE_REG_DIR/cadence.toml"; }
fresh() { rm -f "$FAKE"/{posts,ssh,score,low,systemctl,unit,down,cut,nostart,newcomer,int}; touch "$FAKE/posts"; }
run() { ( cd "$R" && timeout 60 python3 "$SCRIPTS/precheck.py" "$@" 2>&1 ); }
clean() { [ -z "$(ls "$FAR/sw/runs")" ] && [ -z "$(git --git-dir="$FAR/sw/repos/repo.git" for-each-ref refs/precheck)" ] && [ -z "$(ls "$CADENCE_PRECHECK_DIR")" ]; }

# 1. with no worker named nothing is asked of ssh
fresh; cfg 'pwd'; out=$(run --pr 7); rc=$?
[ $rc -eq 0 ] && [ ! -e "$FAKE/ssh" ] && ok "1 no suite-workers: the run is here" || bad "1 rc=$rc $out"

# 2. a named worker runs the head there, under the caps, and the pass is recorded from here
workers 'name = "b1"'; fresh
cfg 'test -f only-in-head.txt && pwd && fartool && echo "base=$CADENCE_PR_BASE head=$CADENCE_PR_HEAD" && git diff --name-only "$CADENCE_PR_BASE...HEAD" && echo "secret=${LEAK:-none}" && echo "lint-change +3 -1 fn 2" > "$CADENCE_PRECHECK_NOTE"'
out=$(LEAK=x run --pr 7); rc=$?
[ $rc -eq 0 ] && grep -q "^$FAR/sw/runs/.*/head$" <<< "$out" && grep -qx far-tool <<< "$out" && grep -qx "secret=none" <<< "$out" \
  && grep -qx "base=refs/remotes/origin/main head=$SHA" <<< "$out" && [ "$(grep -cx only-in-head.txt <<< "$out")" = 1 ] \
  && ok "2 the head runs on the worker, with the PR's base and none of this machine's environment" || bad "2 rc=$rc $out"
grep -q "statuses/$SHA -f state=success .*description=passed in [0-9]*s on b1 \[lint-change +3 -1 fn 2\]" "$FAKE/posts" \
  && ok "2b the pass names the worker's name and carries the command's note" || bad "2b $(cat "$FAKE/posts")"
grep -qx -- "--property=MemoryMax=1M" "$FAKE/unit" && grep -qx -- "--property=CPUQuota=300%" "$FAKE/unit" && grep -qx -- "--property=MemorySwapMax=0" "$FAKE/unit" \
  && ok "2c the unit has the memory and CPU caps and no swap" || bad "2c $(cat "$FAKE/unit")"
grep -qx -- "--property=RuntimeMaxSec=[1-9][0-9]*" "$FAKE/unit" && ok "2f the unit ends by itself at a time limit" || bad "2f $(cat "$FAKE/unit")"
clean && ! grep -q cadence-suite-worker <<< "$out" && ! grep -q stop "$FAKE/systemctl" && ok "2d nothing is left on either machine, and the verdict's line is not printed" || bad "2d $(ls -R "$FAR/sw/runs") $out"
tail -1 "$CADENCE_SUITE_DIR/use.jsonl" | python3 -c 'import json,sys; r = json.load(sys.stdin); sys.exit(not (r["worker"] == "far1" and r["ended"] == "passed" and r["cores"] == 3))' \
  && ok "2e the run's line names the worker" || bad "2e $(tail -1 "$CADENCE_SUITE_DIR/use.jsonl")"

[ -s "$FAKE/ssh" ] && [ ! -e "$FAKE/forwarded" ] && ok "2g no ssh of the look, the push or the run forwards anything" || bad "2g $(cat "$FAKE/forwarded")"
out=$(PYTHONPATH="$SCRIPTS" python3 -c 'import suite_worker as W
for u in ("https://tok@h/r", "HTTP://a:p@ss@h/r", "ssh://git:pw@h/r", "ssh://git@h/r", "git@h:o/r", "https://h/o/r@v"): print(W.no_login(u))')
[ "$out" = "$(printf '%s\n' https://h/r HTTP://h/r ssh://git@h/r ssh://git@h/r git@h:o/r https://h/o/r@v)" ] && ok "2h no login goes in origin's URL" || bad "2h $out"

git init -q "$TMP/login"; git -C "$TMP/login" remote add origin https://tok@example.invalid/r
out=$(PYTHONPATH="$SCRIPTS" python3 -c 'import sys, suite_worker as W; print(W._refs(sys.argv[1], "")["url"])' "$TMP/login")
[ "$out" = https://example.invalid/r ] && ok "2i the URL sent to the worker is the one with no login" || bad "2i $out"

# 2j. the ssh that carries a run is not first in line for this machine's OOM killer; a run that stays here is. A precheck
# around this test is first in line itself, so the score is put as low as this machine lets it be: 0 is refused under systemd's user manager
fresh; cfg 'cat /proc/self/oom_score_adj'
out=$(for low in 0 100 200 500 900; do echo $low > /proc/$BASHPID/oom_score_adj && break; done 2>/dev/null; cat /proc/$BASHPID/oom_score_adj > "$FAKE/low" 2>/dev/null
  run --pr 7 --no-reuse --no-record; echo ==; CADENCE_SUITE_WORKERS=off run --pr 7 --no-reuse --no-record)
low=$(cat "$FAKE/low")
if [ -z "$low" ] || [ "$low" = 1000 ]; then echo "SKIP: 2j no /proc score on this machine, or none below the highest"
elif [ "$(sort -u "$FAKE/score")" = "$low" ] && grep -qx 1000 <<< "${out#*==}"; then ok "2j only a suite that runs here asks the OOM killer to go first"
else bad "2j low=$low $(sort "$FAKE/score" | uniq -c) $out"; fi

# 3. a red there is a red; with no name the status names no host
workers; fresh; cfg 'echo "FAILED tests/a.py::t - x"; exit 4'; out=$(run --pr 7); rc=$?
[ $rc -eq 1 ] && grep -q "state=failure .*description=exit 4 in [0-9]*s: tests/a.py::t" "$FAKE/posts" && ! grep -q far1 "$FAKE/posts" && clean \
  && ok "3 a failure keeps its exit code and names, and no hostname is recorded" || bad "3 rc=$rc $(cat "$FAKE/posts") $out"

# 3b. the command reaches bash as written: systemd would rewrite ${x} and $$ in a unit's arguments
fresh; cfg 'false; rc=$?; true; echo "home=${HOME} pid=$$ 100%h"; exit ${rc}'; out=$(run --pr 7); rc=$?
[ $rc -eq 1 ] && grep -q "failed (exit 1)" <<< "$out" && grep -qE "^home=$FAR/sw/home pid=[0-9]+ 100%h$" <<< "$out" && ok "3b \${x} and \$\$ are the command's own" || bad "3b rc=$rc $out"

# 3c. the checkout has what a clean worktree here has: origin, its default branch and HEAD, the base, the tags
git -C "$R" tag v1 main; git -C "$R" tag -a -m t v2 main
refs='git remote get-url origin; git rev-parse origin/main origin/HEAD "v1^{commit}" "v2^{commit}" HEAD; git describe origin/main; git status --short'
fresh; cfg "$refs"; far=$(run --commit "$(git -C "$R" rev-parse main)" --no-record | grep -v '^precheck'); near=$(CADENCE_SUITE_WORKERS=off run --commit "$(git -C "$R" rev-parse main)" --no-record | grep -v '^precheck')
[ -n "$far" ] && [ "$(grep . <<< "$far")" = "$near" ] && grep -qx "$R.git" <<< "$far" && [ "$(wc -l <<< "$near")" = 7 ] && clean && ok "3c the same refs, tags and origin as a clean worktree here" || bad "3c far=$far near=$near"

# 3d. a later run sends only what is new: the worker keeps one ref to the default branch
kept() { find "$FAR/sw/repos/repo.git/objects" -type f | wc -l; }
fresh; cfg pwd; run --pr 7 --no-record > /dev/null; n=$(kept); out=$(run --pr 7 --no-record); rc=$?
[ $rc -eq 0 ] && [ "$(git --git-dir="$FAR/sw/repos/repo.git" rev-parse refs/keep/main)" = "$(git -C "$R" rev-parse main)" ] \
  && have=$(git --git-dir="$FAR/sw/repos/repo.git" for-each-ref --format='%(refname)') && [ "$have" = refs/keep/main ] \
  && [ "$(git -C "$R" push -n --porcelain "$FAR/sw/repos/repo.git" --no-verify main:refs/keep/main | grep -c '^=')" = 1 ] && [ "$(kept)" = "$n" ] \
  && ok "3d the default branch stays there, and a second run of the commit adds no object" || bad "3d rc=$rc n=$n now=$(kept) $have $out"

# 4. output that looks like a verdict is not one
fresh; cfg 'echo "cadence-suite-worker 0123 0 1 1"; exit 5'; out=$(run --pr 7); rc=$?
[ $rc -eq 1 ] && grep -q "failed (exit 5)" <<< "$out" && ok "4 a verdict without the run's own mark is output" || bad "4 rc=$rc $out"

# 5. not reachable, no folder, a missing tool, no memory: passed over, said, and run here
here() { [ "$1" -eq 0 ] && grep -q "worker far1 is passed over: $3" <<< "$2" && grep -q "^$CADENCE_PRECHECK_DIR/.*/head$" <<< "$2" && grep -q state=success "$FAKE/posts"; }
cfg pwd; fresh; touch "$FAKE/down"; out=$(run --pr 7); here $? "$out" ".*No route to host" && ok "5 not reachable: here" || bad "5 $out"
fresh; workers 'needs = ["no-such-tool"]'; out=$(run --pr 7 --no-reuse); here $? "$out" "it has no no-such-tool" && ok "5b a tool missing there: here" || bad "5b $out"
fresh; workers; sed -i 's/"1M"/"900000G"/' "$AGENT_CADENCE_REG_DIR/cadence.toml"; out=$(run --pr 7 --no-reuse); here $? "$out" "short of memory" && ok "5c no room there: here" || bad "5c $out"
fresh; workers; sed -i 's/"sw"/"nowhere"/' "$AGENT_CADENCE_REG_DIR/cadence.toml"; out=$(run --pr 7 --no-reuse); here $? "$out" "no folder nowhere there" && ok "5d no folder there: here" || bad "5d $out"

# 6. the link drops before the verdict: neither red nor pass, the unit is told to stop, and it runs again here
workers; fresh; touch "$FAKE/cut"; cfg 'pwd; true'; out=$(run --pr 7 --no-reuse); rc=$?
[ $rc -eq 0 ] && grep -q "gave no verdict" <<< "$out" && grep -q "^$CADENCE_PRECHECK_DIR/.*/head$" <<< "$out" && [ "$(wc -l < "$FAKE/posts")" = 1 ] \
  && grep -q "^--user stop cadence-suite-" "$FAKE/systemctl" && ok "6 no verdict: stopped there, run again here, one status recorded" || bad "6 rc=$rc $(cat "$FAKE/systemctl") $out"

# 6f. the run that lost its worker keeps its place: one that joined the line meanwhile waits behind it
sleep 120 & late=$!
fresh; touch "$FAKE/cut"; echo "$late $(PYTHONPATH="$SCRIPTS" python3 -c "import suite_slot as S; print(S.proc_start($late))")" > "$FAKE/newcomer"
out=$(run --pr 7 --no-reuse --no-record); rc=$?
[ $rc -eq 0 ] && [ -e "$CADENCE_SUITE_DIR/wait-$late" ] && ok "6f it goes before a newcomer to the line" || bad "6f rc=$rc $out"
kill $late; rm -f "$CADENCE_SUITE_DIR/wait-$late" "$FAKE/newcomer" "$FAKE/cut"

fresh; touch "$FAKE/nostart"; out=$(run --pr 7 --no-reuse); rc=$?
[ $rc -eq 0 ] && grep -q "gave no verdict" <<< "$out" && clean && ok "6b the unit never starts: here, and nothing is left there" || bad "6b rc=$rc $out"
mkdir -p "$FAR/sw/runs/1000-aa"; git --git-dir="$FAR/sw/repos/repo.git" update-ref refs/precheck/1000-aa/head "$SHA"; fresh; out=$(run --pr 7 --no-reuse); clean && ok "6c what a kill left over a day ago goes" || bad "6c $(ls "$FAR/sw/runs") $out"
fresh; cfg 'sleep 20'; out=$(CADENCE_SUITE_MAX=2 run --pr 7 --no-reuse); rc=$?
[ $rc -eq 124 ] && [ ! -s "$FAKE/posts" ] && grep -q "^--user stop" "$FAKE/systemctl" && ok "6d the time bound: stopped there, nothing recorded, not run again" || bad "6d rc=$rc $out"
cfg 'pwd'

# 6e. a cgroup's oom_kill that grew while the command ran is no verdict: the unit's own script, on a stand-in for the file
python3 - "$SCRIPTS" "$TMP" <<'P' > "$TMP/oom.sh"
import sys; sys.path.insert(0, sys.argv[1])
import suite_worker as W
s = W.RUN; a, b = s.index("killed()"), s.index("printf '\\ncadence")
print(f'cg={sys.argv[2]}/cg; cmd=\'echo "oom_kill 1" > {sys.argv[2]}/cg/memory.events\'\n' + s[a:b] + "echo verdict")
P
mkdir "$TMP/cg"; echo "oom_kill 0" > "$TMP/cg/memory.events"; out=$(bash "$TMP/oom.sh"); rc=$?
[ $rc -eq 98 ] && ! grep -q verdict <<< "$out" && ok "6e the memory cap ends in no verdict" || bad "6e rc=$rc $out"

# 7. a fork's head, let run on this machine by --fork-ok, is never sent
fresh; pr true; out=$(run --pr 7 --fork-ok); rc=$?; pr false
[ $rc -eq 0 ] && [ ! -e "$FAKE/ssh" ] && ok "7 a fork's PR stays here" || bad "7 rc=$rc $out"

# 8. CADENCE_SUITE_WORKERS=off, and a repo the worker does not list
fresh; out=$(CADENCE_SUITE_WORKERS=off run --pr 7 --no-reuse); [ ! -e "$FAKE/ssh" ] && ok "8 off uses none" || bad "8 $out"
sed -i 's/"repo"/"other"/' "$AGENT_CADENCE_REG_DIR/cadence.toml"; out=$(run --pr 7 --no-reuse); [ ! -e "$FAKE/ssh" ] && ok "8b another repo's worker is not asked" || bad "8b $out"

# 8c. a [precheck-paths] command reads what this machine alone has (the roster): it stays here, and still takes a slot;
# the same PR's full precheck goes to the worker
workers; fresh; cfg 'echo full'; printf 'precheck-paths-suite = "on"\n[precheck-paths]\n"*.txt" = "pwd; echo narrow"\n' >> "$R/docs/cadence.toml"
out=$(run --pr 7 --no-reuse); rc=$?
[ $rc -eq 0 ] && [ ! -e "$FAKE/ssh" ] && grep -qx narrow <<< "$out" && grep -q "^$CADENCE_PRECHECK_DIR/.*/head$" <<< "$out" \
  && tail -1 "$CADENCE_SUITE_DIR/use.jsonl" | python3 -c 'import json,sys; r = json.load(sys.stdin); sys.exit(not (r["scope"] == "docs-only" and r["waited_s"] is not None))' && ok "8c a docs-only command stays here" || bad "8c rc=$rc $out"
fresh; sed -i 's/"\*.txt"/"*.md"/' "$R/docs/cadence.toml"; out=$(run --pr 7 --no-reuse); rc=$?
[ $rc -eq 0 ] && [ -e "$FAKE/ssh" ] && grep -qx full <<< "$out" && ok "8d a PR those globs do not cover goes to the worker" || bad "8d rc=$rc $out"

# 9. a worker's one slot held: the next run takes this machine's; and a stop reaches the worker
workers; fresh; cfg 'echo up >> "$HOME/up"; pwd; sleep 30'; rm -f "$FAR/sw/home/up"
( cd "$R" && exec python3 "$SCRIPTS/precheck.py" --pr 7 --no-reuse --no-record ) > "$TMP/first" 2>&1 & first=$!
for _ in $(seq 200); do [ -e "$FAR/sw/home/up" ] && break; sleep 0.1; done
cfg 'pwd'; out=$(run --pr 7 --no-record); rc=$?
[ $rc -eq 0 ] && grep -q "^$CADENCE_PRECHECK_DIR/.*/head$" <<< "$out" && ok "9 its slot held: the next suite runs here" || bad "9 rc=$rc $out"
python3 "$SCRIPTS/suite_worker.py" status > "$TMP/st"; grep -q "^far1, repo: ready" "$TMP/st" && grep -q "worker-far1-0: repo PR 7" "$TMP/st" && ok "9b status shows it ready and held" || bad "9b $(cat "$TMP/st")"
kill -TERM $first; wait $first; rc=$?
[ $rc -eq 143 ] && grep -q "^--user stop cadence-suite-" "$FAKE/systemctl" && ok "9c a stopped precheck stops the unit there" || bad "9c rc=$rc $(cat "$FAKE/systemctl" "$TMP/first")"

# 9e. an interrupt that arrives during the cleanup does not cut it short
fresh; cfg 'echo up >> "$HOME/up"; sleep 30'; rm -f "$FAR/sw/home/up"
( cd "$R" && exec python3 -c 'import os, signal, sys; signal.signal(signal.SIGINT, signal.SIG_DFL); os.execvp("python3", ["python3", *sys.argv[1:]])' \
    "$SCRIPTS/precheck.py" --pr 7 --no-reuse --no-record ) > "$TMP/second" 2>&1 & second=$!
for _ in $(seq 200); do [ -e "$FAR/sw/home/up" ] && break; sleep 0.1; done
echo "$second" > "$FAKE/int"; kill -TERM $second; wait $second; rc=$?
[ $rc -eq 143 ] && grep -q "^--user stop" "$FAKE/systemctl" && [ -z "$(ls "$CADENCE_PRECHECK_DIR")" ] && ok "9e a second signal leaves no tree behind" || bad "9e rc=$rc $(ls "$CADENCE_PRECHECK_DIR") $(cat "$TMP/second")"
rm -f "$FAKE/int"

# 9d. a worker is left to an earlier waiter that asks for it, and to no other; a run that lost its worker keeps its place
out=$(PYTHONPATH="$SCRIPTS" CADENCE_SUITE_DIR="$TMP/line" python3 - <<'P'
import json, os, subprocess, time
import suite_slot as S, suite_worker as W
d = S.slot_dir(); d.mkdir(); (d / "limit").write_text("1")
S._read(d / "none"); other = subprocess.Popen(["sleep", "60"]); now = time.time()
me = {"pid": other.pid, "start": S.proc_start(other.pid), "repo": "x", "what": "PR 1", "since": now - 50, "seen": now + 60, "workers": ["a"]}
(d / f"wait-{other.pid}").write_text(json.dumps(me))
asked = []; W.probe = lambda w, r: asked.append(w["host"])
def pool(*hosts):
    W.workers = lambda repo: [{"host": h, "slots": 1} for h in hosts]; return W.Pool("y")
h = S.take("PR 2", repo="y", pool=pool("a", "b")); print(h.w["host"], asked); h.release()
h = S.take("PR 2", repo="y", pool=pool("a"), since=now - 90); print(h.w["host"], h.since == now - 90); h.release()
other.kill()
P
); [ "$out" = "$(printf "b ['b']\na True")" ] && ok "9d the line, worker by worker" || bad "9d $out"

# 11. a worker passed over is asked again after a rest, not at each look; why is said when the reason changes; and while it
# rests the runs behind may have it. The clock is the test's: each sleep of the line moves it.
out=$(PYTHONPATH="$SCRIPTS" CADENCE_SUITE_DIR="$TMP/again" python3 - 2>"$TMP/again.err" <<'P'
import json, os, time
from types import SimpleNamespace
import suite_slot as S, suite_worker as W
d = S.slot_dir(); d.mkdir(); (d / "limit").write_text("1")
here = S.take("PR 1", repo="x", say=lambda s: None)   # this machine's one slot is held throughout
clock = [1000.0]; W.time = SimpleNamespace(monotonic=lambda: clock[0], time=time.time)
says = ["short of memory, 5 MB free of 10", "short of memory, 7 MB free of 10", "no answer in 12s", "no answer in 12s", None]
asked, told = [], []
def probe(w, repo):
    asked.append(clock[0] - 1000); return says[len(asked) - 1]
def sleep(s):
    told.append(json.loads((d / f"wait-{os.getpid()}").read_text())["workers"]); clock[0] += s
    assert clock[0] < 3000, "the worker is not asked again"
W.probe = probe; W.workers = lambda repo: [{"host": "a", "slots": 1}]
h = S.take("PR 2", repo="y", pool=W.Pool("y"), say=lambda s: None, sleep=sleep)
print(h.w["host"], asked == [i * W.REST_S for i in range(5)], W.REST_S >= 5 * W.PROBE_S, all(t == [] for t in told))
P
); [ "$out" = "a True True True" ] && ok "11 a worker passed over is asked again after a rest, and is the others' meanwhile" || bad "11 $out $(cat "$TMP/again.err")"
[ "$(cat "$TMP/again.err")" = "$(printf 'precheck: worker a is passed over: %s\n' "short of memory, 5 MB free of 10" "no answer in 12s")" ] \
  && ok "11b why is said once for each reason" || bad "11b $(cat "$TMP/again.err")"

# 11c. with two workers each has its own rest and its own reason: one that rests does not rest the other, whose held slot
# is no pass-over, and which the wait file goes on naming; the free memory in the reason is worded as PROBE words it
out=$(PYTHONPATH="$SCRIPTS" CADENCE_SUITE_DIR="$TMP/two" python3 - 2>"$TMP/two.err" <<'P'
import json, os, time
from types import SimpleNamespace
import suite_slot as S, suite_worker as W
d = S.slot_dir(); d.mkdir(); (d / "limit").write_text("1")
here = S.take("PR 1", repo="x", say=lambda s: None)
clock = [1000.0]; W.time = SimpleNamespace(monotonic=lambda: clock[0], time=time.time)
W.workers = lambda repo: [{"host": h, "slots": 1} for h in "ab"]
b = W.Pool("y")._lock(d, {"host": "b", "slots": 1})   # another run's, until 60 s have gone
asked, told = [], []
def sleep(s):
    told.append(json.loads((d / f"wait-{os.getpid()}").read_text())["workers"]); clock[0] += s
    if clock[0] == 1060: b.release()
    assert clock[0] < 3000, "no worker is taken"
def probe(w, repo):
    asked.append((w["host"], clock[0] - 1000)); return "no answer in 12s" if w["host"] == "a" else None
W.probe = probe
h = S.take("PR 2", repo="y", pool=W.Pool("y"), say=lambda s: None, sleep=sleep); h.release()
print(h.w["host"], asked, all(t == ["b"] for t in told))
line = next(x for x in W.PROBE.splitlines() if "short of memory" in x).split('echo "')[1].split('"')[0].replace("$mem_mb", "10")
looks = []
def probe(w, repo):
    looks.append(w["host"])
    return None if len(looks) > 4 else line.replace("$free", str(len(looks))) if w["host"] == "a" else "it has no node"
W.probe = probe
S.take("PR 3", repo="y", pool=W.Pool("y"), say=lambda s: None, sleep=lambda s: clock.__setitem__(0, clock[0] + s)).release()
print("".join(looks), W.REST_S)
P
); [ "$out" = "$(printf "b [('a', 0.0), ('b', 60.0)] True\nababa 120.0")" ] && grep -q "again about every two minutes" "$DC/files/docs/cadence.md" \
  && ok "11c each worker has its own rest, and the two minutes are cadence.md's" || bad "11c $out $(cat "$TMP/two.err")"
[ "$(sed 1d "$TMP/two.err")" = "$(printf 'precheck: worker %s\n' "a is passed over: short of memory, 1 MB free of 10" "b is passed over: it has no node")" ] \
  && ok "11d each worker's reason is said once" || bad "11d $(cat "$TMP/two.err")"

# 10. the setting: the person's file alone, each field checked
chk() { python3 "$SCRIPTS/cadence_config.py" --repo "$R" --check 2>&1; }
cfg true; workers; out=$(chk); ! grep -q suite-workers <<< "$out" && ok "10 a good table passes --check" || bad "10 $out"
workers 'speed = 2'; grep -q "unknown field speed" <<< "$(chk)" && ok "10b an unknown field is named" || bad "10b $(chk)"
for bad_line in 's/"far1"/"-oProxyCommand=x"/' 's/"sw"/"..\/x"/' 's/"1M"/"1 M; x"/' 's/cpus = 3/cpus = 0/' 's/\["repo"\]/[]/'; do
  workers; sed -i "$bad_line" "$AGENT_CADENCE_REG_DIR/cadence.toml"; grep -q "suite-workers.*must be" <<< "$(chk)" && ok "10c refused: $bad_line" || bad "10c $bad_line: $(chk)"; done
rm "$AGENT_CADENCE_REG_DIR/cadence.toml"; echo '[[suite-workers]]' >> "$R/docs/cadence.toml"; grep -q "suite-workers is the person's" <<< "$(chk)" && ok "10d refused in a repo's file" || bad "10d $(chk)"

echo; echo "$PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
