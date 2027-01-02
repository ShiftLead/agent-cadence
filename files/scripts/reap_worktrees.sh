#!/usr/bin/env bash
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/reap_worktrees.sh
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
# Report (and optionally remove) worktrees whose work has landed on origin/main.
#
# WHY NOT A CRON
# --------------
# A worktree records an ABSOLUTE path in .git/worktrees/<name>/gitdir — the one
# in force where it was created. When the same repo is reachable at two paths
# (the common case: a container sees /workspaces/<repo> while the host sees
# ~/dev/<repo>), every worktree created on one side looks, from the other, like
# its directory is gone. That is exactly `git worktree prune`'s cleanup
# condition, so a scheduler running on the far side silently de-registers live
# worktrees. Run worktree maintenance from the same namespace that created
# them — which, when sessions run in a container, means a session or a git hook
# rather than a host cron. See cadence.md's containers appendix.
#
# The trigger is scripts/git-hooks/post-merge, which fires on `git pull --ff-only`
# (verified) — i.e. exactly when the anchor pulls after merging a PR, which is
# the moment a worktree becomes reapable. No scheduler, no marker file. A
# worktree never needs to declare that it is temporary: cadence §1 says all of
# them are, so the flag would be true for every one and carry no information.
# Landed-ness is computed instead, which is why it cannot go stale the way a
# marker left by a crashed session would.
#
# WHAT COUNTS AS REAPABLE — all five, or it is left alone
#   landed   the branch's own files are identical to origin/main — or it landed and main
#            has edited those files since (TD-059, below)
#   clean    no modified, no untracked AND no ignored files (scratch must never
#            be reaped), bar a short allowlist of derived paths — see IGNORED;
#            the same inside every checked-out submodule, whose commits must all
#            be on a remote — see SUBMODULES
#   idle     no process works in it: a session of any tool and any login, a shell, an
#            editor, a server — see IN USE
#   unlocked no lock holds it, whoever set it and however old it is — see LOCKS
#   nested   nothing inside it belonging to ANOTHER repo holds unsaved work
#
# IN USE (TD-493)
# ---------------
# A worktree is in use when a process's working directory is that worktree or inside
# it, whoever runs the process. /proc says so for all of them at once, so no login's
# folder is asked and no session is one this script cannot name. A session that stays
# in its own directory and works in a second worktree is seen there only while one of
# its commands runs. Under a worktree whose work has landed and that is clean, the report
# names each process, `in use by: node (pid 4242)`: one left behind by a session that has
# ended keeps the worktree until it stops. Never its command line, which can hold a secret.
#
# Where the processes cannot answer — no /proc (macOS), a sandbox that shows only part
# of them, a session whose directory cannot be read — nothing is removed, and the
# warning says why (agent_sessions.py, working()).
#
# THE `nested` CHECK, AND WHY `clean` COULD NOT COVER IT
# ------------------------------------------------------
# In a constellation (cadence.md §9) a worktree can contain worktrees of the
# sibling repos, put there by scripts/hydrate_worktree.sh. Those siblings are
# separate repos, and every check above is blind to them:
#
#   - `clean` asks THIS repo for its status, and the nested directories are
#     gitignored here, so a sibling with a week of uncommitted work reads
#     clean=yes.
#   - `git worktree remove` does not refuse either. Measured on git 2.39.5: it
#     succeeds, deletes the nested tree along with the parent, and leaves the
#     sibling holding a `prunable` registration. No warning, no exit code.
#
# So the single most destructive path in this repo ran, unattended from the
# post-merge hook, straight through the one thing that would have stopped it.
# The `nested` column closes that: `hydrate_worktree.sh --check` reports whether
# every nested worktree's work has landed (its files read the same on the sibling's
# default branch, or its last commit is in a pull request merged there: TD-424; that
# question goes to the sibling's forge, and only for a worktree whose own work has
# landed, so on any other `nested=no` may mean *not asked*), and the reap loop runs
# `--dehydrate` — which removes them through their OWN repos, so registrations
# go with the directories — and proceeds only if that exits 0.
#
# Consumers synced before hydrate_worktree.sh existed have no such script; there
# the column reads `n/a` and nothing changes, which is correct, because without
# that script nothing creates nested worktrees in the first place.
#
# LOCKS (TD-507)
# --------------
# git lets anyone lock a worktree, with a reason or none: a person, a coding tool on one it
# made, or git itself while it makes one (`initializing`, which an interrupted `git worktree
# add` leaves behind). This script removes none that is locked and lifts no lock. It does not
# judge from the reason whether the owner has gone: each tool words its own, and may change
# it. Under every locked worktree the report gives the reason as git does, `locked: <reason>`,
# in quotes and escapes where it holds an odd character.
#
# A lock can outlive whoever set it, and then the worktree stays until someone clears it by
# hand: whoever set the lock, or the person, once whoever set it is done with the worktree. A
# process number in a reason is no proof of that: numbers are used again, and one from a
# container or another machine means nothing here.
#
#   git worktree list --porcelain        # every worktree, with `locked <reason>`
#   git worktree unlock <path>
#
# Best stop there: the next run judges it as any other, and --reap removes it only if it passes
# every check. It keeps one with no branch, or with no directory. To remove one yourself, look
# first at what goes with it, in this order:
#
#   git -C <path> status --ignored --untracked-files=all          # files saved nowhere else
#   git -C <path> log --oneline HEAD --not --branches --remotes   # commits on no branch: give them one
#   scripts/hydrate_worktree.sh --dehydrate <path>                # where other repos are nested in it: if it fails, stop
#   git worktree remove <path>
#
# - No directory: `git worktree remove` clears the record. First be sure that it is gone, and
#   not just out of sight: where containers share the repo, a worktree made on one side looks
#   gone from the other (WHY NOT A CRON, above). `git worktree prune` drops every
#   unlocked one that looks so.
# - An add that was interrupted (`initializing`): files read as deleted, and those already
#   written as untracked too. `git -C <path> reset` makes the status true. (Where it says that
#   `index.lock` exists, and no git process is at work there, delete that file and run it again.)
#   If the first command of the list then shows only deleted files (` D`), no file is lost, and
#   `git worktree remove --force <path>` removes it.
# - Never `remove -f -f`, which git's own message offers: it skips the lock and deletes unsaved work.
#
# IGNORED FILES ARE SCRATCH TOO (TD-054)
# --------------------------------------
# `git status --untracked-files=all` never lists IGNORED paths, and `git
# worktree remove` deletes them without --force. Reproduced on git 2.48.1: a
# worktree whose only unsaved file is scratch/notes.txt under an ignored
# scratch/ printed no status lines, was removed, and the file was gone. The
# scratch a session is most likely to leave — notes in an ignored dir, build
# output, a downloaded fixture — is ignored by construction, and so are two
# worse things: a nested FULL clone (a .git directory, which hydrate's scan
# prunes, so `nested` passes it) with its unpushed commits, and a worktree's
# .claude/settings.local.json when it holds something the main checkout's does
# not (a permission granted in that worktree).
#
# So `clean` also reads `git status --ignored --untracked-files=all` (the
# traditional mode lists ignored files one by one, and a nested repo as one
# `dir/` entry) and every ignored entry blocks, except:
#   - anything under a __pycache__/ directory (derived, regenerated on import);
#   - a symlink (removing it never touches its target — hydrate's links);
#   - .claude/settings.local.json when hydrate_worktree.sh --settings-disposable
#     says it is the copy hydrate wrote and holds nothing the main checkout's file
#     lacks (TD-080: every hydrated worktree carries one, so a copy that blocked
#     would make every worktree unreapable);
#   - a nested WORKTREE (`dir/.git` is a file) when hydrate_worktree.sh is
#     present, at most nested_depth() deep (3, or the deepest configured path) and not
#     under node_modules: exactly what hydrate's
#     --check/--dehydrate see, so the `nested` column already judges it (a
#     parity pair with find_nested_worktrees's -maxdepth 4; test case 20 pins
#     both sides of the boundary).
# A nested .git DIRECTORY always blocks. The report prints the blocking paths
# under the row, so a person can delete them deliberately. The ignored scan
# walks ignored trees (.venv, node_modules), so it runs only for a worktree
# that has already passed landed and the tracked/untracked check — any other
# row is kept regardless, and its clean column says tracked+untracked only.
#
# SUBMODULES (TD-142)
# ------------------
# `git worktree remove` refuses a worktree with a checked-out submodule
# ("working trees containing submodules cannot be moved or removed"), so such a
# tree read REAPABLE and failed on every --reap. `--force` removes it, and takes
# the submodule's git dir with it (.git/worktrees/<name>/modules/<sub>), so
# anything only that submodule holds goes too. Measured on git 2.48.1: the
# parent's status does show untracked or modified content in a submodule
# (` M sub`, unless submodule.<name>.ignore says otherwise), but not the
# submodule's IGNORED files, and not a commit the parent has already recorded
# that was never pushed — that commit was gone after `remove --force`.
#
# So each submodule `git submodule foreach --recursive` visits (the checked-out
# ones; an uninitialised one is an empty directory and removes without --force)
# is judged as itself: its own status, its ignored scratch with NO exemptions
# (ignored_blockers' settings and nested-worktree rules are about this repo's
# hydrate, which knows nothing of the submodule), and no commit on any of its
# refs — HEAD, branches, tags, a stash — that no remote-tracking ref holds. Any
# failure reads clean=no and the report names the submodule. Only a tree that
# passes is removed with --force, and only after the parent's status and these
# checks run again at the destructive step, since --force skips git's own
# dirty check.
#
# THE LANDED TEST IS SCOPED, AND HAS TO BE
# ----------------------------------------
# Squash merges (§4) sever ancestry, so `git log origin/main..<branch>` reports
# every merged branch as unmerged forever. Content comparison is the answer —
# but plain `git diff origin/main <branch>` is also wrong, because it reports
# main's *other* advances as differences, so a landed branch reads as unlanded
# the moment anything else merges. Scope the diff to the files the branch itself
# touched, which is what cadence §1's `git diff origin/main HEAD -- <your files>`
# means. Demonstrated:
#
#   git diff --stat main topic          -> shows g, an unrelated file main gained
#   git diff --stat main topic -- f     -> empty; topic's own file did land
#
# If main later edits those same files, the scoped test says "not landed" forever.
# So a second question is asked then (TD-059, decided 2026-09-25): did the branch land
# on main, which has edited its files since? That is check_cadence.py's
# landed_since_edited() — the PR's squash matched by patch-id among main's first-parent
# commits, offline — called by import, never copied, so the reaper, the cadence check
# and the sweep share ONE definition. One python process answers it for every worktree and
# branch of a run, and reads main's commits once (TD-362). "yes" reports landed=since and counts as landed;
# "reverted" (main undid it) and anything it cannot answer (no python3, no
# check_cadence.py beside the reaper) stay "no", and the worktree survives. Known limit
# of the predicate: a PARTIAL revert still reads "since"; the other four gates are
# unchanged.
#
# BRANCHES WITHOUT A WORKTREE (TD-032) get their own report section and gates —
# see ORPHAN BRANCHES below the worktree loop.
#
# A LIMIT ON THE TIME (TD-362)
# ----------------------------
# The post-merge hook gives a run 20 seconds (`--limit`), and a run that was killed there
# printed nothing at all. So a run with a limit stops by itself a few seconds before it,
# prints what it found, and says how many worktrees and branches it did not look at.
# Worktrees are judged first. One that was not looked at, or whose look was cut short, has
# no row, is only counted, and is never removed. Without `--limit` nothing is cut.
#
# USAGE
#   scripts/reap_worktrees.sh            # report only
#   scripts/reap_worktrees.sh --reap     # remove the ones that pass every check (worktrees and orphan branches)
#   scripts/reap_worktrees.sh --quiet    # print nothing when there is nothing to say
#   scripts/reap_worktrees.sh --limit 20 # stop a little before 20 seconds and say what was not looked at

set -uo pipefail

REAP=0
QUIET=0
LIMIT=0
SECONDS=0
while [[ $# -gt 0 ]]; do
    a="$1"; shift
    case "$a" in
        --reap) REAP=1 ;;
        --quiet) QUIET=1 ;;
        --limit)
            LIMIT="${1:-}"; shift
            [[ "$LIMIT" =~ ^[1-9][0-9]{0,8}$ ]] || { echo "--limit takes whole seconds, 1 or more" >&2; exit 2; } ;;
        # Print the leading comment block, however long it grows: awk stops at the
        # first non-comment line instead of a hardcoded count. The count it replaces
        # was already two short of the USAGE section, so -h never printed the usage
        # it exists to print, and the provenance header above would have made any
        # fixed number wrong again.
        -h|--help) awk 'NR>1 && /^[^#]/ && NF {exit} {print}' "$0"; exit 0 ;;
        *) echo "unknown option: $a" >&2; exit 2 ;;
    esac
done

# The time limit (header: A LIMIT ON THE TIME). STOP_AT is when to stop looking: 3 seconds before
# the limit, or a quarter of a short one.
CUT=0
STOP_AT=0
if [[ $LIMIT -gt 0 ]]; then
    margin=$(( LIMIT >= 12 ? 3 : (LIMIT + 3) / 4 ))
    STOP_AT=$(( LIMIT - margin ))
fi
# True once this run must stop looking; it stays true.
time_up() {
    [[ $LIMIT -gt 0 && $SECONDS -ge $STOP_AT ]] && CUT=1
    [[ $CUT -eq 1 ]]
}
# within <command>: run it, under a limit for no longer than is left; 124 when it was cut short.
# Whoever calls it drops the item it was judging once time_up says so, so a cut answer is never used.
within() {
    [[ $LIMIT -gt 0 ]] || { "$@"; return; }
    local left=$(( STOP_AT - SECONDS ))
    [[ $left -gt 0 ]] || return 124
    if command -v timeout >/dev/null 2>&1; then timeout "$left" "$@"; else "$@"; fi
}

# Git starts a hook with GIT_DIR set when the merge ran in a linked worktree, and GIT_DIR wins over
# `git -C <path>`: every row would be read from that one worktree's branch, commit and index (TD-508).
# So git's own list of the variables that name a repo goes, for this script and all it starts. The two
# that carry configuration stay, as git keeps them for a submodule: a safe.directory can come that way.
unset $(git rev-parse --local-env-vars | grep -vxE 'GIT_CONFIG_(PARAMETERS|COUNT)')

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TOP="$(git rev-parse --show-toplevel 2>/dev/null)" && TOP="$(cd "$TOP" && pwd -P)"
COMMON="$(git rev-parse --git-common-dir 2>/dev/null)" || { echo "not in a git repository git can read: no worktree was looked at" >&2; exit 2; }
CLONE_ROOT="$(cd "$(dirname "$COMMON")" && pwd)" || exit 0
cd "$CLONE_ROOT" || exit 0

# Sibling scripts come from the MAIN checkout, never from the worktree this copy
# happens to run in: hydrate's --check/--dehydrate gates the destructive path,
# and a worktree mid-edit on it (or on an old branch) must not swap in its own
# logic. So: $CLONE_ROOT/scripts/<name> first — exactly what a consumer always
# used — then the main checkout's copy at THIS script's repo-relative directory
# (files/scripts/ in agent-cadence itself, where scripts/ does not exist and a
# hardcoded path left the reaper blind to hydrate and the sessions, TD-038),
# and only then the copy beside this one.
REL=""
case "$HERE/" in "${TOP:-/nonexistent}"/*) REL="${HERE#"$TOP"}"; REL="${REL#/}" ;; esac
sibling() {
    local c
    for c in "$CLONE_ROOT/scripts/$1" ${REL:+"$CLONE_ROOT/$REL/$1"} "$HERE/$1"; do
        [[ -e "$c" ]] && { printf '%s\n' "$c"; return; }
    done
    printf '%s\n' "$CLONE_ROOT/scripts/$1"
}
HYDRATE="$(sibling hydrate_worktree.sh)"
CADENCE_PY="$(sibling check_cadence.py)"
ADAPTER_DIR="$(dirname "$(sibling agent_sessions.py)")"

# Default branch — cadence.md §9 "Default-branch rule". Parity: this function is copied
# verbatim into pre-push, reap_worktrees.sh, open_worktree.sh and hydrate_worktree.sh,
# and default_branch() in the Python scripts follows the same rule; tests/test_default_branch.sh
# runs every copy against the same fixtures. Prints a branch NAME, never empty.
default_branch() {
    local repo="$1" b
    b="$(git -C "$repo" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)"
    for b in "${b#origin/}" "$(git -C "$repo" config init.defaultBranch 2>/dev/null)" main master; do
        if [[ -n "$b" ]] && git -C "$repo" rev-parse --verify -q "refs/remotes/origin/$b" >/dev/null; then
            echo "$b"; return 0
        fi
    done
    echo main
}
BASE="origin/$(default_branch .)"

# Only fetch when a human is driving. In hook mode we have just pulled, so
# origin/main is already current and a network call would slow every pull.
[[ $QUIET -eq 0 ]] && git fetch -q origin 2>/dev/null

# Which worktrees are locked, whoever set the lock, and why (header: LOCKS): a line
# `<reason>\t<path>` for each. git quotes a reason with a control character in it, a tab
# or a newline too, so the first tab ends the reason.
LOCKED="$(git worktree list --porcelain | awk '
    /^worktree /      { p = substr($0, 10) }
    /^locked( |$)/    { print substr($0, 8) "\t" p }
')"

# Which process works in which directory (header: IN USE), from the session adapter,
# one look for the whole run: a line `<pid>\t<name>\t<directory>/` for each. The
# directory is last and ends in a slash, so a tab or a space in it is not lost to
# `read`. A newline in it, and any control character in the name, is a `?`.
#
# EVERY failure here must produce the __UNKNOWN__ sentinel, because the fallback
# for "I don't know who's there" has to be "don't delete anything". The two
# halves that guarantee it:
#   - the `except Exception` inside, for anything the python raises, whose reason
#     follows the sentinel;
#   - the `|| IN_USE=__UNKNOWN__` outside, for the interpreter not running at
#     all. Without it the substitution yields an empty string with stderr
#     swallowed, no sentinel appears, and every worktree reads idle=yes —
#     including ones with a live session in them.
# A `command -v python3` pre-check used to sit here too; it was removed as
# genuinely redundant — mutation testing showed the `||` already covers the
# missing-interpreter case, and an unreachable branch no test can pin is a
# liability rather than defence in depth.
IN_USE="$(ADAPTER_DIR="$ADAPTER_DIR" python3 - <<'PY' 2>/dev/null
import os, sys
sys.path.insert(0, os.environ["ADAPTER_DIR"])
def plain(b):
    return bytes(c if c >= 32 and c != 127 else 63 for c in b)
try:
    from agent_sessions import cannot_see, working
    # What could not be looked at is not the same fact as nobody there: anything in
    # `blind` turns into the sentinel, and nothing is reaped.
    seen = working(os.getcwd())
    if seen.blind:
        raise RuntimeError(cannot_see(seen))
    out = [b"%d\t%s\t%s/" % (s["pid"], plain(os.fsencode(s["name"])) or b"?", os.fsencode(os.path.realpath(s["cwd"])).replace(b"\n", b"?")) for s in seen.items]
except Exception as e:
    out = [b"__UNKNOWN__ " + plain(str(e).encode("utf-8", "replace"))]
sys.stdout.buffer.write(b"\n".join(out))
PY
)" || IN_USE="__UNKNOWN__ python3 did not run"

if [[ "$IN_USE" == __UNKNOWN__* ]]; then
    echo "warn: ${IN_USE#__UNKNOWN__ }, so whether a worktree is in use is unknown — not reaping anything" >&2
    REAP=0
fi

# Print the ignored paths in worktree $1 that removing it would destroy (see
# IGNORED FILES above), one per line; nothing means none. Exit non-zero when
# git itself fails, which the caller treats as not clean.
# Nested-worktree scan depth (TD-058) — a §7 parity pair: hydrate_worktree.sh's
# find_nested_worktrees and reap_worktrees.sh's ignored_blockers() must agree on how deep
# a nested worktree can sit, or one sibling is invisible to hydrate yet exempt in the
# reaper. The deepest path configured in docs/nested-repos.txt, never less than 3. This
# function is copied verbatim into both scripts; tests/test_reap_worktrees.sh pins that.
nested_depth() {
    local d
    # the path is every word but the last (the mode), as hydrate's read_config() reads it,
    # so a directory name with a space counts at its real depth
    d="$(awk '{sub(/#.*/, "")} NF >= 2 {p = $0; sub(/[ \t]+[^ \t]+[ \t]*$/, "", p)
              sub(/^[ \t]+/, "", p); sub(/^\.\//, "", p); sub(/\/+$/, "", p)
              n = split(p, a, "/"); if (n > m) m = n}
              END {print (m > 3 ? m : 3)}' "$1" 2>/dev/null)"
    echo "${d:-3}"
}
NESTED_DEPTH="$(nested_depth "$CLONE_ROOT/docs/nested-repos.txt")"

# $2 = strict: no exemption but __pycache__ and symlinks (a submodule, header: SUBMODULES).
ignored_blockers() {
    local wt="$1" strict="${2:-}" entry p rel depth out
    # A file, not $(...): command substitution drops the NULs -z separates on.
    out="$(mktemp)" || return 1
    if ! within git -C "$wt" status --porcelain -z --ignored --untracked-files=all >"$out" 2>/dev/null; then
        rm -f "$out"; return 1
    fi
    while IFS= read -r -d '' entry; do
        [[ "$entry" == '!! '* ]] || continue
        p="${entry#!! }"
        rel="${p%/}"
        case "/$rel/" in */__pycache__/*) continue ;; esac
        [[ -L "$wt/$rel" ]] && continue
        if [[ -z "$strict" && "$rel" == .claude/settings.local.json && -x "$HYDRATE" ]] \
            && within "$HYDRATE" --settings-disposable "$wt" >/dev/null 2>&1; then
            continue
        fi
        if [[ -z "$strict" && "$p" == */ && -f "$wt/$rel/.git" && -x "$HYDRATE" ]]; then
            depth="${rel//[!\/]/}"
            case "/$rel/" in */node_modules/*) ;; *)
                [[ ${#depth} -le $(( NESTED_DEPTH - 1 )) ]] && continue ;;
            esac
        fi
        # One line per path in the report, even for a name holding a newline.
        printf '%s\n' "${p//$'\n'/\\n}"
    done < "$out"
    rm -f "$out"
    return 0
}

# Print what removing worktree $1 would destroy inside its checked-out submodules
# (header: SUBMODULES), one `<path>: <why>` per line; nothing means none. Exit
# non-zero when the submodules cannot be listed, which the caller treats as not clean.
submodule_blockers() {
    local wt="$1" subs s b
    subs="$(within git -C "$wt" submodule foreach --quiet --recursive 'printf "%s\n" "$displaypath"' 2>/dev/null)" || return 1
    while IFS= read -r s; do
        [[ -z "$s" ]] && continue
        if ! b="$(within git -C "$wt/$s" status --porcelain --untracked-files=all 2>/dev/null)"; then
            printf '%s: git status failed\n' "$s"
        elif [[ -n "$b" ]]; then
            printf '%s: modified or untracked files\n' "$s"
        fi
        if ! b="$(ignored_blockers "$wt/$s" strict)"; then
            printf '%s: git status --ignored failed\n' "$s"
        elif [[ -n "$b" ]]; then
            printf '%s: ignored files (%s)\n' "$s" "$(head -1 <<< "$b")"
        fi
        if ! b="$(git -C "$wt/$s" rev-list -n 1 --all --not --remotes 2>/dev/null)"; then
            printf '%s: git rev-list failed\n' "$s"
        elif [[ -n "$b" ]]; then
            printf '%s: commits on no remote (%s)\n' "$s" "${b:0:7}"
        fi
    done <<< "$subs"
    return 0
}

# landed_of <branch>: sets LANDED to yes | since | empty | no — the scoped landed test (header: THE
# LANDED TEST IS SCOPED), shared by the worktree loop and the orphan-branch pass so there is
# ONE implementation of it and its traps (comments in the worktree loop below). It sets a
# variable, and is never called in $(...): a process started there would not outlive the call.
landed_of() {
    local branch="$1" base files
    LANDED=no
    base="$(git merge-base "$BASE" "$branch" 2>/dev/null)"
    [[ -z "$base" ]] && return
    files=()
    mapfile -d '' -t files < <(git diff --name-only -z "$base" "$branch" 2>/dev/null)
    if [[ ${#files[@]} -eq 0 ]]; then
        LANDED=empty
    elif git --literal-pathspecs diff --quiet "$BASE" "$branch" -- "${files[@]}" 2>/dev/null; then
        LANDED=yes
    else
        since_edited "$branch"
        [[ "$SINCE" == yes ]] && LANDED=since
    fi
}

# since_edited <rev>: sets SINCE to yes | reverted | no — TD-059's second question, answered by
# check_cadence.py's landed_since_edited() (header: THE LANDED TEST IS SCOPED). Any
# failure to answer is "no": the direction that keeps the worktree.
#
# One python process answers for the whole run (TD-362), started at the first question, so a run
# that never asks needs no python3: a revision a line in, an answer a line out. An error on
# one revision answers "no" for that one. A process that died is started again at the next question.
ASK_PY='
import sys
sys.path.insert(0, sys.argv[1])
from check_cadence import MainLine, landed_since_edited
main = MainLine(sys.argv[2])
for line in sys.stdin:
    try:
        answer = landed_since_edited(sys.argv[2], line.rstrip("\n"), main=main) or "no"
    except Exception:
        answer = "no"
    print(answer, flush=True)
'
ASK_PID=""
since_edited() {
    local r="" wait=()
    SINCE=no
    [[ -f "$CADENCE_PY" ]] || return
    if [[ -z "$ASK_PID" ]]; then
        # bash unsets ASKED by itself when the process ends (at once, if python3 cannot start): copied here
        coproc ASKED { exec python3 -c "$ASK_PY" "$(dirname "$CADENCE_PY")" "$CLONE_ROOT" 2>/dev/null; }
        ASK_PID=$!
        { exec {ASK_IN}>&"${ASKED[1]-}" {ASK_OUT}<&"${ASKED[0]-}"; } 2>/dev/null || { ASK_PID=""; return; }
    fi
    if [[ $LIMIT -gt 0 ]]; then
        time_up && return
        wait=(-t $(( STOP_AT - SECONDS )))
    fi
    # in a subshell: a write to a process that has died raises SIGPIPE, which would end this script
    ( printf '%s\n' "$1" >&"$ASK_IN" ) 2>/dev/null
    if ! read -r ${wait[@]+"${wait[@]}"} r <&"$ASK_OUT"; then
        time_up || stop_asking
    fi
    case "$r" in yes|reverted) SINCE="$r" ;; esac
}
stop_asking() {
    [[ -n "$ASK_PID" ]] || return 0
    exec {ASK_IN}>&- {ASK_OUT}<&-
    kill "$ASK_PID" 2>/dev/null
    wait "$ASK_PID" 2>/dev/null
    ASK_PID=""
}

reapable=()
reapable_branch=()
reapable_at=()
reapable_subs=()
report=""
unseen=0          # worktrees not looked at, or not to the end, when the time ran out

ROOT_REAL="$(realpath "$CLONE_ROOT")"
USE_DIR=()        # the directory a process works in, resolved, with a slash at its end
USE_NAME=()       # and what the report calls that process
while IFS=$'\t' read -r pid name dir; do
    [[ -n "$dir" ]] && { USE_DIR+=("$dir"); USE_NAME+=("$name (pid $pid)"); }
done <<< "$IN_USE"
# The look always sees the python that took it: no process at all means its answer was lost on the way here.
if [[ ${#USE_DIR[@]} -eq 0 && "$IN_USE" != __UNKNOWN__* ]]; then
    IN_USE="__UNKNOWN__"; REAP=0
    echo "warn: the list of running processes came back empty, so whether a worktree is in use is unknown — not reaping anything" >&2
fi

# at_of <worktree>: the commit and the branch it is on, one word each.
at_of() { git -C "$1" rev-parse HEAD --abbrev-ref HEAD 2>/dev/null | tr '\n' ' '; }

# judge <n>: every check but landed on the n-th worktree, and its row and verdict.
wt_path=(); wt_real=(); wt_branch=(); wt_landed=(); wt_at=(); rows=()
judge() {
    local i="$1" n b row="" in_use="" reason="" blockers subblockers clean idle unlocked nested nested_pid verdict dirt ask
    path="${wt_path[$i]}"; path_real="${wt_real[$i]}"; branch="${wt_branch[$i]}"; landed="${wt_landed[$i]}"

    # clean: untracked scratch counts, because reaping it destroys it.
    # A `git status` that FAILS (directory moved or deleted out from under the
    # worktree registration) produces empty output too, which would read as
    # clean. Distinguish on exit status and report it as its own state — inert
    # today because `landed` gates first, but a check that cannot fail loudly
    # is one refactor away from being trusted.
    blockers=""
    subblockers=""
    # the nested check (below) runs beside `git status`: the two are most of a worktree's time
    nested_pid=""
    if [[ -x "$HYDRATE" ]]; then
        # a nested sibling's forge is asked (TD-424) only where the answer can decide the verdict
        ask=(); [[ "$landed" == "yes" || "$landed" == "since" ]] || ask=(--no-forge)
        within "$HYDRATE" --check --quiet ${ask[@]+"${ask[@]}"} "$path" >/dev/null 2>&1 </dev/null &
        nested_pid=$!
    fi
    if git -C "$path" rev-parse --git-dir >/dev/null 2>&1; then
        dirt="$(within git -C "$path" status --porcelain --untracked-files=all 2>/dev/null)"
        [[ $? -eq 124 && $LIMIT -gt 0 ]] && CUT=1   # cut short: no output, and not clean for that
        if [[ -z "$dirt" ]]; then
            clean="yes"
        else
            clean="no"
        fi
        # Ignored scratch (header: IGNORED FILES), only where it can decide the
        # verdict. A failing scan reads as not clean, never as nothing found.
        if [[ "$clean" == "yes" && ( "$landed" == "yes" || "$landed" == "since" ) ]]; then
            if ! blockers="$(ignored_blockers "$path")"; then
                clean="no"; blockers="(git status --ignored failed)"
            elif [[ -n "$blockers" ]]; then
                clean="no"
            fi
        fi
        # Checked-out submodules (header: SUBMODULES), for any landed tree: the
        # parent's ` M sub` alone already reads clean=no, and the report should
        # say which submodule.
        if [[ "$landed" == "yes" || "$landed" == "since" ]]; then
            if ! subblockers="$(submodule_blockers "$path")"; then
                clean="no"; subblockers="(git submodule foreach failed)"
            elif [[ -n "$subblockers" ]]; then
                clean="no"
            fi
        fi
    else
        clean="gone"
    fi

    # When the processes could not be read, idleness is UNKNOWN, not yes — a
    # field that reads confident over a dead signal is the same shape as the
    # clean=yes lie the `gone` state exists to prevent. Reaping is already
    # disabled in that state; `?` also fails the reapable gate below.
    if [[ "$IN_USE" == __UNKNOWN__* ]]; then
        idle="?"
    else
        idle="yes"
        for n in "${!USE_DIR[@]}"; do
            case "${USE_DIR[$n]}" in
                "$path_real"/*) idle="no"; in_use+="${in_use:+, }${USE_NAME[$n]}" ;;
            esac
        done
    fi

    unlocked="yes"
    while IFS= read -r n; do
        [[ -n "$n" && "${n#*$'\t'}" == "$path" ]] && { unlocked="no"; reason="${n%%$'\t'*}"; }
    done <<< "$LOCKED"

    # nested: does this worktree contain another repo's worktree holding work
    # that removing it would destroy? See the header — neither `clean` nor `git
    # worktree remove` can see one. `--check` mutates nothing and exits non-zero
    # when anything nested is unsaved, so an absent or failing script reads as
    # "no" and keeps the worktree, never as "yes".
    if [[ -z "$nested_pid" ]]; then
        nested="n/a"
    elif wait "$nested_pid"; then
        nested="ok"
    else
        nested="no"
    fi

    # Out of time while this one was judged: some of the answers above may be a step cut short.
    time_up && { unseen=$((unseen+1)); return; }
    # A commit or a checkout made in it while it was judged: the landed answer is of another commit.
    [[ "$(at_of "$path")" == "${wt_at[$i]}" ]] || landed="no"

    if [[ ( "$landed" == "yes" || "$landed" == "since" ) && "$clean" == "yes" && "$idle" == "yes" && "$unlocked" == "yes" \
          && ( "$nested" == "ok" || "$nested" == "n/a" ) ]]; then
        verdict="REAPABLE"
        # Two parallel arrays rather than "$path|$branch" packing: a literal `|`
        # in a manually-created worktree path or branch name would mis-split on
        # ${entry##*|}, and this is the destructive path. open_worktree.sh's
        # topic validation prevents it for anything this tooling creates, but
        # the reaper also runs against worktrees it did not create.
        reapable+=("$path")
        reapable_branch+=("$branch")
        reapable_at+=("${wt_at[$i]}")
        reapable_subs+=("$(git -C "$path" submodule foreach --quiet --recursive pwd 2>/dev/null | head -1)")
    else
        verdict="keep"
    fi

    row+=$(printf '  %-34s %-22s landed=%-3s clean=%-3s idle=%-3s unlocked=%-3s nested=%-3s  %s\n' \
        "$(basename "$path")" "$branch" "$landed" "$clean" "$idle" "$unlocked" "$nested" "$verdict")
    row+=$'\n'
    if [[ -n "$blockers" ]]; then
        n=0
        while IFS= read -r b; do
            n=$((n+1))
            [[ $n -le 5 ]] && row+="      ignored, would be destroyed: $b"$'\n'
        done <<< "$blockers"
        [[ $n -gt 5 ]] && row+="      … and $((n-5)) more (git -C $path status --ignored)"$'\n'
    fi
    if [[ -n "$subblockers" ]]; then
        while IFS= read -r b; do
            row+="      submodule, would be destroyed: $b"$'\n'
        done <<< "$subblockers"
    fi
    if [[ -n "$in_use" && "$clean" == "yes" && ( "$landed" == "yes" || "$landed" == "since" ) ]]; then
        row+="      in use by: $in_use"$'\n'
    fi
    if [[ "$unlocked" == "no" ]]; then
        row+="      locked: ${reason:-no reason given}"$'\n'
    fi
    rows[i]="$row"
}

# A worktree whose work has landed is judged at once and the others after all of those, since no
# other can be removed: a run that is cut short has then lost the rows that matter least (TD-362).
# The report keeps `git worktree list`'s order.
rest=()
while read -r path; do
    [[ -z "$path" ]] && continue
    path_real="$(realpath "$path" 2>/dev/null)"
    [[ "$path_real" == "$ROOT_REAL" ]] && continue
    time_up && { unseen=$((unseen+1)); continue; }

    at="$(at_of "$path")"   # before the landed question, so that a commit made after it shows
    branch="$(git -C "$path" rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?')"

    # landed: compare only the files this branch touched (see header).
    #
    # A branch that touches NOTHING is reported "empty", never "landed" — and
    # that distinction is load-bearing. A worktree created moments ago has no
    # commits yet, so its diff from the merge-base is empty; calling that
    # "landed" would mark every freshly-opened topic reapable before its
    # session has written a line. (Caught exactly that way, against a live
    # worktree, which is why this is spelled out rather than terse.) Empty
    # means nothing to prove landed, so it is kept.
    #
    # The file list is NUL-separated into an array and passed quoted. An earlier
    # version interpolated it unquoted, which bash word-split on spaces: the
    # fragments reached `git diff` as pathspecs matching nothing, and
    # `--quiet` with a pathspec that matches nothing exits 0 — silently, no
    # error — so the branch was reported LANDED without its content ever being
    # compared. Reproduced end to end: a branch whose only work was in a file
    # absent from origin/main was reaped and its commit left unreachable. Found
    # by adversarial review, in a repo that already tracked a dozen filenames
    # containing spaces — a live landmine, not a theoretical one. Any repo with
    # spaces anywhere in a tracked path has it. `--literal-pathspecs` shuts the
    # same hole for a name git reads as a pattern: `:foo` means `foo` (TD-559).
    landed="no"
    if [[ "$branch" != "HEAD" && "$branch" != "?" ]]; then
        landed_of "$branch"; landed="$LANDED"
    fi
    time_up && { unseen=$((unseen+1)); continue; }
    i=${#wt_path[@]}
    wt_path+=("$path"); wt_real+=("$path_real"); wt_branch+=("$branch"); wt_landed+=("$landed"); wt_at+=("$at")
    if [[ "$landed" == "yes" || "$landed" == "since" ]]; then judge "$i"; else rest+=("$i"); fi
done < <(git worktree list --porcelain | awk '/^worktree /{print substr($0,10)}')

for i in ${rest[@]+"${rest[@]}"}; do
    time_up && { unseen=$((unseen+1)); continue; }
    judge "$i"
done
for i in "${!rows[@]}"; do report+="${rows[$i]}"; done

# --- ORPHAN BRANCHES (TD-032) -------------------------------------------------
# A branch left behind when its worktree moved on (a worker's `checkout -b` per PR,
# then `checkout --detach` at its next run) has no worktree, so the loop above never
# sees it. Branch refs are ONE namespace across every worktree and workers reuse
# names, so the gate is never "its remote head is gone": a reused name can carry new
# unpushed commits by now. A branch is deletable only when ALL hold:
#   - not the default branch, and not `main` (with the anchor parked elsewhere, the
#     default has no worktree and reads as contained — it must never be a candidate);
#   - not checked out in ANY worktree, and not the branch a rebase or a bisect in any
#     worktree started from (both detach HEAD, so `worktree list` stops naming it; the
#     name is in rebase-merge/ or rebase-apply/head-name, or BISECT_START);
#   - contained: every commit already on origin/<default> (`rev-list BASE..b` is 0) —
#     stricter than the worktree loop's `empty` (no net file change), because commits
#     that net to nothing are still history someone made — OR landed=yes or since by the same
#     scoped predicate the worktree loop uses (landed_of).
# `--reap` deletes with `git update-ref -d <ref> <sha seen here>`: a compare-and-delete,
# so a branch that gained a commit between this report and the delete survives.
DEFAULT_BRANCH="${BASE#origin/}"
held="$(git worktree list --porcelain | awk '/^branch refs\/heads\//{print substr($0,19)}')"
while read -r wt; do
    [[ -z "$wt" ]] && continue
    gd="$(git -C "$wt" rev-parse --absolute-git-dir 2>/dev/null)" || continue
    for f in "$gd/rebase-merge/head-name" "$gd/rebase-apply/head-name" "$gd/BISECT_START"; do
        [[ -r "$f" ]] && held+=$'\n'"$(sed 's#^refs/heads/##' "$f")"
    done
done < <(git worktree list --porcelain | awk '/^worktree /{print substr($0,10)}')

orphans=()
orphan_sha=()
orphan_report=""
unseen_branches=0
while IFS=' ' read -r ob osha; do
    [[ -z "$ob" ]] && continue
    [[ "$ob" == "$DEFAULT_BRANCH" || "$ob" == "main" ]] && continue
    grep -qxF -- "$ob" <<< "$held" && continue
    time_up && { unseen_branches=$((unseen_branches+1)); continue; }
    if [[ "$(git rev-list --count "$BASE..$osha" 2>/dev/null)" == "0" ]]; then
        state="contained"
    else
        landed_of "$osha"; state="$LANDED"
        [[ "$state" == "empty" ]] && state="net-empty"   # commits, no net change: kept
    fi
    time_up && { unseen_branches=$((unseen_branches+1)); continue; }
    if [[ "$state" == "contained" || "$state" == "yes" || "$state" == "since" ]]; then
        verdict="DELETABLE"; orphans+=("$ob"); orphan_sha+=("$osha")
    else
        verdict="keep"
    fi
    orphan_report+=$(printf '  %-58s landed=%-9s %s' "$ob" "$state" "$verdict")
    orphan_report+=$'\n'
done < <(git for-each-ref --format='%(refname:short) %(objectname)' refs/heads/)

stop_asking

# a pinned repo has no scripts/ copy: name the launcher's word (TD-164). Parity: cadence_config.py
# script_command(); git-hooks/post-merge names this command too, when it has to stop this script.
if [[ "${CADENCE_REPO_ROOT:-}" =~ [^[:space:]] ]]; then self="agent-cadence run reap_worktrees.sh"; else self="scripts/reap_worktrees.sh"; fi

# What a cut run says last, --quiet or not: silence would read as "nothing to remove".
cut_line=""
if [[ $((unseen + unseen_branches)) -gt 0 ]]; then
    cut_line="stopped after $SECONDS s, before its limit of $LIMIT s: $unseen worktree(s) and $unseen_branches branch(es) not looked at."
    if [[ $REAP -eq 0 ]]; then
        cut_line+=" This is a report, and nothing was removed. For the whole of it, run: $self"
    else
        cut_line+=" Those are left alone. For all of them, run: $self --reap"
    fi
fi

if [[ -z "$report" && -z "$orphan_report" && -z "$cut_line" ]]; then
    [[ $QUIET -eq 0 ]] && echo "no worktrees besides the main checkout, and no branches without one"
    exit 0
fi

if [[ ${#reapable[@]} -eq 0 && ${#orphans[@]} -eq 0 && $QUIET -eq 1 && -z "$cut_line" ]]; then
    exit 0   # hook mode: silent unless there is something to do
fi

[[ -n "$report" ]] && { echo "worktrees:"; printf '%s' "$report"; }
[[ -n "$orphan_report" ]] && { echo "branches without a worktree:"; printf '%s' "$orphan_report"; }
[[ -n "$cut_line" ]] && { echo; echo "$cut_line"; }

if [[ ${#reapable[@]} -eq 0 && ${#orphans[@]} -eq 0 ]]; then
    exit 0
fi

if [[ $REAP -eq 0 ]]; then
    echo
    echo "${#reapable[@]} reapable worktree(s), ${#orphans[@]} deletable branch(es) — run $self --reap to remove"
    exit 0
fi

# Nothing below is cut: the checks at the destructive step run whole, whatever the limit.
LIMIT=0

for i in "${!orphans[@]}"; do
    ob="${orphans[$i]}"
    # Re-check at the destructive step: a worktree may have checked it out since.
    if git worktree list --porcelain | grep -qxF "branch refs/heads/$ob"; then
        echo "branch $ob is checked out now — left alone" >&2
        continue
    fi
    if git update-ref -d "refs/heads/$ob" "${orphan_sha[$i]}" 2>/dev/null; then
        echo "deleted branch $ob (was ${orphan_sha[$i]:0:7})"
    else
        echo "branch $ob moved since the report — left alone" >&2
    fi
done

for i in "${!reapable[@]}"; do
    path="${reapable[$i]}"
    branch="${reapable_branch[$i]}"
    echo
    # Take the nested siblings out FIRST, through their own repos. The verdict
    # above already said they hold nothing unsaved, but it said so at report
    # time and this is the destructive step, so the exit status is re-checked
    # rather than trusted: between the two, a session could have written a file.
    # A refusal here skips the parent entirely — leaving a worktree behind costs
    # disk, and removing it over a live nested sibling costs that sibling's work
    # (see the header's `nested` note).
    if [[ -x "$HYDRATE" ]] && ! "$HYDRATE" --dehydrate "$path"; then
        echo "could not dehydrate $path — left alone" >&2
        continue
    fi
    # A checked-out submodule makes git refuse without --force, and --force skips
    # git's own dirty check, so the clean checks run again here first (header:
    # SUBMODULES). An empty field means none was checked out at report time.
    force=()
    if [[ -n "${reapable_subs[$i]}" ]]; then
        if [[ -n "$(git -C "$path" status --porcelain --untracked-files=all 2>&1)" ]] \
            || ! b="$(ignored_blockers "$path")" || [[ -n "$b" ]] \
            || ! b="$(submodule_blockers "$path")" || [[ -n "$b" ]]; then
            echo "$path changed since the report — left alone" >&2
            continue
        fi
        force=(--force)
    fi
    if [[ "$(at_of "$path")" != "${reapable_at[$i]}" ]]; then   # a commit made since is not landed
        echo "$path changed since the report — left alone" >&2
        continue
    fi
    if git worktree remove ${force[@]+"${force[@]}"} "$path" 2>&1; then
        echo "removed worktree $path"
        # The per-topic workspace file (generate_workspace.sh --topic) lives at
        # the clone root, not inside the worktree, so removing the tree does not
        # take it with it. Left behind it is a workspace whose every root is a
        # dead path -- and it is gitignored, so nothing else would ever report
        # it. Both spellings, because a topic named after the repo gets the
        # disambiguated one. That suffix uses `+`, which is outside the topic
        # charset, so neither name can belong to a DIFFERENT live topic -- a
        # `.topic` suffix could, making this rm delete another topic's file.
        rm -f "$CLONE_ROOT/$(basename "$path").code-workspace" \
              "$CLONE_ROOT/$(basename "$path")+topic.code-workspace"
        # Squash merges never register as merged, so -d would refuse; the landed
        # check above is what makes -D safe here.
        if [[ "$branch" != "HEAD" && "$branch" != "?" ]]; then
            git branch -D "$branch" >/dev/null 2>&1 && echo "deleted branch $branch"
        fi
    else
        echo "could not remove $path — left alone" >&2
    fi
done

GENWS="$(sibling generate_workspace.sh)"
[[ -x "$GENWS" ]] && "$GENWS" >/dev/null
exit 0
