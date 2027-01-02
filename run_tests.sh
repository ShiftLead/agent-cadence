#!/usr/bin/env bash
# run_tests.sh [-j N] [--strict] [--only FILE] [DIR] — the whole suite, as one pass/fail (TD-047).
#
# Runs every DIR/*.sh (default: tests/) in its own bash, N at a time (default 4, TD-352; -j 1 is
# one after another), and reads each suite's own tally — its last "N passed, M failed" line. A
# suite FAILS the run when it exits nonzero, reports M > 0, or prints no tally at all (a suite
# that died before its summary is not a pass). `bash tests/*.sh` runs only the first file, and
# the hand loop `for t in tests/*.sh; do bash "$t"; done` exits with the LAST suite's status —
# neither can gate CI; this can.
#
# Each suite's lines are printed together when it ends, so the order is the order they end in;
# the SKIP and FAILED lists at the end are in name order. The suites in LONGEST start first, so
# that none of them is left running alone at the end. A suite that fails only beside others is
# fixed (its own state, more room for a wait), never run again until it passes.
#
# One failure is run again, once: a suite that failed while the day changed, by UTC or by the local
# clock (TD-530). Such a suite read the date before midnight and the scripts it calls read it after, so
# it can fail on code that is right. The second run's result counts, whatever it is, and the suite's line
# says "run again", with what failed in the first run under it. A suite that fails within one day is never run again.
#
# SKIPs read green in a suite's own tally (TD-046), so they are counted here: every line
# starting "SKIP:" is listed in the summary, and with --strict — or CI set, as GitHub
# Actions sets it — any skip fails the run, because in CI a skipped check is a check that
# did not run. Exit 0 all green, 1 any failure (or strict skip), 2 bad usage / no suites,
# 128 + the signal when stopped (INT, TERM, HUP), with nothing left running.
#
# --only FILE runs only the suites FILE names, one a line (blank lines and lines starting "#" are passed
# over): tests/ledger_readers.txt is what a ledger- or board-only PR runs (TD-361). A name DIR lacks is
# exit 2, so that a renamed suite never drops out unseen.
#
# Lives at the repo root, not in tests/, so the suite loop never runs it. Tooling; never
# synced.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo, and a suite would write there (TD-409)
unset CLAUDE_CONFIG_DIR CODEX_HOME GEMINI_CLI_HOME GROK_HOME  # a session on a second login has one set, and the real sessions there would be read
# The suites that take longest, longest first (seconds in TD-352's Log). A name DIR lacks is passed over.
LONGEST=(test_check_cadence.sh)

usage() { echo "run_tests: $1 (usage: run_tests.sh [-j N] [--strict] [--only FILE] [DIR])" >&2; exit 2; }
strict=0; jobs=4; DIR=""; only=""
[ -n "${CI:-}" ] && strict=1
while [ $# -gt 0 ]; do
    case "$1" in
        --strict) strict=1 ;;
        --only) [ -n "${2:-}" ] || usage "--only needs a file"; only="$2"; shift ;;
        -j) [ $# -ge 2 ] || usage "-j needs a number"; jobs="$2"; shift ;;
        -j*) jobs="${1#-j}" ;;
        -*) usage "unknown option $1" ;;
        *) [ -z "$DIR" ] || usage "one directory at most"; DIR="$1" ;;
    esac
    shift
done
[[ "$jobs" =~ ^[1-9][0-9]{0,2}$ ]] || usage "-j needs a whole number from 1 to 999, not '$jobs'"
[ -n "$DIR" ] || DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/tests"
[ -d "$DIR" ] || { echo "run_tests: no such directory: $DIR" >&2; exit 2; }
shopt -s nullglob
suites=("$DIR"/*.sh)
if [ -n "$only" ]; then
    names=$(grep -vE '^[[:space:]]*(#|$)' "$only" | sort -u)
    [ -r "$only" ] && [ -n "$names" ] || { echo "run_tests: --only $only names no suite" >&2; exit 2; }
    suites=()
    while read -r name; do
        [ -f "$DIR/$name" ] && [[ "$name" == *.sh && "$name" != */* ]] || { echo "run_tests: $only names $name, which is no suite in $DIR" >&2; exit 2; }
        suites+=("$DIR/$name")
    done <<< "$names"
fi
n=${#suites[@]}
[ "$n" -gt 0 ] || { echo "run_tests: no *.sh suites in $DIR" >&2; exit 2; }
[ "$jobs" -le "$n" ] || jobs=$n

order=()   # indexes into suites: LONGEST's first, then the rest by name
for l in "${LONGEST[@]}"; do
    for ((i = 0; i < n; i++)); do [ "${suites[i]##*/}" = "$l" ] && order+=("$i"); done
done
for ((i = 0; i < n; i++)); do
    case " ${LONGEST[*]} " in *" ${suites[i]##*/} "*) ;; *) order+=("$i") ;; esac
done

# Some suites copy files/ while others run Python from it, and a __pycache__ file written meanwhile
# can vanish under the copy: compile it all first, so that nothing is written there during the run.
for d in "$DIR/../files/scripts" "$DIR/../launcher"; do
    [ -d "$d" ] && python3 -m compileall -q "$d" >/dev/null 2>&1
done

# A stop by signal (TD-377). bash loses a signal in two places: `read` checks for one, then blocks, and
# misses one that came between; and a trap whose moment falls in a $(…) of the same shell can fail to
# parse and be dropped ("trap: line 2: unexpected EOF"). So a trap here only notes the signal, no read
# waits without a limit, and from the traps to the end neither this shell nor a worker runs a $(…): what
# needs one is a function above the traps, which runs in a ( … ), or in stop() once signals are ignored.

# Every live process below $roots, theirs included: one pid a line. They share this run's process
# group (precheck.py ends that whole group), and the group may hold our caller, so it is never signalled.
# A child whose suite ended before it hangs below nobody: it is known by the run's mark in its environment.
tree() {
    local marked
    marked=$(grep -lsF "RUN_TESTS_RUN=$W" /dev/null /proc/[0-9]*/environ | cut -d/ -f3 | tr '\n' ' ')
    ps -A -o pid= -o ppid= -o stat= | awk -v roots="$roots $marked" '
        $3 !~ /^Z/ { kids[$2] = kids[$2] " " $1; alive[$1] = 1 }
        END { m = split(roots, q, " ")
              for (i = 1; i <= m; i++) { if (!(q[i] in alive) || seen[q[i]]++) continue
                  print q[i]; k = split(kids[q[i]], c, " "); for (j = 1; j <= k; j++) q[++m] = c[j] } }'
}
freeze() {   # stop the tree until no new child shows, so that none is missed: pids is all of it
    local was="-" _
    pids=""
    for _ in {1..50}; do
        [ "$pids" != "$was" ] || break
        was="$pids"; pids=$(tree)
        [ -z "$pids" ] || kill -STOP $pids 2>/dev/null
    done
    roots="$roots $pids"   # a child whose parent ends is still known
}
gone() {   # wait at most $1 seconds for the whole tree to end
    local end=$((SECONDS + $1))
    while :; do
        pids=$(tree)
        [ -n "$pids" ] || return 0
        [ "$SECONDS" -lt "$end" ] || return 1
        sleep 0.1
    done
}
stop() {   # $1 = the signal's number. Every step has a limit, so that a stop always ends
    trap '' INT TERM HUP
    echo "run_tests: stopped by signal $1 — ending the suites still running" >&2
    local pids roots="${workers[*]}"
    freeze
    if [ -n "$pids" ]; then
        # each suite's own EXIT trap gets some seconds to clean up; what is left then, or was started since, is killed
        kill -TERM $pids 2>/dev/null; kill -CONT $pids 2>/dev/null
        if ! gone 3; then
            freeze
            [ -z "$pids" ] || kill -KILL $pids 2>/dev/null
            # a killed process is there until the machine gets to it: the caller is told once it is not
            gone 20 || echo "run_tests: still there after a KILL:" $pids >&2
        fi
    fi
    exit $((128 + $1))
}
stop_if_told() { [ "$sig" = 0 ] || stop "$sig"; }

TALLY_RE='([0-9]+) passed, ([0-9]+) failed'
summary() {   # $1 = a suite's index, $2 = its exit code, $3 = its seconds, $4 = what its line says last: what the run prints and counts of it
    local i="$1" rc="$2" note="$4" name="${suites[$1]##*/}" out tally p="?" f="?" verdict=ok
    out=$(cat "$W/$i/out")
    tally=$(grep -Eo "$TALLY_RE" <<< "$out" | tail -1)
    if [[ "$tally" =~ $TALLY_RE ]]; then p=${BASH_REMATCH[1]}; f=${BASH_REMATCH[2]}; fi
    if [ "$f" = "?" ]; then verdict="FAIL (no tally)"
    elif [ "$f" != 0 ]; then verdict="FAIL"
    elif [ "$rc" != 0 ]; then verdict="FAIL (exit $rc)"
    fi
    {
        printf '%-40s %s passed, %s failed  %s  %ss%s\n' "$name" "$p" "$f" "$verdict" "$3" "$note"
        # the suite's own FAIL lines, or its tail when it printed none
        [ "$verdict" = ok ] || { grep -E '^FAIL' <<< "$out" || tail -15 <<< "$out"; } | sed 's/^/    /'
        [ -z "$note" ] || cat "$W/$i/first"
    } > "$W/$i/text"
    grep -E '^SKIP:' <<< "$out" > "$W/$i/skips"
    echo "${verdict%% *} $p $f" > "$W/$i/end"   # last: with it, the others are whole
}

# a signal is only noted, for the whole run; the loop that reads the pipe acts on it, once every worker is recorded
W=""; workers=(); sig=0
trap '[ -z "$W" ] || rm -rf "$W"' EXIT
trap 'sig=1' HUP; trap 'sig=2' INT; trap 'sig=15' TERM
no_dir() { [ "$sig" = 0 ] && exit 2; exit $((128 + sig)); }   # a signal to the group can end mkdir itself
d="${TMPDIR:-/tmp}/run_tests.$$.$RANDOM$RANDOM"
mkdir -m 700 "$d" || no_dir   # not mktemp, which needs a $(…); mkdir fails on a name that is there
W="$d"

# Each worker takes the next suite nobody has taken (mkdir is the claim), leaves its output and what
# summary() makes of it in $W, and sends its index down the pipe; the pipe closes when the last one ends.
# A suite gets neither end of it, so that nothing a suite leaves behind can hold it open. A signal
# sent to the whole group (a closed terminal, `timeout`) must not end a worker before its suite, which
# stop() finds through it: the worker only takes no more suites.
mkfifo "$W/done" || no_dir
exec 5<> "$W/done" 4< "$W/done" 3> "$W/done" 5>&-   # 5 only keeps the other two from waiting for each other
days() { date -u +%F; date +%F; }   # the suites and the scripts read one or the other
day_changed() {   # $1 = a suite's index: whether the day changed while it ran. A day that was not read is no change
    local utc0="" local0="" utc1="" local1=""
    { read -r utc0; read -r local0; } < "$W/$1/days0"
    { read -r utc1; read -r local1; } < "$W/$1/days1"
    [ -n "$utc0" ] && [ -n "$local0" ] && [ -n "$utc1" ] && [ -n "$local1" ] && [ "$utc0 $local0" != "$utc1 $local1" ]
}
worker() {
    local i t0 rc note verdict _ over=""
    trap - EXIT; trap 'over=1' HUP INT TERM
    for i in "${order[@]}"; do
        [ -z "$over" ] || exit 1
        mkdir "$W/$i" 2>/dev/null || continue
        t0=$SECONDS
        for note in "" "  (run again: the day changed during its first run, which failed)"; do
            days > "$W/$i/days0" 3>&-
            [ -z "$over" ] || exit 1
            # no input, as under precheck.py; the pipe waits for whatever still holds the suite's output
            RUN_TESTS_RUN="$W" bash "${suites[i]}" < /dev/null 2>&1 3>&- | { trap '' HUP INT TERM; exec cat > "$W/$i/out" 3>&-; }
            rc=${PIPESTATUS[0]}
            days > "$W/$i/days1" 3>&-
            ( summary "$i" "$rc" $((SECONDS - t0)) "$note" 3>&- )
            verdict=""; read -r verdict _ < "$W/$i/end"
            [ "$verdict" = FAIL ] && day_changed "$i" || break
            sed -n '2,$s/^    /    first run: /p' "$W/$i/text" > "$W/$i/first" 3>&-   # so that what failed is not lost
        done
        echo "$i." >&3 || exit 1   # the dot ends it: see the loop that reads the pipe
    done
}
start=$SECONDS
for ((k = 0; k < jobs; k++)); do
    ( exec 4<&-; worker ) &
    workers+=($!)
done
exec 3>&-

total_pass=0; total_fail=0; bad=(); seen=()
report() {   # $1 = a suite's index: its line, and its failures
    local i="$1" verdict="" p f
    seen[i]=1
    [ ! -f "$W/$i/end" ] || read -r verdict p f < "$W/$i/end"
    [ "$verdict" = ok ] || bad[i]=1
    if [ -z "$verdict" ]; then
        printf '%-40s ? passed, ? failed  FAIL (did not finish)  ?s\n' "${suites[i]##*/}"
    else
        cat "$W/$i/text"
        [ "$p" = "?" ] || { total_pass=$((total_pass + p)); total_fail=$((total_fail + f)); }
    fi
}
index=""
while :; do
    stop_if_told
    # a second at most, then the signals are looked at again; past 128 is that limit, any other failure the
    # pipe's end. A read its limit ends may have had part of a line, or all of it, so an index ends at its
    # dot, whatever read said
    part=""; read -r -t 1 part <&4; rc=$?
    index+="$part"
    while [[ "$index" == *.* ]]; do report "${index%%.*}"; index="${index#*.}"; done
    [ $rc = 0 ] || [ $rc -gt 128 ] || break
done
stop_if_told
# a worker the kernel ended (out of memory) sent nothing for its suite: that is a failure, never a gap
for ((i = 0; i < n; i++)); do [ -n "${seen[i]:-}" ] || report "$i"; done

failed=(); skipped=()
for ((i = 0; i < n; i++)); do
    name="${suites[i]##*/}"
    [ -z "${bad[i]:-}" ] || failed+=("$name")
    [ ! -f "$W/$i/end" ] || while IFS= read -r s; do skipped+=("$name: ${s#SKIP: }"); done < "$W/$i/skips"
done

echo
echo "$n suites, $total_pass passed, $total_fail failed, ${#skipped[@]} skipped — $((SECONDS - start))s"
for s in "${skipped[@]}"; do echo "  SKIP $s"; done
rc=0
if [ ${#failed[@]} -gt 0 ]; then echo "FAILED: ${failed[*]}"; rc=1; fi
if [ ${#skipped[@]} -gt 0 ] && [ "$strict" = 1 ]; then
    echo "FAILED: ${#skipped[@]} skip(s) under --strict/CI — a skipped check did not run"; rc=1
fi
stop_if_told
exit $rc
