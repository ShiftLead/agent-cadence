#!/usr/bin/env bash
# A test run from a git hook, or by `git rebase -x`, gets that repo's GIT_DIR, and git then uses that repo
# whatever directory the test is in: its fixture commits and its user.name land there, and it still passes
# (TD-409). So run_tests.sh clears git's own list of such variables (`git rev-parse --local-env-vars`), and so
# does each suite, as its first command, since one is also run by itself. Every suite and not only one that
# makes a repo: many make theirs through a helper or a script, which no search of the text would see.
# Offline; its repos are in a temp dir.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="${RUN_TESTS_UNDER_TEST:-$DC/run_tests.sh}"   # another copy: how a case is seen to fail without its fix
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1; mkdir -p "$HOME"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

# uncleared FILE…: each whose first command, `set -…` aside, is not the clearing line
CLEAR='unset $(git rev-parse --local-env-vars)'
uncleared() {
    local f first
    for f in "$@"; do
        first=$(grep -vE '^[[:space:]]*(#|$)|^set -[a-z]+$' "$f" | head -1)
        [ "${first%%  #*}" = "$CLEAR" ] || echo "${f##*/}"
    done
}

# every script below tests/ but the fixtures, which a suite sources or runs
mapfile -t suites < <(find "$DC/tests" -name '*.sh' -not -path '*/fixtures/*' -not -path '*/ledgerboard/*' | sort)
out=$(uncleared "${suites[@]}" | paste -sd' ' -)
[ "${#suites[@]}" -gt 100 ] && [ -z "$out" ] && ok "1 every suite's first command clears a git hook's variables" \
    || bad "1 put this line first, after \`set -u\`: $CLEAR — it is not first in (of ${#suites[@]} suites): $out"

# the search: the line missing, in a comment, late, or shortened is found; with or without `set -u` it passes
S="$TMP/search"; mkdir -p "$S"
printf 'set -u\ngit init x\n' > "$S/none.sh"
printf '# %s\ngit init x\n' "$CLEAR" > "$S/comment.sh"
printf 'set -u\ngit init x\n%s\n' "$CLEAR" > "$S/late.sh"
printf 'set -u\nunset GIT_DIR\ngit init x\n' > "$S/short.sh"
printf '#!/usr/bin/env bash\n# why\n\nset -u\n%s  # why\ngit init x\n' "$CLEAR" > "$S/ok1.sh"
printf '%s\n. x\n' "$CLEAR" > "$S/ok2.sh"
out=$(uncleared "$S"/*.sh | paste -sd' ' -)
[ "$out" = "comment.sh late.sh none.sh short.sh" ] && ok "2 a suite without the line, or with it late, is found" || bad "2 found: $out"

# the harm itself: a suite that makes a repo and commits, run with a hook's variables, which name the caller's repo
C="$TMP/caller"
git init -q -b main "$C"
git -C "$C" config user.name caller; git -C "$C" config user.email caller@example.invalid
git -C "$C" commit -q --allow-empty -m first
state() { git -C "$C" log --all --format='%H %an %s'; cat "$C/.git/config"; git -C "$C" ls-files -s; }
hooked() { GIT_DIR="$C/.git" GIT_INDEX_FILE="$C/.git/index" "$@"; }   # what `git commit` gives its hooks
suite() {   # suite DIR [LINE]: one that begins with LINE
    mkdir -p "$TMP/$1"
    printf '%s\n' "${2:-}" 'T=$(mktemp -d); cd "$T" || exit 1; git init -q .' \
        'git config user.name fixture; git config user.email f@example.invalid; echo x > f; git add f; git commit -qm fixture' \
        'cd /; rm -rf "$T"; echo "1 passed, 0 failed"' > "$TMP/$1/s.sh"
}
before=$(state)
suite clears "$CLEAR"; suite plain
out=$(hooked bash "$TMP/clears/s.sh" 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$(state)" = "$before" ] && ok "3 a suite with the line, run by itself, leaves the caller's repo as it was" || bad "3 rc=$rc $out: $(state)"
out=$(hooked bash "$RUN" "$TMP/plain" 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$(state)" = "$before" ] && ok "4 run_tests.sh clears them for a suite without it" || bad "4 rc=$rc $out: $(state)"
# and all of git's list, not only the two that a commit's hook gets
mkdir -p "$TMP/all"
printf '%s\n' 'n=0; for v in $(git rev-parse --local-env-vars); do [ -z "${!v+x}" ] || { echo "FAIL: $v is set"; n=$((n+1)); }; done' \
    'echo "1 passed, $n failed"' > "$TMP/all/s.sh"
out=$(for v in $(git rev-parse --local-env-vars); do export "$v=x"; done; bash "$RUN" "$TMP/all" 2>&1); rc=$?
[ "$rc" = 0 ] && ok "4a and every other variable that git lists" || bad "4a rc=$rc $out"
# last, since it writes there: without either the same suite does the harm, so 3 and 4 can fail
out=$(hooked bash "$TMP/plain/s.sh" 2>&1); rc=$?
[ "$rc" = 0 ] && [ "$(git -C "$C" log -1 --format='%an %s')" = "fixture fixture" ] \
    && ok "5 without the line the same suite commits to the caller's repo, and passes" || bad "5 rc=$rc $out: $(state)"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
