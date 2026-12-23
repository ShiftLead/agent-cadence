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

# until every worker is started and recorded, a signal is only noted: stop() could miss one
W=""; workers=(); sig=0
trap '[ -z "$W" ] || rm -rf "$W"' EXIT
trap 'sig=1' HUP; trap 'sig=2' INT; trap 'sig=15' TERM
no_dir() { [ "$sig" = 0 ] && exit 2; exit $((128 + sig)); }   # a signal to the group can end mktemp itself
W=$(mktemp -d) || no_dir

# Every process below the workers, theirs included: one pid a line. They share this run's process
# group (precheck.py ends that whole group), and the group may hold our caller, so it is never signalled.
# A child whose suite ended before it hangs below nobody: it is known by the run's mark in its environment.
tree() {
    local marked
    marked=$(grep -lsF "RUN_TESTS_RUN=$W" /dev/null /proc/[0-9]*/environ | cut -d/ -f3 | tr '\n' ' ')
    ps -A -o pid= -o ppid= | awk -v roots="${workers[*]} $marked" '
        { kids[$2] = kids[$2] " " $1; alive[$1] = 1 }
        END { m = split(roots, q, " ")
              for (i = 1; i <= m; i++) { if (!(q[i] in alive)) continue
                  print q[i]; k = split(kids[q[i]], c, " "); for (j = 1; j <= k; j++) q[++m] = c[j] } }'
}
stop() {   # $1 = the signal's number
    trap '' INT TERM HUP
    echo "run_tests: stopped by signal $1 — ending the suites still running" >&2
    local pids="" was="-" _
    # freeze the tree until no new child shows, so that none is missed; then end it, giving each
    # suite's own EXIT trap two seconds to clean up
    while [ "$pids" != "$was" ]; do
        was="$pids"; pids=$(tree)
        [ -z "$pids" ] || kill -STOP $pids 2>/dev/null
    done
    if [ -n "$pids" ]; then
        kill -TERM $pids 2>/dev/null; kill -CONT $pids 2>/dev/null
        for _ in {1..20}; do kill -0 $pids 2>/dev/null || break; sleep 0.1; done
        kill -KILL $pids 2>/dev/null
    fi
    exit $((128 + $1))
}

# Each worker takes the next suite nobody has taken (mkdir is the claim), leaves its output, exit
# code and seconds in $W, and sends its index down the pipe; the pipe closes when the last one ends.
# A suite gets neither end of it, so that nothing a suite leaves behind can hold it open. A signal
# sent to the whole group (a closed terminal, `timeout`) must not end a worker before its suite, which
# stop() finds through it: the worker only takes no more suites.
mkfifo "$W/done" || no_dir
exec 5<> "$W/done" 4< "$W/done" 3> "$W/done" 5>&-   # 5 only keeps the other two from waiting for each other
worker() {
    local i t0 out rc over=""
    trap - EXIT; trap 'over=1' HUP INT TERM
    for i in "${order[@]}"; do
        [ -z "$over" ] || exit 1
        mkdir "$W/$i" 2>/dev/null || continue
        t0=$SECONDS
        out=$(RUN_TESTS_RUN="$W" exec bash "${suites[i]}" < /dev/null 2>&1 3>&-); rc=$?   # no input, as under precheck.py
        printf '%s\n' "$out" > "$W/$i/out"
        echo "$rc $((SECONDS - t0))" > "$W/$i/end"
        echo "$i" >&3 || exit 1
    done
}
start=$SECONDS
for ((k = 0; k < jobs; k++)); do
    ( exec 4<&-; worker ) &
    workers+=($!)
done
exec 3>&-
trap 'stop 1' HUP; trap 'stop 2' INT; trap 'stop 15' TERM
[ "$sig" = 0 ] || stop "$sig"

TALLY_RE='([0-9]+) passed, ([0-9]+) failed'
total_pass=0; total_fail=0
report() {   # $1 = a suite's index: its line, and its failures
    local i="$1" name="${suites[$1]##*/}" out="" rc="" secs="?" tally p f verdict=ok
    [ -f "$W/$i/end" ] && { read -r rc secs < "$W/$i/end"; out=$(cat "$W/$i/out"); }
    tally=$(grep -Eo "$TALLY_RE" <<< "$out" | tail -1)
    if [[ "$tally" =~ $TALLY_RE ]]; then
        p=${BASH_REMATCH[1]}; f=${BASH_REMATCH[2]}
        total_pass=$((total_pass + p)); total_fail=$((total_fail + f))
    else
        p="?"; f="?"
    fi
    if [ -z "$rc" ]; then verdict="FAIL (did not finish)"
    elif [ "$f" = "?" ]; then verdict="FAIL (no tally)"
    elif [ "$f" != 0 ]; then verdict="FAIL"
    elif [ "$rc" != 0 ]; then verdict="FAIL (exit $rc)"
    fi
    printf '%-40s %s passed, %s failed  %s  %ss\n' "$name" "$p" "$f" "$verdict" "$secs"
    if [ "$verdict" != ok ]; then
        bad[i]=1
        # the suite's own FAIL lines, or its tail when it printed none
        { grep -E '^FAIL' <<< "$out" || tail -15 <<< "$out"; } | sed 's/^/    /'
    fi
    skips[i]=$(grep -E '^SKIP:' <<< "$out")
    seen[i]=1
}
bad=(); skips=(); seen=()
while read -r i <&4; do report "$i"; done
# a worker the kernel ended (out of memory) sent nothing for its suite: that is a failure, never a gap
for ((i = 0; i < n; i++)); do [ -n "${seen[i]:-}" ] || report "$i"; done

failed=(); skipped=()
for ((i = 0; i < n; i++)); do
    name="${suites[i]##*/}"
    [ -z "${bad[i]:-}" ] || failed+=("$name")
    [ -z "${skips[i]}" ] || while IFS= read -r s; do skipped+=("$name: ${s#SKIP: }"); done <<< "${skips[i]}"
done

echo
echo "$n suites, $total_pass passed, $total_fail failed, ${#skipped[@]} skipped — $((SECONDS - start))s"
for s in "${skipped[@]}"; do echo "  SKIP $s"; done
rc=0
if [ ${#failed[@]} -gt 0 ]; then echo "FAILED: ${failed[*]}"; rc=1; fi
if [ ${#skipped[@]} -gt 0 ] && [ "$strict" = 1 ]; then
    echo "FAILED: ${#skipped[@]} skip(s) under --strict/CI — a skipped check did not run"; rc=1
fi
exit $rc
