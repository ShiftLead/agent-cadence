# Sourced by tests/test_check_secrets*.sh and tests/test_secrets_ask.sh (TD-378), after they set DC: a temp dir with every
# home inside it, the stand-in scanner first on PATH, PATH without any scanner in $BARE, and made repos to push from.
S="$DC/files/scripts"; CS="$S/check_secrets.py"
TMP=$(mktemp -d)
bg=""
trap 'for p in $bg; do kill "$p" 2>/dev/null; done; rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset CLAUDE_CODE_REMOTE CADENCE_HOST ALLOW_MAIN_PUSH ALLOW_SECRET CADENCE_REPO_ROOT SHIFTLEAD_SESSION
mkdir -p "$HOME" "$AGENT_CADENCE_REG_DIR" "$TMP/log" "$TMP/none"
export BL_LOG="$TMP/log" BL_REPORTS="$DC/tests/fixtures/betterleaks"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
# PATH without any scanner the machine has: links to all but betterleaks
BARE="$TMP/bare"; mkdir -p "$BARE"
python3 - "$BARE" <<'PY'
import os, sys
seen = {"betterleaks"}
for d in filter(os.path.isdir, os.environ["PATH"].split(":")):
    for n in os.listdir(d):
        if n not in seen:
            seen.add(n)
            os.symlink(os.path.join(os.path.abspath(d), n), os.path.join(sys.argv[1], n))
PY
WITH="$TMP/with"; mkdir -p "$WITH"; ln -s "$BL_REPORTS/betterleaks" "$WITH/betterleaks"
export PATH="$WITH:$BARE"
mode() { echo "$*" > "$TMP/log/mode"; }
runs() { [ -f "$TMP/log/runs" ] && wc -l < "$TMP/log/runs" || echo 0; }
sha256() { printf '%s' "$1" | sha256sum | cut -d' ' -f1; }

# mkrepo <dir>: main on a bare origin, the shims installed from the main checkout's scripts/
mkrepo() {
    git init -q --bare -b main "$1.git"; git clone -q "$1.git" "$1" 2>/dev/null
    git -C "$1" checkout -q -b main 2>/dev/null
    mkdir -p "$1/scripts/git-hooks" "$1/docs"
    cp "$S/git-hooks/pre-push" "$1/scripts/git-hooks/"; cp "$S/install_git_hooks.sh" "$CS" "$S/check_secrets.toml" "$S/cadence_config.py" "$1/scripts/"
    git -C "$1" add -A; git -C "$1" commit -qm base; git -C "$1" push -q origin main 2>/dev/null
    bash "$1/scripts/install_git_hooks.sh" "$1" >/dev/null 2>&1
}
add() { printf '%s\n' "$2" >> "$1/f.txt"; git -C "$1" add f.txt; git -C "$1" commit -qm "${3:-work}"; }
branch() { git -C "$1" checkout -q -b "$2" "${3:-origin/main}"; }
remote() { git -C "$1" rev-parse -q --verify "refs/heads/$2" 2>/dev/null; }
# push <dir> <args>: out (stderr), std (stdout) and rc
push() { local d="$1"; shift; out=$(git -C "$d" push "$@" 2>&1 >"$TMP/std"); rc=$?; std=$(cat "$TMP/std"); }
# the command a "not scanned" line gives, run in <dir>
second() { local c; c=$(sed -n 's/.*run `\([^`]*\)`.*/\1/p' <<< "$out"); look=$(cd "$1" && bash -c "$c" 2>&1); lrc=$?; }

