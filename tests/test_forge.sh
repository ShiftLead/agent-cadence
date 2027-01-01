#!/usr/bin/env bash
# TD-103: the forge adapter. scripts/forge.py is the one place a script runs the forge's CLI;
# the `forge` setting picks the backend (auto / github / gitlab / bitbucket / gitea / none); an unsupported forge
# reads "PRs not checked" from every caller, never an empty answer; a `host/owner/repo` line in
# remote_repos.txt / no_auto_delete.txt equals its `owner/repo` form on github.com; the squash's
# parent count comes from git when the clone holds the merge commit.
#
# Offline: origins are only named, never fetched; `gh` is a PATH shim that logs every call.
# HOME, XDG_CONFIG_HOME, AGENT_CADENCE_REG_DIR and git config are temp.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$DC/files/scripts"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset CADENCE_FORGE
mkdir -p "$HOME" "$AGENT_CADENCE_REG_DIR"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

BIN="$TMP/bin"; mkdir -p "$BIN"
cat > "$BIN/gh" <<'SHIM'
#!/usr/bin/env bash
echo "$*" >> "$GH_LOG"
case "$1 $2" in
  "pr list") echo '[]'; exit 0 ;;
  "pr view") cat "$GH_PRVIEW"; exit 0 ;;
  "auth status") exit 0 ;;
esac
echo "gh-shim: unhandled: $*" >&2; exit 64
SHIM
chmod +x "$BIN/gh"
export PATH="$BIN:$PATH" GH_LOG="$TMP/gh.log"
R="$TMP/repo"; git init -q -b main "$R"; git -C "$R" commit -q --allow-empty -m base
seturl() { git -C "$R" remote remove origin 2>/dev/null; [ -n "$1" ] && git -C "$R" remote add origin "$1"; : > "$GH_LOG"; }
classify() { (cd "$R" && python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import forge; print(*forge.origin_forge("."))' "$S"); }

# 1. the forge key decides, origin's host only under auto
seturl https://ghe.example.com/Org/Thing.git
[ "$(classify)" = "other ghe.example.com" ] && ok "1a auto: an unknown host is other, never GitHub" || bad "1a: $(classify)"
[ "$(CADENCE_FORGE=github classify)" = "github org/thing" ] && ok "1b forge=github: a GitHub under another host reads as GitHub" || bad "1b: $(CADENCE_FORGE=github classify)"
mkdir -p "$R/docs"; printf 'forge = "github"\n' > "$R/docs/cadence.toml"
[ "$(classify)" = "github org/thing" ] && ok "1c forge=github read from docs/cadence.toml" || bad "1c: $(classify)"
rm "$R/docs/cadence.toml"
seturl https://github.com/o/r.git
[ "$(CADENCE_FORGE=gitlab classify)" = "gitlab github.com/o/r" ] && ok "1d forge=gitlab: GitLab, whatever the host (TD-104)" || bad "1d: $(CADENCE_FORGE=gitlab classify)"
[ "$(CADENCE_FORGE=none classify)" = "other none" ] && ok "1e forge=none: other (TD-105)" || bad "1e: $(CADENCE_FORGE=none classify)"
[ "$(CADENCE_FORGE=bitbuckt classify)" = "other !bitbuckt" ] && ok "1f an unknown forge value is other, naming it" || bad "1f: $(CADENCE_FORGE=bitbuckt classify)"
out=$(cd "$R" && CADENCE_FORGE=bitbuckt python3 "$S/check_cadence.py" --pr 1 2>&1)
grep -q "the forge setting 'bitbuckt' is not one of auto, github, gitlab, bitbucket, gitea, none" <<< "$out" && ! grep -q "origin is" <<< "$out" && ok "1h a bad setting is named as the setting, not blamed on origin" || bad "1h: $out"
[ "$(classify)" = "github o/r" ] && ok "1g auto on github.com: github, owner/repo" || bad "1g: $(classify)"

# 2. an unsupported forge says "PRs not checked" from every caller, and asks gh nothing
seturl https://gitea.example/o/r.git
out=$(cd "$R" && python3 "$S/check_cadence.py" --pr 1 2>&1); rc=$?
[ "$rc" = 2 ] && grep -q "CANNOT CHECK: PRs not checked: origin is gitea.example" <<< "$out" && ok "2a check_cadence.py: CANNOT CHECK, exit 2" || bad "2a rc=$rc: $out"
out=$(cd "$R" && python3 "$S/forge.py" check 2>&1); rc=$?
[ "$rc" = 2 ] && grep -q "PRs not checked" <<< "$out" && ok "2c forge.py check: the line, exit 2" || bad "2c rc=$rc: $out"
out=$(bash "$S/adopt_repo_settings.sh" --check gitea.example/o/r 2>&1); rc=$?
[ "$rc" = 2 ] && grep -q "cannot verify: PRs not checked: origin is gitea.example" <<< "$out" && ok "2d adopt_repo_settings.sh host/owner/repo off GitHub: cannot verify, exit 2" || bad "2d rc=$rc: $out"
nudge=$(python3 - "$S" "$R" <<'PY'
import sys, pathlib, time
sys.path.insert(0, sys.argv[1]); import nudge_user_attention as N
root = pathlib.Path(sys.argv[2])
print(N.open_pr_lines(root, time.monotonic() + 30)[0])
print(N.settings_line(root, {"t": 0.0, "hit": False}))
PY
)
grep -q "^⚠ PRs not checked: origin is gitea.example" <<< "$nudge" && grep -q "^⚙ repo settings not checked: origin is gitea.example" <<< "$nudge" \
  && ok "2e the nudge's open-PR and settings lines: not checked" || bad "2e: $nudge"
[ ! -s "$GH_LOG" ] && ok "2f no gh call for an unsupported forge" || bad "2f gh was asked: $(cat "$GH_LOG")"
seturl https://github.com/o/r.git
out=$(cd "$R" && CADENCE_FORGE=none python3 "$S/check_cadence.py" --pr 1 2>&1)
grep -q 'forge = "none"' <<< "$out" && grep -q TD-105 <<< "$out" && ok "2g forge=none names itself and TD-105" || bad "2g: $out"

# 3. a host/owner/repo line equals its owner/repo form
py3() { python3 - "$S" "$@"; }
[ "$(py3 <<'PY'
import sys; sys.path.insert(0, sys.argv[1]); import forge as F
print(F.repo_key("github.com/O/R") == F.repo_key("o/r") == ("github.com", "o/r"), F.repo_key("gitlab.example.com/a/b"), F.repo_key("nope"))
PY
)" = "True ('gitlab.example.com', 'a/b') None" ] && ok "3a repo_key: github.com/O/R == o/r; another host kept; junk None" || bad "3a"
printf 'Alpha/One\ngithub.com/beta/two  # stacked\n' > "$AGENT_CADENCE_REG_DIR/no_auto_delete.txt"
got=$(py3 <<'PY'
import sys; sys.path.insert(0, sys.argv[1]); import nudge_user_attention as N
print(sorted(N._no_auto_delete()))
PY
)
[ "$got" = "['alpha/one', 'beta/two']" ] && ok "3b no_auto_delete.txt: both forms name the same repo" || bad "3b: $got"
printf 'someowner\ngithub.com/c/d\ne/f\ngitlab.com/g/h\ngitlab.com/grp\ngitlab.com\nexample.org/x/y\n' > "$AGENT_CADENCE_REG_DIR/remote_repos.txt"
got=$(py3 <<'PY'
import sys; sys.path.insert(0, sys.argv[1]); import nudge_user_attention as N
print(N._read_remote_filter())
PY
)
[ "$got" = "({'github.com': {'discover': False, 'owners': ['someowner'], 'repos': ['c/d', 'e/f']}, 'gitlab.com': {'discover': True, 'owners': ['grp'], 'repos': ['g/h']}}, ['example.org/x/y'])" ] && ok "3c remote_repos.txt: github.com/c/d reads as c/d; a GitLab host's group, project and bare host (TD-110); another host set aside" || bad "3c: $got"

# 4. the squash's parents from git when the clone holds the merge commit; the forge otherwise
git -C "$R" commit -q --allow-empty -m "squash (#1)"
SQ=$(git -C "$R" rev-parse HEAD)
got=$(py3 "$R" "$SQ" <<'PY'
import sys; sys.path.insert(0, sys.argv[1]); import check_cadence as C
class Forge:
    def commit_parents(self, sha): return f"forge:{sha}"
C.FORGE = Forge(); C._FETCHED.add(sys.argv[2])
print(C.merge_parents(sys.argv[3], sys.argv[2]), C.merge_parents("abc1234", sys.argv[2]))
PY
)
[ "$got" = "1 forge:abc1234" ] && ok "4 merge_parents: git for a commit in the clone, the forge for one that is not" || bad "4: $got"

# 4b. a shallow clone's boundary commit lists no parents: never read as "0 parents, not a squash"
SH="$TMP/shallow"; git clone -q --depth 1 "file://$R" "$SH" 2>/dev/null
got=$(py3 "$SH" "$(git -C "$SH" rev-parse HEAD)" <<'PY'
import sys; sys.path.insert(0, sys.argv[1]); import check_cadence as C
class Forge:
    def commit_parents(self, sha): return "forge"
C.FORGE = Forge(); C._FETCHED.add(sys.argv[2])
print(C.merge_parents(sys.argv[3], sys.argv[2]))
PY
)
[ "$got" = forge ] && ok "4b merge_parents: a shallow boundary (0 parents from git) asks the forge" || bad "4b: $got"

# 4c. a remote_repos.txt naming only other hosts is still a filter: no discovery of the user's GitHub
printf 'example.org/g/h\n' > "$AGENT_CADENCE_REG_DIR/remote_repos.txt"; : > "$GH_LOG"
out=$(py3 <<'PY'
import sys, datetime; sys.path.insert(0, sys.argv[1]); import nudge_user_attention as N
print("\n".join(N.remote_tier([], datetime.date.today())))
PY
)
grep -q "not covered (first: example.org/g/h" <<< "$out" && ! grep -q "user" "$GH_LOG" && ok "4c only other-host lines: reported, and no user/org discovery" || bad "4c: $out / $(cat "$GH_LOG")"

# 5. Done when (TD-103): no script outside forge.py runs gh: every file git tracks under files/scripts, the
#    hooks and the vendored package too (cadence.md §7.10.1, TD-373). It searches the text: a quoted "gh"
#    alone, or gh and one of its commands, outside a comment. Not held: gh run through a variable, by its full
#    path or with a command the list lacks, and what follows a `#` on its line (`${#a[@]}` is read as one too).
gh_calls() { # $1 a checkout: its lines that run gh; "nothing read" when it tracks no such file
  local files; mapfile -d '' files < <(git -C "$1" ls-files -z -- files/scripts ':!files/scripts/forge.py')
  [ "${#files[@]}" -gt 0 ] || { echo "nothing read under files/scripts"; return; }
  (cd "$1" && grep -HnE "^[^#]*([\"']gh[\"']|\\bgh (-|(pr|api|auth|repo|run|issue|release|workflow|label|search|secret|variable|ruleset|status|browse|gist|cache|config|extension|alias)\\b)|command -v gh\\b)" "${files[@]}")
}
hits=$(gh_calls "$DC")
[ -z "$hits" ] && ok "5 no gh call outside forge.py (files/scripts)" || bad "5 only forge.py runs gh (AGENTS.md, Conventions this repo enforces on itself): $hits"
G5="$TMP/g5"; mkdir -p "$G5/files/scripts/git-hooks" "$G5/files/scripts/ledgerboard"; git init -q "$G5"
[ "$(gh_calls "$G5")" = "nothing read under files/scripts" ] && ok "5 a tree with no scripts is no pass" || bad "5 an empty tree passed"
printf 'gh pr view 1\n' > "$G5/files/scripts/git-hooks/pre-push"; printf 'run(["gh", "x"])\n' > "$G5/files/scripts/ledgerboard/board.py"
printf "run(['gh', 'x'])\n" > "$G5/files/scripts/a.py"; printf 'x=$(gh run list)\n' > "$G5/files/scripts/b.sh"
printf 'command -v gh || exit\n' > "$G5/files/scripts/c.sh"
printf '# gh pr view\nx = 1  # one gh call\n' > "$G5/files/scripts/clean.py"; printf 'run(["gh"])\n' > "$G5/files/scripts/forge.py"
git -C "$G5" add -A
got=$(gh_calls "$G5" | cut -d: -f1 | sort | tr '\n' ' ')
[ "$got" = "files/scripts/a.py files/scripts/b.sh files/scripts/c.sh files/scripts/git-hooks/pre-push files/scripts/ledgerboard/board.py " ] \
  && ok "5 the search finds a call in a hook, a package, either quote and a listed command, and passes a comment" || bad "5 found: $got"

# 6. TD-114: `forge.py nothing-left N` — exit 0 when every file the PR changed is already the
# same on origin/<base> (landed by another PR), 1 when one differs, 2 when git here cannot tell
N="$TMP/nl"; git init -q --bare -b main "$N.git"; git clone -q "$N.git" "$N" 2>/dev/null
git -C "$N" commit -q --allow-empty -m base; git -C "$N" push -q -u origin main 2>/dev/null
git -C "$N" remote set-url origin https://github.com/o/r.git; git -C "$N" remote set-url --push origin "$N.git"
git -C "$N" checkout -q -b landed; echo x > "$N/f"; git -C "$N" add f; git -C "$N" commit -qm landed
git -C "$N" checkout -q -b live main; echo y > "$N/g"; git -C "$N" add g; git -C "$N" commit -qm live
git -C "$N" checkout -q main; echo x > "$N/f"; git -C "$N" add f; git -C "$N" commit -qm "stacked PR, squashed"
git -C "$N" push -q origin main 2>/dev/null; git -C "$N" update-ref refs/remotes/origin/main main
export GH_PRVIEW="$TMP/prview.json"
nl() { printf '{"number":%s,"state":"%s","baseRefName":"main","headRefOid":"%s"}' "$1" "${3:-OPEN}" "$2" > "$GH_PRVIEW"; (cd "$N" && python3 "$S/forge.py" nothing-left "$1" 2>&1); }
out=$(nl 3 "$(git -C "$N" rev-parse landed)"); rc=$?
[ $rc = 0 ] && [ "$out" = "#3 nothing left to merge — close it as superseded" ] && ok "6a landed by another PR: exit 0, superseded" || bad "6a rc=$rc: $out"
out=$(nl 4 "$(git -C "$N" rev-parse live)"); rc=$?
[ $rc = 1 ] && grep -q "#4 has changes left to merge" <<< "$out" && ok "6b a change main lacks: exit 1" || bad "6b rc=$rc: $out"
out=$(nl 3 "$(git -C "$N" rev-parse landed)" MERGED); rc=$?
[ $rc = 1 ] && [ "$out" = "#3 is merged, not open — nothing to close" ] && ok "6d a PR that is not open: exit 1, never superseded" || bad "6d rc=$rc: $out"
out=$(nl 5 0123456789abcdef0123456789abcdef01234567); rc=$?
[ $rc = 2 ] && grep -q "cannot tell" <<< "$out" && ok "6c a head not fetched here: exit 2, cannot tell" || bad "6c rc=$rc: $out"

# 7. the PR record carries created_at (TD-218: a lift PR's lower bound), asked of gh in PR_FIELDS
: > "$GH_LOG"
printf '{"number":7,"state":"OPEN","createdAt":"2026-01-02T03:04:05Z","mergedAt":null}' > "$GH_PRVIEW"
out=$(cd "$N" && python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import forge; r = forge.backend(".").pr(7); print(r["created_at"], r["merged_at"])' "$S" 2>&1)
[ "$out" = "2026-01-02T03:04:05Z None" ] && grep -q -- '--json .*createdAt' "$GH_LOG" \
  && ok "7a pr() asks gh for createdAt and maps it to created_at" || bad "7a: $out $(cat "$GH_LOG")"

# 8. TD-224: the record carries how many commits the PR had, asked of gh in PR_FIELDS; none asked, None
: > "$GH_LOG"
printf '{"number":8,"state":"MERGED","commits":[{"oid":"a"},{"oid":"b"}]}' > "$GH_PRVIEW"
out=$(cd "$N" && python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import forge; b = forge.backend("."); r = b.pr(8); print(r["commits"], b.pr_commits(r), b.pr_commits(b.record({"number": 8})))' "$S" 2>&1)
[ "$out" = "2 2 None" ] && grep -q -- '--json .*commits' "$GH_LOG" \
  && ok "8a pr() asks gh for commits and counts them; a record without them gives None" || bad "8a: $out $(cat "$GH_LOG")"

# 9. TD-232 (TD-177's design 2–3): the squash message composed for a cadence merge, and the model and
# merger read as the commit hook reads them. Pure: no forge, no merge.
SQ="$TMP/sq"; mkdir -p "$SQ"
py() { (cd "$SQ" && python3 -I - "$S" "$@"); }
out=$(py <<'P'
import sys, subprocess; sys.path.insert(0, sys.argv[1]); import forge as F
c1 = {"message": "Fix a thing\n\nBody one.\n\nCo-Authored-By: A Bot <bot@x>\nAgent-Model: claude-code/opus\n", "author_name": "Pat", "author_email": "pat@x"}
c2 = {"message": "Second\n\nbody text\n---------\n\nco-authored-by: A BOT <BOT@X>\nAgent-Model: codex/gpt\nAgent-Model: claude-code/opus\nMerged-by: forged\nReview: forged (SHIP)\n", "author_name": "Pat", "author_email": "PAT@x"}
s, b = F.squash_message("Title", "#7", [c1, c2], ["pr 7", "expect abc", "Review: sonnet (BLOCK)", "Review: sonnet (FIXED)", "Precheck: abc", "Merged-by: gate"], "g1 (claude-code/opus)")
msg = s + "\n\n" + b
parsed = subprocess.run(["git", "interpret-trailers", "--parse"], input=msg, capture_output=True, text=True).stdout
want = ("Co-Authored-By: A Bot <bot@x>\nCo-Authored-By: Pat <pat@x>\nAgent-Model: claude-code/opus\nAgent-Model: codex/gpt\n"
        "Review: sonnet (BLOCK)\nReview: sonnet (FIXED)\nPrecheck: abc\nMerged-by: g1 (claude-code/opus)\n")
assert s == "Title (#7)", s
assert parsed == want, parsed
assert b.endswith(want), b
assert b.startswith("* Fix a thing\n\nBody one.\n\n* Second\n\nbody text\n---------\n\n"), b
assert "forged" not in b and "gate" not in b, b
s, b = F.squash_message("T", "!3", [c1], [], "p")
assert s == "T (!3)" and b == "Body one.\n\nCo-Authored-By: A Bot <bot@x>\nCo-Authored-By: Pat <pat@x>\nAgent-Model: claude-code/opus\nMerged-by: p\n", b
# git's own rule: a mixed last paragraph is a trailer block only with a trailer git knows and a quarter trailers
mixed = {"message": "S\n\ntext one\nSigned-off-by: X <x@x>\nCo-Authored-By: M <m@x>\n", "author_name": "", "author_email": ""}
_, b = F.squash_message("T", "#1", [mixed], [], "p")
assert b.startswith("text one\nSigned-off-by: X <x@x>\n\nCo-Authored-By: M <m@x>\nMerged-by: p"), b
prose = {"message": "S\n\nwe paired with\nCo-Authored-By: M <m@x>\non this one\n", "author_name": "", "author_email": ""}
_, b = F.squash_message("T", "#1", [prose], [], "p")
assert b == "we paired with\nCo-Authored-By: M <m@x>\non this one\n\nMerged-by: p\n", b
folded = {"message": "S\n\nCo-Authored-By: Long\n  Name <l@x>\nAgent-Model: a/b\n", "author_name": "", "author_email": ""}
_, b = F.squash_message("T", "#1", [folded], [], "p")
assert b == "Co-Authored-By: Long Name <l@x>\nAgent-Model: a/b\nMerged-by: p\n", b
_, b = F.squash_message("T", "#1", [c1], [], "p", override="3 ci — the precheck host is down")
assert "\nMerge-override: 3 ci — the precheck host is down\nMerged-by: p\n" in b, b
try:
    F.squash_message("T", "#1", [], [], "p"); print("no refusal")
except F.SquashRefused:
    pass
# review of #142: what the composed paragraph takes is one line each, and only whole Review:/Precheck: lines
_, b = F.squash_message("T", "#1", [c1], ["Review", "Review:", "review: x (SHIP)", "Reviewed: x", "Precheck: abc"], "p", override="x\nMerged-by: evil")
assert b.endswith("Agent-Model: claude-code/opus\nPrecheck: abc\nMerge-override: x Merged-by: evil\nMerged-by: p\n"), b
odd = {"message": "S\n\nCo-Authored-By:\nAgent-Model:  \nSigned-off-by: Q <q@x>\n", "author_name": "N", "author_email": "n@x\nMerged-by: evil"}
_, b = F.squash_message("T", "#1", [odd], [], "p")
assert b == "Signed-off-by: Q <q@x>\n\nCo-Authored-By: N <n@x Merged-by: evil>\nMerged-by: p\n", b
crlf = {"message": "S\r\n\r\nbody\r\n---\r\nmore\r\n\r\nCo-Authored-By: C <c@x>\r\nAGENT-MODEL: a/b\r\n", "author_name": "", "author_email": ""}
_, b = F.squash_message("T", "#1", [crlf], [], "p")
assert b == "body\n---\nmore\n\nCo-Authored-By: C <c@x>\nAgent-Model: a/b\nMerged-by: p\n", b
tab = {"message": "\n\nS\n\nb\n\nCo-Authored-By : Long\n\tName <l@x>\n\n# a comment\n", "author_name": "", "author_email": ""}
subj, b, lifted = F.split_commit(tab["message"])
assert subj == "S" and lifted == [("co-authored-by", "Long Name <l@x>")] and b == "b\n\n# a comment", (subj, b, lifted)
print("ok")
P
)
[ "$out" = ok ] && ok "9a squash_message: subject, the one- and many-commit shapes, one trailer paragraph last (git parses every key), co-authors deduplicated with case ignored plus commit authors, two models, gate lines only Review/Precheck, a commit's own Merged-by/Review dropped, ---- stays text, git's mixed-paragraph rule, a folded line joined, Merge-override, no commits refused" || bad "9a: $out"

out=$(py "$SQ" <<'P'
import sys, os; sys.path.insert(0, sys.argv[1]); import forge as F
d = sys.argv[2]
def f(name, data):
    p = os.path.join(d, name); open(p, "wb").write(data); return p
cases = [
    ({"AGENT_MODEL": "claude-code/opus"}, "claude-code/opus"),
    ({"AGENT_MODEL_FILE": f("m1", b"codex/gpt-5\nignored\n"), "AGENT_MODEL": "x/y"}, "codex/gpt-5"),
    ({"AGENT_MODEL_FILE": f("m2", b"\r\n"), "AGENT_MODEL": "x/y"}, None),          # a CR is not empty: stripped, then fails
    ({"AGENT_MODEL_FILE": f("m3", b"\nnext\n"), "AGENT_MODEL": "x/y"}, "x/y"),     # an empty first line falls through
    ({"AGENT_MODEL_FILE": f("m4", b""), "AGENT_MODEL": "x/y"}, "x/y"),             # an empty file too
    ({"AGENT_MODEL_FILE": f("m5", b"  a/b c\r\n")}, "a/b c"),                       # CRLF and edge blanks stripped
    ({"AGENT_MODEL_FILE": f("m6", b"a/b")}, "a/b"),                                 # an unterminated line counts
    ({"AGENT_MODEL_FILE": f("m7", b"ab\0cd\n")}, "abcd"),                           # NUL dropped, as read -r drops it
    ({"AGENT_MODEL_FILE": f("m8", b"\va/b\f\n")}, "a/b"),                           # \v and \f are C-locale blanks
    ({"AGENT_MODEL": "a  b"}, None),                                                # two spaces
    ({"AGENT_MODEL": "a\tb"}, None),                                                # a tab inside
    ({"AGENT_MODEL": " a/b"}, None),                                           # a non-ASCII space at an edge
    ({"AGENT_MODEL": "modèle"}, None),                                              # non-ASCII
    ({"AGENT_MODEL_FILE": f("m9", b"a\xffb\n")}, None),                             # invalid UTF-8
    ({"AGENT_MODEL": "m" * 120}, "m" * 120),
    ({"AGENT_MODEL": "m" * 121}, None),
    ({"AGENT_MODEL_FILE": f("m10", b"bad  value\n"), "AGENT_MODEL": "x/y"}, None),  # a failing value never falls back
    ({"AGENT_MODEL_FILE": d, "AGENT_MODEL": "x/y"}, "x/y"),                         # a directory is not a file
]
for env, want in cases:
    got = F.agent_model(env)
    assert got == want, (env, got, want)
assert F.merged_by({"AGENT_NAME": "g1", "AGENT_MODEL": "a/b"}, "Pat") == "g1 (a/b)"
assert F.merged_by({"AGENT_NAME": "g1"}, "Pat") == "g1"
assert F.merged_by({"AGENT_MODEL": "a/b"}, "Pat  Smith") == "Pat Smith"
assert F.merged_by({"AGENT_NAME": "", "AGENT_MODEL": "a/b"}, "Pat") == "Pat"
for env, user in (({"AGENT_NAME": "g 1"}, "Pat"), ({"AGENT_NAME": "g1\n"}, "Pat"), ({}, ""), ({}, None)):
    try:
        F.merged_by(env, user); print("no refusal", env, user); break
    except F.SquashRefused:
        pass
else:
    print("ok")
P
)
[ "$out" = ok ] && ok "9b agent_model and merged_by read as the hook reads (file first, empty falls through, C-locale strip, NUL dropped, ASCII words single-spaced, 120 bytes, no fallback after a fail); a bad AGENT_NAME or no name refuses" || bad "9b: $out"

# 10. TD-232: `forge.py squash-message` against a gh shim for the reads — it writes subject, body and
# sha, calls no merge, and refuses what it cannot compose whole.
B2="$TMP/bin2"; mkdir -p "$B2"; QF="$TMP/q"; mkdir -p "$QF"
cat > "$B2/gh" <<'SHIM'
#!/usr/bin/env bash
echo "$*" >> "$GH_LOG"
case "$*" in
  "pr view"*) cat "$QF/pr.json" ;;
  "api --paginate repos/{owner}/{repo}/pulls/"*"/commits") cat "$QF/commits.json" ;;
  "api repos/{owner}/{repo}/pulls/"*) cat "$QF/count.json" ;;
  *) echo "gh-shim2: unhandled: $*" >&2; exit 64 ;;
esac
SHIM
chmod +x "$B2/gh"
Q="$TMP/qrepo"; git init -q -b main "$Q"; git -C "$Q" remote add origin git@github.com:o/r.git
git -C "$Q" config user.name "Pat Person"
echo '{"number":9,"title":"Add\na thing","state":"OPEN","headRefOid":"fff9999","commits":[{},{}]}' > "$QF/pr.json"
# gh --paginate writes the pages back to back
printf '%s%s' '[{"commit":{"message":"one\n\nCo-Authored-By: g1 <g1@x>\nAgent-Model: a/b\n","author":{"name":"Pat","email":"pat@x"}}}]' \
  '[{"commit":{"message":"two\n\nbody two\n","author":{"name":"Pat","email":"pat@x"}}}]' > "$QF/commits.json"
echo '{"commits":2}' > "$QF/count.json"
printf 'pr 9\nexpect abc1234\nReview: sonnet (SHIP)\nPrecheck: abc1234\n' > "$QF/gate"
sq() { (cd "$Q" && PATH="$B2:$PATH" QF="$QF" python3 "$S/forge.py" squash-message "$@" 2>&1); }
: > "$GH_LOG"; out=$(env -u AGENT_MODEL_FILE AGENT_NAME=g1 AGENT_MODEL=a/b bash -c "$(declare -f sq); S='$S' Q='$Q' QF='$QF' B2='$B2' sq 9 --gate '$QF/gate' --out '$QF/o1'"); rc=$?
want=$(printf '* one\n\n* two\n\nbody two\n\nCo-Authored-By: g1 <g1@x>\nCo-Authored-By: Pat <pat@x>\nAgent-Model: a/b\nReview: sonnet (SHIP)\nPrecheck: abc1234\nMerged-by: g1 (a/b)')
[ $rc -eq 0 ] && [ "$(cat "$QF/o1/subject")" = "Add a thing (#9)" ] && [ "$(cat "$QF/o1/body")" = "$want" ] && [ "$(cat "$QF/o1/sha")" = abc1234 ] \
  && ! grep -qE "^pr merge|/merge( |$)" "$GH_LOG" \
  && ok "10a squash-message writes subject, body (pages joined, trailers last, Merged-by with the model) and sha, and calls no merge" || bad "10a rc=$rc $out | $(cat "$QF/o1/body" 2>/dev/null) | $(cat "$GH_LOG")"
out=$(env -u AGENT_NAME -u AGENT_MODEL -u AGENT_MODEL_FILE bash -c "$(declare -f sq); S='$S' Q='$Q' QF='$QF' B2='$B2' sq 9 --gate '$QF/gate' --out '$QF/o2'"); rc=$?
[ $rc -eq 0 ] && [ "$(tail -1 "$QF/o2/body")" = "Merged-by: Pat Person" ] && ok "10b no AGENT_NAME: Merged-by is git's user.name" || bad "10b rc=$rc $out"
out=$(env AGENT_NAME=g1 AGENT_MODEL=x/y AGENT_MODEL_FILE="$QF/model" bash -c "printf 'a/file\n' > '$QF/model'; $(declare -f sq); S='$S' Q='$Q' QF='$QF' B2='$B2' sq 9 --gate '$QF/gate' --out '$QF/o3'"); rc=$?
[ $rc -eq 0 ] && [ "$(tail -1 "$QF/o3/body")" = "Merged-by: g1 (a/file)" ] && ok "10c AGENT_MODEL_FILE takes precedence over AGENT_MODEL" || bad "10c rc=$rc $out"
refuse() {  # <label> <expect-in-stderr> <args...>
  local label=$1 want=$2; shift 2; rm -rf "$QF/or"
  out=$(env AGENT_NAME="${AN-g1}" bash -c "$(declare -f sq); S='$S' Q='$Q' QF='$QF' B2='$B2' sq $*"); rc=$?
  [ $rc -eq 2 ] && echo "$out" | grep -q -- "$want" && [ ! -e "$QF/or/body" ] && [ ! -e "$QF/or/subject" ] && [ ! -e "$QF/or/sha" ] && ok "$label" || bad "$label: rc=$rc $out"
}
refuse "10d no gate file refuses" "no gate file" 9 --gate "$QF/none" --out "$QF/or"
: > "$QF/empty"; refuse "10e an empty gate file (the gate could not read the PR) refuses" "is empty" 9 --gate "$QF/empty" --out "$QF/or"
printf 'pr 8\nexpect abc1234\n' > "$QF/g8"; refuse "10f another PR's gate file refuses" "not PR 9's" 9 --gate "$QF/g8" --out "$QF/or"
printf 'pr 9\nReview: x (SHIP)\n' > "$QF/gnx"; refuse "10g a gate file with no expect refuses" "names no head" 9 --gate "$QF/gnx" --out "$QF/or"
printf 'pr 9\nexpect abc1234\nunverified 3 ci\n' > "$QF/gu"; refuse "10h an unverified gate file refuses without --unverified" "did not pass" 9 --gate "$QF/gu" --out "$QF/or"
printf 'pr 90\nexpect abc1234\n' > "$QF/g90"; refuse "10f2 PR 90's gate file is not PR 9's" "not PR 9's" 9 --gate "$QF/g90" --out "$QF/or"
printf 'pr 9\nexpect abc1234\nunverified\n' > "$QF/gbare"; refuse "10h2 a bare unverified mark refuses, never read as a pass" "is not \`unverified" 9 --gate "$QF/gbare" --out "$QF/or"
mkdir -p "$QF/or"; for x in subject body sha; do echo stale > "$QF/or/$x"; done
: > "$GH_LOG"; refuse "10h3 an unverified file refuses before any forge read, and leaves no earlier run's files" "did not pass" 9 --gate "$QF/gu" --out "$QF/or"
[ ! -s "$GH_LOG" ] && ok "10h4 no gh call before the gate file is judged" || bad "10h4: $(cat "$GH_LOG")"
refuse "10i --unverified with a gate file that passed refuses" "nothing to override" 9 --gate "$QF/gate" --out "$QF/or" --unverified "'because'"
AN="g 1" refuse "10j a bad AGENT_NAME refuses, never the person's name" "is not \[A-Za-z0-9._-\]" 9 --gate "$QF/gate" --out "$QF/or"
echo '{"commits":3}' > "$QF/count.json"; refuse "10k a list shorter than the PR's count refuses" "lists 2 commit(s) but counts 3" 9 --gate "$QF/gate" --out "$QF/or"
echo '{"commits":1}' > "$QF/count.json"; refuse "10k2 a list longer than the PR's count refuses" "lists 2 commit(s) but counts 1" 9 --gate "$QF/gate" --out "$QF/or"
echo '{}' > "$QF/count.json"; refuse "10k3 no count refuses" "but counts None" 9 --gate "$QF/gate" --out "$QF/or"
echo '{"commits":0}' > "$QF/count.json"; echo '[]' > "$QF/commits.json"; refuse "10l zero commits refuse" "no commits" 9 --gate "$QF/gate" --out "$QF/or"
printf '%s%s' '[{"commit":{"message":"one\n","author":{"name":"Pat","email":"pat@x"}}}]' '[{"commit":{"message":"two\n","author":{"name":"Pat","email":"pat@x"}}}]' > "$QF/commits.json"
echo '{"commits":2}' > "$QF/count.json"
printf 'pr 9\nexpect abc1234\nReview: x (SHIP)\nunverified 3 ci\n' > "$QF/gu"
out=$(env -u AGENT_MODEL -u AGENT_MODEL_FILE AGENT_NAME=g1 bash -c "$(declare -f sq); S='$S' Q='$Q' QF='$QF' B2='$B2' sq 9 --gate '$QF/gu' --out '$QF/o4' --unverified \"\$(printf 'the host\nis down')\""); rc=$?
[ $rc -eq 0 ] && [ "$(cat "$QF/o4/body")" = "$(printf '* one\n\n* two\n\nCo-Authored-By: Pat <pat@x>\nMerge-override: 3 ci — the host is down\nMerged-by: g1')" ] \
  && ok "10m --unverified composes an unverified gate file, its why on one Merge-override line" || bad "10m rc=$rc $out $(cat "$QF/o4/body" 2>/dev/null)"
long=$(python3 -c 'print("é" * 150)')
out=$(env AGENT_NAME=g1 bash -c "$(declare -f sq); S='$S' Q='$Q' QF='$QF' B2='$B2' sq 9 --gate '$QF/gu' --out '$QF/o5' --unverified '$long'"); rc=$?
[ $rc -eq 0 ] && [ "$(grep '^Merge-override:' "$QF/o5/body")" = "Merge-override: 3 ci — $(python3 -c 'print("é" * 100)')" ] \
  && ok "10m2 the why is cut at 200 bytes, never inside a character" || bad "10m2 rc=$rc $out $(grep Merge "$QF/o5/body")"
out=$(cd "$Q" && python3 -I - "$S" <<'P'
import sys; sys.path.insert(0, sys.argv[1]); import forge as F
g = F.GitLab(slug="gitlab.com/o/r")
g._get = lambda ep, paginate=False: [{"message": "new", "author_name": "B", "author_email": "b@x"}, {"message": "old", "author_name": "A", "author_email": "a@x"}] if paginate and "/commits" in ep else None
print([c["message"] for c in g.commit_list(4)])
def boom(ep, paginate=False): raise F.ForgeUnreadable("page 2: HTTP 502")
g._get = boom
try:
    g.commit_list(4); print("no raise")
except F.ForgeUnreadable:
    print("raised")
P
)
[ "$out" = "$(printf "['old', 'new']\nraised")" ] && ok "10n GitLab's commit list is read oldest first, and a page it cannot read raises" || bad "10n: $out"

# 11. TD-232: the parity pair (cadence.md §7.9, §9.9) — one set of environments fed to the commit hook
# and to forge.py's agent_model(), each case's expected model stated, under a UTF-8 session locale (the
# hook's LC_ALL=C window is what makes them agree) with LC_ALL unset and with it set.
HOOK="$DC/files/scripts/git-hooks/prepare-commit-msg"
PH="$TMP/parity"; git init -q -b main "$PH"
if locale -a 2>/dev/null | grep -qix 'c\.utf-\?8'; then UL=C.UTF-8; else UL=""; fi
hook_model() {  # the model the hook writes into a fresh message, or empty
  printf 'subject\n' > "$PH/msg"
  (cd "$PH" && AGENT_NAME=g1 bash "$HOOK" "$PH/msg") >/dev/null 2>&1
  git interpret-trailers --parse < "$PH/msg" | sed -n 's/^Agent-Model: //p'
}
py_model() { (cd "$PH" && python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import forge; print(forge.agent_model() or "")' "$S"); }
MF="$PH/model"
a120=$(printf 'a%.0s' $(seq 120))
# name | model file bytes (printf format; "-" none) | AGENT_MODEL (printf format) | expected
cases=(
  "two spaces|-|claude  code/opus|"
  "one space|-|claude code/opus|claude code/opus"
  "a tab|-|claude\tcode|"
  "VT at the edge|-|\vclaude-code/opus\v|claude-code/opus"
  "U+2003 at the edge|-|claude-code/opus\xe2\x80\x83|"
  "non-ASCII|-|claude-code/caf\xc3\xa9|"
  "invalid UTF-8 in the file|m/\xff\n|env/m|"
  "a NUL in the file|ab\0cd\n|env/m|abcd"
  "120 bytes|-|$a120|$a120"
  "121 bytes|-|${a120}a|"
  "a CRLF file|m/crlf\r\nsecond\n|env/m|m/crlf"
  "an unterminated line|m/last|env/m|m/last"
  "an empty first line falls through|\nm/second\n|env/m|env/m"
)
for lcmode in unset set; do
  for c in "${cases[@]}"; do
    IFS='|' read -r cname cfile cenv cwant <<< "$c"
    if [ "$cfile" = "-" ]; then rm -f "$MF"; else printf "$cfile" > "$MF"; fi
    envv=$(printf "$cenv")
    if [ "$lcmode" = set ]; then lcset=(LC_ALL="${UL:-C}"); else lcset=(); fi
    h=$(env -u LC_ALL LANG="${UL:-C}" "${lcset[@]}" AGENT_MODEL="$envv" AGENT_MODEL_FILE="$MF" bash -c "$(declare -f hook_model); PH='$PH' HOOK='$HOOK' hook_model")
    p=$(env -u LC_ALL LANG="${UL:-C}" "${lcset[@]}" AGENT_MODEL="$envv" AGENT_MODEL_FILE="$MF" bash -c "$(declare -f py_model); PH='$PH' S='$S' py_model")
    [ "$h" = "$cwant" ] && [ "$p" = "$cwant" ] && ok "11 parity, LC_ALL $lcmode: $cname — both write '${cwant:0:24}'" \
      || bad "11 parity, LC_ALL $lcmode: $cname — hook '$h', forge.py '$p', want '$cwant'"
  done
done
[ -n "$UL" ] || echo "SKIP: 11 ran under the C locale: no C.UTF-8 here, so the hook's LC_ALL=C window is not exercised"

# 12. TD-232's Done when: a composed squash committed for real reads every key back through git's
# own %(trailers:key=…) — the read check_cadence.py --since makes
RT="$TMP/roundtrip"; git init -q -b main "$RT"
(cd "$SQ" && python3 -I - "$S" "$RT/msg" <<'P2'
import sys; sys.path.insert(0, sys.argv[1]); import forge as F
c = {"message": "Work\n\nCo-Authored-By: A Bot <bot@x>\nAgent-Model: claude-code/opus\n", "author_name": "Pat", "author_email": "pat@x"}
s, b = F.squash_message("Title", "#7", [c], ["Review: sonnet (SHIP)", "Precheck: abc"], "g1 (claude-code/opus)", override="3 ci — down")
open(sys.argv[2], "w").write(s + "\n\n" + b)
P2
) && git -C "$RT" commit -q --allow-empty --no-verify -F "$RT/msg"
rt=""; for k in Co-Authored-By Agent-Model Review Precheck Merge-override Merged-by; do
  rt+="$k=$(git -C "$RT" log -1 --format="%(trailers:key=$k,valueonly,separator=;)")|"; done
want="Co-Authored-By=A Bot <bot@x>;Pat <pat@x>|Agent-Model=claude-code/opus|Review=sonnet (SHIP)|Precheck=abc|Merge-override=3 ci — down|Merged-by=g1 (claude-code/opus)|"
[ "$rt" = "$want" ] && ok "12 a committed squash reads every key back through %(trailers:key=…)" || bad "12: $rt"

# 13. TD-403: `forge = "github"` on another host asks that host. The stand-in writes down the host each call
# goes to, as gh picks it (GH_HOST, else github.com), and answers with a repo whose settings have drifted. As gh
# 2.46 does, it finds the repo from origin, with what ssh says in the host's place, unless GH_REPO names it, and
# refuses where that is not GH_HOST (TD-445).
unset GH_HOST; H="$TMP/hostbin"; mkdir -p "$H"; export HOST_LOG="$TMP/hosts.log" SSH_LOG="$TMP/ssh.log" REPO_LOG="$TMP/repos.log"
cat > "$H/gh" <<'SHIM'
#!/usr/bin/env bash
a="$*"; echo "${GH_HOST:-github.com} ${a//$'\n'/ }" >> "$HOST_LOG"
if [[ "$1" = pr || "$a" = *"{owner}/{repo}"* ]]; then
  echo "${GH_REPO:-from-origin} $1" >> "$REPO_LOG"
  u=$(git remote get-url origin); h=
  case "$u" in ssh://*) h=${u#ssh://}; h=${h%%/*}; h=${h#*@}; h=${h%%:*} ;; *://*) ;; *@*:*) h=${u%%:*}; h=${h#*@} ;; esac
  if [ -n "${GH_HOST:-}" ] && [ -z "${GH_REPO:-}" ] && [ -n "$h" ] && [ "$(ssh -G -- "$h" | sed -n 's/^hostname //p')" != "$GH_HOST" ]; then
    echo "none of the git remotes configured for this repository correspond to the GH_HOST environment variable. Try adding a matching remote or unsetting the variable." >&2; exit 1
  fi
fi
case "$1 $2" in
  "pr list") echo '[{"number":5,"title":"t","createdAt":"2020-01-02T03:04:05Z","isDraft":false,"comments":[],"baseRefName":"main","headRefOid":"x"}]' ;;
  "pr view") echo '{"number":5,"title":"t","state":"OPEN","baseRefName":"other","headRefName":"b","headRefOid":"x","files":[],"commits":[]}' ;;
  "api repos/"*/branches/*) echo '{}' ;;
  "api repos/"*) echo '{"allow_squash_merge":true,"allow_merge_commit":false,"allow_rebase_merge":false,"delete_branch_on_merge":false,"visibility":"private"}' ;;
  "api "*) case "$*" in *--jq*) ;; */pulls/5) echo '{}' ;; *) echo '[]' ;; esac ;;
esac
SHIM
cat > "$H/ssh" <<'SHIM'
#!/usr/bin/env bash
echo "${!#}" >> "$SSH_LOG"
case "${!#}" in
  GitHub-Work) echo "hostname github.com" ;;
  ghe-work|ghe.work) echo "hostname ghe.example.com" ;;
  ghe.example.com|ssh.github.com) echo "hostname 10.1.2.3" ;;
  broken.example.com) exit 255 ;;
  *) echo "hostname ${!#}" ;;
esac
SHIM
chmod +x "$H/gh" "$H/ssh"
mkdir -p "$R/docs"; printf 'forge = "github"\n' > "$R/docs/cadence.toml"
hosts() { cut -d' ' -f1 "$HOST_LOG" | sort -u | tr '\n' ' '; }
asked() { : > "$HOST_LOG"; : > "$REPO_LOG"; seturl "$1"; (cd "$R" && PATH="$H:$PATH" python3 - "$S" "$R" <<'PY'
import sys, pathlib, time
sys.path.insert(0, sys.argv[1]); import nudge_user_attention as N
root = pathlib.Path(sys.argv[2])
print("\n".join(N.open_pr_lines(root, time.monotonic() + 30)))
print(N.settings_line(root, {"t": 0.0, "hit": False}))
PY
) 2>&1; }
rm -f "$AGENT_CADENCE_REG_DIR/no_auto_delete.txt"
for u in https://ghe.example.com/Org/Thing.git git@ghe.example.com:Org/Thing.git ssh://git@ghe.example.com:22/Org/Thing.git git@ghe-work:Org/Thing.git ssh://ghe.work/Org/Thing.git; do
  out=$(asked "$u"); case "$u" in *@ghe.example.com*) to=ghe.example.com/org/thing ;; *) to=from-origin ;; esac
  grep -q "#5 t (.* open)" <<< "$out" && [ "$(sort -u "$REPO_LOG")" = "$to pr" ] \
    && ok "13i $u: the open pull request is read, gh told the repo only where ssh gives an address" || bad "13i $u: $out / $(cat "$REPO_LOG")"
  [ "$(hosts)" = "ghe.example.com " ] && grep -q "delete_branch_on_merge off" <<< "$out" && grep -q " pr list " "$HOST_LOG" && grep -q " api repos/org/thing" "$HOST_LOG" \
    && ok "13a $u: the settings line and the open-PR line ask ghe.example.com alone" || bad "13a $u: $out / $(cat "$HOST_LOG")"
done
for u in https://github.com/Org/Thing.git git@GitHub-Work:Org/Thing.git ssh://ssh.github.com:443/Org/Thing.git; do
  out=$(asked "$u")
  [ "$(hosts)" = "github.com " ] && grep -q "delete_branch_on_merge off" <<< "$out" \
    && ok "13b $u: github.com, an alias of it included" || bad "13b $u: $out / $(cat "$HOST_LOG")"
  [ "$(cd "$R" && PATH="$H:$PATH" python3 "$S/forge.py" origin-slug 2>&1)" = org/thing ] && ok "13b $u: origin-slug is owner/repo" || bad "13b $u: origin-slug"
done
out=$(asked git@10.1.2.3:Org/Thing.git)
[ "$(hosts)" = "10.1.2.3 " ] && grep -q "#5 t (.* open)" <<< "$out" && [ "$(sort -u "$REPO_LOG")" = "from-origin pr" ] \
  && ok "13i an origin that is itself an address: gh finds it, and is told no repo" || bad "13i address: $out / $(cat "$REPO_LOG")"
printf 'org/thing\n' > "$AGENT_CADENCE_REG_DIR/no_auto_delete.txt"
out=$(asked https://ghe.example.com/Org/Thing.git)
grep -q "delete_branch_on_merge off" <<< "$out" && ok "13c github.com's org/thing in no_auto_delete.txt says nothing of the other host's" || bad "13c: $out"
printf 'ghe.example.com/org/thing\n' > "$AGENT_CADENCE_REG_DIR/no_auto_delete.txt"
out=$(asked https://ghe.example.com/Org/Thing.git)
! grep -q "repo settings" <<< "$out" && grep -q " api repos/org/thing" "$HOST_LOG" && ok "13c …and a line naming its host does" || bad "13c host line: $out"
rm "$AGENT_CADENCE_REG_DIR/no_auto_delete.txt"
: > "$SSH_LOG"; asked https://github.com/Org/Thing.git >/dev/null; asked git@github.com:Org/Thing.git >/dev/null
[ ! -s "$SSH_LOG" ] && ok "13g a plain github.com origin starts no ssh" || bad "13g: $(cat "$SSH_LOG")"
asked git@broken.example.com:Org/Thing.git >/dev/null
[ "$(hosts)" = "broken.example.com " ] && ok "13g an ssh that fails: the host as origin writes it" || bad "13g failing ssh: $(cat "$HOST_LOG")"
NS="$TMP/nossh"; mkdir -p "$NS"; ln -s "$(command -v git)" "$NS/git"; PY=$(python3 -c 'import sys; print(sys.executable)')
got=$(cd "$R" && PATH="$NS" "$PY" -c 'import sys; sys.path.insert(0, sys.argv[1]); import forge; print(forge.github_host("."))' "$S" 2>&1)
[ "$got" = broken.example.com ] && ok "13g no ssh installed: the same" || bad "13g no ssh: $got"
seturl git@ghe-work:Org/Thing.git; : > "$HOST_LOG"
out=$(cd "$R" && PATH="$H:$PATH" bash "$S/adopt_repo_settings.sh" --check 2>&1)
[ "$(hosts)" = "ghe.example.com " ] && ! grep -q "PRs not checked" <<< "$out" && ok "13h the settings script asks the host an alias stands for" || bad "13h: $out / $(cat "$HOST_LOG")"
for u in git@ghe.example.com:Org/Thing.git https://ghe.example.com/Org/Thing.git; do
  case "$u" in git@*) to=ghe.example.com/org/thing at="--repo $to " path=org/thing ;; *) to=from-origin at="" path="{owner}/{repo}" ;; esac
  seturl "$u"; : > "$HOST_LOG"; : > "$REPO_LOG"
  git -C "$R" update-ref refs/remotes/origin/main main; git -C "$R" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  out=$(cd "$R" && PATH="$H:$PATH" python3 "$S/check_cadence.py" --pr 5 2>&1)
  [ "$(hosts)" = "ghe.example.com " ] && grep -q " api .*{owner}/{repo}" "$HOST_LOG" && [ "$(sort -u "$REPO_LOG" | tr '\n' ' ')" = "$to api $to pr " ] \
    && grep -qF "gh api --hostname ghe.example.com -X PATCH repos/$path/pulls/5 " <<< "$out" && ! grep -q "none of the git remotes" <<< "$out" \
    && ok "13d $u, check_cadence.py --pr: every call, {owner}/{repo} ones too, and the command it prints name the host" || bad "13d $u: $out / $(cat "$HOST_LOG" "$REPO_LOG")"
  got=$(cd "$R" && PATH="$H:$PATH" python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); import forge; print(forge.backend(".").landed_pr_hint("b"))' "$S" 2>&1)
  [ "$got" = "gh pr list $at--head b --state merged" ] && ok "13d $u: the command that finds a landed branch's PR" || bad "13d $u hint: $got"
done
: > "$HOST_LOG"; (cd "$R" && PATH="$H:$PATH" python3 "$S/forge.py" check >/dev/null 2>&1)
grep -qx "ghe.example.com auth status --hostname ghe.example.com" "$HOST_LOG" && ok "13e forge.py check asks whether gh is signed in to that host" || bad "13e: $(cat "$HOST_LOG")"
: > "$HOST_LOG"; out=$(cd "$R" && PATH="$H:$PATH" python3 -c 'import sys, pathlib; sys.path.insert(0, sys.argv[1]); import event_checks as E; print(E.Runner(pathlib.Path(".").resolve()).own_visibility())' "$S" 2>&1)
grep -q "not ghe.example.com" <<< "$out" && [ ! -s "$HOST_LOG" ] && ok "13f an event check refuses the host, and asks no other in its place" || bad "13f: $out / $(cat "$HOST_LOG")"

seturl git@GitHub-Work:Org/Thing.git; : > "$HOST_LOG"
(cd "$R" && PATH="$H:$PATH" python3 -c 'import sys, pathlib; sys.path.insert(0, sys.argv[1]); import event_checks as E; E.Runner(pathlib.Path(".").resolve()).own_visibility()' "$S" >/dev/null 2>&1)
[ "$(cat "$HOST_LOG")" = "github.com api repos/org/thing" ] && ok "13f …and reads an alias of github.com as github.com" || bad "13f alias: $(cat "$HOST_LOG")"
sed -i 's/^case "$1 $2" in/[ "$1" = auth ] \&\& exit 1\n&/' "$H/gh"; seturl https://ghe.example.com/Org/Thing.git
out=$(cd "$R" && PATH="$H:$PATH" python3 "$S/forge.py" check 2>&1)
grep -q "gh auth login --hostname ghe.example.com" <<< "$out" && ok "13e …and names it in the sign-in command" || bad "13e sign-in: $out"

# 14. TD-456: gh's `files` stops at 100 with nothing said, so a list shorter than `changedFiles` is read again from
# the REST list; one still short is marked in `files_cut`, and nothing is raised
B3="$TMP/bin3"; mkdir -p "$B3"; export BIG="$TMP/big"; mkdir -p "$BIG"
cat > "$B3/gh" <<'SHIM'
#!/usr/bin/env python3
# PR 1 changes 169 files, 2 changes 100, 3 changes 3 of which 2 are listed, 4 changes 101 and its list is refused
import json, os, sys
a = " ".join(sys.argv[1:]); open(os.environ["BIG"] + "/log", "a").write(a + "\n")
size = {1: 169, 2: 100, 3: 3, 4: 101}
def pr(n):
    return {"number": n, "title": "t", "state": "OPEN", "headRefOid": "abc", "headRefName": f"b{n}", "changedFiles": size[n],
            "files": [{"path": f"f{i:03}"} for i in range(min(size[n], 100 if n != 3 else 2))]}
if a.startswith("pr view"): print(json.dumps(pr(int(sys.argv[3]))))
elif a.startswith("pr list"): print(json.dumps([pr(n) for n in size]))
elif "/files?per_page=100" in a and "--paginate" in a:
    n = int(a.split("/pulls/")[1].split("/")[0])
    if n == 4: sys.exit("gh: HTTP 502")
    names = [{"filename": f"f{i:03}"} for i in range(size[n] if n != 3 else 2)]
    for i in range(0, len(names), 100): print(json.dumps(names[i:i + 100]), end="")   # the pages back to back
elif a.endswith("/commits"): print(json.dumps([{"commit": {"message": "one", "author": {"name": "Pat", "email": "p@x"}}}]))
elif "/pulls/" in a: print('{"commits": 1}')
else: sys.exit(64)
SHIM
chmod +x "$B3/gh"
big() { (cd "$Q" && PATH="$B3:$PATH" python3 - "$S" "$BIG/log" "$1") 2>&1 <<'PY'
import sys; sys.path.insert(0, sys.argv[1]); import forge as F
g = F.GitHub(); every = lambda n: [f"f{i:03}" for i in range(n)]
got = {p["number"]: p for p in g.open_prs_files()} if sys.argv[3] == "list" else {n: g.pr(n) for n in (1, 2, 3, 4)}
print(got[1]["files"] == every(169), got[1]["files_cut"], got[2]["files"] == every(100), got[2]["files_cut"])
print(got[3]["files_cut"]); print(got[4]["files_cut"])
print(" ".join(ln.split("/pulls/")[1].split("/")[0] for ln in open(sys.argv[2]) if "/pulls/" in ln))
PY
}
want="True None True None
#3's changed files could not all be read: GitHub lists 2 and counts 3
#4's changed files could not all be read (100 of 101): gh: HTTP 502
1 3 4"
for how in one list; do : > "$BIG/log"; out=$(big $how)
  [ "$out" = "$want" ] && ok "14a $how: every path past 100, no further call at 100, a short or refused list marked and nothing raised (TD-456)" || bad "14a $how: $out"
done
out=$(cd "$Q" && python3 - "$S" 2>&1 <<'PY'
import sys; sys.path.insert(0, sys.argv[1]); import forge as F
g = F.GitHub(); few = [{"path": "a"}] * 99
for said in ("<html>", '{"message": "no"}', "[1]"):
    g._run = lambda args, said=said: said
    print(g._files({"number": 5, "changedFiles": 200, "files": few})[1] is not None, end=" ")
def asked(args): raise F.ForgeUnreadable("asked")
g._run = asked
print(g._files({"number": 5, "files": few})[1], "asked" in g._files({"number": 5, "files": few + few[:1]})[1])
PY
)
[ "$out" = "True True True None True" ] && ok "14c an answer that is no list of files is marked, not raised; with no count, a list under 100 is whole and one of 100 is asked about" || bad "14c: $out"
printf 'pr 4\nexpect abc1234\nReview: x (SHIP)\n' > "$QF/g4"
out=$(cd "$Q" && PATH="$B3:$PATH" AGENT_NAME=g1 python3 "$S/forge.py" squash-message 4 --gate "$QF/g4" --out "$QF/o6" 2>&1); rc=$?
[ $rc = 0 ] && [ "$(cat "$QF/o6/subject")" = "t (#4)" ] && ok "14b squash-message reads no file: a list that cannot be read whole does not stop it" || bad "14b rc=$rc: $out"

# 15. TD-430: `bitbucket` and `gitea` are right settings for a forge with no backend: every reader names that forge as
# one the cadence cannot read yet, whatever origin is, and asks neither gh nor glab. A value that is no forge keeps
# the line that lists them. The event check is asked of a roster repo that sets it, from a ledger on github.com.
cat > "$BIN/glab" <<'SHIM'
#!/usr/bin/env bash
echo "glab $*" >> "$GH_LOG"; exit 64
SHIM
chmod +x "$BIN/glab"
W="$TMP/own15"; git init -q -b main "$W"; git -C "$W" commit -q --allow-empty -m base; git -C "$W" remote add origin https://github.com/o/own.git
mkdir -p "$W/docs/ledger/archive"; printf '# Ledger\n' > "$W/docs/ledger/README.md"
printf '## TD-001: x\n\n**Priority:** Medium\n**Added:** 2026-01-01\n**Status:** Open\n**Blocked by:** event (m)\n**Location:** x\n\n**Why:** y\n\n**Event (m):** it happens.\ncheck: pr-merged repo#5\n' > "$W/docs/ledger/TD-001.md"
echo "$R" > "$AGENT_CADENCE_REG_DIR/repos.txt"
git init -q --bare -b main "$TMP/bare15.git"; git -C "$R" push -q "$TMP/bare15.git" main
mkdir -p "$R/docs"; printf '# Attention\n' > "$R/docs/user_attention.md"
# readers LABEL LINE: every reader of $R, with the setting as it stands, gives LINE after its own opening words
readers() {
  local said="$2" bare="${2#PRs not checked: }" o rc lines
  o=$(cd "$R" && python3 "$S/forge.py" check 2>&1); rc=$?
  [ $rc = 2 ] && [ "$o" = "$said" ] && ok "15a $1: forge.py check" || bad "15a $1 rc=$rc: $o"
  o=$(cd "$R" && python3 "$S/check_cadence.py" --pr 1 2>&1); rc=$?
  [ $rc = 2 ] && [ "$o" = "CANNOT CHECK: $said" ] && ok "15b $1: check_cadence.py --pr" || bad "15b $1 rc=$rc: $o"
  lines=$(python3 - "$S" "$R" <<'PY'
import sys, pathlib, time
sys.path.insert(0, sys.argv[1]); import nudge_user_attention as N
root = pathlib.Path(sys.argv[2])
print(*N.open_pr_lines(root, time.monotonic() + 30), N.settings_line(root, {"t": 0.0, "hit": False}), sep="\n")
PY
)
  [ "$lines" = "⚠ $said"$'\n'"⚙ repo settings not checked: $bare" ] && ok "15c $1: the open PR line and the settings line" || bad "15c $1: $lines"
  o=$(cd "$R" && bash "$S/adopt_repo_settings.sh" 2>&1); rc=$?
  [ $rc = 2 ] && grep -qxF "cannot verify: $said" <<< "$o" && ! grep -q "origin is not a GitHub repo" <<< "$o" && ok "15d $1: adopt_repo_settings.sh, no repo named" || bad "15d $1 rc=$rc: $o"
  o=$(cd "$W" && python3 "$S/event_checks.py" 2>&1); rc=$?
  [ $rc = 1 ] && grep -qF "TD-001 event (m): error — repo: $said" <<< "$o" && ok "15e $1: an event check that names the repo" || bad "15e $1 rc=$rc: $o"
  [ ! -s "$GH_LOG" ] && ok "15f $1: neither gh nor glab is called" || bad "15f $1: $(cat "$GH_LOG")"
}
unread15() { echo "PRs not checked: the forge setting (docs/cadence.toml or CADENCE_FORGE) says $1, which the cadence cannot read yet (TD-097)"; }
pair15() {   # pair15 N <value:Name> <origin>: in a subshell, with a repo, a roster and a call log of its own
  local v="$2" u="$3"
  mkdir -p "$TMP/p15-$1/reg"; cp -r "$R" "$TMP/p15-$1/repo"; R="$TMP/p15-$1/repo"
  export AGENT_CADENCE_REG_DIR="$TMP/p15-$1/reg" GH_LOG="$TMP/p15-$1/gh.log"; echo "$R" > "$AGENT_CADENCE_REG_DIR/repos.txt"
  seturl "$u"
  printf 'forge = "%s"\n' "${v%:*}" > "$R/docs/cadence.toml"
  readers "${v%:*} in cadence.toml, origin ${u:-missing}" "$(unread15 "${v#*:}")"
  rm "$R/docs/cadence.toml"; export CADENCE_FORGE="${v%:*}"
  readers "${v%:*} in CADENCE_FORGE, origin ${u:-missing}" "$(unread15 "${v#*:}")"
}
n15=0; for v in bitbucket:Bitbucket gitea:Gitea; do for u in https://github.com/o/r.git https://gitlab.com/o/r.git https://git.corp.example/o/r.git ""; do
  n15=$((n15+1)); (pair15 $n15 "$v" "$u") > "$TMP/pair15.$n15" 2>&1 &
done; done; wait
cat "$TMP"/pair15.*; PASS=$((PASS + $(cat "$TMP"/pair15.* | grep -c '^PASS: '))); FAIL=$((FAIL + $(cat "$TMP"/pair15.* | grep -c '^FAIL: ')))
# a pair whose subshell died would else say nothing: 8 pairs, the setting from 2 places, 6 lines each
[ "$(cat "$TMP"/pair15.* | grep -cE '^(PASS|FAIL): 15')" = 96 ] && ok "15 every pair ran whole" || bad "15 pairs: $(cat "$TMP"/pair15.*)"
seturl https://github.com/o/r.git; printf 'forge = "bitbuckt"\n' > "$R/docs/cadence.toml"
readers "a misspelled value" "PRs not checked: the forge setting 'bitbuckt' is not one of auto, github, gitlab, bitbucket, gitea, none (docs/cadence.toml or CADENCE_FORGE)"
# the same two lines as the session start and the fetched report print them, from an origin git can fetch offline
for v in bitbucket:Bitbucket gitea:Gitea; do
  seturl "$TMP/bare15.git"; printf 'forge = "%s"\n' "${v%:*}" > "$R/docs/cadence.toml"; said=$(unread15 "${v#*:}")
  out=$(cd "$R" && python3 "$S/nudge_user_attention.py" --report --due-only --fetch --own-board "$R/docs/user_attention.md" 2>&1)
  grep -qxF "⚠ $said" <<< "$out" && ok "15g ${v%:*}: the session start's line" || bad "15g ${v%:*}: $out"
  out=$(cd "$R" && python3 "$S/nudge_user_attention.py" --report --fetch --board "$R/docs/user_attention.md" 2>&1)
  grep -qF "⚙ repo settings not checked: ${said#PRs not checked: }" <<< "$out" && ok "15h ${v%:*}: the fetched report's line" || bad "15h ${v%:*}: $out"
  [ ! -s "$GH_LOG" ] && ok "15i ${v%:*}: …and neither gh nor glab is called" || bad "15i ${v%:*}: $(cat "$GH_LOG")"
done
# forge.py scanning answers by origin's host still, without the advice to set what is set
seturl https://git.corp.example/o/r.git; rm "$R/docs/cadence.toml"
for v in auto bitbucket gitea bitbuckt; do
  out=$(cd "$R" && CADENCE_FORGE=$v python3 "$S/forge.py" scanning 2>/dev/null); rc=$?
  case $v in bitbucket|gitea) want=0 ;; *) want=1 ;; esac
  [ $rc = 2 ] && grep -q "^scanning: not checked on git.corp.example: look in the host's own settings" <<< "$out" && [ "$(grep -c 'set `forge`' <<< "$out")" = $want ] \
    && ok "15j scanning, forge=$v: the host's line, the advice to set forge $want time(s)" || bad "15j $v rc=$rc: $out"
done
out=$(cd "$R" && CADENCE_FORGE=gitea python3 "$S/forge.py" scanning other.example/x/y 2>/dev/null)
grep -q '^scanning: not checked on other.example: .*set `forge`' <<< "$out" && ok "15j a repo named on another host keeps the advice" || bad "15j by name: $out"
out=$(cd "$R" && CADENCE_FORGE=gitea python3 "$S/forge.py" scanning git.corp.example/o/r 2>/dev/null)
grep -q '^scanning: not checked on git.corp.example: ' <<< "$out" && ! grep -q 'set `forge`' <<< "$out" && ok "15j this repo given by name does not" || bad "15j own by name: $out"
# a repo given by name is read by its name, whatever this checkout sets
seturl https://github.com/o/r.git
out=$(cd "$R" && CADENCE_FORGE=gitea python3 "$S/forge.py" has-cli o/r 2>&1); rc=$?
[ $rc = 0 ] && ok "15k a repo given by name is read by its name" || bad "15k rc=$rc: $out"
# TD-529: an empty name is no repo, and is answered so, never with a traceback
for c in "repo-settings" "patch-settings"; do
  out=$(cd "$R" && python3 "$S/forge.py" $c "" $([ $c = patch-settings ] && echo a=b) 2>&1); rc=$?
  [ $rc = 2 ] && [ "$out" = "'' is neither owner/repo nor host/owner/repo" ] && ok "15k $c with an empty name: refused in one line" || bad "15k $c '' rc=$rc: $out"
done
# forge = "none" and a host no setting names keep their own words in the settings script
out=$(cd "$R" && CADENCE_FORGE=none bash "$S/adopt_repo_settings.sh" 2>&1); rc=$?
[ $rc = 2 ] && grep -q "origin is not a GitHub repo" <<< "$out" && ok "15l forge=none: adopt_repo_settings.sh says what it did" || bad "15l rc=$rc: $out"
printf 'forge = "none"\n' > "$R/docs/cadence.toml"; out=$(cd "$W" && python3 "$S/event_checks.py" 2>&1); rm "$R/docs/cadence.toml"
grep -qF "TD-001 event (m): error — repo: origin names no repo a forge can be asked about" <<< "$out" && ok "15l …and so does an event check" || bad "15l event: $out"
# the documents that tell a person what to set name both
D="$DC/files/docs"
for f in "$D/cadence.md" "$D/cadence.toml" "$D/procedures/cadence.md" "$D/procedures/stranded-work.md" "$D/cadence-changes.md" "$S/cadence_config.py" "$DC/README.md"; do
  grep -q bitbucket "$f" && grep -q gitea "$f" && grep -q Forgejo "$f" && ok "15m ${f##*/files/} names bitbucket and gitea, Forgejo's value too" || bad "15m ${f##*/files/}"
done

echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
