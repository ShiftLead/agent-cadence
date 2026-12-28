<!-- SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/docs/procedures/attention.md
     Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR. -->

# Attention — machine-wide report

Answer "what needs the user's attention across all repos on this machine?" in one shot.
Thin wrapper around the report mode of the synced nudge script — never reimplement its
parsing, ordering, or roster reading (spec: cadence.md §Machine scope).

**Running it (TD-093):** this file is the procedure, and any agent runs it by reading it and following it. Claude Code also has it as a skill — `/attention`, `/attention all`, `/attention <repo>`, each with `fetch` or `remote` added — whose `SKILL.md` only points here, and so do Codex (`$attention`) and Gemini CLI, from the same pointer under `.agents/skills/` (TD-127); a tool with no skills needs nothing installed. Asked for *fetch* or *remote*, add that flag below.

## Run

```bash
python3 scripts/nudge_user_attention.py --report --own-board "$(git rev-parse --show-toplevel)/docs/user_attention.md"  # /attention
python3 scripts/nudge_user_attention.py --report                    # /attention all
python3 scripts/nudge_user_attention.py --report --repo <name>      # /attention <repo>
python3 scripts/check_tmp.py --report                               # every form: this machine's temp filesystems (TD-154)
```

**Where what needs the person is** depends on the repo (cadence.md §3.3): in a moved one, whose ledger declares `Ledgerboard: 4`, on its ledger's entries alone, its board holding notes; in any other on its board, and on the ledger where no item asks it. The report reads both kinds, and so does what follows.

**Which repos are shown in full (TD-146):** with no argument, this repo's ledger and board — the one under
the session's checkout; in a constellation's sibling (§9.12), name the home's board instead — in
full, and every other roster repo folded to one line: its open and due counts, its most
overdue item's age and how many on its ledger wait on the person, plus any line saying the row could not be read (a missing roster path, an
unreadable board or setting, a failed fetch), so nothing elsewhere is hidden, only folded; its
sweep, size and archive warnings wait for its own view. A repo with no board, no ledger and not on
the roster gets every board in full. *all* is every board in full; a repo's name (as the report's
`==` headings print it, or its path where two roster repos share a name) shows that repo in full
and folds the rest, and a name that matches none, or more than one, exits 2 saying which. The
header line counts every board either way. `--json` refuses `--own-board` and `--repo`: a tool
reading the boards gets every one in full — the director's view stays machine-wide.

Run the current repo's synced copy (any consumer's copy is the same file — that's what
SYNC means). For *fetch*, add `--fetch`: serial, hang-proofed origin fetches
that compare each local board with its `origin/<default>` copy three ways (local, origin,
their merge-base — TD-030). A clone that is merely **behind** (local board untouched,
origin's moved — a service-account append, or another machine's push) has its board read
from origin and its header tagged `— showing origin/<default>`; local-only edits and
two-sided divergence keep reading the local file and say which. Plus a per-repo
cadence-staleness line when a repo's agent-cadence pin lacks upstream's latest payload commit
(the cure: an `agent-cadence bump` PR), or the repo still carries a sync lock and no pin (the
cure: `sync.sh --pin`) — so a behind repo names itself in the fetch view.

For *remote*, add `--remote` instead (it implies `--fetch`): after the local
sections, a labeled remote tier lists boards discovered on GitHub (gh CLI) and on any GitLab host
`remote_repos.txt` names (glab CLI, TD-110) in repos no
local row covers — repos living only on other machines. Pushed state only; archived
repos are skipped; discovery scans the authenticated user + orgs unless
`remote_repos.txt` in the machine-scope directory (`$AGENT_CADENCE_REG_DIR`, else `${XDG_CONFIG_HOME:-~/.config}/agent-cadence`) narrows it (one `owner`,
`owner/repo` or `host/owner/repo` per line, `gitlab.com/<group>` or a bare `gitlab.com` for GitLab, cadence.md §9.5;
empty/missing = scan all of GitHub). Every failure mode (gh or glab missing,
unauthenticated, per-repo 403/5xx, truncated listing, budget exhaustion) degrades to a
⚠ note in the tier — surface those notes; absence of a note is the coverage claim.
A moved repo (`Ledgerboard: 4`) found there has what waits on the person on its ledger printed as in its own
report, with or without a board (TD-434). Each entry is a call, so the ledgers come after every board, the smallest first,
inside the same budget (`ATTENTION_GH_BUDGET`, default 60 s); a *ledger not read* line names each one the
budget or a failure left out, and says how much of a ledger was not read.

**What waits on the person on the ledger (TD-393, cadence.md §3.9.1):** under each repo's board, its open
entries' questions and steps, read by `ledger_needs.py` through ledgerboard's `person_needs()` from the
ledger at origin's default branch as last fetched. In a moved repo (`Ledgerboard: 4`) that is the whole of it:
what has a due day first, then by priority, each with its answers and context; how many the person put off
with *Not yet*, and the next day one asks again; the answers waiting for a session; the files waiting for a
number. Its board holds notes, a repo with none is not warned of, and its sweep stamps are the ledger's. In any
other repo only a question that no open board item asks is listed, since the item is the one place to answer it.
`--json` has all of it per repo, as `ledger`: `needs` (each record, with `covered_by` naming the item that asks
it), `unnumbered`, `moved`, `source` and `problem`. A *ledger not read* line means what waits there is not known:
say so, and never read it as nothing waiting.

## Present

The **temp filesystem** lines from `check_tmp.py --report` go after the boards. It always gives a line of inode and space use for `/tmp`, which every session on this machine shares, and a second for the session's own temp directory where that is on another filesystem, as in ShiftLead (TD-423). For each past 80% it first reaps the user's own known leftovers (cadence.md §3.9.6) and says so, then adds the largest directories in each directory there and the cleanups. Show the reaped line as it is, and the cleanups as commands for the person to run, and never run one yourself: `/tmp` is shared, and the files may be other sessions'.

A **your cadence layers** section at the end names one of your own layers (cadence.md §9.18) whose layer file has an uncommitted edit, or whose clone has a commit not pushed. That edit is on this machine alone, so say to commit and push it in that repo. The same section says when the last memory harvest (its `Harvested:` stamp in the layer file, cadence.md §7.13) is over a month old: offer `/memory-harvest`, which the person starts in any cadence repo. *harvest stamp not read* there means the stamp's age is not known: cure the reason the line gives.

Lead with the report's own header line (N boards, M open items, K due/overdue) as the
TL;DR (with the count waiting *on the ledger*, all there is for a moved repo), then the per-repo sections; a folded repo's line is offered as `/attention <repo>`. The report is already ordered (decided items first —
they wait on a session, not the user — then overdue-most-first, dated soonest-first,
undated; then `watch` items, then `fyi` last — TD-039) — do not re-sort or re-derive tags.
In a moved repo the order is due day, then priority, and nothing there is tagged *ledger it*. On a board, an item tagged *ledger it* is overdue `escalate-overdue-days` or more (cadence.md §9.18, default 14): offer to ledger it and close it here.
What the person decides from is, for a question on the ledger, its Answers, Context, Recommended and Caveats, printed under it: show them as written. For a board item it is the detail block (the indented lines the report prints under it, `detail` in `--json` —
TD-084): when they turn to an item, show its Context, Question,
Caveats and Recommended as written rather than summarising them away. An item that asks for a
decision without one is worth offering to have its session fill in (cadence.md §3.3).

**When the user answers a question or a step in a moved repo**, and they started and drive this session, write their answer
in that repo with `scripts/ledger.py answer TD-n "<label>"`: one of its answers, `Done` for a step, `Works` or `Not right: <what>`
for a look, or their own words. `"Not yet"` puts it off, `--until <date>` to a day they name; there is no snooze and no
reply. An answer that does not lift waits on the entry for a session (cadence.md §3.5.8). It is a change to that repo's ledger, so it
takes a branch and a pull request. The command is refused in any session but the person's own: never work around that.

**In any other repo**, when the user answers, replies to, snoozes, re-dates or closes an item here, make the edit with one of these,
never by hand-editing the item's file (the item's id is in `--report --json`):

- `scripts/board_edit.py decide --board <board> --id <id> --answer "<label>"`: their answer; one in their own words, none of the item's `Answers:`, also takes `--own-words`
- `scripts/board_edit.py reply --board <board> --id <id> --text "<words>"`: their words, which decide nothing unless they begin with a form's head and its colon (`Hold: …`): then they are the decide (cadence.md §3.5.5)
- `scripts/board_edit.py snooze --board <board> --id <id> --to <date>`: hides the item until then and keeps its `Due:`
- `scripts/board_edit.py due --board <board> --id <id> --to <date>`: moves the `Due:`
- `scripts/board_edit.py done --board <board> --id <id> --why "<why>"`: closes it

`board_edit.py` refuses an item that is no longer open and commits under cadence.md §4's tool-made-edit carve-out. A `decide` or a
`reply` on a board whose `People:` line names more than one person, or none, also takes `--by <who answered>`; a new item is
`board_edit.py add`. An item `--report --json` marks `hidden: true` was snoozed and is not listed to the person until its
`Hide until:` date. An item's
`Answers:` are the choices to offer; the user may answer in their own words. Surface any ⚠ lines
(unreadable/missing boards, fetch skips) rather than smoothing
them over.

## No registry on this machine

The report degrades to the current repo's ledger and board by itself; say that's what happened.
Offer — never do unasked — to create `repos.txt` in the machine-scope directory: `$AGENT_CADENCE_REG_DIR` when it is set (an isolated run — never the real one then), else `${XDG_CONFIG_HOME:-~/.config}/agent-cadence` (cadence.md §9).
The registry is append-only and nothing auto-cleans it, so the seed algorithm is pinned
and conservative:

- Seed with exactly ONE line: the **current repo's** canonicalized main-checkout root
  (`git rev-parse --git-common-dir` → parent dir → `realpath` — same resolution as
  `agent-cadence adopt`; spec: cadence.md §Machine scope).
- You may *mention* other candidate repos you happen to know of, but each one is added
  only on the user's explicit per-path confirmation AND after verifying on disk that the
  path exists, is a git repo, and resolves to a main checkout — never from session
  memory alone.
- The normal registration path is `agent-cadence adopt` (or `sync.sh --pin`) on a repo on this
  machine; hand-seeding is the exception for repos adopted by hand.

## Cross-machine questions

Offer `--report --fetch`, with the machine-scope caveat (same as [stranded-work.md](stranded-work.md)): a
behind clone's row already shows origin's board, and a ledger is always read at origin's default branch as last fetched, but **un-pushed edits on another
machine are invisible** to every view. `--remote` shows a repo found only there as pushed: a moved one's ledger, any other's board alone. A "board DIFFERS from origin" line is the cue to
pull (or push) before trusting that row; "showing origin/<default>" means the row is
ahead of the local file, and a pull will make the file match what was reported.

## Bounds

Read-only by default — the report path makes no writes. The only writes this procedure may
ever make are registry creation/append under the explicit opt-in above. Answering a question, checking items
off, snoozing (`Hide until:`), re-dating (`Due:`), and any other board edits are user-directed
follow-ups, not part of the report.
