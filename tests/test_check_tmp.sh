#!/usr/bin/env bash
# check_tmp.py (TD-154): one line at session start when the shared temp filesystem is past 80% of
# its inodes or space, and /attention's report naming the largest directories with the cleanups
# for the person. Offline: os.statvfs is stubbed in-process; the walk runs over a temp directory.
# No case may read or reap the live /tmp (TD-423): AGENT_CADENCE_SHARED_TMP is exported for every one, and
# the guard below, loaded into every python3 here, refuses to read the live one and notes who tried.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
unset CLAUDE_CONFIG_DIR CODEX_HOME GEMINI_CLI_HOME GROK_HOME  # each names a real login's folder, which would be read (TD-512)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$DC/files/scripts/check_tmp.py"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" USER=tester
mkdir -p "$HOME"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

mkdir -p "$TMP/site"; export PYTHONPATH="$TMP/site" LIVE_LOG="$TMP/live.log"; : > "$LIVE_LOG"
cat > "$TMP/site/sitecustomize.py" <<'PY'
import os, sys
def refuse(what, path):
    if isinstance(path, (str, bytes)) and os.path.realpath(os.fsdecode(path)) == os.path.realpath("/tmp"):
        with open(os.environ["LIVE_LOG"], "a") as f:
            f.write(f"{what} {sys.argv}\n")
        raise RuntimeError(f"a test may not read the live /tmp: {what}")
sys.addaudithook(lambda event, args: refuse(event, args[0]) if event in ("os.scandir", "os.listdir") else None)
real = os.statvfs   # no audit event of its own
os.statvfs = lambda p: (refuse("os.statvfs", p), real(p))[1]
PY

# run MODE FILES FFREE BLOCKS BFREE BAVAIL [budget]: check_tmp.py MODE with statvfs answering
# those figures (4096-byte blocks) for the temp directory, which is $T
T="$TMP/t"; mkdir -p "$T"
export CLAUDE_CODE_TMPDIR="$T" AGENT_CADENCE_SHARED_TMP="$T"   # both directories read, never the live ones
run() {
  CLAUDE_CODE_TMPDIR="$T" AGENT_CADENCE_SHARED_TMP="$T" python3 - "$@" <<'PY'
import os, sys
sys.path.insert(0, os.path.dirname(os.environ["SCRIPT"]))
import check_tmp as c
mode, files, ffree, blocks, bfree, bavail = sys.argv[1], *map(int, sys.argv[2:7])
if len(sys.argv) > 7:
    c.WALK_BUDGET = float(sys.argv[7])
class S:
    f_files, f_ffree, f_blocks, f_bfree, f_bavail, f_frsize = files, ffree, blocks, bfree, bavail, 4096
os.statvfs = lambda p: S
sys.exit(c.main([mode]))
PY
}
export SCRIPT

# 1. under the threshold: --hook says nothing; --report says it is fine
out=$(run --hook 1000 900 1000 900 900); rc=$?
[ $rc -eq 0 ] && [ -z "$out" ] && ok "1 under 80%: --hook prints nothing" || bad "1 rc=$rc '$out'"
out=$(run --report 1000 900 1000000 900000 900000)
grep -q "^$T: 10% of its inodes (100 of 1,000) and 10% of its space (0.4 GB of 4.1 GB) — fine (warns at 80%)$" <<< "$out" \
  && [ "$(wc -l <<< "$out")" = 1 ] && ok "1b under 80%: --report is one line saying fine, no walk" || bad "1b '$out'"

# 2. inodes past 80% with space nearly free (the 2026-10-26 outage's shape): one warning line naming both
out=$(run --hook 1048576 104857 4000000 3000000 3000000); rc=$?
[ $rc -eq 0 ] && [ "$(wc -l <<< "$out")" = 1 ] \
  && grep -q "^⚠ $T is past 80% — 91% of its inodes (943,719 of 1,048,576) and 25% of its space (4.1 GB of 16.4 GB)\. Every session on this machine shares it; tell the person — \`/attention\` names what fills it (TD-154)$" <<< "$out" \
  && ok "2 inodes at 90.0%, rounded up as df does, space at 25%: one ⚠ line naming both figures" || bad "2 rc=$rc '$out'"

# 3. space past 80% alone warns too
out=$(run --hook 1000 900 1000 150 150)
grep -q "^⚠ $T is past 80% — 10% of its inodes .* and 85% of its space" <<< "$out" && ok "3 space at 85%, inodes low: warns" || bad "3 '$out'"

# 4. past 95%: sessions are about to fail
out=$(run --hook 1048576 2 4000000 2000000 2000000)
grep -q "^✖ $T is past 95% — 100% of its inodes (1,048,574 of 1,048,576) .*: sessions on this machine are about to fail" <<< "$out" \
  && ok "4 inodes at 100%: ✖ sessions are about to fail" || bad "4 '$out'"

# 5. a filesystem with no inode limit (f_files 0) is judged by space alone
out=$(run --hook 0 0 1000 100 100)
grep -q "90% of its space .*; no inode limit" <<< "$out" && ok "5 no inode count: space alone, said so" || bad "5 '$out'"

# 6. --report past the threshold: the largest top-level directories by entries, most first, and the
# cleanups as commands for the person — nothing is removed
mkdir -p "$T/pytest-of-tester/a" "$T/small" "$T/tmpleak"
for i in $(seq 1 30); do : > "$T/pytest-of-tester/a/f$i"; done
for i in $(seq 1 5); do : > "$T/tmpleak/f$i"; done
: > "$T/small/one"; : > "$T/loose-file"
before=$(find "$T" | wc -l)
out=$(run --report 1048576 104857 4000000 3000000 3000000)
first=$(grep -A1 "the largest directories in $T, by entries:" <<< "$out" | tail -1)
grep -q "^⚠ $T is past 80%" <<< "$out" && grep -qE "^ +32  $T/pytest-of-tester$" <<< "$first" \
  && grep -qE "^ +6  $T/tmpleak$" <<< "$out" && grep -qE "^ +2  $T/small$" <<< "$out" && ! grep -q "loose-file" <<< "$out" \
  && grep -q "rm -rf $T/pytest-of-tester" <<< "$out" \
  && grep -q "find $T -mindepth 1 -maxdepth 1 -type d -user tester -name 'tmp\*' -mmin +1440 -exec rm -rf {} +" <<< "$out" \
  && [ "$(find "$T" | wc -l)" = "$before" ] \
  && ok "6 --report names the directories by entries, most first, and prints the cleanups without running them" || bad "6 '$out'"

# 6b. the find never names the temp directory itself, even one called tmp* and owned by the user;
# a path with a space is quoted
mkdir -p "$TMP/tmp x/tmpold"; touch -d '3 days ago' "$TMP/tmp x/tmpold" "$TMP/tmp x"
out=$(USER=$(id -un) CLAUDE_CODE_TMPDIR="$TMP/tmp x" python3 - <<'PY'
import os, sys
sys.path.insert(0, os.path.dirname(os.environ["SCRIPT"]))
import check_tmp as c
print(c.cleanups(c.tmp_dir())[1].split(":  ", 1)[1])
PY
)
cmd=${out/-exec rm -rf \{\} +/-print}
got=$(bash -c "$cmd")
[ "$got" = "$TMP/tmp x/tmpold" ] && grep -q "find '$TMP/tmp x' " <<< "$out" \
  && ok "6b the printed find, run with -print, names only the stale tmp* directory inside — never the temp dir, though it is one" || bad "6b '$out' -> '$got'"

# 7. the walk is bounded: a zero budget stops it and says the counts are partial
out=$(run --report 1048576 104857 4000000 3000000 3000000 0)
grep -q "the walk stopped at 0s: counts are at least these" <<< "$out" && ok "7 a walk past its budget stops and says so" || bad "7 '$out'"

# 8. the directory Claude Code uses: CLAUDE_CODE_TMPDIR, else TMPDIR, else /tmp; unreadable: --hook silent, exit 0
d=$(cd "$DC/files/scripts" && env -u CLAUDE_CODE_TMPDIR TMPDIR=/x python3 -c 'import check_tmp; print(check_tmp.tmp_dir())')
e=$(cd "$DC/files/scripts" && env -u CLAUDE_CODE_TMPDIR -u TMPDIR python3 -c 'import check_tmp; print(check_tmp.tmp_dir())')
[ "$d" = /x ] && [ "$e" = /tmp ] && ok "8 TMPDIR without CLAUDE_CODE_TMPDIR, else /tmp" || bad "8 '$d' '$e'"
out=$(CLAUDE_CODE_TMPDIR="$TMP/nowhere" AGENT_CADENCE_SHARED_TMP="$TMP/nowhere" python3 "$SCRIPT" --hook); rc=$?
out2=$(CLAUDE_CODE_TMPDIR="$TMP/nowhere" AGENT_CADENCE_SHARED_TMP="$TMP/nowhere" python3 "$SCRIPT" --report)
[ $rc -eq 0 ] && [ -z "$out" ] && grep -q "cannot read its filesystem's use — not checked" <<< "$out2" \
  && ok "8b a directory that cannot be read: --hook silent, exit 0; --report says not checked" || bad "8b rc=$rc '$out' '$out2'"

# 9. the real filesystem, unstubbed: exit 0 and at most one line — in a directory of this run's own, so a
# real temp dir past the threshold is never reaped by a test (TD-223)
mkdir -p "$TMP/t9"
out=$(CLAUDE_CODE_TMPDIR="$TMP/t9" AGENT_CADENCE_SHARED_TMP="$TMP/t9" python3 "$SCRIPT" --hook); rc=$?
[ $rc -eq 0 ] && [ "$(printf '%s' "$out" | grep -c '')" -le 1 ] && ok "9 the real temp filesystem: exit 0, at most one line" || bad "9 rc=$rc '$out'"

# 10. TD-223: past the threshold the user's own leftovers a day old are reaped — top-level tmp* and
# precheck-*, pytest-* under pytest-of-<user>/, a read-only tree among them — and nothing else
T="$TMP/t10"; mkdir -p "$T"
old() { mkdir -p "$1" && age "$1"; }
age() { find "$1" -depth -exec touch -h -d '2 days ago' {} +; }   # every entry of the tree, deepest first
old "$T/tmp.AbCdE12345"; mkdir -p "$T/precheck-7-x/head/cache/m"; touch "$T/precheck-7-x/head/cache/m/f"
chmod -R a-w "$T/precheck-7-x/head/cache"; age "$T/precheck-7-x"
mkdir -p "$T/tmpab12cd34/deep"; age "$T/tmpab12cd34"; touch "$T/tmpab12cd34/deep/live"   # a live tree, written at depth
old "$T/tmpnotes"   # a day old, named tmp* but not as tempfile or mktemp name a directory
mkdir -p "$T/pytest-of-tester"; old "$T/pytest-of-tester/pytest-3"; old "$T/pytest-of-tester/other-old"
mkdir -p "$T/tmp.fresh"; old "$T/claude-1000"; old "$T/keep-tmp.old"
ln -s "$T/tmp.fresh" "$T/tmp.link"; touch -h -d '2 days ago' "$T/tmp.link"
out=$(run --report 1000 900 1000 900 900); rc=$?   # under the threshold: nothing touched
[ $rc -eq 0 ] && [ -d "$T/tmp.AbCdE12345" ] && [ -d "$T/precheck-7-x" ] && ! grep -q reaped <<< "$out" \
  && ok "10 under the threshold: nothing is reaped" || bad "10 rc=$rc $out $(ls "$T")"
out=$(run --hook 1000 100 1000 900 900); rc=$?
[ $rc -eq 0 ] && [ ! -e "$T/tmp.AbCdE12345" ] && [ ! -e "$T/precheck-7-x" ] && [ ! -e "$T/pytest-of-tester/pytest-3" ] \
  && grep -q "reaped 3 of your own leftovers unchanged for a day (session folders: 3 days), [0-9,]* entries: " <<< "$out" \
  && ok "10b past the threshold --hook reaps aged tmp*, precheck-* (read-only inside) and pytest-*, saying so" || bad "10b rc=$rc $out $(ls -R "$T")"
[ -d "$T/tmp.fresh" ] && [ -d "$T/claude-1000" ] && [ -d "$T/keep-tmp.old" ] && [ -d "$T/pytest-of-tester/other-old" ] \
  && [ -L "$T/tmp.link" ] && [ -d "$T" ] && [ -e "$T/tmpab12cd34/deep/live" ] && [ -d "$T/tmpnotes" ] \
  && ok "10c a fresh one, a live tree with an old top, tmp* not named as tempfile names it, other names, a symlink and the directory itself are kept" || bad "10c $(ls -la "$T")"
other=$(python3 -c 'import os; print(os.getuid() + 1)')
python3 - "$T" "$other" <<'PY' && ok "10d another user's entry, and a temp dir that is / or above home, are never reaped" || bad "10d"
import os, sys
sys.path.insert(0, os.path.dirname(os.environ["SCRIPT"]))
import check_tmp as c
d = sys.argv[1]; os.makedirs(f"{d}/tmpzz99zz99", exist_ok=True); os.utime(f"{d}/tmpzz99zz99", (0, 0))
assert f"{d}/tmpzz99zz99" in c.reapable(d)
real = os.getuid
os.getuid = lambda: int(sys.argv[2])
assert c.reapable(d) == [], c.reapable(d)
os.getuid = real
os.environ["HOME"] = d + "/inside"          # the temp dir is above home: no temp dir at all
assert c.reapable(d) == [], "home"
assert c.reapable("/") == [], "root"
PY
mkdir -p "$TMP/t10e/other"; old "$TMP/t10e/other/pytest-1"; ln -s "$TMP/t10e/other" "$TMP/t10e/pytest-of-tester"
python3 - "$TMP/t10e" <<'PY' && ok "10e a pytest-of-<user> that is a symlink is not read" || bad "10e"
import os, sys
sys.path.insert(0, os.path.dirname(os.environ["SCRIPT"]))
import check_tmp as c
assert c.reapable(sys.argv[1]) == [], c.reapable(sys.argv[1])
PY

# 11. TD-296: Claude Code session folders, claude-<uid>/<project>/<uuid>/, idle 3 days, and in each seat dir
# <name>-<uid>/<seat>/ its pytest-of-<user>/pytest-* and session folders; restraint: a 2-day one, one with a
# file written today, a non-uuid name, a group not named -<uid>, a symlinked seat, and precheck.py's narrow reap
T="$TMP/t11"; U=$(id -u); mkdir -p "$T"
aged() { mkdir -p "$1" && : > "$1/f" && find "$1" -depth -exec touch -h -d "$2 days ago" {} +; }
S1=0a1b2c3d-0000-4000-8000-00000000000a S2=0a1b2c3d-0000-4000-8000-00000000000b
S3=0a1b2c3d-0000-4000-8000-00000000000c S4=0a1b2c3d-0000-4000-8000-00000000000d
aged "$T/claude-$U/-home-x-proj/$S1" 4                     # sentinel: must go
aged "$T/claude-$U/-home-x-proj/$S2" 2                     # two days: kept (a resumed session expects it)
aged "$T/claude-$U/-home-x-proj/$S3" 4; touch "$T/claude-$U/-home-x-proj/$S3/today"   # written today: kept
aged "$T/claude-$U/-home-x-proj/not-a-session" 4           # not a session id: kept
aged "$T/shiftlead-$U/seat1/pytest-of-tester/pytest-5" 2   # a seat's pytest run dir: must go
aged "$T/shiftlead-$U/seat1/claude-$U/-home-x-proj/$S4" 4  # a seat's session folder: must go
aged "$T/shiftlead-$U/seat1/keep-me" 4                     # anything else in a seat: kept
aged "$T/shiftlead-x/seat2/pytest-of-tester/pytest-6" 2    # a group not named -<uid>: not read
aged "$TMP/t11-elsewhere/pytest-of-tester/pytest-7" 2; ln -s "$TMP/t11-elsewhere" "$T/shiftlead-$U/seat3"   # a symlinked seat: not read
python3 - "$T" <<'PY2' && ok "11 precheck.py's narrow reap (its one name) leaves session folders and seat dirs alone" || bad "11"
import os, sys
sys.path.insert(0, os.path.dirname(os.environ["SCRIPT"]))
import check_tmp as c
assert c.reapable(sys.argv[1], ("precheck-*",)) == [], c.reapable(sys.argv[1], ("precheck-*",))
PY2
out=$(run --hook 1000 100 1000 900 900); rc=$?
[ $rc -eq 0 ] && [ ! -e "$T/claude-$U/-home-x-proj/$S1" ] && [ ! -e "$T/shiftlead-$U/seat1/pytest-of-tester/pytest-5" ] \
  && [ ! -e "$T/shiftlead-$U/seat1/claude-$U/-home-x-proj/$S4" ] \
  && grep -q "reaped 3 of your own leftovers unchanged for a day (session folders: 3 days), [0-9,]* entries: $S1, $S4, pytest-5" <<< "$out" \
  && ok "11b past the threshold: a session folder idle 3 days, a seat's pytest run dir and a seat's session folder are reaped, named" || bad "11b rc=$rc $out $(find "$T")"
[ -d "$T/claude-$U/-home-x-proj/$S2" ] && [ -e "$T/claude-$U/-home-x-proj/$S3/today" ] && [ -d "$T/claude-$U/-home-x-proj/not-a-session" ] \
  && [ -d "$T/shiftlead-$U/seat1/keep-me" ] && [ -d "$T/shiftlead-x/seat2/pytest-of-tester/pytest-6" ] \
  && [ -d "$TMP/t11-elsewhere/pytest-of-tester/pytest-7" ] && [ -d "$T/claude-$U/-home-x-proj" ] \
  && ok "11c a 2-day session folder, one written today, a non-uuid name, other seat files, an other-named group and a symlinked seat are kept" || bad "11c $(find "$T")"
python3 - "$T" <<'PY2' && ok "11d the claude-<uid> folder read is the running user's own uid alone" || bad "11d"
import os, sys, time
sys.path.insert(0, os.path.dirname(os.environ["SCRIPT"]))
import check_tmp as c
d = sys.argv[1]; s = f"{d}/claude-{os.getuid()}/-home-x-proj/0a1b2c3d-0000-4000-8000-00000000000e"
os.makedirs(s); os.utime(s, (0, 0))
assert s in c.reapable(d), c.reapable(d)
real = os.getuid; uid = real()
os.getuid = lambda: uid + 1
assert c.reapable(d) == [], c.reapable(d)
os.getuid = real
PY2

# 11e. symlinks at each level of a session folder's path are never followed: a symlinked claude-<uid>, a
# symlinked project and a symlinked session id, each to an aged tree whose session folder must survive;
# a group named claude-<uid> is not read as a seat group; and ~/.claude as the temp dir reaps nothing
T="$TMP/t11e"; mkdir -p "$T"
aged "$TMP/t11e-a/proj/$S1" 4; aged "$TMP/t11e-b/$S2" 4; aged "$TMP/t11e-c" 4
mkdir -p "$T/claude-$U/p2" "$T/g-$U"
ln -s "$TMP/t11e-a" "$T/g-$U/x"   # a seat that is a symlink
aged "$T/claude-$U/seatlike/pytest-of-tester/pytest-9" 2   # claude-<uid> read as a seat group would reap this
ln -s "$TMP/t11e-b" "$T/claude-$U/p3"; ln -s "$TMP/t11e-c" "$T/claude-$U/p2/$S3"
touch -h -d "4 days ago" "$T/claude-$U/p3" "$T/claude-$U/p2/$S3" "$T/claude-$U/p2" "$T/g-$U/x"   # aged links: only the symlink guard keeps them
T2="$TMP/t11e-home"; mkdir -p "$T2/.claude/tmp"; aged "$T2/.claude/tmp/claude-$U/p/$S4" 4
python3 - "$T" "$T2" "$TMP/t11e-a" <<'PY2' && ok "11e no symlinked claude-<uid>, project, session or seat is followed; claude-<uid> is no seat group; ~/.claude reaps nothing" || bad "11e"
import os, sys
sys.path.insert(0, os.path.dirname(os.environ["SCRIPT"]))
import check_tmp as c
d, home, a = sys.argv[1:4]
assert c.reapable(d) == [], c.reapable(d)
ln = f"{d}/claude-{os.getuid()}"
os.rename(ln, ln + ".real"); os.symlink(a, ln)   # claude-<uid> itself a symlink to a tree with an aged session
assert c.reapable(d) == [], c.reapable(d)
os.environ["HOME"] = home
assert c.reapable(f"{home}/.claude/tmp") == [], c.reapable(f"{home}/.claude/tmp")
PY2

# 11f. --report reaps with the walk's budget, the hook with the 2 s one
python3 - <<'PY2' >/dev/null && ok "11f --report's reap gets WALK_BUDGET, --hook's REAP_BUDGET" || bad "11f"
import os, sys
sys.path.insert(0, os.path.dirname(os.environ["SCRIPT"]))
import check_tmp as c
got = []
c.reap = lambda path, patterns=c.REAP_PATTERNS, budget=c.REAP_BUDGET, keep=(): got.append(round(budget, 1)) or ([], 0, [])
c.largest = lambda path, budget=None: ([], True)
class S:
    f_files, f_ffree, f_blocks, f_bfree, f_bavail, f_frsize = 1000, 100, 1000, 900, 900, 4096
os.statvfs = lambda p: S
c.main(["--hook"]); c.main(["--report"])
assert got == [c.REAP_BUDGET, c.WALK_BUDGET] and c.WALK_BUDGET > c.REAP_BUDGET, got
PY2

# 12. TD-423: the shared directory and the session's own. run2 MODE SHARED OWN SHARED% OWN% same|other: main() with each
# directory's filesystem that full of inodes, the two on one filesystem or on two; $PRE is Python run before it
run2() {
  CLAUDE_CODE_TMPDIR="$3" AGENT_CADENCE_SHARED_TMP="$2" python3 - "$@" <<'PY2'
import os, sys
sys.path.insert(0, os.path.dirname(os.environ["SCRIPT"]))
import check_tmp as c
mode, shared, own, sp, op, where = sys.argv[1:7]
class S:
    f_files, f_blocks, f_bfree, f_bavail, f_frsize = 100, 1000, 900, 900, 4096
    def __init__(self, pct): self.f_ffree = 100 - int(pct)
os.statvfs = lambda p: S(op if p == own else sp)
c.device = lambda p: 2 if p == own and where == "other" else 1
exec(os.environ.get("PRE", ""))
sys.exit(c.main([mode]))
PY2
}
# fill DIR: a leftover two days old, and a fresh one. The shared directory is SH; the session's own is SEAT, under it, or OWN
fill() { aged "$1/tmpaaaa1111" 2; aged "$1/tmpbbbb2222" 0; mkdir -p "$1/tmpaaaa1111/x"; age "$1/tmpaaaa1111"; }
T="$TMP/t12"; SH="$T/shared"; SEAT="$SH/shiftlead-$U/seat"; OWN="$T/own"
mkdir -p "$SEAT" "$OWN"; fill "$SH"; fill "$SEAT"; aged "$SEAT/pytest-of-tester/pytest-1" 2
out=$(run2 --hook "$SH" "$SEAT" 50 50 same)
[ -z "$out" ] && [ -d "$SH/tmpaaaa1111" ] && ok "12 a seat's directory under the shared one, under 80%: nothing said, nothing reaped" || bad "12 '$out'"
out=$(run2 --hook "$SH" "$SEAT" 85 85 same); rc=$?
[ $rc -eq 0 ] && [ "$(grep -c "is past 80%" <<< "$out")" = 1 ] && grep -q "^⚠ $SH is past 80%" <<< "$out" \
  && [ ! -e "$SH/tmpaaaa1111" ] && [ ! -e "$SEAT/tmpaaaa1111" ] && [ ! -e "$SEAT/pytest-of-tester/pytest-1" ] \
  && [ -d "$SH/tmpbbbb2222" ] && [ -d "$SEAT/tmpbbbb2222" ] && grep -q "reaped 3 of your own leftovers unchanged for a day (session folders: 3 days), 8 entries: " <<< "$out" \
  && ok "12b past 80%: one line naming the shared directory, an aged leftover reaped in each, one both walks find counted once, a fresh one kept in each" || bad "12b rc=$rc '$out' $(find "$SH")"

fill "$SH"; fill "$OWN"
out=$(run2 --hook "$SH" "$OWN" 85 10 other)
[ "$(grep -c "past 80%" <<< "$out")" = 1 ] && grep -q "^⚠ $SH is past 80%" <<< "$out" && [ ! -e "$SH/tmpaaaa1111" ] && [ -d "$OWN/tmpaaaa1111" ] \
  && ok "12c two filesystems, the shared one past 80%: its line alone, and only it is reaped" || bad "12c '$out'"
fill "$SH"
out=$(run2 --hook "$SH" "$OWN" 10 85 other)
[ "$(grep -c "past 80%" <<< "$out")" = 1 ] && grep -q "^⚠ $OWN is past 80%" <<< "$out" && [ -d "$SH/tmpaaaa1111" ] && [ ! -e "$OWN/tmpaaaa1111" ] \
  && ok "12d the reverse: the session's own line alone, and only it is reaped" || bad "12d '$out'"
fill "$OWN"
out=$(PRE='os.getuid = lambda u=os.getuid(): u + 1' run2 --hook "$SH" "$OWN" 85 96 other)
[ "$(wc -l <<< "$out")" = 2 ] && [ -d "$SH/tmpaaaa1111" ] && [ -d "$OWN/tmpaaaa1111" ] \
  && ok "12e another user's leftovers stay, in both" || bad "12e '$out'"
out=$(run2 --hook "$SH" "$OWN" 85 96 other)
[ "$(sed -n 1p <<< "$out" | grep -c "^⚠ $SH is past 80%")" = 1 ] && [ "$(sed -n 2p <<< "$out" | grep -c "^✖ $OWN is past 95%")" = 1 ] \
  && grep -q "^  reaped 2 of" <<< "$(sed -n 3p <<< "$out")" && [ "$(wc -l <<< "$out")" = 3 ] && [ ! -e "$SH/tmpaaaa1111" ] && [ ! -e "$OWN/tmpaaaa1111" ] \
  && ok "12f both past 80%: a line each, the shared one first, then one line for what was reaped in both" || bad "12f '$out'"

# one budget for both: a fake clock that only a reap moves. A directory that takes its whole share leaves the other half;
# one that takes nothing leaves it all. Every line of figures is out before the first reap, in both modes
CLOCK='
now = [0.0]; c.time.monotonic = lambda: now[0]
def reap(path, patterns=c.REAP_PATTERNS, budget=0.0, keep=()):
    print(f"REAP {path} {budget:.1f}"); now[0] += budget * TAKES
    return [], 0, []
c.reap = reap
'
half=$(PRE="TAKES = 1$CLOCK" run2 --hook "$SH" "$OWN" 85 85 other); all=$(PRE="TAKES = 0$CLOCK" run2 --hook "$SH" "$OWN" 85 85 other)
[ "$(grep REAP <<< "$half")" = "REAP $OWN 1.0
REAP $SH 1.0" ] && [ "$(grep REAP <<< "$all")" = "REAP $OWN 1.0
REAP $SH 2.0" ] && ok "12g both share one budget of 2 s: neither starves the other, and what one leaves the other gets" || bad "12g '$half' '$all'"
rep=$(PRE="TAKES = 0$CLOCK" run2 --report "$SH" "$OWN" 85 85 other)
[ "$(head -3 <<< "$half" | cut -c1-5 | tr '\n' ,)" = "$(printf '⚠ %s\n⚠ %s\nREAP \n' "$SH" "$OWN" | cut -c1-5 | tr '\n' ,)" ] \
  && [ "$(sed -n 3p <<< "$rep" | cut -c1-4)" = REAP ] && [ "$(head -2 <<< "$rep" | grep -c "is past 80%")" = 2 ] \
  && ok "12h every line of figures is printed before anything is reaped, in both modes" || bad "12h '$half' '$rep'"

# --report: the largest of each directory whose filesystem is past 80%, and a line for each filesystem always
out=$(run2 --report "$SH" "$OWN" 85 85 other)
grep -q "the largest directories in $SH, by entries:" <<< "$out" && grep -q "the largest directories in $OWN, by entries:" <<< "$out" \
  && grep -q "  $SH/shiftlead-$U$" <<< "$out" && grep -q "  $OWN/tmpbbbb2222$" <<< "$out" \
  && grep -q "rm -rf $SH/pytest-of-tester" <<< "$out" && grep -q "rm -rf $OWN/pytest-of-tester" <<< "$out" \
  && ok "12i --report, both past 80%: the largest directories of each, and the cleanups for each" || bad "12i '$out'"
out=$(run2 --report "$SH" "$OWN" 10 85 other); out2=$(run2 --report "$SH" "$SEAT" 85 85 same)
grep -q "^$SH: 10% of its inodes .* — fine" <<< "$out" && ! grep -q "largest directories in $SH" <<< "$out" && grep -q "largest directories in $OWN" <<< "$out" \
  && grep -q "largest directories in $SH," <<< "$out2" && grep -q "largest directories in $SEAT," <<< "$out2" && [ "$(grep -c "of its inodes" <<< "$out2")" = 1 ] \
  && ok "12j --report: a fine one has its line and no walk; two directories on one filesystem have one line and a walk each" || bad "12j '$out' '$out2'"

# the session's own directory can itself be named as mktemp names one, and lie idle under the shared one
aged "$SH/tmp.OwnOwnOwn1/sub" 4; age "$SH/tmp.OwnOwnOwn1"
out=$(run2 --hook "$SH" "$SH/tmp.OwnOwnOwn1" 85 85 same); out2=$(run2 --hook "$SH" "$SH/tmp.OwnOwnOwn1/sub" 85 85 same)
[ -d "$SH/tmp.OwnOwnOwn1/sub" ] && ok "12k the session's own directory, and one that holds it, are never reaped from the shared one" || bad "12k '$out' '$out2'"
run2 --hook "$SH" "$OWN" 85 85 other > /dev/null
[ ! -e "$SH/tmp.OwnOwnOwn1" ] && ok "12l ... and are a leftover like any other to the next session" || bad "12l"

# a leftover that cannot be removed, found by both walks, is told once
aged "$SEAT/pytest-of-tester/pytest-2" 2
out=$(PRE='c.force_rmtree = lambda p: False' run2 --hook "$SH" "$SEAT" 85 85 same)
[ "$(grep -o "pytest-of-tester/pytest-2" <<< "$out" | wc -l)" = 1 ] && grep -q "reaped nothing; could not remove" <<< "$out" \
  && ok "12m one that both walks find and neither can remove is told once" || bad "12m '$out'"

out=$(PRE='c.force_rmtree = lambda p, real=c.force_rmtree, n=[]: n.append(p) or (len(n) > 1 and real(p))' run2 --hook "$SH" "$SEAT" 85 85 same)
[ ! -e "$SEAT/pytest-of-tester/pytest-2" ] && grep -q "  reaped 1 of" <<< "$out" && ! grep -q "could not remove" <<< "$out" \
  && ok "12m2 one the first walk could not remove and the second did is told as reaped alone" || bad "12m2 '$out'"
# the shared directory is a symlink, as macOS's /tmp is: the session's own directory is still known under it
ln -s "$SH" "$T/ln"; aged "$SH/tmp.OwnOwnOwn2/sub" 4; age "$SH/tmp.OwnOwnOwn2"
out=$(run2 --hook "$T/ln" "$SH/tmp.OwnOwnOwn2/sub" 85 85 same)
[ -d "$SH/tmp.OwnOwnOwn2/sub" ] && ok "12k2 ... nor from a shared one that is a symlink" || bad "12k2 '$out'"

# the session's own directory under the shared one, on another filesystem that is fine: still kept; and given through a symlink
aged "$SH/tmp.OwnOwnOwn3/sub" 4; age "$SH/tmp.OwnOwnOwn3"; ln -s "$SH/tmp.OwnOwnOwn3/sub" "$T/own-ln"
out=$(run2 --hook "$SH" "$SH/tmp.OwnOwnOwn3/sub" 85 10 other)
[ -d "$SH/tmp.OwnOwnOwn3/sub" ] && ok "12k3 ... nor when its own filesystem is another one, and fine" || bad "12k3 '$out'"
out=$(run2 --hook "$SH" "$T/own-ln" 85 85 same)
[ -d "$SH/tmp.OwnOwnOwn3/sub" ] && ok "12k4 ... nor when it is given through a symlink" || bad "12k4 '$out'"
# the first walk ran out before one entry, the second found it by another path and failed: told once, as the second left it
out=$(X="$SEAT/pytest-of-tester" L="$T/ln/shiftlead-$U/seat/pytest-of-tester" PRE='
import itertools; n = itertools.count(); X, L = os.environ["X"], os.environ["L"]
c.reap = lambda path, patterns=(), budget=0, keep=(): ([], 0, [L + c.LEFT] if next(n) else [X])' run2 --hook "$SH" "$SEAT" 85 85 same)
[ "$(grep -o "pytest-of-tester" <<< "$out" | wc -l)" = 1 ] && grep -q "$T/ln/.* (left for next time)" <<< "$out" \
  && ok "12m3 one leftover under two paths is told once, as the later walk left it" || bad "12m3 '$out'"
# a hook killed while it reaps has already said its figures
out=$(PRE='c.reap = lambda *a, **k: os._exit(9)' run2 --hook "$SH" "$OWN" 85 85 other)
[ "$(grep -c "is past 80%" <<< "$out")" = 2 ] && ok "12h2 a hook killed in its reap has printed every line of figures" || bad "12h2 '$out'"
# --report's walks share WALK_BUDGET as the reaps do
out=$(PRE="TAKES = 0$CLOCK"'
def largest(path, budget=None):
    print(f"WALK {path} {budget:.1f}"); now[0] += budget
    return [], True
c.largest = largest' run2 --report "$SH" "$OWN" 85 85 other)
[ "$(grep WALK <<< "$out")" = "WALK $SH 5.0
WALK $OWN 5.0" ] && ok "12i2 the walks for the largest directories share one budget of 10 s" || bad "12i2 '$out'"

# which filesystem: the real device(), one directory under two names, and one that is not there
ln -s "$SH" "$T/link"
python3 - "$SH" "$SEAT" "$T/link" "$T/none" <<'PY2' && ok "12n one filesystem is one line named by the shared directory; a second name for it is no second directory; a missing one is apart" || bad "12n"
import os, sys
sys.path.insert(0, os.path.dirname(os.environ["SCRIPT"]))
import check_tmp as c
sh, seat, link, none = sys.argv[1:5]
c.usage = lambda p: {"of": p} if os.path.exists(p) else None
assert c.filesystems(sh, seat) == [([sh, seat], {"of": sh})]
assert c.filesystems(sh, link) == [([sh], {"of": sh})]
assert c.filesystems(sh, none) == [([sh], {"of": sh}), ([none], None)]
assert c.filesystems(none, sh) == [([none], None), ([sh], {"of": sh})]
c.device = lambda p: {sh: 1, seat: 2}[p]
assert c.filesystems(sh, seat) == [([sh], {"of": sh}), ([seat], {"of": seat})]
PY2

# 12o. TD-512: a temp directory inside any login's folder is refused, as one inside ~/.claude is; the homes are asked for only
# when a directory is about to be cleaned, and a tool-homes.json that cannot be read is said then
LG="$T/login"; J="$AGENT_CADENCE_REG_DIR/tool-homes.json"; mkdir -p "$AGENT_CADENCE_REG_DIR" "$LG/tmp" "$LG/.gemini/tmp"
t12o=0
for c in "claude $LG/tmp" "codex $LG/tmp" "grok $LG/tmp" "gemini $LG/.gemini/tmp"; do
  printf '{"format": 1, "written_by": "t", "homes": [{"tool": "%s", "folder": "%s"}]}' "${c%% *}" "$LG" > "$J"
  fill "${c#* }"; out=$(run2 --hook "$SH" "${c#* }" 10 85 other)
  [ -d "${c#* }/tmpaaaa1111" ] && [ "$(wc -l <<< "$out")" = 1 ] || { bad "12o ${c%% *}: '$out'"; t12o=1; }
done
fill "$LG/tmp"; out=$(run2 --hook "$SH" "$LG/tmp" 10 85 other)   # listed for Gemini CLI, whose home is the .gemini in it
[ ! -e "$LG/tmp/tmpaaaa1111" ] || { bad "12o beside .gemini: '$out'"; t12o=1; }
rm "$J"; fill "$LG/tmp"; out=$(CODEX_HOME="$LG" run2 --hook "$SH" "$LG/tmp" 10 85 other); [ -d "$LG/tmp/tmpaaaa1111" ] || { bad "12o variable: '$out'"; t12o=1; }
out=$(PRE="import pathlib, agent_sessions as A; A._grok_running_homes = lambda *_: [pathlib.Path('$LG')]" run2 --hook "$SH" "$LG/tmp" 10 85 other); [ -d "$LG/tmp/tmpaaaa1111" ] || { bad "12o running: '$out'"; t12o=1; }
[ $t12o = 0 ] && ok "12o a temp directory inside a login's folder that the file, a variable or a running Grok Build names is never reaped"
echo '{' > "$J"; out=$(run2 --hook "$SH" "$LG/tmp" 10 85 other)
[ ! -e "$LG/tmp/tmpaaaa1111" ] && grep -q "not every one is known here: $J is not JSON" <<< "$out" \
  && ok "12o' a file that cannot be read: the other folders count, and it is said" || bad "12o' '$out'"
out=$(PRE='c.login_folders = lambda: sys.exit("asked")' run2 --hook "$SH" "$OWN" 10 10 other 2>&1)
[ -z "$out" ] && ok "12o'' nothing to clean: the homes are not asked for" || bad "12o'' '$out'"
rm "$J"

# 13. no case above read the live /tmp; and the guard does stop one that would
[ ! -s "$LIVE_LOG" ] && ok "13 no case read or reaped the live /tmp" || bad "13 $(cat "$LIVE_LOG")"
d=$(cd "$DC/files/scripts" && env -u AGENT_CADENCE_SHARED_TMP python3 -c 'import check_tmp; print(check_tmp.shared_dir())')
env -u AGENT_CADENCE_SHARED_TMP CLAUDE_CODE_TMPDIR="$OWN" python3 "$SCRIPT" --hook > /dev/null 2>&1; rc=$?
[ "$d" = /tmp ] && [ $rc -ne 0 ] && grep -q "^os.statvfs" "$LIVE_LOG" && ok "13b with no seam the shared directory is /tmp, and the guard refuses it" || bad "13b '$d' rc=$rc"

echo; echo "$PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
