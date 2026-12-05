#!/usr/bin/env bash
# suite_slot.py (TD-305): at most N full suites at a time on one machine — the slots, the limit, the
# wait, a nested run, a killed holder; and precheck.py taking a slot around its command.
set -u
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPTS="$DC/files/scripts"
TMP=$(mktemp -d)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$TMP"' EXIT
export CADENCE_PRECHECK_DIR="$TMP/pre"; mkdir -p "$CADENCE_PRECHECK_DIR"   # TD-306: never the machine's /var/tmp
export HOME="$TMP/home" CADENCE_SUITE_DIR="$TMP/suites"
unset CADENCE_SUITE_SLOT CADENCE_SUITE_SID
mkdir -p "$HOME"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
py() { PYTHONPATH="$SCRIPTS" python3 -c "$@"; }

# a holder: takes a slot, writes its env line to $2, then sleeps until killed or $1 seconds pass
cat > "$TMP/hold.py" <<'EOF'
import sys, time, suite_slot as S
s = S.take("PR 1", repo="r", sid="sess-1")
open(sys.argv[2], "w").write("none" if s is None else f"{s.n} {s.env()['CADENCE_SUITE_SLOT']}")
time.sleep(float(sys.argv[1]))
EOF
hold() { PYTHONPATH="$SCRIPTS" python3 "$TMP/hold.py" "$1" "$2" & }
waitfor() { for _ in $(seq 1 100); do [ -s "$1" ] && return 0; sleep 0.1; done; return 1; }

# 1. the limit file sets N; without one, the machine's own default is 1 or more
mkdir -p "$CADENCE_SUITE_DIR"; echo 3 > "$CADENCE_SUITE_DIR/limit"
n=$(py 'import suite_slot as S; print(S.limit()[0])')
rm "$CADENCE_SUITE_DIR/limit"
d=$(py 'import suite_slot as S; n, src = S.limit(); print(n, "|", src)')
[ "$n" = 3 ] && [ "${d%% *}" -ge 1 ] && grep -q "cores over 4" <<< "$d" \
  && ok "1 limit file read; default $d" || bad "1 n=$n d=$d"

# 2. with N=1 a second run waits while the first holds slot-0, saying who holds it
echo 1 > "$CADENCE_SUITE_DIR/limit"
hold 30 "$TMP/h1"; H1=$!
waitfor "$TMP/h1"
out=$(timeout 3 env PYTHONPATH="$SCRIPTS" python3 -c 'import suite_slot as S; S.take("main", repo="x")' 2>&1); rc=$?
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
out=$(timeout 3 env CADENCE_SUITE_SLOT="$slotenv" PYTHONPATH="$SCRIPTS" python3 -c 'import suite_slot as S; print(S.take("x"))' 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$out" = None ] && ok "4 a nested run takes no slot" || bad "4 rc=$rc $out"

# 5. a SIGKILLed holder frees its slot at once: the next run takes slot-0
kill -9 $H1; wait $H1 2>/dev/null
out=$(timeout 3 env PYTHONPATH="$SCRIPTS" python3 -c 'import suite_slot as S; print(S.take("main").n)' 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$out" = 0 ] && ok "5 a killed holder's slot is free" || bad "5 rc=$rc $out"

# 6. the nested marker of a holder that has ended no longer counts
out=$(timeout 3 env CADENCE_SUITE_SLOT="$slotenv" PYTHONPATH="$SCRIPTS" python3 -c 'import suite_slot as S; print(S.take("x").n)' 2>&1); rc=$?
[ $rc -eq 0 ] && [ "$out" = 0 ] && ok "6 a dead holder's marker takes a slot of its own" || bad "6 rc=$rc $out"

# 7. a directory that cannot be used is one warning, and the run goes on uncounted
out=$(CADENCE_SUITE_DIR=/proc/nope PYTHONPATH="$SCRIPTS" python3 -c 'import suite_slot as S; print(S.take("x"))' 2>&1)
grep -q "runs uncounted" <<< "$out" && [ "$(tail -1 <<< "$out")" = None ] && ok "7 unusable dir: warned, uncounted" || bad "7 $out"

# 8. with N=2 the second slot is refused when memory is short, and taken when it is not
echo 2 > "$CADENCE_SUITE_DIR/limit"
hold 30 "$TMP/h2"; H2=$!; waitfor "$TMP/h2"
out=$(timeout 3 env PYTHONPATH="$SCRIPTS" python3 -c '
import suite_slot as S
S._meminfo = lambda k: 2 * S.GB
S.take("y")' 2>&1); rc=$?
out2=$(timeout 3 env PYTHONPATH="$SCRIPTS" python3 -c '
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
hold 30 "$TMP/h4"; H4=$!; waitfor "$TMP/h4"
out=$(timeout 10 env PYTHONPATH="$SCRIPTS" python3 -c '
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
        fd = os.open(d / "slot-1", os.O_RDWR); fcntl.flock(fd, fcntl.LOCK_EX); keep.append(fd)   # now every slot is held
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

# --- precheck.py around a slot: a bare origin, PR 7, gh a shim (as test_precheck.sh)
export XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t PRECHECK_HEAD_WAIT=0
unset CADENCE_FORGE
FAKE="$TMP/fake"; BIN="$TMP/bin"; mkdir -p "$FAKE" "$BIN"
cat > "$BIN/gh" <<'SHIM'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view") cat "$FAKE_DIR/pr.json" ;;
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
hold 8 "$TMP/h3"; H3=$!; waitfor "$TMP/h3"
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

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
