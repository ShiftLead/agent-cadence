#!/usr/bin/env bash
# lint.py --next, and --next --check (TD-370): the clean-up's next piece and the ledger entry that files it, what the
# sweep is told, and that neither writes. The design is docs/plans/2026-12-17-recommended-lint-set-and-baseline.md, §6.
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
. "$(dirname "${BASH_SOURCE[0]}")/fixtures/lint_repo.sh"
unset CLAUDE_CODE_REMOTE CADENCE_FORGE
export CLAUDE_CODE_SESSION_ID=fixture-session   # an id's take names who took it
day() { python3 -c 'import sys; from datetime import datetime, timedelta, timezone as z; print((datetime.now(z.utc) - timedelta(days=int(sys.argv[1]))).date())' "$1"; }
ledger() { printf '# Ledger\n\nLedgerboard: 2\n%s\n' "${1:+
$1}" | put docs/ledger/README.md; }   # ledger [FIELDS LINE]
td() { local id="$1" d="$2"; shift 2; { printf '## TD-%s: a fixture\n\n**Priority:** Low\n**Added:** %s\n**Status:** Open\n' "$id" "$d"; printf '%s\n' "$@"; printf '\n**Why:** a fixture.\n'; } | put "docs/ledger/TD-$id.md"; }   # td NNN ADDED [HEADER LINE…]
line() { [ "$rc" = "$2" ] && [ "$(wc -l <<< "$out")" = 1 ] && says "$3" && ok "$1" || bad "$1"; }   # line NAME RC WORDS: one line, no more
file_it() { out=$(cd "$TMP" && sed -n '/^d=\$(mktemp/,$p' <<< "$out" | bash 2>&1); rc=$?; }      # run the command --next printed, as pasted

# 1. a file of 100 faults, in three pieces; the first tier with faults on record comes first
repo; ledger; faults src/big.py 100; faults src/low.py 5; run --baseline
[ "$rc" = 0 ] && [[ "$(tail -1 <<< "$out")" == *'`lint.py --next` prints it.' ]] && ok "1 the last line of --baseline names --next" || bad "1"
save x; state > "$TMP/before"; run --next; cp /dev/stdin "$TMP/next" <<< "$out"
[ "$rc" = 0 ] && says "recorded faults: 105 (dead 105)" && says "the next piece, dead: Cure 40 dead or stale lines in one file of src" && says "  src/big.py: F401 40" && ok "1b forty of the largest file" || bad "1b"
says "on lines 1, 2, 3," && says ", 39, 40" && ! says "40, 41" && says "- F401: " && ok "1c the entry names the lines and the cure" || bad "1c"
run --next --check; line "1d --check names the missing entry" 1 "stranded: recorded faults: 105, and no clean-up entry is open: file the one \`lint.py --next\` prints"
state | cmp -s - "$TMP/before" && [ -z "$(g status --porcelain)" ] && ok "1e neither writes anything" || bad "1e"
for want in "40, in one file" "25, in 2 files"; do
  python3 - "$R/src/big.py" <<'P'
import sys
rows = open(sys.argv[1]).readlines(); open(sys.argv[1], "w").writelines(rows[40:])
P
  run --next; says "Cure ${want%%,*} dead or stale lines ${want#*, } of src" && ok "1f then ${want%%,*}" || bad "1f $want"
done
printf 'x = None\nprint(x == None)\n' | put lib/y.py; run --baseline; run --next
says "the next piece, bug: Cure 1 likely bug in one file of lib" && says "--priority Medium" && ok "1g a likely bug comes first, and is Medium" || bad "1g"
put src/new.py <<< 'import new'; run --next; says "recorded faults: 26 (bug 1, dead 25)" && ok "1h a fault not on record is not counted" || bad "1h"

# 2. the command files the entry, from any folder, as the repo's other build entries are filed
origin() { git init -q --bare -b main "$TMP/o$n"; g remote add origin "$TMP/o$n"; g push -q origin main; g fetch -q; g checkout -q -b topic; }
printf 'x = None\nprint(x == None)\n' > "$TMP/bug.py"
repo; ledger 'Fields: Owner = ann | grinder; Kind = build | design-first; Clean-up = lint'; put "src/it's.py" < "$TMP/bug.py"; run --baseline
td 001 "$(day 1)" '**Type:** feature' '**Owner:** grinder (a comment)' '**Kind:** build'; td 002 "$(day 1)" '**Type:** feature' '**Owner:** grinder' '**Kind:** build'
td 003 "$(day 1)" '**Owner:** ann' '**Kind:** build'; for i in 4 5 6; do td 00$i "$(day 1)" '**Owner:** ann' '**Kind:** design-first'; done
save x; origin; run --next; ! says "First put" && ok "2 a declared field needs no word" || bad "2"
file_it; [ "$rc" = 0 ] && says "TD-007.md" && ok "2b the command files it" || bad "2b"
out=$(cat "$R/docs/ledger/TD-007.md"); rc=0; says "TD-007: Cure 1 likely bug in one file of src" && says "**Type:** feature" && says "**Owner:** grinder" && says "**Kind:** build" && says "**Clean-up:** lint" && says "**Added:** $(day 0)" && says "**Status:** Open" && says "**Location:** src/it's.py" && says '- `src/it'"'"'s.py`: E711 on line 2' && says "- E711: " && says "\`lint.py --fix-stale\`" \
  && ok "2c with the commonest Type, Owner and Kind of the build entries, and its sections" || bad "2c"
out=$(cd "$R" && python3 "$DC/files/scripts/ledger.py" --check --since origin/main 2>&1); rc=$?; [ "$rc" = 0 ] && ok "2d and the ledger's check passes it" || bad "2d"
run --next --check; line "2e then all is well" 0 "all is well: TD-007 (Medium, 0 days old) is open; recorded faults: 1"
run --next; [ "$rc" = 0 ] && says "TD-007 is open, and one is enough: file this in the pull request that closes it" && ok "2f and --next says one is open" || bad "2f"
repo; ledger 'Fields: Owner = grinder'; put a.py < "$TMP/bug.py"; run --baseline; save x; origin; run --next
says 'First put `Kind = build` and `Clean-up = lint` on the `Fields:` line' && says "--type debt --kind build" && ! says "--owner" && ok "2g with no build entry open: debt, build, no Owner; and what the ledger must declare" || bad "2g"
file_it; [ "$rc" != 0 ] && says "no vocabulary" && ok "2h without which the command is refused" || bad "2h"
ledger; td 001 "$(day 1)" '**Owner:** ann' '**Kind:** build' '**Blocked by:** decision (ann)'; printf '\n**Ask:** Which colour is it?\n' >> "$R/docs/ledger/TD-001.md"; save y; g push -q origin topic:main; g fetch -q; run --next; ! says "--owner" && ok "2i an Owner who is a person is left out, since that asks for a gate" || bad "2i"
file_it; [ "$rc" = 0 ] && ok "2j and it is filed" || bad "2j"

# 3. what --check says of the open entry
repo; ledger; put a.py < "$TMP/bug.py"; run --baseline
C='**Clean-up:** lint'
td 001 "$(day 30)" "$C"; run --next --check; line "3 thirty days is not over thirty" 0 "all is well: TD-001 (Low, 30 days old) is open"
td 001 "$(day 31)" "$C"; run --next --check; line "3b thirty-one is, and a Low one is to be raised" 1 "stranded: TD-001 (Low, 31 days old) has been open over 30 days; recorded faults: 1; raise it: \`ledger.py set TD-001 --priority Medium\`"
sed -i 's/Low/Medium/' "$R/docs/ledger/TD-001.md"; run --next --check; line "3c a Medium one is named and not raised" 1 "TD-001 (Medium, 31 days old) has been open over 30 days"; ! says "raise it" && ok "3d (not raised)" || bad "3d"
td 001 "$(day 2)" "$C" '**Blocked by:** decision (ann)'; run --next --check; line "3e a gated one" 1 "TD-001 (Low, 2 days old) waits on decision (ann); recorded faults: 1; raise it"
td 002 "$(day 2)"; td 001 "$(day 40)" "$C" '**Blocked by:** TD-002'; run --next --check; line "3f a blocked one, and old" 1 "waits on TD-002 and has been open over 30 days"
td 001 "$(day 2)" "$C"; td 002 "$(day 2)" '**Part of:** TD-001'; run --next --check; line "3g one with an open part" 1 "waits on its part TD-002"
td 001 "soon" "$C"; rm "$R/docs/ledger/TD-002.md"; run --next --check; line "3h one whose age cannot be read is not fresh" 1 "TD-001 (Low) has an Added that is no date"
td 001 "$(day 2)" "$C"; td 010 "$(day 1)" "$C"; run --next --check; line "3i two" 1 "TD-001 (Low, 2 days old) is open; recorded faults: 1; TD-010 is open beside it: close the newer, and file no next for it"
rm "$R/docs/ledger/TD-010.md"; td 001 "$(day 2)" '**Clean-up:** sweep'; run --next --check; line "3j another value is no clean-up of this one" 1 "no clean-up entry is open"
mkdir -p "$R/docs/ledger/archive"; td 001 "$(day 2)" "$C"; mv "$R/docs/ledger/TD-001.md" "$R/docs/ledger/archive/"; run --next --check; line "3k nor is an archived one" 1 "no clean-up entry is open"

# 4. nothing recorded, no set, and other ledgers
repo; ledger; put a.py <<< 'X = 1'; run --baseline; ! says "--next" && ok "4 a baseline of nothing names no clean-up" || bad "4"
run --next; line "4b nothing recorded: finished, and the tiers still off" 0 "the clean-up is finished: no fault is recorded; the tiers still off: format"
run --next --check; line "4c --check says so too" 0 "the clean-up is finished"
td 001 "$(day 2)" "$C"; run --next --check; line "4d an entry left open is named" 0 "TD-001 is still open: archive it"
conf 'tiers = "all"'; rm "$R/docs/ledger/TD-001.md"; run --next; line "4e with every tier on" 0 "no fault is recorded"; ! says "still off" && ok "4f (no tier named)" || bad "4f"
printf '[lint]\nset = "none"\nnone-why = "a test"\n' | put docs/cadence.toml
for c in "" --check; do run --next $c; line "4g set none${c:+, $c}" 0 "this repo takes no lint set: a test"; done
put docs/cadence.toml <<< ''; for c in "" --check; do run --next $c; line "4h no [lint]${c:+, $c}" 0 "has no \`[lint]\`"; done
rm "$R/docs/cadence.toml"; run --next --check; line "4i no settings file" 0 "has no \`[lint]\`"
conf 'tier = "bug"'; run --next --check; [ "$rc" = 2 ] && says "unknown key 'tier'" && ok "4j settings that cannot be read are no pass" || bad "4j"
repo; put a.py < "$TMP/bug.py"; run --baseline; run --next
[ "$rc" = 0 ] && says "there is no ledger here, so add this by hand" && says "## TD-NNN: Cure 1 likely bug in one file of the top folder" && says "**Clean-up:** lint" && says "**Location:** a.py" && says "**Added:** $(day 0)" && ! says "mktemp" && ok "4k with no ledger, the text to add by hand" || bad "4k"
run --next --check; line "4l and --check can read no entry, and names the piece" 1 "stranded: recorded faults: 1; there is no ledger here, so no clean-up entry can be read. The next piece: Cure 1 likely bug"
put docs/technical_debt.md <<< '# Debt'; run --next; says "the ledger is one file, docs/technical_debt.md, so add this by hand" && ok "4m a ledger of one file too" || bad "4m"
run --next --check; line "4n and its --check" 1 "the ledger is one file, docs/technical_debt.md, so no clean-up entry can be read"

# 5. what cannot be read is never finished
repo; ledger; put a.py < "$TMP/bug.py"; run --next --check; [ "$rc" = 2 ] && says "docs/lint-baseline.json: there is none" && ok "5 no record" || bad "5"
run --baseline; put b.py <<< 'x = (  # noqa: E711  [cadence-baseline: E711]'; run --next --check; [ "$rc" = 2 ] && says "cannot read b.py" && ok "5b a file that cannot be parsed" || bad "5b"
rm "$R/b.py"; printf '[lint.per-file-ignores]\n"a.py" = ["E711"]\n' | put ruff.toml; run --next --check; [ "$rc" = 2 ] && says "turns off E711" && ok "5c a config that hides a recorded fault" || bad "5c"
rm "$R/ruff.toml"; printf '# Ledger\n\nLedgerboard: 99\n' | put docs/ledger/README.md; run --next --check; [ "$rc" = 2 ] && says "docs/ledger cannot be read" && ok "5d a ledger" || bad "5d"
run --check; [ "$rc" = 2 ] && says "--check goes with --next" && ok "5e --check alone is refused" || bad "5e"

printf '# Ledger\n\nLedgerboard: 2\n' | put docs/ledger/README.md
put docs/ledger/TD-001.md <<< 'no heading'; run --next --check; [ "$rc" = 2 ] && says "docs/ledger cannot be read" && ok "5g an entry's file with no entry in it" || bad "5g"
rm "$R/docs/ledger/TD-001.md"; sed -i 's/x == None/x is None/' "$R/a.py"; for c in "" --check; do run --next $c; [ "$rc" = 2 ] && says "a.py:2: a marker here holds nothing" && says "--fix-stale" && ok "5h a marker left on a cured fault${c:+, $c}" || bad "5h $c"; done
run --fix-stale; ! says "--next" && ok "5i --fix-stale names no clean-up" || bad "5i"; run --next; line "5j and then it is finished" 0 "the clean-up is finished"
put a.py < "$TMP/bug.py"; own | put ruff.toml; run --baseline; conf 'tiers = "dead"'; run --next --check; [ "$rc" = 2 ] && says "a marker here holds nothing" && ok "5k a tier turned off over its record is not finished" || bad "5k"
repo; ledger; put a.py < "$TMP/bug.py"; run --baseline; other --next; [ "$rc" = 0 ] && says "note: this is ruff 0.99.0" && ok "5l another ruff than the record's is said" || bad "5l"
run --fix-stale; ! says "--next" && ok "5m --fix-stale names no clean-up where faults stay recorded either" || bad "5m"

repo; ledger; put a.py < "$TMP/bug.py"; run --baseline; sed -i 's/noqa: E711/noqa: F841, E711/' "$R/a.py"; run; says "RUF100" && run --next && [ "$rc" = 0 ] && says "E711 on line 2" && ok "5f an author's stale code beside a live marker does not stop it" || bad "5f"

# 6. a folder whose name a title may not hold
repo; ledger; put foo_bar/a.py < "$TMP/bug.py"; run --baseline; run --next; says "Cure 1 likely bug in one file of one folder" && ok "6 is left out of it" || bad "6"

repo; ledger; put '<!--c/a.py' < "$TMP/bug.py"; run --baseline; run --next; [ "$rc" = 2 ] && says "cannot be written as a ledger entry" && ok "6b a path no entry can hold is refused in words" || bad "6b"

# 6c. a piece goes on into the nearest folders until it holds 40, and --next cuts what --measure lists (TD-392)
repo; ledger; faults src/a/one.py 12; faults src/a/two.py 3; faults src/b/x.py 4; faults src/c/x.py 9; faults src/x.py 2; faults lib/x.py 11; faults top.py 5
for i in $(seq 1 45); do faults "many/d$i/x.py" 1; done
run --baseline; j --no-checker   # 91 faults in 51 folders: three pieces
got "6c the pieces of a tier are its faults by 40, rounded up" '[e["count"] for e in rec["entries"]]' '[40, 40, 11]'
got "6d the folder with the most, then the nearest, and of those the one with the most" 'rec["entries"][0]["paths"]' '["src/a/one.py", "src/a/two.py", "src/x.py", "src/c/x.py", "top.py", "src/b/x.py", "lib/x.py"]'
got "6e several folders are counted in the title, with the one that holds them all" '[e["title"] for e in rec["entries"]]' '["Cure 40 dead or stale lines in 7 files of 6 folders", "Cure 40 dead or stale lines in 35 files of 35 folders", "Cure 11 dead or stale lines in 11 files of 11 folders in many"]'
cp "$TMP/out" "$TMP/listed"
for i in 0 1 2; do   # cure each piece as --next prints it, and the next is the next listed
  run --next; printf '%s\n' "$out" > "$TMP/said"
  same=$(python3 - "$TMP/listed" "$i" "$R" "$TMP/said" <<'P'
import json, os, re, sys
e = json.load(open(sys.argv[1]))["recommend"]["entries"][int(sys.argv[2])]
said = open(sys.argv[4]).read()
at = {p: [int(n) for n in rows.split(", ")] for p, rows in re.findall(r"^- `(.+)`: F401 on lines? ([\d, ]+)$", said, re.M)}
print(f"the next piece, {e['tier']}: {e['title']}\n" in said and list(at) == e["paths"] and sum(map(len, at.values())) == e["count"])
for p, rows in at.items():
    p = os.path.join(sys.argv[3], p); lines = open(p).readlines()
    open(p, "w").writelines(x for n, x in enumerate(lines, 1) if n not in rows)
P
)
  [ "$rc" = 0 ] && [ "$same" = True ] && ok "6f --next cuts piece $((i+1)) as --measure listed it" || bad "6f piece $((i+1)) ($same)"
done
run --next; line "6g and then nothing is left" 0 "the clean-up is finished"
repo; ledger; faults foo_bar/a/x.py 2; faults foo_bar/b/x.py 1; run --baseline; run --next
says "Cure 3 dead or stale lines in 2 files of 2 folders" && ! says "folders in foo_bar" && ok "6h a folder a title may not hold is left out of it" || bad "6h"

# 7. more of who owns it
repo; ledger 'Fields: Kind = build; Clean-up = lint'; put a.py < "$TMP/bug.py"; run --baseline; td 001 "$(day 1)" '**Owner:** ann' '**Kind:** build'
run --next; says 'First put `Owner = ann` on' && ok "7 an Owner the ledger does not declare is named" || bad "7"
td 002 "$(day 9)" '**Blocked by:** decision (ann)'; mkdir -p "$R/docs/ledger/archive"; sed 's/Open/Resolved 2026-01-01/' "$R/docs/ledger/TD-002.md" | put docs/ledger/archive/TD-002.md; rm "$R/docs/ledger/TD-002.md"
run --next; ! says "ann" && ok "7b a person only the archive names is one" || bad "7b"

# 8. the clean-up turned off, with its reason (TD-425)
off() { conf 'clean-up = "off"' 'clean-up-why = "a test"'; }
OFF='the clean-up is turned off here: a test; recorded faults: 1'
repo; ledger; put a.py < "$TMP/bug.py"; off; run --baseline; [ "$rc" = 0 ] && says "recorded faults: 1" && ! says "clean-up" && ! says "--next" && ok "8 --baseline asks for no clean-up entry" || bad "8"
save x; for c in "" --check; do run --next $c; line "8b no piece, no command, and why${c:+, $c}" 0 "$OFF"; [ "${out##*: }" = 1 ] && ok "8c (and nothing after the count)" || bad "8c"; done
td 001 "$(day 40)" "$C" '**Blocked by:** decision (ann)'; for c in "" --check; do run --next $c; line "8d an open clean-up entry is named, however old${c:+, $c}" 0 "$OFF; TD-001 is still open: archive it with \`ledger.py archive TD-n --dropped --why \"the clean-up was turned off\"\`, or, where somebody is working it, finish it and file no next"; done
j --no-checker; got "8e --measure lists the pieces as before" '[e["count"] for e in rec["entries"]]' '[1]'
conf 'clean-up = "off"' 'clean-up-why = """a,' 'test"""'; run --next --check; line "8f a reason of two lines is said on one" 0 "turned off here: a, test; recorded"
conf 'clean-up = "off"'; run --next --check; [ "$rc" = 2 ] && says "needs its reason" && ok "8g off with no reason is not checked" || bad "8g"
off; rm "$R/docs/ledger/TD-001.md"; printf 'x = None\nprint(x == None)\n' | put b.py; run; [ "$rc" = 1 ] && says "b.py:2" && ok "8h a new fault still fails" || bad "8h"; rm "$R/b.py"
conf; run --next --check; line "8i the key taken out, the missing entry is named again" 1 "no clean-up entry is open: file the one"
run --next; [ "$rc" = 0 ] && says "File it with:" && ok "8j and --next prints it" || bad "8j"
conf 'clean-up = "on"'; run --next --check; line "8k as with it on" 1 "no clean-up entry is open: file the one"
off; rm -r "$R/docs/ledger"; put docs/technical_debt.md <<< '# Debt'; run --next --check; line "8l a ledger that holds no entry it can read is said" 0 "$OFF; the ledger is one file, docs/technical_debt.md, so an open clean-up entry there is not named"
rm "$R/docs/technical_debt.md"; run --next --check; line "8m and none is no ledger to look in" 0 "$OFF"; ! says "ledger" && ok "8n (not named)" || bad "8n"
printf '# Ledger\n\nLedgerboard: 99\n' | put docs/ledger/README.md; run --next --check; [ "$rc" = 2 ] && says "docs/ledger cannot be read" && ok "8o a ledger that cannot be read is not checked" || bad "8o"
ledger; sed -i 's/x == None/x is None/' "$R/a.py"; run --next --check; [ "$rc" = 2 ] && says "a marker here holds nothing" && ok "8p nor is a marker left on a cured fault" || bad "8p"
run --fix-stale; run --next --check; line "8q nothing recorded still reads as finished" 0 "the clean-up is finished"

finish
