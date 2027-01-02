#!/usr/bin/env bash
# TD-554: the stranded-work procedure's check by hand of a branch that reads "not landed", its two
# patch-id commands taken from the procedure as written and run under a git that always colours.
# Coloured text gives `git patch-id` no patch, and two empty answers compared equal: work that never
# landed read as landed. (check_cadence.py's own reading is tests/test_reap_worktrees.sh, 25c.)
# Offline: HOME, XDG_CONFIG_HOME and git config are temp.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROC="$DC/files/docs/procedures/stranded-work.md"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" GIT_CONFIG_GLOBAL="$TMP/gitconfig" GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

para=$(grep -F '**When it says "not landed"' "$PROC")
MINE=$(grep -o '`mine=\$(git diff [^`]*`' <<< "$para" | tr -d '`')
THEIRS=$(grep -o '`git show [^`]*git patch-id[^`]*`' <<< "$para" | tr -d '`')
[ -n "$MINE" ] && [ -n "$THEIRS" ] && [ "$(wc -l <<< "$MINE$THEIRS")" -eq 1 ] \
  && ok "the paragraph holds one command for the branch and one for a commit on main" || bad "commands: '$MINE' / '$THEIRS'"
grep -qF '**An empty patch-id matches nothing' <<< "$para" \
  && ok "the paragraph says that an empty patch-id matches nothing" || bad "no word on an empty patch-id"

# main squashes `landed` and then edits its file again; `never` changes a file that main changes otherwise
git config --global user.name t; git config --global user.email t@example.invalid
R="$TMP/r"; git init -q -b main "$R"; cd "$R" || exit 1
printf '1\n2\n3\n' > "a b.txt"; cp "a b.txt" n.txt; git add .; git commit -qm base
git checkout -q -b landed; echo mine >> "a b.txt"; git commit -qam landed
git checkout -q -b never main; echo unlanded >> n.txt; git commit -qam never
git checkout -q main; git merge -q --squash landed >/dev/null; git commit -qm "landed (#1)"; squash=$(git rev-parse HEAD)
sed -i 's/^1$/one/' "a b.txt"; git commit -qam "main edits it again"
sed -i 's/^1$/one/' n.txt; git commit -qam "main edits the other"; other=$(git rev-parse HEAD)
git update-ref refs/remotes/origin/main main
git config --global color.ui always; git config --global color.diff always
[[ "$(git diff HEAD~1 HEAD)" == *$'\e['* ]] && ok "the fixture's git colours a diff into a pipe" || bad "the fixture does not colour"

# ask <branch> <commit>: the two answers, the commands run as the procedure writes them
ask() {
  branch=$1 c=$2; base=$(git merge-base origin/main "$branch")
  mapfile -d '' -t files < <(git diff --name-only -z "$base" "$branch")
  mine=""; eval "$MINE"; theirs=$(eval "$THEIRS")
}
ask landed "$squash"
[[ "$mine" =~ ^[0-9a-f]{40,}$ ]] && [ "$mine" = "$theirs" ] \
  && ok "colours forced on: a branch that landed gives its squash's patch-id" || bad "landed: '$mine' / '$theirs'"
ask never "$other"
[[ "$mine" =~ ^[0-9a-f]{40,}$ && "$theirs" =~ ^[0-9a-f]{40,}$ ]] && [ "$mine" != "$theirs" ] \
  && ok "colours forced on: a branch that never landed gives a patch-id, and no commit's" || bad "never: '$mine' / '$theirs'"

echo "== $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
