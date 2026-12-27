#!/usr/bin/env bash
# Remote board tier tests (TD-6, plan 2026-08-13). Fully offline: `gh` is a
# PATH-shimmed fake driven by fixture files; XDG_CONFIG_HOME + HOME overrides
# keep the real registry, filter file, and any real gh auth out of reach.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
export TZ=UTC  # TD-209: `date -d 'N days'` from now is N×24h, an hour short across DST; UTC has none, and the scripts under test inherit it
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NEW="$ROOT/files/scripts/nudge_user_attention.py"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"; mkdir -p "$HOME"
export XDG_CONFIG_HOME="$TMP/config"
REG_DIR="$XDG_CONFIG_HOME/agent-cadence"; REG="$REG_DIR/repos.txt"
FILTER="$REG_DIR/remote_repos.txt"
mkdir -p "$REG_DIR"
PASS=0; FAIL=0
LATE=$(date -d '3 days ago' +%F)
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

# Local fixture repo with a github origin, registered in the roster.
mk() { git init -q -b main "$1"; mkdir -p "$1/docs"; git -C "$1" -c user.email=t@example.invalid -c user.name=t commit -q --allow-empty -m init; }
R1="$TMP/localrepo"; mk "$R1"
git -C "$R1" remote add origin git@github.com:tester/localrepo.git
printf '# board\n\n- [ ] 2026-08-13 (n/a) — local item.\n' > "$R1/docs/user_attention.md"
echo "$R1" > "$REG"

# --- fake gh -----------------------------------------------------------------
# Behavior is driven by files under $FAKE: login, orgs, list_<owner>.json,
# board_<owner>_<repo>.md, http403_/http500_<owner>_<repo> markers, fail_user /
# fail_orgs markers, sleep_probe (seconds). Every invocation is appended to
# $FAKE/calls.log so tests can assert call absence.
FAKE="$TMP/fake"; mkdir -p "$FAKE"
BIN="$TMP/bin"; mkdir -p "$BIN"
cat > "$BIN/gh" <<'SHIM'
#!/usr/bin/env bash
echo "$*" >> "$FAKE/calls.log"
if [ "$1 $2" = "api user" ] && [ "${3:-}" = "--jq" ] && [ "${4:-}" = ".login" ]; then
  [ -f "$FAKE/fail_user" ] && { echo "gh: HTTP 401: Bad credentials" >&2; exit 1; }
  cat "$FAKE/login"; exit 0
fi
if [ "$1 $2" = "api user/orgs" ]; then
  [ -f "$FAKE/fail_orgs" ] && { echo "gh: HTTP 500: org boom" >&2; exit 1; }
  cat "$FAKE/orgs" 2>/dev/null; exit 0
fi
if [ "$1 $2" = "repo list" ]; then
  f="$FAKE/list_$3.json"
  [ -f "$f" ] && { cat "$f"; exit 0; }
  echo "gh: HTTP 404: unknown owner (HTTP 404)" >&2; exit 1
fi
if [ "$1" = "api" ] && [[ "$2" == repos/*/contents/docs/user_attention.md ]]; then
  [ -f "$FAKE/sleep_probe" ] && sleep "$(cat "$FAKE/sleep_probe")"
  slug="${2#repos/}"; slug="${slug%/contents/docs/user_attention.md}"; key="${slug//\//_}"
  [ -f "$FAKE/http403_${key}" ] && { echo "gh: Must have push access (HTTP 403)" >&2; exit 1; }
  [ -f "$FAKE/http500_${key}" ] && { echo "gh: server exploded (HTTP 500)" >&2; exit 1; }
  [ -f "$FAKE/board_${key}.md" ] && { cat "$FAKE/board_${key}.md"; exit 0; }
  echo "gh: Not Found (HTTP 404)" >&2; exit 1
fi
# v3.0 (TD-263): a v3 board's directory, as GitHub's contents API gives it: a directory read is its JSON
# listing, a file read its text. Served from $FAKE/dir_<owner>_<repo>/ (the board's docs/user_attention/).
if [ "$1" = "api" ] && [[ "$2" == repos/*/contents/docs/user_attention/* || "$2" == repos/*/contents/docs/user_attention ]]; then
  rest="${2#repos/}"; owner="${rest%%/*}"; rest="${rest#*/}"; repo="${rest%%/*}"; path="${rest#*/contents/docs/user_attention}"
  d="$FAKE/dir_${owner}_${repo}${path}"
  if [ -d "$d" ]; then
    printf '['; sep=""
    for f in "$d"/*; do [ -e "$f" ] || continue; t=file; [ -d "$f" ] && t=dir; printf '%s{"name":"%s","type":"%s"}' "$sep" "$(basename "$f")" "$t"; sep=,; done
    printf ']\n'; exit 0
  fi
  [ -f "$d" ] && { cat "$d"; exit 0; }
  echo "gh: Not Found (HTTP 404)" >&2; exit 1
fi
# TD-434: a ledger, served the same way from $FAKE/ledger_<owner>_<repo>/ (the repo's docs/ledger/); a file named in
# $FAKE/fail_ledger is a 500, and each call sleeps $FAKE/sleep_ledger seconds
if [ "$1" = "api" ] && [[ "$2" == repos/*/contents/docs/ledger || "$2" == repos/*/contents/docs/ledger/* ]]; then
  [ -f "$FAKE/sleep_ledger" ] && [[ "$2" == */TD-* ]] && sleep "$(cat "$FAKE/sleep_ledger")"
  rest="${2#repos/}"; owner="${rest%%/*}"; rest="${rest#*/}"; repo="${rest%%/*}"; path="${rest#*/contents/docs/ledger}"
  d="$FAKE/ledger_${owner}_${repo}${path}"
  [ -f "$FAKE/fail_ledger" ] && [ "${path#/}" = "$(cat "$FAKE/fail_ledger")" ] && { echo "gh: server exploded (HTTP 500)" >&2; exit 1; }
  [ -f "$FAKE/fail_list" ] && [ "$path" = "$(cat "$FAKE/fail_list")" ] && { echo "gh: no listing (HTTP 500)" >&2; exit 1; }
  if [ -d "$d" ]; then
    printf '['; sep=""
    for f in "$d"/*; do [ -e "$f" ] || continue; t=file; [ -d "$f" ] && t=dir; printf '%s{"name":"%s","type":"%s"}' "$sep" "$(basename "$f")" "$t"; sep=,; done
    printf ']\n'; exit 0
  fi
  [ -f "$d" ] && { cat "$d"; exit 0; }
  echo "gh: Not Found (HTTP 404)" >&2; exit 1
fi
echo "gh-shim: unhandled: $*" >&2; exit 64
SHIM
chmod +x "$BIN/gh"
export FAKE
export PATH="$BIN:$PATH"

reset_fake() {
  rm -rf "$FAKE"; mkdir -p "$FAKE"
  echo tester > "$FAKE/login"
  : > "$FAKE/orgs"
  : > "$FAKE/calls.log"
  rm -f "$FILTER"
}
run() { python3 "$NEW" --report --remote 2>/dev/null; }

# --- 1) remote-only repo with a due item appears, due-ordered, in the tier
reset_fake
printf '[{"nameWithOwner":"tester/remoteonly","isArchived":false}]\n' > "$FAKE/list_tester.json"
printf '# board\n\n- [ ] 2026-08-10 (n/a) — remote undated.\n- [ ] 2026-08-10 (n/a) — remote late. Due: %s.\n' "$LATE" > "$FAKE/board_tester_remoteonly.md"
out=$(run)
if echo "$out" | grep -q "== tester/remoteonly (remote-only, pushed state)"; then
  ok "remote-only board renders"; else bad "remote-only board missing"; fi
l_late=$(echo "$out" | grep -n "remote late" | cut -d: -f1)
l_und=$(echo "$out" | grep -n "remote undated" | cut -d: -f1)
if [ -n "$l_late" ] && [ -n "$l_und" ] && [ "$l_late" -lt "$l_und" ]; then
  ok "remote items due-ordered (overdue before undated)"; else bad "remote ordering off ($l_late vs $l_und)"; fi
if echo "$out" | grep -q "1 remote-only board(s)"; then ok "tier header counts boards"; else bad "tier header: $(echo "$out" | grep 'Remote tier')"; fi

# --- 2) remote repo matching a roster entry's origin is deduped out
reset_fake
printf '[{"nameWithOwner":"tester/localrepo","isArchived":false},{"nameWithOwner":"tester/remoteonly","isArchived":false}]\n' > "$FAKE/list_tester.json"
printf '# b\n\n- [ ] 2026-08-10 (n/a) — x.\n' > "$FAKE/board_tester_remoteonly.md"
printf '# b\n\n- [ ] 2026-08-10 (n/a) — should not appear.\n' > "$FAKE/board_tester_localrepo.md"
out=$(run)
if ! echo "$out" | grep -q "== tester/localrepo (remote-only"; then ok "roster-covered repo deduped"; else bad "local repo double-listed"; fi
if grep -q "repos/tester/localrepo/contents" "$FAKE/calls.log"; then bad "deduped repo still probed"; else ok "deduped repo not even probed"; fi

# --- 3) repo without a board (404) dropped silently
reset_fake
printf '[{"nameWithOwner":"tester/noboard","isArchived":false}]\n' > "$FAKE/list_tester.json"
out=$(run)
if ! echo "$out" | grep -q "noboard"; then ok "404 board dropped silently"; else bad "404 repo rendered"; fi
if ! echo "$out" | grep -q "unprobeable"; then ok "404 not counted unprobeable"; else bad "404 counted unprobeable"; fi

# --- 4) archived repo skipped (never probed)
reset_fake
printf '[{"nameWithOwner":"tester/oldstuff","isArchived":true}]\n' > "$FAKE/list_tester.json"
printf '# b\n\n- [ ] 2026-08-10 (n/a) — ghost.\n' > "$FAKE/board_tester_oldstuff.md"
out=$(run)
if ! echo "$out" | grep -q "oldstuff"; then ok "archived repo skipped"; else bad "archived repo rendered"; fi

# --- 5) gh absent -> unavailable-note, local report intact, exit 0
#         PATH stripped to a dir with only python3/coreutils shims — the real gh
#         must be unreachable for subprocess to raise FileNotFoundError.
reset_fake
NOGH="$TMP/nogh"; mkdir -p "$NOGH"
out=$(PATH="$NOGH" "$(command -v python3)" "$NEW" --report --remote 2>/dev/null); rc=$?
if echo "$out" | grep -q "remote tier unavailable (gh not installed)"; then ok "gh-absent note"; else bad "gh-absent: $(echo "$out" | grep '⚠')"; fi
if echo "$out" | grep -q "local item" && [ "$rc" -eq 0 ]; then ok "gh-absent leaves local intact, exit 0"; else bad "local report harmed (rc=$rc)"; fi

# --- 6) unauthenticated (user lookup fails) -> unavailable-note w/ distinct reason
reset_fake
touch "$FAKE/fail_user"
out=$(run)
if echo "$out" | grep -q "remote tier unavailable" && echo "$out" | grep -q "401"; then
  ok "auth failure -> unavailable with reason"; else bad "auth failure note: $(echo "$out" | grep '⚠')"; fi
if echo "$out" | grep -q "local item"; then ok "auth failure leaves local intact"; else bad "local report lost"; fi

# --- 7) hung probe -> budget trips -> incomplete-note
reset_fake
# 3 slow repos: the first two burn the 4.5s budget on 3s+1.5s timeouts, so the
# THIRD is refused outright — that refusal is what sets the exhausted flag.
printf '[{"nameWithOwner":"tester/slow1","isArchived":false},{"nameWithOwner":"tester/slow2","isArchived":false},{"nameWithOwner":"tester/slow3","isArchived":false}]\n' > "$FAKE/list_tester.json"
echo 15 > "$FAKE/sleep_probe"
out=$(ATTENTION_GH_TIMEOUT=3 ATTENTION_GH_BUDGET=4.5 python3 "$NEW" --report --remote 2>/dev/null)
if echo "$out" | grep -q "remote tier incomplete (budget exhausted"; then
  ok "budget exhaustion -> incomplete-note"; else bad "budget: $(echo "$out" | grep '⚠')"; fi

# --- 8) --due-only never runs the remote tier's GitHub discovery. --remote implies --fetch, so
#        its one gh call — this repo's own `pr list` (TD-052) — does happen here; nothing else may.
reset_fake
printf '[{"nameWithOwner":"tester/x","isArchived":false}]\n' > "$FAKE/list_tester.json"
python3 "$NEW" --report --remote --due-only >/dev/null 2>&1
other=$(grep -v '^pr list --state open ' "$FAKE/calls.log" 2>/dev/null)
if [ -z "$other" ] && grep -q '^pr list --state open ' "$FAKE/calls.log"; then ok "--due-only: TD-052's own pr list, and no discovery gh call"
else bad "--due-only gh calls: $(cat "$FAKE/calls.log")"; fi

# --- 9) --remote without --report errors, matching --fetch's contract
if python3 "$NEW" --remote >/dev/null 2>&1; then bad "--remote alone did not error"; else ok "--remote requires --report"; fi

# --- 10) per-repo 403/500 -> unprobeable-note, NOT a silent drop
reset_fake
printf '[{"nameWithOwner":"tester/secret","isArchived":false},{"nameWithOwner":"tester/broken","isArchived":false}]\n' > "$FAKE/list_tester.json"
touch "$FAKE/http403_tester_secret" "$FAKE/http500_tester_broken"
out=$(run)
if echo "$out" | grep -q "2 repo(s) unprobeable (first: tester/broken:"; then
  ok "403/500 surface as unprobeable"; else bad "unprobeable note: $(echo "$out" | grep '⚠')"; fi

# --- 11) --remote --board X dedups against X's origin, no registry read
reset_fake
printf '[{"nameWithOwner":"tester/localrepo","isArchived":false}]\n' > "$FAKE/list_tester.json"
printf '# b\n\n- [ ] 2026-08-10 (n/a) — nope.\n' > "$FAKE/board_tester_localrepo.md"
out=$(python3 "$NEW" --report --remote --board "$R1/docs/user_attention.md" 2>/dev/null)
if ! echo "$out" | grep -q "== tester/localrepo (remote-only"; then
  ok "--board repo's origin dedups remote twin"; else bad "--board dedup failed"; fi

# --- 12) repo list at exactly the limit -> truncation warning
reset_fake
printf '[{"nameWithOwner":"tester/a","isArchived":false},{"nameWithOwner":"tester/b","isArchived":false},{"nameWithOwner":"tester/c","isArchived":false}]\n' > "$FAKE/list_tester.json"
out=$(ATTENTION_GH_LIST_LIMIT=3 python3 "$NEW" --report --remote 2>/dev/null)
if echo "$out" | grep -q "repo list truncated at 3 for tester"; then ok "truncation warns"; else bad "no truncation warning"; fi

# --- 13) filter file with owner/repo probes directly — discovery never runs
reset_fake
printf 'tester/handpicked\n' > "$FILTER"
printf '# b\n\n- [ ] 2026-08-10 (n/a) — picked.\n' > "$FAKE/board_tester_handpicked.md"
out=$(run)
if echo "$out" | grep -q "== tester/handpicked"; then ok "filter owner/repo entry probed"; else bad "filter entry not probed"; fi
if ! grep -q "repo list" "$FAKE/calls.log" && ! grep -q "api user " "$FAKE/calls.log"; then
  ok "filter skips discovery entirely"; else bad "filter still ran discovery: $(cat "$FAKE/calls.log")"; fi

# --- 14) filter file present but empty -> full discovery (D1 as amended)
reset_fake
printf '# just a comment\n\n' > "$FILTER"
printf '[{"nameWithOwner":"tester/viadiscovery","isArchived":false}]\n' > "$FAKE/list_tester.json"
printf '# b\n\n- [ ] 2026-08-10 (n/a) — found.\n' > "$FAKE/board_tester_viadiscovery.md"
out=$(run)
if echo "$out" | grep -q "== tester/viadiscovery"; then ok "empty filter -> full scan"; else bad "empty filter blocked scan"; fi

# --- 15) org listing fails -> partial coverage with note, user repos still scanned
reset_fake
touch "$FAKE/fail_orgs"
printf '[{"nameWithOwner":"tester/mine","isArchived":false}]\n' > "$FAKE/list_tester.json"
printf '# b\n\n- [ ] 2026-08-10 (n/a) — mine.\n' > "$FAKE/board_tester_mine.md"
out=$(run)
if echo "$out" | grep -q "org discovery failed" && echo "$out" | grep -q "== tester/mine"; then
  ok "org failure degrades to partial + note"; else bad "org partial: $(echo "$out" | grep '⚠')"; fi

# --- 16) filter with a bare owner scans that owner only (no user/orgs discovery)
reset_fake
printf 'someorg\n' > "$FILTER"
printf '[{"nameWithOwner":"someorg/theirs","isArchived":false}]\n' > "$FAKE/list_someorg.json"
printf '# b\n\n- [ ] 2026-08-10 (n/a) — theirs.\n' > "$FAKE/board_someorg_theirs.md"
out=$(run)
if echo "$out" | grep -q "== someorg/theirs" && ! grep -q "api user " "$FAKE/calls.log"; then
  ok "owner filter scans that owner only"; else bad "owner filter: $(cat "$FAKE/calls.log")"; fi

# --- v3.0 (TD-263): a remote v3 board — its stub read, its directory listed through the forge, its items shown
reset_fake
printf '[{"nameWithOwner":"tester/remotev3","isArchived":false}]\n' > "$FAKE/list_tester.json"
PYTHONPATH="$ROOT/files/scripts" python3 -c 'import ledgerboard as LB; print(LB.board_stub("board", "user_attention"), end="")' > "$FAKE/board_tester_remotev3.md"
VD="$FAKE/dir_tester_remotev3"; mkdir -p "$VD"
printf '# board\n\nLedgerboard: 3\n' > "$VD/README.md"
L="$TMP/v3local/docs"; mkdir -p "$L/user_attention"; cp "$VD/README.md" "$L/user_attention/"; cp "$FAKE/board_tester_remotev3.md" "$L/user_attention.md"
(cd "$ROOT/files/scripts" && python3 -m ledgerboard.board add --board "$L/user_attention.md" --kind act --text "remote v3 late." --due "$LATE" >/dev/null)
cp "$L"/user_attention/*.md "$VD/"
out=$(run)
if echo "$out" | grep -q "== tester/remotev3 (remote-only, pushed state)" && echo "$out" | grep -q "remote v3 late\." \
   && ! echo "$out" | grep -A3 "tester/remotev3" | grep -q "not read"; then
  ok "remote v3 board: its directory listed and read through the forge"; else bad "remote v3 board: $out"; fi
rm -rf "$VD"; mkdir -p "$TMP/emptyv3"   # a forge that lists no directory: the stub alone, said, never an empty board
out=$(run)
echo "$out" | grep -A2 "tester/remotev3" | grep -q "not read: stub" && ok "remote v3 board whose directory cannot be listed: said" \
  || bad "remote v3 unlisted: $(echo "$out" | grep -A2 remotev3)"

# --- TD-434: a moved repo's ledger (Ledgerboard: 4), read through the forge
mkled() { # $1 key, $2 the format: a ledger with a question 3 days late, a step with no day, one put off, one archived
  local d="$FAKE/ledger_$1"; mkdir -p "$d/archive" "$d/unnumbered"
  printf '# Ledger\n\nLedgerboard: %s\nPeople: Alex\n' "$2" > "$d/README.md"
  local q='**Ask:** %s?\n\n**Answers:** Go (default) — I will go | No — I will stop\n\n**Lifts:** Go\n\n'
  local h='## %s: t\n\n**Priority:** High\n**Type:** debt\n**Added:** 2026-01-01\n**Status:** Open\n**Blocked by:** %s (Alex)\n%s\n**Why:** x.\n\n'
  { printf "$h" TD-001 decision "**Due:** $LATE"$'\n'; printf "$q" "late-question"; } > "$d/TD-001.md"
  { printf "$h" TD-002 step ""; printf '**Last step:** the-step.\n'; } > "$d/TD-002.md"
  { printf "$h" TD-003 decision "**Asks again:** $(date -d '9 days' +%F)"$'\n'; printf "$q" "put-off"; } > "$d/TD-003.md"
  { printf "$h" X decision ""; printf "$q" "no-number-yet"; } | sed '1s/X: //' > "$d/unnumbered/$LATE-0a1b2c3d.md"
  echo gone > "$d/archive/TD-009.md"
}
list() { local s="" r; printf '['; for r in "$@"; do printf '%s{"nameWithOwner":"tester/%s","isArchived":false}' "$s" "$r"; s=,; done; printf ']\n'; }
reset_fake; list gone moved plain > "$FAKE/list_tester.json"
mkled tester_moved 4; mkled tester_plain 3
out=$(run)
grep -q "== tester/moved (remote-only, pushed state)" <<< "$out" && grep -q "TD-001 (question for Alex · 3d overdue · High) late-question?" <<< "$out" \
  && grep -q "TD-002 (step for Alex · High) the-step" <<< "$out" && grep -q "no-number-yet" <<< "$out" && grep -q "1 more on the ledger put off" <<< "$out" \
  && ! grep -q "ledger not read" <<< "$out" && ok "a moved remote repo with no board: named, with what waits there" || bad "remote moved: $out"
grep -q "0 remote-only board(s) and 1 moved ledger(s) across 3 repo(s) probed" <<< "$out" && ok "the tier's header counts it" || bad "remote header: $out"
! grep -q "tester/plain" <<< "$out" && ! grep -qE "tester/plain/contents/docs/ledger($|/TD)|ledger/archive" "$FAKE/calls.log" \
  && ok "a repo that has not moved costs the README's call alone, and no archive is read" || bad "remote calls: $(cat "$FAKE/calls.log")"
printf '# b\n\n- [ ] 2026-08-10 (n/a) — a-note.\n' > "$FAKE/board_tester_moved.md"; out=$(run)
grep -q "a-note" <<< "$out" && grep -q "late-question" <<< "$out" && [ "$(grep -c '== tester/moved' <<< "$out")" = 1 ] && ok "...with a board of notes: one section, both" || bad "remote both: $out"
rm "$FAKE/board_tester_moved.md"; echo TD-002.md > "$FAKE/fail_ledger"; out=$(run)
grep -q "ledger not read, or not all of it.*1 of 4 entries not read (first: docs/ledger/TD-002.md: .*HTTP 500" <<< "$out" && grep -q "late-question" <<< "$out" \
  && ok "an entry that cannot be read is said, and the rest is shown" || bad "remote partial: $out"
echo README.md > "$FAKE/fail_ledger"; out=$(run)
grep -q "⚠ ledger not read in 3 repo(s).*tester/gone, tester/moved, tester/plain (gh: server exploded (HTTP 500))" <<< "$out" && ok "a README that cannot be read: each repo is named, never passed by" || bad "remote readme: $out"
rm "$FAKE/fail_ledger"; printf '\377\376' > "$FAKE/ledger_tester_moved/TD-002.md"; out=$(run)
grep -q "TD-002.md: not UTF-8 text" <<< "$out" && grep -q "late-question" <<< "$out" && ok "a file that is not text is named, and ends nothing" || bad "remote bytes: $out"
mkled tester_moved 4
: > "$FAKE/fail_list"; out=$(run); grep -A1 "== tester/moved" <<< "$out" | grep -q "ledger not read.*no listing (HTTP 500)" && ok "a ledger whose entries cannot be listed is named" || bad "remote list: $out"
echo /unnumbered > "$FAKE/fail_list"; out=$(run); grep -q "ledger not read.*docs/ledger/unnumbered/ not listed: .*no listing" <<< "$out" && grep -q "late-question" <<< "$out" \
  && ok "...and so are files with no number that cannot be" || bad "remote unnumbered list: $out"
rm "$FAKE/fail_list"; printf '## not closed <!-- x\n' > "$FAKE/ledger_tester_moved/TD-004.md"; out=$(run)
grep -q "ledger not read.*TD-004.md: an HTML comment is not closed" <<< "$out" && grep -q "late-question" <<< "$out" && ok "a malformed entry is named" || bad "remote malformed: $out"
rm "$FAKE/ledger_tester_moved/TD-004.md"; mkdir -p "$TMP/part"
cp -R "$ROOT/files/scripts/nudge_user_attention.py" "$ROOT/files/scripts/entry_id.py" "$ROOT/files/scripts/forge.py" "$ROOT/files/scripts/ledgerboard" "$TMP/part/"
out=$(python3 "$TMP/part/nudge_user_attention.py" --report --remote 2>/dev/null)
grep -A1 "== tester/moved" <<< "$out" | grep -q "ledger not read.*ModuleNotFoundError" && ok "an install without the reader names the ledger as not read" || bad "remote no module: $out"
touch "$FAKE/http403_tester_moved"; out=$(run)
grep -q "⚠ ledger not read in 1 repo(s).*tester/moved (gh: Must have push access" <<< "$out" && ok "a repo that did not answer for its board is named too" || bad "remote 403: $out"
rm "$FAKE/http403_tester_moved"; mkled tester_moved 9; out=$(run)
grep -A1 "== tester/moved" <<< "$out" | grep -q "ledger not read.*newer than this" && ok "a ledger in a newer format is named as not read" || bad "remote newer: $out"
printf '# L\n\nLedgerboard: 4\nPeople: Alex\n' > "$FAKE/ledger_tester_moved/README.md"; rm "$FAKE"/ledger_tester_moved/TD-*.md "$FAKE"/ledger_tester_moved/unnumbered/*
out=$(run); grep -A1 "== tester/moved" <<< "$out" | grep -qxF "  (nothing on its ledger waits on the person)" && ok "a moved ledger with nothing waiting says so" || bad "remote empty: $out"
# the budget: the smallest ledger is read first, and what it does not reach is named
reset_fake; list aa-large zz-small > "$FAKE/list_tester.json"; mkled tester_aa-large 4; mkled tester_zz-small 4; rm "$FAKE"/ledger_tester_zz-small/TD-00[23].md
for i in $(seq 100 160); do sed "s/TD-001/TD-$i/" "$FAKE/ledger_tester_aa-large/TD-001.md" > "$FAKE/ledger_tester_aa-large/TD-$i.md"; done
echo 0.4 > "$FAKE/sleep_ledger"; out=$(ATTENTION_GH_BUDGET=10 run)
grep -A3 "== tester/zz-small" <<< "$out" | grep -q "late-question" && grep -A1 "== tester/aa-large" <<< "$out" | grep -q "ledger not read, or not all of it.* of 65 entries not read (first: " \
  && ok "the budget: the smallest ledger first, and the large one says how much was not read" || bad "remote budget: $(cut -c1-300 <<< "$out" | head -40)"
out=$(ATTENTION_GH_BUDGET=0 run); grep -q "remote tier unavailable" <<< "$out" && ok "no budget at all: the tier says it is unavailable" || bad "remote no budget: $out"
printf 'tester/aa-large\ntester/zz-small\n' > "$FILTER"; out=$(ATTENTION_GH_BUDGET=0 run)
grep -q "⚠ ledger not read in 2 repo(s).*tester/aa-large, tester/zz-small (budget exhausted)" <<< "$out" && ok "a repo the budget did not reach is named as not read" || bad "remote unreached: $out"

echo; echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
