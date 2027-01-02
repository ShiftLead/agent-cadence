#!/usr/bin/env bash
# Memory-guard MEM_DIR resolution tests (TD-21: parse-based binding; pins the
# PR #42 precedence-walk behaviors too). Every case runs with HOME and
# XDG_CONFIG_HOME pointed at throwaway dirs so the real ~/.claude and machine
# roster are never read or touched.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
unset CLAUDE_CONFIG_DIR CODEX_HOME GEMINI_CLI_HOME GROK_HOME XDG_CONFIG_HOME AGENT_CADENCE_REG_DIR  # a session on a second login has one set, and the real folder there would be read
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$ROOT/files/scripts/check_claude_memory.sh"
INSTALLER="$ROOT/files/scripts/install_git_hooks.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
FAKEHOME="$TMP/home"; mkdir -p "$FAKEHOME"
PASS=0; FAIL=0; SKIPPED=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

mkrepo() { git init -q -b main "$1"; git -C "$1" commit -q --allow-empty -m init; }
run_guard() {  # run_guard <repo>
  HOME="$FAKEHOME" XDG_CONFIG_HOME="$TMP/xdg" CLAUDE_PROJECT_DIR="$1" bash "$GUARD" 2>&1
}

# --- 1) top-level value binds; the resolved dir is the one the guard watches
R="$TMP/r1"; mkrepo "$R"; mkdir -p "$R/.claude" "$R/memdir"
printf '{"autoMemoryDirectory": "%s"}\n' "$R/memdir" > "$R/.claude/settings.json"
out=$(run_guard "$R")
if echo "$out" | grep -qF "Memory index missing: $R/memdir/MEMORY.md"; then
  ok "top-level value binds (guard watches the named dir)"
else bad "top-level binding: $(echo "$out" | head -3)"; fi

# --- 2) nested lookalike is NOT adopted; walk continues to the lower-precedence
#        file; the decoy file is named loudly. (Pre-TD-21 the textual match
#        adopted the nested value silently.)
R="$TMP/r2"; mkrepo "$R"; mkdir -p "$R/.claude" "$R/realmem"
printf '{"hooks": {"x": {"autoMemoryDirectory": "%s"}}}\n' "$TMP/decoy" > "$R/.claude/settings.local.json"
printf '{"autoMemoryDirectory": "%s"}\n' "$R/realmem" > "$R/.claude/settings.json"
out=$(run_guard "$R")
if echo "$out" | grep -qF "Memory index missing: $R/realmem/MEMORY.md" \
   && echo "$out" | grep -qF "settings.local.json mentions \"autoMemoryDirectory\" but carries no usable top-level string value" \
   && ! echo "$out" | grep -qF "$TMP/decoy"; then
  ok "nested lookalike skipped, lower file binds, decoy named"
else bad "decoy case: $(echo "$out" | head -5)"; fi

# --- 3) null value: ignored like Claude Code does, loudly; falls to default
R="$TMP/r3"; mkrepo "$R"; mkdir -p "$R/.claude"
printf '{"autoMemoryDirectory": null}\n' > "$R/.claude/settings.json"
out=$(run_guard "$R")
if echo "$out" | grep -qF "no usable top-level string value" \
   && echo "$out" | grep -qF "falling back to $R/docs/claude-memory"; then
  ok "null value walks on to the default, loudly"
else bad "null case: $(echo "$out" | head -5)"; fi

# --- 4) duplicate top-level keys resolve to the LAST occurrence (JSON.parse
#        semantics), silently — correct binding needs no ambiguity warning
R="$TMP/r4"; mkrepo "$R"; mkdir -p "$R/.claude" "$R/first" "$R/second"
printf '{"autoMemoryDirectory": "%s", "autoMemoryDirectory": "%s"}\n' "$R/first" "$R/second" > "$R/.claude/settings.json"
out=$(run_guard "$R")
if echo "$out" | grep -qF "Memory index missing: $R/second/MEMORY.md" \
   && ! echo "$out" | grep -q "appears .* times"; then
  ok "duplicate top-level keys: last wins, no ambiguity warning"
else bad "duplicate-keys case: $(echo "$out" | head -5)"; fi

# --- 5) bad JSON in the higher-precedence file: skipped, lower file supplies
#        the value, warning names both (pins PR #42's precedence walk)
R="$TMP/r5"; mkrepo "$R"; mkdir -p "$R/.claude" "$R/lowmem"
printf '{"autoMemoryDirectory": "/nope", }\n' > "$R/.claude/settings.local.json"
printf '{"autoMemoryDirectory": "%s"}\n' "$R/lowmem" > "$R/.claude/settings.json"
out=$(run_guard "$R")
if echo "$out" | grep -qF "is not valid JSON" \
   && echo "$out" | grep -qF "Memory index missing: $R/lowmem/MEMORY.md"; then
  ok "bad JSON skipped; precedence walk continues"
else bad "badjson case: $(echo "$out" | head -5)"; fi

# --- 6) escaped characters decode correctly (the sed path had to reject them)
R="$TMP/r6"; mkrepo "$R"; mkdir -p "$R/.claude"
QDIR="$TMP/we\"ird"; mkdir -p "$QDIR"
printf '{"autoMemoryDirectory": "%s"}\n' "$TMP/we\\\"ird" > "$R/.claude/settings.json"
out=$(run_guard "$R")
if echo "$out" | grep -qF "Memory index missing: $QDIR/MEMORY.md"; then
  ok "escaped quote in value decodes and binds"
else bad "escape case: $(echo "$out" | head -5)"; fi

# --- 7) interpreter-absent fallback: textual binding + ambiguity stays loud.
#        Build a PATH with everything except python3* so `command -v python3`
#        genuinely fails while bash/grep/sed/git still resolve.
SHIM="$TMP/shim"; mkdir -p "$SHIM"
for d in /usr/bin /bin; do
  [ -d "$d" ] || continue
  for b in "$d"/*; do
    n=$(basename "$b")
    case "$n" in python3*) continue ;; esac
    [ -e "$SHIM/$n" ] || ln -s "$b" "$SHIM/$n" 2>/dev/null
  done
done
R="$TMP/r7"; mkrepo "$R"; mkdir -p "$R/.claude" "$R/textmem"
printf '{"autoMemoryDirectory": "%s", "other": {"autoMemoryDirectory": "/decoy"}}\n' "$R/textmem" > "$R/.claude/settings.json"
if PATH="$SHIM" "$SHIM/bash" -c 'command -v python3' >/dev/null 2>&1; then
  echo "SKIP: could not build a python3-free PATH; fallback case not run"; SKIPPED=$((SKIPPED+1))
else
  out=$(HOME="$FAKEHOME" XDG_CONFIG_HOME="$TMP/xdg" CLAUDE_PROJECT_DIR="$R" PATH="$SHIM" "$SHIM/bash" "$GUARD" 2>&1)
  if echo "$out" | grep -qF "Memory index missing: $R/textmem/MEMORY.md" \
     && echo "$out" | grep -q "appears 2 times"; then
    ok "no-python3 fallback binds textually and stays loud on ambiguity"
  else bad "fallback case: $(echo "$out" | head -5)"; fi
fi

# --- TD-038: check #4 finds the shipped hook beside the guard when the guard runs from
#     inside the repo (files/scripts/git-hooks in agent-cadence itself); scripts/ was blind
#     there, so an unset core.hooksPath went unreported. TD-055: the fix it names is the
#     installer beside it, and the relative hooksPath this repo used to set is reported.
R="$TMP/dclayout"; mkrepo "$R"; mkdir -p "$R/files/scripts/git-hooks" "$R/docs/claude-memory"
cp "$GUARD" "$INSTALLER" "$R/files/scripts/"; printf '#!/bin/sh\nexit 0\n' > "$R/files/scripts/git-hooks/pre-push"; chmod +x "$R/files/scripts/git-hooks/pre-push"; : > "$R/docs/claude-memory/MEMORY.md"
out=$(HOME="$FAKEHOME" XDG_CONFIG_HOME="$TMP/xdg" CLAUDE_PROJECT_DIR="$R" bash "$R/files/scripts/check_claude_memory.sh" 2>&1)
if echo "$out" | grep -qF "the git hooks are not installed in this clone" && echo "$out" | grep -qF "Fix: files/scripts/install_git_hooks.sh"; then
  ok "files/scripts layout: no hooks reported with the files/ installer"
else bad "files/scripts layout check #4: $(echo "$out" | head -5)"; fi
git -C "$R" config core.hooksPath files/scripts/git-hooks
out=$(HOME="$FAKEHOME" XDG_CONFIG_HOME="$TMP/xdg" CLAUDE_PROJECT_DIR="$R" bash "$R/files/scripts/check_claude_memory.sh" 2>&1)
if echo "$out" | grep -qF "core.hooksPath (files/scripts/git-hooks) is relative" && echo "$out" | grep -qF "TD-055"; then
  ok "files/scripts layout: the relative hooksPath is reported (TD-055)"
else bad "files/scripts layout, relative hooksPath: $(echo "$out" | head -5)"; fi
bash "$R/files/scripts/install_git_hooks.sh" "$R" >/dev/null
out=$(HOME="$FAKEHOME" XDG_CONFIG_HOME="$TMP/xdg" CLAUDE_PROJECT_DIR="$R" bash "$R/files/scripts/check_claude_memory.sh" 2>&1)
if ! echo "$out" | grep -qiE "hooksPath|hooks are not|pre-push"; then
  ok "files/scripts layout: installed shims pass check #4"
else bad "files/scripts layout, installed: $(echo "$out" | head -5)"; fi

# --- checks 1-4 (TD-046: until now only the setting RESOLUTION was tested) -------------
# A consumer-layout repo whose path holds '_' and '.', so check #2's munged fallback
# name is the one Claude Code really uses (every non-alphanumeric -> '-').
C="$TMP/con_sumer.repo"; mkrepo "$C"; mkdir -p "$C/scripts/git-hooks" "$C/docs/claude-memory"
cp "$GUARD" "$INSTALLER" "$C/scripts/"; printf '#!/bin/sh\nexit 0\n' > "$C/scripts/git-hooks/pre-push"; chmod +x "$C/scripts/git-hooks/pre-push"
: > "$C/docs/claude-memory/MEMORY.md"
git -C "$C" add -A; git -C "$C" -c user.email=t@t -c user.name=t commit -qm seed
bash "$C/scripts/install_git_hooks.sh" "$C" >/dev/null
cg() { HOME="$FAKEHOME" XDG_CONFIG_HOME="$TMP/xdg" CLAUDE_PROJECT_DIR="$C" bash "$C/scripts/check_claude_memory.sh" "$@" 2>&1; }
out=$(cg)
echo "$out" | grep -q "^OK: 1 memory files tracked" && [ -z "$(cg --hook)" ] \
  && ok "healthy consumer: OK line standalone, silent as a hook" || bad "healthy baseline: $out"

# 1) index missing
mv "$C/docs/claude-memory/MEMORY.md" "$TMP/MEMORY.md.aside"
cg --hook | grep -qF "Memory index missing: $C/docs/claude-memory/MEMORY.md" \
  && ok "check 1: missing MEMORY.md reported" || bad "check 1: $(cg --hook)"
mv "$TMP/MEMORY.md.aside" "$C/docs/claude-memory/MEMORY.md"

# 2) strays in the fallback, under the fully munged name ('_' and '.' too)
FB="$FAKEHOME/.claude/projects/$(printf '%s' "$C" | sed 's/[^a-zA-Z0-9]/-/g')/memory"
case "$FB" in *con-sumer-repo*) ;; *) bad "fixture: munged name lost the '_'/'.' mapping: $FB" ;; esac
mkdir -p "$FB"; echo x > "$FB/lost.md"
cg --hook | grep -qF "1 memory file(s) in the default fallback $FB" \
  && ok "check 2: a stray in the munged fallback dir reported" || bad "check 2: $(cg --hook)"
rm -rf "$FAKEHOME/.claude/projects"

# 2b) TD-11: a repo path outside printable ASCII. Claude Code counts UTF-16 code units, so an
#     emoji is TWO dashes — sed gets one (UTF-8 locale) or four (C). The expected name is
#     Claude Code's own (its JS under node), so the guard must hand this path to munge().
E="$TMP/r😀"; mkrepo "$E"; mkdir -p "$E/scripts/git-hooks" "$E/docs/claude-memory"
cp "$GUARD" "$INSTALLER" "$ROOT/files/scripts/"{agent_sessions,session_homes,cadence_config}.py "$E/scripts/"
printf '#!/bin/sh\nexit 0\n' > "$E/scripts/git-hooks/pre-push"; chmod +x "$E/scripts/git-hooks/pre-push"
: > "$E/docs/claude-memory/MEMORY.md"
git -C "$E" add -A; git -C "$E" -c user.email=t@t -c user.name=t commit -qm seed
bash "$E/scripts/install_git_hooks.sh" "$E" >/dev/null
FB="$FAKEHOME/.claude/projects/$(printf '%s' "$TMP" | sed 's/[^a-zA-Z0-9]/-/g')-r--/memory"
mkdir -p "$FB"; echo x > "$FB/lost.md"
for loc in C.UTF-8 C; do
  out=$(LC_ALL=$loc HOME="$FAKEHOME" XDG_CONFIG_HOME="$TMP/xdg" CLAUDE_PROJECT_DIR="$E" bash "$E/scripts/check_claude_memory.sh" --hook 2>&1)
  grep -qF "1 memory file(s) in the default fallback $FB" <<< "$out" \
    && ok "check 2 (LC_ALL=$loc): an emoji path probes Claude Code's own fallback name" || bad "check 2 emoji, LC_ALL=$loc: $out"
done
rm -rf "$FAKEHOME/.claude/projects"

# 3a) uncommitted memory in this repo
echo m > "$C/docs/claude-memory/new.md"
cg --hook | grep -qF "1 uncommitted change(s) in $C/docs/claude-memory (new.md) — commit & push" \
  && ok "check 3: an uncommitted memory reported, and named, in the main checkout" || bad "check 3a: $(cg --hook)"
rm "$C/docs/claude-memory/new.md"
# 3a') TD-080: whose the uncommitted memory is decides the advice. A worktree whose
#      memory is its own is told to commit on its branch; one whose setting still
#      names the MAIN checkout's directory is told not to commit them from there.
WT="$TMP/con_wt"; git -C "$C" worktree add -q -b topic "$WT"
wg() { HOME="$FAKEHOME" XDG_CONFIG_HOME="$TMP/xdg" CLAUDE_PROJECT_DIR="$WT" bash "$C/scripts/check_claude_memory.sh" "$@" 2>&1; }
mkdir -p "$WT/.claude"; printf '{"autoMemoryDirectory": "%s"}\n' "$WT/docs/claude-memory" > "$WT/.claude/settings.local.json"
echo m > "$WT/docs/claude-memory/mine.md"
out=$(wg --hook)
grep -qF "1 uncommitted change(s) in $WT/docs/claude-memory — commit them on your branch" <<< "$out" \
  && [ -z "$(cg --hook)" ] \
  && ok "check 3: a worktree's own uncommitted memory -> commit it on your branch; the main checkout hears nothing" || bad "check 3 worktree: $out / main: $(cg --hook)"
rm "$WT/docs/claude-memory/mine.md"
printf '{"autoMemoryDirectory": "%s"}\n' "$C/docs/claude-memory" > "$WT/.claude/settings.local.json"
echo m > "$C/docs/claude-memory/theirs.md"
out=$(wg --hook)
grep -qF "the MAIN checkout's memory" <<< "$out" && grep -qF "do not commit them from here" <<< "$out" \
  && ! grep -qF "commit & push" <<< "$out" \
  && ok "check 3: a worktree still naming the main checkout's memory is told not to commit it from there" || bad "check 3 old wiring: $out"
# the command it names: the launcher's word from a pin, scripts/ in a copy, and a blank CADENCE_REPO_ROOT is no pin (TD-476)
hint() { env "$@" HOME="$FAKEHOME" XDG_CONFIG_HOME="$TMP/xdg" CLAUDE_PROJECT_DIR="$WT" bash "$C/scripts/check_claude_memory.sh" --hook 2>&1 | grep -oE '\([^(]*hydrate_worktree\.sh, TD-080\)'; }
got="$(hint -u CADENCE_REPO_ROOT) $(hint CADENCE_REPO_ROOT=$' \t') $(hint CADENCE_REPO_ROOT="$C")"
[ "$got" = "(scripts/hydrate_worktree.sh, TD-080) (scripts/hydrate_worktree.sh, TD-080) (agent-cadence run hydrate_worktree.sh, TD-080)" ] \
  && ok "check 3: the hydrate command, in a copy, with a blank CADENCE_REPO_ROOT and from a pin" || bad "check 3 hydrate command: $got"
[ "$(grep -c "uncommitted change" <<< "$out")" = 1 ] && ! grep -qF "TD-329" <<< "$out" \
  && ok "check 3' (TD-329): the old wiring is warned once, not again by the main-checkout check" || bad "check 3' old wiring twice: $out"
# 3a'') TD-329: Claude Code writes a hydrated worktree's memory into the MAIN checkout's
#       directory whatever the worktree's setting names, so a worktree also hears of
#       uncommitted changes there, while its own directory is clean.
printf '{"autoMemoryDirectory": "%s"}\n' "$WT/docs/claude-memory" > "$WT/.claude/settings.local.json"
mv "$C/docs/claude-memory/theirs.md" "$TMP/theirs.md"
out=$(wg --hook)
mv "$TMP/theirs.md" "$C/docs/claude-memory/theirs.md"
! grep -qF "MAIN checkout's memory" <<< "$out" \
  && ok "check 3' (TD-329): a worktree whose main checkout's memory is clean hears nothing of it" || bad "check 3' clean main: $out"
out=$(wg --hook)
grep -qF "1 uncommitted change(s) in the MAIN checkout's memory, $(cd "$C" && pwd -P)/docs/claude-memory (theirs.md) — on no branch and in no PR" <<< "$out" \
  && grep -qF "probably not this session's" <<< "$out" \
  && grep -qF "move it into $(cd "$WT" && pwd -P)/docs/claude-memory and commit it on your branch" <<< "$out" \
  && grep -qF "never commit a note you did not write (cadence.md §7.2)" <<< "$out" \
  && ok "check 3' (TD-329): a hydrated worktree is warned of an uncommitted note in the main checkout's memory" || bad "check 3' main dirty: $out"
git -C "$C" add docs/claude-memory/theirs.md
out=$(wg --hook)
grep -qF "MAIN checkout's memory" <<< "$out" \
  && ok "check 3' (TD-329): a staged but uncommitted note in the main checkout still warns" || bad "check 3' staged: $out"
git -C "$C" rm -q --cached docs/claude-memory/theirs.md
grep -qF "MAIN checkout's memory" <<< "$(cg --hook)" \
  && bad "check 3' (TD-329): the main checkout itself got the worktree's warning" \
  || ok "check 3' (TD-329): the main checkout itself gets only its own warning"
rm "$C/docs/claude-memory/theirs.md"
git -C "$C" worktree remove --force "$WT"; git -C "$C" branch -q -D topic
# 3b) memory dir in ANOTHER repo: asked of that repo, and named as different
O2="$TMP/memrepo"; mkrepo "$O2"; mkdir -p "$O2/mem"; : > "$O2/mem/MEMORY.md"; echo m > "$O2/mem/a.md"
mkdir -p "$C/.claude"; printf '{"autoMemoryDirectory": "%s"}\n' "$O2/mem" > "$C/.claude/settings.local.json"
cg --hook | grep -qF "(in $O2, a different repo than this session's)" \
  && ok "check 3: dirty memory in another repo is asked of THAT repo" || bad "check 3b: $(cg --hook)"
# 3c) memory dir outside any git repo
mkdir -p "$TMP/nogit/mem"; : > "$TMP/nogit/mem/MEMORY.md"
printf '{"autoMemoryDirectory": "%s"}\n' "$TMP/nogit/mem" > "$C/.claude/settings.local.json"
cg --hook | grep -qF "$TMP/nogit/mem is not inside a git repo" \
  && ok "check 3: a memory dir outside git reported" || bad "check 3c: $(cg --hook)"
rm "$C/.claude/settings.local.json"

# 4) the pre-push guard: not installed / relative hooksPath / a foreign hooks dir /
#    a hook of the clone's own in .git/hooks / a copy of the guard there / installed
mv "$C/.git/hooks/pre-push" "$TMP/shim.aside"
cg --hook | grep -qF "the git hooks are not installed in this clone" \
  && ok "check 4: no hook installed reported" || bad "check 4a: $(cg --hook)"
git -C "$C" config core.hooksPath scripts/git-hooks
cg --hook | grep -qF "core.hooksPath (scripts/git-hooks) is relative" \
  && ok "check 4: the relative hooksPath reported as per-branch (TD-055)" || bad "check 4r: $(cg --hook)"
mkdir -p "$C/.husky"; git -C "$C" config core.hooksPath .husky
out=$(cg --hook)
echo "$out" | grep -qF "core.hooksPath (.husky) has no pre-push hook" && echo "$out" | grep -qF "do NOT repoint" \
  && ok "check 4: a foreign hooks dir without pre-push reported, never 'repoint'" || bad "check 4b: $out"
git -C "$C" config --unset core.hooksPath
printf '#!/bin/sh\nnpx lint-staged\n' > "$C/.git/hooks/pre-push"; chmod +x "$C/.git/hooks/pre-push"
cg --hook | grep -qF "is a pre-push hook of this clone's own, not the cadence main guard" \
  && ok "check 4: a clone's own pre-push in .git/hooks reported" || bad "check 4o: $(cg --hook)"
cp "$ROOT/files/scripts/git-hooks/pre-push" "$C/.git/hooks/pre-push"
[ -z "$(cg --hook)" ] && ok "check 4: a copy of the guard itself in .git/hooks passes" || bad "check 4g: $(cg --hook)"
mv "$TMP/shim.aside" "$C/.git/hooks/pre-push"
[ -z "$(cg --hook)" ] && ok "check 4: shim restored -> silent again" || bad "check 4c: $(cg --hook)"

# TD-063: a cloud session (CLAUDE_CODE_REMOTE) never hears the hooks warning — the harness clone
# has none and needs none — and hears one line about what differs there instead
mv "$C/.git/hooks/pre-push" "$TMP/shim.aside"
out=$(CLAUDE_CODE_REMOTE=true cg --hook)
! grep -q "hooks are not installed" <<< "$out" && grep -q "^ℹ cloud session (CLAUDE_CODE_REMOTE): the pre-push guard does not apply" <<< "$out" \
  && grep -q "gh may be missing or limited" <<< "$out" && ! grep -q "found issue" <<< "$out" \
  && ok "cloud session: no hooks warning, one note about what differs" || bad "cloud: $out"
cg --hook | grep -q "hooks are not installed" && ok "the same clone off the cloud still warns" || bad "local after cloud: $(cg --hook)"
out=$(CLAUDE_CODE_REMOTE=false cg --hook)
grep -q "hooks are not installed" <<< "$out" && ! grep -q "cloud session" <<< "$out" \
  && ok "CLAUDE_CODE_REMOTE=false is not a cloud session (only the exact value true is)" || bad "remote=false: $out"
mv "$TMP/shim.aside" "$C/.git/hooks/pre-push"

# TD-095: the Claude-only checks run only when Claude Code is in the `agents` setting (TD-100).
# A repo worked by another tool alone gets no setting warnings and no fallback-stray scan; the
# index, uncommitted and git checks still run, and the index message names no Claude setting.
R="$TMP/r95"; mkrepo "$R"; mkdir -p "$R/docs/claude-memory" "$R/.claude"
echo "- [x](x.md)" > "$R/docs/claude-memory/MEMORY.md"
printf '{"autoMemoryDirectory": null}\n' > "$R/.claude/settings.json"
git -C "$R" add -A && git -C "$R" -c user.email=t@t -c user.name=t commit -qm mem
FB="$FAKEHOME/.claude/projects/$(printf '%s' "$R" | sed 's/[^a-zA-Z0-9]/-/g')/memory"
mkdir -p "$FB"; echo stray > "$FB/lost.md"
out=$(run_guard "$R")
grep -q "memory file(s) in the default fallback" <<< "$out" && grep -q "no usable top-level string value" <<< "$out" \
  && ok "TD-095: default agents (claude): the fallback strays and the setting warning are reported" || bad "td095 default: $out"
printf 'agents = "codex"\n' > "$R/docs/cadence.toml"; echo new > "$R/docs/claude-memory/new.md"
out=$(run_guard "$R"); rm "$R/docs/claude-memory/new.md"
! grep -q "fallback" <<< "$out" && ! grep -q "autoMemoryDirectory" <<< "$out" && grep -q "uncommitted change" <<< "$out" \
  && ok "TD-095: agents = codex: no Claude check runs; the uncommitted check still does" || bad "td095 codex: $out"
git -C "$R" add -A && git -C "$R" -c user.email=t@t -c user.name=t commit -qm toml
out=$(run_guard "$R")
grep -q "^OK: .*no fallback check (Claude Code is not in agents)" <<< "$out" \
  && ok "TD-095: agents = codex, clean: OK says the fallback was not checked" || bad "td095 ok line: $out"
rm "$R/docs/claude-memory/MEMORY.md"
out=$(run_guard "$R")
grep -qF "Memory index missing: $R/docs/claude-memory/MEMORY.md — the memory directory has no index" <<< "$out" && ! grep -q "autoMemoryDirectory" <<< "$out" \
  && ok "TD-095: agents = codex: a missing index is reported without naming Claude's setting" || bad "td095 index: $out"
git -C "$R" checkout -q -- docs/claude-memory/MEMORY.md
printf '{"autoMemoryDirectory": "%s"}\n' "$TMP/elsewhere" > "$R/.claude/settings.json"; git -C "$R" add -A; git -C "$R" -c user.email=t@t -c user.name=t commit -qm stale
out=$(run_guard "$R")
grep -qF "OK: 1 memory files tracked in $R/docs/claude-memory; no fallback" <<< "$out" && ! grep -q "autoMemoryDirectory\|elsewhere" <<< "$out" \
  && ok "TD-095: agents = codex: a stale autoMemoryDirectory is ignored; docs/claude-memory is watched" || bad "td095 stale: $out"
printf 'agents = "codex, claude"\n' > "$R/docs/cadence.toml"
out=$(run_guard "$R")
grep -q "memory file(s) in the default fallback" <<< "$out" \
  && ok "TD-095: agents = codex, claude: the fallback check runs again" || bad "td095 both: $out"
printf 'agents = \n' > "$R/docs/cadence.toml"
out=$(run_guard "$R")
grep -q "memory file(s) in the default fallback" <<< "$out" \
  && ok "TD-095: an unreadable agents setting fails safe (the Claude checks run)" || bad "td095 unreadable: $out"

# --- TD-140: a memory [[link]] names the target's name: slug; check #7 warns (never fails) where it names a file.
#     TD-502: a link that names nothing is a memory not yet written: no warning, a run by hand names it, the hook does not
R="$TMP/links"; mkrepo "$R"; M="$R/docs/claude-memory"; mkdir -p "$M"
printf -- '- [A](feedback_alpha_rule.md)\n' > "$M/MEMORY.md"
printf -- '---\nname: alpha-rule\ndescription: a\n---\nSee [[beta-rule]].\n' > "$M/feedback_alpha_rule.md"
printf -- '---\nname: beta-rule\ndescription: b\n---\nSee [[alpha-rule]], and `[[not_a_link]]` in code.\n```\n[[fenced_example]]\n```\n' > "$M/feedback_beta_rule.md"
git -C "$R" add -A && git -C "$R" commit -qm mem
out=$(run_guard "$R"); rc=$?
[ $rc = 0 ] && ! grep -q "memory link" <<< "$out" && ok "TD-140: slug links (and links in code) are quiet" || bad "td140 clean: $out"
printf -- '---\nname: gamma-rule\ndescription: c\n---\nSee [[feedback_alpha_rule]] and [[delta-rule]].\n' > "$M/feedback_gamma_rule.md"
git -C "$R" add -A && git -C "$R" commit -qm mem2
out=$(run_guard "$R"); rc=$?
[ $rc = 0 ] && grep -q "1 memory link(s) match no memory's name:" <<< "$out" \
  && grep -qF "feedback_gamma_rule.md: [[feedback_alpha_rule]] names a file — use its name: [[alpha-rule]]" <<< "$out" \
  && ok "TD-140: a filename link names its slug, never a failure (exit 0)" || bad "td140 bad links rc=$rc: $out"
unwritten() { grep -q "^ℹ $1 memory link(s) to a memory not yet written.*: feedback_gamma_rule.md: \[\[delta-rule\]\]" <<< "$out"; }
unwritten 1 && ! grep "•" <<< "$out" | grep -q "delta-rule" && ! grep -q "^OK:" <<< "$out" \
  && ok "TD-502: beside a warning, a run by hand names the unwritten link on a line of its own" || bad "td502 by hand, warned: $out"
hook() { HOME="$FAKEHOME" XDG_CONFIG_HOME="$TMP/xdg" CLAUDE_PROJECT_DIR="$R" bash "$GUARD" --hook 2>&1; }
out=$(hook)
grep -qF "[[feedback_alpha_rule]] names a file — use its name: [[alpha-rule]]" <<< "$out" && ! grep -q "delta-rule\|not yet written" <<< "$out" \
  && ok "TD-140, TD-502: the warning reaches the SessionStart hook's output, the unwritten link does not" || bad "td140 hook: $out"
printf -- '---\nname: gamma-rule\ndescription: c\n---\nSee [[delta-rule]], [[e1]], [[e2]], [[e3]], [[e4]] and [[e5]].\n' > "$M/feedback_gamma_rule.md"
git -C "$R" add -A && git -C "$R" commit -qm mem3
out=$(run_guard "$R"); rc=$?
[ $rc = 0 ] && grep -q "^OK: 4 memory files" <<< "$out" && unwritten 6 && grep -qF "[[e5]]" <<< "$out" && ! grep -q "⚠️" <<< "$out" \
  && ok "TD-502: unwritten links alone: a run by hand prints OK: and names every one" || bad "td502 by hand, ok rc=$rc: $out"
out=$(hook); rc=$?
[ $rc = 0 ] && [ -z "$out" ] && ok "TD-502: unwritten links alone: the hook prints nothing" || bad "td502 hook rc=$rc: $out"
printf 'No frontmatter.\n' > "$M/feedback_epsilon.md"
printf -- '---\nname: gamma-rule\ndescription: c\n---\nSee [[feedback_epsilon]] and [[MEMORY]].\n' > "$M/feedback_gamma_rule.md"
git -C "$R" add -A && git -C "$R" commit -qm mem4
for out in "$(run_guard "$R")" "$(hook)"; do
  grep -qF "[[feedback_epsilon]] names a file with no name: this check can read — give feedback_epsilon.md a name:" <<< "$out" \
    && grep -qF "[[MEMORY]] names the index" <<< "$out" && ! grep -q "not yet written" <<< "$out" \
    && ok "TD-502: a link to a file with no name: is warned of, saying the file needs one; one to the index is not told that" || bad "td502 no name: $out"
done
printf -- '---\nname: epsilon\n---\n' > "$M/feedback_epsilon.md"; git -C "$R" add -A && git -C "$R" commit -qm mem5
out=$(run_guard "$R")
grep -qF "use its name: [[epsilon]]" <<< "$out" && ! grep -q "^ℹ" <<< "$out" \
  && ok "TD-502: a warning with no unwritten link: no ℹ line" || bad "td502 no note: $out"
if [ "$(id -u)" != 0 ]; then
  chmod 000 "$M/feedback_epsilon.md"; out=$(run_guard "$R"); chmod 644 "$M/feedback_epsilon.md"
  grep -qF "[[feedback_epsilon]] names a file with no name: this check can read" <<< "$out" \
    && ok "TD-502: a linked file that cannot be read is warned of, never called unwritten" || bad "td502 unreadable: $out"
fi
# a file name with a newline, or with bytes that are no UTF-8 (not every filesystem takes one), loses neither line
printf 'See [[feedback_epsilon]] and [[z1]].\n' > "$M/a"$'\n'"b.md"
{ printf 'See [[z2]].\n' > "$M/z"$'\xff'".md"; } 2>/dev/null
out=$(run_guard "$R")
grep "•" <<< "$out" | grep -qF "a b.md: [[feedback_epsilon]] names a file — use its name: [[epsilon]]" \
  && grep "^ℹ" <<< "$out" | grep -qF "a b.md: [[z1]]" \
  && ok "TD-502: an odd file name costs neither the warning nor the note" || bad "td502 odd names: $out"


# --- TD-491: a second login (CLAUDE_CONFIG_DIR) keeps its user settings and its fallback memory in its own folder.
#     The guard looks in every login's folder, names each stray's, and reads this login's own user settings.
R="$TMP/r491"; mkrepo "$R"; mkdir -p "$R/docs/claude-memory"; echo "- [x](x.md)" > "$R/docs/claude-memory/MEMORY.md"
git -C "$R" add -A && git -C "$R" commit -qm mem
H="$TMP/home491"; ENC=$(printf '%s' "$R" | sed 's/[^a-zA-Z0-9]/-/g')
ALT="$H/.claude-alt"; FAR="$TMP/far login"
mkdir -p "$H/.claude/projects/$ENC/memory" "$ALT/projects/$ENC/memory" "$FAR/projects/$ENC/memory"
g491() { env "$@" HOME="$H" XDG_CONFIG_HOME="$TMP/xdg" CLAUDE_PROJECT_DIR="$R" bash "$GUARD" 2>&1; }
says() { grep -qF "$2 memory file(s) in the default fallback $1/projects/$ENC/memory are NOT" <<< "$out"; }
out=$(g491 A=1); grep -q "default fallback\|cannot be read" <<< "$out" && bad "td491 clean: $out" || ok "TD-491: empty folders in each login: no stray"
echo a > "$ALT/projects/$ENC/memory/a.md"; echo f > "$FAR/projects/$ENC/memory/f.md"; echo g > "$FAR/projects/$ENC/memory/g.md"
out=$(g491 A=1)
says "$ALT" 1 && ! grep -qF "$H/.claude/projects" <<< "$out" && ! grep -qF "$FAR" <<< "$out" \
  && ok "TD-491: a note in a ~/.claude-* login's fallback is named, from a session on the first login" || bad "td491 alt: $out"
echo m > "$H/.claude/projects/$ENC/memory/m.md"
out=$(g491 CLAUDE_CONFIG_DIR="$FAR")
says "$FAR" 2 && says "$ALT" 1 && says "$H/.claude" 1 && ok "TD-491: CLAUDE_CONFIG_DIR's folder, wherever it is, and every other login's, each by name" || bad "td491 env: $out"
ln -s "$ALT" "$H/.claude-link"
out=$(g491 CLAUDE_CONFIG_DIR="$ALT")
[ "$(grep -c "default fallback" <<< "$out")" = 2 ] && says "$ALT" 1 && ok "TD-491: one folder under two names is reported once" || bad "td491 link: $out"
# no python3: claude_homes() cannot be asked, and the same folders are looked in
out=$(g491 CLAUDE_CONFIG_DIR="$FAR" PATH="$SHIM")
says "$FAR" 2 && says "$ALT" 1 && says "$H/.claude" 1 && [ "$(grep -c "default fallback" <<< "$out")" = 3 ] \
  && ok "TD-491: with no python3, the same folders" || bad "td491 no python3: $out"
# TD-512: a folder that only a launcher's tool-homes.json names, its name not UTF-8 too, is looked in; a fault of the file is
# said, and a listed folder that is not there is not
g512() { g491 AGENT_CADENCE_REG_DIR="$TMP/reg512" "$@"; }
mkdir -p "$TMP/reg512"; ODD="$TMP/login"$'\377'; mkdir -p "$ODD/projects/$ENC/memory"; echo o > "$ODD/projects/$ENC/memory/o.md"
thomes() { printf '{"format": 1, "written_by": "t", "homes": [%s]}' "$1" > "$TMP/reg512/tool-homes.json"; }
thomes '{"tool": "claude", "folder": "'"$FAR"'"}, {"tool": "claude", "folder": "'"$TMP"'/login\udcff"}, {"tool": "claude", "folder": "'"$TMP"'/gone"}'
out=$(g512 A=1)
says "$FAR" 2 && LC_ALL=C says "$ODD" 1 && ! grep -qF "too few folders" <<< "$out" && ! grep -qF "$TMP/gone" <<< "$out" \
  && ok "TD-512: the folders tool-homes.json lists are looked in, and one that is not there is not told" || bad "td512 listed: $out"
thomes '{"tool": "claude"}, {"tool": "claude", "folder": "'"$FAR"'"}'; out=$(g512 A=1)
says "$FAR" 2 && grep -qF "too few folders, since the list of every login's folder cannot be read whole: $TMP/reg512/tool-homes.json (written by t): entry 1, of claude" <<< "$out" \
  && ok "TD-512: an entry of Claude Code's that cannot be read is said, and the others are looked in" || bad "td512 entry: $out"
printf '{"format": 1, "written_by": "x\\ud83d", "homes": [{"tool": "claude"}, {"tool": "claude", "folder": "%s"}]}' "$FAR" > "$TMP/reg512/tool-homes.json"; out=$(g512 A=1)
says "$FAR" 2 && grep -qF "(written by x?): entry 1, of claude" <<< "$out" && ok "TD-512: half a character in written_by hides nothing" || bad "td512 surrogate: $out"
thomes '{"tool": "codex"}'; ! grep -qF "too few folders" <<< "$(g512 A=1)" && ok "TD-512: another tool's is not" || bad "td512 codex: $(g512 A=1)"
echo '{' > "$TMP/reg512/tool-homes.json"; out=$(g512 A=1)
grep -qF "$TMP/reg512/tool-homes.json is not JSON" <<< "$out" && says "$ALT" 1 && ! grep -qF "too few folders" <<< "$(g512 CADENCE_AGENTS=codex)" \
  && ok "TD-512: a file that cannot be read is said where Claude Code is one of the tools, and today's folders are looked in" || bad "td512 file: $out"
rm "$H/.claude-link"
if [ "$(id -u)" != 0 ]; then
  A="$ALT/projects/$ENC/memory"
  for c in "000 $A" "111 $A" "444 $A" "000 $ALT/projects" "000 $ALT"; do
    d="${c#* }"; chmod "${c%% *}" "$d"; out=$(g491 A=1); chmod 755 "$d"
    grep -qF "$A cannot be read, so this check cannot tell" <<< "$out" && says "$H/.claude" 1 \
      && ok "TD-491: a login's folder that cannot be read is named, never taken for empty (${c%% *} ${d#"$H"/})" || bad "td491 unreadable $c: $out"
  done
  mkdir -p "$TMP/locked/login/projects/$ENC/memory"; echo l > "$TMP/locked/login/projects/$ENC/memory/l.md"; chmod 000 "$TMP/locked"
  out=$(g491 CLAUDE_CONFIG_DIR="$TMP/locked/login"); chmod 755 "$TMP/locked"
  grep -qF "$TMP/locked/login/projects/$ENC/memory cannot be read" <<< "$out" && ok "TD-491: nor one behind a parent that cannot be searched" || bad "td491 locked parent: $out"
fi
# a memory folder that is itself a link is looked in
mkdir -p "$H/.claude-ln/projects/$ENC" "$TMP/linked"; echo k > "$TMP/linked/k.md"; ln -s "$TMP/linked" "$H/.claude-ln/projects/$ENC/memory"
out=$(g491 A=1); says "$H/.claude-ln" 1 && ok "TD-491: a memory folder that is a link" || bad "td491 linked: $out"
rm -r "$H/.claude-ln"
# where memory goes with an unloadable setting: this login's fallback, not ~/.claude's
mkdir -p "$R/.claude"; printf '{"autoMemoryDirectory": "/x",}\n' > "$R/.claude/settings.local.json"
out=$(g491 CLAUDE_CONFIG_DIR="$FAR"); rm -r "$R/.claude"
grep -qF "going to the default fallback ($FAR/projects/$ENC/memory)" <<< "$out" && ok "TD-491: the fallback a warning names is this login's" || bad "td491 fallback name: $out"
# the user settings: this login's own, in place of ~/.claude's
rm -r "$H/.claude/projects" "$ALT/projects" "$FAR/projects"
printf '{"autoMemoryDirectory": "%s"}\n' "$TMP/home-mem" > "$H/.claude/settings.json"
printf '{"autoMemoryDirectory": "%s"}\n' "$TMP/far-mem" > "$FAR/settings.json"
grep -qF "Memory index missing: $TMP/home-mem/MEMORY.md" <<< "$(g491 A=1)" && grep -qF "Memory index missing: $TMP/home-mem/MEMORY.md" <<< "$(g491 CLAUDE_CONFIG_DIR=)" \
  && ok "TD-491: CLAUDE_CONFIG_DIR unset or empty: ~/.claude's settings" || bad "td491 settings unset: $(g491 A=1)"
out=$(g491 CLAUDE_CONFIG_DIR="$FAR")
grep -qF "Memory index missing: $TMP/far-mem/MEMORY.md (autoMemoryDirectory from $FAR/settings.json)" <<< "$out" && ! grep -qF "home-mem" <<< "$out" \
  && ok "TD-491: CLAUDE_CONFIG_DIR set: its settings.json, in place of ~/.claude's" || bad "td491 settings: $out"
rm "$FAR/settings.json"; out=$(g491 CLAUDE_CONFIG_DIR="$FAR")
! grep -qF "home-mem" <<< "$out" && ok "TD-491: CLAUDE_CONFIG_DIR with no settings.json: ~/.claude's are still not read" || bad "td491 no settings: $out"
out=$(g491 CLAUDE_CONFIG_DIR=rel/login)
grep -qF "CLAUDE_CONFIG_DIR is a relative path ('rel/login')" <<< "$out" && ! grep -qF "home-mem" <<< "$out" \
  && ok "TD-491: a relative CLAUDE_CONFIG_DIR is said, and no user settings are read" || bad "td491 relative: $out"

# A skip is counted in the tally, and is a failure wherever CI is set (TD-046).
echo; echo "$PASS passed, $FAIL failed${SKIPPED:+ ($SKIPPED skipped)}" | sed 's/ (0 skipped)//'
[ "$FAIL" = 0 ] && { [ "$SKIPPED" = 0 ] || [ -z "${CI:-}" ]; }
