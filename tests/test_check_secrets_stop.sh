#!/usr/bin/env bash
# check_secrets.py when something hangs or it is told to stop (TD-378, cadence.md §7.20): it ends what it started, from
# the hook at 10 seconds, by hand never. The four cases run side by side. tests/test_check_secrets.sh's head says how the
# stand-in scanner works. Offline.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
. "$DC/tests/fixtures/secrets_repo.sh"

# --- 14) what hangs is ended: the scanner at 10 seconds with its child, a git, and an interrupted run; by hand there is no limit
gone() { local p; for p in $(cat "$1"); do kill -0 "$p" 2>/dev/null && return 1; done; return 0; }
hangs() {   # <n>: a repo and a log of its own, so that these run side by side
    local h="$TMP/h$1"; mkrepo "$h"; branch "$h" h; add "$h" "PLANTED-h$1"; mkdir -p "$TMP/log$1"; echo hang > "$TMP/log$1/mode"
}
for x in 1 2 3 4; do hangs "$x"; done
mkdir "$TMP/hgit"; real=$(command -v git)
printf '#!/usr/bin/env bash\n[ "$1" = rev-list ] && exec sleep 300\nexec %q "$@"\n' "$(readlink -f "$real")" > "$TMP/hgit/git"; chmod +x "$TMP/hgit/git"
# the hook itself with git's line for a new ref: `git push` would put its own directory before ours on PATH
from_hook() { (cd "$1" && scripts/git-hooks/pre-push origin url <<< "refs/heads/h $("$real" rev-parse h) refs/heads/h 0000000000000000000000000000000000000000"); }
timed() { local s=$SECONDS; "$@"; echo "$? $((SECONDS - s))"; }
( BL_LOG="$TMP/log1" timed git -C "$TMP/h1" push -q origin h > "$TMP/t1" 2> "$TMP/e1" ) & a=$!
( BL_LOG="$TMP/log2" PATH="$TMP/hgit:$PATH" timed from_hook "$TMP/h2" > "$TMP/t2" 2> "$TMP/e2" ) & b=$!
( cd "$TMP/h3" && BL_LOG="$TMP/log3" exec "$CS" > "$TMP/e3" 2>&1 ) & hand=$!
( cd "$TMP/h4" && BL_LOG="$TMP/log4" exec "$CS" > "$TMP/e4" 2>&1 ) & intr=$!
bg="$a $b $hand $intr"
for _ in $(seq 150); do [ -s "$TMP/log4/pids" ] && break; sleep 0.2; done
kill -TERM "$intr"; wait "$intr"; r=$?; sleep 0.3
[ $r = 143 ] && [ -s "$TMP/log4/pids" ] && gone "$TMP/log4/pids" && ok "14 told to stop, it ends the scanner and its child" || bad "14 rc=$r $(cat "$TMP/log4/pids" "$TMP/e4")"
wait "$a"; wait "$b"
read -r r s < "$TMP/t1"; [ "$r" = 0 ] && [ "$s" -ge 9 ] && [ "$s" -le 20 ] && grep -qF "not scanned for secrets: the time ran out (10 seconds)" "$TMP/e1" && gone "$TMP/log1/pids" \
  && ok "14b a scanner that hangs is ended at 10 seconds, none of it left" || bad "14b $r $s $(cat "$TMP/e1")"
read -r r s < "$TMP/t2"; [ "$r" = 0 ] && [ "$s" -le 20 ] && grep -qF "the time ran out (10 seconds) in git rev-list" "$TMP/e2" && ok "14c a git that hangs is ended by the same 10 seconds" || bad "14c $r $s $(cat "$TMP/e2")"
kill -0 "$hand" 2>/dev/null && [ ! -s "$TMP/e3" ] && ok "14d a run by hand goes on past 10 seconds" || bad "14d $(cat "$TMP/e3")"
kill -QUIT "$hand" 2>/dev/null; wait "$hand"; sleep 0.3
gone "$TMP/log3/pids" && ok "14e ... and leaves nothing when it is interrupted" || bad "14e"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
