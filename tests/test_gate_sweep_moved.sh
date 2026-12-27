#!/usr/bin/env bash
# TD-396: gate_sweep.py over a moved repo, one whose ledger declares `Ledgerboard: 4`. It lifts as before; it files no
# board item, and one entry about each gate a session has to see to (a check that is broken, can no longer pass or has
# waited, a lift that could not be written); it moves a note 30 days old to the board's archive; it gives each entry
# filed with no number its own, behind one lock on origin; and it records a person's Go from the entry's Log.
# A repo that has not moved is test_gate_sweep.sh's and test_gate_sweep_apply.sh's.
#
# Offline: origin is git@github.com:o/own.git, which GIT_SSH_COMMAND here serves from a bare repo, so that a fetch, an
# ls-remote and a leased push are real. `gh` is a PATH shim: `api` answers from fixture files, `pr create` logs.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$DC/files/scripts"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export TZ=UTC   # its date -d arithmetic is in calendar days (TD-209)
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t CADENCE_HOST=testhost TMPDIR="$TMP" PYTHONDONTWRITEBYTECODE=1
unset CADENCE_FORGE SHIFTLEAD_SESSION AGENT_NAME
mkdir -p "$HOME" "$AGENT_CADENCE_REG_DIR"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

BIN="$TMP/bin"; FIX="$TMP/fix"; BARE="$TMP/own.git"; OWN="$TMP/own"; mkdir -p "$BIN" "$FIX"
cat > "$BIN/ssh-shim" <<'SHIM'
#!/usr/bin/env bash
# the last word is the command: git-upload-pack 'o/own.git', or git-receive-pack
last="${!#}"; [ -x "$FIX/before-${last%% *}" ] && "$FIX/before-${last%% *}"
exec ${last%% *} "$BARE"
SHIM
cat > "$BIN/gh" <<'SHIM'
#!/usr/bin/env bash
echo "$*" >> "$GH_LOG"
k() { printf %s "$1" | tr '/?=' '___'; }
case "$1 $2" in
  "api "*) [ -e "$FIX/$(k "$2")" ] && { cat "$FIX/$(k "$2")"; exit 0; } ;;
  "pr list") if [ "$3" = --head ] && ! grep -qs "\"$4\"" "$FIX/open.json"; then echo '[]'; else cat "$FIX/open.json" 2>/dev/null || echo '[]'; fi; exit 0 ;;
  "pr create") [ -e "$FIX/create_lost" ] && { mv "$FIX/create_lost" "$FIX/open.json"; echo "timeout" >&2; exit 1; }
    [ -e "$FIX/create_fail" ] && { echo "GraphQL: boom" >&2; exit 1; }
    echo "https://github.com/o/own/pull/$(( $(grep -c '^pr create' "$GH_LOG") + 100 ))"; exit 0 ;;
esac
echo "gh-shim: unhandled: $*" >&2; exit 64
SHIM
chmod +x "$BIN"/*
export PATH="$BIN:$PATH" GH_LOG="$TMP/gh.log" FIX BARE GIT_SSH_COMMAND="$BIN/ssh-shim" GIT_SSH_VARIANT=simple
fx() { printf '%s' "$2" > "$FIX/$(printf %s "$1" | tr '/?=' '___')"; }
fx user me
fx repos/o/own '{"visibility":"private","default_branch":"main"}'
fx repos/o/oth '{"visibility":"private","default_branch":"main"}'
fx repos/o/oth/pulls/9 '{"state":"closed","merged":false}'

day() { date -u -d "$1 days ago" +%F; }
TODAY=$(day 0); PAST=$(day 3); LONG=$(day 90)
git init -q --bare -b main "$BARE"
git init -q -b main "$OWN"; git -C "$OWN" remote add origin git@github.com:o/own.git
git init -q -b main "$TMP/oth"; git -C "$TMP/oth" remote add origin git@github.com:o/oth.git; echo "$TMP/oth" >> "$AGENT_CADENCE_REG_DIR/repos.txt"
echo "$OWN" >> "$AGENT_CADENCE_REG_DIR/repos.txt"
L="$OWN/docs/ledger"; B="$OWN/docs/user_attention"; mkdir -p "$L/archive" "$B" "$OWN/docs/reviews"
printf '# Ledger\n\nLedgerboard: 4\nPeople: alex, sam\n' > "$L/README.md"
entry() {   # entry <n> <blocked by or -> [more body]
  { printf '## TD-%03d: Entry %s\n\n**Priority:** Medium\n**Type:** debt\n**Added:** %s\n**Kind:** build\n**Status:** Open\n' "$1" "$1" "$LONG"
    [ "$2" != - ] && printf '**Blocked by:** %s\n' "$2"
    printf '\n**Why:** y\n'; [ -n "${3:-}" ] && printf '\n%s\n' "$3"
  } > "$L/TD-$(printf %03d "$1").md"
}
file() {   # file <title> [new's flags]: an entry with no number, by ledger.py itself; its name
  local t="$1"; shift; printf 'It fails.\n' > "$TMP/why"
  (cd "$OWN" && python3 "$S/ledger.py" new --unnumbered --title "$t" --priority Low --type debt --why "$TMP/why" "$@" 2>/dev/null) | sed 's|.*/||'
}
note() {   # note <days old>: an fyi item; its id
  local id; id="$(day "$1")-$(printf %08x "$1")"
  (cd "$S" && python3 -m ledgerboard.board add --board "$B" --id "$id" --today "$(day "$1")" --session s --host h --kind fyi --text "A note of $1 days") >/dev/null && echo "$id"
}
publish() { git -C "$OWN" add -A && git -C "$OWN" commit -qm "${1:-fixture}" && git -C "$OWN" push -q origin HEAD:main && git -C "$OWN" fetch -q origin; }
reset() { git -C "$OWN" fetch -q origin main && git -C "$OWN" reset -q --hard origin/main && git -C "$OWN" clean -fdq; }
heads() { git -C "$BARE" branch --format='%(refname:short)' --list "$1"; }
wipe() { local b; for b in $(heads 'lifts/*') $(heads 'checks/*') $(heads 'sweep/*') $(heads 'record/*') $(heads cadence/numbers); do git -C "$BARE" branch -q -D "$b"; done; : > "$GH_LOG"; }
sweep() { out=$(cd "$OWN" && python3 "$S/gate_sweep.py" --apply 2>&1); rc=$?; }
has() { grep -qF -- "$1" <<< "$out"; }
changed() { git -C "$BARE" diff --no-renames --name-status main "$1" | tr '\t\n' '  '; }
at() { git -C "$BARE" show "$1:$2" 2>/dev/null; }
land() { reset; git -C "$OWN" fetch -q origin "$1"; git -C "$OWN" merge -q --squash FETCH_HEAD >/dev/null 2>&1; publish landed; }
opened() { python3 -c 'import json,sys; print(json.dumps([{"number":7,"state":"OPEN","headRefName":sys.argv[1],"author":{"login":"me"},"isCrossRepository":sys.argv[2]=="fork","body":"","files":[]}]))' "$1" "${2:-own}" > "$FIX/open.json"; }
clean() { [ "$(git -C "$OWN" worktree list | wc -l)" = 1 ] && [ "$(git -C "$OWN" branch --format='%(refname:short)')" = main ] && [ -z "$(ls "$TMP" | grep gate-sweep-)" ]; }
# rows <branch> <row>: the cadence check's row over the branch as an open PR under its commit's subject
rows() {
  git -C "$OWN" fetch -q origin "+refs/heads/*:refs/remotes/origin/*"
  (cd "$OWN" && python3 - "$S" "$1" "$2" <<'PY'
import datetime as dt, os, subprocess, sys
sys.path.insert(0, sys.argv[1])
import check_cadence as C, forge as F
def git(*a): return subprocess.run(["git", *a], capture_output=True, text=True, check=True).stdout.strip()
root, sha = os.getcwd(), git("rev-parse", f"origin/{sys.argv[2]}")
C.FORGE = F.GitHub(cwd=root)
C.FORGE.comments = lambda _n: []
pr = {"number": 5, "ref": "#5", "url": "u", "state": "open", "head_sha": sha, "head": sys.argv[2], "title": git("log", "-1", "--format=%s", sha),
      "files": git("diff", "--name-only", "origin/main", sha).splitlines(), "created_at": dt.datetime.now(dt.timezone.utc).isoformat()}
got = {"review": C.board_edit_or_review, "ledger": C.row_ledger}[sys.argv[3]](pr, root)
print(got["status"], got.get("carve_out"), got["detail"])
PY
  ) 2>&1
}

# --- 1. what a sweep of a moved repo finds, and files
ASK='**Ask:** Should it ship?'
entry 1 "decision (alex)" "$ASK"$'\n\n**Answers:** Yes — a session ships it | No — a session closes it\n\n**Lifts:** Yes'
entry 2 "until $PAST"
entry 3 "event (gone)" $'**Event (gone):** it lands.\ncheck: pr-merged o/oth#9'
entry 4 "event (broken)" $'**Event (broken):** it lands.\ncheck: pr-merged'
entry 5 "event (quiet)" "$(printf '**Event (quiet):** it is logged.\ncheck: host-log app "done"\n\n**Log:**\n- %s: gate added: event (quiet)' "$(day 40)")"
entry 6 "until $PAST" $'**Log:**\n- 2026-01-02: one\n\n**Log:**\n- 2026-01-03: two'   # two Logs: no writer writes it
entry 7 "until $PAST" "$ASK"                                                        # an old fault that only --check --since reports
entry 8 "event (new)" "$(printf '**Event (new):** it is logged.\ncheck: host-log app "done"\n\n**Log:**\n- %s: gate added: event (new)' "$(day 5)")"
printf '# Board\n\nLedgerboard: 3\nPeople: alex\n' > "$B/README.md"
(cd "$S" && python3 -c 'import ledgerboard as LB; print(LB.board_stub("Board", "user_attention"), end="")') > "$OWN/docs/user_attention.md"
OLDNOTE=$(note 40); NEWNOTE=$(note 5)
publish; : > "$GH_LOG"
before=$(git -C "$OWN" rev-parse HEAD)
sweep
C=$(heads 'checks/*'); LF=$(heads 'lifts/*')
[ "$rc" = 1 ] && [ "$(changed "$LF")" = "M docs/ledger/TD-002.md " ] && ok "1a the lift that can be written lands alone in the lifts PR" || bad "1a rc=$rc: $(changed "$LF") / $out"
ids=$(git -C "$BARE" diff --name-only --diff-filter=A main "$C" 2>/dev/null | sed 's|.*/||; s|\.md$||')
[ "$(wc -w <<< "$ids")" = 5 ] && [ "$(grep -c '^pr create --head checks/' "$GH_LOG")" = 1 ] && ok "1b one PR files an entry about each gate a session has to see to, five" || bad "1b: $ids / $out"
about() { local i; for i in $ids; do at "$C" "docs/ledger/$i.md" | grep -q "Why:\*\* TD-$1 " && echo "$i"; done; }
says() { at "$C" "docs/ledger/$(about "$1").md" | grep -qF "$2"; }
says 003 "its check can no longer pass. What the sweep read: o/oth#9 closed unmerged" && says 004 "its check is broken. What the sweep read: " \
  && says 005 "its check has still not passed" && says 007 "lifting it could not be written. What the sweep read: ledger.py --check: " \
  && says 006 "lifting it could not be written. What the sweep read: ledger.py lift: " && ok "1c each says what is wrong and what was read" || bad "1c: $(for i in $ids; do at "$C" "docs/ledger/$i.md"; done)"
[ -n "$ids" ] && [ -z "$(about 001)$(about 002)$(about 008)" ] && ok "1d none for a question, a lift made, or a wait of five days" || bad "1d"
t=$(at "$C" "docs/ledger/$(about 003).md")
grep -q '^\*\*Kind:\*\* build$' <<< "$t" && grep -q '^\*\*Id take:\*\* [0-9a-f]' <<< "$t" && ! grep -q 'Blocked by:' <<< "$t" && grep -qF 'Repair the check, drop the gate, or ask the person on TD-003.' <<< "$t" \
  && grep -qF "TD-003 waits on a check that can pass, on the person, or on neither." <<< "$t" && ok "1e a build blocked by nothing, its id taken, with the design's Fix and Done when" || bad "1e: $t"
A6=$(about 006); A3=$(about 003); A4=$(about 004)
at "$C" docs/ledger/TD-003.md | grep -q "check filed: event (gone) — by testhost; $A3$" && at "$C" docs/ledger/TD-005.md | grep -q "check filed: event (quiet) — by testhost; $(about 005)$" \
  && [ "$(git -C "$BARE" diff --name-only --diff-filter=M main "$C" | tr '\n' ' ')" = "docs/ledger/TD-003.md docs/ledger/TD-005.md " ] && ok "1f the waiting entry's Log names it, but for one no writer can write, or that has a fault the merge check would then fail" || bad "1f: $(changed "$C")"
said=$(for i in $ids; do at "$C" "docs/ledger/$i.md"; done; cat "$GH_LOG")
! grep -qF "$TMP" <<< "$said" && ok "1g no path of this machine in what is filed" || bad "1g: $(grep -F "$TMP" <<< "$said")"
N=$(heads 'sweep/*')
[ "$(changed "$N")" = "D docs/user_attention/$OLDNOTE.md A docs/user_attention/archive/${TODAY%-*}/$OLDNOTE.md " ] && [ -n "$NEWNOTE" ] && ok "1h the note 30 days old goes to the board's archive; the newer stays, and no item is filed" || bad "1h: $(changed "$N") / $out"
grep -q '^pass person-write' <<< "$(rows "$N" review)" && ok "1i that PR passes the merge check with no review" || bad "1i: $(rows "$N" review)"
grep -q '^fail None' <<< "$(rows "$C" review)" && grep -q '^na' <<< "$(rows "$C" ledger)" && ok "1j the entries' PR takes review, and its ledger row holds" || bad "1j: $(rows "$C" review) / $(rows "$C" ledger)"
[ "$(git -C "$OWN" rev-parse HEAD)" = "$before" ] && [ -z "$(git -C "$OWN" status --porcelain)" ] && clean && ok "1k the checkout is as it was" || bad "1k: $(git -C "$OWN" worktree list; git -C "$OWN" branch)"

# --- 2. nothing twice
opened "$C"; git -C "$BARE" branch -q -D "$LF"; : > "$GH_LOG"; sweep
has "checks: PR #7, which files entries about them, is open" && ! grep -q '^pr create --head checks' "$GH_LOG" && grep -q '^pr create --head lifts/' "$GH_LOG" \
  && ok "2a while that PR is open none is filed again, and the lifts are tried" || bad "2a: $out"
rm "$FIX/open.json"; land "$N"; land "$C"; wipe; sweep
[ -z "$(heads 'checks/*')" ] && has "check TD-006 until $PAST: no entry filed — $A6 was filed about it and is open" && has "check TD-007 until $PAST: no entry filed — " \
  && has "check TD-004 event (broken): no entry filed — $A4 was filed about it and is open" \
  && has "lift TD-006 until $PAST: not done — ledger.py lift: " && ok "2b merged and open, no second is filed, and the refused lifts are tried again" || bad "2b: $out"
! grep -q 'file an entry about TD-00[35]' <<< "$out" && ok "2c nor does the plan name one for the checks" || bad "2c: $out"
entry 7 "until $PAST"; publish; wipe; sweep
grep -q TD-007 <<< "$(changed "$(heads 'lifts/*')")" && ok "2d mended, it is lifted" || bad "2d: $out"
# one merged since this clone was fetched: the sweep fetches before it files
wipe; filed=$(git -C "$OWN" rev-parse HEAD); stale=$(git -C "$OWN" log --format=%H --grep=landed -1)^
git -C "$OWN" fetch -q origin; git -C "$OWN" update-ref refs/remotes/origin/main "$(git -C "$OWN" rev-parse "$stale")"; sweep
has "file an entry about TD-003" && has "check TD-003 event (gone): no entry filed — $A3 was filed" && [ -z "$(heads 'checks/*')" ] && [ "$(git -C "$OWN" rev-parse origin/main)" = "$filed" ] \
  && ok "2e one merged that this clone had not fetched is not filed again" || bad "2e: $out"

# one filed alone (two Logs), whose check is wrong in another way since: still one. And what a check says names no path
two=$'\n\n**Log:**\n- 2026-01-02: one\n\n**Log:**\n- 2026-01-03: two'
entry 11 "event (odd)" $'**Event (odd):** it lands.\ncheck: pr-merged'"$two"
entry 10 "event (lost)" "$(printf '**Event (lost):** it is logged.\ncheck: host-log lost "done"\n\n**Log:**\n- %s: gate added: event (lost)' "$(day 5)")"
printf '[sources.lost]\nshape = "file"\npath = "%s/secret logs/app.log"\nrecords = "lines"\nat = ["%%Y-%%m-%%dT%%H:%%M:%%SZ"]\n' "$TMP" > "$L/log-sources.toml"
printf '[repos."*"]\n[[allow]]\nroot = "%s"\nvisibility = "private"\n' "$TMP" > "$AGENT_CADENCE_REG_DIR/host-log.toml"
publish; wipe; sweep; C=$(heads 'checks/*')
body=$(at "$C" "docs/ledger/$(git -C "$BARE" grep -l 'Why:\*\* TD-010 ' "$C" -- docs/ledger | sed 's|.*/||')")
grep -q "What the sweep read: .*(a path on the sweep's machine)" <<< "$body" && has "$TMP/secret logs" && ! git -C "$BARE" grep -qF "$TMP" "$C" -- 'docs/ledger/*.md' \
  && ok "2f a check's words that hold a path of this machine are filed without it" || bad "2f: $body / $out"
land "$C"; wipe; rm "$AGENT_CADENCE_REG_DIR/host-log.toml" "$L/log-sources.toml"; entry 11 "event (odd)" $'**Event (odd):** it lands.\ncheck: pr-merged o/oth#9'"$two"; publish; sweep
has "file an entry about TD-011 event (odd): impossible" && has "check TD-011 event (odd): no entry filed — " && [ -z "$(heads 'checks/*')" ] && ok "2g nor a second when the same gate is wrong in another way" || bad "2g: $out"
got=$(python3 - "$S" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import gate_sweep as G
for text, want in (("a/b: /tmp/gate-sweep-x1/docs/ledger/TD-001.md is bad", "a/b: docs/ledger/TD-001.md is bad"),
                   ("/srv/pat/x.log: cannot be read: no", "(a path on the sweep's machine): cannot be read: no"),
                   ("see ~/a b/c.log, then", "see (a path on the sweep's machine), then"),
                   ("fatal: file:///srv/pat/r.git: no", "fatal: (a path on the sweep's machine) no"),
                   ("git@host:/srv/pat/r.git, /usr/bin:/srv/pat/bin, ~pat/x/y", "git@host:P, P:P, P".replace("P", "(a path on the sweep's machine)")),
                   ("https://github.com/o/r/pull/3 and o/r#4 / x", "https://github.com/o/r/pull/3 and o/r#4 / x"), (None, None)):
    if G._public(text) != want: print(repr(G._public(text)))
PY
); [ -z "$got" ] && ok "2h the scrub takes paths, and no address or repo name" || bad "2h: $got"

# --- 3. a lifts PR closed unmerged holds nothing, and files nothing
entry 9 "until $PAST"; publish; wipe; sweep; one=$(changed "$(heads 'lifts/*')")
wipe; sweep   # its PR closed, its branch gone
grep -q TD-009 <<< "$one" && grep -q TD-009 <<< "$(changed "$(heads 'lifts/*')")" && ! has "check TD-009" && [ -z "$(heads 'checks/*')" ] && ok "3a lifted again, with no entry filed" || bad "3a: $out"

# --- 4. numbers
rm "$L"/TD-00[2-9].md "$L"/TD-01[01].md; F1=$(file "The nightly job fails" --blocked-by TD-001); F2=$(file "Another job fails")
printf 'See [it](ledger/unnumbered/%s).\n' "$F1" > "$OWN/docs/note.md"; publish; wipe; sweep
NB=cadence/numbers
[ "$rc" = 0 ] && [ -n "$F2" ] && [ "$(grep -c "^pr create --head $NB " "$GH_LOG")" = 1 ] && [ "$(git -C "$BARE" diff --name-only --no-renames --diff-filter=D main $NB | wc -l)" = 2 ] \
  && [ "$(git -C "$BARE" rev-list --count main..$NB)" = 1 ] && ok "4a two files get their numbers in one PR of one commit" || bad "4a rc=$rc: $(changed $NB) / $out"
n1=$(git -C "$BARE" grep -l "The nightly job fails" $NB -- docs/ledger | sed 's|.*/||; s|\.md$||')
at $NB "docs/ledger/$n1.md" | grep -q "^## $n1: The nightly job fails$" && at $NB "docs/ledger/$n1.md" | grep -q '^\*\*Id take:\*\* [0-9a-f]' && [ "$(at $NB docs/note.md)" = "See [it](ledger/$n1.md)." ] \
  && ok "4b each headed by its number, with its take, and a link to it follows" || bad "4b: $n1 $(at $NB "docs/ledger/$n1.md") $(at $NB docs/note.md)"
grep -q '^pass person-write' <<< "$(rows $NB review)" && grep -q '^pass' <<< "$(rows $NB ledger)" && ok "4c the merge check passes it with no review, and its ids" || bad "4c: $(rows $NB review) / $(rows $NB ledger)"
clean && ok "4d no worktree or branch left" || bad "4d: $(git -C "$OWN" branch)"
opened $NB; tip=$(git -C "$BARE" rev-parse $NB); last=$(git -C "$BARE" show cadence/ledger-ids:LAST); : > "$GH_LOG"
held() { [ "$(git -C "$BARE" rev-parse -q --verify $NB)" = "$tip" ] && [ "$(git -C "$BARE" show cadence/ledger-ids:LAST)" = "$last" ] && ! grep -q "^pr create --head $NB" "$GH_LOG"; }
sweep; has "numbers: PR #7 gives numbers already" && held && ok "4e while it is open nothing is given and no id taken" || bad "4e: $out"
opened $NB fork; sweep; has "numbers: another giver holds $NB" && held && [ "$rc" = 0 ] && ok "4f with no open PR (a fork's is none) the branch holds the lock while it is young" || bad "4f: $out"
rm "$FIX/open.json"
old=$(GIT_COMMITTER_DATE="$(date -d '11 minutes ago' -R)" git -C "$BARE" commit-tree "$NB^{tree}" -p main -m "someone's"); git -C "$BARE" update-ref refs/heads/$NB "$old"
sweep; [ "$(git -C "$BARE" rev-parse $NB)" != "$old" ] && grep -q "^pr create --head $NB" "$GH_LOG" && ok "4g after ten minutes it is taken over" || bad "4g: $out"
land $NB; wipe; sweep
! has "numbers:" && ! grep -q '^pr create' "$GH_LOG" && has "nothing to file, close, lift or record" && ok "4h once merged, a second run writes nothing" || bad "4h: $out / $(cat "$GH_LOG")"

# two givers at once: the lock is taken, or the file numbered, between this one's look and its push. The counter's take
# is the first push this one makes, so the other giver comes at the second
F3=$(file "A third job fails"); publish; wipe
cat > "$FIX/before-git-receive-pack" <<'SHIM'
#!/usr/bin/env bash
if [ -e "$FIX/n" ]; then git -C "$BARE" update-ref refs/heads/cadence/numbers main; else : > "$FIX/n"; fi
SHIM
chmod +x "$FIX/before-git-receive-pack"
sweep; rm "$FIX/before-git-receive-pack" "$FIX/n"
[ "$rc" = 0 ] && has "numbers: another giver took $NB first" && [ "$(git -C "$BARE" rev-parse $NB)" = "$(git -C "$BARE" rev-parse main)" ] && ! grep -q "^pr create --head $NB" "$GH_LOG" \
  && ok "4i another giver's branch, pushed first, stands: this one stops" || bad "4i rc=$rc: $out"
wipe; main=$(git -C "$BARE" rev-parse main)
git -C "$OWN" rm -q "docs/ledger/unnumbered/$F3"; git -C "$OWN" commit -qm gone; git -C "$OWN" push -q origin HEAD:refs/heads/gone; git -C "$OWN" reset -q --hard origin/main
cat > "$FIX/before-git-upload-pack" <<'SHIM'
#!/usr/bin/env bash
git -C "$BARE" show-ref -q refs/heads/cadence/numbers && git -C "$BARE" update-ref refs/heads/main gone
exit 0
SHIM
chmod +x "$FIX/before-git-upload-pack"
sweep; rm "$FIX/before-git-upload-pack"
[ "$rc" = 0 ] && has "got a number meanwhile" && [ -z "$(heads $NB)" ] && ! grep -q "^pr create --head $NB" "$GH_LOG" && ok "4j a file numbered meanwhile: the branch is let go, and no PR opened" || bad "4j rc=$rc: $out"
git -C "$BARE" update-ref refs/heads/main "$main"; git -C "$BARE" branch -q -D gone; reset
: > "$FIX/create_fail"; sweep; rm "$FIX/create_fail"
[ "$rc" = 1 ] && has "numbers: not done — " && [ -z "$(heads $NB)" ] && clean && ok "4k a PR the forge will not open: the lock is let go, exit 1" || bad "4k rc=$rc: $out"
wipe; opened $NB; mv "$FIX/open.json" "$FIX/create_lost"; sweep; rm "$FIX/open.json"
[ "$rc" = 1 ] && [ -n "$(heads $NB)" ] && has "$NB is left on origin" && ok "4m a PR that opened though its answer was lost keeps its branch, and the line says so" || bad "4m rc=$rc: $out"
for i in 1 2 3 4 5 6 7 8 9 10 11; do file "Job $i fails" >/dev/null; done; publish; wipe; sweep
t=$(git -C "$BARE" log -1 --format=%s $NB); k=$(git -C "$BARE" diff --name-only --no-renames --diff-filter=D main $NB | wc -l)
[ ${#t} -le 250 ] && [ "$k" -ge 5 ] && [ "$k" -lt 12 ] && has "$((12 - k)) more at the next sweep" && ok "4l no more in one PR than its title can name; the rest wait" || bad "4l: ${#t} $k $out"

# --- 5. a repo with no board
rm -r "$L/unnumbered" "$B" "$OWN/docs/user_attention.md"; entry 2 "until $PAST"; publish; wipe; sweep
[ "$rc" = 0 ] && has "0 board(s) read" && [ "$(changed "$(heads 'lifts/*')")" = "M docs/ledger/TD-002.md " ] && ok "5a a repo with no board is swept" || bad "5a rc=$rc: $out"
plan=$(cd "$OWN" && python3 "$S/gate_sweep.py" --json)
python3 -c 'import json,sys; p=json.load(sys.stdin); assert p["moved"] and p["to_file"]=={} and p["builds"]==[] and p["unnumbered"]==[] and [x["id"] for x in p["lifts"]]==["TD-002"], p' <<< "$plan" \
  && ok "5b --json has the entries to file and the files to number, and no board item for the question" || bad "5b: $plan"

# --- 6. a person's Go that the design's review record lacks, read from its Log
ROUNDS=$'**Answers:** Go — a session builds it | One more round — a session has it reviewed again\n\n**Lifts:** Go'
START=$'**Answers:** Go — a session designs it | No — a session closes it\n\n**Lifts:** Go'
G=$(day 4); ADD="- $(day 5): gate added: decision (alex)"; GO="- $G: gate lifted: decision (alex) — by alex; answer \"Go\""
design() {   # design <n> <answers> <the review's day> <Log line>…: with its review record, still pending
  local n; n=$(printf %03d "$1"); local r="$3"
  mkdir -p "$OWN/docs/reviews"
  entry "$1" - "$2"$'\n\n**Log:**\n'"$(shift 3; printf '%s\n' "$@")"
  printf '# Review record: TD-%s\n\n**Design:** TD-%s\n**Class:** in-repo\n**Decided:** pending\n**Go by:** pending\n**Source:** rounds\n\n## Reviews\n\n| Review | Round | Role | Model | Tokens | Date |\n|---|---|---|---|---|---|\n| R1 | 1 | reviewer | opus | 1 | %s |\n\n## Findings\n\n| ID | Round | By | Topic | Finding | Class | Status |\n|---|---|---|---|---|---|---|\n' "$n" "$n" "$r" > "$OWN/docs/reviews/TD-$n.md"
}
design 20 "$ROUNDS" "$(day 6)" "$ADD" "$GO"
design 21 "$START" "$(day 6)" "$ADD" "$GO"
design 22 "$ROUNDS" "$(day 6)" "$ADD" "- $G: gate lifted: decision (alex) — by lead for alex (tech); answer \"Go\""
design 23 "$ROUNDS" "$(day 2)" "$ADD" "$GO"
design 24 "$ROUNDS" "$(day 6)" "$ADD" "$GO" "- $(day 3): gate added: decision (alex)"
design 25 "$ROUNDS" "$(day 6)" "$ADD" "- $G: gate lifted: decision (alex) — by alex; answer \"One more round\""
design 26 "$ROUNDS" "$(day 6)" "- $(day 5): gate added: decision (lee)" "- $G: gate lifted: decision (lee) — by lee; answer \"Go\""
publish; wipe; sweep
R="record/TD-020/go-$G"
[ "$(heads 'record/*')" = "$R" ] && [ "$(changed "$R")" = "M docs/reviews/TD-020.md " ] && at "$R" docs/reviews/TD-020.md | grep -q '^\*\*Go by:\*\* alex$' && at "$R" docs/reviews/TD-020.md | grep -q "^\*\*Decided:\*\* $G$" \
  && ok "6a the Go that ended the rounds is written; one that let the design start, a delegate's, one with a later review or gate, another answer and a stranger's are not" || bad "6a: $(heads 'record/*') / $out"
grep -q "its entry's Log" "$GH_LOG" && ! grep -q "None" "$GH_LOG" && ok "6b its PR names the Log as where the Go stands" || bad "6b: $(cat "$GH_LOG")"

echo "$(basename "$0"): $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
