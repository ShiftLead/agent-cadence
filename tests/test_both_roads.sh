#!/usr/bin/env bash
# Where what needs the person is written, said for both kinds of repo (TD-397): on its ledger entry in a moved one,
# whose ledger declares `Ledgerboard: 4`, and on the board in any other.
#
# Asserts, of the real files/docs/:
#   - each rule of cadence.md that names the board, a board item or its kinds says the moved repo's road too, and
#     first, but for the rules listed below, which send nobody to the board with what needs the person
#   - so does each line of a guide, each skill pointer and seed as a whole, and each step of a procedure or of
#     AGENTS.md that says where to write or read what needs the person
#   - each `ledger.py <word>` the docs and AGENTS.md give is a command ledger.py has
#   - the check fails for a rule, and for a guide's line, that loses its moved road
#   - §3.3.9's question, given to `ledger.py ask` as the page prints it, is written in a moved ledger, passes the
#     ledger's check, and is one the `gates` row takes; with no answers it is not, as the rule says
#
# Offline: reads this repo's files, writes a scratch repo; HOME is a temp dir.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" PYTHONDONTWRITEBYTECODE=1
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME" "$AGENT_CADENCE_REG_DIR"
unset SHIFTLEAD_SESSION AGENT_NAME CADENCE_REPO_ROOT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/roads.py" <<'PY'
import pathlib, re, sys
import cadence_rule as CR
files = pathlib.Path(sys.argv[1])
docs = files / "docs"
# A rule that names the board and sends nobody there with what needs the person, and why
NEITHER = {
    "1.13": "what another machine can see", "2.4.4": "a rank edit's carve-out, likened to a board edit's",
    "2.11": "the word Kind", "2.12": "points at §3.4", "2.12.3": "the formats' one reader",
    "2.12.7": "a format too new", "2.12.10": "what adopt reads", "3.3.2": "one spelling, on both",
    "3.4.2": "an old one-file board, before any move", "3.4.8": "the writers of both",
    "3.4.9": "a file to take out, on either board",
    "4.12.8": "a path in an example", "7.13": "a list of subjects", "8.3": "what the hooks print",
    "9.1": "each repo keeps its own", "9.4": "who reads the roster", "9.11": "what a missing roster means",
    "9.12": "where a constellation keeps its files", "9.12.1": "which checkout a hook reads",
}
BOARD = re.compile(r"\bboards?\b|(?<!nudge_)user_attention|board_edit|`(?:decide|act|look|watch|fyi)`|end-of-rounds item is")
MOVED = re.compile(r"moved (?:repo|one)|Ledgerboard: 4|Ledgerboard 4|With 4")
OTHER = re.compile(r"[Ii]n any other|has not moved|elsewhere|With a lower|until the ledger declares")
seen = set()
for r in CR.parse((docs / "cadence.md").read_text(encoding="utf-8"))[1]:
    text = "\n".join(r.lines)
    if not BOARD.search(text):
        continue
    seen.add(r.number)
    if r.number in NEITHER:
        continue
    body = text.split(f"**{r.lead}**", 1)[1]
    moved, other = MOVED.search(body) or MOVED.search(text), OTHER.search(body)
    if not moved:
        print(f"§{r.number} names the board and not a moved repo's road")
    elif other and MOVED.search(body) and MOVED.search(body).start() > other.start():
        print(f"§{r.number} gives the moved repo's road second")
for n in sorted(set(NEITHER) - seen):
    print(f"§{n} is excused here and names no board: take it off the list")
for g in sorted((docs / "guides").glob("*.md")):
    for line in g.read_text(encoding="utf-8").splitlines():
        # a rule named only for reading, and the list of rules in no guide, say where to read and not where to write
        if re.search(r"\bboard\b", line) and not MOVED.search(line) and not re.match(r"- [^§]*(?:: §|§[\d.]+: )", line):
            print(f"guides/{g.name} names the board and not a moved repo's road: {line}")
whole = [docs / "procedures" / f"{n}.md" for n in ("attention", "cadence", "stranded-work")]
whole += [files / "AGENTS.md", docs / "ledger/README.md", docs / "user_attention/README.md"]
whole += [files / t / "skills/attention/SKILL.md" for t in (".claude", ".agents")]
for p in whole:
    text = p.read_text(encoding="utf-8")
    if not re.search(r"\bboard\b", text) or not MOVED.search(text):
        print(f"{p.relative_to(files)} does not say both roads")
# (file, the words a passage opens with): the passage, up to the next blank line, says the moved road
for name, opens in ((docs / "procedures/cadence.md", "      - `item` — "), (docs / "procedures/cadence.md", "   of its own (`Kind: design-first`"),
                    (docs / "procedures/stranded-work.md", "1. **What waits on the person**"),
                    (docs / "procedures/stranded-work.md", "After delivering the report, update"),
                    (docs / "procedures/attention.md", "**Where what needs the person is**"),
                    (docs / "procedures/attention.md", "**When the user answers"),
                    (files / "AGENTS.md", "It names what waits on the person"), (files / "AGENTS.md", "The rules themselves are"),
                    (files / "AGENTS.md", "**Lifting a person's gate")):
    _, found, rest = name.read_text(encoding="utf-8").partition("\n" + opens)
    if not found or not MOVED.search(rest.split("\n\n")[0].split("\n      - `revise`")[0]):
        print(f"{name.relative_to(files)}: the passage {opens.strip()!r} is gone or lost a moved repo's road")
if len(seen) < 60:
    print(f"only {len(seen)} rules that name the board were read")
PY
roads() { PYTHONPATH="$DC/files/scripts" python3 "$TMP/roads.py" "$1" 2>&1; }
out=$(roads "$DC/files")
[ -z "$out" ] && ok "every rule, guide, procedure, pointer and seed that names the board says the moved repo's road, first" || bad "one road: $out"

words() {  # words FILES-DIR: the ledger.py commands the texts give that ledger.py does not have
  grep -rhoE 'ledger\.py [a-z][a-z-]+' "$1/docs/cadence.md" "$1/docs/procedures" "$1/docs/guides" "$1/docs/ledger" "$1/AGENTS.md" | awk '{print $2}' | sort -u > "$TMP/words"
  # an unknown word goes to the reader's own parser, whose --help exits 0 too: so its usage line is read
  [ "$(wc -l < "$TMP/words")" -ge 12 ] || echo "only $(wc -l < "$TMP/words") commands were read"
  # `migrate` was a command of an older release, which §2.12.4 names as such
  while read -r w; do [ "$w" = migrate ] || python3 "$DC/files/scripts/ledger.py" "$w" --help 2>&1 | head -1 | grep -qE "^usage: ledger\.py $w( |$)" || echo "$w"; done < "$TMP/words"
}
# A Go given during a bought round takes the gate off every covered build, so the round itself must hold them
held() { python3 "$DC/files/scripts/cadence_rule.py" 4.8.22 | grep -q "adds \`TD-<round>\` to each covered build's Blocked by" \
  && tr -s ' \n' ' ' < "$DC/files/docs/procedures/cadence.md" | grep -q "in a moved repo to each covered build's Blocked by"; }
held && ok "the rule and the procedure hold a design's builds behind a bought round" || bad "a bought round does not hold the builds"
out=$(words "$DC/files"); [ -z "$out" ] && ok "every ledger.py command the texts give is one it has" || bad "no such command: $out"

broken() {  # broken LABEL WANT FILE SED-SCRIPT: the check names it, on a copy
  rm -rf "$TMP/b"; mkdir "$TMP/b"; cp -r "$DC/files/docs" "$DC/files/AGENTS.md" "$DC/files/.claude" "$DC/files/.agents" "$TMP/b/"
  sed -i "$4" "$TMP/b/$3"; local o; o=$(roads "$TMP/b")
  ! cmp -s "$TMP/b/$3" "$DC/files/$3" && [ "$(grep -c . <<< "$o")" = 1 ] && [[ "$o" == $2 ]] && ok "$1" || bad "$1: $o"
}
broken "a rule that loses its moved road fails" "§3.4.4 names*" docs/cadence.md '/^- \*\*§3\.4\.4\*\*/s/$/ Else ask on the board./'
broken "a rule that gives the board first fails" "§3.3.7 gives*" docs/cadence.md '/^- \*\*§3\.3\.7\*\*/s/In a moved repo/In any other repo, the board. In a moved repo/'
broken "a guide's line that names the board alone fails" "guides/auditor.md*" docs/guides/auditor.md 's/^- \*\*§3\.6\*\* .*/&\n- Put it on the board./'
broken "a seed that names the board alone fails" "docs/user_attention/README.md*" docs/user_attention/README.md 's/moved repo//;s/With 4/Now/'
broken "AGENTS.md's first word on it that loses its moved road fails" "AGENTS.md*It names*" AGENTS.md '/^It names what waits/s/`Ledgerboard: 4`/it/'
broken "a new guide line for a session that names the board alone fails" "guides/session.md*" docs/guides/session.md '$a- you put work on the board'
broken "the end-of-rounds step that loses its moved road fails" "docs/procedures/cadence.md*item*" docs/procedures/cadence.md '/^      - `item` — /s/in a moved repo/here/;/^      - `item` — /s/`Ledgerboard: 4`/it/'
broken "the sweep's first step that loses its moved road fails" "docs/procedures/stranded-work.md*What waits*" docs/procedures/stranded-work.md 's/\*\*In a moved repo (`Ledgerboard: 4`)\*\*/There/'
broken "the answer's paragraph that loses its moved road fails" "docs/procedures/attention.md*answers*" docs/procedures/attention.md 's/^\*\*When the user answers a question or a step in a moved repo\*\*/**When the user answers**/'
sed -i 's/`ledger\.py found/`ledger.py close/' "$TMP/b/docs/cadence.md"
[ "$(words "$TMP/b")" = close ] && ok "a command ledger.py does not have fails" || bad "the unknown command: $(words "$TMP/b")"

# §3.3.9's question, as the page prints it
R="$TMP/r"; git init -q -b main "$R"; mkdir -p "$R/docs/ledger"
printf '# Ledger\n\nLedgerboard: 4\n\nPeople: sam\n' > "$R/docs/ledger/README.md"
printf '## TD-001: A share is lost when a disk fails\n\n**Priority:** Medium\n**Added:** %s\n**Status:** Open\n\n**Why:** a fixture.\n' "$(date -u +%F)" > "$R/docs/ledger/TD-001.md"
git -C "$R" add -A; git -C "$R" commit -qm base; git -C "$R" update-ref refs/remotes/origin/main HEAD
python3 "$DC/files/scripts/cadence_rule.py" 3.3.9 | sed -n '/^  ```$/,/^  ```$/{s/^  //;/```/d;p}' > "$TMP/question"
grep -v '^\*\*\(Answers\|Lifts\):' "$TMP/question" > "$TMP/bare"
gates() {  # gates: the kinds the `gates` row refuses, of the working tree over the base
  (cd "$R" && PYTHONPATH="$DC/files/scripts" python3 - <<'PY'
import pathlib, subprocess
import ledgerboard as LB
names = subprocess.run(["git", "ls-files"], capture_output=True, text=True, check=True).stdout.split()
base = {n: subprocess.run(["git", "show", f"HEAD:{n}"], capture_output=True, text=True, check=True).stdout for n in names}
head = {n: pathlib.Path(n).read_text(encoding="utf-8") for n in names}
print(*[kind for kind, _ in LB.uncovered_decisions(base, head, [], "r")[0]])
PY
  )
}
ask() { git -C "$R" checkout -q -- .; (cd "$R" && python3 "$DC/files/scripts/ledger.py" ask TD-001 --file "$1" --session s > "$TMP/ask" 2>&1); }
ask "$TMP/question"; rc=$?
[ $rc = 0 ] && ! grep -qi 'warning' "$TMP/ask" && grep -q '^\*\*Blocked by:\*\* decision (sam)$' "$R/docs/ledger/TD-001.md" && grep -q '^\*\*Caveats:\*\* ' "$R/docs/ledger/TD-001.md" \
  && ok "§3.3.9's question, as printed, is written whole" || bad "§3.3.9's question: rc=$rc $(cat "$TMP/ask" "$TMP/question")"
(cd "$R" && python3 "$DC/files/scripts/ledger.py" --check --since origin/main) > "$TMP/chk" 2>&1 && ok "the ledger's check passes after it" || bad "check: $(cat "$TMP/chk")"
got=$(gates 2>&1); [ -z "$got" ] && ok "and the gates row takes it" || bad "gates: $got"
ask "$TMP/bare"; rc=$?; got=$(gates 2>&1)
[ $rc = 0 ] && [ "$got" = gate-no-lift ] && ok "with no answers it is written, and the gates row refuses it" || bad "no answers: rc=$rc '$got' $(cat "$TMP/ask")"

echo; echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
