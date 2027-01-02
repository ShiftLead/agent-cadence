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
MINE=$(grep -o '`mine=\$(git [^`]*`' <<< "$para" | tr -d '`')
THEIRS=$(grep -o '`git [^`]*show [^`]*git patch-id[^`]*`' <<< "$para" | tr -d '`')
LIST=$(grep -o '`git [^`]*rev-list [^`]*`' <<< "$para" | tr -d '`')
UNDONE=$(grep -o '`git [^`]*diff --quiet [^`]*`' <<< "$para" | tr -d '`')
FIRST=$(grep -F '((${#files[@]})) &&' "$PROC")
[ -n "$MINE" ] && [ -n "$THEIRS" ] && [ "$(wc -l <<< "$MINE$THEIRS")" -eq 1 ] \
  && ok "the paragraph holds one command for the branch and one for a commit on main" || bad "commands: '$MINE' / '$THEIRS'"
grep -qF '**An empty patch-id matches nothing' <<< "$para" && grep -qF 'where `mine` is empty the branch stays "not landed"' <<< "$para" \
  && grep -qF 'a `c` that gives an empty one is passed over' <<< "$para" \
  && ok "the paragraph says that an empty patch-id matches nothing, the branch's or a commit's" || bad "no word on an empty patch-id"

# main squashes `landed`, with a file of its own in the same commit, and then edits its file again; `never` changes a file that main changes otherwise
git config --global user.name t; git config --global user.email t@example.invalid
R="$TMP/r"; git init -q -b main "$R"; cd "$R" || exit 1
printf '1\n2\n3\n' > "a b.txt"; cp "a b.txt" n.txt; git add .; git commit -qm base
git checkout -q -b landed; echo mine >> "a b.txt"; git commit -qam landed
git checkout -q -b never main; echo unlanded >> n.txt; git commit -qam never
git checkout -q main; git merge -q --squash landed >/dev/null; echo x > extra.txt; git add extra.txt; git commit -qm "landed (#1)"; squash=$(git rev-parse HEAD)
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

# the script's own reading of the same two branches (files/docs/parity-pairs.md)
got=$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import check_cadence as C
print(C.landed_since_edited(".", "landed"), C.landed_since_edited(".", "never"))' "$DC/files/scripts" 2>&1)
[ "$got" = "yes False" ] && ok "check_cadence.py answers the same for both" || bad "check_cadence.py: $got"

# a file named `:foo` (TD-559), which git reads as a pattern for `foo` unless it is told not to
git checkout -q -b colon "$(git merge-base origin/main landed)"; echo mine > :foo; git add -A; git commit -qm colon
base=$(git merge-base origin/main colon); branch=colon
mapfile -d '' -t files < <(git diff --name-only -z "$base" "$branch")
[ "${files[*]}" = ":foo" ] && [ -n "$FIRST" ] && [ "$(wc -l <<< "$FIRST")" -eq 1 ] && ! eval "$FIRST" \
  && ok "a branch that changes only :foo and has not landed: the first question says so" || bad "unlanded :foo: '$FIRST'"
git checkout -q main; git merge -q --squash colon >/dev/null; git commit -qm "colon (#2)"; squash=$(git rev-parse HEAD); git update-ref refs/remotes/origin/main main
eval "$FIRST" && ok "and once it has landed: landed" || bad "landed :foo"
echo later >> :foo; git commit -qam "main edits :foo again"; git update-ref refs/remotes/origin/main main
branch=colon; files=(:foo)
listed=$(eval "$LIST"); eval "$UNDONE"; undone=$?
ask colon "$squash"
[[ "$mine" =~ ^[0-9a-f]{40,}$ ]] && [ "$mine" = "$theirs" ] && grep -qx "$squash" <<< "$listed" && [ "$undone" -eq 1 ] \
  && ok "and once main has edited it since: its squash is listed, with its patch-id, and is not undone" || bad "since edited :foo: '$mine' / '$theirs' / '$listed' / $undone"

echo "== $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
