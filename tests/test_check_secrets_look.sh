#!/usr/bin/env bash
# check_secrets.py by hand (TD-378, cadence.md §7.20): the command a "not scanned" line gives finds what was pushed and
# nothing the remote had, the exits and texts, the settings file, and the hook through a pin. tests/test_check_secrets.sh's
# head says how the stand-in scanner works. Offline.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
. "$DC/tests/fixtures/secrets_repo.sh"
R="$TMP/r"; mkrepo "$R"

# --- 9) the second look: the command, run after the push, finds what was pushed and nothing the remote had
# main holds a finding the remote already has
branch "$R" m4; add "$R" "PLANTED-onmain"; ALLOW_SECRET=$(sha256 PLANTED-onmain) ALLOW_MAIN_PUSH=1 git -C "$R" push -q origin m4:main 2>/dev/null
branch "$R" old; add "$R" "PLANTED-had"; ALLOW_SECRET=$(sha256 PLANTED-had) git -C "$R" push -q origin old 2>/dev/null
add "$R" "PLANTED-new"; git -C "$R" checkout -q main   # the branch pushed is not the one checked out
PATH="$BARE" push "$R" -q origin old; second "$R"
[ "$rc" = 0 ] && [ "$lrc" = 3 ] && grep -q "$(sha256 PLANTED-new)" <<< "$look" && ! grep -q "$(sha256 PLANTED-had)" <<< "$look" \
  && ok "9 a branch not checked out: the command finds the new secret alone" || bad "9 rc=$rc $lrc $out / $look"
branch "$R" todef; add "$R" "PLANTED-todefault"; export ALLOW_MAIN_PUSH=1
PATH="$BARE" push "$R" -q origin todef:main; second "$R"; unset ALLOW_MAIN_PUSH
[ "$rc" = 0 ] && [ "$lrc" = 3 ] && grep -q "$(sha256 PLANTED-todefault)" <<< "$look" && ! grep -q "$(sha256 PLANTED-onmain)" <<< "$look" \
  && ok "9b a push of the default branch: the same" || bad "9b rc=$rc $lrc $out / $look"
git init -q --bare -b main "$TMP/second.git"; git -C "$R" remote add second "$TMP/second.git"
git -C "$R" push -q --no-verify second origin/main~2:refs/heads/main 2>/dev/null; git -C "$R" fetch -q second
branch "$R" both; add "$R" "PLANTED-both"; git -C "$R" push -q --no-verify origin both 2>/dev/null   # origin has it, second does not
PATH="$BARE" push "$R" -q second both; second "$R"
[ "$rc" = 0 ] && [ "$lrc" = 3 ] && grep -q "$(sha256 PLANTED-both)" <<< "$look" && grep -q "$(sha256 PLANTED-onmain)" <<< "$look" \
  && ok "9c a second remote that lacks commits origin has: they are scanned" || bad "9c rc=$rc $lrc $out / $look"

branch "$R" newb; add "$R" "PLANTED-newb"; PATH="$BARE" push "$R" -q origin newb; second "$R"
[ "$rc" = 0 ] && [ "$lrc" = 3 ] && grep -q "$(sha256 PLANTED-newb)" <<< "$look" && ! grep -q "$(sha256 PLANTED-onmain)" <<< "$look" \
  && ok "9d a new branch: its own commits, not the default branch's" || bad "9d rc=$rc $lrc $out / $look"

# --- 10) by hand: the exits, the default, an empty range, the text
H="$CS"
branch "$R" hand; (cd "$R" && "$H") > "$TMP/o"; r0=$?; grep -qxF "check_secrets: nothing scanned: no commit in HEAD ^origin/main" "$TMP/o" && [ $r0 = 0 ] \
  && ok "10 a range with no commit: nothing scanned, never 'no secret found'" || bad "10 $r0 $(cat "$TMP/o")"
add "$R" clean1; add "$R" clean2; (cd "$R" && "$H") > "$TMP/o"; r0=$?
[ $r0 = 0 ] && grep -qxF "check_secrets: no secret found in 2 commits" "$TMP/o" && [ "$(wc -l < "$TMP/log/commits")" = 2 ] && ok "10b the default is the branch's own commits" || bad "10b $r0 $(cat "$TMP/o")"
add "$R" "PLANTED-hand"; (cd "$R" && "$H" HEAD^ ^origin/main) > "$TMP/o"; r0=$?; (cd "$R" && "$H" HEAD "^HEAD^") > "$TMP/o3"; r3=$?
[ $r0$r3 = 03 ] && grep -qF "check_secrets: a secret is in these commits (cadence.md §7.20)." "$TMP/o3" \
  && grep -qF "ALLOW_SECRET=<id>[,<id>] $CS HEAD '^HEAD^', and say so" "$TMP/o3" && grep -qF "if it was ever pushed, tell the person" "$TMP/o3" \
  && ok "10c revisions as git takes them; the refusal by hand" || bad "10c $r0 $r3 $(cat "$TMP/o3")"
(cd "$R" && PATH="$BARE" "$H" HEAD) > "$TMP/o"; r4=$?; (cd "$R" && "$H" nosuch) > "$TMP/o2"; r5=$?
[ $r4$r5 = 44 ] && grep -q "^check_secrets: not scanned for secrets: betterleaks is not installed" "$TMP/o" && grep -q "git rev-list failed: .*nosuch" "$TMP/o2" \
  && ok "10d not scanned by hand is exit 4" || bad "10d $r4 $r5 $(cat "$TMP/o" "$TMP/o2")"
(cd "$R" && CADENCE_REPO_ROOT="$R" PATH="$BARE" "$H" HEAD) | grep -qF 'run `agent-cadence run check_secrets.py HEAD` again' && ok "10e a pinned repo is given the launcher's word" || bad "10e"

# --- 11) the settings file: the tool's own rules, and Doppler's other tokens (made up here, never written whole)
python3 - "$S/check_secrets.toml" <<'PY' && ok "11 the settings extend the tool's rules and match each other kind of Doppler token" || bad "11 the settings file"
import re, sys, tomllib
t = tomllib.load(open(sys.argv[1], "rb"))
assert t["extend"]["useDefault"] is True
(rule,) = t["rules"]
made = "aB3" * 14 + "x"
for kind in ("ct", "st", "sa", "said", "scim", "audit"):
    tok = f"dp.{kind}." + made
    assert re.search(rule["regex"], f'key: "{tok}"'), kind
    assert any(k in tok for k in rule["keywords"]), kind
assert re.search(rule["regex"], "dp.st." + "dev_eu-1." + made)
assert not re.search(rule["regex"], "dp.st." + made[:20]) and not re.search(rule["regex"], "dp.xx." + made)
PY

# --- 12) the main-branch guard refuses as before, and scans nothing
n=$(runs); push "$R" origin hand:main
[ "$rc" -ne 0 ] && grep -q "BLOCKED — direct push to main" <<< "$out" && [ "$(runs)" = "$n" ] && ok "12 the main-branch guard is as before" || bad "12 rc=$rc $out"

# --- 13) through the launcher's word: exit 1 still refuses (the pin's hook, from a made tree)
P="$TMP/p"; mkrepo "$P"; mkdir -p "$TMP/lbin"
printf '#!/usr/bin/env bash\n[ "$1" = hook ] || exit 2\nshift; n=$1; shift\nCADENCE_REPO_ROOT=%q exec %q/git-hooks/"$n" "$@"\n' "$P" "$S" > "$TMP/lbin/agent-cadence"; chmod +x "$TMP/lbin/agent-cadence"
printf '[agent-cadence]\nsource = "x"\n' > "$P/docs/cadence.toml"
branch "$P" pin; add "$P" "PLANTED-pin"; PATH="$TMP/lbin:$PATH" push "$P" origin pin; r1=$rc; o1=$out
PATH="$TMP/lbin:$BARE" push "$P" -q origin pin
[ $r1 -ne 0 ] && grep -q "pre-push: BLOCKED — a secret" <<< "$o1" && [ $rc = 0 ] && grep -qF 'run `agent-cadence run check_secrets.py ' <<< "$out" \
  && ok "13 a pinned repo: refused through the launcher, and given its word" || bad "13 $r1 $rc $o1 / $out"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
