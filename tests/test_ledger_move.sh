#!/usr/bin/env bash
# TD-200: `ledger.py archive`, `reopen` and `renumber` move an entry, or rename one, as one command
# (archive and reopen through ledgerboard's plan_archive/plan_reopen, TD-216; the dates the UTC day).
# Asserts: archive writes the archived form (Status, the Fix replaced by **Resolved:**) and moves the
# file to archive/ (staged as git mv stages it; the archive/ made when none exists), its relative links
# rewritten one level down, a link to it from another ledger file repointed and staged, one from outside
# the ledger named; reopen moves it back, links one level up; --dropped archives as Dropped and is
# refused while an entry is Blocked by it;
# archiving again leaves one **Resolved:** section; --what-was-done writes the summary and its Log line (TD-431), beside --superseded-by too (TD-521); --superseded-by keeps the Fix; a parent with an open
# part is refused, as is an archived entry archived again or an open one reopened; renumber takes its id
# from the counter, moves the file, rewrites its dependents' Blocked by and Part of (in ledger/ and
# archive/) and the rank file,
# writes the take's nonce as Id take (TD-188), and names a reference in prose; an entry canonical() refuses, or a flag
# the gate would fail (TD-543), stops it before any take, writing nothing; an archived entry is not renumbered, and an id of number 0
# is a usage error (TD-389); none of the three commits.
# Offline: origin is a local bare repo, the roster a temp dir; HOME/XDG are temp dirs.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LEDGER_PY="$DC/files/scripts/ledger.py"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset CLAUDE_CODE_REMOTE CADENCE_FORGE
export CLAUDE_CODE_SESSION_ID=fixture-session LEDGER_IDS_RACE_SECONDS=20
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
TODAY=$(date -u +%F)   # the writer's day is the UTC one (TD-216)

# A v2 ledger: TD-001 (links to TD-004 and a doc), TD-003 a parent with TD-004 Part of it,
# TD-004 Blocked by TD-001, TD-005 a field twice; TD-002 archived; TD-001 ranked.
mkrepo() {  # $1 origin dir, $2 clone dir
  rm -rf "$1" "$2" "$TMP/seed"; git init -q --bare -b main "$1"
  git init -q -b main "$TMP/seed"; local L="$TMP/seed/docs/ledger"; mkdir -p "$L/archive" "$TMP/seed/docs/plans"
  printf '# Ledger\n\nLedgerboard: 2\n' > "$L/README.md"
  printf 'a plan\n' > "$TMP/seed/docs/plans/p.md"
  printf 'see [one](../ledger/TD-001.md)\n' > "$TMP/seed/docs/plans/r.md"
  printf '## TD-001: one\n\n**Priority:** Low\n**Status:** Open\n\n**Why:** see [four](TD-004.md) and [the plan](../plans/p.md).\n\n**Fix:** do it.\n\n**Done when** done.\n' > "$L/TD-001.md"
  printf '## TD-002: archived\n\n**Priority:** Low\n**Status:** Resolved %s\n\n**Why:** a fixture.\n\n**Resolved:** %s\n' \
    "$TODAY" "$TODAY" > "$L/archive/TD-002.md"
  printf '## TD-003: parent\n\n**Priority:** Low\n**Status:** Open\n\n**Why:** a parent, after [one](TD-001.md).\n' > "$L/TD-003.md"
  printf '## TD-007: archived part\n\n**Priority:** Low\n**Status:** Resolved %s\n**Part of:** TD-003\n\n**Why:** a fixture.\n\n**Resolved:** %s\n' \
    "$TODAY" "$TODAY" > "$L/archive/TD-007.md"
  printf '## TD-004: part\n\n**Priority:** Low\n**Status:** Open\n**Blocked by:** TD-001\n**Part of:** TD-003\n\n**Why:** a part.\n' > "$L/TD-004.md"
  printf '## TD-005: five\n\n**Priority:** Low\n**Priority:** High\n**Status:** Open\n**Blocked by:** TD-003\n\n**Why:** twice.\n' > "$L/TD-005.md"
  printf '# rank\nTD-001: m\nTD-004: n\n' > "$L/rank.yml"
  git -C "$TMP/seed" add -A; git -C "$TMP/seed" commit -qm seed
  git -C "$TMP/seed" push -q "$1" main; rm -rf "$TMP/seed"
  git clone -q "$1" "$2"
}
O="$TMP/o"; W="$TMP/w"; mkrepo "$O" "$W"
L="$W/docs/ledger"
lp() { (cd "$W" && python3 "$LEDGER_PY" "$@"); }
head_is() { [ "$(git -C "$W" rev-parse HEAD)" = "$(git -C "$W" rev-parse origin/main)" ]; }

# --- 1) archive: the archived form, the file git-mv'd, its links one level down.
out=$(lp archive TD-001 --why "built it" --pr 7 --pointer "tests/x.sh" 2>"$TMP/err"); rc=$?
f="$L/archive/TD-001.md"
if [ $rc -eq 0 ] && [ "$out" = "$f" ] && [ ! -e "$L/TD-001.md" ] \
   && grep -qx "\*\*Status:\*\* Resolved $TODAY" "$f" && grep -qx -- "- $TODAY: archived: Resolved — built it" "$f" \
   && grep -qx "\*\*Resolved:\*\* $TODAY (PR #7) — tests/x.sh" "$f" && ! grep -q '^\*\*Fix' "$f" \
   && grep -q '(\.\./TD-004\.md)' "$f" && grep -q '(\.\./\.\./plans/p\.md)' "$f" \
   && grep -q '(archive/TD-001\.md)' "$L/TD-003.md" \
   && git -C "$W" diff --quiet && [ "$(git -C "$W" diff --cached --name-only --no-renames | LC_ALL=C sort | tr '\n' ' ')" = "docs/ledger/TD-001.md docs/ledger/TD-003.md docs/ledger/archive/TD-001.md " ] \
   && grep -q 'check — a link to the moved file.*plans/r.md' "$TMP/err" && ! grep -q 'check — .*TD-003.md' "$TMP/err"; then
  ok "archive writes the archived form, rewrites its links for archive/, repoints a ledger link to it, stages the move, and names an outside link"
else
  bad "archive (rc=$rc) out=$out: $(cat "$TMP/err") $(cat "$f" 2>/dev/null) [$(git -C "$W" status --porcelain)]"
fi
head_is && ok "archive commits nothing" || bad "archive committed"
lp archive TD-001 --why x >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 2 ] && grep -q 'archived already' "$TMP/err" && ok "an archived entry is not archived again" || bad "re-archive (rc=$rc): $(cat "$TMP/err")"

# --- 2) reopen: moved back, links one level up; archive again keeps one Resolved section.
out=$(lp reopen TD-001 --why "it came back" 2>"$TMP/err"); rc=$?
f="$L/TD-001.md"
if [ $rc -eq 0 ] && [ "$out" = "$f" ] && [ ! -e "$L/archive/TD-001.md" ] \
   && grep -qx "\*\*Status:\*\* Open" "$f" && grep -qx -- "- $TODAY: reopened — it came back" "$f" \
   && grep -q '(TD-004\.md)' "$f" && grep -q '(\.\./plans/p\.md)' "$f" && grep -q 'edit TD-001 --section Fix' "$TMP/err"; then
  ok "reopen writes the reopened Status, moves the file back with its links, and names the next step"
else
  bad "reopen (rc=$rc) out=$out: $(cat "$TMP/err") $(cat "$f" 2>/dev/null)"
fi
lp reopen TD-001 --why x >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 2 ] && grep -q 'is open' "$TMP/err" && ok "an open entry is not reopened" || bad "reopen open (rc=$rc): $(cat "$TMP/err")"
lp archive TD-001 --why "built again" --pr 8 >/dev/null 2>"$TMP/err"; rc=$?
f="$L/archive/TD-001.md"
[ $rc -eq 0 ] && [ "$(grep -c '^\*\*Resolved:\*\*' "$f")" = 1 ] && grep -qx "\*\*Resolved:\*\* $TODAY (PR #8)" "$f" \
  && ok "archive, reopen, archive leaves one **Resolved:** section" || bad "re-archive (rc=$rc): $(cat "$TMP/err") $(cat "$f")"
c=$(lp --check 2>&1) && ok "the ledger passes --check after the moves" || bad "check: $c"

# --- 3) Refusals: a parent with an open part; a bad PR; nothing written.
cp "$L/TD-003.md" "$TMP/td3"
lp archive TD-003 --why "done" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && grep -q 'TD-004' "$TMP/err" && grep -q 'Part of' "$TMP/err" && cmp -s "$L/TD-003.md" "$TMP/td3" \
  && [ ! -e "$L/archive/TD-003.md" ] && ok "archiving a parent with an open part is refused, writing nothing" \
  || bad "open part (rc=$rc): $(cat "$TMP/err")"
lp archive TD-003 --why "done" --superseded-by TD-003 >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && cmp -s "$L/TD-003.md" "$TMP/td3" && ok "superseded by itself is refused" || bad "self-supersede (rc=$rc)"
lp archive TD-099 --why x >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 2 ] && grep -q 'in neither' "$TMP/err" && ok "an unknown id exits 2" || bad "unknown (rc=$rc)"

# --- 4) renumber: a dependent canonical() refuses (TD-005 names TD-003) stops it before any take.
git -C "$W" add -A; git -C "$W" commit -qm moves; git -C "$W" push -q origin HEAD:main
ctr() { git -C "$O" rev-parse -q --verify refs/heads/cadence/ledger-ids || echo none; }
before=$(ctr)
lp renumber TD-003 >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && grep -q 'TD-005' "$TMP/err" && [ -e "$L/TD-003.md" ] && [ -z "$(git -C "$W" status --porcelain)" ] \
  && [ "$before" = "$(ctr)" ] && ok "a dependent canonical() refuses stops the renumber before any take, writing nothing" \
  || bad "refused dependent (rc=$rc): $(cat "$TMP/err") $(git -C "$W" status --porcelain)"
# ... and so does a flag this script reads and the package's writer does not, a wait in prose the entry brings under its new id (TD-543)
printf '## TD-006: six\n\n**Priority:** Low\n**Stage:** next, waits on TD-005 first\n**Status:** Open\n\n**Why:** a fixture.\n' > "$L/TD-006.md"
git -C "$W" add -A; git -C "$W" commit -qm waits; git -C "$W" push -q origin HEAD:main
lp renumber TD-006 >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && grep -q 'no id was taken and nothing was written' "$TMP/err" && [ -e "$L/TD-006.md" ] && [ -z "$(git -C "$W" status --porcelain)" ] \
  && [ "$before" = "$(ctr)" ] && ok "a flag the gate would fail stops the renumber before any take, writing nothing" \
  || bad "refused flag (rc=$rc): $(cat "$TMP/err") $(git -C "$W" status --porcelain)"
git -C "$W" rm -q docs/ledger/TD-006.md; git -C "$W" commit -qm "no six"; git -C "$W" push -q origin HEAD:main

# --- 5) renumber: the counter's id, the file moved, dependents and the rank rewritten, prose named.
printf '## TD-005: five\n\n**Priority:** High\n**Status:** Open\n**Blocked by:** TD-003\n\n**Why:** fixed.\n' > "$L/TD-005.md"
printf 'TD-003 is the parent.\n' > "$W/docs/plans/q.md"
git -C "$W" add -A; git -C "$W" commit -qm fixed; git -C "$W" push -q origin HEAD:main
out=$(lp renumber TD-003 2>"$TMP/err"); rc=$?
n="$L/TD-008.md"; N8=$(git -C "$O" log -1 --format=%b refs/heads/cadence/ledger-ids | sed -n 's/^take: //p')
if [ $rc -eq 0 ] && [ "$(head -1 <<<"$out")" = "$n" ] && [ ! -e "$L/TD-003.md" ] \
   && head -1 "$n" | grep -qx '## TD-008: parent' && [ ${#N8} -eq 32 ] && grep -qx "\*\*Id take:\*\* $N8" "$n" && ! grep -q 'Taken by' "$n" \
   && grep -qx '\*\*Part of:\*\* TD-008' "$L/TD-004.md" && grep -qx '\*\*Blocked by:\*\* TD-008' "$L/TD-005.md" \
   && grep -qx '\*\*Part of:\*\* TD-008' "$L/archive/TD-007.md" \
   && grep -q 'plans/q.md' "$TMP/err"; then
  ok "renumber takes the counter's id, moves the file, writes its take's nonce as Id take, rewrites Part of and Blocked by in ledger/ and archive/, names prose"
else
  bad "renumber (rc=$rc) out=$out: $(cat "$TMP/err") $(ls "$L")"
fi
[ -z "$(git -C "$W" log origin/main..HEAD --oneline)" ] && ok "renumber commits nothing" || bad "renumber committed"
c=$(lp --check 2>&1) && ok "the ledger passes --check after the renumber" || bad "check after renumber: $c"
git -C "$W" add -A; git -C "$W" commit -qm renum; git -C "$W" push -q origin HEAD:main

# The rank file: TD-004 renumbered keeps its key under the new id; an archived entry is not renumbered.
out=$(lp renumber TD-004 2>"$TMP/err"); rc=$?
nid=$(basename "$(head -1 <<<"$out")" .md)
grep -q '^\*\*Id take:\*\* ' "$L/$nid.md" && ! grep -q 'Taken by' "$L/$nid.md" \
  && ok "renumber writes the new take's Id take and no Taken by (retired at v3.0)" || bad "stale Taken by: $(cat "$L/$nid.md")"
[ $rc -eq 0 ] && [ "$nid" != TD-004 ] && grep -qx "$nid: n" "$L/rank.yml" && ! grep -q '^TD-004:' "$L/rank.yml" \
  && grep -qx 'TD-001: m' "$L/rank.yml" && ok "renumber moves the id's rank line, keeping its key" \
  || bad "rank (rc=$rc) out=$out: $(cat "$TMP/err") $(cat "$L/rank.yml")"
git -C "$W" add -A; git -C "$W" commit -qm renum2; git -C "$W" push -q origin HEAD:main
before=$(ctr)
lp renumber TD-001 >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 2 ] && [ "$before" = "$(ctr)" ] && grep -q 'an archived entry is not renumbered' "$TMP/err" && [ -e "$L/archive/TD-001.md" ] \
  && ok "an archived entry is not renumbered: the package's writer refuses it, before any take" || bad "archived renumber (rc=$rc): $(cat "$TMP/err")"
lp renumber TD-005 TD-002 >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 2 ] && grep -q 'already' "$TMP/err" && ok "renumbering onto an id the ledger holds is refused" || bad "onto held (rc=$rc): $(cat "$TMP/err")"
# An id of number 0, new or old, is a usage error that names it, before any take (TD-389).
for args in "TD-005 TD-000" "TD-000" "TD-000 TD-900"; do
  # shellcheck disable=SC2086
  lp renumber $args >/dev/null 2>"$TMP/err"; rc=$?
  [ $rc -eq 2 ] && grep -q "id is TD-n, n from 1, not 'TD-000'" "$TMP/err" && ! grep -q Traceback "$TMP/err" && [ "$before" = "$(ctr)" ] \
    && ok "renumber $args is a usage error naming TD-000, not a traceback" || bad "renumber $args (rc=$rc): $(cat "$TMP/err")"
done

# --- 6) A ledger with nothing archived has no archive/ in git: archive makes it.
rm -rf "$TMP/o3" "$TMP/w3" "$TMP/seed"; git init -q --bare -b main "$TMP/o3"; git init -q -b main "$TMP/seed"
mkdir -p "$TMP/seed/docs/ledger"; printf '# Ledger\n\nLedgerboard: 2\n' > "$TMP/seed/docs/ledger/README.md"
printf '## TD-001: one\n\n**Priority:** Low\n**Status:** Open\n\n**Why:** a fixture.\n' > "$TMP/seed/docs/ledger/TD-001.md"
git -C "$TMP/seed" add -A; git -C "$TMP/seed" commit -qm seed; git -C "$TMP/seed" push -q "$TMP/o3" main; git clone -q "$TMP/o3" "$TMP/w3"
out=$( (cd "$TMP/w3" && python3 "$LEDGER_PY" archive TD-001 --why done) 2>"$TMP/err"); rc=$?
[ $rc -eq 0 ] && [ -e "$TMP/w3/docs/ledger/archive/TD-001.md" ] && [ ! -e "$TMP/w3/docs/ledger/TD-001.md" ] \
  && grep -q '^\*\*Status:\*\* Resolved' "$TMP/w3/docs/ledger/archive/TD-001.md" \
  && ok "archive makes the archive/ a ledger with nothing archived lacks" || bad "no archive/ (rc=$rc): $(cat "$TMP/err")"

# --- 7) --dropped (TD-216, the package's archive): refused while an entry is Blocked by it; else archived Dropped.
rm -rf "$TMP/o4" "$TMP/w4" "$TMP/seed"; git init -q --bare -b main "$TMP/o4"; git init -q -b main "$TMP/seed"
L4="$TMP/seed/docs/ledger"; mkdir -p "$L4"; printf '# Ledger\n\nLedgerboard: 2\n' > "$L4/README.md"
printf '## TD-001: one\n\n**Priority:** Low\n**Status:** Open\n\n**Why:** a fixture.\n' > "$L4/TD-001.md"
printf '## TD-002: two\n\n**Priority:** Low\n**Status:** Open\n**Blocked by:** TD-001\n\n**Why:** a fixture.\n' > "$L4/TD-002.md"
git -C "$TMP/seed" add -A; git -C "$TMP/seed" commit -qm seed; git -C "$TMP/seed" push -q "$TMP/o4" main; git clone -q "$TMP/o4" "$TMP/w4"
L4="$TMP/w4/docs/ledger"
(cd "$TMP/w4" && python3 "$LEDGER_PY" archive TD-001 --why "not worth it" --dropped) >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && grep -q 'TD-002' "$TMP/err" && [ -e "$L4/TD-001.md" ] && [ ! -e "$L4/archive/TD-001.md" ] \
  && ok "--dropped is refused while an entry is Blocked by it, writing nothing" || bad "dropped blocker (rc=$rc): $(cat "$TMP/err")"
(cd "$TMP/w4" && python3 "$LEDGER_PY" archive TD-002 --why "not worth it" --dropped) >/dev/null 2>"$TMP/err"; rc=$?
f="$L4/archive/TD-002.md"
[ $rc -eq 0 ] && grep -q '^\*\*Status:\*\* Dropped' "$f" && [ ! -e "$L4/TD-002.md" ] \
  && ok "--dropped archives the entry Dropped" || bad "dropped (rc=$rc): $(cat "$TMP/err") $(cat "$f" 2>/dev/null)"
(cd "$TMP/w4" && python3 "$LEDGER_PY" archive TD-001 --why x --dropped --superseded-by TD-002) >/dev/null 2>&1; rc=$?
[ $rc -eq 2 ] && ok "--dropped and --superseded-by together are a usage error" || bad "dropped+superseded (rc=$rc)"

# --- 8) archive --what-was-done (TD-431): the section and the Log line that dates it, in the archive's one write; each
# refusal writes nothing; with no option the archived file is what it was.
rm -rf "$TMP/o5" "$TMP/w5" "$TMP/seed"; git init -q --bare -b main "$TMP/o5"; git init -q -b main "$TMP/seed"
L5="$TMP/seed/docs/ledger"; mkdir -p "$L5"; printf '# Ledger\n\nLedgerboard: 2\n' > "$L5/README.md"
for n in 1 2 3 4 5; do printf '## TD-00%s: entry %s\n\n**Priority:** Low\n**Status:** Open\n\n**Why:** the reason.\n\n**Fix:** do it.\n' $n $n > "$L5/TD-00$n.md"; done
printf '\n**What was done:** old words.\n' | tee -a "$L5/TD-003.md" >> "$L5/TD-005.md"
git -C "$TMP/seed" add -A; git -C "$TMP/seed" commit -qm seed; git -C "$TMP/seed" push -q "$TMP/o5" main; git clone -q "$TMP/o5" "$TMP/w5"
L5="$TMP/w5/docs/ledger"; A5="$L5/archive"
l5() { (cd "$TMP/w5" && python3 "$LEDGER_PY" "$@"); }
summarized() {  # <file> <the section's first line>: its Why, section, Resolved line and both Log lines, the section once
  grep -qxF '**Why:** the reason.' "$1" && grep -qxF "**What was done:** $2" "$1" && [ "$(grep -c '^\*\*What was done:' "$1")" = 1 ] \
    && grep -qx "\*\*Resolved:\*\* $TODAY (PR #7) — tests/x.sh" "$1" && grep -qx -- "- $TODAY: archived: Resolved — built it" "$1" \
    && grep -qx -- "- $TODAY: what was done written" "$1"; }
arch5() { l5 archive "$1" --why "built it" --pr 7 --pointer tests/x.sh "${@:2}" 2>"$TMP/err"; }
printf 'A basket follows the shopper.\n\nNot done: the old baskets, which TD-004 has.\n' > "$TMP/done.md"
arch5 TD-001 --what-was-done "$TMP/done.md" >/dev/null; rc=$?
[ $rc -eq 0 ] && summarized "$A5/TD-001.md" 'A basket follows the shopper.' && grep -qxF 'Not done: the old baskets, which TD-004 has.' "$A5/TD-001.md" \
  && [ ! -e "$L5/TD-001.md" ] && git -C "$TMP/w5" diff --quiet \
  && ok "archive --what-was-done FILE writes the section, its Not done: paragraph and its Log line with the archive" \
  || bad "what-was-done file (rc=$rc): $(cat "$TMP/err") $(cat "$A5/TD-001.md" 2>/dev/null)"
python3 -c 'print(" ".join(["word"] * 90))' > "$TMP/90"; python3 -c 'print(" ".join(["word"] * 91))' > "$TMP/91"
arch5 TD-002 --what-was-done - < "$TMP/90" >/dev/null; rc=$?
[ $rc -eq 0 ] && summarized "$A5/TD-002.md" "$(cat "$TMP/90")" && ok "archive --what-was-done - reads standard input, and 90 words are kept" \
  || bad "what-was-done stdin (rc=$rc): $(cat "$TMP/err")"
cp "$L5/TD-003.md" "$TMP/td3"; : > "$TMP/none"; printf ' \n\n' > "$TMP/blank"
nothing5() {  # <label> <words the refusal says> <archive args…>
  arch5 TD-003 "${@:3}" >/dev/null; rc=$?
  [ $rc -eq 2 ] && grep -qF -- "$2" "$TMP/err" && ! grep -q Traceback "$TMP/err" && cmp -s "$L5/TD-003.md" "$TMP/td3" && [ ! -e "$A5/TD-003.md" ] \
    && ok "archive --what-was-done: $1 is refused, writing nothing" || bad "$1 (rc=$rc): $(cat "$TMP/err")"; }
nothing5 "an empty text" "is empty" --what-was-done "$TMP/none"
nothing5 "a text of white space" "is empty" --what-was-done "$TMP/blank"
nothing5 "a text of 91 words" "is 91 words" --what-was-done "$TMP/91"
nothing5 "a file that cannot be read" "cannot read" --what-was-done "$TMP/no-such"
nothing5 "the option beside --dropped" "not with --dropped" --dropped --what-was-done "$TMP/done.md"
printf 'New words.\n\n**Fix:** a section of its own.\n' > "$TMP/lead"
arch5 TD-003 --what-was-done "$TMP/lead" >/dev/null; rc=$?
[ $rc -eq 1 ] && grep -q 'nothing was written' "$TMP/err" && cmp -s "$L5/TD-003.md" "$TMP/td3" && [ ! -e "$A5/TD-003.md" ] \
  && ok "words that would open another section are the writer's to refuse, writing nothing" || bad "a lead in the words (rc=$rc): $(cat "$TMP/err")"
printf 'New words.\n**Status:** Dropped\n' > "$TMP/glued"
arch5 TD-003 --what-was-done "$TMP/glued" >/dev/null; rc=$?
[ $rc -eq 1 ] && grep -q 'glued' "$TMP/err" && cmp -s "$L5/TD-003.md" "$TMP/td3" && [ ! -e "$A5/TD-003.md" ] \
  && ok "the words are judged as edit judges them: a field glued under them is refused, writing nothing" || bad "a glued field (rc=$rc): $(cat "$TMP/err")"
arch5 TD-003 --what-was-done "$TMP/done.md" >/dev/null; rc=$?
[ $rc -eq 0 ] && summarized "$A5/TD-003.md" 'A basket follows the shopper.' && ! grep -q 'old words' "$A5/TD-003.md" \
  && ok "a section the entry held is replaced" || bad "replace (rc=$rc): $(cat "$TMP/err") $(cat "$A5/TD-003.md" 2>/dev/null)"
l5 reopen TD-003 --why "came back" >/dev/null 2>&1; arch5 TD-003 --what-was-done "$TMP/done.md" >/dev/null; rc=$?
[ $rc -eq 0 ] && summarized "$A5/TD-003.md" 'A basket follows the shopper.' && sed -n '/reopened —/,$p' "$A5/TD-003.md" | grep -q 'what was done written' \
  && ok "archived again after a reopen, the same words are dated again after the reopened line" || bad "reopened (rc=$rc): $(cat "$TMP/err") $(cat "$A5/TD-003.md" 2>/dev/null)"
arch5 TD-004 >/dev/null; r4=$?; arch5 TD-005 >/dev/null; r5=$?
printf '## TD-004: entry 4\n\n**Priority:** Low\n**Status:** Resolved %s\n\n**Why:** the reason.\n\n**Resolved:** %s (PR #7) — tests/x.sh\n\n**Log:**\n- %s: archived: Resolved — built it\n' "$TODAY" "$TODAY" "$TODAY" > "$TMP/want4"
[ $r4 -eq 0 ] && cmp -s "$A5/TD-004.md" "$TMP/want4" && [ $r5 -eq 0 ] && grep -qxF '**What was done:** old words.' "$A5/TD-005.md" \
  && ! grep -q 'what was done written' "$A5/TD-005.md" \
  && ok "with no option the archived file is as it was, a section it held kept" || bad "no option (rc=$r4 $r5): $(cat "$A5/TD-004.md" "$A5/TD-005.md")"
# beside --superseded-by (TD-521): an entry split after part of it was built; the Why and Fix stay, and no Resolved line is written
l5 reopen TD-002 --why "split" >/dev/null 2>&1; cp "$L5/TD-002.md" "$TMP/td2"
l5 archive TD-002 --why x --superseded-by TD-002 --what-was-done "$TMP/done.md" >/dev/null 2>"$TMP/err"; rc=$?
[ $rc -eq 1 ] && grep -q 'nothing was written' "$TMP/err" && cmp -s "$L5/TD-002.md" "$TMP/td2" && [ ! -e "$A5/TD-002.md" ] \
  && ok "an archive refused for its successor leaves no summary on the open entry" || bad "refused successor (rc=$rc): $(cat "$TMP/err")"
l5 archive --help | tr -s ' \n' ' ' | grep -qF 'with --superseded-by only where part of the entry was built' \
  && ok "archive --help says which superseded entry takes a summary" || bad "help: $(l5 archive --help)"
l5 reopen TD-001 --why "split" >/dev/null 2>&1; l5 reopen TD-004 --why "the rest" >/dev/null 2>&1
l5 edit TD-001 --section Fix --from - <<< "do it." >/dev/null 2>&1
l5 archive TD-001 --why "the first part" --superseded-by TD-004 --what-was-done "$TMP/done.md" >/dev/null 2>"$TMP/err"; rc=$?
f="$A5/TD-001.md"
[ $rc -eq 0 ] && [ ! -e "$L5/TD-001.md" ] && grep -qx "\*\*Status:\*\* Superseded $TODAY by TD-004" "$f" && grep -qxF '**Why:** the reason.' "$f" \
  && grep -qxF '**Fix:** do it.' "$f" && [ "$(grep -c '^\*\*What was done:' "$f")" = 1 ] && grep -qxF '**What was done:** A basket follows the shopper.' "$f" \
  && grep -qxF 'Not done: the old baskets, which TD-004 has.' "$f" && sed -n '/reopened —/,$p' "$f" | grep -qx -- "- $TODAY: what was done written" \
  && grep -qx -- "- $TODAY: archived: Superseded — the first part" "$f" \
  && ok "archive --superseded-by with --what-was-done writes the section and its Log line with the archive, the Fix kept" \
  || bad "superseded with what was done (rc=$rc): $(cat "$TMP/err") $(cat "$f" 2>/dev/null)"
c=$(l5 --check 2>&1) && ok "the ledger passes --check with the summaries" || bad "check with summaries: $c"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
