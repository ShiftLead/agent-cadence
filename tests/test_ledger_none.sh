#!/usr/bin/env bash
# TD-345: a ledger command that needs a v2 directory, run where there is none, says which of two things is so.
# Asserts, for every such command (`fmt`, `migrate-body`, `new`, `set`, `note`, `edit`, `lift`, `archive`,
# `reopen`, `renumber`, and `agent-cadence lift`'s script): outside a git repo, and in a repo with no ledger, it
# says no ledger was found, names git's missing work tree only in the first, and never says `--split`; a v1
# ledger, found by default or named by --ledger, still gets the `--split` line. Exit 2 each time, nothing written.
# Offline: no origin, HOME/XDG and the roster are temp dirs, and git looks no higher than the temp dir.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
S="$DC/files/scripts"
TMP=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" AGENT_CADENCE_REG_DIR="$TMP/reg" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_CEILING_DIRECTORIES="$TMP"
unset SHIFTLEAD_SESSION CADENCE_REPO_ROOT CADENCE_FORGE
mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$AGENT_CADENCE_REG_DIR" "$TMP/plain" "$TMP/v1/docs"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
echo "a fixture." > "$TMP/why.md"
git init -q -b main "$TMP/bare"
git init -q -b main "$TMP/v1"
printf '# Ledger\n\n## TD-001: x\n\n**Priority:** Low\n**Status:** Open\n' > "$TMP/v1/docs/technical_debt.md"
cp "$TMP/v1/docs/technical_debt.md" "$TMP/plain.md"

CMDS=(
  "ledger.py fmt"
  "ledger.py migrate-body"
  "ledger.py new --title x --priority Low --why $TMP/why.md"
  "ledger.py set TD-001 --priority Low"
  "ledger.py note TD-001 words"
  "ledger.py edit TD-001 --section Why --from $TMP/why.md"
  "ledger.py archive TD-001 --why done"
  "ledger.py reopen TD-001 --why again"
  "ledger.py renumber TD-001"
  "ledger.py lift TD-001 --gate event(x) --by host"
  "lift.py TD-001 --answer Go"
)
# every <what> <dir> <want: none|nogit|v1> [--ledger PATH]: run each command there; one line of result for all
every() {
  local what=$1 dir=$2 want=$3 c rc wrong="" before; shift 3
  before=$(cd "$dir" && find . -path ./.git -prune -o -print | sort)
  for c in "${CMDS[@]}"; do
    # shellcheck disable=SC2086  # each command is words on purpose
    (cd "$dir" && python3 "$S/"$c "$@") >/dev/null 2>"$TMP/err"; rc=$?
    case "$want" in
      v1)    grep -q -- '--split` first' "$TMP/err" && ! grep -q 'no ledger found' "$TMP/err" ;;
      none)  grep -q 'no ledger found' "$TMP/err" && ! grep -q -e '--split' -e 'work tree' "$TMP/err" ;;
      nogit) grep -q "no ledger found .*git finds no work tree at $dir" "$TMP/err" && ! grep -q -e '--split' "$TMP/err" ;;
    esac && [ $rc -eq 2 ] || wrong+=$'\n'"  $c (rc=$rc): $(cat "$TMP/err")"
  done
  [ "$(cd "$dir" && find . -path ./.git -prune -o -print | sort)" = "$before" ] || wrong+=$'\n'"  something was written"
  [ -z "$wrong" ] && ok "$what" || bad "$what$wrong"
}
every "outside a git repo: no ledger found, no work tree, no --split" "$TMP/plain" nogit
every "a repo with no ledger: no ledger found, no --split" "$TMP/bare" none
every "a repo with a v1 ledger: --split first" "$TMP/v1" v1
every "--ledger naming a v1 file: --split first" "$TMP/plain" v1 --ledger "$TMP/v1/docs/technical_debt.md"
every "--ledger naming a v1 file of another name: --split first" "$TMP/plain" v1 --ledger "$TMP/plain.md"
every "--ledger naming a file that is not there: no ledger found, no --split" "$TMP/plain" none --ledger "$TMP/bare/docs/technical_debt.md"

echo "---- $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
