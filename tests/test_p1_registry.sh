#!/usr/bin/env bash
# P1 machine-registry acceptance tests (plan 2026-08-10). Uses an XDG_CONFIG_HOME
# override so the real ~/.config/agent-cadence/repos.txt is never touched.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
unset CLAUDE_CONFIG_DIR CODEX_HOME GEMINI_CLI_HOME GROK_HOME XDG_CONFIG_HOME AGENT_CADENCE_REG_DIR  # a session on a second login has one set, and the real folder there would be read
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"; mkdir -p "$HOME"   # TD-352: never the machine's own
export XDG_CONFIG_HOME="$TMP/config"
# A fresh CI runner has no global git identity (TD-047): the fixtures commit with this one.
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
REG="$XDG_CONFIG_HOME/agent-cadence/repos.txt"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

mkrepo() { # $1=path
  git init -q -b main "$1"
  mkdir -p "$1/docs"
  git -C "$1" commit -q --allow-empty -m init
}

# --- 1) the roster's writer (`agent-cadence adopt`'s _register, sync.sh's step until TD-129) twice
#        -> exactly one line; the worktree-to-main and symlink cases are adopt's (tests/test_adopt.sh)
reg() { CADENCE_TEMP_ROOTS=/nonexistent python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import words; words._register(sys.argv[2])' "$DC/launcher" "$1" >/dev/null 2>&1; }
T1="$TMP/repo1"; mkrepo "$T1"
want=$(realpath "$T1")
reg "$want"; reg "$want"
lines=$(grep -c . "$REG" 2>/dev/null)
if [ "$lines" = 1 ] && grep -qxF "$want" "$REG"; then ok "register twice -> one line"; else bad "register twice -> got $lines line(s): $(cat "$REG" 2>/dev/null)"; fi

# --- 2) two concurrent writers -> exactly one line (flock'd check-then-append)
rm -f "$REG"
reg "$want" & p1=$!
reg "$want" & p2=$!
wait $p1 $p2
if [ "$(grep -c . "$REG")" = 1 ]; then ok "concurrent writers -> one line"; else bad "concurrent writers -> $(cat "$REG")"; fi

# --- guard tests: run check #6 via the full guard, grep for the roster warn
GUARD="$DC/files/scripts/check_claude_memory.sh"
board() { printf '# board\n\n- [ ] 2026-08-10 (n/a) — thing. Due: 2026-08-12.\n' > "$1/docs/user_attention.md"; }
run_guard() { (cd "$1" && CLAUDE_PROJECT_DIR="$1" bash "$GUARD" 2>/dev/null); }

T2="$TMP/repo2"; mkrepo "$T2"; board "$T2"
git -C "$T2" remote add origin https://github.com/example/repo2.git

# --- 5) no registry file -> no roster warn
rm -f "$REG"
if ! run_guard "$T2" | grep -q "roster"; then ok "no registry -> silent"; else bad "no registry but warned"; fi

# --- 6) registry exists, repo not listed, open items -> warn
printf '%s\n' "$(realpath "$T1")" > "$REG"
if run_guard "$T2" | grep -q "roster"; then ok "uncovered repo warns"; else bad "uncovered repo did not warn"; fi

# --- 7) listed repo -> no warn (even via a symlink spelling in the registry)
printf '%s\n' "$TMP/../$(basename "$TMP")/repo2" > "$REG"   # non-canonical spelling
if ! run_guard "$T2" | grep -q "roster"; then ok "listed (non-canonical spelling) -> silent"; else bad "listed repo warned"; fi

# --- 8) clean board (no open items) -> no warn even when uncovered
T3="$TMP/repo3"; mkrepo "$T3"
printf '# board\n\n- [x] done thing\n' > "$T3/docs/user_attention.md"
printf '%s\n' "$(realpath "$T1")" > "$REG"
if ! run_guard "$T3" | grep -q "roster"; then ok "clean board -> silent"; else bad "clean board warned"; fi

# --- 9) origin-URL coverage: second checkout of a registered repo's origin -> silent
T4="$TMP/repo4"; mkrepo "$T4"; board "$T4"
git -C "$T4" remote add origin git@github.com:example/repo2.git   # ssh form of T2's origin
printf '%s\n' "$(realpath "$T2")" > "$REG"                        # T2 (https form) is registered
if ! run_guard "$T4" | grep -q "roster"; then ok "same-origin checkout covered -> silent"; else bad "same-origin checkout warned"; fi

# --- 10) registry line pointing at a deleted path degrades silently (still warns for uncovered T4? no — just: guard doesn't crash)
printf '%s\n%s\n' "$TMP/gone-repo" "$(realpath "$T2")" > "$REG"
if ! run_guard "$T4" | grep -q "roster"; then ok "dead registry line skipped, coverage still found"; else bad "dead line broke coverage"; fi

# --- 11) TD-263: a v3 board (ledgerboard v3.0) — the stub, and its open items as files in the directory beside it
T5="$TMP/repo5"; mkrepo "$T5"; mkdir -p "$T5/docs/user_attention/archive/2026-01"
cp "$DC/files/docs/user_attention.md" "$T5/docs/"; printf '# B\n\nLedgerboard: 3\n' > "$T5/docs/user_attention/README.md"
printf '%s\n' "$(realpath "$T1")" > "$REG"
printf '## closed\n' > "$T5/docs/user_attention/archive/2026-01/2026-01-02-0a1b2c3d.md"
if ! run_guard "$T5" | grep -q "roster"; then ok "v3 board with only archived items -> silent"; else bad "v3 archived-only board warned"; fi
printf '## open\n' > "$T5/docs/user_attention/$(date +%F)-0a1b2c3d.md"
if run_guard "$T5" | grep -q "roster"; then ok "v3 board with an open item file -> uncovered repo warns"; else bad "v3 open item did not warn"; fi

# --- 12) TD-438: a moved repo (Ledgerboard: 4) keeps what needs the person on its ledger, and may have no board.
#         The entries are ledgerboard's own writers' (a parity pair: files/docs/parity-pairs.md).
T6="$TMP/repo6"; mkrepo "$T6"; L6="$T6/docs/ledger"; mkdir -p "$L6/archive"
head6() { printf '# Ledger\n\nLedgerboard: %s\nPeople: Alex\n' "$1" > "$L6/README.md"; }
entry6() { # $1 = plain | ask | step: TD-001 as the writer leaves it
  PYTHONPATH="$DC/files/scripts" python3 - "$1" "$L6" <<'PY'
import sys
from datetime import date
from pathlib import Path
import ledgerboard as LB
kind, led = sys.argv[1], Path(sys.argv[2])
day, readme = date.today().isoformat(), "# Ledger\n\nLedgerboard: 4\nPeople: Alex\n"
text = (f"## TD-001: a title\n\n**Priority:** Low\n**Type:** debt\n**Added:** {day}\n**Status:** Open\n"
        "**Blocked by:** TD-002\n\n**Why:** a decision (Alex) in prose is no gate.\n")
if kind == "ask":
    text = LB.ask_entry(text, readme, "Alex", {"ask": "Go on?", "answers": "Go (default) — I will | No — I stop",
                                               "lifts": "Go"}, today=day)
elif kind == "step":
    text = LB.step_entry(text, readme, "Alex", "Press the button.", today=day)
(led / "TD-001.md").write_text(text)
PY
}
says6() { run_guard "$T6" | grep "roster"; }
printf '%s\n' "$(realpath "$T1")" > "$REG"
head6 4; entry6 plain; cp "$L6/TD-001.md" "$L6/archive/TD-003.md"; sed -i 's/TD-002$/decision (Alex)/; s/TD-001/TD-003/' "$L6/archive/TD-003.md"
[ -z "$(says6)" ] && ok "moved, nothing waits (an open entry with no gate, an archived one with one) -> silent" || bad "moved, nothing waiting, warned: $(says6)"
for k in ask step; do
  entry6 $k; grep -qE '^\*\*Blocked by:\*\*.*(decision|step) \(Alex\)' "$L6/TD-001.md" || bad "fixture: ledgerboard's $k wrote no gate"
  grep -q "board or ledger" <<< "$(says6)" && ok "moved, no board, a gate written by $k -> uncovered repo warns" || bad "moved, $k: did not warn"
done
mv "$L6/TD-001.md" "$L6/OPS-001.md"; sed -i 's/^## TD-/## OPS-/; s/^\*\*Blocked by:\*\*.*/**blocked-by:** OPS-002, Decision (Alex)/' "$L6/OPS-001.md"; head6 10
[ -n "$(says6)" ] && ok "another prefix, the field and the gate in other spellings ledgerboard reads, a later major -> warns" || bad "other spellings: did not warn"
rm "$L6/OPS-001.md"; entry6 ask
head6 2; [ -z "$(says6)" ] && ok "the same entry in a ledger that has not moved -> silent, as before" || bad "not moved, warned: $(says6)"
head6 4; printf '%s\n' "$(realpath "$T6")" > "$REG"
[ -z "$(says6)" ] && ok "moved, a question waits, listed -> silent" || bad "moved and listed, warned: $(says6)"
printf '%s\n' "$(realpath "$T1")" > "$REG"
entry6 plain; mkdir "$L6/unnumbered"; echo x > "$L6/unnumbered/README.md"
[ -z "$(says6)" ] && ok "moved, an unnumbered/ with its README alone -> silent" || bad "unnumbered README warned: $(says6)"
printf '## a title\n' > "$L6/unnumbered/$(date +%F)-0a1b2c3d.md"
[ -n "$(says6)" ] && ok "moved, a file with no number yet -> uncovered repo warns" || bad "unnumbered file: did not warn"
# no roster: no Python is started for check #6, with a question waiting (its order rule)
rm "$REG"; entry6 ask; mkdir "$TMP/pybin"; REALPY=$(command -v python3)
printf '#!/bin/sh\n[ "$1" = - ] && [ "$2" = "%s" ] && echo ran >> "%s"\nexec "%s" "$@"\n' "$T6" "$TMP/pyran" "$REALPY" > "$TMP/pybin/python3"; chmod +x "$TMP/pybin/python3"
PATH="$TMP/pybin:$PATH" run_guard "$T6" >/dev/null; [ ! -e "$TMP/pyran" ] && ok "moved, no roster -> check #6 starts no Python" || bad "no roster, but check #6 started Python"
printf '%s\n' "$(realpath "$T1")" > "$REG"
PATH="$TMP/pybin:$PATH" run_guard "$T6" >/dev/null; [ -e "$TMP/pyran" ] && ok "... and with a roster it does (the case above can fail)" || bad "the shim saw no Python with a roster"

echo; echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
