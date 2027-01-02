#!/usr/bin/env bash
# suite_slot.py (TD-305): at most N full suites at a time on one machine — the slots, the limit, the
# wait, a nested run, a killed holder; and precheck.py taking a slot around its command.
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
# The waits here are long enough for a machine busy with other suites (TD-352): a run that must succeed is
# cut at 30 s, one that must still be waiting at 6 s.
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
py() { PYTHONPATH="$SCRIPTS" python3 -c "$@"; }

# a holder: takes a slot, writes its env line to $2, then sleeps until killed or $1 seconds pass
cat > "$TMP/hold.py" <<'EOF'
import sys, time, suite_slot as S
S.room = lambda others: None   # a holder's own take of a higher slot never waits on this machine's memory
s = S.take("PR 1", repo="r", sid="sess-1")
open(sys.argv[2], "w").write("none" if s is None else f"{s.n} {s.env()['CADENCE_SUITE_SLOT']}")
time.sleep(float(sys.argv[1]))
EOF
hold() { PYTHONPATH="$SCRIPTS" python3 "$TMP/hold.py" "$1" "$2" & }
waitfor() { for _ in $(seq 1 300); do [ -s "$1" ] && return 0; sleep 0.1; done; return 1; }

# 1. the limit file sets N; without one, the machine's own default is 1 or more
mkdir -p "$CADENCE_SUITE_DIR"; echo 3 > "$CADENCE_SUITE_DIR/limit"
n=$(py 'import suite_slot as S; print(S.limit()[0])')
rm "$CADENCE_SUITE_DIR/limit"
d=$(py 'import suite_slot as S; n, src = S.limit(); print(n, "|", src)')
[ "$n" = 3 ] && [ "${d%% *}" -ge 1 ] && grep -q "cores over 4" <<< "$d" \
  && ok "1 limit file read; default $d" || bad "1 n=$n d=$d"

# 1b. status names the file a number was read from and never calls it set (TD-363), with the default of a run started
# here beside it; with no usable number in the file it gives that default and its working, on one line; bytes that are not UTF-8
# and a character isdigit() takes and int() does not are no usable number either (TD-411)
r=$(py '
import contextlib, io, json, suite_slot as S
S.default_limit = lambda: (7, "the working")
f = S.slot_dir() / "limit"
def status(*a):
    with contextlib.redirect_stdout(io.StringIO()) as out:
        S.main(["status", *a])
    return out.getvalue()
f.write_text("3\n"); j = json.loads(status("--json"))
print("file", status() == f"suites at once: 3, from {f} (its writer says why: on a ShiftLead machine, `ao doctor`)\n"
                          "with no file, a run started here would allow 7: the working\n")
print("json", j["limit"], j["from"] == f"from {f}", j["caller_default"], sorted(j))
for data in (None, b"", b"0\n", b"3 set by hand\n", b"\xff\xfe3\n", "\u00b2\n".encode()):
    f.unlink(missing_ok=True) if data is None else f.write_bytes(data)
    try:
        j = json.loads(status("--json"))
        print("default", status() == "suites at once: 7 (the working)\n", j["limit"], j["from"], j["caller_default"])
    except ValueError as e:
        print("raised on", data, type(e).__name__)
f.unlink()' 2>&1)
[ "$r" = "file True
json 3 True 7 ['caller_default', 'dir', 'from', 'holders', 'limit', 'waiters']
$(for _ in 1 2 3 4 5 6; do echo "default True 7 the working 7"; done)" ] \
  && ok "1b status: a number from the file names the file and the default here; without one, the default" || bad "1b $r"

# 2. with N=1 a second run waits while the first holds slot-0, saying who holds it
echo 1 > "$CADENCE_SUITE_DIR/limit"
hold 90 "$TMP/h1"; H1=$!
waitfor "$TMP/h1"
out=$(timeout 6 env PYTHONPATH="$SCRIPTS" python3 -c 'import suite_slot as S; S.take("main", repo="x")' 2>&1); rc=$?
[ $rc -eq 124 ] && grep -q "waiting for a suite slot, 1 of 1 held (r PR 1, 0m)" <<< "$out" \
  && ok "2 a second run waits and names the holder" || bad "2 rc=$rc $out"

# 3. status lists the holder; a stale slot file (no live pid) is free to a reader
echo '{"pid": 999999, "start": 1, "repo": "gone", "what": "x", "since": 0}' > "$CADENCE_SUITE_DIR/slot-5"
st=$(py 'import suite_slot as S, sys; sys.exit(S.main(["status", "--json"]))')
n_h=$(python3 -c 'import json,sys; print(len(json.loads(sys.argv[1])["holders"]))' "$st")
[ "$n_h" = 1 ] && grep -q '"sid": "sess-1"' <<< "$st" && ok "3 status: one live holder, the stale file ignored" || bad "3 $st"
rm -f "$CADENCE_SUITE_DIR/slot-5"

# 4. a run inside the holder (its CADENCE_SUITE_SLOT) takes none and does not wait
line=$(cat "$TMP/h1"); slotenv=${line#* }
out=$(timeout 30 env CADENCE_SUITE_SLOT="$slotenv" PYTHONPATH="$SCRIPTS" python3 -c 'import suite_slot as S; print(S.take("x"))' 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$out" = None ] && ok "4 a nested run takes no slot" || bad "4 rc=$rc $out"

# 5. a SIGKILLed holder frees its slot at once: the next run takes slot-0
kill -9 $H1; wait $H1 2>/dev/null
out=$(timeout 30 env PYTHONPATH="$SCRIPTS" python3 -c 'import suite_slot as S; print(S.take("main").n)' 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$out" = 0 ] && ok "5 a killed holder's slot is free" || bad "5 rc=$rc $out"

# 6. the nested marker of a holder that has ended no longer counts
out=$(timeout 30 env CADENCE_SUITE_SLOT="$slotenv" PYTHONPATH="$SCRIPTS" python3 -c 'import suite_slot as S; print(S.take("x").n)' 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$out" = 0 ] && ok "6 a dead holder's marker takes a slot of its own" || bad "6 rc=$rc $out"

# 7. a directory that cannot be used is one warning, and the run goes on uncounted
out=$(CADENCE_SUITE_DIR=/proc/nope PYTHONPATH="$SCRIPTS" python3 -c 'import suite_slot as S; print(S.take("x"))' 2>&1)
grep -q "runs uncounted" <<< "$out" && [ "$(tail -1 <<< "$out")" = None ] && ok "7 unusable dir: warned, uncounted" || bad "7 $out"

# 8. with N=2 the second slot is refused when memory is short, and taken when it is not
echo 2 > "$CADENCE_SUITE_DIR/limit"
hold 90 "$TMP/h2"; H2=$!; waitfor "$TMP/h2"
out=$(timeout 6 env PYTHONPATH="$SCRIPTS" python3 -c '
import suite_slot as S
S._meminfo = lambda k: 2 * S.GB
S.take("y")' 2>&1); rc=$?
out2=$(timeout 30 env PYTHONPATH="$SCRIPTS" python3 -c '
import suite_slot as S
S._meminfo = lambda k: 64 * S.GB
S._chain = lambda cg: []
print(S.take("y").n)' 2>&1); rc2=$?
[ $rc -eq 124 ] && grep -q "short of memory, 2.0 GB free" <<< "$out" && [ $rc2 -eq 0 ] && [ "$out2" = 1 ] \
  && ok "8 slot 1 kept only with room" || bad "8 rc=$rc $out / rc2=$rc2 $out2"
kill $H2 2>/dev/null; wait $H2 2>/dev/null

# 8b. the wait file says why it waits (TD-308): slot-1 free but refused for memory -> `short`; every slot
# held -> no `short`; status shows it; the files are gone after
echo 2 > "$CADENCE_SUITE_DIR/limit"; rm -f "$TMP/h4"
hold 90 "$TMP/h4"; H4=$!; waitfor "$TMP/h4"
out=$(timeout 30 env PYTHONPATH="$SCRIPTS" python3 -c '
import contextlib, fcntl, io, json, os, suite_slot as S
S.room = lambda others: "short of memory, 2.1 GB free of 4 needed"
d = S.slot_dir(); wf = d / f"wait-{os.getpid()}"; seen = []; keep = []
def sleep(_):
    seen.append(json.loads(wf.read_text()))
    if len(seen) == 1:
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            S.main(["status", "--json"])
        seen.append(json.loads(buf.getvalue())["waiters"])
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            S.main(["status"])
        seen.append(buf.getvalue())
        fd = os.open(d / "slot-1", os.O_RDWR | os.O_CREAT); fcntl.flock(fd, fcntl.LOCK_EX); keep.append(fd)   # now every slot is held
        os.ftruncate(fd, 0); os.pwrite(fd, json.dumps({"pid": os.getpid(), "start": S.proc_start(os.getpid()), "what": "t", "since": 0}).encode(), 0)
        return
    raise KeyboardInterrupt
try:
    S.take("main", repo="x", sleep=sleep)
except KeyboardInterrupt:
    pass
first, ws, text, second = seen
print("first", first.get("short"))
print("status", [w.get("short") for w in ws])
print("text", "short of memory" in text and "waiting: x main" in text)
print("second", "short" in second, second["since"] == first["since"])
print("left", [p.name for p in (wf, d / f".wait-{os.getpid()}.tmp") if p.exists()])
' 2>&1); rc=$?
kill $H4 2>/dev/null; wait $H4 2>/dev/null
[ $rc -eq 0 ] && grep -qx "first short of memory, 2.1 GB free of 4 needed" <<< "$out" \
  && grep -qx "status \['short of memory, 2.1 GB free of 4 needed'\]" <<< "$out" && grep -qx "text True" <<< "$out" \
  && grep -qx "second False True" <<< "$out" && grep -qx "left \[\]" <<< "$out" \
  && ok "8b the wait file carries short while memory refuses, not while every slot is held" || bad "8b rc=$rc $out"

# --- TD-328: one order for every waiter. A waiter: its own POLL (and STALE, and the promotion limit in seconds),
# takes a slot, appends "<name> <slot>" to $TMP/order, then holds it until killed. Memory always leaves room.
cat > "$TMP/waiter.py" <<'PY'
import os, sys, time, suite_slot as S
name, poll = sys.argv[1], float(sys.argv[2])
S.POLL = poll
S.STALE = float(sys.argv[3]) if len(sys.argv) > 3 else 5.0
S.room = lambda others: None
if len(sys.argv) > 4:
    S.promote_after = lambda: (float(sys.argv[4]) / 60, None)
s = S.take(name, repo="o")
with open(os.path.join(os.path.dirname(sys.argv[0]), "order"), "a") as f:
    f.write(f"{name} {s.n}\n")
time.sleep(60)
PY
waiter() { PYTHONPATH="$SCRIPTS" python3 "$TMP/waiter.py" "$@" & }
nwait() { PYTHONPATH="$SCRIPTS" python3 -c 'import suite_slot as S; print(len(S.waiters()))'; }
until_n() { for _ in $(seq 1 300); do [ "$(nwait)" = "$1" ] && return 0; sleep 0.1; done; return 1; }
lines() { for _ in $(seq 1 300); do [ -f "$TMP/order" ] && [ "$(wc -l < "$TMP/order")" -ge "$1" ] && return 0; sleep 0.1; done; return 1; }
reset() { for p in "$@"; do kill -CONT "$p" 2>/dev/null; kill "$p" 2>/dev/null; wait "$p" 2>/dev/null; done; rm -f "$TMP/order"; }

# 12. three waiters, two slots: the two that began waiting first take them, though the third looks 20 times as often
echo 2 > "$CADENCE_SUITE_DIR/limit"
hold 60 "$TMP/h10"; HA=$!; waitfor "$TMP/h10"; hold 60 "$TMP/h11"; HB=$!; waitfor "$TMP/h11"
waiter A 1.0; WA=$!; until_n 1; waiter B 1.0; WB=$!; until_n 2; waiter C 0.05; WC=$!; until_n 3
kill $HA $HB; wait $HA $HB 2>/dev/null
lines 2; sleep 1.5
got=$(sort "$TMP/order" | cut -d' ' -f1 | tr '\n' ' ')
[ "$got" = "A B " ] && ok "12 two slots free: the first two in the order take them, not the quickest to look" || bad "12 got '$got'"
reset $WA $WB $WC

# 13. a stopped older waiter stops counting once unseen for STALE; a dead one's wait file never counts
echo 1 > "$CADENCE_SUITE_DIR/limit"
echo '{"pid": 999999, "start": 1, "what": "dead", "since": 0}' > "$CADENCE_SUITE_DIR/wait-999999"
touch -d '+1 hour' "$CADENCE_SUITE_DIR/wait-999999"   # never old enough for A or B to sweep (TD-536): it is there to be passed over
hold 60 "$TMP/h12"; HA=$!; waitfor "$TMP/h12"
waiter A 0.1 1.0; WA=$!; until_n 1; waiter B 0.1 1.0; WB=$!; until_n 2
kill -STOP $WA; kill $HA; wait $HA 2>/dev/null
lines 1
got=$(cat "$TMP/order" 2>/dev/null)
[ "$got" = "B 0" ] && ok "13 a stopped waiter ahead is passed over; a dead wait file holds no one back" || bad "13 got '$got'"
rm -f "$CADENCE_SUITE_DIR/wait-999999"; reset $WA $WB

# 14. a later person's run goes before an unattended one that began waiting first
hold 60 "$TMP/h13"; HA=$!; waitfor "$TMP/h13"
CADENCE_SUITE_UNATTENDED=1 waiter U 0.1; WU=$!; until_n 1; waiter I 0.1; WI=$!; until_n 2
kill $HA; wait $HA 2>/dev/null; lines 1
got=$(cat "$TMP/order" 2>/dev/null)
[ "$got" = "I 0" ] && ok "14 an interactive run goes before an earlier unattended one" || bad "14 got '$got'"
reset $WU $WI

# 15. ... and no longer once the unattended one has waited past the limit (here 1 s)
hold 60 "$TMP/h14"; HA=$!; waitfor "$TMP/h14"
CADENCE_SUITE_UNATTENDED=1 waiter U 0.1 5 1; WU=$!; until_n 1; sleep 1.5; waiter I 0.1 5 1; WI=$!; until_n 2
kill $HA; wait $HA 2>/dev/null; lines 1
got=$(cat "$TMP/order" 2>/dev/null)
[ "$got" = "U 0" ] && ok "15 an unattended run past the limit goes in line by its wait" || bad "15 got '$got'"
reset $WU $WI

# 16. the limit is the machine's suite-promote-after, 20 when unset, 20 with a warning when unreadable,
# and read when the file is loaded by path (as shiftlead's conftest loads it), where a bare sibling import fails
pa() { PYTHONPATH="$SCRIPTS" python3 -c 'import suite_slot as S; print(*S.promote_after(), sep="|")'; }
a=$(pa); printf 'suite-promote-after = 5\n' > "$AGENT_CADENCE_REG_DIR/cadence.toml"; b=$(pa)
printf 'suite-promote-after = "soon"\n' > "$AGENT_CADENCE_REG_DIR/cadence.toml"; c=$(pa)
printf 'suite-promote-after = 7\n' > "$AGENT_CADENCE_REG_DIR/cadence.toml"
e=$(cd "$TMP" && python3 -c '
import importlib.util, sys
spec = importlib.util.spec_from_file_location("ss", sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
print(m.promote_after()[0], sys.argv[1].rsplit("/", 1)[0] in sys.path)' "$SCRIPTS/suite_slot.py")
rm -f "$AGENT_CADENCE_REG_DIR/cadence.toml"
[ "$a" = "20|None" ] && [ "$b" = "5|None" ] && grep -q "^20|suite slot: suite-promote-after not read" <<< "$c" && [ "$e" = "7 False" ] \
  && ok "16 suite-promote-after: the machine's value, 20 unset, 20 and a warning when unreadable, read by path too (sys.path left as it was)" || bad "16 a=$a b=$b c=$c e=$e"

# 17. unattended from CADENCE_SUITE_UNATTENDED, overridden by take(unattended=); the wait file, status and the
# waiting line say so; an older pin's wait file (no unattended, no seen) reads as interactive and seen
hold 60 "$TMP/h15"; HA=$!; waitfor "$TMP/h15"
wf() { timeout 30 env "$@" PYTHONPATH="$SCRIPTS" python3 -c '
import contextlib, io, json, os, sys, suite_slot as S
kw = {} if sys.argv[1] == "-" else {"unattended": sys.argv[1] == "1"}
wf = S.slot_dir() / f"wait-{os.getpid()}"; said = []
def sleep(_):
    rec = json.loads(wf.read_text()); buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        S.main(["status"])
    print(rec.get("unattended"), isinstance(rec.get("seen"), float), "unattended" in buf.getvalue(), "unattended" in said[0])
    raise KeyboardInterrupt
try:
    S.take("x", say=said.append, sleep=sleep, **kw)
except KeyboardInterrupt:
    pass' "${W:--}"; }
r1=$(wf CADENCE_SUITE_UNATTENDED=1); r2=$(W=0 wf CADENCE_SUITE_UNATTENDED=1); r3=$(wf CADENCE_SUITE_UNATTENDED=0); r4=$(W=1 wf X=1)
old=$(PYTHONPATH="$SCRIPTS" python3 -c 'import suite_slot as S, time; w = {"pid": 5, "since": time.time() - 1}
print(S.order_key(w, time.time(), 1200)[0], S.seen_lately(w, time.time()))')
[ "$r1" = "True True True True" ] && [ "$r2" = "False True False False" ] && [ "$r3" = "False True False False" ] \
  && [ "$r4" = "True True True True" ] && [ "$old" = "False True" ] \
  && ok "17 CADENCE_SUITE_UNATTENDED and unattended= read and shown; an older pin's wait file is interactive and seen" \
  || bad "17 r1=$r1 r2=$r2 r3=$r3 r4=$r4 old=$old"

# 18. an older pin's waiter ahead of a new run keeps its place: the free slot is not taken past it
echo 2 > "$CADENCE_SUITE_DIR/limit"; sleep 60 & SL=$!
PYTHONPATH="$SCRIPTS" python3 -c 'import json, sys, time, suite_slot as S
pid = int(sys.argv[1]); (S.slot_dir() / f"wait-{pid}").write_text(json.dumps({"pid": pid, "start": S.proc_start(pid), "what": "old", "since": time.time() - 5}))' $SL
out=$(timeout 6 env PYTHONPATH="$SCRIPTS" python3 -c 'import suite_slot as S; S.room = lambda o: None; S.take("new")' 2>&1); rc=$?
kill $SL; wait $SL 2>/dev/null; rm -f "$CADENCE_SUITE_DIR/wait-$SL"
[ $rc -eq 124 ] && grep -qF "1 of 2 held" <<< "$out" && grep -qF "behind 1 waiting (? old" <<< "$out" \
  && ok "18 an older pin's waiter keeps its place" || bad "18 rc=$rc $out"
kill $HA; wait $HA 2>/dev/null

# 25. a run killed in line leaves its wait file, and the next take() removes it once it is older than STALE (TD-536);
# a live waiter's and a stopped one's stay however old, and so does a dead one's written within STALE. An old file with no
# readable record goes, one that cannot be removed (a directory) stops nothing, and status removes nothing
echo 1 > "$CADENCE_SUITE_DIR/limit"; rm -f "$CADENCE_SUITE_DIR"/wait-* "$CADENCE_SUITE_DIR"/.wait-* "$TMP/h25"
hold 90 "$TMP/h25"; HA=$!; waitfor "$TMP/h25"
waiter K 60; WK=$!; until_n 1; waiter N 60; WN=$!; until_n 2; waiter L 60; WL=$!; until_n 3; waiter T 60; WT=$!; until_n 4
sleep 1   # each has made its first look and sleeps for 60 s: none writes its file again
kill -9 $WK $WN; wait $WK $WN 2>/dev/null; kill -STOP $WT
( cd "$CADENCE_SUITE_DIR" && mkdir wait-0dir && echo '{"pid"' > wait-half && cp "wait-$WK" .wait-999999.tmp && : > .wait-999998.tmp \
  && : > .wait-999997.tmp && touch -d '-20 seconds' wait-0dir wait-half .wait-999999.tmp .wait-999998.tmp "wait-$WK" "wait-$WL" "wait-$WT" )
left() { ( cd "$CADENCE_SUITE_DIR" && find . -name '*wait-*' -printf '%f\n' | sort | tr '\n' ' ' ); }
names() { printf '%s\n' "$@" | sort | tr '\n' ' '; }
all=$(names wait-0dir wait-half .wait-99999{7,8,9}.tmp "wait-$WK" "wait-$WN" "wait-$WL" "wait-$WT")
before=$(left); py 'import suite_slot as S; S.main(["status"])' > /dev/null; seen=$(left)
# 7 s and 20 s: on either side of the 15, with room for a busy machine
touch -d '-7 seconds' "$CADENCE_SUITE_DIR/wait-$WN" "$CADENCE_SUITE_DIR/.wait-999997.tmp"
out=$(timeout 30 env PYTHONPATH="$SCRIPTS" python3 -c '
import suite_slot as S
def sleep(_): raise KeyboardInterrupt
try:
    S.take("next", sleep=sleep)
except KeyboardInterrupt:
    print("waited")' 2>&1); rc=$?
got=$(left); want=$(names wait-0dir .wait-999997.tmp "wait-$WN" "wait-$WL" "wait-$WT")
[ "$before" = "$all" ] && [ "$seen" = "$all" ] && [ $rc -eq 0 ] && grep -qx waited <<< "$out" && [ "$got" = "$want" ] \
  && ok "25 take() sweeps the old wait files of dead runs, and no live, stopped or fresh one; status sweeps none" \
  || bad "25 rc=$rc all='$all' before='$before' status='$seen' got='$got' want='$want' $out"
reset $HA $WL $WT; rm -rf "$CADENCE_SUITE_DIR"/wait-* "$CADENCE_SUITE_DIR"/.wait-*

# 26. TD-550: a look at a worker takes seconds, so the line is read again after it: a run placed ahead meanwhile is waited for,
# and this machine's free slot is left to it. With none placed ahead, the same look takes the slot
echo 1 > "$CADENCE_SUITE_DIR/limit"; sleep 60 & SL=$!
pooled() { timeout 30 env PYTHONPATH="$SCRIPTS" python3 -c '
import json, sys, time, suite_slot as S
pid = int(sys.argv[1])
class Pool:   # every worker is busy
    def hosts(self): return ["far1"]
    def take(self, d, rec, wanted, seen):
        if pid:
            (d / f"wait-{pid}").write_text(json.dumps({"pid": pid, "start": S.proc_start(pid), "what": "earlier", "since": time.time() - 600, "seen": time.time()}))
def sleep(_): raise KeyboardInterrupt
said = []
try:
    print("took", S.take("later", say=said.append, sleep=sleep, pool=Pool()).n)
except KeyboardInterrupt:
    print("waited", "behind 1 waiting (? earlier" in said[0])' "$1" 2>&1; }
a=$(pooled 0); b=$(pooled $SL)
kill $SL; wait $SL 2>/dev/null; rm -f "$CADENCE_SUITE_DIR/wait-$SL"
[ "$a" = "took 0" ] && [ "$b" = "waited True" ] && ok "26 a run placed ahead during the look at a worker keeps this machine's slot" || bad "26 a=$a b=$b"

# 27. TD-550: a run that got a worker's slot has its wait in its use line, as one that got a slot here has
out=$(py '
import suite_slot as S
class Far: pass
class Pool:
    looks = 0
    def hosts(self): return ["far1"]
    def take(self, d, rec, wanted, seen):
        self.looks += 1
        return Far() if self.looks == 2 else None
import time
S.limit = lambda d=None: (0, "")   # no slot here
u = S.Use("x"); far = S.take("x", use=u, pool=Pool(), say=lambda s: None, sleep=lambda _: time.sleep(1))
print(type(far).__name__, u.rec["waited_s"] is not None and 1 <= u.rec["waited_s"] == round(far.waited, 1))' 2>&1)
[ "$out" = "Far True" ] && ok "27 a worker's slot: the wait is in the use line" || bad "27 $out"

# --- precheck.py around a slot: a bare origin, PR 7, gh a shim (as test_precheck.sh)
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

# 9. the command runs holding a slot, and sees it as CADENCE_SUITE_SLOT
cfg 'echo SLOT=$CADENCE_SUITE_SLOT'
out=$(run --pr 7 --no-record); rc=$?
[ $rc -eq 0 ] && grep -qE '^SLOT=0:[0-9]+:[0-9]+$' <<< "$out" && ok "9 the command runs inside slot 0" || bad "9 rc=$rc $out"

# 10. with N=1 and the slot held, precheck waits, then runs once it frees
echo 1 > "$CADENCE_SUITE_DIR/limit"; rm -f "$TMP/h3"
hold 15 "$TMP/h3"; H3=$!; waitfor "$TMP/h3"
cfg 'echo ran'
out=$(run --pr 7 --no-record); rc=$?
wait $H3 2>/dev/null
[ $rc -eq 0 ] && grep -q "waiting for a suite slot, 1 of 1 held" <<< "$out" && grep -q "took suite slot 0 after waiting" <<< "$out" \
  && grep -q '^ran$' <<< "$out" && ok "10 precheck waits for the slot, then runs" || bad "10 rc=$rc $out"

# 11. a run past CADENCE_SUITE_MAX is ended: exit 124, nothing recorded, the slot free again
cfg 'sleep 30'
rm -f "$FAKE/posts"
out=$(CADENCE_SUITE_MAX=1 run --pr 7); rc=$?
free=$(py 'import suite_slot as S; print(len(S.holders()))')
[ $rc -eq 124 ] && grep -q "1-second bound" <<< "$out" && [ ! -e "$FAKE/posts" ] && [ "$free" = 0 ] \
  && ok "11 the bound ends the run, records nothing, frees the slot" || bad "11 rc=$rc posts=$(cat "$FAKE/posts" 2>/dev/null) free=$free $out"

# 19. a docs-only PR's [precheck-paths] command takes no slot unless precheck-paths-suite = "on" (TD-328)
rm -f "$CADENCE_SUITE_DIR/limit"
git -C "$R" checkout -q -b docs; echo n > "$R/docs/note.md"; git -C "$R" add docs/note.md; git -C "$R" commit -qm d
DSHA=$(git -C "$R" rev-parse HEAD); git -C "$R" push -q -f origin "HEAD:refs/pull/7/head"; git -C "$R" checkout -q main
printf '{"number":7,"url":"u","state":"OPEN","title":"t","body":"","baseRefName":"main","headRefName":"docs","headRefOid":"%s","files":[],"isCrossRepository":false}' "$DSHA" > "$FAKE/pr.json"
paths='[precheck-paths]\n"docs/*.md" = "echo NARROW=$CADENCE_SUITE_SLOT"\n'
printf "precheck = \"echo FULL\"\n$paths" > "$R/docs/cadence.toml"
out=$(run --pr 7 --no-record); rc=$?
printf "precheck = \"echo FULL\"\nprecheck-paths-suite = \"on\"\n$paths" > "$R/docs/cadence.toml"
out2=$(run --pr 7 --no-record); rc2=$?
[ $rc -eq 0 ] && grep -qx 'NARROW=' <<< "$out" && grep -qF "takes no suite slot (precheck-paths-suite is not on)" <<< "$out" \
  && [ $rc2 -eq 0 ] && grep -qE '^NARROW=0:[0-9]+:[0-9]+$' <<< "$out2" \
  && ok "19 a docs-only command takes no slot unless the repo sets precheck-paths-suite on" || bad "19 rc=$rc $out / rc2=$rc2 $out2"

# 20. a run that waited reads the PR again before it runs (TD-357). after_wait NAME: hold the one slot, start
# precheck, let the PR become pr2.json for its second read, and leave rc, out, views, free, trees, posts
printf '{"number":7,"url":"u","state":"OPEN","title":"t","body":"","baseRefName":"main","headRefName":"t","headRefOid":"%s","files":[],"isCrossRepository":false}' "$SHA" > "$FAKE/pr.json"
git -C "$R" push -q -f origin "$SHA:refs/pull/7/head"
echo 1 > "$CADENCE_SUITE_DIR/limit"; cfg "echo x >> $TMP/ran"
after() { free=$(py 'import suite_slot as S; print(len(S.holders()))'); views=$(wc -l < "$FAKE/views")
  trees=$(find "$CADENCE_PRECHECK_DIR" -mindepth 1 -maxdepth 1 | wc -l)$(git -C "$R" worktree list | wc -l)
  posts=$(cat "$FAKE/posts" 2>/dev/null); ran=$([ -e "$TMP/ran" ] && echo yes || echo no); }
after_wait() {
  rm -f "$TMP/h20" "$FAKE/views" "$FAKE/posts" "$TMP/ran"
  hold 90 "$TMP/h20"; local h=$!; waitfor "$TMP/h20"
  run --pr 7 "$@" > "$TMP/out20" & local p=$!
  until_n 1; sleep 1.5   # it is in line: its first read is over, and its wait is 1 s or more
  kill $h; wait $h 2>/dev/null
  wait $p; rc=$?; out=$(cat "$TMP/out20"); after
}
pr2() { sed "$1" "$FAKE/pr.json" > "$FAKE/pr2.json"; }
stopped() { [ $rc -eq 2 ] && [ "$ran" = no ] && [ "$free" = 0 ] && [ "$trees" = 01 ] && [ -z "$posts" ] && [ "$views" = 2 ] \
  && grep -q "took suite slot 0 after waiting" <<< "$out"; }
passed() { [ $rc -eq 0 ] && [ "$ran" = yes ] && [ "$free" = 0 ] && [ "$trees" = 01 ] && grep -q "statuses/$SHA .*state=success" <<< "$posts"; }
said() { echo "rc=$rc ran=$ran free=$free trees=$trees views=$views posts=$posts $out"; }

pr2 "s/$SHA/$DSHA/"; after_wait
stopped && grep -qF "$SHA to $DSHA" <<< "$out" && grep -qF "Run it again on the new head" <<< "$out" \
  && ok "20 a head that moved during the wait: exit 2 naming both, nothing run or recorded, the slot free" || bad "20 $(said)"
after_wait --expect "$SHA"
stopped && grep -qF "$SHA to $DSHA" <<< "$out" && ok "20b the same under --expect the old head" || bad "20b $(said)"
for s in MERGED CLOSED; do
  pr2 "s/OPEN/$s/"; after_wait
  stopped && grep -qF "PR 7 is ${s,,} since" <<< "$out" && ! grep -qi "run it again" <<< "$out" \
    && ok "21 a PR ${s,,} during the wait: exit 2 saying so, nothing run or recorded, the slot free" || bad "21 $s $(said)"
done
rm -f "$FAKE/pr2.json"; after_wait
passed && [ "$views" = 2 ] && ! grep -q "cannot read" <<< "$out" && ok "22 an unmoved head runs after the wait and is recorded" || bad "22 $(said)"
echo fail > "$FAKE/pr2.json"; after_wait
passed && [ "$views" = 2 ] && grep -q "cannot read PR 7 again after the wait (HTTP 502)" <<< "$out" \
  && ok "23 a PR that cannot be read again: said, and the run goes on and is recorded" || bad "23 $(said)"
pr2 "s/$SHA/$DSHA/"; rm -f "$FAKE/views" "$FAKE/posts" "$TMP/ran"
out=$(run --pr 7); rc=$?; after
passed && [ "$views" = 1 ] && ok "24 a run that did not wait reads the PR once, as before" || bad "24 $(said)"

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
