#!/usr/bin/env bash
# check_base.py (TD-061): what a resumed session is told about its own base at SessionStart.
# Offline: a clone with a bare origin; "landing" is a squash commit pushed to origin/main,
# as GitHub's squash merge leaves it. Dates are relative (touch -d), never calendar (TD-24).
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$DC/files/scripts/check_base.py"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
unset CLAUDE_PROJECT_DIR
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

R="$TMP/repo"
git init -q --bare -b main "$R.git"; git clone -q "$R.git" "$R" 2>/dev/null
g() { git -C "$R" "$@"; }
g config user.email t@t; g config user.name t; g checkout -q -b main 2>/dev/null
printf 'a\nb\nc\n' > "$R/f.txt"; echo x > "$R/other.txt"
g add -A; g commit -qm base; g push -q -u origin main; g fetch -q origin
run() { ( cd "$R" && python3 "$SCRIPT" "$@" 2>&1 ); }
# land <branch>: squash it onto origin/main from a scratch worktree, as a merged PR would
land() {
    local w="$TMP/land-$1"
    g worktree add -q --detach "$w" origin/main
    git -C "$w" merge -q --squash "$1" >/dev/null && git -C "$w" commit -qm "$1 (#1)" && git -C "$w" push -q origin HEAD:main
    g worktree remove --force "$w"; g fetch -q origin
}
main_commit() {  # $1 file, $2 content, $3 message — a commit straight onto origin/main
    local w="$TMP/main-$RANDOM"
    g worktree add -q --detach "$w" origin/main
    printf '%b' "$2" > "$w/$1"; git -C "$w" add -A; git -C "$w" commit -qm "$3"; git -C "$w" push -q origin HEAD:main
    g worktree remove --force "$w"; g fetch -q origin
}

# --- 1) on main, and on a fresh unlanded current branch: silent as a hook
[ -z "$(run --hook)" ] && ok "on the default branch: silent" || bad "on main: $(run --hook)"
g checkout -q -b topic1; echo t1 > "$R/t1.txt"; g add -A; g commit -qm t1
[ -z "$(run --hook)" ] && ok "a current, unlanded branch: silent" || bad "unlanded: $(run --hook)"
run | grep -q "base: nothing to report" && ok "by hand, nothing to say is said once" || bad "by hand: $(run)"
g checkout -q --detach; [ -z "$(run --hook)" ] && ok "detached HEAD: silent" || bad "detached: $(run --hook)"
g checkout -q topic1

# --- 2) the branch landed (squash on main): named, and `git log origin/main..` would still say pending
land topic1
out=$(run --hook)
grep -q "this branch (topic1) has LANDED on origin/main (its files match, by content)" <<< "$out" && grep -q "gh pr list --head topic1 --state merged" <<< "$out" \
  && [ -n "$(g log --oneline origin/main..topic1)" ] \
  && ok "a squash-landed branch is named as landed (where log origin/main.. still lists it)" || bad "landed: $out"

# --- 3) landed, then main edited its file again: TD-059's landed-since-edited
g checkout -q -b topic2 origin/main; printf 'a\nB2\nc\n' > "$R/f.txt"; g commit -qam t2
land topic2
main_commit f.txt 'a\nB2-later\nc\n' "main edits f again"
out=$(run --hook)
grep -q "this branch (topic2) has LANDED on origin/main (main has edited its files since)" <<< "$out" \
  && ok "landed, then edited on main: still landed (TD-059)" || bad "since-edited: $out"

# --- 4) landed, then reverted on main
g checkout -q -b topic3 origin/main; echo t3 > "$R/t3.txt"; g add -A; g commit -qm t3
land topic3
w="$TMP/rev"; g worktree add -q --detach "$w" origin/main; git -C "$w" rm -q t3.txt; git -C "$w" commit -qm "revert t3"; git -C "$w" push -q origin HEAD:main
g worktree remove --force "$w"; g fetch -q origin
out=$(run --hook)
grep -q "landed on origin/main and main has since REVERTED it" <<< "$out" && ok "landed then reverted: said so" || bad "reverted: $out"

# --- 5) unlanded and would conflict with main now
g checkout -q -b topic4 origin/main; printf 'a\nMINE\nc\n' > "$R/f.txt"; g commit -qam t4
main_commit f.txt 'a\nTHEIRS\nc\n' "main edits the same line"
out=$(run --hook)
if git merge-tree -h 2>&1 | grep -q -- '--write-tree'; then
  grep -q "merging topic4 into origin/main now would CONFLICT (f.txt)" <<< "$out" && ok "a conflict with main now is named, with the file" || bad "conflict: $out"
else
  echo "SKIP: git $(git --version) has no merge-tree --write-tree"
fi

# --- 6) main far past the fork point; and a stale fetch said only beside a real fact
g checkout -q -b topic5 origin/main; echo t5 > "$R/t5.txt"; g add -A; g commit -qm t5
for i in $(seq 1 20); do main_commit "m$i.txt" "$i" "main $i"; done
out=$(run --hook)
grep -q "origin/main is 2[0-9] commits past this branch's fork point" <<< "$out" && ! grep -q "last fetched" <<< "$out" \
  && ok "20+ commits on main past the fork point: said; a fresh fetch is not" || bad "behind: $out"
touch -d "3 days ago" "$R/.git/FETCH_HEAD"
out=$(run --hook)
grep -q "origin was last fetched 3.0 days ago" <<< "$out" && ok "a stale fetch is said beside a real fact" || bad "stale beside: $out"
g checkout -q -b topic6 origin/main; echo t6 > "$R/t6.txt"; g add -A; g commit -qm t6
touch -d "3 days ago" "$R/.git/FETCH_HEAD"
[ -z "$(run --hook)" ] && ok "a stale fetch alone is not worth a session's attention: silent" || bad "stale alone: $(run --hook)"

# --- 7) from a linked worktree: its own FETCH_HEAD counts too, and CLAUDE_PROJECT_DIR is honoured
g worktree add -q "$TMP/wt" topic1
git -C "$TMP/wt" fetch -q origin
touch -d "3 days ago" "$R/.git/FETCH_HEAD"
out=$( cd "$TMP" && CLAUDE_PROJECT_DIR="$TMP/wt" python3 "$SCRIPT" --hook 2>&1 )
grep -q "this branch (topic1) has LANDED" <<< "$out" && ! grep -q "last fetched" <<< "$out" \
  && ok "linked worktree via CLAUDE_PROJECT_DIR: landed named; the worktree's fresh fetch counts" || bad "worktree: $out"

# --- 8) a file git takes for text that is not UTF-8 (TD-552): the same line as for a UTF-8 one. Main's later edit is
# far from the branch's, so the line comes from the patch-ids: the branch's own, and those of main's commits.
ten() { printf '1 %b\n2\n3\n4\n5\n6\n7\n8\n9\n10 %b\n' "$1" "$2"; }   # $1 and $2: the first and last lines' ends
said() {  # $1 a topic name, $2 the byte or bytes of an accented letter: what the hook says of the branch, its name taken out
    main_commit "$1.txt" "$(ten old old)\n" "main adds $1.txt"
    g checkout -q -b "$1" origin/main; ten "caf$2" old > "$R/$1.txt"; g commit -qam "$1"
    land "$1"
    main_commit "$1.txt" "$(ten "caf$2" "th$2")\n" "main edits $1.txt again"
    run --hook | sed "s/$1/TOPIC/g"
}
utf8=$(said enc-utf8 '\303\251'); latin1=$(said enc-latin1 '\351')
iconv -f UTF-8 -t UTF-8 "$R/enc-latin1.txt" >/dev/null 2>&1 && bad "the latin-1 file is UTF-8: the case tests nothing"
grep -q "this branch (TOPIC) has LANDED on origin/main (main has edited its files since)" <<< "$utf8" && [ "$latin1" = "$utf8" ] \
  && ok "a branch that changes a latin-1 file: the same line as for a UTF-8 file, and no traceback (TD-552)" || bad "latin-1: $latin1 / utf-8: $utf8"
# The reading of many commits alone: the branch's own diff is read by another call, which would fail first.
chk=$( cd "$R" && python3 - "$DC/files/scripts" 2>&1 <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import check_cadence as C
for b in ("enc-utf8", "enc-latin1"):
    base = C.git(["merge-base", "origin/main", b]).strip()
    ids = C._main_patch_ids(".", base, "origin/main", [f"{b}.txt"])
    assert ids is not None and len(ids) == 2, f"{b}: {ids}"   # the squash, and main's later edit
    assert C._patch_id(".", ["diff", base, b]) in ids, f"{b}: the branch's patch is not among main's"
# a git that fails is None, which asks commit by commit, and never an empty answer, which reads as "not landed"
assert C._main_patch_ids(".", base, "origin/main", ["enc-latin1.txt"], ["0" * 40]) is None, "a failed reading reads as no patch"
assert C._patch_id_lines("./no-such-folder", ["diff", base, b]) is None, "a git that cannot start is not None"
print("ok")
PY
)
[ "$chk" = ok ] && ok "the patch-ids of main's commits are read over a latin-1 file as over a UTF-8 one, and a git that fails is no answer (TD-552)" || bad "many commits: $chk"

# --- 9) a file whose NAME is not UTF-8 (TD-553): the same lines as for a plain name. The file system must take such a name.
odd=$(printf 'caf\351')
if ( : > "$TMP/$odd" ) 2>/dev/null && [ -e "$TMP/$odd" ]; then
  named() {  # $1 a topic name, $2 the file's name: what the hook says once landed, and once main has edited the file since
      main_commit "$2" "$(ten old old)\n" "main adds a file for $1"
      g checkout -q -b "$1" origin/main; ten mine old > "$R/$2"; g commit -qam "$1"
      land "$1"; run --hook
      main_commit "$2" "$(ten mine theirs)\n" "main edits the file of $1 again"; run --hook
  }
  plain=$(named name-plain cafe.txt | sed 's/name-plain/TOPIC/g'); latin1=$(named name-latin1 "$odd.txt" | sed 's/name-latin1/TOPIC/g')
  grep -q "this branch (TOPIC) has LANDED on origin/main (its files match, by content)" <<< "$plain" \
    && grep -q "this branch (TOPIC) has LANDED on origin/main (main has edited its files since)" <<< "$plain" && [ "$latin1" = "$plain" ] \
    && ok "a branch that changes a file whose name is not UTF-8, landed and then edited on main: the same lines as for a plain name (TD-553)" \
    || bad "odd name: $latin1 / plain: $plain"
  # Main's listing alone: the branch's own listing would fail first.
  chk=$( cd "$R" && python3 - "$DC/files/scripts" "$odd.txt" 2>&1 <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import check_cadence as C
base = C.git(["merge-base", "origin/main", "name-latin1"]).strip()
ids = C._main_patch_ids(".", base, "origin/main", [sys.argv[2]])
assert ids is not None and len(ids) == 2, ids   # the squash, and main's later edit
try:
    C.git(["show", "enc-latin1:enc-latin1.txt"])
except UnicodeDecodeError:
    print("ok")   # a file's text is still read strictly
PY
)
  [ "$chk" = ok ] && ok "main's commits are listed by such a name, and a file's text is still read strictly (TD-553)" || bad "main's listing: $chk"
  if git merge-tree -h 2>&1 | grep -q -- '--write-tree'; then
    g checkout -q -b name-clash origin/main; ten MINE old > "$R/$odd.txt"; g commit -qam clash
    main_commit "$odd.txt" "$(ten THEIRS old)\n" "main edits the same line of it"
    g config core.quotePath false; out=$(run --hook); g config --unset core.quotePath
    grep -qF "merging name-clash into origin/main now would CONFLICT (caf?.txt)" <<< "$out" && ! grep -q Traceback <<< "$out" \
      && ok "a conflict in such a file is named under core.quotePath = false (TD-553)" || bad "odd conflict: $out"
  else
    echo "SKIP: git $(git --version) has no merge-tree --write-tree"
  fi
else
  echo "SKIP: this file system takes no file name that is not UTF-8"
fi

# --- 10) the branch's own NAME is not UTF-8 (TD-555): the same lines as for a plain name, the byte shown as a ?.
if g update-ref "refs/heads/$odd" HEAD 2>/dev/null; then
  g update-ref -d "refs/heads/$odd"
  onbranch() {  # $1 the branch's name: what the hook says once it has landed, and once main has edited its file since
      main_commit own.txt "$(ten old old)\n" "main sets own.txt"
      g checkout -q -b "$1" origin/main; ten mine old > "$R/own.txt"; g commit -qam "own"
      land "$1"; PYTHONIOENCODING=utf-8:strict run --hook
      main_commit own.txt "$(ten mine theirs)\n" "main edits own.txt again"; PYTHONIOENCODING=utf-8:strict run --hook
  }
  plain=$(onbranch plain-own | sed "s/plain-own/TOPIC/g"); latin1=$(onbranch "$odd" | sed "s/'caf?'/TOPIC/g; s/caf?/TOPIC/g")
  grep -q "this branch (TOPIC) has LANDED on origin/main (its files match, by content)" <<< "$plain" \
    && grep -q "this branch (TOPIC) has LANDED on origin/main (main has edited its files since)" <<< "$plain" && [ "$latin1" = "$plain" ] \
    && ok "a branch whose own name is not UTF-8, landed and then edited on main: the same lines as for a plain name (TD-555)" \
    || bad "odd branch: $latin1 / plain: $plain"
  g worktree add -q "$TMP/odd-wt" -b "wt-$odd" origin/main
  chk=$( cd "$R" && python3 - "$DC/files/scripts" "$odd" "$TMP" 2>&1 <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import check_cadence as C
odd, tmp = sys.argv[2:]
got = C.worktrees(".")
assert got.get(f"wt-{odd}") == f"{tmp}/odd-wt", ascii(got)
C.git(["symbolic-ref", "refs/remotes/origin/HEAD", f"refs/remotes/origin/{odd}"])
C.git(["update-ref", f"refs/remotes/origin/{odd}", "origin/main"])
assert C.default_branch(".") == odd, ascii(C.default_branch("."))
C.git(["symbolic-ref", "-d", "refs/remotes/origin/HEAD"])
C.git(["config", "init.defaultBranch", odd])
assert C.default_branch(".") == odd, ascii(C.default_branch("."))
url = C.git(["remote", "get-url", "origin"]).strip()
C.git(["remote", "set-url", "origin", f"{tmp}/{odd}.git"])   # an origin on this machine is a path
assert C.git(["remote", "get-url", "origin"]) == f"{tmp}/{odd}.git\n"
C.git(["remote", "set-url", "origin", url])
print("ok")
PY
)
  [ "$chk" = ok ] && ok "a worktree on such a branch is listed, and a default branch or a local origin may have such a name (TD-555)" || bad "odd branch, listed: $chk"
else
  echo "SKIP: this file system takes no branch name that is not UTF-8"
fi

# --- 11) a file whose name holds a carriage return (TD-556): work that has not landed is never called landed.
cr=$(printf 'a\rb.txt')
if ( : > "$TMP/$cr" ) 2>/dev/null && [ -e "$TMP/$cr" ]; then
  main_commit "$cr" "$(ten old old)\n" "main adds a file for name-cr"
  g checkout -q -b name-cr origin/main; ten mine old > "$R/$cr"; g commit -qam name-cr
  [ "$(g diff --name-only -z origin/main name-cr | tr '\0' '\n')" = "$cr" ] || bad "name-cr does not change that file alone: the case tests nothing"
  out=$(run --hook); [ -z "$out" ] && ok "a branch that changes only such a file and has not landed: silent (TD-556)" || bad "unlanded, a carriage return: $out"
  land name-cr; out=$(run --hook)
  grep -q "this branch (name-cr) has LANDED on origin/main (its files match, by content)" <<< "$out" \
    && ok "and once it has landed: said (TD-556)" || bad "landed, a carriage return: $out"
  main_commit "$cr" "$(ten mine theirs)\n" "main edits it again"; out=$(run --hook)
  grep -q "this branch (name-cr) has LANDED on origin/main (main has edited its files since)" <<< "$out" \
    && ok "and once main has edited it since: said (TD-556)" || bad "edited since, a carriage return: $out"
  git clone -q "$R.git" "$TMP/$cr.d"; git -C "$TMP/$cr.d" checkout -q -b in-cr origin/main~1
  out=$( cd "$TMP/$cr.d" && git config user.email t@t && git config user.name t && ten mine theirs > "$cr" && git commit -qam in-cr && python3 "$SCRIPT" --hook 2>&1 )
  grep -q "this branch (in-cr) has LANDED on origin/main" <<< "$out" && ok "a repository in a folder with such a name is judged as any other (TD-556)" || bad "a folder with a carriage return: $out"
  g worktree add -q "$TMP/$cr.wt" -b wt-cr origin/main
  chk=$( cd "$R" && python3 - "$DC/files/scripts" "$TMP/$cr.wt" 2>&1 <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import check_cadence as C
got = C.worktrees(".").get("wt-cr")
assert got == sys.argv[2], ascii(got)
# a command that fails says its last line, whatever bytes are in it
for cmd, want in (("echo first >&2; printf 'caf\\351 broke\\n' >&2; exit 1", "caf\ufffd broke"), ("echo on stdout; exit 1", "on stdout"), ("exit 1", "sh failed")):
    try:
        C.run(["sh", "-c", cmd])
    except C.GhError as e:
        assert str(e) == want, ascii(str(e))
    else:
        raise AssertionError(f"{cmd}: no error")
print("ok")
PY
)
  [ "$chk" = ok ] && ok "a worktree in such a folder is listed by its whole path, and a command that fails says why (TD-556)" || bad "worktree or failure: $chk"
  # A file's text is read as open() reads it, so that it compares equal to the same file read from the disk.
  printf 'one\r\ntwo\r\n' > "$R/crlf.txt"; g add crlf.txt; g commit -qm crlf
  chk=$( cd "$R" && python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import check_cadence as C; print(ascii(C.git(["show", "HEAD:crlf.txt"])))' "$DC/files/scripts" 2>&1 )
  [ "$chk" = "'one\\ntwo\\n'" ] && ok "a file's text still has its newlines read as open() reads them (TD-556)" || bad "crlf text: $chk"
else
  echo "SKIP: this file system takes no file name with a carriage return"
fi

# --- 12) a file whose name git reads as a pattern (TD-559): `:foo` means `foo`, which is not there and so never differs.
if ( : > "$TMP/:foo" ) 2>/dev/null && [ -e "$TMP/:foo" ]; then
  main_commit ":foo" "$(ten old old)\n" "main adds a file for name-colon"
  g checkout -q -b name-colon origin/main; ten mine old > "$R/:foo"; g commit -qam name-colon
  [ "$(g diff --name-only origin/main name-colon)" = ":foo" ] || bad "name-colon does not change that file alone: the case tests nothing"
  out=$(run --hook); [ -z "$out" ] && ok "a branch that changes only :foo and has not landed: silent (TD-559)" || bad "unlanded, a colon: $out"
  land name-colon; out=$(run --hook)
  grep -q "this branch (name-colon) has LANDED on origin/main (its files match, by content)" <<< "$out" \
    && ok "and once it has landed: said (TD-559)" || bad "landed, a colon: $out"
  main_commit ":foo" "$(ten mine theirs)\n" "main edits it again"; out=$(run --hook)
  grep -q "this branch (name-colon) has LANDED on origin/main (main has edited its files since)" <<< "$out" \
    && ok "and once main has edited it since: said (TD-559)" || bad "edited since, a colon: $out"
  # the two other ways landed_since_edited() asks: of a known squash, and commit by commit
  chk=$( cd "$R" && python3 - "$DC/files/scripts" 2>&1 <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import check_cadence as C
edited, squash = C.git(["log", "--first-parent", "-2", "--format=%H", "origin/main"]).split()
print(C.landed_since_edited(".", "name-colon", squash), C.landed_since_edited(".", "name-colon", edited), end=" ")
C._main_patch_ids = lambda *a: None
print(C.landed_since_edited(".", "name-colon"), end=" ")
base = C.git(["merge-base", "origin/main", "name-colon"]).strip()
back = C.git(["commit-tree", f"{base}^{{tree}}", "-p", "origin/main", "-m", "main undoes it"]).strip()
C.default_ref = lambda root: back
print(C.landed_since_edited(".", "name-colon"))
PY
)
  [ "$chk" = "yes False yes reverted" ] && ok "a known squash, a commit at a time, and a revert are each judged by :foo itself (TD-559)" || bad "a colon, the other ways: $chk"
else
  echo "SKIP: this file system takes no file name that begins with a colon"
fi

# --- 13) no origin/<default> at all: silent, exit 0
N="$TMP/noorigin"; git init -q -b main "$N"; git -C "$N" -c user.email=t@t -c user.name=t commit -q --allow-empty -m r
git -C "$N" checkout -q -b x
out=$( cd "$N" && python3 "$SCRIPT" --hook 2>&1 ); rc=$?
[ -z "$out" ] && [ $rc -eq 0 ] && ok "no origin: silent, exit 0" || bad "no origin rc=$rc: $out"
out=$( cd "$TMP" && python3 "$SCRIPT" --hook 2>&1 ); rc=$?
[ -z "$out" ] && [ $rc -eq 0 ] && ok "outside a repo: silent, exit 0" || bad "outside rc=$rc: $out"

echo; echo "$PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
