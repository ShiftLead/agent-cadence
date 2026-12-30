#!/usr/bin/env bash
# check_secrets.py from the pre-push hook (TD-378, cadence.md §7.20): what is scanned, what refuses a push, and what lets
# one go and says so. By hand and the command a "not scanned" line gives: tests/test_check_secrets_look.sh; what hangs:
# tests/test_check_secrets_stop.sh; the question about a missing scanner: tests/test_secrets_ask.sh.
# Offline: real pushes into bare remotes in a temp dir, with a stand-in scanner on PATH that answers with reports captured
# from the real one (tests/fixtures/betterleaks/). A planted "secret" is the word PLANTED-<word>.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
. "$DC/tests/fixtures/secrets_repo.sh"
R="$TMP/r"; mkrepo "$R"

# --- 1) a finding refuses the push, through the shim; nothing of the value is printed
branch "$R" one; add "$R" "PLANTED-alpha"; c=$(git -C "$R" rev-parse HEAD)
push "$R" origin one
[ "$rc" -ne 0 ] && [ -z "$(remote "$R.git" one)" ] && [ -z "$std" ] \
  && grep -qF "in commit ${c:0:12}, app.py:3, id $(sha256 PLANTED-alpha)" <<< "$out" \
  && grep -qxF "pre-push: BLOCKED — a secret is in the commits you are pushing (cadence.md §7.20)." <<< "$out" \
  && grep -qF "cure: take it out of the commit that adds it (amend it, or rebase)" <<< "$out" \
  && grep -qF "ALLOW_SECRET=<id>[,<id>] git push …, and say so in the pull request." <<< "$out" \
  && ok "1 a finding refuses the push and says rule, commit, place, id and cure" || bad "1 rc=$rc $out"
grep -q PLANTED <<< "$out" && bad "1b the value was printed" || ok "1b the value is not printed"
printf 'refs/heads/one %s refs/heads/one %s\n' "$c" "$(printf '0%.0s' {1..40})" | (cd "$R" && scripts/git-hooks/pre-push origin url) 2>/dev/null
[ $? = 1 ] && ok "1c the hook's own exit is 1, never the 2 the shim reads as no launcher" || bad "1c not 1"

# --- 2) the arguments, the commit list, the environment
want=$(printf '%s\n' git --redact --no-banner -s --allow-external-objects --include=commit-messages --git-max-blob-mib=2048 \
    --allow-signature=betterleaks:allow -c "$R/scripts/check_secrets.toml" --commit-list-file= -o report.json .)
got=$(sed -e 's/^--commit-list-file=.*/--commit-list-file=/' -e 's/.*\/report.json$/report.json/' "$TMP/log/args")
[ "$got" = "$want" ] && ok "2 the scanner is run with the design's arguments" || bad "2 $got"
[ "$(cat "$TMP/log/commits")" = "$c" ] && ok "2b the list is the one commit the remote lacks" || bad "2b $(cat "$TMP/log/commits")"
BETTERLEAKS_VALIDATE=1 BETTERLEAKS_CONFIG=/x git -C "$R" push -q origin one 2>/dev/null
grep -q '^BETTERLEAKS_' "$TMP/log/env" && bad "2c a BETTERLEAKS_ variable was passed on" || ok "2c no BETTERLEAKS_ variable is passed on"
tmpdir=$(dirname "$(sed -n 's/^--commit-list-file=//p' "$TMP/log/args")"); [ ! -e "$tmpdir" ] && ok "2d the run's temp dir goes with it" || bad "2d $tmpdir stays"

# --- 3) ALLOW_SECRET: the value it names, not a second one; a malformed one is named by place, never repeated
add "$R" "PLANTED-beta"
export ALLOW_SECRET; ALLOW_SECRET=$(sha256 PLANTED-alpha); push "$R" origin one
[ "$rc" -ne 0 ] && ! grep -q "$(sha256 PLANTED-alpha)" <<< "$out" && grep -q "$(sha256 PLANTED-beta)" <<< "$out" \
  && ok "3 an accepted value passes, a second one still refuses" || bad "3 rc=$rc $out"
ALLOW_SECRET="$(sha256 PLANTED-alpha),hunter2"; push "$R" origin one
[ "$rc" -ne 0 ] && grep -qF "ALLOW_SECRET: entry 2 of 2 is no id (40 or 64 hex digits), so it accepts nothing" <<< "$out" && ! grep -q hunter2 <<< "$out" \
  && ok "3b a malformed entry is named by its place and accepts nothing" || bad "3b rc=$rc $out"
ALLOW_SECRET="$(sha256 PLANTED-alpha), $(sha256 PLANTED-beta | tr a-f A-F)"; push "$R" origin one
[ "$rc" = 0 ] && [ "$(remote "$R.git" one)" = "$(git -C "$R" rev-parse HEAD)" ] && ! grep -q "pre-push" <<< "$out" \
  && ok "3c every finding accepted: the push goes, in silence" || bad "3c rc=$rc $out"
unset ALLOW_SECRET

# --- 4) clean: silence; and what the list holds for two refs, a merge of main, a remote with no refs here
branch "$R" two; add "$R" fine; a1=$(git -C "$R" rev-parse HEAD); branch "$R" three; add "$R" fine3; a2=$(git -C "$R" rev-parse HEAD)
push "$R" -q origin two three
[ "$rc" = 0 ] && [ -z "$out" ] && [ "$(sort "$TMP/log/commits")" = "$(printf '%s\n%s\n' "$a1" "$a2" | sort)" ] \
  && ok "4 two clean refs: one scan of both, silent" || bad "4 rc=$rc $out / $(cat "$TMP/log/commits")"
branch "$R" m4; add "$R" "PLANTED-onmain"; ALLOW_SECRET=$(sha256 PLANTED-onmain) ALLOW_MAIN_PUSH=1 git -C "$R" push -q origin m4:main 2>/dev/null
branch "$R" five origin/main~1; echo x > "$R/g.txt"; git -C "$R" add g.txt; git -C "$R" commit -qm g
git -C "$R" merge -q --no-edit origin/main 2>/dev/null; push "$R" -q origin five
[ "$rc" = 0 ] && [ "$(sort "$TMP/log/commits")" = "$(git -C "$R" rev-list five --not origin/main | sort)" ] && [ "$(wc -l < "$TMP/log/commits")" = 2 ] \
  && ok "4b a merge of a main the remote has: main's commits are not scanned" || bad "4b rc=$rc $out"
git init -q --bare "$TMP/url.git"; add "$R" more
push "$R" -q "$TMP/url.git" five
[ "$rc" = 0 ] && [ "$(cat "$TMP/log/commits")" = "$(git -C "$R" rev-parse HEAD)" ] \
  && ok "4c a push to a URL: the commits no remote has" || bad "4c rc=$rc $out / $(cat "$TMP/log/commits")"

branch "$R" spaced; add "$R" "PLANTED-spaced" "a spaced subject"; push "$R" origin 'HEAD^{/a spaced subject}:refs/heads/spaced'
[ "$rc" -ne 0 ] && grep -q "BLOCKED — a secret" <<< "$out" && ok "4d a ref typed with spaces in it is scanned" || bad "4d rc=$rc $out"
git -C "$R" tag blobtag "$(git -C "$R" rev-parse HEAD:f.txt)"; push "$R" -q origin blobtag
[ "$rc" = 0 ] && grep -qF "not scanned for secrets: $(git -C "$R" rev-parse --short=12 blobtag) is no commit, and only commits are searched" <<< "$out" \
  && ok "4e a tag of a file, which no commit list holds: not scanned, and it says so" || bad "4e rc=$rc $out"
push "$R" origin blobtag:refs/tags/again spaced; [ "$rc" -ne 0 ] && grep -q "BLOCKED — a secret" <<< "$out" && ok "4f ... and a finding beside it still refuses" || bad "4f rc=$rc $out"
# a source typed with a line break in it: git's one line for the ref reaches the hook as two (TD-446)
branch "$R" broken; add "$R" "PLANTED-broken" "a broken subject"; push "$R" origin $'HEAD^{/a broken subject\n}:refs/heads/broken'
[ "$rc" -ne 0 ] && [ -z "$(remote "$R.git" broken)" ] && grep -q "BLOCKED — a secret" <<< "$out" \
  && ok "4g a ref typed with a line break in it is scanned" || bad "4g rc=$rc $out"
c=$(git -C "$R" rev-parse HEAD); z=$(printf '0%.0s' {1..40}); n=$(runs)
cutoff() {   # <label> <the hook's input>
    out=$(cd "$R" && scripts/git-hooks/pre-push origin url <<< "$2" 2>&1); rc=$?
    [ "$rc" = 0 ] && [ "$(runs)" = "$n" ] && grep -qF "not scanned for secrets: git's ref lines could not be read" <<< "$out" \
      && ok "4h $1: not scanned, and it says so" || bad "4h $1: rc=$rc $out"
}
cutoff "a line cut off" "refs/heads/x $c refs/heads/x"
cutoff "a line cut off in its last sha" "refs/heads/x $c refs/heads/x ${z:0:12}"
cutoff "a whole line, then one cut off" "refs/heads/x $c refs/heads/x $z"$'\n'"refs/heads/y $c"
cutoff "a line whose first id is cut short" "refs/heads/x ${c:0:12} refs/heads/x $z"
# what pushed_refs() reads: several breaks, a blank line, a carriage return, a break at the end of the source, ids of
# sha256, and an ordinary ref and a deletion beside them
got=$(cd "$R/scripts" && python3 - <<'PY'
import check_secrets as cs
a, b, z = "a" * 40, "b" * 64, "0" * 40
print(*(r.local[:1] + str(len(r.local)) + ("+" if r.remote else "") for r in cs.pushed_refs(
    f"HEAD^{{/x\n\ny z\r\n}} {a} refs/heads/one {z}\n(delete) {z} refs/heads/two {a}\n"
    f"HEAD:f\n {b} refs/heads/three {b}\nrefs/heads/four {a} refs/heads/four {a}\n")))
PY
)
[ "$got" = "a40 b64+ a40+" ] && ok "4i every ref is read once, whatever breaks its source holds" || bad "4i $got"

# --- 5) nothing to scan runs no scanner
git -C "$R" push -q origin five 2>/dev/null; n=$(runs)
push "$R" -q origin --delete two; r1=$rc; push "$R" -q origin five:five-again
[ "$r1$rc" = 00 ] && [ -z "$out" ] && [ "$(runs)" = "$n" ] && ok "5 a deletion, and a push of no new commit, run no scanner" || bad "5 $r1 $rc $out runs $n -> $(runs)"

# --- 6) what could not be scanned lets the push go and says so, on stderr alone
i=0
unscanned() {   # <label> <reason, a fixed string>
    i=$((i+1)); branch "$R" "u$i"; add "$R" "line $i"; push "$R" -q origin "u$i"
    [ "$rc" = 0 ] && [ -z "$std" ] && [ "$(remote "$R.git" "u$i")" = "$(git -C "$R" rev-parse HEAD)" ] && grep -qF "pre-push: not scanned for secrets: $2" <<< "$out" \
      && grep -qF ". The push goes on." <<< "$out" && grep -qF 'before you open or merge the pull request (cadence.md §7.20).' <<< "$out" \
      && ok "6 $1: not scanned, and the push goes" || bad "6 $1: rc=$rc std=$std $out"
}
mode fail; unscanned "a scanner that fails" "betterleaks ended with exit 1, and it left no report"
mode garbage; unscanned "a report cut short" "betterleaks ended with exit 0, and its report cannot be read"
mode report incomplete.json 1; unscanned "a scan that is not whole (the real report)" "betterleaks ended with exit 1, and its report is not whole (state: incomplete)"
mode report incomplete.json 0; unscanned "the same with exit 0" "betterleaks ended with exit 0, and its report is not whole"
mode version; unscanned "a report of another version" "betterleaks ended with exit 0, and its report is of version 2"
mode empty1; unscanned "exit 1 with a whole, empty report" "betterleaks ended with exit 1, and its report lists nothing"
PATH="$BARE" unscanned "a missing scanner" "betterleaks is not installed"
grep -qF "cure: install betterleaks 2.0.3 or a later 2.x on your PATH: https://github.com/betterleaks/betterleaks/releases; then run" <<< "$out" \
  && ok "6b a missing scanner: the install line" || bad "6b $out"
mode grep
cp "$R/scripts/check_secrets.py" "$TMP/keep.py"
echo 'raise RuntimeError("x")' > "$R/scripts/check_secrets.py"; unscanned "a script that crashes" "its script ended with exit 1"
echo 'import sys; sys.exit(2)' > "$R/scripts/check_secrets.py"; unscanned "a script that exits 2, as Python does" "its script ended with exit 2"
c=$(git -C "$R" rev-parse HEAD); d=$(git -C "$R" rev-parse origin/main)
grep -qF "run \`$R/scripts/check_secrets.py $c ^$d\`" <<< "$out" && ok "6c the hook's own line gives the command too" || bad "6c $out"
out=$(cd "$R" && CADENCE_REPO_ROOT="$R" scripts/git-hooks/pre-push origin url <<< "refs/heads/x $c refs/heads/x $(printf '0%.0s' {1..40})" 2>&1); rc=$?
[ "$rc" = 0 ] && grep -qF "run \`agent-cadence run check_secrets.py $c ^$d\`" <<< "$out" && ok "6c2 ... with the launcher's word in a pinned repo" || bad "6c2 rc=$rc $out"
out=$(cd "$R" && CADENCE_REPO_ROOT=$' \t' scripts/git-hooks/pre-push origin url <<< "refs/heads/x $c refs/heads/x $(printf '0%.0s' {1..40})" 2>&1); rc=$?
[ "$rc" = 0 ] && grep -qF "run \`$R/scripts/check_secrets.py $c ^$d\`" <<< "$out" && ok "6c3 ... and the script's own path where the variable is blank (TD-476)" || bad "6c3 rc=$rc $out"
rm "$R/scripts/check_secrets.py"; branch "$R" noscript; add "$R" n; push "$R" -q origin noscript
[ "$rc" = 0 ] && grep -qF "not scanned for secrets: no check_secrets.py beside this hook. The push goes on." <<< "$out" \
  && grep -qF "these commits were not scanned (cadence.md §7.20): $(git -C "$R" rev-parse HEAD) ^$d" <<< "$out" \
  && ok "6d a hook with no script beside it names the commits" || bad "6d rc=$rc $out"
alone() { out=$(cd "$R" && scripts/git-hooks/pre-push origin url <<< "$1" 2>&1); }
alone "refs/heads/x $c refs/heads/x"
grep -qF "not scanned (cadence.md §7.20): <the commits you pushed> ^$d" <<< "$out" && ok "6d2 ... and a line cut off is not passed over in silence" || bad "6d2 $out"
b=$(printf 'b%.0s' {1..64}); alone "HEAD^{/x $c y ${z}q"$'\n'"} $b refs/heads/x $b"
grep -qxF "  cure: say in the pull request that these commits were not scanned (cadence.md §7.20): $b ^$d" <<< "$out" \
  && ok "6d3 ... and of a source with a line break, the pushed id alone is named, sha256 too" || bad "6d3 $out"
push "$R" -q origin --delete noscript; [ "$rc" = 0 ] && [ -z "$out" ] && ok "6e ... and says nothing of a deletion" || bad "6e $out"
cp "$TMP/keep.py" "$R/scripts/check_secrets.py"

# --- 7) a report that is not whole but lists a finding refuses; the real reports' shapes
branch "$R" seven; add "$R" seven
mode partial; push "$R" origin seven
[ "$rc" -ne 0 ] && grep -q "pre-push: BLOCKED" <<< "$out" && ok "7 a report that is not whole but lists a finding refuses" || bad "7 rc=$rc $out"
mode report message.json 1; push "$R" origin seven
[ "$rc" -ne 0 ] && grep -q "generic-password in commit [0-9a-f]\{12\}, the commit message, id [0-9a-f]\{64\}" <<< "$out" && ok "7b a finding in a commit message says so" || bad "7b $out"
mode report p12.json 1; blob=$(sed -n 's/.*"git.blob_sha": "\([0-9a-f]*\)".*/\1/p' "$BL_REPORTS/p12.json"); push "$R" origin seven
[ "$rc" -ne 0 ] && grep -qF "pkcs12-file in commit" <<< "$out" && grep -qF "k.zip!cert.p12, id $blob" <<< "$out" \
  && ok "7c a finding with no value, line or fingerprint: its id is the blob's" || bad "7c rc=$rc $out"
ALLOW_SECRET=$blob push "$R" -q origin seven; [ "$rc" = 0 ] && [ -z "$out" ] && ok "7d ... and it is accepted by it" || bad "7d rc=$rc $out"
mode grep

# --- 8) secret-scan = "off" in the main checkout alone
W="$TMP/w"; git -C "$R" worktree add -q -b wt "$W" origin/main
wpush() { add "$W" "PLANTED-w$1"; n=$(runs); push "$W" origin wt; }
mkdir -p "$W/docs"; echo 'secret-scan = "off"' > "$W/docs/cadence.toml"; wpush 1
[ "$rc" -ne 0 ] && ok "8 off on a branch alone: still scanned" || bad "8 rc=$rc $out"
for t in 'secret-scan = "on"' 'secret-scan = [' 'secret-scan = true'; do echo "$t" > "$R/docs/cadence.toml"; push "$W" origin wt
    [ "$rc" -ne 0 ] && grep -q BLOCKED <<< "$out" && ok "8b main checkout says $t: scanned" || bad "8b $t rc=$rc $out"; done
echo 'secret-scan = "off"' > "$R/docs/cadence.toml"; n=$(runs); push "$W" -q origin wt
[ "$rc" = 0 ] && [ -z "$out" ] && [ "$(runs)" = "$n" ] && ok "8c off in the main checkout: nothing scanned, nothing said" || bad "8c rc=$rc $out"
(cd "$W" && "$CS" HEAD >/dev/null); [ $? = 3 ] && ok "8d by hand it scans whatever off says" || bad "8d"
rm "$R/docs/cadence.toml"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
