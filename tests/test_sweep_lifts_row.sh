#!/usr/bin/env bash
# TD-384: a gate sweep's lifts, from the writer to the merge check. gate_sweep.py --apply makes the one pull request
# over a fake forge, and check_cadence.py's review row (row_sweep_lifts_pr) reads the commit it pushed: ledgerboard's
# sweep_lifts_verdict() over the trees and, while the pull request is open, each event's check run again.
# The verdict's own cases are ledgerboard's fixtures (test_ledgerboard_fixtures.sh); what the sweep leaves out or
# holds back is test_gate_sweep_apply.sh's.
# Offline: temp git repos, a `gh` shim, a temp HOME, roster and host file; dates derive from the run date (TD-24).
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
export TZ=UTC
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$DC/files/scripts"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR" "$TMP/bin" "$TMP/fix" "$TMP/logs"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t CADENCE_HOST=testhost
unset SHIFTLEAD_SESSION
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/bin/gh" <<'SHIM'
#!/usr/bin/env bash
case "$1 $2" in
  "api user") echo me; exit 0 ;;
  "api "*) f="$FIX/$(printf %s "$2" | tr '/?=' '___')"; [ -e "$f" ] && { cat "$f"; exit 0; } ;;
  "pr list") echo '[]'; exit 0 ;;
  "pr create") case "$4" in lifts/*) printf '%s\n' "$8" > "$FIX/title"; printf '%s\n' "${10}" > "$FIX/body" ;; esac; echo https://github.com/o/own/pull/5; exit 0 ;;
esac
echo "gh-shim: unhandled: $*" >&2; exit 64
SHIM
chmod +x "$TMP/bin/gh"; export PATH="$TMP/bin:$PATH" FIX="$TMP/fix"
echo '{"visibility":"private","default_branch":"main"}' | tee "$FIX/repos_o_own" > "$FIX/repos_o_oth"
landed() { printf '{"state":"%s","merged":%s}' "$1" "$2" > "$FIX/repos_o_oth_pulls_3"; }
landed closed true

TODAY=$(date -u +%F)
PAST=$(date -u -d "$TODAY - 3 days" +%F)
entry() {   # entry <n> <blocked by> [more body]
  { printf '## TD-%03d: entry %s\n\n**Priority:** Medium\n**Added:** 2026-01-01\n**Status:** Open\n**Blocked by:** %s\n\n**Why:** y\n' "$1" "$1" "$2"
    [ -n "${3:-}" ] && printf '\n%s\n' "$3"; } > "$R/docs/ledger/TD-$(printf %03d "$1").md"
}
R="$TMP/own"; git init -q -b main "$R"; git init -q --bare "$TMP/own.git"
git -C "$R" remote add origin https://github.com/o/own.git; git -C "$R" remote set-url --push origin "$TMP/own.git"
git init -q -b main "$TMP/oth"; git -C "$TMP/oth" remote add origin https://github.com/o/oth.git
printf '%s\n' "$R" "$TMP/oth" > "$AGENT_CADENCE_REG_DIR/repos.txt"
mkdir -p "$R/docs/ledger/archive" "$R/docs/user_attention"
printf '# Ledger\n\nLedgerboard: 2\n' > "$R/docs/ledger/README.md"
printf '# Attention\n\nLedgerboard: 3\n\nPeople: Alex\n' > "$R/docs/user_attention/README.md"
PYTHONPATH="$S" python3 -c 'import ledgerboard as LB; print(LB.board_stub("Attention", "user_attention"), end="")' > "$R/docs/user_attention.md"
entry 3 "until $PAST"
entry 4 "event (landed)" "$(printf '**Event (landed):** the PR lands.\ncheck: pr-merged o/oth#3')"
entry 5 "until $PAST, event (landed)" "$(printf '**Event (landed):** the PR lands.\ncheck: pr-merged o/oth#3')"
entry 6 "decision (Alex)" '**Ask:** Ship it?'
publish() { git -C "$R" add -A && git -C "$R" commit -qm "$1" && git -C "$R" update-ref refs/remotes/origin/main HEAD; }
publish "$(printf 'base\n\nMerged-by: t')"

sweep() { (cd "$R" && python3 "$S/gate_sweep.py" --apply 2>&1); }
fetched() {   # the sweep's branch, checked out: HEAD is its commit
  local b; b=$(git -C "$TMP/own.git" branch --format='%(refname:short)' --list 'lifts/*'); [ -n "$b" ] || return 1
  git -C "$R" fetch -q "$TMP/own.git" "$b" && git -C "$R" checkout -q --detach FETCH_HEAD && git -C "$TMP/own.git" branch -q -D "$b"; }

# the review row on HEAD, "<status>\t<carve_out>\t<detail>", and where --since would list a merged one
judge() {  # judge open|merged [host file]
  python3 - "$R" "$1" "${2:-}" "$S" "$(cat "$FIX/title")" <<'EOF2'
import sys
root, state, host, s, title = sys.argv[1:]
sys.path.insert(0, s)
import check_cadence as C
class Stub:
    cli, name = "gh", "github"
    def comments(self, n): return []
    def pr_commits(self, pr): return 1
C.FORGE, C.HOST_CONFIG = Stub(), host or None
C._FETCHED = {root}
sha = C.git(["rev-parse", "HEAD"], cwd=root).strip()
now = C.git(["log", "-1", "--format=%cI", sha], cwd=root).strip()
files = C.git(["diff", "--name-only", "origin/main", sha], cwd=root).split()
pr = {"number": 5, "ref": "#5", "state": state, "head_sha": sha, "merge_sha": sha, "files": files, "title": title,
      "created_at": now, "merged_at": now if state == "merged" else None}
r = C.board_edit_or_review(pr, root)
listed = ""
if state == "merged":
    old = C.git(["rev-parse", "origin/main"], cwd=root).strip()
    C.git(["update-ref", "refs/remotes/origin/main", sha], cwd=root)
    out = C.merged_outside(root, [{"pr": 5, "state": "MERGED", "merge_sha": sha, "rows": [r]}])
    C.git(["update-ref", "refs/remotes/origin/main", old], cwd=root)
    listed = "tool" if out["tool"] == [5] and not out["listed"] else "listed"
print(r["status"], r.get("carve_out"), r["detail"], listed, sep="\t")
EOF2
}
passes() { grep -qP "^pass\tgate-sweep-lifts\t" <<< "$1"; }
review() { grep -qP "^fail\tNone\t" <<< "$1" && grep -qF -- "$2" <<< "$1"; }   # ordinary review, the row naming why

# 1. the sweep's own pull request
out=$(sweep); rc=$?
[ $rc = 0 ] && fetched && [ "$(cat "$FIX/title")" = "ledger: gate sweep $TODAY — 4 gates lifted" ] \
  && [ "$(git -C "$R" log -1 --format=%s)" = "$(cat "$FIX/title")" ] && [ "$(git -C "$R" rev-list --count origin/main..HEAD)" = 1 ] \
  && ok "1a four lifts of three entries: one commit, its subject the title, which counts the gates" || bad "1a rc=$rc: $out"
[ "$(cat "$FIX/body")" = "$(printf -- '- lift: TD-003 until %s — date reached\n- lift: TD-004 event (landed) — o/oth#3\n- lift: TD-005 until %s — date reached\n- lift: TD-005 event (landed) — o/oth#3' "$PAST" "$PAST")" ] \
  && ok "1b the body: a line for each lift, and nothing else" || bad "1b: $(cat "$FIX/body")"
GOOD=$(git -C "$R" rev-parse HEAD)
j=$(judge open); passes "$j" && grep -q "2 event check(s) passed again" <<< "$j" && ok "1c open: the review row passes with no comment, carve_out gate-sweep-lifts" || bad "1c: $j"
got=$(python3 - "$S" "$R" "$(cat "$FIX/title")" "$(cat "$FIX/body")" 2>&1 <<'EOF2'
import sys
s, root, title, body = sys.argv[1:]
sys.path.insert(0, s)
import check_cadence as C
class Stub:
    cli, name = "gh", "github"
    def comments(self, n): return []
    def pr_commits(self, pr): return 1
C.FORGE, C._FETCHED = Stub(), {root}
sha = C.git(["rev-parse", "HEAD"], cwd=root).strip()
pr = {"number": 5, "ref": "#5", "state": "open", "head_sha": sha, "merge_sha": None, "title": title, "body": body,
      "branch": "lifts/x", "head_ref": "lifts/x", "base_ref": "main", "merged_at": None,
      "created_at": C.git(["log", "-1", "--format=%cI"], cwd=root).strip(),
      "files": C.git(["diff", "--name-only", "origin/main", sha], cwd=root).split()}
rows = [f(pr, root) for f in (C.row_ledger, C.row_board, C.row_gates, C.row_sources, C.row_person, C.row_reach)]
print("ok" if all(r["status"] in ("pass", "na") for r in rows) else rows)
EOF2
)
[ "$got" = ok ] && ok "1d no other row that reads the diff holds it back" || bad "1d: $got"

# 2. an event that no longer reads passed
landed open false
j=$(judge open); review "$j" "TD-004 event (landed): its check reads not yet now" && grep -qF "TD-005 event (landed)" <<< "$j" \
  && ok "2a open, the event no longer passed: ordinary review, the row naming each gate" || bad "2a: $j"
j=$(judge merged); passes "$j" && [ "$(cut -f4 <<< "$j")" = tool ] && ok "2b the same one merged: the verdict alone passes it, and --since lists it as a tool merge" || bad "2b: $j"
landed closed true

# 3. what is not a sweep's lifts
redo() { git -C "$R" checkout -q --detach "$GOOD"; "$@"; git -C "$R" add -A; git -C "$R" commit -q --amend --no-edit; }
redo sed -i 's/^\*\*Why:\*\* y$/**Why:** z/' "$R/docs/ledger/TD-003.md"
j=$(judge open); review "$j" "byte for byte" && ok "3a any other change in a lifted entry: ordinary review" || bad "3a: $j"
redo sh -c "echo x > '$R/other.txt'"
j=$(judge open); review "$j" "other.txt" && ok "3b a file beside the entries: ordinary review" || bad "3b: $j"
git -C "$R" checkout -q --detach "$GOOD"; git -C "$R" commit -q --allow-empty -m "$(cat "$FIX/title")"
j=$(judge open); review "$j" "one commit" && ok "3c a second commit: ordinary review" || bad "3c: $j"
lift_decision() { python3 - "$S" "$R/docs/ledger/TD-006.md" "$TODAY" <<'EOF2'
import sys
s, path, day = sys.argv[1:]
sys.path.insert(0, s)
import ledgerboard as LB
text = LB.lift_gate(open(path).read(), "decision (Alex)", "Alex", answer="Go", today=day)
open(path, "w").write(text)
EOF2
}
redo lift_decision
j=$(judge open); review "$j" "a decision is its person's" && ok "3d a lifted decision among them: ordinary review" || bad "3d: $j"
git -C "$R" checkout -q --detach "$GOOD"; cp "$FIX/title" "$TMP/title"; echo "ledger: three gates lifted" > "$FIX/title"
j=$(judge open); [ "$(cut -f1,2 <<< "$j")" = "$(printf 'fail\tNone')" ] && ! grep -q "gate sweep" <<< "$j" && ok "3e the same commit under another title: ordinary review" || bad "3e: $j"
cp "$TMP/title" "$FIX/title"
echo "ledger: gate sweep 2020-01-01 — 999 gates lifted" > "$FIX/title"
j=$(judge open); review "$j" "the title is not its commit's subject" && ok "3f a sweep's title that is not the commit's own: ordinary review" || bad "3f: $j"
cp "$TMP/title" "$FIX/title"
redo sed -i 's/$/\r/' "$R/docs/ledger/TD-003.md"
j=$(judge open); review "$j" "TD-003.md holds a carriage return" && ok "3g a lifted entry rewritten with carriage returns: ordinary review" || bad "3g: $j"
git -C "$R" checkout -q --detach "$GOOD"
got=$(cd "$R" && python3 - "$S" "$R" <<'EOF2'
import subprocess, sys
s, root = sys.argv[1:]
sys.path.insert(0, s)
import check_cadence as C
f = "docs/ledger/TD-003.md"
raw = open(f"{root}/{f}", "rb").read()
open(f"{root}/{f}", "wb").write(raw.replace(b"entry 3", b"entry \xff3"))
subprocess.run(["git", "-C", root, "commit", "-qam", "odd byte"], check=True)
print(C._unseen_change(root, "HEAD^", "HEAD", C._DocsTree(root, "HEAD"), [f]))
EOF2
)
grep -q "a byte that is no UTF-8" <<< "$got" && ok "3l a byte that is no UTF-8 is seen, though the tree's text replaces it" || bad "3l: $got"
redo chmod +x "$R/docs/ledger/TD-003.md"
j=$(judge open); m=$(judge merged); review "$j" "TD-003.md changes in its file mode" && passes "$m" && ok "3h a lifted entry made executable: ordinary review while open, the verdict alone once merged" || bad "3h: $j"
git -C "$R" checkout -q --detach "$GOOD"; j=$(judge closed); passes "$j" && landed open false && j=$(judge closed) && review "$j" "TD-004 event (landed)" \
  && ok "3i a PR closed unmerged is judged as an open one, its events checked again" || bad "3i: $j"
landed closed true
B=$(git -C "$R" rev-parse origin/main); git -C "$R" checkout -q main
sed -i 's|^check: pr-merged o/oth#3|check: pr-merged o/oth#4|' "$R/docs/ledger/TD-004.md"; publish "the check moves on"; git -C "$R" checkout -q --detach "$GOOD"
j=$(judge open); review "$j" "TD-004 event (landed): origin/main has changed it since" && ! grep -q "TD-005 event" <<< "$j" \
  && ok "3j main changed the gate's check since the base: ordinary review, naming it" || bad "3j: $j"
git -C "$R" update-ref refs/remotes/origin/main "$B"; git -C "$R" checkout -q main; git -C "$R" reset -q --hard "$B"; git -C "$R" checkout -q --detach "$GOOD"
python3 - "$S" "$R" <<'EOF2' && ok "3k a tree's items() gives each path its text, read when asked" || bad "3k items()"
import sys
sys.path.insert(0, sys.argv[1])
import check_cadence as C
got = dict(C._DocsTree(sys.argv[2], "HEAD").items())
sys.exit(not (got and all(isinstance(t, str) for t in got.values()) and "TD-003" in got["docs/ledger/TD-003.md"]))
EOF2

# 4. a host-log gate: the check, its section, its date and the sources are the base's, and the evidence the Log line's
git -C "$R" checkout -q main; rm "$R"/docs/ledger/TD-00[345].md
AT=$(date -u -d "$TODAY - 1 day" +%F)T01:00:00Z
printf '%s boom\n' "$AT" > "$TMP/logs/app.log"
src() { printf '[sources.app]\nshape = "file"\npath = "%s/%s"\nrecords = "lines"\nat = ["%%Y-%%m-%%dT%%H:%%M:%%SZ"]\n' "$TMP/logs" "$1"; }
src app.log > "$R/docs/ledger/log-sources.toml"
entry 8 "event (red)" "$(printf '**Event (red):** it fails.\ncheck: host-log app "boom"\n\n**Log:**\n- %s: gate added: event (red)' "$PAST")"
publish "a host-log gate"
HOST="$TMP/host.toml"; printf '[repos."*"]\n[[allow]]\nroot = "%s"\nvisibility = "private"\n' "$TMP/logs" > "$HOST"
cp "$HOST" "$AGENT_CADENCE_REG_DIR/host-log.toml"; out=$(sweep); fetched || bad "4 no lift: $out"
rm "$AGENT_CADENCE_REG_DIR/host-log.toml"
LIFTED=$(git -C "$R" rev-parse HEAD); B=$(git -C "$R" rev-parse origin/main); git -C "$R" checkout -q main
src other.log > "$R/docs/ledger/log-sources.toml"; publish "the source moves"; git -C "$R" checkout -q --detach "$LIFTED"
j=$(judge open "$HOST"); review "$j" "TD-008 event (red): origin/main has changed it since" && ok "4h main changed the log sources since the base: ordinary review" || bad "4h: $j"
git -C "$R" update-ref refs/remotes/origin/main "$B"
src none.log > "$R/docs/ledger/log-sources.toml"   # the working tree's: never read
j=$(judge open "$HOST"); passes "$j" && ok "4a a host-log gate with the host file and the same evidence passes, read by the base's sources" || bad "4a: $j / $out"
j=$(judge open); review "$j" "TD-008 event (red): its check reads no outcome now (no host file" && ok "4b no host file: ordinary review, the row naming the gate" || bad "4b: $j"
printf '[repos."*"]\n' > "$TMP/deaf.toml"
j=$(judge open "$TMP/deaf.toml"); review "$j" "TD-008 event (red)" && ok "4c a host that does not answer for the source: ordinary review" || bad "4c: $j"
printf '%s boom\n' "${AT/T01/T02}" > "$TMP/logs/app.log"
j=$(judge open "$HOST"); review "$j" "and the Log line names" && ok "4d other evidence than the Log line's: ordinary review" || bad "4d: $j"
j=$(judge merged); passes "$j" && ok "4e merged: no check is run again" || bad "4e: $j"
got=$(cd "$R" && python3 - "$S" "$HOST" <<'EOF2'
import sys
sys.path.insert(0, sys.argv[1])
import check_cadence as C
seen = []
C.load_forge = lambda root: seen.append(C.HOST_CONFIG) or "stop here"
C.main(["--pr", "5", "--host-config", sys.argv[2]])
C.main(["--pr", "5"])
print(seen == [sys.argv[2], None])
EOF2
) 2>/dev/null
[ "$got" = True ] && ok "4f --host-config names the file the checks are read by, for that run alone" || bad "4f: $got"
# the base's sources unreadable: no check is run without them
got=$(python3 - "$S" "$R" <<'EOF2'
import sys
sys.path.insert(0, sys.argv[1])
import check_cadence as C, ledger as L
real = L.git_io
def io(*a):
    ls, read = real(*a)
    return ls, lambda p: None if p.endswith("log-sources.toml") else read(p)
L.git_io = io
print(C._events_unproved(sys.argv[2], "origin/main", [{"id": "TD-008", "gate": "event (red)", "evidence": "x"}]))
EOF2
)
grep -q "log-sources.toml at origin/main cannot be read" <<< "$got" && ok "4g sources the base holds and nothing can read: not proved" || bad "4g: $got"

# 5 (TD-526): a PR whose commit this clone does not have is left to the ordinary review row by each carve-out a title names
got=$(python3 - "$S" "$R" "$TODAY" <<'EOF2' 2>&1
import sys
sys.path.insert(0, sys.argv[1])
import check_cadence as C
root, day = sys.argv[2:]
lb = C._lb()
titles = {C.row_ledger_lift_pr: "shiftlead: lift decision (Pat) on TD-008 (session n/a)",
          C.row_sweep_lifts_pr: f"ledger: gate sweep {day} — 2 gates lifted",
          C.row_person_write_pr: "shiftlead: person ask TD-008 (session n/a)"}
named = [lb.subject_kind(titles[C.row_ledger_lift_pr]) == "lift", lb.sweep_subject_parts(titles[C.row_sweep_lifts_pr]) is not None,
         lb.person_subject_parts(titles[C.row_person_write_pr]) is not None]
pr = {"state": "open", "head_sha": "0" * 40, "files": ["docs/ledger/TD-008.md"], "created_at": f"{day}T00:00:00Z"}
print(named, [row({**pr, "title": t}, root) for row, t in titles.items()])
EOF2
)
[ "$got" = "[True, True, True] [None, None, None]" ] && ok "5 a commit not in this clone: no carve-out judges it" || bad "5: $got"

echo; echo "$PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
