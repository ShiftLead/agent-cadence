#!/usr/bin/env bash
# TD-366: everything that reads this machine's roster reads one file the same way (cadence.md §9.4).
# nudge_user_attention.read_registry() is the one parser; this runs each thing that asks what is on the
# roster on ONE awkward file, and fails when any of them takes a line differently: read_registry() itself,
# list_sessions.py --roster, `agent-cadence gc`, the memory guard's check #6, and the writer's look for a
# repo already there. Case 6 finds a new copy: a file that spells the roster's path for itself.
#
# Offline; HOME, XDG_CONFIG_HOME and the roster's directory are temp.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
unset CLAUDE_CONFIG_DIR CODEX_HOME GEMINI_CLI_HOME GROK_HOME CLAUDECODE  # a session on a second login has one of the first four set, and the real sessions there would be read; CLAUDECODE says "in a session" (TD-493)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d); TMP=$(cd "$TMP" && pwd -P)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export AGENT_CADENCE_REG_DIR="$TMP/reg" CADENCE_TEMP_ROOTS=/nonexistent
export PYTHONPATH="$DC/files/scripts:$DC/launcher" PYTHONDONTWRITEBYTECODE=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR"
REG="$AGENT_CADENCE_REG_DIR/repos.txt"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

# each repo has a board with an open item, so check #6 looks for it; none has an origin, so nothing covers it but its line
for r in plain spaced linked trailing crlf last off unlisted; do
  git init -q -b main "$TMP/$r"; git -C "$TMP/$r" commit -q --allow-empty -m init
  mkdir -p "$TMP/$r/docs"
  printf '# board\n\n- [ ] %s (n/a) — thing. Due: %s.\n' "$(date +%F)" "$(date +%F)" > "$TMP/$r/docs/user_attention.md"
done
ln -s "$TMP/linked" "$TMP/alias"; ln -s "$TMP/loop" "$TMP/loop"

# the file: comments, blanks, odd spacing, a symlink's spelling, duplicates, a gone path, a symlink loop,
# a byte that is not UTF-8, a CRLF line, and a last line with no newline
{ printf '# this machine \xff\n\n%s\n' "$TMP/plain"
  printf '  \t%s \t \n' "$TMP/spaced"
  printf '%s\n%s\n' "$TMP/alias" "$TMP/linked"
  printf '%s   # %s\n' "$TMP/trailing" "$TMP/unlisted"
  printf '#%s\n   \n%s/../plain\n%s\n%s\n' "$TMP/off" "$TMP/plain" "$TMP/gone" "$TMP/loop"
  printf '%s\r\n%s' "$TMP/crlf" "$TMP/last"; } > "$REG"
HERE="plain spaced linked trailing crlf last"
want_all=$(printf "$TMP/%s\n" plain spaced linked trailing gone loop crlf last)
want_here=$(printf "$TMP/%s\n" $HERE)

# --- 1) the parser
got=$(python3 -c 'import nudge_user_attention as N; print(*N.read_registry(), sep="\n")' 2>&1)
[ "$got" = "$want_all" ] && ok "read_registry(): each repo once, canonical, in order" || bad "read_registry(): $got"

got=$(python3 - 2>&1 <<'PY'
import nudge_user_attention as N
def before_3_13(self, strict=False):
    raise RuntimeError("Symlink loop")
N.Path.resolve = before_3_13
print(*N.read_registry(), sep="\n")
PY
)
[ "$got" = "$want_all" ] && ok "read_registry() needs no Path.resolve(), which raises on a loop before Python 3.13" || bad "resolve(): $got"

# --- 2) list_sessions.py --roster: the same, less what is not here
got=$(python3 -c 'import list_sessions as L; print(*L.roster_repos(), sep="\n")' 2>&1)
[ "$got" = "$want_here" ] && ok "list_sessions.py --roster: the same repos, less those not here" || bad "roster_repos(): $got"

# --- 3) gc: what it plans on
got=$(python3 - 2>&1 <<'PY'
import words
words._plan = lambda roster: print(*roster, sep="\n") or (set(), [], [])
words.w_gc([])
PY
)
[ "$got" = "$want_all"$'\n'"gc: nothing to remove (0 cached, 0 pinned)" ] && ok "agent-cadence gc: the same repos" || bad "gc: $got"

# --- 4) check #6: silent for each repo listed, a warning for one in a comment and for one not there
warned=""
for r in $HERE off unlisted; do
  out=$(cd "$TMP/$r" && CLAUDE_PROJECT_DIR="$TMP/$r" bash "$DC/files/scripts/check_claude_memory.sh" 2>&1)
  grep -qF "this machine's roster ($REG) doesn't list this repo ($TMP/$r)" <<< "$out" && warned="$warned $r"
done
[ "$warned" = " off unlisted" ] && ok "check #6: warns for the two not listed, and no other" || bad "check #6 warned for:$warned (want: off unlisted)"

# --- 5) the writer: a listed repo is never added again, however its line is spelled; one in a comment is.
#        Each on a copy of the file, with its last line ended.
added=""
for r in $HERE off unlisted; do
  mkdir -p "$TMP/w/$r"; { cat "$REG"; echo; } > "$TMP/w/$r/repos.txt"; cp "$TMP/w/$r/repos.txt" "$TMP/before"
  AGENT_CADENCE_REG_DIR="$TMP/w/$r" python3 -c 'import sys, words; words._register(sys.argv[1])' "$TMP/$r" > "$TMP/out" 2>&1
  cmp -s "$TMP/before" "$TMP/w/$r/repos.txt" || added="$added $r"
done
[ "$added" = " off unlisted" ] && ok "the writer adds the two not listed, and no other" || bad "the writer added:$added (want: off unlisted) $(cat "$TMP/out")"

#        A path the file cannot hold is refused each time, never written.
for r in 'has#hash' 'blank ' $'two\nlines'; do
  mkdir -p "$TMP/w/odd"; printf '%s\n' "$TMP/plain" > "$TMP/w/odd/repos.txt"
  out=$(AGENT_CADENCE_REG_DIR="$TMP/w/odd" python3 -c 'import sys, words; words._register(sys.argv[1])' "$TMP/$r" 2>&1); rc=$?
  [ $rc -eq 0 ] && [[ "$out" == *"WARN"*"cannot hold '$TMP/${r//$'\n'/\\n}'"* ]] && [ "$(cat "$TMP/w/odd/repos.txt")" = "$TMP/plain" ] \
    && ok "the writer refuses '$r', which would read back as another path" || bad "'$r': rc=$rc $out / $(cat "$TMP/w/odd/repos.txt")"
done

# --- 6) nothing else spells the roster's path: a new reader imports the parser. The two that do are the
#        parser's own registry_path() and check #6's look before any Python starts, the parity pair.
#        A script that opens registry_path() itself is a copy too. (A path put together in some other way is
#        not seen: this finds the usual spellings, comments left out.)
got=$(cd "$DC" && git grep --untracked -nE "[/\"']repos\.txt([\"'[:space:];)]|\$)|registry_path\(\)(\.(read|open)|,)|open\([^)]*registry_path" -- files/scripts launcher sync.sh \
  | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | cut -d: -f1 | sort -u | tr '\n' ' ')
[ "$got" = "files/scripts/check_claude_memory.sh files/scripts/nudge_user_attention.py " ] \
  && ok "only the parser and check #6 spell the roster's path" || bad "the roster's path is spelled in: $got"
grep -q "test_roster_readers.sh" "$DC/files/docs/parity-pairs.md" && ok "parity-pairs.md has the row this test pins" || bad "parity-pairs.md names no tests/test_roster_readers.sh"

# --- 7) a roster that is there and cannot be read is said, never taken as an empty one
got=$(python3 - 2>&1 <<'PY'
import sys
import list_sessions as L, nudge_user_attention as N, words
def denied():
    raise PermissionError(13, "Permission denied", "the-roster")
L.read_registry = N.read_registry = denied
print("gc", words.w_gc(["--apply"]))
sys.argv = ["list_sessions.py", "--roster"]
print("ls", L.main())
PY
)
printf '%s\n/nul\0byte\n' "$TMP/plain" > "$REG"
nul=$(python3 -c 'import sys, words; words._register(sys.argv[1]); print("gc", words.w_gc(["--apply"]))' "$TMP/last" 2>&1)
out=$(python3 "$DC/files/scripts/list_sessions.py" --roster 2>&1); rc=$?
[[ "$nul" == *"WARN  could not append"* ]] && [[ "$nul" == *"the roster cannot be read"* ]] && [[ "$nul" == *"gc 2"* ]] && [[ "$nul" != *Traceback* ]] \
  && [ $rc -eq 1 ] && [[ "$out" == "The machine roster cannot be read: "* ]] \
  && ok "a NUL byte in a path: the writer warns, gc refuses and list_sessions.py says so, no traceback" || bad "NUL: $nul / rc=$rc $out"
[[ "$got" == *"the roster cannot be read"*"none is removed"*"gc 2"* ]] && [[ "$got" == *"The machine roster cannot be read: "*"the-roster"*"ls 1"* ]] \
  && ok "gc and list_sessions.py --roster say a roster cannot be read" || bad "unreadable roster: $got"

echo; echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
