#!/usr/bin/env bash
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/adopt_repo_settings.sh
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
# Check (default) or apply the GitHub or GitLab repo settings the cadence assumes (TD-034, TD-104),
# and the forge's own scanning (TD-372).
#
#   adopt_repo_settings.sh [--check|--apply [--yes]] [--no-auto-delete] [--no-scanning] [owner/repo | host/group/repo]
#
# The cadence mandates squash merges (cadence.md §4) and recommends GitHub's
# "Automatically delete head branches" (§4.7); on GitLab
# the same is merge_method ff + squash_option always, the delete-source-branch
# default and a squash_commit_template that keeps the trailers (§4.2). They live
# only in prose, and prose is not re-read: measured 2026-08-27, auto-delete was
# off in 2 of 4 repos on one machine's roster, and one repo still allowed
# merge-commit and rebase merges — 83 merged heads accumulated on a remote
# before anyone noticed. This script makes the claim checkable.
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
#   --check   (default) print each setting, current vs cadence; exit 1 on drift,
#             0 when clean, 2 when the forge cannot answer (not authenticated, offline,
#             not a GitHub repo or GitLab project) or one setting cannot be read. Mutates nothing.
#             n/a and not-checked are no drift; the last line names what was not checked.
#   --apply   write the drifted settings: the merge settings, then the secret settings, then the
#             alerts, each tried whatever became of the one before (a refusal is printed in the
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
YES=0
for a in "$@"; do
    case "$a" in
        --check) MODE=check ;;
        --apply) MODE=apply ;;
        --no-auto-delete) NO_AUTO_DELETE=1 ;;
        --no-scanning) NO_SCANNING=1 ;;
        --yes|-y) YES=1 ;;
        -h|--help) awk 'NR>3 && /^[^#]/ {exit} NR>3 {sub(/^# ?/, ""); print}' "$0"; exit 0 ;;
        -*) echo "unknown option: $a" >&2; exit 2 ;;
        *) REPO="$a" ;;
    esac
done

# Every forge call goes through forge.py beside this script (TD-103).
FORGE="$(dirname "$0")/forge.py"
elsewhere() {  # on a host no backend reads: one line on where to look there (forge.py's table)
    [ "$NO_SCANNING" = 1 ] || python3 -B "$FORGE" scanning "$@" 2>/dev/null | grep '^scanning: not checked on ' >&2
}
if [ -z "$REPO" ]; then
    REPO="$(python3 -B "$FORGE" origin-slug 2>/dev/null)" || REPO=""
    if [ -z "$REPO" ]; then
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

# The scanning table. forge.py judges each setting; this prints the states and counts them:
# SCAN_WRITE (drift --apply can turn on), SCAN_LEFT (drift the repo's own file cures), SCAN_UNREAD
# (unreadable) and SCAN_SKIP (not checked). A reader that fails or prints nothing is unreadable.
read_scanning() {  # sets SCAN_ROWS and the four lists
    local name state read_ cure
    SCAN_ROWS=""; SCAN_WRITE=(); SCAN_LEFT=(); SCAN_UNREAD=(); SCAN_SKIP=()
    [ "$NO_SCANNING" = 1 ] && return 0
    if ! SCAN_ROWS="$(python3 -B "$FORGE" scanning "$REPO")" || [ -z "$SCAN_ROWS" ]; then
        SCAN_ROWS=$'scanning\tunreadable\tforge.py could not read it'
    fi
    while IFS=$'\t' read -r name state read_ cure; do
        case "$state" in
            ok|n/a) ;;
            drift) if [ -n "$cure" ]; then SCAN_LEFT+=("$name"); else SCAN_WRITE+=("$name"); fi ;;
            not-checked) SCAN_SKIP+=("$name") ;;
            *) SCAN_UNREAD+=("$name") ;;
        esac
    done <<< "$SCAN_ROWS"
}
print_scanning() {
    [ "$NO_SCANNING" = 1 ] && return 0
    local name state read_ cure
    while IFS=$'\t' read -r name state read_ cure; do
        [ "$state" = drift ] && state=DRIFT
        printf '  %-11s %-32s %s\n' "$state" "$name" "$read_"
        [ -n "$cure" ] && printf '%s\n' "${cure//\\n/$'\n'}" | sed 's/^/      /'
    done <<< "$SCAN_ROWS"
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
read_scanning
[ "$NO_SCANNING" = 1 ] || echo "$REPO — scanning vs cadence.md §4.7:"
print_scanning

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

if [ "${#SCAN_UNREAD[@]}" -gt 0 ]; then
    echo "cannot verify: ${SCAN_UNREAD[*]} on $REPO could not be read (above); nothing was written" >&2; exit 2
fi
skipped=""; [ "${#SCAN_SKIP[@]}" -gt 0 ] && skipped="not checked: ${SCAN_SKIP[*]}"
by_hand="is a line in the repo's own file (the cure is above), which --apply never writes"
if [ "${#DRIFT[@]}" -eq 0 ] && [ "${#SCAN_WRITE[@]}" -eq 0 ]; then
    if [ "${#SCAN_LEFT[@]}" -gt 0 ]; then echo "drift: ${SCAN_LEFT[*]} $by_hand${skipped:+; $skipped}"; exit 1; fi
    if [ -n "$skipped" ]; then echo "nothing to change; $skipped"; else echo "clean: nothing to change"; fi
    exit 0
fi
if [ "$MODE" = check ]; then
    echo "drift: re-run with --apply to set the cadence values (auto-delete has a stacked-PR caveat, cadence.md §4.7)"
    [ "${#SCAN_LEFT[@]}" -gt 0 ] && echo "left: ${SCAN_LEFT[*]} $by_hand"
    [ -n "$skipped" ] && echo "$skipped"
    exit 1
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
echo "applying to $REPO: ${PAIRS[*]}${PAIRS[*]:+ }${SCAN_WRITE[*]}"
# Each write is tried whatever became of the one before; a refusal is the forge's own words.
applied=(); refused=()
if [ "${#PAIRS[@]}" -gt 0 ]; then
    if python3 -B "$FORGE" patch-settings "$REPO" "${PAIRS[@]}" >/dev/null; then applied+=("${DRIFT[@]}"); else refused+=("${DRIFT[@]}"); fi
fi
if [ "${#SCAN_WRITE[@]}" -gt 0 ]; then
    wrote="$(python3 -B "$FORGE" set-scanning "$REPO" "${SCAN_WRITE[@]}")"; rc=$?
    before="${#refused[@]}"
    while IFS=$'\t' read -r state name why; do
        case "$state" in
            applied) applied+=("$name") ;;
            refused) refused+=("$name"); echo "$name: $why" >&2 ;;
        esac
    done <<< "$wrote"
    # a writer that failed and named no refusal did not say what became of these
    [ "$rc" -ne 0 ] && [ "${#refused[@]}" -eq "$before" ] && refused+=("${SCAN_WRITE[@]}")
fi
if [ "${#refused[@]}" -gt 0 ]; then
    echo "apply failed: $REPO refused ${refused[*]} (need admin on the repo?); applied: ${applied[*]:-nothing}" >&2; exit 2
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
    read_scanning
    blind="$(nulls "$after")${SCAN_UNREAD[*]}"
    [ -n "$after" ] || blind="the merge settings"
    [ -z "$blind" ] && [ "${#DRIFT[@]}" -eq 0 ] && [ "${#SCAN_WRITE[@]}" -eq 0 ] && break
    [ "$n" -ge "$tries" ] && break
    sleep "$pause"
done
echo "after:"
compare "$after"
print_scanning
if [ -n "$blind" ]; then
    echo "cannot verify: written, but $blind could not be read back ($n reads, ${pause}s apart)" >&2; exit 2
fi
if [ "${#DRIFT[@]}" -gt 0 ] || [ "${#SCAN_WRITE[@]}" -gt 0 ]; then
    echo "apply did not stick: settings still drift after the write ($n reads, ${pause}s apart)" >&2; exit 1
fi
skipped=""; [ "${#SCAN_SKIP[@]}" -gt 0 ] && skipped="; not checked: ${SCAN_SKIP[*]}"
if [ "$n" -gt 1 ]; then echo "applied (after $n reads — GitHub's first read lagged the write)$skipped"; else echo "applied$skipped"; fi
if [ "${#SCAN_LEFT[@]}" -gt 0 ]; then
    echo "left: ${SCAN_LEFT[*]} $by_hand"; exit 1
fi
exit 0
