#!/usr/bin/env bash
# run_tests.sh (TD-047): the suite as one pass/fail, for CI. Every case runs the wrapper on a
# directory of fake suites, never on tests/ itself (that would recurse into this file).
# Offline; HOME is a temp dir; CI is unset except where a case sets it.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
W="${RUN_TESTS_UNDER_TEST:-$DC/run_tests.sh}"   # another copy: how a case is seen to fail without its fix
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"; mkdir -p "$HOME"
unset CI
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

mk() {  # $1 dir, $2 name, $3 body
    mkdir -p "$1"; printf '#!/usr/bin/env bash\n%s\n' "$3" > "$1/$2"
}
run() { out=$(bash "$W" "$@" 2>&1); rc=$?; }

G="$TMP/green"
mk "$G" a.sh 'echo "PASS: x"; echo "3 passed, 0 failed"'
mk "$G" b.sh 'echo "---- 2 passed, 0 failed"'
run "$G"
[ $rc -eq 0 ] && grep -q "^2 suites, 5 passed, 0 failed, 0 skipped" <<< "$out" \
    && ok "all green: exit 0, totals summed across both tally shapes" || bad "green rc=$rc: $out"

F="$TMP/fail"; cp -r "$G" "$F"
mk "$F" c.sh 'echo "FAIL: broke it"; echo "1 passed, 1 failed"; exit 1'
run "$F"
[ $rc -eq 1 ] && grep -q "FAILED: c.sh" <<< "$out" && grep -q "^    FAIL: broke it" <<< "$out" \
    && ok "a suite with failures fails the run and shows its FAIL lines" || bad "fail rc=$rc: $out"

E="$TMP/exit"; mk "$E" d.sh 'echo "4 passed, 0 failed"; exit 3'
run "$E"
[ $rc -eq 1 ] && grep -q "d.sh .*FAIL (exit 3)" <<< "$out" \
    && ok "a nonzero exit fails the run even with a clean tally" || bad "exit rc=$rc: $out"

N="$TMP/notally"; mk "$N" e.sh 'echo "PASS: one"; echo "died here" >&2; exit 0'
run "$N"
[ $rc -eq 1 ] && grep -q "e.sh .*FAIL (no tally)" <<< "$out" && grep -q "died here" <<< "$out" \
    && ok "no tally (a suite that died before its summary) fails the run, tail shown" || bad "no tally rc=$rc: $out"

L="$TMP/last"; mk "$L" f.sh 'echo "9 passed, 0 failed"; echo "0 passed, 2 failed"'
run "$L"
[ $rc -eq 1 ] && ok "the LAST tally line is the suite's verdict" || bad "last tally rc=$rc: $out"

S="$TMP/skip"; mk "$S" g.sh 'echo "SKIP: ruff not installed"; echo "PASS: a SKIP: in a label is not a skip"; echo "1 passed, 0 failed"'
run "$S"
[ $rc -eq 0 ] && grep -q "1 skipped" <<< "$out" && grep -q "  SKIP g.sh: ruff not installed" <<< "$out" \
    && ok "a SKIP is counted and named, and passes without --strict/CI" || bad "skip rc=$rc: $out"
run --strict "$S"
[ $rc -eq 1 ] && grep -q "1 skip(s) under --strict/CI" <<< "$out" && ok "--strict: a skip fails the run" || bad "strict rc=$rc: $out"
out=$(CI=true bash "$W" "$S" 2>&1); rc=$?
[ $rc -eq 1 ] && ok "CI set: a skip fails the run" || bad "CI rc=$rc: $out"

run "$TMP/nope"; [ $rc -eq 2 ] && ok "no such directory: exit 2" || bad "missing dir rc=$rc"
mkdir -p "$TMP/empty"; run "$TMP/empty"; [ $rc -eq 2 ] && ok "no suites: exit 2, never a silent pass" || bad "empty rc=$rc"

# --- several at a time (TD-352). A suite that needs another one running waits for its mark, at most
# 20 s, so a slow machine only makes these slower; a wrong order fails them.
M="$TMP/marks"; mkdir -p "$M"; export M
WAIT='wait_for() { for _ in {1..200}; do [ -e "$M/$1" ] && return 0; sleep 0.1; done; return 1; }'

run -j 1 "$G"
[ $rc -eq 0 ] && grep -Eq "^a.sh +3 passed, 0 failed  ok  [0-9]+s$" <<< "$out" \
    && ok "-j 1 runs, and a suite's line ends with its seconds" || bad "-j 1 rc=$rc: $out"

# x and y run at once (each waits for the other), and their lines come out whole
X="$TMP/mix"
for s in "x y" "y x"; do set -- $s
    mk "$X" "$1.sh" "$WAIT; echo 'FAIL: $1 one'; touch \"\$M/$1\"; wait_for $2 || echo 'FAIL: $1 ran alone'; echo 'FAIL: $1 two'; echo '0 passed, 2 failed'"
done
run "$X"
blocks=$(grep -E '^[xy]\.sh|^    FAIL' <<< "$out" | sed -E 's/^([xy])\.sh.*/\1/; s/^    FAIL: //' | paste -sd, -)
[ $rc -eq 1 ] && { [ "$blocks" = "x,x one,x two,y,y one,y two" ] || [ "$blocks" = "y,y one,y two,x,x one,x two" ]; } \
    && ok "with no option suites run at once, each one's lines printed together" || bad "mixed rc=$rc blocks=$blocks: $out"

# one of each kind, the failing ones ending first and last: the lists are in name order
K="$TMP/kinds"; rm -f "$M"/*
mk "$K" a.sh "$WAIT; wait_for d; echo 'FAIL: late'; echo '1 passed, 1 failed'; exit 1"
mk "$K" b.sh 'echo "SKIP: no ruff"; echo "1 passed, 0 failed"'
mk "$K" c.sh 'echo "died here"'
mk "$K" d.sh 'echo "2 passed, 0 failed"; touch "$M/d"; exit 3'
run -j 2 "$K"
[ $rc -eq 1 ] && grep -qx "FAILED: a.sh c.sh d.sh" <<< "$out" && grep -q "^4 suites, 4 passed, 1 failed, 1 skipped" <<< "$out" \
    && grep -q "^c.sh .*FAIL (no tally)" <<< "$out" && grep -q "^    died here" <<< "$out" && grep -q "^d.sh .*FAIL (exit 3)" <<< "$out" \
    && ok "-j 2: a failing suite, one with no tally and a bad exit each fail the run, named in order" || bad "-j 2 rc=$rc: $out"
rm "$K/a.sh" "$K/c.sh" "$K/d.sh"; cp "$G"/*.sh "$K/"; mk "$K" s.sh 'echo "SKIP: no ruff"; echo "1 passed, 0 failed"'
run -j 3 "$K"; r1=$rc; run -j 3 --strict "$K"
[ $r1 -eq 0 ] && [ $rc -eq 1 ] && grep -q "  SKIP s.sh: no ruff" <<< "$out" && grep -q "1 skip(s) under --strict/CI" <<< "$out" \
    && ok "-j 3: a SKIP passes, and fails under --strict" || bad "-j 3 skip r1=$r1 rc=$rc: $out"

# the longest first: every other suite waits for its start, so started last it would find them all failed
LONG=$(sed -n 's/^LONGEST=(\(.*\))$/\1/p' "$W"); first=${LONG%% *}
O="$TMP/order"; rm -f "$M"/*
mk "$O" "$first" 'touch "$M/long"; echo "1 passed, 0 failed"'
for s in a b c; do mk "$O" "$s.sh" "$WAIT; wait_for long && echo '1 passed, 0 failed' || echo '0 passed, 1 failed'"; done
run -j 2 "$O"
[ -n "$first" ] && [ $rc -eq 0 ] && ok "the longest suite starts first" || bad "order first='$first' rc=$rc: $out"
gone=""; for s in $LONG; do [ -f "$DC/tests/$s" ] || gone="$gone $s"; done
[ -z "$gone" ] && ok "every suite the longest-first list names exists" || bad "LONGEST names no such suite:$gone"

# --- the day changes while a suite runs (TD-530). The clock is a stand-in `date` that reads the day from a file,
# which a suite moves on; `-u` and the local day have a file each.
V="$TMP/day"; B="$TMP/datebin"; mkdir -p "$B"
mk "$B" date 'f=local; [ "${1:-}" != -u ] || f=utc; cat "$M/$f"'; chmod +x "$B/date"
on_day() { rm -rf "$M" "$V"; mkdir -p "$M"; echo 2030-01-01 > "$M/utc"; echo 2030-01-01 > "$M/local"; }
# reads its day once at the start, as the real suites do; $1 = the clock midnight comes to, on its first run
DATED='echo run >> "$M/runs"; was=$(date -u; date); [ -e "$M/passed-midnight" ] || { touch "$M/passed-midnight"; echo 2030-01-02 > "$M/CLOCK"; }
[ "$was" = "$(date -u; date)" ] && echo "1 passed, 0 failed" || { echo "FAIL: its date is not today"; echo "0 passed, 1 failed"; exit 1; }'
AGAIN='\(run again: the day changed during its first run, which failed\)$'
runs() { grep -c . "$M/runs"; }
for clock in utc local; do
    on_day; mk "$V" a.sh "${DATED//CLOCK/$clock}"; mk "$V" b.sh 'echo "2 passed, 0 failed"'
    PATH="$B:$PATH" run "$V"
    [ $rc -eq 0 ] && [ "$(runs)" = 2 ] && grep -Eq "^a.sh +1 passed, 0 failed  ok  [0-9]+s  $AGAIN" <<< "$out" \
        && grep -q "^2 suites, 3 passed, 0 failed" <<< "$out" && ! grep -q '^b.sh.*run again' <<< "$out" \
        && grep -qx "    first run: FAIL: its date is not today" <<< "$out" \
        && ok "a suite that failed as the $clock day changed is run again, its line says so with what failed first, and its second run counts" || bad "midnight $clock rc=$rc runs=$(runs): $out"
done
on_day; mk "$V" a.sh 'echo run >> "$M/runs"; echo "FAIL: broke it"; echo "1 passed, 1 failed"; exit 1'
PATH="$B:$PATH" run "$V"
[ $rc -eq 1 ] && [ "$(runs)" = 1 ] && grep -qx "FAILED: a.sh" <<< "$out" && ! grep -q "run again" <<< "$out" \
    && ok "a suite that fails within one day fails, and is not run again" || bad "one day rc=$rc runs=$(runs): $out"
# midnight on every run, so that a run that goes on until it passes would show
on_day; mk "$V" a.sh 'echo run >> "$M/runs"; echo "day $(grep -c . "$M/runs")" > "$M/utc"; [ "$(grep -c . "$M/runs")" -lt 5 ] || { echo "1 passed, 0 failed"; exit; }
echo "FAIL: broke it"; echo "1 passed, 1 failed"; exit 1'
PATH="$B:$PATH" run "$V"
[ $rc -eq 1 ] && [ "$(runs)" = 2 ] && grep -Eq "^a.sh +1 passed, 1 failed  FAIL  [0-9]+s  $AGAIN" <<< "$out" && grep -q "^1 suites, 1 passed, 1 failed" <<< "$out" \
    && ok "a suite that fails again after midnight fails the run, after one more run and no other" || bad "fails twice rc=$rc runs=$(runs): $out"
on_day; mk "$V" a.sh 'echo run >> "$M/runs"; echo 2030-01-02 > "$M/utc"; echo "1 passed, 0 failed"'
PATH="$B:$PATH" run "$V"
[ $rc -eq 0 ] && [ "$(runs)" = 1 ] && ! grep -q "run again" <<< "$out" && ok "a suite that passes as the day changes is not run again" || bad "passes rc=$rc runs=$(runs): $out"
odd=""
for gone in utc local; do for when in before after; do   # the day not read before the suite, or after it
    on_day; mv "$M/$gone" "$M/kept"; move='mv "$M/kept" "$M/GONE"'
    [ $when = before ] || { mv "$M/kept" "$M/$gone"; move='rm "$M/GONE"'; }
    mk "$V" a.sh 'echo run >> "$M/runs"; '"${move/GONE/$gone}"'; echo "0 passed, 1 failed"'
    PATH="$B:$PATH" run "$V"
    [ $rc -eq 1 ] && [ "$(runs)" = 1 ] || odd="$odd [$gone $when rc=$rc runs=$(runs): $out]"
done; done
[ -z "$odd" ] && ok "a day that could not be read is no reason to run a suite again" || bad "no day:$odd"
on_day; mk "$V" a.sh 'echo run >> "$M/runs"; echo 2030-01-02 > "$M/utc"; kill -TERM $PPID; echo "0 passed, 1 failed"'
PATH="$B:$PATH" run "$V"
[ $rc -eq 1 ] && [ "$(runs)" = 1 ] && ok "no suite is run again once its worker was told to stop" || bad "told to stop rc=$rc runs=$(runs): $out"
rm -rf "$M"; mkdir -p "$M"

# a worker ended from outside: its suite is a failure, not a gap
D="$TMP/dead"; mk "$D" a.sh 'echo "1 passed, 0 failed"'; mk "$D" k.sh 'kill -9 $PPID; echo "1 passed, 0 failed"'
run -j 2 "$D"
[ $rc -eq 1 ] && grep -q "k.sh .*FAIL (did not finish)" <<< "$out" && ok "a suite whose worker was killed fails the run" || bad "dead worker rc=$rc: $out"

# stopped by a signal: its exit code, no process left, the suites' own cleanup run, nothing new started
Q="$TMP/stop"
mk "$Q" a.sh 'trap "touch \"\$M/cleaned\"" EXIT; sleep 300 & echo $! > "$M/a.bg"; echo $$ > "$M/a.pid"; touch "$M/a"; wait'
mk "$Q" b.sh 'trap "" TERM HUP INT; echo $$ > "$M/b.pid"; touch "$M/b"; while :; do sleep 0.2; done'
mk "$Q" c.sh 'touch "$M/c"; echo "1 passed, 0 failed"'
eval "$WAIT"
there() { ps -o stat= -p "$1" | grep -q '^[^Z]'; }   # a dead process nobody has collected yet has ended
ended() {   # waits for $p, a run told to stop: sets rc; one that has not ended in 30 s is killed, and marked hung
    ( for _ in {1..300}; do kill -0 $p 2>/dev/null || exit; sleep 0.1; done; touch "$M/hung"
      for f in b.pid a.pid a.bg; do [ ! -f "$M/$f" ] || kill -KILL "$(cat "$M/$f")"; done; kill -KILL $p ) 2>/dev/null & g=$!
    wait $p 2>/dev/null; rc=$?
}
for how in TERM HUP INT 'TERM group' 'HUP group' 'INT group'; do   # group: as a closed terminal or `timeout` sends it
    read -r sig group <<< "$how"
    rm -rf "$M"; mkdir -p "$M" "$TMP/runtmp"
    # python starts it with the signals at their defaults: bash would start a background job with INT ignored
    TMPDIR="$TMP/runtmp" python3 -c 'import os, signal, sys
os.setpgid(0, 0)
for s in ("INT", "TERM", "HUP"): signal.signal(getattr(signal, "SIG" + s), signal.SIG_DFL)
os.execvp("bash", ["bash"] + sys.argv[1:])' "$W" -j 2 "$Q" > "$M/out" 2>&1 & p=$!
    wait_for a; wait_for b
    if [ -n "$group" ]; then kill -"$sig" -- -$p; else kill -"$sig" $p; fi
    ended
    left=""; for f in a.pid a.bg b.pid; do q=$(cat "$M/$f"); there "$q" && left="$left $f"; done
    [ $rc -eq $((128 + $(kill -l $sig))) ] && [ -z "$left" ] && [ -e "$M/cleaned" ] && [ ! -e "$M/c" ] && [ -z "$(ls -A "$TMP/runtmp")" ] \
        && ok "stopped by $how: exit $rc, no suite or child of one left, no new suite, its temp directory gone" \
        || bad "stop $how rc=$rc left=$left tmp=$(ls -A "$TMP/runtmp"): $(cat "$M/out")"
done

# stopped while it starts, at any moment: it ends, and so does everything that holds its output
odd=""; mk "$TMP/early" a.sh 'sleep 60'; cp "$TMP/early/a.sh" "$TMP/early/b.sh"
for d in 0 .002 .004 .006 .008 .01 .015 .02 .03 .05 .08; do
    out=$(timeout 30 bash -c 'bash "$1" "$2" 2>&1 & p=$!; sleep "$3"; kill -TERM $p; wait $p; echo "rc $?"' _ "$W" "$TMP/early" "$d")
    grep -qx "rc 143" <<< "$out" || odd="$odd [$d: $out]"
done
[ -z "$odd" ] && ok "stopped while it starts: exit 143, nothing left holding its output" || bad "early stop:$odd"

# The steps of a stop that failed about once in some hundreds of stops (TD-377), each made certain by a
# stand-in for the shell's own command, which the wrapper reads from BASH_ENV; its suites do not.
stop_with() {   # $1 = the stand-in, $2 = the suites, $3 = the mark to wait for; sets rc
    printf 'if [ "$0" = "%s" ]; then\n%s\nfi\n' "$W" "$1" > "$TMP/env"
    BASH_ENV="$TMP/env" bash "$W" -j 2 "$2" > "$M/out" 2>&1 & p=$!
    wait_for "$3"; kill -TERM $p
    ended
}
# bash's read misses a signal that comes just before it blocks. A shell also acts on none while it waits for
# a child, so a read that waits in one misses the signal for certain: only the read's own limit ends it.
rm -rf "$M"; mkdir -p "$M"
stop_with 'read() {
    local a t=None prev=""
    for a in "$@"; do [ "$prev" != -t ] || t=$a; prev=$a; done
    if [ ! -e "$M/reading" ]; then
        for a in {1..200}; do [ -e "$M/a" ] && [ -e "$M/b" ] && break; sleep 0.1; done   # its suites are up
        touch "$M/reading"
        python3 -c "import select; raise SystemExit(0 if select.select([0], [], [], $t)[0] else 142)" || return
    fi
    builtin read "$@"
}' "$Q" reading
[ $rc -eq 143 ] && [ ! -e "$M/hung" ] && [ -e "$M/reading" ] && ok "a stop that the wait for the next suite misses still ends the run" \
    || bad "missed wake rc=$rc hung=$(ls "$M" | grep -c hung): $(cat "$M/out")"
wait $g

# a KILL that takes a second to land, as on a busy machine: the run ends after the process, not before
rm -rf "$M"; mkdir -p "$M"
stop_with 'kill() { if [ "$1" = -KILL ]; then ( sleep 1; builtin kill "$@" ) & else builtin kill "$@"; fi; }' "$Q" b
q=$(cat "$M/b.pid"); there "$q" && left=yes || left=""
[ $rc -eq 143 ] && [ -z "$left" ] && ok "a stopped run ends only once what it killed is gone" || bad "late KILL rc=$rc left=$left: $(cat "$M/out")"
wait $g

# started by a suite's clean-up, after the tree was first listed
rm -rf "$M"; mkdir -p "$M"
mk "$TMP/late" a.sh "$WAIT; "'trap "( trap \"\" TERM; exec sleep 300 ) & echo \$! > \"\$M/late.pid\"; exit 1" TERM; echo $$ > "$M/a.pid"; wait_for b-up; touch "$M/up"; while :; do sleep 0.1; done'
mk "$TMP/late" b.sh 'trap "sleep 1; touch \"\$M/cleaned\"; exit 1" TERM; echo $$ > "$M/b.pid"; touch "$M/b-up"; while :; do sleep 0.1; done'
stop_with : "$TMP/late" up
q=$(cat "$M/late.pid"); there "$q" && left=yes || left=""
[ $rc -eq 143 ] && [ -e "$M/cleaned" ] && ok "a suite has time to clean up before it is killed" || bad "clean-up rc=$rc: $(ls "$M" | tr '\n' ' ')$(cat "$M/out")"
[ $rc -eq 143 ] && [ -n "$q" ] && [ -z "$left" ] && ok "what a suite starts while it is stopped is ended too" || bad "late child rc=$rc pid=$q left=$left: $(cat "$M/out")"
[ -z "$q" ] || kill -KILL "$q" 2>/dev/null; wait $g

# a read whose limit ends it gives the part of a line it had, and can have had the whole line: here every read
# has one character, and those that take a line's end answer the statuses of $LINE_RC in turn
rm -rf "$M"; mkdir -p "$M"
for k in 0 1 2 3 4 5 6 7 8 9 a b; do mk "$TMP/many" "s$k.sh" 'echo "1 passed, 0 failed"'; done
printf 'if [ "$0" = "%s" ]; then\n%s\nfi\n' "$W" 'read() {
    case " $* " in *" -t "*) ;; *) builtin read "$@"; return ;; esac
    local c
    IFS= builtin read -r -N 1 c || { [ -z "${AT_END:-}" ] || kill -TERM $$; return 1; }
    printf -v "${!#}" %s "${c%$'"'\\n'"'}"
    [ "$c" = $'"'\\n'"' ] || return 142
    set -- $LINE_RC; LINE_RC="$2 $1"; return "$1"
}' > "$TMP/env"
for LINE_RC in "0 0" "142 0"; do export LINE_RC
out=$(BASH_ENV="$TMP/env" timeout 60 bash "$W" "$TMP/many" 2>&1); rc=$?
[ $rc -eq 0 ] && grep -q "^12 suites, 12 passed, 0 failed" <<< "$out" && [ "$(grep -c '^s.\.sh' <<< "$out")" = 12 ] \
    && ok "a suite's index read in parts is put together, its line ends answering $LINE_RC" || bad "index in parts, $LINE_RC, rc=$rc: $out"
done
out=$(AT_END=1 BASH_ENV="$TMP/env" timeout 60 bash "$W" "$TMP/many" 2>&1); rc=$?
[ $rc -eq 143 ] && ! grep -q "^12 suites" <<< "$out" && ok "a signal as the last suite ends still stops the run" || bad "stop at the end rc=$rc: $out"

# a trap that comes due in a $(…) of the same shell can be dropped by bash, so from the traps on there is none
after=$(sed -n "/^trap 'sig=1' HUP/,\$p" "$W"); subst=$(sed 's/^ *#.*//; s/ # .*//' <<< "$after" | grep -nE '\$\([^(]|`|[<>]\(')
grep -q '^ *( summary ' <<< "$after" && ! grep -v '^ *( summary ' <<< "$after" | grep -q 'summary "' || subst="$subst summary() outside a ( … )"
[ -n "$after" ] && [ -z "$subst" ] && ok "no command substitution where the run relies on its traps" || bad "a \$(…) after the traps: ${subst:-the traps were not found}"

# --only (TD-361): the suites a file names, and no name dropped unseen
printf '# a comment\n\nb.sh\n' > "$TMP/only"; run --only "$TMP/only" "$F"
[ $rc -eq 0 ] && grep -q "^1 suites, 2 passed, 0 failed" <<< "$out" && ok "--only runs the suites its file names, and no other" || bad "--only rc=$rc: $out"
printf 'b.sh\nc.sh\n' > "$TMP/only"; run --only "$TMP/only" "$F"
[ $rc -eq 1 ] && grep -qx "FAILED: c.sh" <<< "$out" && ok "--only: a listed suite that fails fails the run" || bad "--only fail rc=$rc: $out"
printf 'g.sh\n' > "$TMP/only"; out=$(CI=true bash "$W" --only "$TMP/only" "$S" 2>&1); rc=$?
[ $rc -eq 1 ] && ok "--only: a skip fails the run under CI" || bad "--only skip rc=$rc: $out"
odd=""; printf 'b.sh\ngone.sh\n' > "$TMP/only"; run --only "$TMP/only" "$F"; [ $rc -eq 2 ] && grep -q "names gone.sh" <<< "$out" || odd="$odd gone($rc)"
printf '../green/a.sh\n' > "$TMP/only"; run --only "$TMP/only" "$F"; [ $rc -eq 2 ] || odd="$odd path($rc)"
printf '# none\n' > "$TMP/only"; run --only "$TMP/only" "$F"; [ $rc -eq 2 ] || odd="$odd empty($rc)"
run --only "$TMP/nofile" "$F"; [ $rc -eq 2 ] || odd="$odd nofile($rc)"
[ -z "$odd" ] && ok "--only: a suite that is not there, an empty list and no list are exit 2" || bad "--only:$odd: $out"

for a in "-j" "-j 0" "-j x" "-x" "--only"; do if [ "$a" = --only ]; then run --only; else run $a "$G"; fi; [ $rc -eq 2 ] || { bad "usage '$a' rc=$rc: $out"; a=""; break; }; done
[ -n "$a" ] && ok "a bad worker count or option: exit 2"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
