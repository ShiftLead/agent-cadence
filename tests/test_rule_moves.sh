#!/usr/bin/env bash
# What a cut of a rule sent to a tool is printed by that tool (TD-323 for §4, TD-324 for §2, TD-325 for §3,
# TD-326 for §1, §5 to §9 and the appendix, ADR
# docs/plans/2026-12-17-role-guides-and-rule-pages.md, decision 6: an edge case a tool decides goes to
# that tool's message or --help, with the test that shows it; decision 7: a refusal says what is wrong,
# its cure and the rule's number).
#
# Asserts:
#   - each tool's --help exits 0 and holds each condition that docs/plans/rule-moves/'s tables send there
#   - each refusal the cut leans on names its rule by the number a session can look up
#   - each board_edit.py command that the rulebook or a procedure prints with its options runs as printed (TD-408)
#   - every table of moves is whole: two filled cells a row, and each `###` a rule, once
#
# Offline: reads this repo's files; HOME is a temp dir.
set -u
unset $(git rev-parse --local-env-vars)  # a git hook's: they name the caller's repo (TD-409)
DC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg"; mkdir -p "$HOME"
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
S="$DC/files/scripts"

# holds NAME FILE: stdin's lines, each a phrase, are all in FILE, line breaks and runs of spaces aside
holds() {
  local miss
  miss=$(python3 -c '
import sys
t = " ".join(open(sys.argv[1], encoding="utf-8").read().split())
print("\n".join(l for l in sys.stdin.read().splitlines() if l.strip() and " ".join(l.split()) not in t))' "$2")
  [ -s "$2" ] && [ -z "$miss" ] && ok "$1" || bad "$1 — not there: $miss"
}
help_of() { local out="$1"; shift; "$@" > "$out" 2>"$out.err" && ok "$(basename "$1" .py) ${*:2}: exit 0" || bad "$*: exit $? $(cat "$out.err")"; }

help_of "$TMP/precheck" "$S/precheck.py" --help
help_of "$TMP/slot" "$S/suite_slot.py" --help
help_of "$TMP/check" "$S/check_cadence.py" --help
help_of "$TMP/stats" "$S/review_stats.py" --help
help_of "$TMP/squash" "$S/forge.py" squash-message --help
help_of "$TMP/ledger" "$S/ledger.py" --help
help_of "$TMP/nextid" "$S/ledger_next_id.py" --help
help_of "$TMP/sweep" "$S/gate_sweep.py" --help
help_of "$TMP/events" "$S/event_checks.py" --help
help_of "$TMP/hostlog" "$S/hostlog.py" --help
help_of "$TMP/board" "$S/board_edit.py" --help
help_of "$TMP/nudge" "$S/nudge_user_attention.py" --help
help_of "$TMP/tmp" "$S/check_tmp.py" --help
help_of "$TMP/changes" "$S/cadence_changes.py" --help
help_of "$TMP/config" "$S/cadence_config.py" --help
help_of "$TMP/layer" "$S/cadence_layer.py" --help
help_of "$TMP/harvest" "$S/memory_harvest.py" --help
help_of "$TMP/reap" bash "$S/reap_worktrees.sh" --help
help_of "$TMP/inflight" "$S/forge.py" in-flight --help

holds "forge.py squash-message --help: the squash's form (§4.2)" "$TMP/squash" <<'P'
One commit gives its body; several give each as `* <subject>` and its body, oldest first.
once per email with case ignored
every distinct model the commits name, first seen first
P
holds "check_cadence.py --help: the merges made outside step 5 (§4.2.1)" "$TMP/check" <<'P'
one per `cadence-review:` comment the review row lists, in the order posted
read by git's trailer parser
a merge commit not on that history here counted as unreadable
JSON: "merged_outside"
P
holds "check_cadence.py --help: the direct commits' classes and the tool carve-outs (§4.6, §4.6.1)" "$TMP/check" <<'P'
stamp only Swept:/Swept-deep: lines
new open item files directly in docs/user_attention/, each with a Due:
one item's file changed in place, or moved into archive/<YYYY-MM>/
not a listed PR's merge commit, no `(#N)` subject suffix
of a PR its forge says carried one commit
its title is ledgerboard's `append` subject (or a legacy form)
`board-append`
other than a newline (`\u2028`, a form feed) is never a carve-out's
P
holds "check_cadence.py --help: a decide lift (§4.6.2)" "$TMP/check" <<'P'
ledgerboard's lift_pr_verdict
one commit under the board's decide subject, a v3 board whose base has People:
a board change of one item, a `decide` whose Context names one entry and one gate and that was not answered before
a Decided: whose text the base board's `Not answers:` line lists is no answer
the edit_item() answer (a delegate's only where the board's Delegates: covers it) and the ledger decide_lift() writes
its Log date within a day of the PR's opening and not after the merge, and its Decided: date from a day before the opening to a day after the merge
For another repo's entry the lift is the board's answer alone, its person and the answerer on People:.
P
holds "check_cadence.py --help: a ledger lift (§4.6.3)" "$TMP/check" <<'P'
is judged by ledger_lift_verdict
one commit on a v3 board whose base declares People:
the entry is open at both ends, its file byte-equal to lift_gate()'s lift
is dated from a day before the opening to a day after it, and not after the merge
no open item on this board still asks the gate for this entry and no other gated one
with no such item the board is unchanged
no delegate wrote the lift or the answer; ledgerboard's tripwire flags nothing
as edit_item() writes it, its Closed: from a day before the opening to a day after the merge
no other path changes
P
holds "check_cadence.py --help: the ci row (§4.12, §4.12.1, §4.12.3, §4.12.11, §4.12.12)" "$TMP/check" <<'P'
every check run — and, on GitHub, every commit status
pr, review, base, ledger, board, gates, sources, person, reach
each tracked workflow under .github/workflows/ that runs on every pull_request or push to the default branch
alone, or `||` a `github.event_name == '<another event>'`, or `&&` a plain comparison that narrows it
A parenthesised term, or a condition that wraps onto another line or holds a `#`, reads as not fork-only.
judges on the commit statuses alone, saying so
no workflow at the PR's head (one the PR adds counts)
but for workflow_dispatch, schedule, workflow_call and a tag-only push
a push whose `branches` are only the default branch's literal name, with no `branches-ignore` or tag filter
Triggers it cannot read, or a head this clone does not hold: unknown
A 403 from a rate limit, a 404 and a 422 stay unreadable.
P
holds "review_stats.py --help: how the verdict is counted (§4.8.12, §4.8.18)" "$TMP/stats" <<'P'
A Hold counts only the rounds since the last Hold
only what design reviews raised, never a fact-check
a role is read by its first word (fact-check, closing-read, judge, else a design review)
A reopen round is one in which a design review raised a build-changing finding whose status holds `reopens F<n>` anywhere in its text.
one that reopens a finding from before the Hold counts too
build-changing count is at least the one before and the last is not zero; a design with fewer than N rounds is never not falling
While Holds: names the last round nothing is counted yet: the next step is the revision.
--verdict warns when the record's tallies block is not what its rows give.
P
holds "review_stats.py --help: what the backfill lists (§2.13)" "$TMP/stats" <<'P'
entries that cite a design (directly, or through a cited build's Part of:)
P
holds "precheck.py --help: the head, a fork, the worktree and the slot (§4.12.2 to §4.12.6)" "$TMP/precheck" <<'P'
while origin's branch (`git ls-remote`) is at another commit, or this checkout, on that branch, holds a commit the head lacks
exits 2 before fetching it
a precheck run inside the command takes no second one
always takes one
a raise the machine refuses is ignored
this process keeps its own score
(this user's own, 0700)
it goes in the temp directory, said on stderr
P
holds "precheck.py --help: the narrower command and the reuse (§4.12.8, §4.12.9)" "$TMP/precheck" <<'P'
a three-dot diff against its base branch
The status's description names the command that ran.
among the head's own commits not on its base and the values this clone's reflogs saw the branch take
`[base <12 hex>] [cmd <12 hex>]` marks (the merge-base's sha, and a sha256 of the command, before the `: `, so a forge's cut never reaches them)
A description with no such marks is never reused.
P
holds "precheck.py --help: the red status and its comment (§4.12.10)" "$TMP/precheck" <<'P'
`<passed|exit N> in <s>s[ on <host>][ [lint-change +<a> -<r> fn <m>]][ [base <12 hex>]][ [cmd <12 hex>]]: <cmd>`
140 characters on GitHub, 255 on GitLab
`exit N in <s>s on <host>: <the names that fit>, +N more`: every name shown is a whole id, there is no command, and the count is the names left out
`<!-- cadence/precheck <sha> -->`, its first fenced block holds one `- <id>` a line, and the command follows
(`Continued: <url>`)
A run whose names fit writes no comment
a comment the forge refuses is said on stderr
The command's stderr is merged into its stdout
a grandchild that holds the output open 5 s after the command exits is killed
P
holds "suite_slot.py --help: how slots are counted and who goes first (§4.12.4, §4.12.5)" "$TMP/slot" <<'P'
the first it can `flock` without waiting
any end of the holder frees it
the smaller of half the memory limit over 3 GB (SUITE_GB) and the cores over 4
A higher slot is kept only if, at the take, memory leaves room
the holder exports `CADENCE_SUITE_SLOT=<n>:<pid>:<start>`
only while fewer live waiters are ahead of it than slots are free
A waiter not seen for three looks (15 s, a stopped process) is passed over
P
holds "ledger.py --help: what a Blocked by item, a card and a Part of do at the edges (§2.4.1, §2.4.2, §2.4.4, §2.4.5)" "$TMP/ledger" <<'P'
The old decision form, ``decision (<who>) — …``, is an error and keeps the block
An entry archived with a Status word ledgerboard does not know keeps it too
30 s in all
a card's key is its best lined key, else its best one, so a card the person placed keeps its place
cards (joined by Blocked by or Part of)
a ``Dropped`` one holds
names another repo's entry, a non-id or a second parent (no parent is then read)
A cycle of Blocked by and Part of edges (a parent waits on its part)
P
holds "ledger.py --help: an Ask, a wait on a person, a recorded answer and the Log (§2.3, §2.4.8, §2.14.2, §2.14.3)" "$TMP/ledger" <<'P'
flagged ``field-lines`` and refused by the writers
refused as ``answers-unusable``
found by its number, not its spelling
names its ``Part of`` parent and lists the entry in ``Parts:``
an answer dated the day before the ``gate added`` line counts too, unless the Log lifts or reassigns that gate on the answer's day or later
``set`` writes ``gate added`` for a gate it adds
``new`` writes neither that line nor ``filed by`` yet
P
holds "ledger.py --help: the forms and the split (§2.8, §2.12.3, §2.12.5, §2.12.8)" "$TMP/ledger" <<'P'
With no PR the parenthesis is left out of the ``**Resolved:**`` line
gains one ``../``, and ``reopen`` takes it off
judged on an edit that touches the archive alone too
``fence-open`` (a code fence that never closes)
moves its later ones under a ``**Context:**`` lead
leaves a link that resolved nowhere before
``docs/ledger/archive/summary-at-split.md``; any other section that is not an entry refuses the split
P
# the order is the package's, read from it: a release that changes it fails here until the help says so
order=$(PYTHONPATH="$S" python3 -c 'import ledgerboard as LB; print(", ".join(LB.ENTRY_ORDER))')
holds "ledger.py --help: the canonical order is ledgerboard's ENTRY_ORDER (§2.12.3)" "$TMP/ledger" <<< "the header block in the order $order and then any other field"
holds "ledger_next_id.py --help: how a take is made and judged (§2.10.1, §2.10.2)" "$TMP/nextid" <<'P'
pushed with a plain (fast-forward) push
An id given twice passes with either take's nonce, and a range's nonce with each of its ids.
A take's ``branch`` is recorded and not judged. Origin is asked only when the edit adds an id.
naming the take's by, date and short sha, never its nonce
P
holds "gate_sweep.py --help: what it files, and when not (§2.14.4, §2.14.5)" "$TMP/sweep" <<'P'
An event check's error is an ``act`` item, never read as not yet
a decision whose person no board lists, and a lift that could not be written, are ``act`` items
for a part whose ``Part of`` parent carries the same gate, the parent's blocker
nor the gate kept waiting, within the re-ask window
never the machine's own name
Nothing while an earlier such PR from this repo is open there, and nothing on a board more visible than this repo
P
holds "event_checks.py --help: what a check may reach, and its outcomes (§2.14.1, §2.14.4)" "$TMP/events" <<'P'
at least as visible as this ledger's own repo
**error** (the check could not run: never read as not yet)
P
holds "hostlog.py --help: the sweep's side of a host-log gate (§2.14.6)" "$TMP/hostlog" <<'P'
A public or internal ledger counts only public records.
*No host has answered event (<name>) on TD-n …*
An item decided as a work order is left for whoever acts on it.
P
holds "forge.py in-flight --help: its exits (§2.9)" "$TMP/inflight" <<'P'
Exit 1: an open or merged PR (not the one that filed the entry) or a branch names it, or it is archived.
unchecked, never nothing
P

holds "board_edit.py --help: what refuses and what warns, and a form (§3.3.1, §3.5.3, §3.5.5)" "$TMP/board" <<'P'
`**Title** — question?` among them
Code in the text after the opening, or in the detail's context, caveats, recommended or otherwise, only warns.
names a gate and is not checked
Every problem is listed at once.
--doer goes on an act alone.
the form as written, or its head alone, is refused
undecided decide or look, or a watch with the look's pair; any other words are a reply
P
holds "check_cadence.py --help: the board row and the clean-up before a split (§3.4.1, §3.4.2)" "$TMP/check" <<'P'
its base file replayed through snooze, due, reply, decide or done
its closed file less the Closed: line, judged as a new item
a People: fault only where the PR touches that line
the base refused by split_board() and the head accepted
a commit's day is read in UTC or in its own zone
an exact copy is dropped with no ⚠
showing both texts where they first part (one whose Decided: differs from the kept one's too)
P
holds "check_cadence.py --help: the gates, sources, person and reach rows (§3.4.3, §3.4.4, §3.4.5, §3.4.7)" "$TMP/check" <<'P'
ledgerboard's tripwire() and uncovered_decisions()
a gate whose person this board's People: does not list
a decision added beside a blocker in flight
(`ledger: migrate v<release> (<n> entries)`, the head commit's subject) is exempt
an entry deleted outright is not read here
`hostlog.py validate` over the head commit
a warning is a ⚠, and on a merged PR every finding is
grants or its People: names (their case and order aside), a README.md renamed away included
changes whether its Delegates: line has a fault, since a faulty line grants nothing
adds, changes or removes a text of its Not answers: line, a first such line included
A Swept: stamp is none of these.
the build's entry (where the base has it) are read at the merge-base
A record with no Reach: line is not checked; with no People: line the name cannot be checked: unknown while open.
P
holds "nudge_user_attention.py --help: the line at session start (§3.3.3, §3.3.6, §3.3.8, §3.9.1, §3.9.4)" "$TMP/nudge" <<'P'
an item's title is clipped at 200 characters
counted from their boards on disk and never fetched
the overdue escalation and the board-size warning are this repo's alone
at most 20 lines (``MAX_DETAIL_LINES``), each clipped, and ``--json`` carries it as ``detail``
NUDGE_COMMAND env var
TELEGRAM_BOT_TOKEN + TELEGRAM_CHAT_ID env vars
P
# the figures are the script's own: one that changes fails here until the help says so
caps=$(PYTHONPATH="$S" python3 -c 'import nudge_user_attention as N; print(f"at most {N.DUE_ONLY_LIST_CAP} items (``DUE_ONLY_LIST_CAP``)\nclipped at {N.MAX_ITEM_CHARS} characters\nat most {N.MAX_DETAIL_LINES} lines")')
[ -n "$caps" ] || bad "the three limits could not be read from nudge_user_attention.py"
holds "nudge_user_attention.py --help: its three limits are the script's" "$TMP/nudge" <<< "$caps"
holds "check_tmp.py --help: which directory, and what is reaped (§3.9.5, §3.9.6)" "$TMP/tmp" <<'P'
Two directories are read (TD-423): /tmp, which every command on the machine shares, and the session's own
$CLAUDE_CODE_TMPDIR, else $TMPDIR, else /tmp
Where both are on one filesystem it has one line, which names /tmp
The session's own directory is never reaped from /tmp, however old
stopped at WALK_BUDGET seconds
nothing in its tree newer, since a live tree is written at depth
(``tmp`` + 8, ``tmp.`` + 10) or ``precheck-*``
read-only directories made writable first
(3 days: a resumed session expects its scratchpad)
Nothing is reaped when the directory is ``/``, the home directory or above it, or inside ``~/.claude``
It says what it removed and the entries it freed.
P
holds "cadence_changes.py --help: what the hook reads in a pinned repo (§3.7)" "$TMP/changes" <<'P'
``files/docs/cadence-changes.md`` at origin's pin, read from the launcher's cache
entries reach a session started after it; and a *behind* line
P

holds "cadence_config.py --help: what --check flags, and the format (§9.18, §9.18.4, §9.18.5)" "$TMP/config" <<'P'
a repo key or table in the machine's file, a machine key in the repo's, a value a key cannot take
a [precheck-paths] entry with no glob or an empty command
a [far-reaching] `paths` that is not a list of strings, a `note` that is not a string or any other key there
(`post-sync`) by that name, never as an unknown one
nor is one holding only comments and blank lines
read by far_reaching()
P
holds "cadence_layer.py --help: the fetch, the hook's warnings and the publish check (§9.18.6, §9.18.8 to §9.18.12)" "$TMP/layer" <<'P'
it fetches its branch's upstream (no prune, no tags, no gc)
When no fetch could be made (it failed, was stopped, or the budget was spent) the counts are the last fetch's, said to be stale.
(at most five warnings)
this machine's name (and its short name, the part before the first `-`)
an email at a reserved domain
each layer's path, file, repo root, kind (own | followed), ref, commit, note and error
NUL-separated (`-` is stdin
P
five=$(PYTHONPATH="$S" python3 -c 'import cadence_layer as C; print(C.HOOK_WARNINGS)')
[ "$five" = 5 ] && ok "cadence_layer.py's HOOK_WARNINGS is the five its --help says" || bad "HOOK_WARNINGS is '$five'; --help says five"
holds "memory_harvest.py --help: the clone and the stamp (§7.13)" "$TMP/harvest" <<'P'
on its default branch, nothing staged or modified, nothing untracked but .claude/
as a header line of the own layer file, in place of the last one; the only writer of the stamp
with none the stamp names no host, never the machine's own name
P
holds "reap_worktrees.sh --help: what counts as reapable (§1.9)" "$TMP/reap" <<'P'
no modified, no untracked AND no ignored files
no process works in it: a session of any tool and any login
nothing inside it belonging to ANOTHER repo holds unsaved work
P
holds "nudge_user_attention.py --help: the layers section (§9.18.10)" "$TMP/nudge" <<'P'
never under ``--due-only``; ``--json`` carries the lines as ``layers``
P
holds "forge.py squash-message --help: how a model is read (§9.9)" "$TMP/squash" <<'P'
(an unterminated line counts, NUL bytes are dropped)
in the C locale whatever the session's, blanks at both ends (space, tab, LF, VT, FF, CR) are stripped
at most 120 bytes: one that fails is left out, with no fallback
P

# §3.3.7's command, run by a shell from a repo's root as the page prints it, writes §3.3.6's item whole (TD-355).
# Only the placeholders are filled and no option is added: one added here would hide what the page leaves out
R="$TMP/r"; B="$R/docs/user_attention"; mkdir -p "$B"; ln -s "$S" "$R/scripts"
git init -q "$R"; git -C "$R" config user.name t; git -C "$R" config user.email t@example.invalid
cp "$DC/files/docs/user_attention.md" "$B.md"
sed 's/^People:.*//' "$DC/files/docs/user_attention/README.md" > "$B/README.md"; printf '\nPeople: alex\n' >> "$B/README.md"
git -C "$R" add docs; git -C "$R" commit -qm board
python3 - "$DC" "$R" > "$TMP/add.out" 2>&1 <<'PY'
import datetime, difflib, pathlib, re, subprocess, sys, textwrap
dc, repo = sys.argv[1:]; sys.path.insert(0, f"{dc}/files/scripts")
import cadence_rule as CR
pages = {r.number: r.page for r in CR.parse(open(f"{dc}/files/docs/cadence.md", encoding="utf-8").read())[1]}
today = datetime.date.today()
def block(rule):
    """The rule's example with its placeholders filled; a date is the due date, but Added: is today's."""
    text = textwrap.dedent(re.search(r"```\n(.*?)\n\s*```", pages[rule], re.S).group(1))
    text = text.replace("**Added:** YYYY-MM-DD", f"**Added:** {today}")
    for a, b in (("TD-NNN", "TD-001"), ("YYYY-MM-DD", str(today + datetime.timedelta(days=7))), ("<id>", "0a1b2c3d"), ("<host>", "testhost")):
        text = text.replace(a, b)
    return text
rc = subprocess.run(["bash", "-c", block("3.3.7")], cwd=repo, check=False).returncode
items = sorted(pathlib.Path(repo, "docs/user_attention").glob("2*.md"))
if rc or len(items) != 1:
    sys.exit(f"exit {rc}, {len(items)} item(s) written")
if subprocess.run(["git", "status", "--porcelain", "docs"], cwd=repo, capture_output=True, text=True, check=True).stdout:
    sys.exit("the item was written and not committed")
diff = list(difflib.unified_diff(block("3.3.6").strip().splitlines(), items[0].read_text(encoding="utf-8").strip().splitlines(), "§3.3.6", "written", lineterm=""))
sys.exit("\n".join(diff) if diff else 0)
PY
[ $? = 0 ] && ok "§3.3.7's command, run as the page prints it, writes §3.3.6's item" || bad "§3.3.7's command as printed: $(cat "$TMP/add.out")"

# Each board_edit.py command the rulebook or a procedure prints in a line with its options runs as printed (TD-408).
# Only its placeholders are filled. An `add` may leave options out where it shows a bare `…`: §3.3.7 prints it whole
python3 - "$DC" "$R" > "$TMP/cmds.out" 2>&1 <<'PY'
import datetime, pathlib, re, subprocess, sys
dc, repo = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]); sys.path.insert(0, str(dc / "files/scripts"))
from ledgerboard import board as LBB
def git(*a):
    return subprocess.run(["git", *a], cwd=repo, check=True, capture_output=True, text=True).stdout.strip()
today = datetime.date.today()
later, item = str(today + datetime.timedelta(days=7)), f"{today}-0a1b2c3d"
readme = repo / "docs/user_attention/README.md"
readme.write_text(readme.read_text(encoding="utf-8") + "Delegates: sam for alex (small)\n", encoding="utf-8")
detail = '{"context": "x", "question": "x", "caveats": "x", "recommended": "Yes — x"}'
subprocess.run(["scripts/board_edit.py", "add", "--board", "docs/user_attention", "--kind", "decide", "--id", item, "--no-commit",
                "--text", "Keep the notices share?", "--due", str(today + datetime.timedelta(days=9)), "--answer", "Yes — I'll keep it", "--answer", "No — I'll drop it",
                "--scope", "small", "--detail", detail], cwd=repo, check=True, stdout=subprocess.DEVNULL)
git("add", "docs"); git("commit", "-qm", "an open item"); base = git("rev-parse", "HEAD")
FILL = {"board": "docs/user_attention", "id": item, "date": later, "why": "it is handled", "label": "Yes",
        "person": "alex", "delegate": "sam", "words": "I will look on Monday", "note": "The share moved to the new disk"}
options = {"--" + o.replace("_", "-") for o in LBB.TAKES["add"]} | {"--json", "--plan", "--no-commit"}  # TAKES leaves these out
FENCE = r"(?ms)^\s*(```|~~~).*?^\s*\1[^\n]*$"
faults, ran = [], {}
for f in [dc / "files/docs/cadence.md", *sorted((dc / "files/docs/procedures").glob("*.md"))]:
    text, name = f.read_text(encoding="utf-8"), f.relative_to(dc / "files/docs").as_posix()  # two are a cadence.md
    # a fence is blanked, its lines kept: §3.3.7's is run above, and its backticks would pair with the prose's
    fenced = [m[0] for m in re.finditer(FENCE, text) if "board_edit.py" in m[0]]
    if len(fenced) != (name == "cadence.md"):
        faults.append(f"{name}: a fenced board_edit.py command other than §3.3.7's, which nothing here runs")
    prose = re.sub(FENCE, lambda m: "\n" * m[0].count("\n"), text)
    for m in re.finditer(r"`((?:python3 )?(?:\./)?(?:scripts/)?board_edit\.py\s[^`]*)`", prose):
        cmd = " ".join(m[1].split())
        words = cmd.split()[cmd.startswith("python3 "):]
        if "--" not in cmd or words[1] == "--help":
            continue
        where = f"{name}:{prose.count(chr(10), 0, m.start()) + 1}: {cmd}"
        if words[1] == "add" and "…" in words:  # not run, but each option it names is one `add` takes
            faults += [f"{where}\n    add takes no {w}" for w in words if w.startswith("--") and w not in options]
            continue
        filled = re.sub(r"<(\w+)>", lambda p: FILL.get(p[1], p[0]), cmd)
        git("reset", "-q", "--hard", base)
        r = subprocess.run(["bash", "-c", filled], cwd=repo, check=False, capture_output=True, text=True)
        if r.returncode or "<" in filled or "…" in filled:
            faults.append(f"{where}\n    exit {r.returncode}: {r.stderr.strip()[-200:] or 'a placeholder this test does not fill'}")
        elif words[1] != "list" and git("rev-parse", "HEAD") == base:
            faults.append(f"{where}\n    wrote nothing")
        ran[words[1]] = ran.get(words[1], 0) + 1
print("\n".join(faults))
missing = {"add", "snooze", "due", "done", "decide", "reply", "list"} - set(ran)
if missing:
    print(f"no command found for {sorted(missing)}: the search is broken, or the pages no longer print one")
sys.exit(bool(faults or missing))
PY
[ $? = 0 ] && ok "each board_edit.py command printed with its options runs as printed" || bad "commands refused as printed: $(cat "$TMP/cmds.out")"

# the refusals the cut rules lean on, each with its rule's number (decision 7)
refusal() { grep -qF -- "$2" "$S/$1" && ok "$1 names the rule: $2" || bad "$1 lacks: $2"; }
refusal precheck.py "--fork-ok (cadence.md §4.12.3)"
refusal precheck.py "once they agree (cadence.md §4.12.2)"
refusal precheck.py "checked by --pr (cadence.md §4.12.7)"
refusal precheck.py "nothing is recorded (cadence.md §4.12.4)"
refusal check_cadence.py "so it takes review (cadence.md §4.6.2)"
refusal check_cadence.py "so it takes review (cadence.md §4.6.3)"
refusal check_cadence.py "land any fix by a PR (cadence.md §4.6)"
refusal check_cadence.py "whose last line signs it (cadence.md §4.9;"
refusal check_cadence.py "gate on \`precheck\` (cadence.md §4.12.11)"
refusal check_cadence.py "{why} (cadence.md §4.12.12)"
refusal check_cadence.py "(cadence.md §2.10.2)"
refusal check_cadence.py "lists them (cadence.md §2.12.2)"
refusal check_cadence.py "(cadence.md §2.6, §2.7)"
refusal ledger.py "fetch\` and run again (cadence.md §2.4.2)"
refusal ledger.py "(cadence.md §2.4.7, §2.4.8)"
refusal ledger.py "person's own session (cadence.md §2.4.9)"
refusal ledger.py "\`ledger.py --split\` first (cadence.md §2.12.9)"
refusal check_cadence.py "ends the wait>\` (cadence.md §3.4.3)"
refusal ledger.py "a title is plain words (cadence.md §2.3.4)"
refusal ledger.py "is written so (cadence.md §2.12.3)"
refusal ledger.py "(cadence.md §2.14.2), or give the work to a lane and drop the Ask"
refusal ledger_next_id.py "(cadence.md §2.10.1)"
refusal ledger_next_id.py "--show TD-N\`; cadence.md §2.10.3)"
refusal lift.py "cadence.md §2.4.7: lifting a decision gate is the person's act"
refusal nudge_user_attention.py "agent-cadence bump\` (cadence.md §2.12.7)"
refusal board_edit.py "(cadence.md §3.3.1, §3.5)"
refusal board_edit.py "name the item by --id (cadence.md §3.4)"
refusal check_cadence.py "(cadence.md §3.4.1: the board is written through board_edit.py)"
refusal check_cadence.py "a cleanup only dates closed lines and drops copies of a kept line (cadence.md §3.4.2)"
refusal check_cadence.py "a cleanup dates a close by its evidence (cadence.md §3.4.2)"
refusal check_cadence.py "a gate is lifted by its person's answer; cadence.md §3.4.3)"
refusal check_cadence.py "(cadence.md §3.4.4)"
refusal check_cadence.py "reads and merges this PR, never a session (cadence.md §3.4.5)"
refusal check_cadence.py "reads and merges this build, never a session (cadence.md §3.4.7)"
refusal nudge_user_attention.py "it on the board (cadence.md §3.3.4)"
refusal nudge_user_attention.py "run /stranded-work in this repo (cadence.md §3.10)"
refusal git-hooks/pre-push "cadence.md §4.1: use a PR"
refusal check_cadence.py "not {default} (cadence.md §1.3)"
refusal check_cadence.py "scratch must not be lost: cadence.md §1.5)"
refusal cadence_layer.py "not read — {e} (cadence.md §9.18.8)"
refusal nudge_user_attention.py "cannot be read: {why} (cadence.md §9.18.3)"
refusal ../../launcher/words.py "(cadence.md §9.12.2), then rerun with --siblings-moved"
refusal ../../sync.sh "./sync.sh --pin <repo> (cadence.md §9.19.5)"
refusal install_git_hooks.sh "cadence.md §4.1: use a PR"

# the no-ask flag names the entry, and the cure its writer takes: the Ask alone beside a gate, with its gate where there is none
printf '# L\n\n## TD-001: a\n\n**Priority:** Low\n**Added:** 2020-01-01\n**Status:** Open\n**Blocked by:** decision (Alex)\n\n**Why:** x\n\n## TD-002: b\n\n**Priority:** Low\n**Added:** 2020-01-01\n**Owner:** Alex\n**Status:** Open\n\n**Why:** x\n\n## TD-003: c\n\n**Priority:** Low\n**Added:** 2020-01-01\n**Owner:** Alex\n**Status:** Open\n**Blocked by:** decision (Alex)\n\n**Why:** x\n' > "$TMP/l.md"
flags=$(cd "$TMP" && "$S/ledger.py" --check --ledger l.md 2>&1)
grep 'TD-001 waits' <<< "$flags" | grep -qF '`ledger.py edit TD-001 --section Ask --from FILE` (cadence.md §2.3.2)' \
  && grep 'TD-002 waits.*Ask' <<< "$flags" | grep -qF '`ledger.py set TD-002 --blocked-by "<its blockers>, decision (<person>)" --ask FILE`' \
  && grep 'TD-003 waits' <<< "$flags" | grep -qF '`ledger.py edit TD-003 --section Ask --from FILE`' \
  && ok "no-ask names the entry and the command that works on it" || bad "no-ask: $flags"

# each table of moves: its rows are whole, and each heading is a rule
out=$(python3 - "$DC" <<'PY'
import glob, os, re, sys
dc = sys.argv[1]; sys.path.insert(0, f"{dc}/files/scripts")
import cadence_rule as CR
numbers = [r.number for r in CR.parse(open(f"{dc}/files/docs/cadence.md", encoding="utf-8").read())[1]]
tables = sorted(glob.glob(f"{dc}/docs/plans/rule-moves/TD-*.md"))
if not tables:
    print("no table of moves")
for t in tables:
    name, text = os.path.basename(t), open(t, encoding="utf-8").read()
    heads = re.findall(r"(?m)^### §([0-9A]+(?:\.[0-9]+)+)$", text)
    if not heads or len(set(heads)) != len(heads) or set(heads) - set(numbers):
        print(f"{name}: a heading twice, or that names no rule: {sorted(set(heads) - set(numbers))}")
    rows = [l for l in text.splitlines() if l.startswith("|")]
    for l in rows:
        cells = [c.strip() for c in re.split(r"(?<!\\)\|", l)[1:-1]]
        if len(cells) != 2 or not all(cells):
            print(f"{name}: not two filled cells: {l}")
PY
)
[ -z "$out" ] && ok "each table of moves is whole" || bad "$out"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
