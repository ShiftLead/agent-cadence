#!/usr/bin/env bash
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/adopt_repo_settings.sh
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
# Check (default) or apply the GitHub or GitLab repo settings the cadence assumes (TD-034, TD-104),
# the forge's own scanning (TD-372), and whether the forge itself holds the merge gate (TD-427).
#
#   adopt_repo_settings.sh [--check|--apply [--yes]] [--no-auto-delete] [--no-scanning] [--no-required-precheck]
#                          [owner/repo | host/group/repo]
#
# The cadence mandates squash merges (cadence.md §4) and recommends GitHub's
# "Automatically delete head branches" (§4.7); on GitLab
# the same is merge_method ff + squash_option always, the delete-source-branch
# default, a squash_commit_template that keeps the trailers (§4.2) and automatic_rebase_enabled
# (*Enable automatic rebase prior to merge*), without which ff refuses a branch that is behind
# the default one (TD-469). They live
# only in prose, and prose is not re-read: measured 2026-08-27, auto-delete was
# off in 2 of 4 repos on one machine's roster, and one repo still allowed
# merge-commit and rebase merges — 83 merged heads accumulated on a remote
# before anyone noticed. This script makes the claim checkable.
#
# automatic_rebase_enabled reads not-checked where GitLab does not show it (before 19.4, or to this token): look in
# Settings, Merge requests. The other settings are judged and written all the same. --apply turns it on once
# merge_method is ff, and says that it was not tried where that write was refused.
#
# A second table, *scanning*, is what the forge itself looks for (TD-327's design, section 1). On
# GitHub: secret scanning and push protection on a public repo (free there; on any other repo they
# are paid, so they read n/a and are never set), and the alerts for vulnerable dependencies on every
# repo. On GitLab: secret push protection, which needs Ultimate; below it, or until it is on, a
# `secret_detection` job in the pipeline; and with Ultimate a dependency scanning job. A missing job
# is a line in the repo's own file: it is drift, with its cure printed, and --apply never writes it.
# On any other host nothing is read, and one line says what that host offers. Dependabot's own pull
# requests are left alone: they would come with no ledger entry and no review.
#
# A last row, *required_precheck*, says whether the forge refuses to merge a pull request whose head has no
# passing `cadence/precheck` (cadence.md §4.12), with nobody let past. It is read only where the checkout's
# docs/cadence.toml sets `precheck`: n/a where it sets none, and on a private GitHub repo whose plan has no
# rulesets; not-checked for a repo given by name, whose settings file is not here. On GitHub any active rule on
# the default branch may hold it, a ruleset's or branch protection's; drift names who may bypass it. --apply adds
# a ruleset of its own, leaves the others as they are, and first says what the new rule will refuse. On
# GitLab the setting is *Pipelines must succeed*, with a skipped pipeline no success. It names no status, so it is
# judged and written only for a project with no pipeline of its own; any other reads not-checked.
# It stops a mistake, not a person who means to get past it: whoever can push can write a status.
#
#   --check   (default) print each setting, current vs cadence; exit 1 on drift,
#             0 when clean, 2 when the forge cannot answer (not authenticated, offline,
#             not a GitHub repo or GitLab project) or one setting cannot be read. Mutates nothing.
#             n/a and not-checked are no drift; the last line names what was not checked.
#   --apply   write the drifted settings: the merge settings, then GitLab's automatic rebase, then the secret settings, then the
#             alerts, then the required precheck, each tried whatever became of the one before (a refusal is printed in the
#             forge's words, exit 2). Nothing is written while any setting cannot be read. Then re-read and
#             confirm (a few reads, since GitHub's read can lag the write, TD-107). Idempotent:
#             a clean repo is left untouched (no API write at all). Before the write it
#             asks, naming the repo, when stdin is a terminal; with no terminal it refuses
#             (exit 2, naming --yes) — the repo came from `origin`'s URL, and a write to
#             another repo's settings is not something to do on a guess (TD-058).
#   --yes     apply without asking: the flag unattended callers pass.
#
#   Either mode also names the workflows in this checkout's .github/workflows that run on
#   every PR (TD-117, cadence.md §4.12) — information, never part of the exit code.
#
#   --no-auto-delete   leave "Automatically delete head branches" out of both the check
#             and the apply (a repo that stacks PRs, below).
#   --no-scanning   leave the scanning table out of both (a repo that keeps one of them off on purpose).
#   --no-required-precheck   leave that last row out of both (a repo that does not want the forge to hold its gate).
#
# The repo defaults to the current checkout's `origin` remote, parsed from its URL — never
# `gh repo view`, which prefers an `upstream` remote and honours `gh repo set-default`, so
# in a fork clone it named the PARENT, and --apply would have patched a repo that is not
# this one (TD-058). A setting the forge reads back as null (a non-admin cannot see it) is
# "cannot verify", exit 2 — never drift.
#
# WHY THIS IS NOT AN ADOPT STEP
# An install tool mutating a remote's settings is the wrong shape, and auto-delete
# is a per-repo decision: it also deletes the branch a *stacked* PR is based
# on, and GitHub then retargets the stacked PR onto the default branch (§4).
# A repo that stacks PRs may want auto-delete off — run --check, read, decide.
set -u

MODE=check
REPO=""
FROM_ORIGIN=0
NO_AUTO_DELETE=0
NO_SCANNING=0
NO_GATE=0
YES=0
for a in "$@"; do
    case "$a" in
        --check) MODE=check ;;
        --apply) MODE=apply ;;
        --no-auto-delete) NO_AUTO_DELETE=1 ;;
        --no-scanning) NO_SCANNING=1 ;;
        --no-required-precheck) NO_GATE=1 ;;
        --yes|-y) YES=1 ;;
        -h|--help) awk 'NR>3 && /^[^#]/ {exit} NR>3 {sub(/^# ?/, ""); print}' "$0"; exit 0 ;;
        -*) echo "unknown option: $a" >&2; exit 2 ;;
        *) REPO="$a" ;;
    esac
done

# Every forge call goes through forge.py beside this script (TD-103).
FORGE="$(dirname "$0")/forge.py"
elsewhere() {  # on a host no backend reads: a line for each of the two on where to look there (forge.py's table)
    [ "$NO_SCANNING" = 1 ] || python3 -B "$FORGE" scanning "$@" 2>/dev/null | grep '^scanning: not checked on ' >&2
    [ "$NO_GATE" = 1 ] || python3 -B "$FORGE" required-precheck "$@" 2>/dev/null | grep '^required_precheck: not checked on ' >&2
}
if [ -z "$REPO" ]; then
    REPO="$(python3 -B "$FORGE" origin-slug 2>/dev/null)"; rc=$?
    if [ "$rc" = 3 ]; then   # the forge setting's value is why, whatever origin is (TD-430)
        echo "cannot verify: $(python3 -B "$FORGE" origin-slug 2>&1 >/dev/null)" >&2
        elsewhere; exit 2
    fi
    if [ "$rc" != 0 ] || [ -z "$REPO" ]; then
        url="$(git remote get-url origin 2>/dev/null)" || url=""
        # never echo a credential an https origin may carry (user:token@)
        shown="$(printf '%s' "${url%/}" | sed -E 's#//[^@/]+@#//#')"
        echo "cannot verify: no owner/repo given and this checkout's origin is not a GitHub repo or a GitLab project (${shown:-no origin})" >&2
        elsewhere; exit 2
    fi
    echo "(repo from this checkout's origin: $REPO)"
    FROM_ORIGIN=1
fi
if ! why="$(python3 -B "$FORGE" has-cli "$REPO" 2>&1)"; then
    echo "cannot verify: ${why:-forge.py failed}" >&2; elsewhere "$REPO"; exit 2
fi

# setting=cadence value, in the order the report prints them — the forge's own list (forge.py's
# settings_wanted: GitHub's four, GitLab's merge method, squash, delete-source and template)
args=(); [ "$NO_AUTO_DELETE" = 1 ] && args=(--no-auto-delete)
mapfile -t WANT < <(python3 -B "$FORGE" wanted "$REPO" "${args[@]}")
[ "${#WANT[@]}" -gt 0 ] || { echo "cannot verify: forge.py named no settings for $REPO" >&2; exit 2; }

read_settings() {  # -> one "name=value" line per setting, or non-zero
    python3 -B "$FORGE" repo-settings "$REPO" 2>/dev/null
}

compare() {  # prints the table from $1 (the read_settings output); sets DRIFT (names) and PAIRS (name=value)
    DRIFT=(); PAIRS=()
    for w in "${WANT[@]}"; do
        name="${w%%=*}"; want="${w#*=}"
        have="$(printf '%s\n' "$1" | sed -n "s/^$name=//p")"
        if [ "$have" = "$want" ]; then mark="ok"
        else mark="DRIFT"; DRIFT+=("$name"); PAIRS+=("$name=$want"); fi
        printf '  %-6s %-32s %-6s (cadence: %s)\n' "$mark" "$name" "${have:-?}" "$want"
    done
}

nulls() {  # -> the settings $1 (the read_settings output) gives as null, space-separated
    printf '%s\n' "$1" | sed -n 's/=null$//p' | tr '\n' ' '
}

# The rows forge.py judges itself: GitLab's automatic rebase, the scanning table and the required precheck. This prints their states and
# counts them: ROW_WRITE (drift --apply can turn on), ROW_LEFT (drift the repo's own file cures), ROW_UNREAD
# (unreadable) and ROW_SKIP (not checked). A reader that fails or prints nothing is unreadable.
GATE=required_precheck
REBASE=automatic_rebase_enabled
read_rows() {  # sets REBASE_ROW (empty on GitHub, which has no such setting), SCAN_ROWS, GATE_ROW and the four lists
    local name state read_ cure here=()
    SCAN_ROWS=""; GATE_ROW=""; ROW_WRITE=(); ROW_LEFT=(); ROW_UNREAD=(); ROW_SKIP=()
    REBASE_ROW="$(python3 -B "$FORGE" auto-rebase "$REPO")" || REBASE_ROW="$REBASE"$'\tunreadable\tforge.py could not read it'
    if [ "$NO_SCANNING" = 0 ] && { ! SCAN_ROWS="$(python3 -B "$FORGE" scanning "$REPO")" || [ -z "$SCAN_ROWS" ]; }; then
        SCAN_ROWS=$'scanning\tunreadable\tforge.py could not read it'
    fi
    [ "$FROM_ORIGIN" = 1 ] || here=("$REPO")   # by name: its settings file is not the one here
    if [ "$NO_GATE" = 0 ] && { ! GATE_ROW="$(python3 -B "$FORGE" required-precheck "${here[@]}")" || [ -z "$GATE_ROW" ]; }; then
        GATE_ROW="$GATE"$'\tunreadable\tforge.py could not read it'
    fi
    while IFS=$'\t' read -r name state read_ cure; do
        case "$name:$state" in
            :|*:ok|*:n/a) ;;
            *:drift) if [ -n "$cure" ]; then ROW_LEFT+=("$name"); else ROW_WRITE+=("$name"); fi ;;
            *:not-checked) ROW_SKIP+=("$name") ;;
            *) ROW_UNREAD+=("$name") ;;
        esac
    done <<< "$REBASE_ROW"$'\n'"$SCAN_ROWS"$'\n'"$GATE_ROW"
}
print_rows() {  # $1: the rows of one table, or nothing where its flag leaves it out
    [ -n "$1" ] || return 0
    local name state read_ cure
    while IFS=$'\t' read -r name state read_ cure; do
        [ "$state" = drift ] && state=DRIFT
        printf '  %-11s %-32s %s\n' "$state" "$name" "$read_"
        [ -n "$cure" ] && printf '%s\n' "${cure//\\n/$'\n'}" | sed 's/^/      /'
    done <<< "$1"
    return 0
}

current="$(read_settings)"
if [ -z "$current" ]; then
    echo "cannot verify: reading $REPO's settings failed (not authenticated, offline, or no such repo)" >&2; exit 2
fi
unreadable="$(nulls "$current")"
if [ -n "$unreadable" ]; then
    echo "cannot verify: the forge read ${unreadable% } as null on $REPO — a non-admin cannot see these; ask an admin to run this" >&2; exit 2
fi
echo "$REPO — merge settings vs cadence.md §4.7:"
compare "$current"
read_rows
print_rows "$REBASE_ROW"
[ "$NO_SCANNING" = 1 ] || echo "$REPO — scanning vs cadence.md §4.7:"
print_rows "$SCAN_ROWS"
[ "$NO_GATE" = 1 ] || echo "$REPO — the forge holding the merge gate vs cadence.md §4.7:"
print_rows "$GATE_ROW"

# TD-117: the workflows that run on every PR, read from this checkout's .github/workflows —
# each run costs CI minutes, and what a session can run belongs in the repo's precheck
# (cadence.md §4.12), leaving CI what a session cannot easily run (several platforms or
# versions, a clean runner). Information only: it never changes the exit code. Named only
# for the repo this checkout is (a repo given by name may be another one).
pr_workflows() {  # -> one line per workflow file whose `on:` names pull_request(_target)
    local top
    top="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
    [ -d "$top/.github/workflows" ] || return 0
    python3 - "$top/.github/workflows" <<'PY'
import os, re, sys
d = sys.argv[1]
TRIG = re.compile(r"\bpull_request(_target)?\b")
for f in sorted(os.listdir(d)):
    if not f.endswith((".yml", ".yaml")):
        continue
    try:
        lines = open(os.path.join(d, f), encoding="utf-8", errors="replace").read().splitlines()
    except OSError:
        continue
    hit = False
    for i, ln in enumerate(lines):
        m = re.match(r"""^(on|"on"|'on')\s*:(.*)$""", ln)
        if not m:
            continue
        rest = m.group(2).split("#")[0]
        if rest.strip():            # on: pull_request / on: [push, pull_request]
            hit = bool(TRIG.search(rest))
        else:                       # the indented block under on:
            for b in lines[i + 1:]:
                if b.strip() and not b[:1].isspace() and not b.lstrip().startswith("#"):
                    break
                if re.match(r"^\s+(-\s*)?pull_request(_target)?\s*(:|$)", b.split("#")[0]):
                    hit = True
                    break
        break
    if hit:
        print(f)
PY
}
if [ "$FROM_ORIGIN" = 1 ]; then
    mapfile -t prw < <(pr_workflows)
    if [ "${#prw[@]}" -gt 0 ]; then
        echo "workflows that run on every PR (each run costs CI minutes; cadence.md §4.12.11): ${prw[*]}"
        if [ -n "$(python3 "$(dirname "$0")/cadence_config.py" get precheck 2>/dev/null)" ]; then
            echo "  precheck is set: keep in CI only what a session cannot easily run (several platforms or versions, a clean runner)"
        else
            echo "  no precheck set: what a session can run (lint, typecheck, tests) can move to precheck in docs/cadence.toml (TD-117)"
        fi
    else
        echo "workflows that run on every PR: none"
    fi
fi

if [ "${#ROW_UNREAD[@]}" -gt 0 ]; then
    echo "cannot verify: ${ROW_UNREAD[*]} on $REPO could not be read (above); nothing was written" >&2; exit 2
fi
skipped=""; [ "${#ROW_SKIP[@]}" -gt 0 ] && skipped="not checked: ${ROW_SKIP[*]}"
by_hand="is a line in the repo's own file (the cure is above), which --apply never writes"
if [ "${#DRIFT[@]}" -eq 0 ] && [ "${#ROW_WRITE[@]}" -eq 0 ]; then
    if [ "${#ROW_LEFT[@]}" -gt 0 ]; then echo "drift: ${ROW_LEFT[*]} $by_hand"; exit 1; fi
    if [ -n "$skipped" ]; then echo "nothing to change; $skipped"; else echo "clean: nothing to change"; fi
    exit 0
fi
if [ "$MODE" = check ]; then
    echo "drift: re-run with --apply to set the cadence values (auto-delete has a stacked-PR caveat, cadence.md §4.7)"
    [ "${#ROW_LEFT[@]}" -gt 0 ] && echo "left: ${ROW_LEFT[*]} $by_hand"
    [ -n "$skipped" ] && echo "$skipped"
    exit 1
fi

scans=(); gate=(); rebase=()   # the three writers' shares of ROW_WRITE
for name in "${ROW_WRITE[@]}"; do
    case "$name" in "$GATE") gate=("$name") ;; "$REBASE") rebase=("$name") ;; *) scans+=("$name") ;; esac
done
if [ "${#gate[@]}" -gt 0 ]; then
    refuses="$(python3 -B "$FORGE" required-precheck --refuses)" && [ -n "$refuses" ] || {
        echo "cannot verify: forge.py did not say what $GATE will refuse; nothing was written" >&2; exit 2; }
    echo "$refuses"
fi
if [ "$YES" = 0 ]; then
    if [ ! -t 0 ]; then
        echo "not applied: --apply writes $REPO's settings and asks first, but there is no terminal to ask — re-run with --yes to apply unattended" >&2
        exit 2
    fi
    printf 'apply these to %s? [y/N] ' "$REPO"
    read -r answer || answer=""
    case "$answer" in
        y|Y|yes|YES) ;;
        *) echo "not applied: nothing changed"; exit 1 ;;
    esac
fi
echo "applying to $REPO: ${PAIRS[*]}${PAIRS[*]:+ }${ROW_WRITE[*]}"
# Each write is tried whatever became of the one before; a refusal is the forge's own words.
applied=(); refused=(); untried=()
if [ "${#PAIRS[@]}" -gt 0 ]; then
    if python3 -B "$FORGE" patch-settings "$REPO" "${PAIRS[@]}" >/dev/null; then applied+=("${DRIFT[@]}"); else refused+=("${DRIFT[@]}"); fi
fi
wrote_rows() {  # RC OUTPUT NAME…: what became of the rows one of forge.py's writers was given
    local rc="$1" wrote="$2" before=$((${#refused[@]} + ${#untried[@]})) state name why; shift 2
    while IFS=$'\t' read -r state name why; do
        case "$state" in
            applied) applied+=("$name") ;;
            refused) refused+=("$name"); echo "$name: $why" >&2 ;;
            skipped) untried+=("$name"); echo "$name: $why" >&2 ;;
        esac
    done <<< "$wrote"
    # a writer that failed and named no refusal did not say what became of these
    [ "$rc" -ne 0 ] && [ "$((${#refused[@]} + ${#untried[@]}))" -eq "$before" ] && refused+=("$@")
    return 0
}
if [ "${#rebase[@]}" -gt 0 ]; then   # after the merge settings: forge.py writes it only where merge_method is ff
    wrote="$(python3 -B "$FORGE" set-auto-rebase "$REPO")"; wrote_rows "$?" "$wrote" "${rebase[@]}"
fi
if [ "${#scans[@]}" -gt 0 ]; then
    wrote="$(python3 -B "$FORGE" set-scanning "$REPO" "${scans[@]}")"; wrote_rows "$?" "$wrote" "${scans[@]}"
fi
if [ "${#gate[@]}" -gt 0 ]; then
    wrote="$(python3 -B "$FORGE" require-precheck)"; wrote_rows "$?" "$wrote" "${gate[@]}"
fi
if [ "${#refused[@]}" -gt 0 ]; then
    not_tried=""; [ "${#untried[@]}" -gt 0 ] && not_tried="; not tried: ${untried[*]}"
    echo "apply failed: $REPO refused ${refused[*]} (need admin on the repo?)$not_tried; applied: ${applied[*]:-nothing}" >&2; exit 2
fi
# GitHub's read can lag its write: on a repo created minutes earlier the re-read right
# after a PATCH that worked still showed the old values (TD-107). So read again, a few
# times, before calling it a failure. ADOPT_READ_TRIES / ADOPT_READ_SLEEP (seconds) move
# the bounds; the tests set the sleep to 0.
tries="${ADOPT_READ_TRIES:-5}"; pause="${ADOPT_READ_SLEEP:-2}"
case "$tries" in ''|*[!0-9]*) tries=5 ;; esac   # a non-number would never end the loop below
n=0
while :; do
    n=$((n + 1))
    after="$(read_settings)"
    compare "$after" >/dev/null
    read_rows
    blind="$(nulls "$after")${ROW_UNREAD[*]}"
    [ -n "$after" ] || blind="the merge settings"
    [ -z "$blind" ] && [ "${#DRIFT[@]}" -eq 0 ] && [ "${#ROW_WRITE[@]}" -eq 0 ] && break
    [ "$n" -ge "$tries" ] && break
    sleep "$pause"
done
echo "after:"
compare "$after"
print_rows "$REBASE_ROW"; print_rows "$SCAN_ROWS"; print_rows "$GATE_ROW"
if [ -n "$blind" ]; then
    echo "cannot verify: written, but $blind could not be read back ($n reads, ${pause}s apart)" >&2; exit 2
fi
if [ "${#DRIFT[@]}" -gt 0 ] || [ "${#ROW_WRITE[@]}" -gt 0 ]; then
    echo "apply did not stick: settings still drift after the write ($n reads, ${pause}s apart)" >&2; exit 1
fi
skipped=""; [ "${#ROW_SKIP[@]}" -gt 0 ] && skipped="; not checked: ${ROW_SKIP[*]}"
if [ "$n" -gt 1 ]; then echo "applied (after $n reads — GitHub's first read lagged the write)$skipped"; else echo "applied$skipped"; fi
if [ "${#ROW_LEFT[@]}" -gt 0 ]; then
    echo "left: ${ROW_LEFT[*]} $by_hand"; exit 1
fi
exit 0
