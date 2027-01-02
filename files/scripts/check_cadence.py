#!/usr/bin/env python3
# SYNCED FILE — canonical copy: ShiftLead/agent-cadence files/scripts/check_cadence.py
# Edit it there: a repo runs it from its pinned agent-cadence (`agent-cadence path`), and a fix reaches it by a bump PR.
"""The cadence check: did a PR follow cadence.md §1–§5? One row per rule, read from git and the forge (scripts/forge.py).

A DETECTOR, never a gate (cadence.md §7): it is not wired into a hook and blocks
nothing. Three callers run the same code — the working session before it merges
(docs/procedures/cadence.md, the /cadence skill), an orchestrator after a worker reports a PR done, and the
weekly /stranded-work sweep over the window (`--since 7d`), which is the backstop
for the two that were skipped.

    check_cadence.py --pr N          one PR, open or merged
    check_cadence.py --branch NAME   the PR whose head is NAME (a worker's worktree branch)
    check_cadence.py --since 7d      every PR merged in the window (also 24h, 2w, or YYYY-MM-DD)
    --json                           machine form: {"prs": [{"pr", "url", "rows", "verdict"}], "verdict"}
                                     (run verdict pass | fail | unknown | none — one per exit
                                     code 0 | 1 | 3 | 2; none = an empty --since window), and
                                     "layers" when this machine sets any (TD-126)
    --pr N --trailers FILE           also hand the merge what the gate saw (TD-231, TD-177's design,
                                     docs/plans/2026-10-31-merged-by-trailer.md): see "The gate file"
    --pr N --structural              only the rows that need no precheck — pr, review, base, ledger,
                                     board, gates, sources, person, reach (TD-244): run it before
                                     precheck.py, so a fail found in seconds never costs a precheck;
                                     its pass merges nothing (no --trailers, no --since; JSON adds
                                     "structural", the rows it ran)
    --pr N --expect SHA              the head you just pushed (TD-379; --branch takes it too, --since does
                                     not). The forge names a new head seconds after the push, so an open
                                     PR is re-read for up to 30s (PRECHECK_HEAD_WAIT, 0-600) until its
                                     head is SHA; a head that still is not judges no row: the one row is
                                     `head`, unknown, naming both shas, and the run exits 3

The text's first line for a PR names the head its rows judged, short (`PR #12 open at head 90c070b —`);
--json holds it whole, as "head_sha".

The gate file (--trailers, --pr only; with --branch or --since a usage error, exit 2). Every run
first empties FILE, then writes it whole (a temporary name, then renamed):

    exit 0       pr <n>
                 expect <sha>                     the head the rows judged, from the PR's one read
                 Review: <model> (<verdict>)      one per `cadence-review:` comment the review row
                                                  lists, in the order posted; <model> is the text
                                                  before the first `·` after the verdict, or
                                                  `unknown` when that is empty, `code` or `docs`
                 Precheck: <sha>                  when the repo sets `precheck` and the head's
                                                  cadence/precheck status reads success
    exit 1 or 3  pr <n>, expect <sha>, unverified <exit> <the failing rows' names, comma-separated, or ->
                 (exit 3: the unknown rows), and no Review: or Precheck:
    exit 2       nothing: the PR could not be read, so FILE stays empty and no merge is composed
                 (so too an exit 3 whose one row is `head`: --expect named another head)

The lines are attested, not verified, like the review row they come from (cadence §4.9). A
review row passed by a tool carve-out lists no comments and carries "carve_out" (board-edit, board-append, lift,
decide-lift, gate-sweep-lifts, queue-edit, person-write or unnumbered) in --json. The check stays a reader: it merges nothing.

The person's cadence layers on this machine (cadence_layer.py, cadence.md §9.18) are reported
after the rows — one line, which layers and what each changes by § — and never move a verdict:
they are the rules the session ran under, not a rule a PR broke.

With `forge = "none"` (no PR API, TD-105) there are no PRs: --pr and --branch exit 2 saying
so, and --since audits every commit on the default branch, the review line read from its body.

Rows (status pass | fail | na | unknown — `unknown` is evidence gh could not give,
never a fake pass):

    pr        the PR exists; when merged, the merge commit has one parent (squash is
              inferred from that — GitHub records no merge method)
    review    a `cadence-review:` comment (format below) exists, the latest one is not
              BLOCK, and — for a merged PR — it was created AND last edited before the
              merge. The row NAMES the first such comment (the review); a later one
              (before the merge) is listed after it, never read as the review — an author's follow-up
              `FIXED · <own model>` is not who reviewed (TD-076). A standing BLOCK is
              the one thing a later comment decides. A `cadence-review:` line whose
              verdict is not SHIP, FIXED or BLOCK (`CLEAN`) is never read as a review:
              alone, the row fails naming its word; beside a review, it is listed as
              not read (TD-116). Self-attested: the session that
              ran the review also posts the comment, so this row proves the ritual was
              recorded, not that it was honest. Weigh it accordingly.
              A merged PR whose only review comments came AFTER the merge still fails
              — nothing a session does later changes that — but the row carries
              `"acknowledged": true` (text: `acknowledged`): the late review is on
              record and there is nothing left to do — as self-attested as any review
              comment, and a late BLOCK is a plain fail, never acknowledged. A caller that acts on a repeated
              fail skips an acknowledged one (cadence §4.9).
              A tool-made board PR (cadence §4.5, TD-083) passes with no comment:
              its title is a board edit's fixed message (ledgerboard's subject_kind), it
              touches the board alone, and its one commit — merged, a single-parent
              landed commit of a PR its forge says carried one commit (TD-224); open,
              the only commit past the default branch — is the one-item edit the direct audit's board-edit class
              accepts, read from this clone; unreadable, the row asks for a review.
              A tool-made board append by a PR of its own (cadence §4.4, TD-237; class
              `board-append`) passes the same way: its title is ledgerboard's `append`
              subject (or a legacy form), it touches the board alone, and its one commit
              is the append the direct audit's board-append class accepts, with no
              appended item a gate's answer (a Decided: on an item whose Context names a
              gate — a decide lift's, below).
              A tool-made rank PR (cadence §2.4, TD-119; class `queue-edit`) passes the
              same way: its title is a `queue: rank|join|prune TD-… (<tool>)` subject
              (subject_kind `queue`), it and its one commit change the rank file
              (docs/technical_debt_rank.yml; docs/ledger/rank.yml in a split ledger,
              TD-170) alone, every changed line is `TD-NNN: <key>`
              (a `#` comment too where the commit creates the file), and the file it
              leaves has no ⚠ flag. A PR touching anything else needs its review.
              A PR that answers a gate item (an item whose Context names a gate gains
              a Decided:) is judged by ledgerboard's lift_pr_verdict (v2.4, TD-218),
              never the board-edit carve-out: a decide lift — one commit under the
              board's decide subject, a v3 board whose base has People:, a board change of
              one item, a `decide` whose Context names one entry and one gate and
              that was not answered before (a Decided: whose text the base board's
              `Not answers:` line lists is no answer, v4.0, unless the new
              one's text is listed too), the edit_item() answer (a delegate's only
              where the board's Delegates: covers it) and the ledger
              decide_lift() writes, its Log date within a day
              of the PR's opening and not after the merge, and its Decided: date from a day before the
              opening to a day after the merge — passes with no comment; any other
              takes review, the row naming why. For another repo's entry the lift is
              the board's answer alone, its person and the answerer on People:. As a
              direct commit such an answer fails the audit below (cadence §4.6.2).
              A PR titled with ledgerboard's lift subject, `<tool>: lift decision (<p>)
              on TD-n (session n/a)`, is judged by ledger_lift_verdict (v3.3, TD-262),
              which recomputes the lift over the base and head trees and never trusts
              the title (cadence §4.6.3). It passes with no comment, class `lift`,
              when it is one commit on a v3 board whose base declares People:; the
              entry is open at both ends, its file byte-equal to lift_gate()'s lift of
              that gate by the gate's person, on People:; its one new `gate lifted …
              answer` Log line is dated from a day before the opening to a day after
              it, and not after the merge; no open item on this board still asks the
              gate for this entry and no other gated one (that is the decide lift's);
              each decided item that covered the gate for this entry
              alone, its Decided: the gate's person's, is closed
              `— lifted` as edit_item() writes it, its Closed: from a day before the
              opening to a day after the merge, and with no such item the board is
              unchanged; no delegate wrote the lift or the answer;
              ledgerboard's tripwire flags nothing; and no other path changes. Any other
              PR under that title takes review, the row naming why.
              A PR titled `ledger: gate sweep <date> — <n> gates lifted` is judged by
              sweep_lifts_verdict (v4.0, TD-384), which recomputes each lift over the
              base and head trees (cadence §4.6.4). It passes with no comment, class
              `gate-sweep-lifts`, when it is one commit that changes open entries' files
              alone, each byte-equal to lift_gate()'s lifts of the `until` and `event`
              gates its new Log lines name, dated within a day of the opening, its
              subject counting them; and, open, when the PR's title is that subject and
              no file changes in its mode or in bytes a reader does not see (a carriage
              return). While it is open, each event's check is also run again,
              as event_checks.py runs it, on the gate as the base holds it: one that does
              not read passed takes review, the row naming the gate. So does one whose
              gate or section the default branch has changed since the base, and a host-log
              one whose evidence is not the Log line's, or that this host does not answer
              (host-log.toml, or --host-config's file). A decision, any other change or a second commit takes
              review. Merged, the verdict alone judges it.
              A board holding a line break other than a newline (`\\u2028`, a form feed)
              is never a carve-out's.
              In a moved repo, one whose ledger declares `Ledgerboard: 4` at the PR's base
              (TD-395), the board edit, append, decide lift and lift above pass nothing, and one
              verdict stands in their place, class `person-write`: a PR titled `<tool>: person
              <action> <args> (session n/a)` is judged by person_pr_verdict (v4.0), which makes
              the write again from the base and compares every file. It passes with no comment
              when it is one commit, its subject the title, that is an answer, a question (with
              or without the mark a stage's ends in, v4.2, TD-429), a step, an entry filed
              with one, an answer whose asker is gone, a *Not yet*, a **Done…**, a
              **Back to design…**, the archive made for a person's
              answer or a design's last part, a number given, or the sweep's own entry or its
              closing of old notes, dated within a day of the opening, and nothing else. Any
              other PR under that title takes review, the row naming why: a question that lets a
              covered part go or stands under a `Scope:`, and a delegate's answer the base's
              grants do not cover, among them. The rank file's and the sweep's lifts stay.
              There too a PR of one commit that is an `unnumbered` one of the direct audit's
              (below) passes, class `unnumbered`, whatever its title (TD-396).
    ci        every check run — and, on GitHub, every commit status (TD-117) — on the
              head commit either succeeded or was SKIPPED by
              the workflow, and at least one actually ran. A skip never fails the row
              — a job gated off on purpose must not block a merge — but it is named
              rather than counted green, because "not red" is not "ran". (na: none
              configured; unknown: the head is gone, as it is on old merged PRs once
              the branch was auto-deleted, OR every check was skipped, which is no
              evidence either way and must never read as a pass). An OPEN PR with no
              check run listed is `na` only when nothing says one is coming (TD-079):
              a workflow run already registered for the head commit, or a PR updated
              within CI_REGISTER_GRACE seconds in a repo with an active workflow, is
              unknown — the seconds after a push look exactly like "no CI here", and
              a caller that merges on exit 0 would merge ahead of CI. Re-run.
              With `precheck` set (docs/cadence.toml, TD-117), an OPEN PR whose head
              carries no `cadence/precheck` status is unknown, whatever else ran: run
              scripts/precheck.py --pr N (cadence §4.12). So is one whose base branch
              requires that status alone, `precheck` set or not (TD-426).
              A precheck status that carries `[lint-change +<a> -<r> fn <m>]` has it
              repeated here: a commit's `Lint-change:` trailer let more pass the lint
              (codes recorded and no longer recorded, changed functions with a
              recorded missing hint), so read its reason (TD-331).
              On an OPEN PR a ⚠ names a repo with no `precheck` and each tracked
              workflow under .github/workflows/ that runs on every pull_request or
              push to the default branch (cadence §4.12.11), never the verdict. So
              does a repo whose [lint] names a set (cadence §4.12.13) while the text
              `lint.py` is in none of the `precheck` command, a tracked file it names,
              and the root's pyproject.toml, package.json and Makefile (TD-335). The
              fork-only form is not one (cadence §4.12.3): every job's `if:` requires
              a head repo other than the base,
              `github.event.pull_request.head.repo.full_name != github.repository`,
              alone, or `||` a `github.event_name == '<another event>'`, or `&&` a
              plain comparison that narrows it. A parenthesised term, or a condition
              that wraps onto another line or holds a `#`, reads as not fork-only.
              A token that cannot read check runs (403; cadence §4.12.12): the row
              judges on the commit statuses alone, saying so, only when `precheck` is
              set, its status is on the head, and no workflow at the PR's head (one
              the PR adds counts) may post a check run there. Every event may, a new
              one included, but for workflow_dispatch, schedule, workflow_call and a
              tag-only push; a push whose `branches` are only the default branch's
              literal name, with no `branches-ignore` or tag filter, when the PR's
              head is another branch, origin/<default> is here and the head is not
              already on it; and a pull_request of a fork-only workflow on a PR the
              forge says is not a fork's. Triggers it cannot read, or a head this
              clone does not hold: unknown, naming why. A 403 from a rate limit, a 404
              and a 422 stay unreadable.
    base      the PR's base is the default branch (cadence §1, §9 "Default-branch rule").
              A PR on another branch is the wrong-base stack of §1: merged, its work
              is on that branch and not on the default — the `worktree` row sees that
              only while a worktree is on the head branch, and only as "not landed".
              A deliberate stack passes when the PR body has a line starting
              `cadence-stack:` (say why); the row then names what it waits on.
              Closed unmerged: na. No clone: na (the default is read from origin);
              no origin/<default> to read: unknown, never an assumed `main`.
    ledger    a TD-NNN named in the PR TITLE means the PR touches the ledger or the
              archive (status line, new entry, or the move to the archive) — except
              under a rank write's `queue:` subject on a PR touching the rank file
              alone, whose ids are the entries it orders, not work on them (na;
              TD-119). And a PR
              that edits the ledger — title or no title — gets `ledger.py --check
              --since` run on that edit (TD-073): the ledger at the PR's head against
              its merge-base with the default branch (merged: the merge commit against
              its parent). A bad field in an entry THIS PR changed or added fails the
              row with the flag's text; a ledger that was never clean does not; an entry
              deleted, open (TD-499) or archived (TD-179), fails it, named; and
              a v2 entry file an OPEN PR changed that is not in canonical form fails
              it, naming `ledger.py fmt TD-n` (TD-201; a merged one is not judged on
              form, so the --since sweep does not fail PRs merged before the rule). A
              `<repo>#TD-NNN` this machine cannot resolve is named, never a fail (it is
              a fact about the machine's roster, or about this repo's pin where that ledger
              is in a newer format, TD-455). Commits not in this clone, or no
              `ledger.py` beside this script: not checked, and the row says so.
              On an OPEN PR that touches the ledger or archive, its new ids (in its
              head's ledger and archive, not in its merge-base's — an archive move is
              not new) are judged too (TD-124, cadence §2.10.2): a new id main holds, or
              another open PR also adds as new (less what the two heads share: a
              stack, or two PRs stacked on one parent), fails, named; an open PR it could not read is a ⚠ in the
              row, and so is a new id above LAST on origin's cadence/ledger-ids — an id
              nobody handed out. The PR read is ledger_next_id.py's read_prs.
              A v2 ledger (docs/ledger/, TD-160) is read the same way: its README and
              TD-NNN.md files are the ledger's paths (its rank.yml is not), each
              commit is read in the layout it has, and a v2 ledger whose files
              disagree (ledgerboard's v2_problems()) fails the row, named.
              An entry the edit adds or changes that waits on the person (Owner:
              person, decision (<who>), an **Answers:** line) with no **Ask:** line
              in its body is a ⚠ in the detail, never a fail (TD-122).
    board     a PR that changes the board (cadence §3.4.1): each item's net change, its file at the
              merge-base (merged: the merge commit's parent) against the head, paired by id. An
              open item must be its base file replayed through snooze, due, reply, decide or done
              (fmt first, where the base file was not in the writers' form); a new one the file
              `add` writes; one the PR both adds and closes its closed file less the Closed: line,
              judged as a new item (TD-275), so open and merged read alike. A close also rewrites
              links: the closed file's own, and each link to it in another item's file, open or
              archived, is accepted as ledgerboard's relink() writes it (TD-346). An item deleted, open or
              archived, fails, unless another file keeps its id (TD-475), or a moved repo takes its
              whole board out with no item open (cadence §3.4.10, TD-486). A file moved out of the
              board is one deleted, though the forge lists it by its new name alone: this row, and
              ledger, gates, sources and person, ask git what went before they answer na. Where the PR's
              commits cannot be found and its list names none of the row's files, the row says it was
              not checked: board, gates and sources read unknown on a PR that touches docs/, na on one
              that does not or that is merged and not in this clone, and ledger only says so. An open
              PR whose `git fetch origin` failed is read the same, for its base may be too old to
              hold the file: board, gates, sources and person give no plain na, board and gates no
              pass (unknown), and reach of a PR that names an entry gives neither. A clone
              with no origin is judged by what it holds (TD-501). Where git has the commits
              and cannot compare them, all five are unknown (TD-485). An item the PR leaves
              alone is never judged, and a People: fault only where the PR touches that line. A
              board still a v2 file at the head fails, split it first (merged: a ⚠), but for a
              pre-split cleanup (TD-277, §3.4.2): the base refused by split_board() and the head
              accepted, closed lines dated and copies of a kept line dropped, an open line's by an
              open one and a closed line's by a closed one, nothing else. A head it still refuses
              passes where fewer duplicates are left (TD-466), saying what it refuses.
              There a commit's day is read in UTC or in its own zone, the line's own Added and Due
              days are no evidence, an exact copy is dropped with no ⚠, and a copy that differs
              is a ⚠ showing both texts where they first part (one whose Decided: differs from the
              kept one's too). On the directory, a file dropped whose id another file keeps passes
              (§3.4.9), with a ⚠ where it alone held an answer, a reply or a detail block. In a moved repo a new open item is a note: `Kind: fyi`, no Due:.
    gates     a PR that touches the ledger or the board: ledgerboard's tripwire() and
              uncovered_decisions() (SPEC *The merge gate's verdicts*, v2.4) over its
              merge-base (merged: its merge commit's parent) and head, this repo's own
              board alone (TD-218). A `decision (<p>)` an open entry loses with no
              answer, reassign or override for it fails; so does one it gains with no
              board item to answer, and a new gate item none of whose answers lifts.
              A lift by another than the gate's person, coverage resting on
              another repo's board, a gate whose person this board's People: does not
              list, and a decision added beside a blocker in flight, which the gate sweep
              defers (TD-295), are a ⚠ (review decides); on a merged PR every
              finding is a ⚠ (the gate is the merge, as TD-201's). The one-time migrate
              commit (`ledger: migrate v<release> (<n> entries)`, the head commit's
              subject) is exempt, and an entry deleted outright is not read here, since only
              one open at both ends is: the ledger row fails it (TD-499). cadence §3.4.3.
              In a moved repo (TD-395) both read the ledger alone and ask for no board item: a
              decision or a step that goes needs `gate applied` on an answer the base held (not
              *Not clear*), `gate found done` on a plain step, or the person's own write; one that
              comes needs its sentence, an answer that lifts and a person the ledger's People:
              lists, and is its entry's only one. A covered part is read through the entry that
              covers it. Where the PR itself writes the answer it ends, the row says how to
              put that right (TD-513). The PR that moves a repo is held to that, keeps every gate its base had,
              and leaves a board that holds notes alone. It fails too for each question, gate,
              entry a question goes by, or `People:`, `Delegates:` or `Not answers:` line the
              default branch has changed since the commit its `Moved from:` names, all of them
              named, and where that commit is neither its base nor behind it (TD-452).
              Merged, it is compared with the commit it merged onto. An open PR that still
              declares less than 4 fails once the default branch declares 4: rebase it. Both
              fetch first; where the fetch fails, or that commit is not here, the row reads
              unknown.
    sources   a PR that touches the ledger or docs/ledger/log-sources.toml: `hostlog.py
              validate` over the head commit, never the working tree. A fault in the file, or
              an open entry's host-log gate whose source no default or profile declares, fails;
              a warning is a ⚠, and on a merged PR every finding is (TD-230). cadence §3.4.4.
    person    an open PR fails that changes docs/ledger/log-sources.toml, the board's Delegates:
              grants or its People: names (their case and order aside), a README.md renamed away
              included, or that changes whether its Delegates: line has a fault, since a faulty
              line grants nothing, or that adds, changes or removes a text of its Not answers:
              line, a first such line included (TD-433; their case, spacing, final period and order
              aside). A Swept: stamp is none of these. Merged: a ⚠. A preamble change
              it cannot read: unknown (TD-230, TD-292). One of these files moved away, in docs/ or
              out of it, is seen though the forge lists it by its new name alone (TD-495). Where the
              PR lists none of them and its commits cannot be found, the row says it was not checked:
              unknown on an open PR that touches docs/, na on one that does not (TD-480); where git
              has the commits and cannot read them, unknown. In a moved
              repo the three lines are the ledger's README.md's, and the PR that moves it fails
              where they differ from what the board's said (TD-395). cadence §3.4.5.
    reach     an open PR fails whose title names a build, an entry `Part of:` a design whose
              review record has a Reach: line, when it changes a file a [far-reaching] glob
              matches, or moves one away (TD-500), and the record's Go by: names nobody on
              the board's People: (a moved repo's ledger's). The globs, the record, the board and
              the build's entry (where the base has it) are read at the merge-base. A record with
              no Reach: line is not checked; with no People: line the name cannot be checked:
              unknown while open. Merged: a ⚠ (TD-290). cadence §3.4.7.
    worktree  a merged PR's local worktree is gone or reapable (clean including
              untracked, and landed by the §1 scoped diff); it is normal for it to
              still exist until the anchor's next pull, so existing is not the fault
              — dirty or unlanded is. Open or closed-unmerged PR: na. Not this
              machine's branch (no local `refs/heads/<branch>`): na — a worktree on
              another machine is out of this row's sight, never a pass.
    pushed    an open PR's local branch has no commits origin lacks (§3: unpushed
              work is invisible to every other machine)
    deploy    if the consumer ships an executable `scripts/cadence_deploy_check.sh`
              (adapt per repo, cadence §5) it is run as `<script> <pr> <sha>`; exit
              0 pass, 1 fail, 2 na, anything else unknown. Absent: na. The hook on
              disk is compared with origin/<default>'s (fetched): when origin has
              changed the hook since this checkout's merge-base with it and the disk
              copy is missing or differs, the row answers unknown, never na or a
              stale hook's verdict (TD-076). Otherwise the checkout runs its own — a
              branch that adds, edits or removes the hook is judged as it stands, behind
              or not. No origin/<default> to read: the disk copy, as before.

With --since, a second section audits the window's direct commits (TD-040, cadence §4
"The carve-outs' audit"): every first-parent commit on the default branch (cadence §9
"Default-branch rule") that no PR made — not a listed PR's merge commit, no `(#N)` subject
suffix, not the root — classified as

    stamp         only Swept:/Swept-deep: lines in the board's docs/user_attention/README.md
    board-append  new open item files directly in docs/user_attention/, each with a Due: and no detail
                  block, nothing else changed (ledgerboard v3.0, TD-263)
    board-edit    one item's file changed in place, or moved into archive/<YYYY-MM>/ by its close — its
                  Due:, Hide until:, Decided:, Closed: or a reply — under board_edit.py's fixed message naming
                  its id (ledgerboard's subject() writes it, subject_kind() and subject_id() read it) — but
                  never an answer to a gate item (its Context names a gate), which lands by PR only (TD-218, (d))
    unnumbered    in a moved repo (its ledger declares `Ledgerboard: 4`; TD-396), in place of board-append, which
                  fails there: new files in docs/ledger/unnumbered/ and nothing else, each byte for byte what
                  `ledger.py new --unnumbered` writes, with no Scope: and no HTML comment (either takes a reviewed PR). There a stamp is one in the ledger's
                  README.md too
    board-v2      a write to a board still a v2 file (docs/user_attention.md), before its split: not replayed,
                  a ⚠, never a fail
    reviewed      forge = "none" only (TD-105): the commit's body carries a cadence-review:
                  line (REVIEW_RE's grammar, the last if several) — there are no PRs, so the
                  squash commit holds the §4.9 evidence; a BLOCK there is a fail
    fail          anything else: landed without review (the files it touched are named)

A fail there fails the run (exit 1); a window with direct commits and no PRs is not
empty. JSON: "direct": {"ref", "status", "detail", "commits": [{"sha", "subject",
"class", "status", "detail"}]}, or null with no clone to read. "acknowledged": the
numbers of the PRs whose every fail is an acknowledged one (present when there are any).

And a third, *merged outside step 5* (TD-234, cadence §4.2): the window's merged PRs whose squash
commit carries no `Merged-by:`, judged only after the first commit on the default branch with a
non-empty one (read by git's trailer parser, `%(trailers:key=Merged-by,valueonly)`); a PR passed
by a tool carve-out listed apart, a merge commit not on that history here counted as unreadable.
A detector: it never moves the verdict or the exit. JSON: "merged_outside" (the PR numbers) and
"outside": {"ref", "cutoff", "listed", "tool", "unreadable", "before"}, or null with no clone.

Exit: 0 every row pass or na; 1 any fail; 2 nothing could be checked (no gh, a gh
error, a PR whose changed files could not all be read, no PR, or an empty window); 3 no fail, but at least one row is `unknown` (CI
still running, check runs or comments unreadable, a `--since` window truncated or
with a PR whose changed files could not all be read) —
LOOK before merging, it is not a pass. `unknown` rows never turn a 0 into a 1, and
never leave it a 0 either: a caller that merges on exit 0 must not merge on no evidence.

The review comment (writer: docs/procedures/cadence.md; reader: REVIEW_RE below — a parity
pair, cadence §7) has a machine-readable line, written first:

    cadence-review: SHIP | FIXED | BLOCK · <reviewer model> · <code|docs> · <n> findings

and the findings in prose after it. A reviewer on the author's own model is `<model> (its author's model)`
there (cadence §4.9, TD-464), which the row and the gate file's `Review:` line print as written. The check reads that line on any line of the
comment, the last one if there are several, so a report that ends with its verdict
counts (TD-087). SHIP: merge, any findings minor and fixed first; FIXED: findings were
fixed before merge; BLOCK: do not merge. Posted on the PR by the session (docs/procedures/cadence.md gives the command),
never edited afterwards (an edit after the merge fails the row). A review done after
the merge is posted the same way, and says so: it acknowledges the fail, it never
clears it.

Out of scope, deliberately: cadence §3's board rule and §4's auto-merge threshold
are judgements git cannot settle; §2 numbering collisions surface as CI or merge
conflicts already.

Stdlib only. Never prompts. Works from the anchor checkout, a worktree, or a
directory with no clone at all (then base/worktree/pushed/deploy are na).
"""

from __future__ import annotations

import argparse
import datetime as dt
import functools
import io
import itertools
import json
import os
import re
import subprocess
import sys
import time
from collections.abc import Callable, Iterable, Mapping
from concurrent.futures import ThreadPoolExecutor
from types import ModuleType
from typing import TYPE_CHECKING, Any, Literal

if TYPE_CHECKING:
    from ledgerboard import Board, BoardItem

REVIEW_RE = re.compile(
    r"^\s*cadence-review:\s*(?P<verdict>SHIP|FIXED|BLOCK)\b(?P<rest>.*)$", re.IGNORECASE
)
# Any `cadence-review:` line, whatever its verdict: one REVIEW_RE refuses is never read as a
# review, but the row says so rather than reporting no review at all (TD-116, shiftlead#1698's
# two `CLEAN` comments).
ODD_REVIEW_RE = re.compile(r"^\s*cadence-review:\s*(?P<word>[^\s·]*)", re.IGNORECASE)
STACK_RE = re.compile(r"^\s*cadence-stack:(.*)$", re.IGNORECASE | re.MULTILINE)
LEDGER_FILES = ("docs/technical_debt.md", "docs/technical_debt_archive.md")
# A v2 ledger (TD-160): one docs/ledger/TD-NNN.md per entry, archive/ for the archived, README.md the
# preamble. Its rank file (docs/ledger/rank.yml) is not ledger text, as v1's is not.
# with the id's shape, which entry_id.py holds; a file with no number yet is a moved repo's (TD-396)
LEDGER_V2_RE = r"docs/ledger/(?:README\.md|(?:archive/)?{}\.md|unnumbered/[^/]+)"
ARCHIVE_LOST = "⚠ the archive lost "   # ledger.archive_loss_flags()'s error, which the row names first (TD-179)
OPEN_LOST = "⚠ the ledger lost "   # ledger.open_loss_flags()'s, an open entry deleted, named with it (TD-499)
LEFT_BEHIND = "⚠ left behind: "   # ledger.left_behind_flags()'s, each of which the row names (TD-457)


def ledger_touched(files: list[str] | None) -> list[str]:
    """The ledger paths among a PR's files: v1's two files, or a v2 ledger's README and entry files, those with
    no number yet among them."""
    v2 = LEDGER_V2_RE.format(_ids().ID)
    return [p for p in files or [] if p in LEDGER_FILES or re.fullmatch(v2, p)]


def ledger_path(path: str) -> bool:
    """Whether a repo path is the ledger's: one of ledger_touched()'s, or any other file under LEDGER_DIR."""
    return path.startswith(LEDGER_DIR + "/") or bool(ledger_touched([path]))


def ledger_pair_at(L: ModuleType, root: str, ref: str) -> tuple[str | None, str, str, tuple[str, str]]:
    """(ledger text, archive text, why not, (ledger path, archive path)) at ``ref``, in whichever layout
    it has there (ledger.py's layout_at()): text None when there is no ledger at ref, why a v2 ledger's
    damage (v2_problems()). Raises Unreadable where git cannot list ``docs/`` at ref, or lists a ledger file it cannot
    read, so that no caller takes that for a ledger that is not there (TD-479)."""
    from pathlib import Path
    io = L.git_io(Path(root), ref, "docs")
    if io is None:
        raise Unreadable(f"git cannot list docs/ at {ref}")
    rel, arel = L.layout_at(LEDGER_FILES[0], LEDGER_FILES[1], io)
    if lost := L.why_lost(rel, arel, io, ref):
        raise Unreadable(lost)
    text, arch = L.read_pair(rel, arel, io)
    names = (rel, arel or f"{rel}/{L.LB.LEDGER_ARCHIVE}")
    return text, arch, L.v2_unread(rel, io) if text is not None else "", names
DEPLOY_HOOK = os.path.join("scripts", "cadence_deploy_check.sh")


class GhError(Exception):
    pass


def run(cmd: list[str], cwd: str | None = None, env: Mapping[str, str] | None = None, errors: str = "strict",
        newline: str | None = None) -> str:
    """What `cmd` prints. ``errors`` and ``newline`` are open()'s: by default a carriage return is read as a newline, and
    ``newline=""`` keeps it."""
    try:
        p = subprocess.run(cmd, cwd=cwd, capture_output=True, timeout=60, check=False, env=env)
    except FileNotFoundError:
        raise GhError(f"{cmd[0]} not installed") from None
    except subprocess.TimeoutExpired:
        raise GhError(f"{cmd[0]} timed out") from None
    if p.returncode != 0:
        said = (p.stderr or p.stdout).decode(errors="replace").strip()
        raise GhError(said.splitlines()[-1] if said else f"{cmd[0]} failed")
    return io.TextIOWrapper(io.BytesIO(p.stdout), errors=errors, newline=newline).read()


# The forge adapter (TD-103): every question to the forge goes through scripts/forge.py,
# installed beside this script. Imported in main(), so a missing copy is "cannot check".
F: Any = None
FORGE: Any = None   # the backend for this run
HOST_CONFIG: str | None = None   # --host-config: the host file a sweep's lifts are read again by; None: this machine's


def parse_ts(s: str | None) -> dt.datetime | None:
    if not s:
        return None
    return dt.datetime.fromisoformat(s.replace("Z", "+00:00"))


# "Never prompts" (module docstring) includes the network: a fetch against an https
# remote with no cached credential would otherwise ask on the terminal, and an ssh one
# would ask for a passphrase — hang-proofed the way nudge_user_attention.py's fetch is.
GIT_ENV = {
    **os.environ,
    "GIT_TERMINAL_PROMPT": "0",
    "GIT_SSH_COMMAND": "ssh -o BatchMode=yes -o ConnectTimeout=5",
}


NAMING = ("rev-parse", "symbolic-ref", "config", "remote", "status", "worktree")   # the git commands that answer with a path or a branch's name


def git(args: list[str], cwd: str | None = None) -> str | None:
    # A path or a branch's name need not be UTF-8 (TD-551, TD-555), nor a file's, which `-z` is given here only to list (TD-553).
    # Each is read as it is, a carriage return in it too: a name changed here is no file's when it is given back to git, and
    # git finds no difference in a file that is not there (TD-556). A file's text stays strict, since _show() tells by it
    # what is no text, and has its newlines read as open() reads them.
    named = args[0] in NAMING or "-z" in args
    try:
        return run(["git", *args], cwd=cwd, env=GIT_ENV, errors="surrogateescape" if named else "strict",
                   newline="" if named else None)
    except GhError:
        return None


def repo_root() -> str | None:
    top = git(["rev-parse", "--show-toplevel"])
    return top.strip() if top else None


def load_forge(root: str | None) -> str | None:
    """The backend for root, or the reason there is none: the TD-098 "PRs not checked"
    line for a forge the cadence cannot read yet, or forge.py missing beside this script."""
    global F, FORGE
    try:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import forge as F
    except Exception as e:  # noqa: BLE001 — no adapter, no PR reads
        return f"PRs not checked: scripts/forge.py could not be imported ({type(e).__name__}: {e})"
    if F.setting(root or ".") == "none":   # TD-105: no PRs; --since reads the commit log
        FORGE = F.NoForge()
        return None
    try:
        FORGE = F.backend(root or ".")
    except F.ForgeUnreadable as e:
        return str(e)
    return None


# --- rows -------------------------------------------------------------------------


def row(rule: str, status: str, detail: str) -> dict[str, Any]:
    # Any, not str: review's row carries `acknowledged: True` (TD-076), which a strict checker
    # in a consumer (its pyright) refuses on a dict inferred as dict[str, str].
    return {"rule": rule, "status": status, "detail": detail}


def merge_parents(sha: str, root: str | None) -> int:
    """How many parents the merge commit has: from git when this clone holds the commit
    (TD-103 — git already knows), else from the forge. Zero from git is never believed: a
    shallow clone's boundary commit lists none, and a squash is never a root commit."""
    if root:
        fetch_once(root)
        got = git(["rev-list", "--parents", "-n", "1", sha], cwd=root)
        if got and got.split()[0].startswith(sha) and len(got.split()) > 1:
            return len(got.split()) - 1
    return FORGE.commit_parents(sha)


def row_pr(pr: dict[str, Any], root: str | None = None) -> dict[str, Any]:
    if pr["state"] == "closed":
        return row("pr", "na", f"PR {pr['ref']} was closed without merging")
    if pr["state"] != "merged":
        return row("pr", "pass", f"open PR {pr['ref']} from {pr['head']}")
    sha = pr.get("merge_sha")
    if not sha:
        return row("pr", "unknown", f"merged but {FORGE.cli} gave no merge commit")
    try:
        parents = merge_parents(sha, root)
    except F.ForgeUnreadable as e:
        return row("pr", "unknown", f"merge commit unreadable: {e}")
    if parents == 1:
        return row("pr", "pass", f"merged {sha[:7]}, one parent (squash inferred)")
    return row(
        "pr",
        "fail",
        f"merge commit {sha[:7]} has {parents} parents — not a squash"
        + getattr(FORGE, "not_squash_hint", ""),
    )


# one review comment: when it was written, when it was last edited, its verdict, and the rest of its line
_Review = tuple[Any, Any, str, str]


def _review_lines(comments: list[dict[str, Any]]) -> tuple[list[_Review], list[tuple[Any, str]]]:
    """(the reviews among a PR's comments; those whose verdict REVIEW_RE refuses, each its time and that word)."""
    found = []
    odd = []  # (created, word) of comments whose only cadence-review: lines REVIEW_RE refuses
    for c in comments:
        # Any line of the body, the last if several: a report that ends with its verdict
        # is a review, not none (TD-087, ShiftLead PRs #138/#139).
        m = next(
            (
                hit
                for line in reversed((c.get("body") or "").splitlines())
                if (hit := REVIEW_RE.match(line))
            ),
            None,
        )
        if m:
            found.append(
                (
                    parse_ts(c["created_at"]),
                    parse_ts(c["updated_at"]),
                    m.group("verdict").upper(),
                    m.group("rest").strip(" ·-"),
                )
            )
        elif word := odd_verdict(c.get("body") or ""):
            odd.append((parse_ts(c["created_at"]), word))
    return found, odd


def _reviews_at_merge(found: list[_Review], merged_at: dt.datetime) -> list[_Review] | dict[str, Any]:
    """The reviews a merged PR had when it merged, or the row where none of them can count."""
    before = [f for f in found if f[0] <= merged_at]
    if not before and found[-1][2] == "BLOCK":
        # a late review that says BLOCK is something to act on, never "nothing to do"
        return row(
            "review",
            "fail",
            f"merged with no review, and the late one says BLOCK ({found[-1][3]}) — act on what it names "
            "(cadence.md §4.9)",
        )
    if not before:
        # Nothing a session does now can turn this row green: the merge went out
        # unreviewed. But the late review IS what an honest author does next, and a
        # caller counting "a second fail on the same PR" must be able to tell that
        # author from one who did nothing (TD-076, ShiftLead PR #128).
        out = row(
            "review",
            "fail",
            f"acknowledged — merged with no review; a late one is on record "
            f"({found[0][2]} · {found[0][3]}, {found[0][0].isoformat()} > merge). "
            "Nothing clears this row; nothing more to do",
        )
        out["acknowledged"] = True
        return out
    edited = [f for f in before if f[1] and f[1] > merged_at]
    if edited:
        return row(
            "review",
            "fail",
            f"review comment edited after the merge ({edited[0][1].isoformat()}) — nothing "
            "clears this row now: never edit a posted review (cadence.md §4.9)",
        )
    return before


def _review_passed(seen: list[_Review], odd: list[tuple[Any, str]], merged_at: dt.datetime | None) -> dict[str, Any]:
    """The passing row, which names the first of ``seen`` as the review."""
    # The FIRST comment is the review: a second `cadence-review:` line is usually the
    # author saying what they did about the findings, and naming that one made the row
    # read "reviewed by <the author's own model>" (TD-076, seen in a consumer).
    created, _, verdict, rest = seen[0]
    later = seen[1:]
    when = (
        f"{(merged_at - created).total_seconds() / 60:.0f} min before merge"
        if merged_at
        else created.isoformat()
    )
    tail = ""
    if later:
        tail = f"; then {len(later)} later, not the review: " + "; ".join(
            f"{v} · {r}" for _, _, v, r in later
        )
    if merged_at:
        odd = [o for o in odd if o[0] and o[0] <= merged_at]
    if odd:
        tail += f"; {len(odd)} not read, its verdict not SHIP, FIXED or BLOCK: " + ", ".join(
            w for _, w in odd
        )
    out = row("review", "pass", f"{verdict} · {rest} · {when}{tail} (self-attested)")
    out["reviews"] = [{"model": review_model(r), "verdict": v} for _, _, v, r in seen]
    return out


def row_review(pr: dict[str, Any]) -> dict[str, Any]:
    try:
        comments = FORGE.comments(pr["number"])
    except F.ForgeUnreadable as e:
        return row("review", "unknown", f"comments unreadable: {e}")
    merged_at = parse_ts(pr.get("merged_at"))
    if pr["state"] == "merged" and merged_at is None:
        return row(
            "review",
            "unknown",
            f"merged but {FORGE.cli} gave no mergedAt — cannot place the review before the merge",
        )
    found, odd = _review_lines(comments)
    if not found:
        return row("review", "fail", odd_sentence(odd) if odd
                   else "no `cadence-review:` comment on the PR — " + REVIEW_FIX)
    found.sort(key=lambda t: t[0])
    seen = _reviews_at_merge(found, merged_at) if merged_at else found
    if isinstance(seen, dict):
        return seen
    if seen[-1][2] == "BLOCK":
        # the one thing the latest comment decides: an older SHIP never outvotes a BLOCK
        return row("review", "fail", f"latest review says BLOCK ({seen[-1][3]}) — " + (
            "it was merged so, and no later comment clears this row: land the fix by a PR" if merged_at
            else "fix what it names, have it read again and post the new verdict") + " (cadence.md §4.9.1)")
    return _review_passed(seen, odd, merged_at)


def review_model(rest: str) -> str:
    """The reviewer's model in a `cadence-review:` line's rest (stripped of ` ·-`): the text before
    its first `·`, stripped of spaces — `unknown` where that is empty, or is `code` or `docs` (a
    comment that skipped the model field). For the gate file's `Review:` lines (TD-231)."""
    model = rest.split("·", 1)[0].strip()
    return "unknown" if model in ("", "code", "docs") else model


def odd_verdict(body: str) -> str | None:
    """The verdict word of the last `cadence-review:` line in `body` when REVIEW_RE reads none
    of its lines, else None — a review written with a word of the reviewer's own (TD-116)."""
    lines = body.splitlines()
    if any(REVIEW_RE.match(line) for line in lines):
        return None
    hits = [m for line in lines if (m := ODD_REVIEW_RE.match(line))]
    return (hits[-1].group("word") or "nothing") if hits else None


# TD-244: what a missing review line is cured by, printed with the refusal (procedures/cadence.md step 3)
REVIEW_FIX = ("post a comment whose first line is `cadence-review: SHIP|FIXED|BLOCK · <reviewer model> · "
              "<code|docs> · <n> findings` and whose last line signs it (cadence.md §4.9; procedures/cadence.md step 3)")


def odd_sentence(odd: list[tuple[dt.datetime | None, str]]) -> str:
    """What the row says when the only review lines carry a verdict REVIEW_RE refuses: never
    accepted, and the cure named (TD-116)."""
    words = sorted({w for _, w in odd}, key=[w for _, w in odd].index)
    lead = "a review comment says" if len(odd) == 1 else f"{len(odd)} review comments say"
    return (
        f"{lead} {' / '.join(words)}: the verdict is SHIP, FIXED or BLOCK. Post a new one (cadence.md §4.9)."
    )


# TD-079: how long after a PR was last updated "no check run listed" is too early to call
# "no CI". A workflow registers its run within seconds of a push; two minutes is generous,
# and short enough that a repo whose workflows never run on PRs waits only that long.
CI_REGISTER_GRACE = 120


def _ci_coming(pr: dict[str, Any], sha: str) -> str | None:
    """Why an open PR's empty check-run list is not yet "no CI", or None. Two pieces of
    evidence, each one forge call; a call that fails is no evidence, and the row stays na."""
    try:
        wr = FORGE.ci_runs_registered(sha)
    except (F.ForgeUnreadable, ValueError):
        wr = []
    if wr:
        live = [w for w in wr if w.get("status") != "completed"]
        if live:
            return (
                f"{len(live)} workflow run(s) registered for {sha[:7]} with no check run "
                "listed yet — CI is starting; re-run in a moment"
            )
        ends = ", ".join(sorted({str(w.get("conclusion")) for w in wr}))
        return (
            f"{len(wr)} workflow run(s) for {sha[:7]} ended ({ends}) without a check run — "
            "look at the run: a workflow that fails to start reads this way"
        )
    updated = parse_ts(pr.get("updated_at"))
    if updated is None:
        return None
    age = (dt.datetime.now(dt.timezone.utc) - updated).total_seconds()
    if age >= CI_REGISTER_GRACE:
        return None
    try:
        active = FORGE.ci_active_workflows()
    except (F.ForgeUnreadable, ValueError):
        return None
    if not active:
        return None
    return (
        f"no check run on {sha[:7]} yet, but the PR changed {age:.0f}s ago and the repo has "
        f"{active} active workflow(s) — too early to call it no CI; re-run in "
        f"{CI_REGISTER_GRACE - age:.0f}s"
    )


PRECHECK = "cadence/precheck"   # parity (cadence.md §7.9): forge.py's PRECHECK, which precheck.py writes


def _command(script: str) -> str:
    """The command a hint names ``script`` by. Imported where it is used, as this file's other siblings are."""
    here = os.path.dirname(os.path.abspath(__file__))
    if here not in sys.path:
        sys.path.insert(0, here)
    import cadence_config as C
    return C.script_command(script)


def _precheck() -> tuple[str | None, str | None]:
    """(the repo's `precheck` command or None, why it could not be read or None) — TD-117.
    No cadence_config.py beside this script is no precheck, as before it existed."""
    here = os.path.dirname(os.path.abspath(__file__))
    if here not in sys.path:
        sys.path.insert(0, here)
    try:
        import cadence_config as C
    except ImportError:
        return None, None
    try:
        v, _ = C.resolve("precheck", C.sources(C.repo_root(".")))
        return (None if v is None else str(v)), None   # a repo key is a checked string
    except C.ConfigError as e:
        return None, str(e)


# TD-148: Actions minutes are one pool across the person's repos, so the merge gate runs on the
# machine (`precheck`, §4.12) and a workflow is for what must run on GitHub — triggered by path,
# tag or hand. A detector, never a verdict: on an open PR the ci row names a repo with no
# `precheck` and each tracked workflow that runs on every pull_request or push to the default.
TRIGGER_FILTERS = ("branches", "branches-ignore", "paths", "paths-ignore", "tags", "tags-ignore")


def _strip(line: str) -> str:
    return re.sub(r"\s+#.*$", "", line).rstrip()


def _names(value: str) -> list[str]:
    """`[a, b]`, `a`, or `{a: …}` as a list of bare names (quotes dropped)."""
    return [x.split(":")[0].strip().strip("'\"") for x in _split(value.strip().strip("{}[]"))]


def _split(text: str) -> list[str]:
    """`text` split at its top-level commas (a flow list or mapping's items)."""
    out, depth, cur = [], 0, ""
    for ch in text:
        depth += ch in "[{"
        depth -= ch in "]}"
        if ch == "," and depth == 0:
            out.append(cur)
            cur = ""
        else:
            cur += ch
    return [x.strip() for x in [*out, cur] if x.strip()]


def _flow_filters(text: str) -> dict[str, list[str]]:
    """The filter lists of a flow mapping: `{branches: [main], paths: [a]}`."""
    got = {}
    for f in TRIGGER_FILTERS:
        fm = re.search(rf"(?<![\w-])['\"]?{re.escape(f)}['\"]?\s*:\s*\[([^]]*)\]", text)
        if fm:
            got[f] = _names(fm.group(1))
    return got


def _flow_triggers(inline: str) -> dict[str, dict[str, list[str]]]:
    """{event: {filter: [values]}} of an `on:` whose value is on its own line: a name, a list or a flow mapping."""
    if not inline.startswith("{"):
        return {n: {} for n in _names(inline)}
    out = {}   # on: {pull_request: {paths: [a]}, push: …}
    for item in _split(inline[1:-1] if inline.endswith("}") else inline[1:]):
        k, _, rest = item.partition(":")
        out[k.strip().strip("'\"")] = _flow_filters(rest)
    return out


def _on_block(lines: Iterable[str]) -> list[str]:
    """The lines of the block under `on:`, ``lines`` being those after it."""
    block = []
    for line in lines:
        t = _strip(line)
        if not t.strip():
            continue
        if not line[:1].isspace() and not t.startswith("- "):   # `- push` may sit at column 0
            break
        block.append(t)
    return block


class _BlockTriggers:
    """workflow_triggers()'s reading of the block under `on:`, line by line: the event and the filter a line belongs to,
    and a flow list not closed yet."""

    def __init__(self) -> None:
        self.out: dict[str, dict[str, list[str]]] = {}
        self.ev: str | None = None
        self.filt: str | None = None
        self.wrap: str | None = None

    def keep(self, values: list[str]) -> None:
        if self.ev is not None and self.filt is not None:
            self.out[self.ev][self.filt] = values

    def event(self, body: str) -> None:
        """A line at the block's own indent: `- push`, or `push:` with what follows it."""
        self.filt = None
        if body.startswith("- "):
            self.out[body[2:].strip().strip("'\"")] = {}
            self.ev = None
            return
        k, _, rest = body.partition(":")
        self.ev = k.strip().strip("'\"")
        self.out[self.ev] = _flow_filters(rest) if rest.strip().startswith("{") else {}

    def below(self, body: str) -> None:
        """A line below an event: one of its filters, or a value of the last."""
        if self.ev is None:
            return
        if body.startswith("- "):
            if self.filt:
                self.out[self.ev][self.filt].append(body[2:].strip().strip("'\""))
            return
        k, _, rest = body.partition(":")
        k = k.strip().strip("'\"")
        self.filt = k if k in TRIGGER_FILTERS else None   # `types:` ends a list too
        if rest.strip().startswith("[") and "]" not in rest and self.filt:
            self.wrap = rest.strip()
        else:
            self.keep(_names(rest) if rest.strip() else [])

    def read(self, block: list[str]) -> dict[str, dict[str, list[str]]]:
        ind = min(len(t) - len(t.lstrip()) for t in block)
        for t in block:
            d, body = len(t) - len(t.lstrip()), t.strip()
            if self.wrap is not None:   # a flow list wrapped over lines: `branches: [main,` then `'**']`
                self.wrap += " " + body
                if "]" in body:
                    self.keep(_names(self.wrap))
                    self.wrap = None
            elif d == ind:
                self.event(body)
            else:
                self.below(body)
        if self.wrap is not None:   # a list never closed: read it as matching everything, never as narrower
            self.keep(["**"])
        return self.out


def workflow_triggers(text: str) -> dict[str, dict[str, list[str]]] | None:
    """{event: {filter: [values]}} for a workflow file's top-level `on:` — enough YAML for
    the trigger shapes GitHub documents (a name, a list, a mapping with filter lists, flow or
    block), read without a parser (stdlib only). None when the file has no `on:` this can read."""
    lines = iter(text.splitlines())   # one pass: the block below goes on from the line after `on:`
    for line in lines:
        m = re.match(r"""^(?:on|"on"|'on'|true)\s*:(.*)$""", _strip(line))
        if m:
            break
    else:
        return None
    inline = m.group(1).strip()
    closer = {"[": "]", "{": "}"}.get(inline[:1])
    if closer and not inline.endswith(closer):
        return None   # a flow list or mapping wrapped over lines: unread, so it fails closed (TD-163)
    if inline:
        return _flow_triggers(inline)
    block = _on_block(lines)
    return _BlockTriggers().read(block) if block else None


def _hits(patterns: list[str], default: str) -> bool:
    """Whether GitHub's branch filter `patterns` matches `default`: in order, the last pattern
    that matches decides, and a `!` one excludes (fnmatch's `*` also crosses `/` — near enough
    for a default branch's name)."""
    import fnmatch
    hit = False
    for p in patterns:
        neg = p.startswith("!")
        if fnmatch.fnmatchcase(default, p[1:] if neg else p):
            hit = not neg
    return hit


# TD-207: a job condition true on a pull_request only when the PR's head is a fork's (cadence.md
# §4.12.3's fork-only form), and one that names another event. A disjunct of a job's `if:` with
# neither among its `&&` terms could run on a same-repo PR; a parenthesised term reads as that.
PR_EVENTS = ("pull_request", "pull_request_target")
FORK_HEAD_RE = re.compile(r"github\.event\.pull_request\.head\.repo\.full_name\s*!=\s*github\.repository"
                          r"|github\.repository\s*!=\s*github\.event\.pull_request\.head\.repo\.full_name")
EVENT_IS_RE = re.compile(r"""github\.event_name\s*==\s*(?:'(\w+)'|"(\w+)")""")


def _fork_only_if(cond: str) -> bool:
    """Whether a job's `if:` value is false on every same-repo pull_request."""
    c = cond.strip()
    if len(c) > 1 and c[0] == c[-1] and c[0] in "'\"":   # a quoted scalar: `if: "…"`
        c = c[1:-1]
    m = re.fullmatch(r"\$\{\{(.*)\}\}", c.strip(), re.S)
    c = (m.group(1) if m else c).strip()
    if not c:
        return False
    for alt in c.split("||"):
        terms = [t.strip() for t in alt.split("&&")]
        if any(t.startswith("(") or t.endswith(")") for t in terms):
            return False
        if not any(FORK_HEAD_RE.fullmatch(t) or ((e := EVENT_IS_RE.fullmatch(t)) and (e.group(1) or e.group(2))
                                                    not in PR_EVENTS) for t in terms):
            return False
    return True


def _jobs_body(text: str) -> list[str]:
    """The lines under a workflow file's `jobs:`; none where it has no `jobs:` this can read."""
    lines = [x.rstrip() for x in text.splitlines()]
    try:
        i = next(n for n, t in enumerate(lines) if re.fullmatch(r"jobs\s*:", _strip(t)))
    except StopIteration:
        return []
    body = []
    for t in lines[i + 1:]:
        if not t.strip() or t.lstrip().startswith("#"):   # a comment at column 0 ends nothing
            continue
        if not t[:1].isspace():
            break
        body.append(t)
    return body


def _job_conditions(body: list[str]) -> list[str | None]:
    """Each job's `if:` value, None for a job with none this can read whole; none at all where ``body`` is no mapping."""
    ind = len(body[0]) - len(body[0].lstrip())
    jobs, key_ind, in_if = [], None, False
    for t in body:
        d = len(t) - len(t.lstrip())
        if d < ind:
            return []
        if d == ind:
            jobs.append(None)
            key_ind, in_if = None, False
            continue
        if key_ind is None:
            key_ind = d
        if d > key_ind:
            if in_if:   # the condition goes on below its key: unread
                jobs[-1], in_if = None, False
            continue
        m = re.match(r"""(?:if|"if"|'if')\s*:(.*)$""", t.strip())
        jobs[-1] = m.group(1) if m and "#" not in m.group(1) else (None if m else jobs[-1])
        in_if = bool(m)
    return jobs


def fork_only(text: str) -> bool:
    """Whether every job of a workflow file has an `if:` that skips a same-repo pull_request — the
    fork-only form, which runs a fork's PR in the forge's sandbox and no other PR (TD-207). False
    when it has no `jobs:` this can read, or a job with no such `if:` — one that is a block scalar,
    wraps onto another line or holds a `#` (a comment, or a string `_strip` would cut) included."""
    body = _jobs_body(text)
    jobs = _job_conditions(body) if body else []
    return bool(jobs) and all(c is not None and _fork_only_if(c) for c in jobs)


def gating_events(triggers: dict[str, dict[str, list[str]]], default: str, fork_only_jobs: bool = False) -> list[str]:
    """The events of `triggers` that run on every PR or every push to `default`; a pull_request
    event whose every job is fork-only (`fork_only_jobs`, TD-207) runs on no same-repo PR."""
    found = []
    for ev in ("pull_request", "pull_request_target", "push"):
        if ev not in triggers or (fork_only_jobs and ev in PR_EVENTS):
            continue
        f = triggers[ev]
        if "paths" in f or "paths-ignore" in f:
            continue
        if ev == "push" and ("tags" in f or "tags-ignore" in f) and not (
                "branches" in f or "branches-ignore" in f):
            continue   # a tag push only
        if "branches" in f and not _hits(f["branches"], default):
            continue
        if "branches-ignore" in f and _hits(f["branches-ignore"], default):
            continue
        found.append(f"push to {default}" if ev == "push" else f"every {ev}")
    return found


def actions_warnings(root: str | None, default: str, precheck_set: bool) -> list[str]:
    """The ⚠ clauses TD-148's detector adds to an open PR's ci row."""
    warns = []
    if not precheck_set:
        warns.append("no `precheck` in docs/cadence.toml — the merge gate is a CI run that "
                     "spends the shared Actions minutes; set it (cadence.md §4.12.11)")
    if not root:
        return warns
    listed = git(["ls-files", "-z", "--", ".github/workflows"], cwd=root) or ""
    for rel in sorted(p for p in listed.split("\0") if p.endswith((".yml", ".yaml"))):
        try:
            # a byte that is not UTF-8, in a comment or a name, hides no trigger (TD-558)
            with open(os.path.join(root, rel), encoding="utf-8", errors="replace") as fh:
                text = fh.read()
        except OSError:
            continue
        evs = gating_events(workflow_triggers(text) or {}, default, fork_only(text))
        if evs:
            warns.append(f"{rel} runs on {' and '.join(evs)} — trigger it by path, tag or hand "
                         "and gate on `precheck` (cadence.md §4.12.11)")
    return warns


LINT_WIRING = ("pyproject.toml", "package.json", "Makefile")   # where a repo's own runner may name the command


def lint_warnings(root: str | None, precheck: str | None) -> list[str]:
    """TD-335: the ⚠ of a repo whose `[lint]` names a set that nothing in its precheck seems to run: `lint.py` is in
    neither the command, a tracked file the command names, nor the root's LINT_WIRING."""
    if not root:
        return []
    try:
        import cadence_config as C
        lint = C.lint_settings(C.sources(root))
    except ImportError:
        return []   # no settings reader, no [lint]: as _precheck()
    except C.ConfigError as e:
        return [f"docs/cadence.toml's [lint] cannot be read, so whether `precheck` runs it is not known: {e}"]
    if lint is None or lint["set"] == "none" or "lint.py" in (precheck or ""):
        return []
    listed = git(["ls-files", "-z"], cwd=root)
    if listed is None:
        return ["git cannot list this repo's files, so whether `precheck` runs the [lint] set is not known"]
    words = {os.path.normpath(w) for w in re.split(r"[\s;&|()<>'\"=]+", precheck or "") if w}
    looked = [*sorted(words & set(listed.split("\0"))), *(n for n in LINT_WIRING if os.path.isfile(os.path.join(root, n)))]
    for rel in looked:
        try:
            with open(os.path.join(root, rel), encoding="utf-8", errors="replace") as fh:
                if "lint.py" in fh.read():
                    return []
        except OSError as e:
            return [f"{rel} cannot be read ({e.strerror}), so whether `precheck` runs the [lint] set is not known"]
    where = ", ".join(["`precheck`" if precheck else "`precheck` (not set)", *dict.fromkeys(looked)])
    return [f"[lint] takes the set {lint['set']} and nothing seems to run it: no `lint.py` in {where} — put "
            "`agent-cadence run lint.py &&` first in `precheck`, after the install where `type-checker` is on (cadence.md §4.12.13)"]


# TD-163: the events whose runs cannot post a check run on a PR's head unless someone points
# them there — every other event counts (pull_request_review, issue_comment, workflow_run, …:
# a run on any event can post to any sha through the API), so a trigger nobody listed fails closed.
# workflow_call runs only inside a caller, which is its own file and judged on its own triggers.
HEAD_SAFE_EVENTS = ("workflow_dispatch", "schedule", "workflow_call")


def _default_only_push(f: dict[str, list[str]], default: str | None, head_branch: str | None) -> bool:
    """Whether a push trigger's filters `f` let it run only on pushes to `default`, which cannot
    post on a PR's head when that head is another branch (TD-156 amendment). Every `branches`
    entry must be the literal default — `_hits()` asks whether the default matches, not whether
    only it does, so `['**']` would pass it."""
    pats = f.get("branches")
    if not pats or "branches-ignore" in f or "tags" in f or "tags-ignore" in f:
        return False
    if any(p.startswith("!") or any(ch in p for ch in "*?[") or p != default for p in pats):
        return False
    return bool(head_branch) and head_branch != default


def _workflow_text(root: str, sha: str, rel: str) -> str | None:
    """The text of the workflow file `rel` at `sha`, or None where git gives none or it is not UTF-8 (TD-558)."""
    try:
        return git(["show", f"{sha}:{rel}"], cwd=root)
    except UnicodeDecodeError:
        return None


def head_workflows(root: str | None, sha: str, default: str | None = None, head_branch: str | None = None,
                   cross_repo: bool | None = None) -> list[str] | None:
    """The workflows at commit `sha` — the PR's head, so one the PR itself adds counts — that may
    post a check run there (TD-156): any that runs on an event outside HEAD_SAFE_EVENTS other
    than a tag-only push, filters or not — a filter narrows when it runs, not whether (TD-163) —
    and any whose triggers this cannot read. One exception: a push filtered to the default branch alone, when
    the PR's head branch is another, the default is verified on origin and `sha` is not already
    on it. And one more: a pull_request event of a fork-only workflow (TD-207) when the forge says the
    PR is not a fork's (`cross_repo` False) — its jobs are skipped, and a skipped job's check run
    cannot fail the PR. None without a clone, or with the head not in it."""
    if not root:
        return None
    listed = git(["ls-tree", "-r", "-z", "--name-only", sha, "--", ".github/workflows"], cwd=root)
    if listed is None:
        return None
    # default_branch() falls back to a bare `main`: only origin/<default> existing verifies it, and
    # a head already on the default branch would carry that push's checks
    exempt_ok = bool(default) and git(
        ["rev-parse", "--verify", "-q", f"refs/remotes/origin/{default}"], cwd=root) is not None \
        and git(["merge-base", "--is-ancestor", sha, f"origin/{default}"], cwd=root) is None
    found = []
    for rel in sorted(p for p in listed.split("\0") if p.endswith((".yml", ".yaml"))):
        text = _workflow_text(root, sha, rel)
        trig = None if text is None else workflow_triggers(text)
        if text is None or trig is None:
            found.append(rel)
            continue
        for ev, f in trig.items():
            if ev in HEAD_SAFE_EVENTS:
                continue
            if ev == "push" and ("tags" in f or "tags-ignore" in f) and not (
                    "branches" in f or "branches-ignore" in f):
                continue   # a tag push only
            if ev == "push" and exempt_ok and _default_only_push(f, default, head_branch):
                continue
            if ev in PR_EVENTS and cross_repo is False and fork_only(text):
                continue
            found.append(rel)
            break
    return found


def row_ci(pr: dict, root: str | None = None) -> dict:
    if pr.get("state") == "open" and root:
        # TD-186: right after a push the forge still names the previous head, and a stale green
        # there reads as the PR's while `gh pr merge` merges the commit nothing checked
        lag = F.head_lag(root, pr)
        if lag:
            return row("ci", "unknown", f"the forge's head {pr['head_sha'][:7]} is not {lag[0]}, at "
                       f"{lag[1][:7]} — the PR has not caught up with that push (or it was never "
                       "pushed): wait a moment and run it again (cadence.md §4.12.2)")
    r = _row_ci(pr, root)
    if pr.get("state") == "open":
        want, unread = _precheck()
        warns = actions_warnings(root, pr.get("base") or "main", bool(want) or bool(unread))
        warns += [] if unread else lint_warnings(root, want)
        if warns:
            r["detail"] += "".join(f"; ⚠ {w}" for w in warns)
    return r


def _statuses_fall_short(pr: dict[str, Any], root: str | None, sha: str, statuses: list[dict[str, Any]]) -> str | None:
    """Why the head's commit ``statuses`` cannot stand in for the check runs this token may not read, or None."""
    # TD-156: a fine-grained token reads commit statuses but can hold no Checks permission.
    # The statuses may stand in only when they are the whole gate: the repo sets `precheck`,
    # its status is on the head, and no workflow at the head could have posted a check run here.
    # A GitHub App that posts check runs is not visible from the clone — the one blind spot.
    want, unread = _precheck()
    wfs = head_workflows(root, sha, default_branch(root) if root else None, pr.get("head"),
                         pr.get("cross_repo"))
    if unread or not want:
        return "the repo sets no `precheck` (docs/cadence.toml) to judge on instead"
    if wfs is None:
        return f"no clone holding {sha[:7]} here to tell whether a workflow runs on PRs — fetch it"
    if wfs:
        return f"{', '.join(wfs)} may post check runs this token cannot see"
    if not any(st.get("name") == PRECHECK for st in statuses):
        return f"{sha[:7]} carries no {PRECHECK} status — run {_command('precheck.py')} --pr {pr.get('number')}"
    return None


def _row_ci(pr: dict[str, Any], root: str | None = None) -> dict[str, Any]:
    sha = pr.get("head_sha")
    if not sha:
        return row("ci", "unknown", "no head sha")
    forbidden = None
    try:
        runs = FORGE.check_runs(sha)
    except F.ChecksForbidden as e:
        why = _statuses_fall_short(pr, root, sha, e.statuses)
        if why:
            return row("ci", "unknown", f"check runs for {sha[:7]} unreadable ({e}): the token lacks "
                       f"Checks, and commit statuses alone cannot stand in — {why} (cadence.md §4.12.12)")
        runs, forbidden = e.statuses, str(e)
    except F.ForgeUnreadable as e:
        return row(
            "ci",
            "unknown",
            f"check runs for {sha[:7]} unreadable ({e}) — a deleted head reads this way",
        )
    required = None
    if pr.get("state") == "open":
        # TD-178: the base branch's required set decides, as ShiftLead's `done --pr` reads it.
        # A merged PR is judged as before: today's set need not be the one it merged under.
        base = pr.get("base") or (default_branch(root) if root else "main")
        try:
            required = FORGE.required_checks(base)
        except F.ForgeUnreadable as e:
            return row("ci", "unknown", f"the checks {base} requires are unreadable ({e}) — "
                       "cannot tell which runs gate the merge")
    r = _judge_runs(pr, sha, runs, required, runs_unread=bool(forbidden))
    if forbidden:
        r["detail"] += (f"; check runs unreadable ({forbidden}: the token lacks Checks) — judged on "
                        "commit statuses, since no workflow at the head could post a check run there")
    return r


OK_CONCLUSIONS = ("success", "skipped", "neutral", "not_run")


def _judge_runs(pr: dict[str, Any], sha: str, runs: list[dict[str, Any]], required: list[str] | None = None,
                runs_unread: bool = False) -> dict[str, Any]:
    """The ci verdict on `runs`. With a base branch that requires checks (TD-178), only those
    and the precheck's status are judged: a required one missing is unknown (the forge holds
    the merge for it), and a run nothing requires that failed or still runs is a note, never
    the verdict. With nothing required, or no such read, every run is judged, as before.
    So is every run where the precheck is the one name required (TD-426): that says the
    precheck must have passed, not that no other check matters. There a head with no precheck
    status is unknown, `precheck` set or not, whatever else is red."""
    if not required:
        return _judge(pr, sha, runs)
    if set(required) == {PRECHECK}:
        want, unread = _precheck()
        if want or unread or any(r.get("name") == PRECHECK for r in runs):
            return _judge(pr, sha, runs)   # with `precheck` set it asks for the status itself
        return row("ci", "unknown", f"{pr.get('base') or 'the base branch'} requires {PRECHECK} and {sha[:7]} "
                   "carries no such status — set `precheck` in docs/cadence.toml, then run "
                   f"{_command('precheck.py')} --pr {pr.get('number')} (cadence.md §4.12)")
    gate = set(required) | {PRECHECK}
    other = [r for r in runs if r.get("name") not in gate]
    notes = []
    off_bad = [r.get("name", "?") for r in other
               if r.get("status") == "completed" and r.get("conclusion") not in OK_CONCLUSIONS]
    off_running = [r.get("name", "?") for r in other if r.get("status") != "completed"]
    if off_bad:
        notes.append(f"not required, not green: {', '.join(off_bad)}")
    if off_running:
        notes.append(f"not required, still running: {', '.join(off_running)}")
    missing = [n for n in required if not any(r.get("name") == n for r in runs)]
    base = pr.get("base") or "the base branch"
    if missing:
        r = row("ci", "unknown", f"{base} requires {', '.join(missing)}, not reported on {sha[:7]}" + (
            " — among the commit statuses; its check runs are unreadable (the token lacks Checks)"
            if runs_unread else ""))
    else:
        r = _judge(pr, sha, [x for x in runs if x.get("name") in gate])
        r["detail"] += f"; judged on what {base} requires ({', '.join(required)})"
    r["detail"] += "".join(f"; {n}" for n in notes)
    return r


def _judge(pr: dict[str, Any], sha: str, runs: list[dict[str, Any]]) -> dict[str, Any]:
    # TD-117: a repo with `precheck` set is judged by it. An open PR whose head carries no
    # cadence/precheck status has not been checked, whatever else ran — no evidence, not a pass.
    want = None
    if pr["state"] == "open":
        want, unread = _precheck()
        if unread:
            return row("ci", "unknown", f"cannot tell whether a precheck is required: {unread}")
        if want and not any(r.get("name") == PRECHECK for r in runs):
            # on GitLab a status posted where a pipeline already ran joins it, and check_runs
            # lists only the pipeline: ask for the status by name (TD-118)
            try:
                runs = runs + FORGE.named_status(sha, PRECHECK)
            except F.ForgeUnreadable as e:
                return row("ci", "unknown", f"{PRECHECK} on {sha[:7]} unreadable ({e})")
        if want and not any(r.get("name") == PRECHECK for r in runs):
            return row("ci", "unknown", f"precheck is set (docs/cadence.toml) and {sha[:7]} carries no "
                       f"{PRECHECK} status — run {_command('precheck.py')} --pr {pr.get('number')} (cadence.md §4.12)")
    out = _judge_read(pr, sha, runs)
    # TD-331: a PR that let more pass the lint said so in a commit's `Lint-change:` trailer, and whoever
    # merges sees it here on a green run
    import precheck  # sibling SYNC script: the status's one writer, and the mark's pattern
    out["detail"] += "".join(f"; {m}" for r in runs if r.get("name") == PRECHECK and r.get("conclusion") == "success"
                             if (m := precheck.lint_mark(r.get("description"))))
    # TD-231: the head the precheck passed, for the gate file's `Precheck:` — the status itself,
    # read as this row read it, never the row's verdict (which can also pass on check runs)
    if want and any(r.get("name") == PRECHECK and r.get("status") == "completed"
                    and r.get("conclusion") == "success" for r in runs):
        out["precheck"] = sha
    return out


def _judge_read(pr: dict[str, Any], sha: str, runs: list[dict[str, Any]]) -> dict[str, Any]:
    if not runs:
        coming = _ci_coming(pr, sha) if pr["state"] == "open" else None
        if coming:
            return row("ci", "unknown", coming)
        return row("ci", "na", "no check runs on the head commit")
    pending = [r["name"] for r in runs if r.get("status") != "completed"]
    if pending:
        return row("ci", "unknown", f"still running on {sha[:7]}: {', '.join(pending)}")
    bad = [
        r["name"]
        for r in runs
        if r.get("conclusion") not in OK_CONCLUSIONS
    ]
    if bad:
        unread = "".join(f"; {r['name']}: what failed on it could not be read ({r['unread']})" for r in runs if r.get("unread"))
        return row("ci", "fail", f"not green on {sha[:7]}: {', '.join(bad)}{unread}")
    # GitLab (TD-104): a pipeline that ended failed with no jobs and no yaml_errors never
    # ran — a runner or an account setting, not a red build (a broken .gitlab-ci.yml has
    # yaml_errors and is red above) — so it is no evidence either way, never a pass.
    # GitHub (TD-115): a job Actions refused to start (the account's billing or spending
    # limit) carries the refusal as its "why" — the person's to fix, so no evidence either.
    refused = [r for r in runs if r.get("conclusion") == "not_run" and r.get("why")]
    if refused:
        return row(
            "ci",
            "unknown",
            f"{', '.join(r.get('name', '?') for r in refused)} on {sha[:7]} never ran — "
            f"GitHub did not start the job: {refused[0]['why'].split('. ')[0]} (the account's "
            "billing or spending limit, the person's to fix); that is no evidence, not a red build",
        )
    # GitLab (TD-470): every job that failed the pipeline never started, for want of compute minutes or a runner.
    waited = [r for r in runs if r.get("conclusion") == "not_run" and r.get("wanting")]
    if waited:
        empty = [r.get("name", "?") for r in runs if r.get("conclusion") == "not_run" and not r.get("wanting")]
        return row(
            "ci",
            "unknown",
            f"on {sha[:7]} GitLab never started the failed jobs of "
            + ", ".join(f"{r['name']}, for want of {r['wanting']}" for r in waited) + " — "
            "the person's to fix; " + (f"{', '.join(empty)} ended failed with no jobs; " if empty else "")
            + "that is no evidence, not a red build",
        )
    never = [r.get("name", "?") for r in runs if r.get("conclusion") == "not_run"]
    if never:
        return row(
            "ci",
            "unknown",
            f"{', '.join(never)} on {sha[:7]} ended failed with no jobs — it never ran "
            "(runners, or the account's CI verification); that is no evidence, not a red build",
        )
    # A skipped or neutral check does not FAIL the row — a job a workflow deliberately
    # gates off must never block a merge — but it did not run either, and the old message
    # said "N check run(s) green" for a commit where N-2 of them never started. That reads
    # as "the suite passed in CI" when the suite was skipped, which is the one reading a
    # cadence check must not invite. Named, so "not red" stops being read as "ran".
    # `.get("name", "?")`: every other branch reaches a name only for a run it is already
    # reporting, so a check run without one used to be impossible to crash on. GitHub always
    # sends it; keeping that property costs nothing and losing it would be a regression
    # introduced by a message change.
    ran = [r.get("name", "?") for r in runs if r.get("conclusion") == "success"]
    skipped = [r.get("name", "?") for r in runs if r.get("conclusion") in ("skipped", "neutral")]
    if skipped and not ran:
        # NOTHING ran. Not a pass: an unattended session that self-merges on this row would
        # read a fully-skipped workflow — a misconfigured trigger, or every job behind a
        # condition that never fires — exactly as it reads a clean suite. `unknown` is what
        # this file already reserves for "no evidence", and no evidence is what this is.
        return row(
            "ci",
            "unknown",
            f"no check ran on {sha[:7]} — all {len(skipped)} were skipped "
            f"({', '.join(sorted(skipped))}); that is no evidence, not a pass",
        )
    if skipped:
        return row(
            "ci",
            "pass",
            f"{len(ran)} green, {len(skipped)} NOT RUN on {sha[:7]} "
            f"({', '.join(sorted(skipped))} — skipped, not passed)",
        )
    return row("ci", "pass", f"{len(runs)} check run(s) green on {sha[:7]}")


def row_base(pr: dict[str, Any], root: str | None) -> dict[str, Any]:
    base = pr.get("base")
    if not base:
        return row("base", "unknown", f"{FORGE.cli} gave no base branch")
    if pr["state"] == "closed":
        return row("base", "na", "closed unmerged")
    if not root:
        return row("base", "na", "no clone here — the default branch is read from origin")
    default = default_branch(root)
    if git(["rev-parse", "--verify", "-q", f"refs/remotes/origin/{default}"], cwd=root) is None:
        # default_branch() ends in a bare "main" when nothing resolves; a row that
        # compared against that guess would pass or fail on no evidence (TD-037).
        return row("base", "unknown", "cannot tell the default branch: no origin/<default> here")
    if base == default:
        return row("base", "pass", f"base is {default}")
    m = STACK_RE.search(pr.get("body") or "")
    if m:
        why = m.group(1).strip()
        return row(
            "base",
            "pass",
            f"stacked on {base} on purpose ({why or 'no reason given'}) — its work reaches "
            f"{default} only when {base} lands (cadence.md §1.3)",
        )
    if pr["state"] == "merged":
        return row(
            "base",
            "fail",
            f"merged into {base}, not {default} — the work is not on {default} (cadence.md §1.3). Recover with "
            f"one more PR {base} → {default}; a deliberate stack says so in a `cadence-stack:` body line",
        )
    return row(
        "base",
        "fail",
        f"base is {base}, not {default} (cadence.md §1.3) — {FORGE.retarget_hint(pr['number'], default)}, "
        "or mark a deliberate stack with a `cadence-stack:` line in the PR body",
    )


def _edit_ends(pr: dict[str, Any], root: str) -> tuple[str | None, str | None, str | None]:
    """(the commit this PR's ledger edit is judged from, the one it is judged at, why they are not here or None)."""
    if pr["state"] == "merged":
        new = pr.get("merge_sha")
        old = f"{new}^" if new else None
    else:
        new = pr.get("head_sha")
        old = None
    if not new:
        return None, None, f"{FORGE.cli} gave no commit"
    if git(["cat-file", "-e", f"{new}^{{commit}}"], cwd=root) is None:
        fetch_once(root)
        if git(["cat-file", "-e", f"{new}^{{commit}}"], cwd=root) is None:
            return None, None, f"{new[:7]} is not in this clone"
    if old is None:
        base = git(["merge-base", default_ref(root), new], cwd=root)
        if not base:
            return None, None, f"no merge-base of {new[:7]} with {default_ref(root)}"
        old = base.strip()
    return old, new, None


def _ledger_note(recs: list[dict[str, Any]], lost: list[dict[str, Any]], behind: list[dict[str, Any]],
                 asked: list[dict[str, Any]]) -> str:
    """The clause for the row's detail where the fields were checked: what the flags warn of and do not fail."""
    xrepo = [r["text"] for r in recs if r["kind"] == "cross-repo" and not r["standing"]]   # an error or a note (TD-421)
    note = "ledger fields checked"
    for r in [*lost, *behind]:
        if r["level"] == "info":
            note += f" (⚠ {r['text'].removeprefix('ℹ ')})"
    if xrepo:
        note += f" ({len(xrepo)} cross-repo blocker(s) this machine cannot resolve: {xrepo[0]})"
    # TD-122: an entry this PR added or edited that waits on the person with no Ask: line warns, never fails
    asks = [r for r in asked if not r["standing"]]
    if asks:
        note += f" (⚠ {asks[0]['text'].removeprefix('ℹ ')}"
        note += f"; also {', '.join(r['id'] for r in asks[1:])})" if len(asks) > 1 else ")"
    return note


def ledger_edit_check(pr: dict, root: str | None) -> tuple[list[str], str]:
    """TD-073: `ledger.py --check --since` on this PR's ledger edit. Returns (errors, note):
    errors is a list of flag texts that fail the row, note a clause for the row's detail
    ("" when there is nothing to say). Reads commits, never the working tree — the check
    may run from the anchor, from another worktree, or a week later in a --since sweep."""
    files = pr.get("files") or []
    if not root or not ledger_touched(files):   # the archive alone too: what it lost is judged (TD-179)
        return [], ""
    old, new, why = _edit_ends(pr, root)
    if old is None or new is None:
        return [], f"ledger fields not checked: {why}"
    try:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import ledger as L  # sibling SYNC script
    except ImportError:
        return [], "ledger fields not checked: no ledger.py beside this script"
    from pathlib import Path
    text, arch, damage, (lp, ap) = ledger_pair_at(L, root, new)
    before, before_arch, _, (bp, _) = ledger_pair_at(L, root, old)
    before = before or ""
    if text is None:   # the PR removes the ledger: nothing to check but what it held open (TD-499)
        return [r["text"] for r in L.open_loss_flags("", "", before, before_arch)], ""
    # TD-179: what the archive held at the merge-base and holds nowhere now, in either layout
    lost = L.archive_loss_flags(text, arch, before, before_arch)
    lost += L.open_loss_flags(text, arch, before, before_arch)   # and what the ledger held open (TD-499)
    if damage:   # a v2 ledger whose files disagree is read by nobody (TD-160): this PR's to mend
        return [f"the ledger at {new[:7]} is not read: {damage}",
                *(r["text"] for r in lost if r["level"] == "error")], ""
    try:   # a newer major of the format: read nothing, and say so (TD-133)
        for t, at in ((text, f"{new[:7]}:{lp}"), (arch, f"{new[:7]}:{ap}"), (before, f"{old[:7]}:{bp}")):
            L.N.checked(t, at)
    except L.N.FormatTooNew as e:
        return [], f"ledger fields not checked: {e}"
    recs = L.check(text, arch, before)
    # TD-264: an entry this PR makes wait on the person (an Ask:, Owner: <person>) with no decision gate fails
    recs += L.ungated_flags(text, arch, before)
    # TD-457: a move to a newer format, with each other repo here fetched first; a merged one is judged as they stand now
    behind = L.left_behind_flags(Path(root), (text, arch), (before, before_arch), lambda r: fetch_once(str(r)))
    recs += behind
    # TD-201: a v2 entry an open PR changed, judged by its file's form — a merged one is not: the
    # sweep would fail every PR merged before the rule, which nobody can now amend
    if not lp.endswith(".md") and pr["state"] != "merged":
        now_io, then_io = L.git_io(Path(root), new, "docs"), L.git_io(Path(root), old, "docs")
        if now_io is not None and then_io is not None:
            recs += L.canonical_flags(lp, now_io, then_io)
    errors = [r["text"] for r in recs if r["level"] == "error" and r["kind"] != "cross-repo"]
    errors = [r["text"] for r in lost if r["level"] == "error"] + errors
    return errors, _ledger_note(recs, lost, behind, L.ask_flags(text, arch, before))


def _ids_ends(pr: dict[str, Any], root: str) -> tuple[str | None, str | None, str | None]:
    """(the PR's head, its merge-base with the default branch, why one is not here or None)."""
    head = pr.get("head_sha")
    if not head or git(["cat-file", "-e", f"{head}^{{commit}}"], cwd=root) is None:
        fetch_once(root)
        if not head or git(["cat-file", "-e", f"{head}^{{commit}}"], cwd=root) is None:
            return None, None, f"{(head or 'its head')[:7]} is not in this clone"
    base = git(["merge-base", default_ref(root), head], cwd=root)
    if not base:
        return None, None, f"no merge-base of {head[:7]} with {default_ref(root)}"
    return head, base.strip(), None


def _ids_elsewhere(X: ModuleType, pr: dict[str, Any], root: str, head: str, new: set[int],
                   prs: dict[int, dict[str, Any]]) -> list[tuple[int, set[int]]]:
    """(each other open PR's number, those of this one's ``new`` ids it adds as new too)."""
    from pathlib import Path
    out = []
    for n, rec in sorted(prs.items()):
        if n == pr["number"] or rec["base"] is None:
            continue
        both = new & (rec["head"] - rec["base"])
        # what the two heads share is not a collision: a stack (one under the other), or two
        # PRs stacked on one parent, whose ids both carry
        shared = git(["merge-base", head, rec["sha"]], cwd=root) if both else None
        if shared:
            both -= X.ids_at(Path(root), shared.strip(), *LEDGER_FILES)
        if both:
            out.append((n, both))
    return out


def ledger_ids_check(pr: dict[str, Any], root: str | None) -> tuple[list[str], list[str]]:
    """TD-124, on an open PR only: (fails, warns) for the ids it adds — those in its head's ledger
    and archive and not in its merge-base's, so an archive move and main merged in are not new.
    A new id main already holds, or another open PR also adds as new, fails (named with that PR;
    a PR stacked on this one, or under it, is not a collision); a PR that could not be read warns.
    A new id no take on the counter gave (origin's cadence/ledger-ids, cadence §2.10) fails: nobody
    handed it out (TD-145 — it was a warning above LAST, which a hand-typed id below a later LAST
    passed); one below the counter's first take predates the counter and warns; an entry's
    ``**Id take:**`` is required and judged against its takes (TD-188 step 4). Those counter checks are ledger_next_id.judge(),
    which ``ledger.py --check --since`` runs too. Reads commits, never the working tree."""
    if not root or pr["state"] != "open" or not ledger_touched(pr.get("files")):
        return [], []
    try:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import ledger_next_id as X  # sibling SYNC script: the id reader, the PR read and the counter
    except ImportError:
        return [], ["ids not checked: no ledger_next_id.py beside this script"]
    from pathlib import Path
    head, base, unseen = _ids_ends(pr, root)
    if head is None or base is None:
        return [], [f"ids not checked: {unseen}"]
    r = Path(root)
    new = X.ids_at(r, head, *LEDGER_FILES) - X.ids_at(r, base, *LEDGER_FILES)
    if not new:
        return [], []
    fails, warns = [], []
    text, arch, _, _ = ledger_pair_at(X.L, root, head)
    spelled = X.I.spelled(text, arch)

    def said(ns: Iterable[int]) -> str:
        return ", ".join(spelled.get(n) or X.tid(n) for n in sorted(ns))

    on_main = sorted(new & X.ids_at(r, default_ref(root), *LEDGER_FILES))
    if on_main:
        fails.append(f"{said(on_main)} already on {default_ref(root)} — renumber it "
                     "from `ledger_next_id.py` or the front end")
    prs, unread = X.read_prs(r, *LEDGER_FILES, base=True, be=FORGE)
    fails += [f"{said(both)} also added by {FORGE.ref(n)} — renumber it from `ledger_next_id.py` or the front end"
              for n, both in _ids_elsewhere(X, pr, root, head, new, prs)]
    me = FORGE.ref(pr["number"])
    unread = [u for u in unread if u != me and not u.startswith(me + " ")]
    if unread:
        warns.append(f"open PRs not read for ids: {', '.join(unread)}")
    takes, why = X.counter_takes(r)
    if why:
        warns.append(why)
    elif takes:
        texts = [text or "", arch]
        f, w = X.judge(new, takes, texts, pr.get("head") or "", default_ref(root).removeprefix("origin/"))
        fails += [t for _, t in f]
        warns += [t for _, t in w]
    return fails, warns


def _named_first(errors: list[str], note: str) -> str:
    """The row's words where an error is of a kind it names before any bad field, or ""."""
    def also(rest: list[str]) -> str:
        return f"; also {len(rest)} other error(s): {rest[0]}" if rest else ""

    lost = [e for e in errors if e.startswith((ARCHIVE_LOST, OPEN_LOST))]
    if lost:   # TD-179, TD-499: before any field, since the record it names is gone, not misspelt
        return (f"this PR loses entries: {'; '.join(e.removeprefix('⚠ ') for e in lost)}"
                + also([e for e in errors if e not in lost]))
    behind = [e for e in errors if e.startswith(LEFT_BEHIND)]
    if behind:   # TD-457: each repo is named, since each has a pin of its own to move
        return (f"this PR moves the ledger to a newer format: {'; '.join(e.removeprefix('⚠ ') for e in behind)}"
                + also([e for e in errors if e not in behind]) + f"; {note}")
    return ""


def _with_gone(pr: dict[str, Any], root: str | None) -> tuple[dict[str, Any], str]:
    """(the PR, its files with those it moved away, which are touched too (TD-485), the ledger row's note where that
    could not be told and its list names no ledger file, or where the default branch was not fetched (TD-501), or "": where
    its list names one, ledger_edit_check() says why its commits were not found)."""
    files = list(pr.get("files") or [])
    gone, why = _gone_unlisted(pr, root) if root else ([], None)
    note = f"ledger not checked: {why}" if why and not ledger_touched(files) else ""
    if root and pr["state"] != "merged" and (stale := _unfetched(root)):
        note = "; ".join(filter(None, [note, f"a file moved away may be missed: {stale}"]))
    return {**pr, "files": files + gone}, note


def row_ledger(pr: dict[str, Any], root: str | None = None) -> dict[str, Any]:
    pr, unseen = _with_gone(pr, root)
    errors, note = ledger_edit_check(pr, root)
    note = "; ".join(filter(None, [note, unseen]))
    try:
        fails, warns = ledger_ids_check(pr, root)
    except ValueError as e:   # nudge_user_attention.FormatTooNew: a ledger in a newer format (TD-133)
        too_new = getattr(getattr(sys.modules.get("ledger"), "N", None), "FormatTooNew", None)
        if too_new is None or not isinstance(e, too_new):
            raise
        fails, warns = [], [f"ids not checked: {e}"]
    if fails:
        return row(
            "ledger",
            "fail",
            f"this PR's new ids fail the counter's checks: {'; '.join(fails)} (cadence.md §2.10.2)"
            + "".join(f"; ⚠ {w}" for w in warns)
            + (f"; also {len(errors)} bad field(s): {errors[0]}" if errors else ""),
        )
    if warns:
        note = "; ".join([note, *(f"⚠ {w}" for w in warns)] if note else [f"⚠ {w}" for w in warns])
    if named := _named_first(errors, note):
        return row("ledger", "fail", named)
    if errors:
        more = f" (+{len(errors) - 1} more)" if len(errors) > 1 else ""
        return row(
            "ledger",
            "fail",
            f"this PR's ledger edit has {len(errors)} bad field(s): {errors[0]}{more} — "
            "`ledger.py --check --since origin/<default>` lists them (cadence.md §2.12.2)",
        )
    note = f"; {note}" if note else ""
    tds = sorted(title_entries(pr).values())
    if not tds:
        return row("ledger", "na", f"no TD named in the title{note}")
    if _lb().subject_kind(pr.get("title") or "") == "queue" \
            and list(pr.get("files") or []) == [rank_file(root, pr)]:
        return row("ledger", "na", f"a rank write's `queue:` title names the entries it orders, not work on them{note}")
    paths = set(pr.get("files") or [])
    touched = ledger_touched(sorted(paths))
    if touched:
        return row(
            "ledger", "pass", f"{', '.join(tds)} named; touches {', '.join(touched)}{note}"
        )
    return row(
        "ledger",
        "fail",
        f"{', '.join(tds)} named in the title but the PR touches neither ledger file: write on the entry what the PR did — "
        f"in a split ledger `ledger.py note` or `archive` (cadence.md §2.6, §2.7){note}",
    )


def worktrees(root: str) -> dict[str, str | None]:
    out = git(["worktree", "list", "--porcelain"], cwd=root) or ""
    found, cur = {}, {}
    for line in out.split("\n"):
        if not line:
            if "branch" in cur:
                found[cur["branch"].removeprefix("refs/heads/")] = cur.get("worktree")
            cur = {}
            continue
        k, _, v = line.partition(" ")
        cur[k] = v
    return found


_FETCHED = set()
_UNFETCHED: dict[str, str] = {}  # each root whose one fetch failed, and why


def fetch_once(root: str) -> str | None:
    """Fetch origin, once a run. Why that fetch failed, however long ago in the run it was, or None where it did not:
    a row that must read the default branch as it now stands asks, and the others go by what the clone has."""
    if root not in _FETCHED:  # once per run, not once per merged PR in a --since window
        _FETCHED.add(root)
        try:
            # never the clone's origin/HEAD, which git 2.48 and later would set here: row_base reads the default branch from it
            run(["git", "-c", "remote.origin.followRemoteHEAD=never", "fetch", "-q", "origin"], cwd=root, env=GIT_ENV)
        except GhError as e:
            _UNFETCHED[root] = str(e)
    return _UNFETCHED.get(root)


def _unfetched(root: str) -> str | None:
    """What a row says where fetch_once() failed, so that the merge-base it goes by may be too old to hold a file the PR
    moves away (TD-501). None where the fetch did not fail, and in a clone with no ``origin``: nothing can be fetched
    there, now or later, so what it holds is all there is to judge by."""
    why = fetch_once(root)
    if not why or git(["config", "--get", "remote.origin.url"], cwd=root) is None:
        return None
    return f"the default branch as it stands was not read, since git fetch origin failed ({why}): run it again"


_Row = Callable[[dict[str, Any], "str | None"], dict[str, Any]]


def _base_fetched(*held: str, docs_only: bool = True) -> Callable[[_Row], _Row]:
    """For a row judged from an open PR's merge-base: fetch first, and where that failed give no status of ``held``, those
    a base too old can make wrong (TD-501). A pass is then unknown, and an n/a _unseen_status(), or unknown too for a row that
    looks beyond ``docs/`` (``docs_only`` false), each with the reason."""
    def wrap(judge: _Row) -> _Row:
        @functools.wraps(judge)
        def judged(pr: dict[str, Any], root: str | None = None) -> dict[str, Any]:
            why = _unfetched(root) if root and pr["state"] != "merged" else None
            got = judge(pr, root)
            if not why or got["status"] not in held:
                return got
            status = _unseen_status(pr, why) if docs_only and got["status"] == "na" else "unknown"
            return row(got["rule"], status, f"not checked: {why}. As this clone has it: {got['detail']}")
        return judged
    return wrap


def landed(root: str, wt: str | None, branch: str, fetch: bool = True) -> bool | None:
    """cadence §1 scoped diff: the branch's own files identical to origin/<default>.
    The names go back to git with --literal-pathspecs, here and below: it reads `:foo` as a
    pattern for `foo`, and finds no difference in a file that is not there (TD-559).
    fetch=False reads origin/<default> as it stands (check_base.py at SessionStart,
    which must not touch the network — the attention hook fetched just before it)."""
    if fetch:
        fetch_once(root)
    ref = default_ref(root)
    base = git(["merge-base", ref, branch], cwd=root)
    if not base:
        return None
    files = git(["diff", "--name-only", "-z", base.strip(), branch], cwd=root)
    if files is None:
        return None
    names = [f for f in files.split("\0") if f]
    if not names:
        return False  # nothing committed is not landed
    p = subprocess.run(
        ["git", "--literal-pathspecs", "diff", "--quiet", ref, branch, "--", *names],
        cwd=root,
        capture_output=True,
        check=False,
    )
    return p.returncode == 0


def _patch_id_lines(root: str, args: list[str]) -> list[list[str]] | None:
    """`git patch-id --stable` of what `git <args>` prints, as [patch-id, commit] for each patch, or None where
    git fails. `args` is a porcelain `diff`, `show` or `log`, given `--no-color` here: under a person's
    `color.ui`/`color.diff = always` git colours it even into this pipe, and `git patch-id` finds no patch in
    coloured text (TD-310). A file name in `args` is that file's, never a pattern (TD-559).
    The diff stays bytes: it holds lines of the files, which need not be UTF-8 (TD-552)."""
    try:
        diff = subprocess.run(["git", "--literal-pathspecs", args[0], "--no-color", *args[1:]], cwd=root, env=GIT_ENV,
                              capture_output=True, timeout=60, check=False)
    except (OSError, subprocess.TimeoutExpired):
        return None
    if diff.returncode != 0:
        return None
    p = subprocess.run(["git", "patch-id", "--stable"], input=diff.stdout, cwd=root, capture_output=True, check=False)
    if p.returncode != 0:
        return None
    return [line.split()[:2] for line in p.stdout.decode("ascii").splitlines() if line.strip()]


def _patch_id(root: str, args: list[str]) -> str | None:
    """The patch-id of the one diff `git <args>` prints, or None where there is none."""
    lines = _patch_id_lines(root, args)
    return lines[0][0] if lines else None


_COMMIT_MARK = re.compile(r"(?:\A|(?<=\0))\x01([0-9a-f]{40,64})(?=\0|\n|\Z)")


def _commit_files(listing: str) -> list[tuple[str, frozenset[str]]]:
    """[(sha, the file names it changed)] of a `git log --name-only -z --format=%x01%H`. A mark counts
    only where a record starts, so a file name that holds \\x01 splits nothing."""
    parts = _COMMIT_MARK.split(listing)
    return [(sha, frozenset(f.strip("\n") for f in rest.split("\0")) - {""})
            for sha, rest in zip(parts[1::2], parts[2::2], strict=True)]


def _listable(names: list[str]) -> bool:
    """Whether a listing's names can be compared with these: _commit_files() strips the newline git
    writes after a commit's mark, so a name that begins or ends with one is not told apart."""
    return not any("\x01" in f or f != f.strip("\n") for f in names)


class MainLine:
    """origin/<default>'s first-parent commits and the files each changed, for a caller that asks
    landed_since_edited() of many branches (the reaper, TD-362): each commit is read once, back to the
    oldest merge-base asked about, where one branch at a time had main's history read again for each.
    The tip is fixed when this is made, so a fetch in the middle of a run moves no answer."""

    def __init__(self, root: str) -> None:
        self.root = root
        ref = default_ref(root)
        self.ref = (git(["rev-parse", "--verify", "-q", f"{ref}^{{commit}}"], cwd=root) or "").strip() or ref
        self.commits = []       # (sha, files), newest first
        self.at = {}            # sha -> its place in commits
        self.unreadable = False
        self.patches = {}       # a branch's names -> {sha: its patch-id over them, or None}

    def candidates(self, base: str, names: list[str]) -> list[str] | None:
        """The commits in base..tip that changed every one of `names`, or None when this list cannot
        say, and the caller asks git for this branch alone."""
        if self.unreadable or not _listable(names):
            return None
        # What is not in base's history is the newest n of the line, wherever base itself lies (a
        # merge-base may be on a merged side branch, and so not on the line at all).
        n = self.at.get(base)
        if n is None:
            count = git(["rev-list", "--count", "--first-parent", f"{base}..{self.ref}"], cwd=self.root)
            if count is None:
                return None
            n = int(count)
        if n > len(self.commits) and not self._read(n):
            return None
        want = set(names)
        return [sha for sha, files in self.commits[:n] if want <= files]

    def _read(self, n: int) -> bool:
        """Extend the list to n commits. Read as bytes: one file name on main that is not UTF-8 must
        not cost every branch its answer. `--no-renames`: a rename would list the new name alone."""
        have = len(self.commits)
        try:
            p = subprocess.run(["git", "log", "--first-parent", "--no-diff-merges", "--no-renames", "--name-only",
                                "-z", "--format=%x01%H", f"--skip={have}", "-n", str(n - have), self.ref],
                               cwd=self.root, env=GIT_ENV, capture_output=True, timeout=60, check=False)
        except (OSError, subprocess.TimeoutExpired):
            p = None
        more = _commit_files(os.fsdecode(p.stdout)) if p and p.returncode == 0 else []
        if len(more) != n - have:   # a git without `--no-diff-merges`, among others: not asked again
            self.unreadable = True
            return False
        self.commits += more
        self.at.update((sha, have + i) for i, (sha, _) in enumerate(more))
        return True


def _main_patch_ids(root: str, base: str, ref: str, names: list[str], cands: list[str] | None = None,
                    known: dict[str, str | None] | None = None) -> set[str] | None:
    """The patch-ids, over `names`, of the first-parent commits in base..ref that could carry
    the branch's patch — or None when they cannot be had this way (a git without
    `--no-diff-merges`), and the caller asks commit by commit. TD-078: one `git show` and one
    `git patch-id` per commit on main was 46 of the reaper's 49 s in a repo with five old
    branches. Two cuts: only a commit that touches EVERY one of `names` is a candidate (a
    patch over fewer files is another patch; listing names costs no diff), and the
    candidates' diffs go through one `git log -p | git patch-id`. Merges are left out, as
    `git show <merge> -- <names>` gives them no patch-id either. `cands`: the first cut, already
    made by a MainLine; `known`: the patch-ids it has over these `names`, added to here, since many
    branches change the same one or two busy files."""
    if cands is None:
        if not _listable(names):
            return None  # a name the listing below cannot be split on: ask commit by commit
        listing = git(["--literal-pathspecs", "log", "--first-parent", "--no-diff-merges", "--name-only", "-z", "--format=%x01%H",
                       f"{base}..{ref}", "--", *names], cwd=root)
        if listing is None:
            return None
        want = set(names)
        cands = [sha for sha, files in _commit_files(listing) if files == want]
    known = {} if known is None else known
    new = [sha for sha in cands if sha not in known]

    def ask(some: list[str]) -> dict[str, str | None] | None:
        # an explicit format: under a user's format.pretty the message is not indented, and a
        # diff pasted into one would be patch-id'd as the commit's own
        lines = _patch_id_lines(root, ["log", "--no-walk=unsorted", "--no-diff-merges", "--format=commit %H", "-p",
                                       *some, "--", *names])
        if lines is None:
            return None
        got = {sha: pid for pid, sha in lines}
        return {sha: got.get(sha) for sha in some}   # None: no patch over these names

    # A hundred commits an argv, four at a time: 752 candidates in one 3.7 MB file took 8 s in one go.
    with ThreadPoolExecutor(4) as pool:
        for got in pool.map(ask, [new[i:i + 100] for i in range(0, len(new), 100)]):
            if got is None:
                return None
            known.update(got)
    return {pid for sha in cands if (pid := known[sha]) is not None}


def landed_since_edited(root: str, branch: str, squash: str | None = None,
                        main: MainLine | None = None) -> Literal["yes", "reverted", False]:
    """TD-059: the scoped test answers "is the branch's content on main NOW", so a branch
    whose squash later had its files edited again on main reads "not landed" forever. The
    second question — did it land on main, which has edited those files since?

    Returns "yes", "reverted" (it landed, and main's tip has undone it: those files are
    back to the merge-base — work someone decided against, or that still needs doing, never
    "done"), or False. A known squash decides alone: it must be on main (an ancestor of
    origin/<default>, not a commit merged elsewhere) and carry exactly the branch's files;
    when it differs, nothing looser is consulted. Unknown squash: offline, a first-parent
    commit on main since the merge-base whose diff over the branch's files has the branch's
    own patch-id. A coincidental identical change on main still matches — the accepted cost
    of answering offline. `main`: a MainLine, from a caller that asks about many branches; the
    answers are the same without it."""
    ref = main.ref if main else default_ref(root)
    base = git(["merge-base", ref, branch], cwd=root)
    if not base:
        return False
    base = base.strip()
    names = [f for f in (git(["diff", "--name-only", "-z", base, branch], cwd=root) or "").split("\0") if f]
    if not names:
        return False
    found = False
    if squash and git(["cat-file", "-e", f"{squash}^{{commit}}"], cwd=root) is not None:
        on_main = subprocess.run(["git", "merge-base", "--is-ancestor", squash, ref],
                                 cwd=root, capture_output=True, check=False).returncode == 0
        same = subprocess.run(["git", "--literal-pathspecs", "diff", "--quiet", squash, branch, "--", *names],
                              cwd=root, capture_output=True, check=False).returncode == 0
        if not (on_main and same):
            return False
        found = True
    else:
        cands = main.candidates(base, names) if main else None
        if cands == []:
            return False   # no commit on main touched all of its files: no patch to compare
        mine = _patch_id(root, ["diff", base, branch, "--", *names])
        if mine is None:
            return False
        ids = _main_patch_ids(root, base, ref, names, cands,
                              main.patches.setdefault(tuple(names), {}) if main else None)
        if ids is not None:
            found = mine in ids
        else:
            commits = git(["--literal-pathspecs", "rev-list", "--first-parent", f"{base}..{ref}", "--", *names], cwd=root) or ""
            found = any(_patch_id(root, ["show", "--format=", c, "--", *names]) == mine
                        for c in commits.split())
    if not found:
        return False
    undone = subprocess.run(["git", "--literal-pathspecs", "diff", "--quiet", base, ref, "--", *names],
                            cwd=root, capture_output=True, check=False).returncode == 0
    return "reverted" if undone else "yes"


def _judge_worktree(pr: dict[str, Any], root: str, wt: str | None, branch: str) -> dict[str, Any]:
    """The row of a merged PR whose branch is checked out here, in ``wt``."""
    status = git(["status", "--porcelain", "--untracked-files=all"], cwd=wt)
    if status is None:
        return row("worktree", "unknown", f"cannot read {wt}")
    if status.strip():
        n = len(status.strip().splitlines())
        return row(
            "worktree",
            "fail",
            f"{wt} still has {n} modified/untracked file(s) after the merge (scratch must not be lost: cadence.md §1.5)",
        )
    ok = landed(root, wt, branch)
    if ok is None:
        return row("worktree", "unknown", f"cannot compute landed for {branch}")
    if ok:
        return row(
            "worktree",
            "pass",
            f"{wt} is clean and landed (reapable; the anchor's next pull removes it)",
        )
    since = landed_since_edited(root, branch, pr.get("merge_sha"))
    if since == "yes":
        return row(
            "worktree",
            "pass",
            f"{wt} is clean and landed, and main has edited its files since (TD-059) — "
            "reapable (the reaper asks the same question)",
        )
    if since == "reverted":
        return row(
            "worktree",
            "fail",
            f"{wt}: {branch} landed and main has since reverted it — decide whether the work is "
            "still wanted before removing the worktree",
        )
    return row(
        "worktree", "fail", f"{wt} has commits on {branch} that are not on {default_ref(root)}"
    )


def row_worktree(pr: dict[str, Any], root: str | None) -> dict[str, Any]:
    if pr["state"] != "merged":
        why = "closed unmerged"
        if pr["state"] != "closed":
            why = "open PR — the worktree is in use"
        return row("worktree", "na", why)
    if not root:
        return row("worktree", "na", "no clone here")
    branch = pr["head"]
    wts = worktrees(root)
    if branch not in wts and (
        git(["rev-parse", "--verify", "-q", f"refs/heads/{branch}"], cwd=root) is None
    ):
        # Not this machine's branch: the PR was made elsewhere, and whatever worktree it
        # lives in there — clean or dirty — is out of sight. `pass` would give --since a
        # green row for work this check never saw.
        return row("worktree", "na", f"{branch} is not a local branch here")
    if branch not in wts:
        return row("worktree", "pass", f"no local worktree on {branch}")
    return _judge_worktree(pr, root, wts[branch], branch)


def row_pushed(pr: dict[str, Any], root: str | None) -> dict[str, Any]:
    if pr["state"] in ("merged", "closed"):
        return row("pushed", "na", pr["state"])
    if not root:
        return row("pushed", "na", "no clone here")
    branch = pr["head"]
    if git(["rev-parse", "--verify", "-q", f"refs/heads/{branch}"], cwd=root) is None:
        return row("pushed", "na", f"{branch} is not a local branch here")
    if (
        git(["rev-parse", "--verify", "-q", f"refs/remotes/origin/{branch}"], cwd=root)
        is None
    ):
        return row("pushed", "fail", f"{branch} has never been pushed")
    ahead = git(["rev-list", "--count", f"origin/{branch}..{branch}"], cwd=root)
    if ahead is None:
        return row("pushed", "unknown", "rev-list failed")
    n = int(ahead.strip() or 0)
    if n:
        return row(
            "pushed", "fail", f"{n} local commit(s) on {branch} not on origin (§3)"
        )
    return row("pushed", "pass", f"{branch} is pushed")


def _origin_hook(root: str, ref: str) -> tuple[bool, str | None]:
    """(known, blob sha or None) of an EXECUTABLE deploy hook at `ref`; known is False
    when `ref` cannot be read at all."""
    out = git(["ls-tree", ref, "--", DEPLOY_HOOK.replace(os.sep, "/")], cwd=root)
    if out is None:
        return False, None
    parts = out.split()
    if len(parts) >= 3 and parts[0] == "100755":
        return True, parts[2]
    return True, None


def row_deploy(pr: dict[str, Any], root: str | None) -> dict[str, Any]:
    if not root:
        return row("deploy", "na", "no clone here")
    hook = os.path.join(root, DEPLOY_HOOK)
    here = os.path.isfile(hook) and os.access(hook, os.X_OK)
    # TD-076: the hook is the consumer's, and this row used to answer from whatever the
    # invoker's checkout held — a checkout behind its remote, where the hook had not
    # arrived yet, turned a `fail` into `na` (seen in a consumer, across six PRs). So ask origin too.
    fetch_once(root)
    ref = default_ref(root)
    known, theirs = _origin_hook(root, ref)
    if known:
        mine = (git(["hash-object", "--", hook], cwd=root) or "").strip() if here else None
        # Behind = origin changed the hook after this checkout's merge-base with it. A
        # branch that is merely behind, or that changed the hook itself while origin's
        # stood still, runs its own: its difference is the branch's, not staleness.
        base = (git(["merge-base", ref, "HEAD"], cwd=root) or "").strip()
        moved = not base or _origin_hook(root, base) != (True, theirs)
        if moved and mine != theirs:
            what = "has none" if not here else "has a different one"
            if not theirs:
                what = f"has one {ref} has since removed"
            return row(
                "deploy",
                "unknown",
                f"this checkout is behind {ref} and {what}: {DEPLOY_HOOK} — "
                f"pull, or run the check from a checkout at {ref}",
            )
    if not here:
        return row(
            "deploy", "na", f"no executable {DEPLOY_HOOK} (cadence.md §5.1, adapt per repo)"
        )
    sha = pr.get("merge_sha") or pr.get("head_sha") or ""
    try:
        p = subprocess.run(
            [hook, str(pr["number"]), sha],
            cwd=root,
            capture_output=True,
            text=True,
            timeout=120,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired) as e:
        return row("deploy", "unknown", f"{DEPLOY_HOOK}: {e}")
    msg = (
        (p.stdout.strip() or p.stderr.strip()).splitlines()[-1]
        if (p.stdout.strip() or p.stderr.strip())
        else ""
    )
    status = {0: "pass", 1: "fail", 2: "na"}.get(p.returncode, "unknown")
    return row("deploy", status, msg or f"{DEPLOY_HOOK} exit {p.returncode}")


# --- driver -----------------------------------------------------------------------

# --- direct commits (TD-040) -------------------------------------------------------
# §4's carve-outs let three kinds of commit reach the default branch without a PR, each
# "audited in review" — but a direct push has no review. This is that audit: every
# first-parent commit in the --since window that no PR made is classified by what it
# touches, and anything outside the carve-outs is a fail ("landed without review").
BOARD_DIR = "docs/user_attention"  # the board (ledgerboard v3.0, TD-263): README.md, <id>.md, archive/<YYYY-MM>/<id>.md
BOARD = BOARD_DIR  # what a writer's --board names
BOARD_STUB = "docs/user_attention.md"  # the stub beside it (a v2 board's file before its split)
BOARD_V2_ARCHIVE = "docs/user_attention_archive.md"  # a v2 board's archive; no writer writes it once split
LEDGER = "docs/technical_debt.md"  # its rank file, the pick order (TD-119), is named from it by ledgerboard's rank_path()
LEDGER_DIR = "docs/ledger"  # a split ledger (TD-160): rank_path() names its rank file inside it
LEDGER_README = f"{LEDGER_DIR}/README.md"  # its preamble: the version it declares and, in a moved repo, who may be asked
UNNUMBERED = f"{LEDGER_DIR}/unnumbered/"  # a moved repo's entries with no number yet, one file each (TD-396)
SWEEP_STAMPS = ("Swept", "Swept-deep")  # the stamp lines a sweep writes (cadence §3); their shape is ledgerboard's


def _lb() -> ModuleType:
    """The board format, defined once: the sibling SYNC package ledgerboard/ (ShiftLead/ledgerboard),
    imported when a board is read — as this script imports its other siblings — so the rows that
    read no board run without it."""
    here = os.path.dirname(os.path.abspath(__file__))
    if here not in sys.path:
        sys.path.insert(0, here)
    import ledgerboard  # sibling SYNC file

    return ledgerboard


def _ids():  # noqa: ANN202 — a module, imported when it is asked for
    """The form of an entry's id, defined once: the sibling SYNC script entry_id.py (TD-358), imported as _lb() is."""
    _lb()
    import entry_id
    return entry_id


def ledger_names(root: str | None, *refs: str | None) -> tuple[str, ...]:
    """The prefixes the ledgers at ``refs`` name their entries with (cadence.md §2.2), ``TD`` among them. A ref this
    clone does not have gives none: the rows that read it say so. Raises Unreadable where a ledger is there and cannot
    be read, since with ``TD`` alone a title that names an entry reads as naming none (TD-479)."""
    def at(top: str, ref: str) -> tuple[str, ...]:
        return _ids().names_in(lambda path: _show(top, ref, path))
    return tuple(dict.fromkeys(x for ref in refs if root and ref and _has(root, ref) for x in at(root, ref))) or (_ids().TD,)


def _has(root: str, ref: str) -> bool:
    """Whether this clone has the commit ``ref`` names."""
    return git(["cat-file", "-e", f"{ref}^{{commit}}"], cwd=root) is not None


def pr_ids(pr: dict[str, Any], root: str | None) -> tuple[tuple[str, ...], dict[int, str]]:
    """(the prefixes a PR's words may name an entry with, its entries' ids by number, as their headings spell them): the
    default branch's ledger's and those of the commit the PR is judged at. A repo with no name of its own has no
    spelling to look up, so its ledger is not read here."""
    sha = pr.get("merge_sha") if pr.get("state") == "merged" else pr.get("head_sha")
    if root and sha and not _has(root, sha):
        fetch_once(root)
    refs = [r for r in (sha, default_ref(root)) if r and _has(root, r)] if root else []
    names = ledger_names(root, *refs)
    if not root or set(names) == {_ids().TD}:
        return names, {}
    import ledger as L  # sibling SYNC script: the ledger in either layout, read at a ref
    return names, _ids().spelled(*(t for r in refs for t in ledger_pair_at(L, root, r)[:2]))


def title_entries(pr: dict[str, Any]) -> dict[int, str]:
    """{number: id} of the entries a PR's title names: with ``TD`` or a prefix of the open scope (check_pr()), each
    spelled as its entry is, else as the title has it."""
    spelled = pr.get("spelled") or {}
    return {n: spelled.get(n) or _ids().spell(n, m["name"])
            for m in _ids().word(_ids().here()).finditer(pr.get("title") or "") for n in [int(m["n"])]}


def rank_file(root: str | None, pr: dict[str, Any]) -> str:
    """The rank file of the ledger the PR's commit holds (TD-170): ``docs/ledger/rank.yml`` where that
    tree has a split ledger, else v1's beside LEDGER — also when there is no root or commit to read. The listing alone
    says which, so a ``docs/ledger/`` whose object is lost is a split ledger still. Where ``docs/`` itself cannot be
    listed it is v1's too: a rank write is then taken for no rank write, and so is judged as any other PR (TD-479)."""
    sha = pr.get("merge_sha") if pr.get("state") == "merged" else pr.get("head_sha")
    if root and sha:
        fetch_once(root)
    listed = git(["ls-tree", "-z", "--full-tree", sha, "--", LEDGER_DIR], cwd=root) if root and sha else None
    return _lb().rank_path(LEDGER_DIR if (listed or "").split()[1:2] == ["tree"] else LEDGER)


HUNK_RE = re.compile(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@")
_PR_MERGE_SHAS = set()  # merge commits of the PRs the --since listing returned


def default_branch(root: str | None) -> str:
    """The repo's default branch NAME — cadence.md §9 "Default-branch rule": the first of
    origin/HEAD's target, init.defaultBranch, main, master that exists on origin (an
    unset or dangling origin/HEAD falls through); else main. Parity: the shell default_branch() copies and the other Python scripts
    follow the same rule; tests/test_default_branch.sh runs every copy."""
    head = git(["symbolic-ref", "-q", "--short", "refs/remotes/origin/HEAD"], cwd=root)
    cfg = git(["config", "init.defaultBranch"], cwd=root)
    for b in ((head or "").strip().removeprefix("origin/"), (cfg or "").strip(), "main", "master"):
        if b and git(["rev-parse", "--verify", "-q", f"refs/remotes/origin/{b}"], cwd=root) is not None:
            return b
    return "main"


def default_ref(root: str | None) -> str:
    return f"origin/{default_branch(root)}"


def _board_diff(root: str, sha: str, path: str) -> tuple[list[str], list[tuple[int, str]]] | None:
    """(removed lines, [(new line number, added line)]) of the board (or `path`) in `sha`, or None.
    Only lines inside a hunk count: `---`/`+++` are file headers before the first `@@`, and inside a hunk
    they are a removed `--…` or an added `++…` line (TD-238)."""
    out = git(["diff", "-U0", "--no-color", f"{sha}^", sha, "--", path], cwd=root)
    if out is None:
        return None
    removed, added, nxt, in_hunk = [], [], 0, False
    for line in out.splitlines():
        m = HUNK_RE.match(line)
        if m:
            nxt, in_hunk = int(m.group(1)), True
        elif not in_hunk:
            continue
        elif line.startswith("-"):
            removed.append(line[1:])
        elif line.startswith("+"):
            added.append((nxt, line[1:]))
            nxt += 1
    return removed, added


class Unreadable(ValueError):
    """What git cannot give of a commit: the commit, or a file its tree lists. Never a file that is not there."""


def _there(root: str, sha: str, path: str) -> bool:
    """Whether the tree at ``sha`` lists a file at ``path``, by the listing alone: one whose object is lost is there still.
    Raises Unreadable where git cannot read the commit, or a directory on the way (TD-471)."""
    listed = git(["ls-tree", "-z", "--full-tree", sha, "--", path], cwd=root)
    if listed is None:
        raise Unreadable(f"git cannot read the commit {sha}")
    return listed.split()[1:2] == ["blob"]


def _show(root: str, sha: str, path: str) -> str | None:
    """The text of ``path`` at ``sha``, or None where that tree has no such file. Raises Unreadable where git cannot read
    the commit or the file, or the file is no text, so that no caller takes that for a file that is not there (TD-453)."""
    if not _there(root, sha, path):
        return None
    try:
        text = git(["show", f"{sha}:{path}"], cwd=root)
    except UnicodeDecodeError:
        raise Unreadable(f"{path} at {sha} is not text") from None
    if text is None:
        raise Unreadable(f"git cannot read {path} at {sha}")
    return text


# --- the board as a directory (ledgerboard v3.0, TD-263) ------------------------------------------------------
# The board is docs/user_attention/: README.md (the preamble and its stamps), one <id>.md per open item, and
# archive/<YYYY-MM>/<id>.md per closed one; docs/user_attention.md is the stub a reader is pointed at. A board
# check reads a commit's board as a tree — README.md and every file directly in the directory, the archive/ paths
# the change names, and the v2 pair where the tree still has it — through ledgerboard's load_board(), and pairs
# items across two trees by id (TD-098's plan, *Consumers*; TD-095's plan, *Consumers*).


def board_path(path: str) -> bool:
    """Whether a repo path is the board's: a file under BOARD_DIR, the stub, or the v2 archive."""
    return path.startswith(BOARD_DIR + "/") or path in (BOARD_STUB, BOARD_V2_ARCHIVE)


def _tree_ls(tree: Mapping[str, str]) -> Callable[[str], list[str] | None]:
    """A {path: text} tree's ``ls`` as load_board() takes it: the names directly under a path, each subdirectory
    once as ``<name>/``; None when no path of the tree lies under it."""
    def ls(path: str) -> list[str] | None:
        pre = path.rstrip("/") + "/"
        under = [k[len(pre):] for k in tree if k.startswith(pre)]
        return sorted({x.split("/", 1)[0] + "/" if "/" in x else x for x in under if x}) if under else None
    return ls


def board_of(tree: Mapping[str, str]) -> Board:
    """The board a {path: text} tree holds, through load_board(): at BOARD_DIR when the tree holds a file under
    it, else at the v2 path (a v2 board file, or nothing: an empty Board, form None)."""
    pre = BOARD_DIR + "/"
    path = BOARD_DIR if any(k.startswith(pre) for k in tree) else BOARD_STUB
    return _lb().load_board(path, _tree_ls(tree), tree.get)


def _board_tree(root: str, sha: str, files: Iterable[str] = ()) -> dict[str, str] | None:
    """{path: text} of the board at ``sha``: every file directly in BOARD_DIR (README.md and the open items), the
    archive/ paths ``files`` names that the tree has, and the stub and v2 archive where it has them. None when the
    commit or a file cannot be read."""
    if git(["rev-parse", "--verify", "-q", f"{sha}^{{commit}}"], cwd=root) is None:
        return None
    listing = git(["ls-tree", "-z", sha, BOARD_DIR + "/"], cwd=root)
    if listing is None:
        return None
    paths = [e.split("\t", 1)[1] for e in listing.split("\0") if "\t" in e and e.split()[1] == "blob"]
    paths += [f for f in files if f.startswith(BOARD_DIR + "/" + _lb().BOARD_ARCHIVE + "/")]
    paths += [BOARD_STUB, BOARD_V2_ARCHIVE]
    tree = {}
    for p in dict.fromkeys(paths):
        try:
            text = _show(root, sha, p)
        except Unreadable:
            return None
        if text is not None:
            tree[p] = text
    return tree


def moved_at(root: str, sha: str) -> bool:
    """Whether the repo at ``sha`` is a moved one, its ledger declaring ``Ledgerboard: 4``: what needs the person is on
    its entries, and its board, if it has one, holds notes alone (TD-395). A PR is judged by its base's answer; the one
    that moves the repo has a base that is not and a head that is. A ledger with no README.md has not moved; raises
    Unreadable where that cannot be told."""
    import ledger as L  # sibling SYNC script
    return L.is_moved(_show(root, sha, LEDGER_README))


def _asking_tree(root: str, sha: str, files: Iterable[str] = ()) -> dict[str, str] | None:
    """The board tree whose README.md says at ``sha`` who may be asked, who may answer for them and what answers nothing
    (`People:`, `Delegates:`, `Not answers:`): the board's own, or in a moved repo one made of the
    ledger's lines, which board_of() then reads alike. None when it cannot be read."""
    try:
        if not moved_at(root, sha):
            return _board_tree(root, sha, files)
        readme = _show(root, sha, LEDGER_README)
    except Unreadable:
        return None
    lb = _lb()
    return {f"{BOARD_DIR}/{lb.BOARD_README}": "\n".join(lb._ledger_lines(readme or ""))}


def _as_v3(board: Board, tree: Mapping[str, str]) -> Board | None:
    """A v2 board (form "file") as the v3 board its split gives (ledgerboard's split_board()), so a change across
    a split pairs its items by id; any other board as it is. None when the v2 board does not split."""
    if board.form != "file":
        return board
    lb = _lb()
    try:
        files = lb.split_board(tree.get(BOARD_STUB) or "", tree.get(BOARD_V2_ARCHIVE) or "")
    except lb.Refused:
        return None
    return board_of({f"{BOARD_DIR}/{k}": v for k, v in files.items()})


def _closes(base: Any, head: Any) -> dict[str, str]:  # two ledgerboard Boards
    """The items a change closes, each open path to its archived one, both written from the board's directory, as
    ledgerboard's _diff_moves(), the test its verdicts apply, reads them off two trees' paths. From
    ledgerboard v4.0 a close rewrites the closed item's own relative links for its new directory, and points every link
    to it in the board's other files at the archived file (TD-346)."""
    pre = BOARD_DIR + "/"
    was, now = ({pre + it.path: "" for it in [*b.items, *b.closed] if it.path} for b in (base, head))
    return {old[len(pre):]: new[len(pre):] for old, new in _lb()._diff_moves(was, now).items()}


def _relinked(text: str, frm: str, to: str, moves: dict[str, str]) -> str:
    """``text`` of the board file ``frm``, now at ``to``, its links rewritten as the closes in ``moves`` rewrite
    them: ledgerboard's relink(), never a second one."""
    return _lb().relink(text, os.path.dirname(frm), os.path.dirname(to), moves)


def writers_made(base: str, head: str, frm: str = "", to: str = "", moves: dict[str, str] | None = None) -> bool:
    """True when replaying the net change of the fields an edit writes (Due:, Hide until:, new replies, Decided:,
    Closed:) through ledgerboard's edit_item(), in the writers' order (due, snooze, each new reply oldest first,
    decide, done; the replies also after decide; a decide that closes its gate item last), on the item file
    ``base`` or on canonical_item_file(base) (fmt first), gives ``head`` byte for byte (design §3 rule 1). A
    field no writer writes (an impossible date) is simply not writer-made.

    With ``moves`` (_closes()), the file went from ``frm`` to ``to`` in a change that made them: the whole replayed
    text is relinked, last, as the writer does (a code span can run across header lines)."""
    try:
        return _writers_made(base, head, frm, to, moves or {})
    except ValueError:
        return False


def _writers_made(base: str, head: str, frm: str, to: str, moves: dict[str, str]) -> bool:
    if moves:   # the head's words as they were given, before the close rewrote their links
        given = _relinked(head, to, frm, {new: old for old, new in moves.items()})
        # and as the head has them: undoing a relink respells a link the close left alone (`./archive/…`)
        return any(_replayed(base, h, head, lambda t: _relinked(t, frm, to, moves)) for h in dict.fromkeys((given, head)))
    return _replayed(base, head, head, lambda t: t)


def _replayed(base: str, fields: str, head: str, last: Callable[[str], str]) -> bool:  # noqa: C901 — writers_made()'s one replay
    """Whether replaying the net change from ``base`` to ``fields``, two item files' text, and then ``last`` over the
    whole gives ``head``."""
    lb = _lb()
    b, h = lb.parse_item(base), lb.parse_item(fields)
    if b is None or h is None or b.closed is not None:
        return False  # the writers edit open items only
    if h.closed is not None and h.closed[0] is None:
        return False
    starts = [base]
    try:
        fmt = lb.canonical_item_file(base)
        if fmt != base:
            starts.append(fmt)
    except lb.Refused:
        pass
    for s in starts:
        fb = lb.parse_item(s)
        if fb is None or h.replies[: len(fb.replies)] != fb.replies:
            continue
        pre = []
        if h.due != fb.due:
            if h.due is None:
                continue  # no writer removes a Due:
            pre.append(("due", {"to": h.due}))
        if h.hide_until != fb.hide_until:
            if h.hide_until is None:
                continue
            pre.append(("snooze", {"to": h.hide_until}))
        reps = [("reply", {"reply": w, "by": by, "today": dt.date.fromisoformat(d)})
                for by, d, w in h.replies[len(fb.replies):]]
        dec = []
        if (h.decided, h.decided_by, h.decided_delegate) != (fb.decided, fb.decided_by, fb.decided_delegate):
            if h.decided is None:
                continue
            dec = [("decide", {"answer": h.decided[0], "by": h.decided_by, "today": h.decided[1],
                               "delegate": h.decided_delegate})]  # v3.4: a delegated answer's own form (TD-292)
        done = [("done", {"why": h.closed[1], "today": h.closed[0]})] if h.closed else []
        orders = [pre + reps + dec + done, pre + dec + reps + done]
        if h.closed and dec:
            orders.append(pre + reps + [("decide", {**dec[0][1], "close": True})])
        for order in orders:
            cur = s
            try:
                for act, kw in order:
                    cur = lb.edit_item(cur, act, **kw)
            except (lb.Refused, ValueError):
                continue
            if last(cur) == head:
                return True
    return False


def _people_check(base: Board, head: Board) -> list[tuple[str, str]]:
    """Rule 6: the People: line's faults fail only when the change touches that line (README.md's)."""
    lb = _lb()

    def ppl(board: Board) -> list[str]:
        return [ln for ln in (board.preamble or "").splitlines() if lb.PEOPLE_RE.match(ln)]
    touched = ppl(base) != ppl(head)
    out = []
    for _, why in lb.people_problems(head):
        if why.startswith("ℹ"):
            continue
        out.append(("fail" if touched else "info", f"People: {why}" + ("" if touched else " (untouched by this PR)")))
    return out


def _add_decide_command(context: str, lifts: bool) -> str:
    """The `board_edit.py add` that writes a decide, which runs once its ``<…>`` are filled (TD-465); ``lifts``: its
    Context names a gate, so it says which answer ends the wait."""
    lift = ' --lift "<a>"' if lifts else ""
    more = (", with a `--lift` for each answer that ends the wait" if lifts else "") + ", an apostrophe in --detail as \\u0027"
    return (f'`{_command("board_edit.py")} add --board {BOARD} --kind decide --context "{context}" '
            '--text "<the Ask: one question>" --due <date> --answer "<a> — <who acts>" --answer "<b> — <who acts>"'
            f"{lift} --detail '{{\"context\": [\"<what happened>\"], \"question\": \"<the question>\", "
            f"\"recommended\": \"<the answer you recommend, and why>\"}}' --no-commit`{more}")


def _done_command(item_id: str) -> str:
    return f'`{_command("board_edit.py")} done --board {BOARD} --id {item_id} --why "<why>"`'


def _decide_fix(it: Any, closed: bool) -> str:  # a ledgerboard BoardItem
    """The commands that write an item's Decided: anew (TD-465). `decide` replaces the one an open item has, and
    refuses a closed item, which is opened by hand first."""
    delegate = f' --delegate "{it.decided_delegate}"' if it.decided_delegate else ""
    cmd = (f'`{_command("board_edit.py")} decide --board {BOARD} --id {it.id} --answer "<answer>" --by "<person>"{delegate}` '
           "(add `--own-words` where the answer is none the item offers")
    if it.context and _lb().CONTEXT_GATE_RE.search(it.context):
        cmd += "; one that lifts the gate is theirs to write, in their own session"
    cmd += ")"
    if not closed:
        return cmd
    return (f"`decide` takes no closed item: move its file back to {BOARD}/{it.id}.md without its Closed: line and "
            f"commit that, then {cmd}, then, if it is still open, {_done_command(it.id)}")


def _decided_check(it: Any, people: list[str] | None, what: str, board: Any = None,  # a ledgerboard BoardItem and Board
                   closed: bool = False) -> str | None:
    """Rule 3: a new or changed Decided: carries its `by <person>`, on People: where the board has one. A
    delegated one (ledgerboard v3.4, TD-292), `by <delegate> for <person> (<scope>)`, also stands only where
    ledgerboard's delegate_problem() finds no fault on ``board``, the board as the change leaves it: the item has
    that `Scope`, a faultless `Delegates:` grant covers it, and its person may answer it. ``closed``: the change
    leaves the item closed."""
    if it.decided is None:
        return None
    by = it.decided_by
    if not by:
        return f"{what}: its Decided: names no `by <person>` — write it with {_decide_fix(it, closed)}"
    if people is not None and by.lower() not in {p.lower() for p in people}:
        return f"{what}: its Decided: is by {by}, who is not on the board's People: — {_decide_fix(it, closed)}"
    delegate = it.decided_delegate
    if delegate is not None and board is not None:
        why = _lb().delegate_problem(board, it, delegate, by)
        if why:
            return f"{what}: its delegated Decided: by {delegate} for {by} does not stand ({why})"
    return None


def _scoped(it: BoardItem | None) -> str | None:
    """The item's `Scope` header value as written (ledgerboard v3.4), or None when its file has no such line: the
    kind of decision a delegate may answer. Read from the raw text, so a line the module reads as no name still
    counts (TD-292)."""
    if it is None:
        return None
    if it.scope is not None:
        return it.scope
    parts = (it.raw or "").split("\n\n")
    head = parts[1] if len(parts) > 1 else ""   # the header block: after the heading, to the first blank line
    m = re.search(r"^\*\*Scope:\*\*[ \t]*(.*?)[ \t]*$", head, re.M)
    return None if m is None else m.group(1)


_DECIDE_LEADS = {"context": "Context", "question": "Question", "recommended": "Recommended"}


def _new_item_problem(it: Any, people: list[str] | None, gate_why: str | None, where: str,  # a ledgerboard BoardItem
                      board: Any = None, moved: bool = False, closed: bool = False) -> str | None:  # and Board
    """Why ``it``, an open item no item of the base has, is not one `board_edit.py add` would write, or None:
    item_file_problem(), the gate's own fault for it (``gate_why``), a decide's detail block, its Decided:
    (rule 3). The message names ``where``. ``moved``: the repo's questions are on its entries, so `add` writes no
    decide there; ``closed``: ``it`` is the open form of an item the change also closes."""
    lb = _lb()
    problem = lb.item_file_problem(it.raw)
    if problem:
        return f"{where}: a new item the writer would not write ({problem}) — board_edit.py add"
    if gate_why:
        return f"{where}: {gate_why} — board_edit.py add"
    if it.kind == "decide" and it.decided is None:
        missing = [lead for lead in lb.DECIDE_NEEDS
                   if not any(re.match(rf"^- \*\*{_DECIDE_LEADS[lead]}:\*\* ", x) for x in it.detail)]
        if missing:
            fix = "put the question on its entry with ledger.py ask (cadence.md §3.3.9)"
            if not moved:
                gated = bool(it.context and lb.CONTEXT_GATE_RE.search(it.context))
                fix = f"take its file out and write the item again, with an option for each other field it has: {_add_decide_command('<its Context>', gated)}"
                if closed:
                    fix += f", then {_done_command('<its new id>')}"
            return (f"{where}: a new open decide without its detail block's "
                    f"{', '.join(_DECIDE_LEADS[m] for m in missing)} — {fix}")
    return _decided_check(it, people, where, board, closed)


def _added_and_closed(it: Any, people: list[str] | None, gated: bool, where: str,  # a ledgerboard BoardItem
                      board: Any = None, moved: bool = False) -> str | None:  # and Board
    """Why ``it``, a closed item no item of the base has, is not one the change added and closed through the
    writers (TD-275), or None. Its open form — the file with its `Closed:` line taken off, at `<id>.md` — must
    pass the new-item checks (_new_item_problem; the gate's `People:` test on a decide naming a gate, where
    ``gated``), `board_edit.py done` of that open form must give the file byte for byte (writers_made), and the
    file must sit at the archive path the writers put it. The net change is read, never the commits, so an open
    PR and a merged one read alike. An edit between the add and the close — a reply, a snooze, a due, a decide,
    and `decide --close`, which writes Decided: beside Closed: — leaves its field in the open form, accepted as
    it is on a new open item carrying it."""
    lb = _lb()
    lines = it.raw.splitlines(keepends=True)
    at = next((i for i, ln in enumerate(lines)
               if (m := lb.FIELD_RE.match(ln.rstrip("\r\n"))) and lb.field_key(m.group(1)) == "closed"), None)
    opened = lb.parse_item("".join(lines[:at] + lines[at + 1:]), lb.item_path(it.id)) if at is not None else None
    if opened is None or opened.closed is not None:
        return f"{where}: a closed item with no open item it closes — board_edit.py done"
    gate_why = None
    if gated and people is not None and opened.kind == "decide" and opened.context:
        on = {x.lower() for x in people}
        off = [g.group("person") for g in lb.CONTEXT_GATE_RE.finditer(opened.context) if g.group("person").lower() not in on]
        gate_why = f"context: the gate's person {', '.join(off)} is not on the board's `People:`" if off else None
    why = _new_item_problem(opened, people, gate_why, f"{where} (added and closed in this change)", board, moved, closed=True)
    if why:
        return why
    if not writers_made(opened.raw, it.raw):
        return (f"{where}: a closed item new in this change, but not board_edit.py done of the item it would "
                "have added — board_edit.py add, then done")
    want = lb.item_path(it.id, it.closed[0].isoformat())
    if it.path != want:
        return f"{where}: the writers put this item at {want}"
    return None


class _BoardChange:
    """A change of the board from the Board ``base`` to the Board ``head``, as board_change_problems() judges each item
    of its head."""

    def __init__(self, base: Any, head: Any, asking: Any) -> None:
        lb = _lb()
        self.moves = _closes(base, head)
        self.moved = asking is not None
        self.asking = asking or head
        self.people = lb.board_people(self.asking) if self.asking.form else None
        self.base_by = {it.id: it for it in [*base.items, *base.closed] if it.id is not None}
        self.is_dir = head.form == "dir"
        self.gate: dict[str, str] = {}
        if self.is_dir:
            try:
                self.gate = {p: why for p, why in lb.board_problems(head, base) if p != lb.BOARD_README and not why.startswith("ℹ")}
            except lb.Refused:
                self.gate = {}

    def problem(self, it: Any) -> str | None:   # a ledgerboard BoardItem
        """Why the change may not leave ``it`` as it stands, or None."""
        where = it.path or "an item"
        if it.id is None:
            return f"{where}: not an item file the writers write (its name is no id) — board_edit.py add"
        if it.closed is not None and it.closed[0] is None:
            return f"{where}: under archive/ with no Closed: date the writers write — board_edit.py done"
        b = self.base_by.get(it.id)
        if b is not None:
            return None if b.raw == it.raw and b.path == it.path else self.changed(b, it, where)
        if it.closed is not None:
            return _added_and_closed(it, self.people, self.is_dir, where, self.asking, self.moved)
        if it.path != _lb().item_path(it.id):
            return f"{where}: an open item is <id>.md directly in the board — board_edit.py add"
        return _new_item_problem(it, self.people, self.gate.get(where), where, self.asking, self.moved)

    def changed(self, b: Any, it: Any, where: str) -> str | None:
        """Why ``it`` is not what a writer makes of ``b``, the same item at the base, or None."""
        lb, moves = _lb(), self.moves
        if b.closed is not None:
            if moves and b.path == it.path and it.raw == _relinked(b.raw, b.path, b.path, moves):
                return None
            return f"{where}: an archived item changed — no writer edits a closed item"
        if not writers_made(b.raw, it.raw, b.path, it.path, moves):
            cmd = "done" if it.closed else "fmt"
            return (f"{where}: not what the writers make of its base file — board_edit.py {cmd} "
                    "(or the command for the field it changes)")
        want = lb.item_path(it.id, it.closed[0].isoformat()) if it.closed else lb.item_path(it.id)
        if it.path != want:
            return f"{where}: the writers put this item at {want}"
        if _answered_anew(b, it, moves):
            return _decided_check(it, self.people, where, self.asking, it.closed is not None)
        return None


def board_change_problems(base: Any, head: Any, asking: Any = None) -> list[tuple[str, str]]:
    """[(status, message)] — `fail` or `info` — for a change of the board from the Board ``base`` to the Board
    ``head`` (design §3, ledgerboard v3.0): each item's net change, paired by id. An item the change leaves
    byte-equal is never judged; a changed open item is what the writers make of its base (writers_made), at the
    path they put it (`<id>.md` open, `archive/<YYYY-MM>/<id>.md` closed); a new item is an open item file the
    writer would write (item_file_problem(), the gate's board_problems(), a decide's detail block), and a new
    closed one is such a file closed through `done` (_added_and_closed, TD-275); a Decided:
    names who answered (rule 3); an open item gone from the head was deleted (the board closes, never deletes);
    an archived item never changes, but for its links to an item the change closes. Each item is judged with the
    links that the change's closes rewrite (_closes(), TD-346). An archived item gone from the head was deleted
    too, unless another file there keeps its id (§3.4.9, TD-475); a moved repo's whole board taken out never comes here
    from row_board() (_board_taken_out()). That is true only of Boards that hold the archived
    files the change touches and every file that keeps the id of one taken out, as row_board() reads them
    (_files_gone(), _twins_of()), or that hold every file. classify_direct() reads the changed files alone, so an extra
    copy taken out may read as deleted there: no class it gives lets a deletion through in any case.
    ``asking`` is the Board of _asking_tree() at the head, given in a moved repo alone, whose lines say who may
    answer; without one ``head`` says it."""
    change = _BoardChange(base, head, asking)
    here = [*head.items, *head.closed]
    out = [("fail", why) for it in here if (why := change.problem(it))]
    seen = {it.id for it in here}
    old_problems = set(base.problems)
    for p, why in head.problems:
        if (p, why) not in old_problems and not p.endswith(_lb().BOARD_README):
            out.append(("fail", f"{p}: {why} — board_edit.py add"))
    for b in [*base.items, *base.closed]:
        if b.id is None or b.id in seen:
            continue
        what, cure = (("an item", "board_edit.py done") if b.closed is None
                      else ("an archived item", "put its file back as it was"))
        out.append(("fail", f"{b.path}: {what} deleted — the board closes, never deletes: {cure} ({b.words[:60]!r})"))
    if head.form:
        out += _people_check(base, head)
    return out


# The line breaks str.splitlines() honours beyond \n and \r: the carve-outs read a board by splitlines() and
# ledgerboard's verdicts by "\n", so a board holding one could show the two different lines. Such a board is
# never a carve-out's: it takes review (TD-218 review, PR #101).
ODD_BREAK_RE = re.compile("[\x0b\x0c\x1c\x1d\x1e\x85  ]")


def _odd_tree(tree: Mapping[str, str] | None) -> bool:
    """Whether a board tree is unreadable (None) or holds an ODD_BREAK_RE character in any file."""
    return tree is None or any(ODD_BREAK_RE.search(t) for t in tree.values())


def _answered_anew(b: Any, h: Any, moves: dict[str, str]) -> bool:  # two ledgerboard BoardItems
    """Whether the item's `Decided:` was written or changed between ``b`` and ``h``. One whose links alone a close in
    ``moves`` rewrote is the same answer, so the base's is read as relinked by them (TD-346)."""
    if moves:
        b = _lb().parse_item(_relinked(b.raw, b.path, h.path, moves), b.path) or b
    return (h.decided, h.decided_by, h.decided_delegate) != (b.decided, b.decided_by, b.decided_delegate)


def gate_answer(b: Any, h: Any, moves: dict[str, str]) -> bool:
    """Whether one item, changed in place or closed into the archive, answers a gate item (ledgerboard v2.4, SPEC
    *The merge gate's verdicts*): open at the base, its Context naming one entry and one gate, it gains or changes a
    `Decided:` at the head (open or closed), whatever its kind (lift_pr_verdict then refuses a non-decide one, so
    it takes review). Such an answer is lift_pr_verdict()'s to judge, never the plain board-edit carve-out's. The
    gate is read by ledgerboard's _item_gate, the test lift_pr_verdict applies. ``moves`` is the change's _closes()."""
    if b.closed is not None or _lb()._item_gate(b)[1] is None:
        return False
    return h.decided is not None and _answered_anew(b, h, moves)


def board_gate_answers(base: Any, head: Any) -> list[tuple[Any, Any]]:
    """The items a change answers as gate items (gate_answer), each base item paired with its head item by id."""
    was = {it.id: it for it in base.items if it.id is not None}
    moves = _closes(base, head)
    return [(was[h.id], h) for h in [*head.items, *head.closed]
            if h.id in was and was[h.id].raw != h.raw and gate_answer(was[h.id], h, moves)]


def _new_items(base: Board, head: Board) -> list[BoardItem]:
    """The head's open items whose id no base item has."""
    ids = {it.id for it in [*base.items, *base.closed]}
    return [it for it in head.items if it.id not in ids]


def _readme_diff_lines(root: str, sha: str) -> list[str] | None:
    """The README.md lines a commit removed and added (inside hunks), or None when the diff cannot be read."""
    got = _board_diff(root, sha, f"{BOARD_DIR}/{_lb().BOARD_README}")
    return None if got is None else got[0] + [a for _, a in got[1]]


def _board_rel_problem(rel: str) -> str | None:
    """Why a path under the board's directory is none a board reader reads (``README.md``, ``<id>.md`` directly
    in it, ``archive/<YYYY-MM>/<id>.md``), or None. A file elsewhere under it is read by nothing, so no check would
    judge it (TD-263's review)."""
    lb = _lb()
    parts = rel.split("/")
    if parts == [lb.BOARD_README]:
        return None
    if len(parts) == 1 and rel.endswith(".md") and lb.is_item_id(rel[:-3]):
        return None
    if (len(parts) == 3 and parts[0] == "archive" and re.fullmatch(r"\d{4}-\d{2}", parts[1])
            and parts[2].endswith(".md") and lb.is_item_id(parts[2][:-3])):
        return None
    return f"{BOARD_DIR}/{rel} is no file a board reader reads (README.md, <id>.md, archive/<YYYY-MM>/<id>.md)"


def unnumbered_problem(root: str, old: str, new: str, files: list[str]) -> str | None:
    """Why the change from ``old`` to ``new``, over ``files``, is not new entries with no number yet and nothing else, or
    None (TD-396). Each is made again by ledgerboard's writer from what it says, on the ledger at ``old``, and compared
    byte for byte, so one that is hand-made, that the writer refuses, or that carries an answer of the person's is none.
    A question under a `Scope:`, which a delegate may answer, is a reviewed PR's to file, as on a board (TD-292).
    Raises Unreadable where git lists a file of the ledger and cannot read it (TD-488)."""
    from ledgerboard import ledger as LBL
    lb = _lb()
    if other := [f for f in files if not (f.startswith(UNNUMBERED) and lb.UNNUMBERED_FILE_RE.fullmatch(f[len(UNNUMBERED):]))]:
        return f"touches {other[0]}, which is no new entry with no number yet ({UNNUMBERED}<YYYY-MM-DD>-<8 hex>.md)"
    base, head = _DocsTree(root, old), _DocsTree(root, new)
    if not (base.ok and head.ok):
        return "the ledger cannot be read"
    if standing := [f for f in files if f in base or f not in head]:
        return f"edits or removes {standing[0]}: an entry with no number yet is only added here"
    if unseen := _unseen_change(root, old, new, head, files, base):
        return unseen
    led = LBL._tree_files({f: base[f] for f in base if f.startswith(LEDGER_DIR + "/")})
    with lb.prefixed(LBL._names(led)):
        for f in files:
            try:
                why = lb.unnumbered_problem(head[f])
                why = why or _by_hand(LBL, led, f, head[f])
                same = not why and _filed_again(LBL, led, f, head[f]) == head[f]
            except (lb.Refused, LBL.Unusable, LBL._Review, ValueError, LookupError) as e:
                why, same = str(e), False
            if not same:
                return f"{f} is not as `ledger.py new --unnumbered` writes it" + (f": {why}" if why else "")
    return None


def _by_hand(LBL: Any, led: Any, path: str, text: str) -> str | None:
    """What `ledger.py new --unnumbered` refuses before the package's writer sees it, in the entry at ``path``, or None: a
    field that a person's gate is made of, where the gate's own writer did not put it, and words for a person that its
    rules refuse. The rules are ledger.py's and person_text.py's own functions."""
    import ledger as L  # sibling SYNC scripts
    import person_text as PT
    lb = _lb()
    entry = LBL._as_entry(path.rsplit("/", 1)[-1], text)
    fields, sections = LBL._head_parts(entry)
    gate = lb.person_gate(entry)
    header = LBL._entry_parts(lb.canonical(entry))[1]
    words: dict[str, str | None] = {"title": lb.entries(entry)[0]["title"]}
    if gate is not None:   # the gate, its Due: and its Doer: are the gate's writer's, which makes them again below
        header = [(n, v) for n, v in header if lb.field_key(n) not in ("blocked by", "due", "doer")]
        if "ask" in sections:
            words.update(L.question_words(lb.question_sections(LBL._question_file(fields, sections))))
        else:
            words.update(step=LBL._words(sections.get("last step", sections.get("step"))), context=LBL._words(sections.get("context")))
    if said := L.gate_by_hand(header, "new --question FILE", "new --step or --last-step"):
        return said[0]
    people = [n for n in lb.ledger_people(led.texts()[0]) or [] if n.strip()]
    return next((f"{what}: {p.line}" for what, got in PT.problems(people, **words) for p in got if p.refuse), None)


def _filed_again(LBL: Any, led: Any, path: str, text: str) -> str:   # the package's ledger module, and its Ledger
    """The entry with no number at ``path``, whose text is ``text``, made again by plan_new() from its own words: with its
    question or its step as person_pr_verdict() makes a filed one, else from its fields and its sections."""
    lb = _lb()
    name = path.rsplit("/", 1)[-1]
    day, nonce = lb.UNNUMBERED_FILE_RE.fullmatch(name).group("day", "nonce")
    entry = LBL._as_entry(name, text)
    stand_in = lb.entries(entry)[0]["id"]
    if lb.person_gate(entry) is not None:   # its Scope: is refused there
        whole = LBL._remake_new(led, LBL.Ledger(led.path, {f"{led.path}/{stand_in}.md": entry}, True), stand_in, day, {}, None)
        made = LBL._as_file(name, next(iter(whole.changes.values())))
        # that one dates Added by the day it is filed; `new --added` may give another
        added = LBL._head_parts(entry)[0].get("added") or ""
        if lb._real_day(added[:10]) and added != day:
            made = made.replace(f"**Added:** {day}\n", f"**Added:** {added}\n", 1)
        return made
    header = [(n, v) for n, v in LBL._entry_parts(lb.canonical(entry))[1]]
    _, sections = LBL._head_parts(entry)
    words = {k: LBL._words(t) for k, t in sections.items()}
    if "location" in words:
        header.append(("Location", words["location"]))
    plan = LBL.plan_new(led, None, lb.entries(entry)[0]["title"], header, [(n, words[k]) for n, k in (
        ("Why", "why"), ("Fix", "fix"), ("Done when", "done when")) if k in words], nonce=nonce, today=day)
    return next(iter(plan.changes.values()))


def _only_stamps(lines: Iterable[str] | None) -> bool:
    """Whether the lines a commit removed and added (None: unreadable) are the sweep's stamps, and nothing else."""
    changed = [x for x in lines or [] if x.strip()]
    return bool(changed) and all(_lb().is_stamp(x, SWEEP_STAMPS) for x in changed)


def _classify_moved(root: str, sha: str, files: list[str]) -> tuple[str, str] | None:
    """classify_direct() for a commit in a moved repo that writes the ledger; None for one to the board or elsewhere."""
    if files == [LEDGER_README]:
        diff = _board_diff(root, sha, LEDGER_README)
        if _only_stamps(diff[0] + [a for _, a in diff[1]] if diff else None):
            return "stamp", "only the Swept:/Swept-deep: stamp lines in the ledger's README.md"
        return "fail", "the ledger's README.md changed beyond its Swept:/Swept-deep: stamp lines"
    if not any(f.startswith(UNNUMBERED) for f in files):
        return None
    try:
        why = unnumbered_problem(root, f"{sha}^", sha, files)
    except Unreadable as e:
        why = str(e)
    return ("fail", why) if why else ("unnumbered", f"{len(files)} new entry file(s) with no number yet, each as the "
                                      "ledger's writer makes it")


def _classify_v2(root: str, sha: str, subject: str | None, files: list[str]) -> tuple[str, str]:
    """classify_direct() for a commit that leaves the board a v2 file."""
    if files == [BOARD_STUB]:
        diff = _board_diff(root, sha, BOARD_STUB)
        if _only_stamps(diff[0] + [a for _, a in diff[1]] if diff else None):
            return "stamp", "only the Swept:/Swept-deep: stamp lines (a v2 board)"
    v2_subject = any(r.match(subject or "") for r in (_lb().EDIT_SUBJECT_RE, _lb().APPEND_SUBJECT_RE,
                                                      _lb().ARCHIVE_SUBJECT_RE))
    if not (v2_subject and set(files) <= {BOARD_STUB, BOARD_V2_ARCHIVE}):
        return "fail", ("a direct write to a v2 board (docs/user_attention.md) that is not a v2 writer's: "
                        "its fixed message, the board and its archive alone")
    return "board-v2", ("⚠ a write to a v2 board (docs/user_attention.md), before its split: ledgerboard v3.0's "
                        "writers write none, so it is not replayed (TD-263)")


def _classify_appended(rels: list[str], head: Any, bad: str) -> tuple[str, str]:   # a ledgerboard Board
    """classify_direct() for a commit that adds item files and nothing else; ``bad``: what the writers' rules refuse."""
    new = {it.path: it for it in head.items}
    if any(r in new and _scoped(new[r]) is not None for r in rels):
        return "fail", ("an appended item with a Scope: (one a delegate may answer, ledgerboard v3.4) lands by a "
                        "reviewed PR, never a carve-out (TD-292)")
    if all(r in new and new[r].due is not None and not new[r].detail for r in rels):
        if bad:
            return "fail", bad
        return "board-append", f"{len(rels)} new item file(s), each with a Due: and no detail block"
    return "fail", ("an appended item that is not an open item file with a Due: and no detail block "
                    "(one with a detail block lands by a reviewed PR)")


def _classify_one_item(b: Any, h: Any, subject: str | None, moves: dict[str, str], bad: str,  # ledgerboard BoardItems
                       relinked: bool) -> tuple[str, str]:
    """classify_direct() for a commit that changes one item, ``b`` at its parent and ``h`` at it. ``relinked``: other
    files too, whose links alone its close rewrote."""
    lb, iid = _lb(), h.id
    if _scoped(h) is not None and _scoped(h) != _scoped(b):
        return "fail", ("the item gains a Scope: (one a delegate may answer, ledgerboard v3.4), which lands by "
                        "a reviewed PR, never a carve-out (TD-292)")
    if gate_answer(b, h, moves):
        return "fail", ("a gate item's answer lands by PR only (ledgerboard SPEC *The merge gate's verdicts*, "
                        "(d)): the item's Context names a gate, and it gains a Decided:")
    if lb.subject_kind(subject) == "edit" and lb.subject_id(subject) == iid:
        if bad:
            return "fail", bad
        return "board-edit", ("one item's Due:/Hide until:/Closed:/Decided:/reply, under board_edit.py's message"
                              + (", with the links its close rewrote" if relinked else ""))
    return "fail", "a one-item board edit without board_edit.py's fixed message (naming its id)"


def _classify_board(root: str, sha: str, subject: str | None, files: list[str], moved: bool) -> tuple[str, str]:
    """classify_direct() for a commit that changes the board and nothing else."""
    base_t, head_t = _board_tree(root, f"{sha}^", files), _board_tree(root, sha, files)
    if base_t is None or head_t is None or _odd_tree(base_t) or _odd_tree(head_t):
        return "fail", "the board holds a line break other than a newline (or is unreadable), which no carve-out reads"
    base, head = board_of(base_t), board_of(head_t)
    if head.form is None and base.form is not None:
        return "fail", "the commit removes the board"
    if head.form == "file":
        return _classify_v2(root, sha, subject, files)
    if BOARD_STUB in files or BOARD_V2_ARCHIVE in files:
        return "fail", "changes the board's stub or its v2 archive, which no writer writes once the board is split"
    base = _as_v3(base, base_t)
    if base is None:
        return "fail", "the parent's v2 board does not split (ledgerboard split_board())"
    pre = BOARD_DIR + "/"
    rels = sorted(f[len(pre):] for f in files)
    odd = [m for r in rels if (m := _board_rel_problem(r))]
    if odd:
        return "fail", odd[0]
    if rels == [_lb().BOARD_README]:
        if _only_stamps(_readme_diff_lines(root, sha)):
            return "stamp", "only the Swept:/Swept-deep: stamp lines in README.md"
        return "fail", "README.md changed beyond its Swept:/Swept-deep: stamp lines"
    return _classify_items(rels, (base, base_t), (head, head_t), subject, moved)


def _classify_items(rels: list[str], was: tuple[Any, dict[str, str]], now: tuple[Any, dict[str, str]],  # Boards
                    subject: str | None, moved: bool) -> tuple[str, str]:
    """classify_direct() for a commit that changes files of the board's directory, ``rels``; ``was`` and ``now``: the board
    and its tree before and after."""
    (base, base_t), (head, head_t) = was, now
    pre = BOARD_DIR + "/"
    found = board_change_problems(base, head)
    bad = "; ".join(m for st, m in found if st == "fail")
    added = [r for r in rels if f"{pre}{r}" not in base_t]
    if moved and added and any("/" not in r for r in added):
        return "fail", ("a new item on a moved repo's board: work or a question goes in an entry with no number yet, "
                        f"`ledger.py new --unnumbered`, in {UNNUMBERED}")
    if added == rels and all("/" not in r and r.endswith(".md") and _lb().is_item_id(r[:-3]) for r in rels):
        return _classify_appended(rels, head, bad)
    n_files = len(rels)
    moves = _closes(base, head)
    if len(moves) == 1:   # the one item's close, and the board files whose links it pointed at the archived item (TD-346)
        rels = [r for r in rels if not ((pre + r) in base_t and (pre + r) in head_t
                                        and head_t[pre + r] == _relinked(base_t[pre + r], r, r, moves))]
    ids = {r.rsplit("/", 1)[-1][:-3] for r in rels if r.endswith(".md")}
    if len(ids) == 1 and len(rels) <= 2 and all(r.endswith(".md") for r in rels):
        (iid,) = ids
        b = next((it for it in base.items if it.id == iid), None)
        h = next((it for it in [*head.items, *head.closed] if it.id == iid), None)
        if b is not None and h is not None:
            return _classify_one_item(b, h, subject, moves, bad, len(rels) < n_files)
    return "fail", f"board change outside the carve-outs ({n_files} file(s))"


def classify_direct(root: str, sha: str, subject: str | None, files: list[str]) -> tuple[str, str]:
    """(class, detail) for one direct commit; class is stamp | board-append | board-edit | board-v2 | unnumbered | fail
    (ledgerboard v3.0: the board is a directory, TD-263). In a moved repo (TD-396) the stamps are the ledger's README.md's
    too, and a service account files an entry with no number in place of a board item."""
    try:
        moved = bool(files) and moved_at(root, f"{sha}^")
    except Unreadable as e:
        return "fail", f"whether the repo had moved cannot be told: {e}"
    if moved and (got := _classify_moved(root, sha, files)):
        return got
    if not files or not all(board_path(f) for f in files):
        return "fail", "touches " + (", ".join(files[:6]) + (" …" if len(files) > 6 else "") or "nothing")
    return _classify_board(root, sha, subject, files, moved)


DAY_RE = re.compile(r"\b(\d{4}-\d{2}-\d{2})\b")
# what a pre-split cleanup may add to a closed line: the field alone, or with the close's why after an em dash
CLEANUP_CLOSED_RE = re.compile(r"^\s*Closed:\s*\d{4}-\d{2}-\d{2}(?:\s+—\s+\S.*)?$")


OTHER_COPY = "- **Other copy:** "   # opens a cleanup's note of a copy it drops (cadence.md §3.4.2)


def _v2_blocks(text: str, opens: bool) -> list[tuple[str, str, tuple[str, ...]]]:
    """A v2 board file (the stub or its archive) as its blocks, in order: ``("item", item line, detail lines)`` for
    each closed item (its detail block as ledgerboard's _detail_source() reads it), ``("open", …)`` for each open
    one, ``("text", line, ())`` for every other line (TD-277, TD-466). ``opens`` False, for the archive, whose open
    lines no reader reads: each is text, so none counts as a copy kept."""
    lb = _lb()
    lines = text.splitlines()
    out, i = [], 0
    while i < len(lines):
        if lb.CLOSED_ITEM_RE.match(lines[i]) or (opens and lb.ITEM_RE.match(lines[i])):
            detail = tuple(lb._detail_source(lines, i + 1))
            out.append(("item" if lb.CLOSED_ITEM_RE.match(lines[i]) else "open", lines[i], detail))
            i += 1 + len(detail)
        else:
            out.append(("text", lines[i], ()))
            i += 1
    return out


def _v2_item(line: str) -> Any:   # a ledgerboard BoardItem, or None
    """The item of one v2 line, open or closed."""
    lb = _lb()
    return next(iter(lb.parse_closed_items(line) or lb._parse_open(line, warn=False, twins=False)), None)


def _v2_ident(kind: str, line: str) -> tuple[str, str]:
    """What two lines of one item share, as ledgerboard's reader pairs them: open or closed, and the id, or with no
    date the line's item_key()."""
    it = _v2_item(line)
    return kind, (it.id if it is not None and it.id is not None else _lb().item_key(line))


def _v2_closed(line: str) -> tuple[str | None, str | None, str]:
    """A closed v2 line's (id, readable Closed: date or None, its words before the Closed: field)."""
    lb = _lb()
    got = lb.parse_closed_items(line)
    it = got[0] if got else None
    text = lb.CLOSED_ITEM_RE.match(line).group("text")
    c = lb.CLOSED_RE.search(text)
    return (it.id if it else None, (it.closed[0].isoformat() if it and it.closed and it.closed[0] else None),
            line[: len(line) - len(text) + (c.start() if c else len(text))].rstrip())


def _v2_first_seen(root: str, sha: str, wanted: set[str]) -> dict[str, set[str]]:
    """For each line in ``wanted``, the days (UTC and the commit's own, author and committer) of the oldest commit
    in ``sha``'s history that added it to the v2 board or its archive (the day it was closed, or last edited, as
    it stands) and of the oldest that added it to the archive (the day it was archived): the days its close is
    on record. One `git log -p` over both files; a line never seen is left out."""
    out = git(["log", sha, "--reverse", "-U0", "--no-color", "--format=%x00%ct %at %cs %as", "-p", "--",
               BOARD_STUB, BOARD_V2_ARCHIVE], cwd=root)
    first, archived, days, path = {}, {}, None, None
    for ln in (out or "").splitlines():
        if ln.startswith("\0"):
            ct, at, cs, as_ = ln[1:].split()
            days = {cs, as_} | {dt.datetime.fromtimestamp(int(t), dt.timezone.utc).date().isoformat() for t in (ct, at)}
        elif ln.startswith("+++ b/") or ln == "+++ /dev/null":
            path = ln[4:].removeprefix("b/")
        elif ln.startswith("+") and days and ln[1:] in wanted:
            first.setdefault(ln[1:], days)
            if path == BOARD_V2_ARCHIVE:
                archived.setdefault(ln[1:], days)
    return {line: d | archived.get(line, set()) for line, d in first.items()}


def _v2_only_in(dropped: tuple[str, str, tuple[str, ...]], kept: list[tuple[str, tuple[str, ...]]]) -> list[str]:
    """What a dropped copy alone holds, which dropping it would lose: a `Decided:`, a reply or a detail
    block, where no kept copy of its id has one. Empty when nothing is lost."""
    def held(line: str, detail: tuple[str, ...]) -> dict[str, bool]:
        it = _v2_item(line)
        return {"a Decided:": bool(it and it.decided), "a reply": bool(it and it.replies), "a detail block": bool(detail)}
    if dropped[1:] in kept:   # an exact copy loses nothing, notes and all
        return []
    mine = held(*dropped[1:])
    # a kept line's notes of other copies are no detail of its own, so they excuse no other loss (TD-466)
    own = [(line, tuple(itertools.takewhile(lambda ln: not ln.strip().startswith(OTHER_COPY), detail))) for line, detail in kept]
    theirs = [held(*k) for k in own]
    return [w for w, has in mine.items() if has and not any(k[w] for k in theirs)]


def _v2_noted(line: str, detail: tuple[str, ...]) -> tuple[str, ...]:
    """A copy as a cleanup notes it under the line kept (cadence.md §3.4.2, TD-466): its words after the tick, then
    its own detail lines as they stand."""
    return (f"{OTHER_COPY}{line.split(']', 1)[-1].strip()}", *detail)


def _v2_under(detail: tuple[str, ...], copy: tuple[str, tuple[str, ...]]) -> bool:
    """Whether ``detail``, a kept line's, holds the note of ``copy``."""
    note = _v2_noted(*copy)
    return any((detail[i].strip(), *detail[i + 1:i + len(note)]) == note for i in range(len(detail)))


def _v2_notes_alone(gained: tuple[str, ...], others: list[tuple[str, tuple[str, ...]]]) -> bool:
    """Whether the detail lines a kept line gained are notes of ``others``, the base's other lines of its item, each
    once, and no more. The longest note that fits is taken: a copy with no detail has the first line of another's."""
    left = list(others)
    while gained:
        fit = [c for c in left if (n := _v2_noted(*c)) == (gained[0].strip(), *gained[1:len(n)])]
        if not fit:
            return False
        copy = max(fit, key=lambda c: len(c[1]))
        left.remove(copy)
        gained = gained[len(copy[1]) + 1:]
    return True


def _v2_refusal(t: dict[str, str]) -> str:
    """Why split_board() refuses the v2 board of the tree ``t``, or ""."""
    lb = _lb()
    try:
        lb.split_board(t.get(BOARD_STUB) or "", t.get(BOARD_V2_ARCHIVE) or "")
        return ""
    except lb.Refused as e:
        return str(e)


def _v2_twice(t: dict[str, str]) -> int:
    """How many duplicates the board of the tree ``t`` holds."""
    return sum(why.startswith("duplicate:") for _, why in board_of(t).problems)


_V2Line = tuple[str, tuple[str, ...]]   # a v2 item: its line and its detail lines


class _V2Cleanup:
    """v2_cleanup()'s reading of a change, block by block: the closes it dates, each (path, line, day, id), and the copies
    it drops, each (id, the copy, the lines kept for it, open or item)."""

    def __init__(self, base_t: dict[str, str], head_t: dict[str, str]) -> None:
        self.trees = base_t, head_t
        self.dated: list[tuple[str, str, str, str | None]] = []
        self.dropped: list[tuple[str, _V2Line, list[_V2Line], str]] = []
        kept_ids: dict[tuple[str, str], list[_V2Line]] = {}
        base_ids: dict[tuple[str, str], list[_V2Line]] = {}
        for path in (BOARD_STUB, BOARD_V2_ARCHIVE):
            for t, by in ((head_t, kept_ids), (base_t, base_ids)):
                for kind, line, detail in _v2_blocks(t.get(path) or "", path == BOARD_STUB):
                    if kind != "text":
                        by.setdefault(_v2_ident(kind, line), []).append((line, detail))
        self.kept_ids, self.base_ids = kept_ids, base_ids

    def dates(self, path: str, b: tuple[str, str, tuple[str, ...]], h: tuple[str, str, tuple[str, ...]]) -> bool:
        """Whether ``h`` is the closed line ``b`` with the `Closed:` date it lacked."""
        if not (b[0] == h[0] == "item" and b[2] == h[2]):
            return False
        bid, bday, bwords = _v2_closed(b[1])
        hid, hday, hwords = _v2_closed(h[1])
        if bday is None and hday is not None and hwords == b[1].rstrip() and hid == bid \
                and CLEANUP_CLOSED_RE.match(h[1][len(hwords):]):
            self.dated.append((path, b[1], hday, bid))
            return True
        return False

    def notes(self, b: tuple[str, str, tuple[str, ...]], h: tuple[str, str, tuple[str, ...]]) -> bool:
        """Whether ``h`` is the line ``b`` with nothing gained but notes of the base's other copies of it."""
        if not (b[0] != "text" and b[:2] == h[:2] and h[2][:len(b[2])] == b[2]):
            return False
        others = list(self.base_ids[_v2_ident(b[0], b[1])])
        others.remove(b[1:])
        return _v2_notes_alone(h[2][len(b[2]):], others)

    def drops(self, b: tuple[str, str, tuple[str, ...]]) -> str | bool:
        """Whether ``b`` is a copy of a line the head keeps; why it may not go, where it alone holds something."""
        ident = _v2_ident(b[0], b[1])
        twins = self.kept_ids.get(ident) or []
        if b[0] == "text" or not twins:
            return False
        lost = _v2_only_in(b, twins)
        if any(_v2_under(k[1], b[1:]) for k in twins):
            lost = [w for w in lost if w == "a Decided:"]
        if lost:
            return f"{ident[1]}: a dropped copy alone holds {' and '.join(lost)}, which dropping it loses"
        self.dropped.append((ident[1], (b[1], b[2]), twins, b[0]))
        return True

    def read(self, path: str) -> str | None:
        """Reads one file of the board at both ends; the first change no cleanup makes, or None."""
        base_b, head_b = (_v2_blocks(t.get(path) or "", path == BOARD_STUB) for t in self.trees)
        i = j = 0
        while i < len(base_b) or j < len(head_b):
            b = base_b[i] if i < len(base_b) else None
            h = head_b[j] if j < len(head_b) else None
            if b and h and (b == h or self.dates(path, b, h) or self.notes(b, h)):
                i, j = i + 1, j + 1
                continue
            gone = self.drops(b) if b else False
            if isinstance(gone, str):
                return gone
            if not gone:
                where = f"{path}: " + ((b[1] if b else h[1] if h else "")[:60] + "…")
                return f"a change no pre-split cleanup makes ({where})"
            i += 1
        return None


def _v2_date_problem(first: dict[str, set[str]], old: str, line: str, day: str, iid: str | None) -> str | None:
    """Why the close a cleanup dates ``day`` has no such day on record (``first``: _v2_first_seen()'s), or None."""
    lb = _lb()
    days = first.get(line)
    if not days:
        return f"{iid}: the commit that wrote its line is not in {old[:7]}'s history, so its date cannot be checked"
    it = (lb.parse_closed_items(line) or [None])[0]
    own = sorted({d for d in DAY_RE.findall(lb.CLOSED_ITEM_RE.match(line).group("text")) if lb._real_day(d)}
                 - {iid[:10] if iid else None, str(getattr(it, "due", None) or "")})  # its own Added and Due days are no evidence
    added = iid[:10] if iid else None
    named = {d for d in own if d <= max(days) and (added is None or d >= added)}
    if day not in days | named:
        return (f"{iid}: dated Closed: {day}, but its close is on record on {'/'.join(sorted(days))} "
                f"and names {', '.join(own) or 'no day'} — a cleanup dates a close by its evidence (cadence.md §3.4.2)")
    return None


def _v2_differs(gone: tuple[str, tuple[str, ...]], kept: tuple[str, tuple[str, ...]]) -> str:
    """Where a dropped copy and the one kept first part: each one's text around that point."""
    a, k = "\n".join([gone[0], *gone[1]]), "\n".join([kept[0], *kept[1]])
    p = next((x for x in range(min(len(a), len(k))) if a[x] != k[x]), min(len(a), len(k)))
    cut = max(0, p - 25)

    def show(s: str) -> str:
        return ("…" if cut else "") + s[cut:p + 45].replace("\n", " ⏎ ")
    return f"dropped «{show(a)}», kept «{show(k)}»"


def v2_cleanup(root: str, old: str, base_t: dict[str, str], head_t: dict[str, str],
               files: list[str]) -> tuple[str, str] | None:
    """TD-277, cadence §3.4: a pre-split cleanup of a v2 board, which ledgerboard's split_board() refuses at the
    base ("date it first", "keep one") and accepts at the head, or refuses there with fewer duplicates left
    (TD-466). None when the PR is no such cleanup (the base splits already, or the head is neither); else
    ``(status, message)``. It passes only when, block by block, base→head (1) adds a `Closed:` date to a closed line that had no readable one, its words unchanged, the
    date the day of the commit that first wrote the line as it stands or of the one that archived it (UTC or the commit's own
    zone), or a day its own words name no later than those and no earlier than its own; or (2) drops an item whose id, or with no date whose words, a kept item carries, open as it is or closed as it is
    — an exact copy silently, any other copy named with a ⚠ for the review to compare, unless it alone holds a
    `Decided:`, a reply or a detail block, which fails; or (3) notes under the line kept a copy it drops
    (_v2_noted()), which then loses nothing but a `Decided:`; and changes nothing else."""
    if set(files) - {BOARD_STUB, BOARD_V2_ARCHIVE}:
        return None
    still = _v2_refusal(head_t)
    if not _v2_refusal(base_t) or (still and _v2_twice(head_t) >= _v2_twice(base_t)):
        return None
    change = _V2Cleanup(base_t, head_t)
    why = change.read(BOARD_STUB) or change.read(BOARD_V2_ARCHIVE)
    if why:
        return "fail", why + " — a cleanup only dates closed lines and drops copies of a kept line (cadence.md §3.4.2)"
    dated, dropped = change.dated, change.dropped
    first = _v2_first_seen(root, old, {line for _, line, _, _ in dated})
    for _path, line, day, iid in dated:
        if why := _v2_date_problem(first, old, line, day, iid):
            return "fail", why
    odd = [(i, _v2_differs(gone, twins[0])) for i, gone, twins, _ in dropped if gone not in twins]
    n_open = sum(kind == "open" for *_, kind in dropped)
    msg = (f"a pre-split cleanup of the v2 board: {len(dated)} close(s) dated, {len(dropped) - n_open} closed copy(ies) of a "
           "kept id dropped" + (f", {n_open} open copy(ies) of a kept open line dropped" if n_open else "")
           + "; split_board() refuses the base and "
           + (f"still refuses the head ({still})" if still else "accepts the head") + " (TD-277)")
    if odd:
        msg += (f" — ⚠ {len(odd)} dropped copy(ies) differ from the one kept, for the review to compare: "
                + "; ".join(f"{i}: {d}" for i, d in odd[:4]) + (f" (+{len(odd) - 4} more)" if len(odd) > 4 else ""))
    return "pass", msg


def _files_gone(root: str, old: str, new: str, under: str = "docs/") -> list[str] | None:
    """The files under ``under`` at ``old`` and not at ``new``, as git tells them: the forge names a file it takes for
    renamed by its new name alone, and one item's file is much like another's (TD-475). None when git cannot compare
    the two."""
    out = git(["diff", "--no-renames", "--ignore-submodules=none", "--diff-filter=D", "--name-only", "-z", old, new, "--", under],
              cwd=root)
    return None if out is None else [p for p in out.split("\0") if p]


def _gone_unlisted(pr: dict[str, Any], root: str) -> tuple[list[str], str | None]:
    """(the files under ``docs/`` a PR takes away that the forge's list does not name, why its commits were not found or
    None): a file moved elsewhere is listed by its new name alone (TD-485). An open PR's base is found after a fetch, or
    what the default branch took away since would read as the PR's. Raises Unreadable where git has both commits and
    cannot compare them."""
    old, new, why = _ends_as_it_stands(pr, root)
    if why or old is None or new is None:
        return [], f"{why or 'no base or no head commit to read'}, and the forge's list does not name a file moved away"
    gone = _files_gone(root, old, new)
    if gone is None:
        raise Unreadable(f"git cannot say which files went between {old[:7]} and {new[:7]}")
    listed = set(pr.get("files") or [])
    return [f for f in gone if f not in listed], None


def _untouched(rule: str, pr: dict[str, Any], root: str | None, mine: Callable[[str], bool], said: str) -> dict[str, Any] | None:
    """The row of a PR that neither changes nor takes away a file ``mine`` holds of: n/a, in the words ``said``. None
    where it does, so that the row judges it. Where the forge's list names none and the PR's commits are not found, a
    file moved away cannot be ruled out: _unseen_status(), and the row says it was not checked (TD-485)."""
    files = pr.get("files") or []
    if any(mine(f) for f in files):
        return None
    try:
        gone, why = _gone_unlisted(pr, root) if root else ([], None)
    except Unreadable as e:
        return row(rule, "unknown", f"not checked: {e}")
    if why:
        return row(rule, _unseen_status(pr, why), f"not checked: {why}")
    return None if any(mine(f) for f in gone) else row(rule, "na", said)


def _twins_of(root: str, sha: str, gone: list[str]) -> list[str]:
    """The archived files at ``sha`` that hold an item one of ``gone``, the files taken out, held too: _board_tree()
    reads no archived file it is not told of, and without the copy that stays, taking the extra one out would read as
    an item deleted (TD-466)."""
    listed = git(["ls-tree", "-r", "-z", "--name-only", sha, f"{BOARD_DIR}/{_lb().BOARD_ARCHIVE}/"], cwd=root)
    names = {f.rsplit("/", 1)[-1] for f in gone}   # an unreadable listing is _board_tree()'s to report
    return sorted(p for p in (listed or "").split("\0") if p and p.rsplit("/", 1)[-1] in names)


def _dropped_twins(base: Any, base_t: dict[str, str], head_t: dict[str, str]) -> list[str]:  # a ledgerboard Board
    """A ⚠ for each item file the change took out whose id another file keeps (cadence.md §3.4.9), where the file taken
    out alone held a `Decided:`, a reply or detail lines: ledgerboard reads one file of the two, so nothing else
    judges what the other held (TD-466)."""
    pre, out = BOARD_DIR + "/", []
    read = {it.id: it for it in [*base.items, *base.closed]}
    for f in sorted(set(base_t) - set(head_t)):
        rel = f.removeprefix(pre)
        kept = read.get(rel.rsplit("/", 1)[-1].removesuffix(".md"))
        gone = _lb().parse_item(base_t[f], rel) if f.startswith(pre) else None
        if gone is None or kept is None or kept.path == rel:
            continue
        lost = [w for w, has in (("a Decided:", gone.decided is not None and gone.decided != kept.decided),
                                 ("a reply", bool(set(gone.replies) - set(kept.replies))),
                                 ("detail lines", bool(set(gone.detail) - set(kept.detail)))) if has]
        if lost:
            out.append(f"⚠ {rel}, taken out, alone held {', '.join(lost)}: see that it is written again or not wanted")
    return out


def _board_files(root: str, sha: str) -> list[str]:
    """Every file of the board at ``sha``, at any depth, the stub and a v2 archive included, and whatever else stands at
    the directory's own path. Raises Unreadable where git cannot list them."""
    got = git(["ls-tree", "-r", "-z", "--name-only", "--full-tree", sha, "--", BOARD_DIR, BOARD_STUB, BOARD_V2_ARCHIVE], cwd=root)
    if got is None:
        raise Unreadable(f"git cannot list the board's files at {sha[:12]}")
    return [p for p in got.split("\0") if p]


def _board_taken_out(root: str, old: str, new: str, is_open: bool) -> tuple[str, str] | None:
    """(status, detail) for a change by which a moved repo stops keeping a board (cadence.md §3.4.10, TD-486), or None
    where it is no such change and each item is judged as ever: a repo that is not moved at both ends, or one whose
    ``new`` still holds something at the board's directory. It passes where every item file was where a close puts it
    or says it is closed, whatever a reader makes of another, and nothing of the board is left, the stub included. An open PR is held to what
    the default branch's board has gained since, which merging would leave there alone."""
    was, left = _board_files(root, old), _board_files(root, new)
    pre = BOARD_DIR + "/"
    if (not any(p.startswith(pre) for p in was) or any(p == BOARD_DIR or p.startswith(pre) for p in left)
            or not (moved_at(root, old) and moved_at(root, new))):
        return None
    items = [p for p in was if p.startswith(pre) and p.endswith(".md") and p != pre + _lb().BOARD_README]

    def closed(p: str) -> bool:
        if p.startswith(f"{pre}{_lb().BOARD_ARCHIVE}/"):
            return _board_rel_problem(p[len(pre):]) is None
        it = _lb().parse_item(_show(root, old, p) or "", p[len(pre):])   # one closed by hand and never moved, which no writer moves
        return it is not None and it.closed is not None
    shut = [p for p in items if closed(p)]
    if still := [p for p in items if p not in shut]:
        more = f" (+{len(still) - 3} more)" if len(still) > 3 else ""
        return "fail", (f"the board is taken out with {', '.join(still[:3])}{more} open, or where no closed item goes: settle each "
                        "first, an open one with board_edit.py done, an extra copy by §3.4.9, any other file with git mv out of the board, in a pull request that "
                        "merges before this one (cadence.md §3.4.10)")
    if left:
        return "fail", f"the board's directory is taken out and {', '.join(left)} is left: take that out too (cadence.md §3.4.10)"
    if is_open:
        if why := _unfetched(root):
            raise Unreadable(why)
        if came := sorted(set(_board_files(root, default_ref(root))) - set(was)):
            return "fail", f"the default branch's board has gained {came[0]} since, which would be left there: rebase, and settle it (cadence.md §3.4.10)"
    return "pass", f"a moved repo takes its board out whole, no item open: {len(shut)} closed one(s) stay in git's history (cadence.md §3.4.10)"


def _v2_board_row(pr: dict[str, Any]) -> dict[str, Any]:
    """The row of a PR that leaves the board a v2 file, and is no pre-split cleanup of it."""
    what = ("the board is a v2 file (docs/user_attention.md) at the head: ledgerboard v3.0's writers write none, "
            "so its change is not replayed")
    if pr["state"] == "merged":
        return row("board", "pass", f"⚠ {what} (merged before the board's split)")
    return row("board", "fail", f"{what} — split it first (ledgerboard's board.py split; cadence.md §3.3, §3.4.2)")


def _board_ends(pr: dict[str, Any], root: str) -> tuple[str, str, dict[str, str], dict[str, str]] | str:
    """(the two commits a PR's board is read at, its tree at each), or why they cannot be read."""
    old, new, why = pr_ends(pr, root)
    if why or old is None or new is None:
        return why or "no base or no head commit to read the board at"
    gone = _files_gone(root, old, new, BOARD_DIR + "/")
    if gone is None:
        return f"git cannot say which board files went between {old[:7]} and {new[:7]}"
    read = [*(pr.get("files") or []), *gone, *_twins_of(root, new, gone)]
    base_t, head_t = _board_tree(root, old, read), _board_tree(root, new, read)
    if base_t is None or head_t is None:
        return f"the board at {old[:7]} or {new[:7]} is unreadable"
    return old, new, base_t, head_t


def _board_replayed(root: str, new: str, was: tuple[Any, dict[str, str]], now: tuple[Any, dict[str, str]],  # Boards
                    split: bool) -> dict[str, Any]:
    """The row of a change between two boards read as v3's, ``was`` and ``now`` each a board and its tree. ``split``: the
    base's is a v2 file's split."""
    (base, base_t), (head, head_t) = was, now
    moved = moved_at(root, new)
    asking = _asking_tree(root, new) if moved else None
    if moved and asking is None:
        return row("board", "unknown", f"the ledger's {LEDGER_README} at {new[:7]}, which says who may be asked, is unreadable")
    found = board_change_problems(base, head, board_of(asking) if asking is not None else None)
    fails = [m for st, m in found if st == "fail"]
    if moved:   # add writes nothing else there
        fails += [f"{it.path}: a moved repo's board holds notes alone (Kind: fyi) — put a question or a step on "
                  "its entry: ledger.py ask or step, or ledger.py new --question or --last-step"
                  for it in _new_items(base, head) if it.kind != "fyi"]
    infos = [m for st, m in found if st != "fail"]
    if not split:
        infos += _dropped_twins(base, base_t, head_t)
    if fails:
        return row("board", "fail", "; ".join(fails[:4]) + (f" (+{len(fails) - 4} more)" if len(fails) > 4 else "")
                   + " (cadence.md §3.4.1: the board is written through board_edit.py)")
    return row("board", "pass", "every changed item file is one the writers would write"
               + (" (the board split from its v2 file)" if split else "")
               + (f" — ℹ {'; '.join(infos)}" if infos else ""))


@_base_fetched("na", "pass")
def row_board(pr: dict[str, Any], root: str | None) -> dict[str, Any]:
    """TD-206, cadence §3.4: the board row. On a PR that changes the board, each item's net change across it —
    an open PR's merge-base against its head, a merged PR's merge commit against its parent — by the writers'
    rules (board_change_problems), items paired by id (ledgerboard v3.0, TD-263). A change across the board's
    split (a v2 file at the base, the directory at the head) reads the base as its split gives it. A board still
    a v2 file at the head is not replayed: open, the row fails (split first); merged, a ⚠. A moved repo that takes its
    board out whole is _board_taken_out()'s to judge. A hard failure."""
    files = pr.get("files") or []
    if other := _untouched("board", pr, root, board_path, "the PR does not change the board"):
        return other
    if not root:
        return row("board", "unknown", "no clone to read the board's change from")
    ends = _board_ends(pr, root)
    if isinstance(ends, str):
        return row("board", "unknown", ends)
    old, new, base_t, head_t = ends
    if taken := _board_taken_out(root, old, new, pr["state"] != "merged"):
        return row("board", *taken)
    base, head = board_of(base_t), board_of(head_t)
    if head.form == "file":
        got = v2_cleanup(root, old, base_t, head_t, files) if base.form == "file" else None
        return row("board", *got) if got is not None else _v2_board_row(pr)
    odd = [m for f in files if f.startswith(BOARD_DIR + "/") and (m := _board_rel_problem(f[len(BOARD_DIR) + 1:]))]
    if odd:
        return row("board", "fail", "; ".join(odd[:3]))
    as_v3 = _as_v3(base, base_t)
    if as_v3 is None:
        return row("board", "unknown", f"the v2 board at {old[:7]} does not split (ledgerboard split_board())")
    return _board_replayed(root, new, (as_v3, base_t), (head, head_t), base.form == "file")


class _DocsTree(dict):
    """A commit's ``docs/`` tree as ledgerboard's merge-gate verdicts take it (SPEC *The merge gate's verdicts*):
    each path to its text. The keys are every blob under ``docs/``; a text is read when asked (ledger.py's
    git_io, one ``cat-file --batch`` per directory), so a verdict reading the ledger and the board never reads
    the rest of ``docs/``; one that walks items(), as v4.0's do over a change that closes a board item, reads all of it.
    A file git lists and cannot read raises Unreadable, naming it, when it is asked for: only one that is not there gives
    a KeyError, or None from get(), so no verdict takes a lost ledger or board for one with no gates (TD-488)."""

    def __init__(self, root: str, sha: str) -> None:
        super().__init__()
        here = os.path.dirname(os.path.abspath(__file__))
        if here not in sys.path:
            sys.path.insert(0, here)
        from pathlib import Path

        import ledger as L  # sibling SYNC script
        self.ok, self._sha = True, sha
        io = L.git_io(Path(root), sha, "docs")
        listed = git(["ls-tree", "-r", "-z", "--full-tree", sha, "docs"], cwd=root)
        if io is None or listed is None:
            self.ok = False
            return
        self._read = io[1]
        for rec in listed.split("\0"):
            meta, _, path = rec.partition("\t")
            if meta.split()[1:2] == ["blob"]:   # a submodule is no file, so it is never one git lost
                dict.__setitem__(self, path, None)

    def __getitem__(self, path: str) -> str:
        if not dict.__contains__(self, path):
            raise KeyError(path)
        text = dict.__getitem__(self, path)
        if text is None:
            text = self._read(path)
            if text is None:
                raise Unreadable(f"git cannot read {path} at {self._sha}")
            dict.__setitem__(self, path, text)
        return text

    def get(self, path: str, default: str | None = None) -> str | None:
        try:
            return self[path]
        except KeyError:
            return default

    def items(self) -> Any:   # ledgerboard v4.0's verdicts walk the tree: each path with its text, never the unread None
        return [(path, self[path]) for path in self]


def this_repo(root: str) -> str:
    """The ``repo`` ledgerboard's verdicts name this repo by: its origin's path (origin_path(), lowercased),
    else its checkout's basename (SPEC *The gate sweep*)."""
    url = (git(["remote", "get-url", "origin"], cwd=root) or "").strip()
    return _lb().origin_path(url) or os.path.basename(os.path.abspath(root))


# the tripwire's flags a review weighs rather than a fail (ledgerboard's target design §6: "a by other than
# the gate's person is flagged, and review decides")
TRIPWIRE_REVIEW = ("tripwire-by",)


def _ends_as_it_stands(pr: dict[str, Any], root: str) -> tuple[str | None, str | None, str | None]:
    """pr_ends() of an open PR after a fetch, so that its merge-base is with the default branch come_since() reads,
    which says where the fetch failed. A merged PR needs none."""
    if pr["state"] != "merged":
        fetch_once(root)
    return pr_ends(pr, root)


def come_since(pr: dict[str, Any], root: str, old: str, new: str, base: _DocsTree, head: _DocsTree,
               ) -> tuple[list[str], str | None]:
    """TD-452 (ShiftLead design §4.4b): (what the default branch now holds that refuses this PR, why that could not be
    read or None). The PR that moves a repo is refused each thing that differs between the commit its `Moved from:` line
    names and the default branch (ledgerboard's moved_behind()), whatever its base: a rebase carries nothing over
    again. An open PR below ``Ledgerboard: 4`` at both ends is refused once the default branch declares it.
    ``base`` and ``head`` are the trees of ``old`` and ``new`` (pr_ends()). A merged PR is read against the commit it
    merged onto, never what landed later."""
    is_open = pr["state"] != "merged"
    if moved_at(root, old):
        return [], None
    moving = moved_at(root, new)
    if moving and not any(p == LEDGER or p.startswith(LEDGER_DIR + "/") for p in base):
        return [], None   # a ledger new at the head was moved from nothing: as uncovered_decisions() has it (`held`)
    if not moving and not is_open:
        return [], None
    if is_open and (why := _unfetched(root)):
        return [], why
    tip = default_ref(root) if is_open else old
    if not moving:
        now = _DocsTree(root, tip)
        if not now.ok:
            return [], f"the tree at {tip} is unreadable"
        try:
            text = now.get(LEDGER_README)   # a v1 ledger has none, and has not moved
        except Unreadable as e:
            return [], str(e)
        import ledger as L  # sibling SYNC script
        return (["this repo has moved: rebase — the default branch's ledger declares `Ledgerboard: 4`, and this pull "
                 "request changes the ledger or the board as they were before"] if L.is_moved(text) else []), None
    return _moved_behind(root, old, tip, head)


def _moved_behind(root: str, old: str, tip: str, head: _DocsTree) -> tuple[list[str], str | None]:
    """come_since() for the PR that moves a repo: its head's `Moved from:` commit against ``tip``."""
    lb = _lb()
    named = lb.moved_from(head.get(LEDGER_README) or "")
    if named is None:
        return [], None   # uncovered_decisions() refuses it
    if not lb.MOVED_FROM_RE.fullmatch(named):
        return [f"`Moved from: {named}` names no commit: write there the id of the one the move was made from"], None
    then = git(["rev-parse", "--verify", "-q", f"{named}^{{commit}}"], cwd=root)
    if then is None:   # an open PR's fetch is made, and a merged one's base is here with all that is behind it
        return [], f"{named}, which `Moved from:` names, is not in this clone"
    then = then.strip()
    if (git(["merge-base", then, old], cwd=root) or "").strip() != then:
        return [f"`Moved from:` names {named}, which is neither this pull request's base nor behind it, so nothing says "
                "what the move was made from: rebase onto a default branch that holds it, or correct the line"], None
    was, now = _DocsTree(root, then), _DocsTree(root, tip)
    if not (was.ok and now.ok):
        return [], f"the tree at {then[:7]} or {tip} is unreadable"
    try:
        return [text for _, text in lb.moved_behind(was, now, this_repo(root))], None
    except Unreadable as e:
        return [], str(e)


@_base_fetched("na", "pass")
def row_gates(pr: dict[str, Any], root: str | None) -> dict[str, Any]:
    """TD-218, ledgerboard v2.4 (SPEC *The merge gate's verdicts*): the gates row. On a PR that touches the
    ledger or the board, ledgerboard's tripwire() — each `decision (<p>)` an entry open at the base and at the
    head loses that the diff does not account for (an answer on this repo's board, a reassign or an override)
    — and uncovered_decisions() — each `decision (<p>)` the PR adds with no board item to answer, and each new
    gate item none of whose answers lifts — over the PR's merge-base (merged: its merge commit's parent) and
    head. Every refusal and every tripwire flag fails the row, but a lift by someone other than the gate's
    person (`tripwire-by`), which review decides, and coverage resting on another repo's board
    (uncovered_decisions' flags), which not every machine reads: those are a ⚠. On a merged PR every finding
    is a ⚠, never a fail — the gate is the merge, and a --since sweep would otherwise fail every PR merged
    before the row existed, which nobody can now amend (as TD-201's form check). Only this repo's own board is
    read, so the verdict is the same on every machine. The migrate exemption reads the head commit's subject,
    so it holds for a one-commit migrate PR (merged, its squash subject carries `(#n)` and is not exempt, but
    merged findings only warn). An entry deleted outright, not archived, is not read by tripwire() (SPEC: it
    reads an entry open at the base and at the head); the ledger row fails that (TD-499). Forgeable: a
    well-formed hand edit passes, and review is the backstop.

    In a moved repo (moved_at(); ledgerboard v4.0, SPEC *The merge check of a moved ledger*, TD-395) the same two read
    the ledger alone and ask for no board item: a `decision` or a `step` that goes is accounted for by the entry's own
    lines, and one that comes has its sentence, its answers and its person. The PR that moves a repo is held to that,
    and to keeping each gate and leaving a board of notes. All of it is theirs; the row only prints it.

    What the default branch has gained since is come_since()'s (TD-452), and every one of its refusals is shown, since a
    session has to put each right. Where it cannot be read an open PR's row is unknown, and a merged one's has a ⚠.

    The trees are lazy dicts (_DocsTree): ledgerboard reads them by iteration and .get(), which this serves;
    .values() would see placeholders, so a ledgerboard that starts calling it needs this changed."""
    if other := _untouched("gates", pr, root, lambda f: ledger_path(f) or board_path(f),
                           "the PR touches neither the ledger nor the board"):
        return other
    if not root:
        return row("gates", "unknown", "no clone to read the gates' change from")
    old, new, why = _ends_as_it_stands(pr, root)
    if why or old is None or new is None:
        # merged, the row only warns (below), so a commit out of reach is not checked, as the ledger row's
        return row("gates", _no_ends_status(pr, why),
                   f"gates not checked: {why or 'no base or no head commit to read them at'}")
    base, head = _DocsTree(root, old), _DocsTree(root, new)
    if not (base.ok and head.ok):
        return row("gates", "unknown", f"the tree at {old[:7]} or {new[:7]} is unreadable")
    lb = _lb()
    repo = this_repo(root)
    subject = (git(["log", "-1", "--format=%s", new], cwd=root) or "").strip()
    try:
        trip = lb.tripwire(base, head, subject, repo)
        refusals, flags = lb.uncovered_decisions(base, head, [], repo)
        since, unread = come_since(pr, root, old, new, base, head)
    except (lb.Refused, Unreadable) as e:  # a repo name outside the grammar, a tree the format refuses, or a file git lost
        return row("gates", "unknown", f"gates not checked: {e}")
    if unread and pr["state"] != "merged":
        return row("gates", "unknown", f"gates not checked: {unread}")
    moved = moved_at(root, old) or moved_at(root, new)   # the PR that moves a repo is judged by the new rules too
    fails = [t for k, t in trip if k not in TRIPWIRE_REVIEW] + [gate_fix(k, t) for k, t in refusals]
    warns = [t for k, t in trip if k in TRIPWIRE_REVIEW] + [t for _, t in flags]
    if pr["state"] == "merged":  # as TD-201's form check: a sweep would fail every PR merged before the rule
        warns, since, fails = [*since, *fails, *warns, *([f"not checked: {unread}"] if unread else [])], [], []
    tail = "".join(f"; ⚠ {w}" for w in warns)
    if since or fails:
        more = f" (+{len(fails) - 2} more)" if len(fails) > 2 else ""
        spec = "The merge check of a moved ledger" if moved else "The merge gate's verdicts"
        rule = f" (ledgerboard SPEC *{spec}*: a gate is lifted by its person's answer; cadence.md §3.4.3)" if fails else " (cadence.md §3.4.3)"
        cures = answered_here(base, head, [t for _, t in trip]) if moved_at(root, old) else []
        return row("gates", "fail", "; ".join([*since, *fails[:2]]) + more
                   + rule + "".join(f"; {c}" for c in cures) + tail)
    if moved:
        return row("gates", "pass", "every person's gate removed is accounted for, and every one added has its sentence, "
                   "an answer that lifts it (a decision) and a person the ledger's People: lists" + tail)
    return row("gates", "pass", "every decision gate removed is accounted for, and every one added has a board item"
               + tail)


UNCOVERED_RE = re.compile(r"^(?P<tid>\S+) gains (?P<gate>decision \([^)]*\))")
MOVED_GAIN_RE = r"^(?P<tid>{}) gains (?P<kind>decision|step) \("   # in a moved repo, with the id's shape (entry_id.py)


def gate_fix(kind: str, text: str) -> str:
    """TD-244: an uncovered_decisions() refusal with the command that cures it, so a seat need not work it out."""
    m = UNCOVERED_RE.match(text) if kind == "decision-uncovered" else None
    if m:
        return f"{text}: {_add_decide_command(m['tid'] + ' ' + m['gate'], True)} (cadence.md §3.4.3)"
    if kind == "decision-no-lift":
        return f"{text}: give it `--lift <the answer that ends the wait>` (cadence.md §3.4.3)"
    m = re.match(MOVED_GAIN_RE.format(_ids().ID), text) if kind in ("gate-no-sentence", "gate-no-lift") else None
    if m:
        how = "ask {} --file <the question>" if m["kind"] == "decision" else 'step {} --step "<the step>"'
        return f"{text}: `ledger.py {how.format(m['tid'])}`"
    return text


# tripwire()'s refusals of a gate ended with `applied` or `archive`, or by another gate in its place, on no answer the base
# held: its entry and gate, and for a covered part the entry whose answer it went by. The words are ledgerboard's (docs/parity-pairs.md)
UNLANDED_RE = (r"^(?P<tid>{0}) (?:takes (?P<applied>{1}) off as gate applied|is archived with (?P<archived>{1}) with no answer|"
               r"drops (?P<part>{1}), which (?P<top>{0})'s question covers, and no answer of the person's stood)")


def answered_here(base: _DocsTree, head: _DocsTree, flags: Iterable[str]) -> list[str]:
    """TD-513: the cure for each entry of a moved repo whose answer this PR itself writes and then ends: one for the entry
    that has the answer, whichever of its parts ``flags`` name too. None where the head holds no answer, or one that
    answers nothing, or where the gate went by hand: landing the answer would not put those right."""
    lb = _lb()
    import ledger_person as P  # sibling SYNC script: what an answer that stands is
    shape = re.compile(UNLANDED_RE.format(_ids().ID, r"(?:decision|step) \([^)]*\)"))
    was, now = lb._moved_tree(base), lb._moved_tree(head)
    cures: dict[str, str] = {}
    for m in filter(None, map(shape.match, flags)):
        tid, gate = m["top"] or m["tid"], m["applied"] or m["archived"] or m["part"]
        num = lb._num(tid)
        text = now.live.get(num, now.closed.get(num))
        if text is None or not P.answer_stands(text, gate, was.readme):
            continue
        if num in now.live and not any(r["kind"] == "gate-applied" and lb._gate_key(r["gate"]) == lb._gate_key(gate)
                                       for r in lb._new_log(was.live.get(num), text)):
            continue   # the entry with the answer still holds its gate, or lost it by hand
        cures[tid] = (f"the person's answer on {tid} is new in this pull request, which also ends it: land the answer first, in a "
                      "pull request of its own, unless it has landed since, then merge the default branch into this one, keeping "
                      f"this branch's side of the conflict in {tid}'s file (cadence.md §3.5.8)")
    return list(cures.values())


LOG_SOURCES = "docs/ledger/log-sources.toml"  # the repo's host-log sources (TD-230; ledgerboard TD-045 rule 8)
# The person's paths (TD-230): a PR that changes one waits for the person, who merges it themselves — a session
# merges only on a passing check, so the row's fail is the hold. log-sources.toml names what files a host may
# read for a host-log gate, so a session's edit to it is the person's to accept (ledgerboard TD-045 rule 11).
PERSON_PATHS = (LOG_SOURCES,)


def board_grants_changed(root: str, old: str, new: str, files: list[str]) -> list[str] | None:
    """TD-292 (ledgerboard v3.4, its plan D2/D4): what of the board's grants a change between two commits makes —
    ``["the board's Delegates: grants"]`` where ledgerboard's delegates_changed() reads the first `Delegates:`
    line's grants as differing, ``"the board's People:"`` where the `People:` names differ (case-folded, in any
    order: a grant is live only while its person is on it), ``"the board's Not answers:"`` where the texts that answer
    nothing differ as not_an_answer() compares them (TD-433: one added over a real answer lets a later change of that
    answer pass as a first one) — [] when it changes none, and None when the
    board at either end cannot be read. A `Swept:` stamp, or any other README.md line, is none. In a moved repo the
    lines are the ledger's, and the PR that moves it is held to what the board's said (_asking_tree(), TD-395)."""
    base_t, head_t = _asking_tree(root, old, files), _asking_tree(root, new, files)
    if base_t is None or head_t is None or _odd_tree(base_t) or _odd_tree(head_t):
        return None
    lb = _lb()
    base, head = board_of(base_t), board_of(head_t)

    def folded(board: Any) -> list[str] | None:
        got = lb.board_people(board)
        return None if got is None else sorted(n.lower() for n in got)

    def nothing(board: Any) -> set[str]:   # no line and an empty one declare the same: no text
        return {lb._answer_text(x) for x in lb.board_not_answers(board) or []}
    was, now = moved_at(root, old), moved_at(root, new)
    whose, moving = ("the ledger's" if was or now else "the board's"), (" (not as the board had it)" if now and not was else "")
    out = []
    # a grant is live only while the line is faultless (delegation_covers), so a change that clears a fault (a
    # second line dropped, a grant named twice merged) widens what a delegate may answer with the same grants
    if lb.delegates_changed(base, head) or bool(lb.delegates_problems(base)) != bool(lb.delegates_problems(head)):
        out.append(f"{whose} Delegates: grants{moving}")
    if folded(base) != folded(head):
        out.append(f"{whose} People:{moving}")
    if nothing(base) != nothing(head):
        out.append(f"{whose} Not answers:{moving}")
    return out


def _gone(root: str, old: str, new: str, paths: Iterable[str]) -> list[str]:
    """Those of ``paths`` there at ``old`` and gone at ``new``: a rename shows the forge only its new name.
    Raises Unreadable where either end cannot be read, which row_person() gives as unknown (TD-471)."""
    return [p for p in paths if _there(root, old, p) and not _there(root, new, p)]


def _asking_touched(pr: dict[str, Any], root: str | None, old: str | None, new: str | None) -> set[str]:
    """The files a PR changes, or takes away, whose preamble may say who may be asked and what answers nothing: the
    board's README.md or its stub, and the ledger's README.md, which says nothing of it before a repo moves (TD-395)."""
    asks = (f"{BOARD_DIR}/{_lb().BOARD_README}", BOARD_STUB, LEDGER_README)
    touched = {f for f in pr.get("files") or [] if f in asks}
    if root and old and new:
        touched |= set(_gone(root, old, new, asks))
        try:
            if LEDGER_README in touched and not (moved_at(root, old) or moved_at(root, new)):
                touched.discard(LEDGER_README)
        except Unreadable:
            pass   # it stays touched, and board_grants_changed() finds the same end unreadable: None, an unknown row
    elif root and pr["state"] == "merged":
        touched.discard(LEDGER_README)   # out of reach, and the row only warns: not checked, as the gates row's
    return touched


@_base_fetched("na")
def row_person(pr: dict[str, Any], root: str | None = None) -> dict[str, Any]:
    """TD-230: the person row. An open PR that changes one of PERSON_PATHS fails it: the person reads and
    merges that PR, never a session. Merged, it is a ⚠ (a sweep never fails history). TD-292: so does one that
    changes the board's `Delegates:` grants, its `People:` or its `Not answers:` (board_grants_changed()) — who may
    answer for the person, and which answers count, are the person's to change; a PR touching the board's preamble whose change
    cannot be read is unknown. Each of these files is looked for gone whatever the PR lists, since the forge lists one
    moved away by its new name alone (TD-495); where the commits cannot be found, _unseen_status(). In a moved repo
    those lines are in the ledger's README.md, and are guarded there (TD-395)."""
    files = pr.get("files") or []
    hit = [p for p in PERSON_PATHS if p in files]
    old, new, why = _ends_as_it_stands(pr, root) if root else (None, None, None)
    try:
        touched = _asking_touched(pr, root, old, new)
        if root and old and new:
            hit += [p for p in _gone(root, old, new, PERSON_PATHS) if p not in hit]
    except Unreadable as e:
        return row("person", "unknown", f"{e}, so a change to what is the person's cannot be ruled out")
    if touched:
        whose = "the ledger's or the board's" if LEDGER_README in touched else "the board's"
        if not root:
            return row("person", "unknown", f"the PR changes {whose} preamble, and there is no clone to read "
                       "whether it changes its Delegates: grants, People: or Not answers:")
        got = board_grants_changed(root, old, new, files) if old and new else None
        if got is None:
            return row("person", "unknown", f"the PR changes {whose} preamble, unreadable here "
                       f"({why or 'the board at either end'}), so a change to its Delegates: grants, People: or Not answers: "
                       "cannot be ruled out")
        hit += got
    if not hit and why:   # the forge's list alone, which has a rename's new name only
        return row("person", _unseen_status(pr, why),
                   f"the person's paths not checked: {why}, and the forge's list does not name a file moved away")
    if not hit:
        return row("person", "na", "the PR changes none of the person's paths")
    what = f"{', '.join(hit)} is the person's (TD-230)"
    if pr["state"] == "merged":
        return row("person", "pass", f"⚠ {what}: merged — the person merges such a PR")
    return row("person", "fail", f"{what}: the person reads and merges this PR, never a session (cadence.md §3.4.5)")


REVIEWS_DIR = "docs/reviews"   # a design's review record, docs/reviews/TD-NNN.md (cadence §4.8)
PART_OF_RE = r"^\*\*Part of:\*\*\s*({})\b"   # with the id's shape, which entry_id.py holds
RECORD_LINE_RE = re.compile(r"^\*\*(Reach|Go by):\*\*[ \t]*(.*?)[ \t]*$", re.M)


def _far_globs(root: str, sha: str) -> tuple[list[str], str | None]:
    """(globs, why) from the [far-reaching] table of docs/cadence.toml at ``sha`` (TD-281 rule 5): ([], why)
    with no file, no table or no tomllib; raises ValueError naming a table cadence_config would refuse, or what git cannot read."""
    here = os.path.dirname(os.path.abspath(__file__))
    if here not in sys.path:
        sys.path.insert(0, here)
    import cadence_config as C  # sibling SYNC script: the one settings reader (§9.18)
    try:
        import tomllib
    except ImportError:
        raise ValueError("this Python has no tomllib (3.11+)") from None
    text = _show(root, sha, C.REPO_FILE)
    if text is None:
        return [], f"the base has no {C.REPO_FILE}"
    try:
        table = tomllib.loads(text)
    except tomllib.TOMLDecodeError as e:
        raise ValueError(f"the base's {C.REPO_FILE} is not TOML: {e}") from None
    try:
        far = C.far_reaching([(C.REPO_FILE, table)])
    except C.ConfigError as e:
        raise ValueError(str(e)) from None
    if not far or not far["paths"]:
        return [], f"the base's {C.REPO_FILE} has no [far-reaching] paths"
    return far["paths"], None


def row_reach(pr: dict[str, Any], root: str | None = None) -> dict[str, Any]:
    """TD-290 (TD-281 rule 7): a far-reaching build waits for the person at merge when its design's Go was not
    theirs. A PR whose title names a build — an entry `**Part of:**` a design with a review record holding a
    `Reach:` line — and which changes a file a base-tree `[far-reaching]` glob matches, or takes one away (the forge
    lists one moved elsewhere by its new name alone, TD-500), fails while open
    unless that record's `Go by:` names a person (on the board's `People:`, where the base board has one, or in a moved
    repo the ledger's); merged, a ⚠. The globs, the record and that line are all read from the base, never the PR."""
    if not pr.get("files") or not title_entries(pr):
        return row("reach", "na", "the PR names no entry, or changes no file")
    return _reach_judged(pr, root)


def _build_entry(root: str, old: str, new: str, n: int) -> str:
    """The text of the build's entry at the base, else as the PR adds it (never the PR's edit of one); "" where neither
    has it."""
    for rev in (old, new):
        for p in (f"{LEDGER_DIR}/{d}{x}" for d in ("", "archive/") for x in _ids().file_names(n, _ids().here())):
            entry = _show(root, rev, p)
            if entry is not None:
                return entry
    return ""


def _design_go(root: str, old: str, title: str, entry: str) -> tuple[str, str, str]:
    """("note" | "bad" | "by", its words, who the Go is by where it is "by") of the design that the build ``entry``, named
    ``title``, is part of, its review record read at ``old``."""
    m = re.search(PART_OF_RE.format(_ids().ID), entry, re.M)
    if not m:
        return "note", f"{title} is part of no design", ""
    num = _ids().number(m[1])
    d = _ids().spell(num, _ids().prefix(m[1]))
    rec = next(filter(None, (_show(root, old, f"{REVIEWS_DIR}/{x}") for x in _ids().file_names(num, _ids().here()))), None)
    if rec is None:
        return "note", f"design {d} has no review record", ""
    head = {k.lower(): v for k, v in RECORD_LINE_RE.findall(rec)}
    if "reach" not in head:
        return "note", f"design {d}'s record has no Reach: line (it predates TD-281)", ""
    go_by = (head.get("go by") or "").strip()
    who = (go_by.split() or [""])[0].strip("*_`.,;:")
    if not who or who.lower() in ("judge", "pending", "none"):
        return "bad", f"design {d}'s Go is by {go_by or 'nobody yet (no Go by: line)'}", ""
    return "by", f"design {d}'s Go is by {who}", who


def _who_may_go(root: str, old: str) -> tuple[list[str] | None, str]:
    """(the people on the `People:` line at ``old``, or None where there is none to read; what holds that line)."""
    tree = _asking_tree(root, old)
    board = board_of(tree) if tree is not None else None
    return _lb().board_people(board) if board else None, "ledger" if moved_at(root, old) else "board"


def _designs_go(root: str, old: str, new: str, named: dict[int, str]) -> tuple[list[str], list[str], list[str], str]:
    """(what is said of the designs the ``named`` builds are part of; each whose Go is no person's; each whose Go names
    someone there is no People: line to check against; what holds that line)."""
    notes, bad, unverified = [], [], []
    asked: tuple[list[str] | None, str] | None = None   # read once, where a Go names someone
    for n in sorted(named):
        kind, words, who = _design_go(root, old, named[n], _build_entry(root, old, new, n))
        if kind != "by":
            (bad if kind == "bad" else notes).append(words)
            continue
        asked = asked or _who_may_go(root, old)
        people, where = asked
        if people is None:
            unverified.append(f"{words}, and the base has no {where} People: line to check the name against")
        elif who.lower() not in {p.lower() for p in people}:
            bad.append(f"{words}, who is not on the {where}'s People: ({', '.join(people)})")
        else:
            notes.append(words)
    return notes, bad, unverified, asked[1] if asked else "board"


def _reach_row(pr: dict[str, Any], hit: list[str], notes: list[str], bad: list[str], unverified: list[str], where: str) -> dict[str, Any]:
    """The row of a PR that changes the far-reaching files ``hit``, by what _designs_go() found."""
    shown = ", ".join(hit[:3]) + (f" and {len(hit) - 3} more" if len(hit) > 3 else "")
    if unverified and not bad:
        what = f"{shown} far-reaching; " + "; ".join(unverified)
        if pr["state"] == "merged":
            return row("reach", "pass", f"⚠ {what}")
        return row("reach", "unknown", f"{what} — add People: to the {where}, or the person merges this build (cadence.md §3.4.7)")
    if not bad:
        return row("reach", "na" if not any("Go is by" in x for x in notes) else "pass",
                   f"{shown} far-reaching; " + "; ".join(notes))
    what = f"{shown} far-reaching (the base's [far-reaching]), and " + "; ".join(bad)
    if pr["state"] == "merged":
        return row("reach", "pass", f"⚠ {what}: merged — the person merges such a build")
    return row("reach", "fail", f"{what}: the person reads and merges this build, never a session (cadence.md §3.4.7)")


@_base_fetched("na", "pass", docs_only=False)
def _reach_judged(pr: dict[str, Any], root: str | None) -> dict[str, Any]:
    """row_reach() of a PR that names an entry and changes a file: each thing it reads is the base's (TD-501)."""
    import fnmatch
    files = pr.get("files") or []
    if not root:
        return row("reach", "unknown", "no clone to read the base from")
    old, new, why = _ends_as_it_stands(pr, root)
    if why or not old or not new:
        return row("reach", _no_ends_status(pr, why),
                   f"reach not checked: {why}")
    try:
        globs, gwhy = _far_globs(root, old)
    except ValueError as e:
        return row("reach", "unknown", f"reach not checked: {e}")
    if not globs:
        return row("reach", "na", f"nothing is far-reaching here: {gwhy}")
    gone = _files_gone(root, old, new, ".")
    if gone is None:
        return row("reach", "unknown", f"reach not checked: git cannot say which files went between {old[:7]} and {new[:7]}")
    hit = [f for f in dict.fromkeys([*files, *gone]) if any(fnmatch.fnmatch(f, g) for g in globs)]
    if not hit:
        return row("reach", "na", "the PR changes no far-reaching path")
    return _reach_row(pr, hit, *_designs_go(root, old, new, title_entries(pr)))


@_base_fetched("na")   # its pass is read off the head alone
def row_sources(pr: dict[str, Any], root: str | None) -> dict[str, Any]:
    """TD-230 (ledgerboard TD-045 rule 13): on a PR that touches the ledger or log-sources.toml, ``hostlog.py
    validate --ledger`` over its head — log-sources.toml's checks, and each open entry's host-log check whose
    source no default or profile declares (a gate silent on every host). A problem fails the row (merged, a
    ⚠, as the gates row); a warning is a ⚠. Read off the head commit, never the working tree."""
    if other := _untouched("sources", pr, root, ledger_path, "the PR touches neither the ledger nor log-sources.toml"):
        return other
    if not root:
        return row("sources", "unknown", "no clone to read the head from")
    _, new, why = pr_ends(pr, root)
    if not new:   # and then `why` says why
        return row("sources", _no_ends_status(pr, why),
                   f"sources not checked: {why}")
    here = os.path.dirname(os.path.abspath(__file__))
    if here not in sys.path:
        sys.path.insert(0, here)
    import hostlog as H  # sibling SYNC script: the host-log reader's validate
    import ledger as L  # sibling SYNC script
    if H.tomllib is None:
        return row("sources", "unknown", f"sources not checked: {H.NO_TOMLLIB}")
    try:
        conf = _show(root, new, LOG_SOURCES) or ""   # with no file, no source is declared
        text, _, damage, _ = ledger_pair_at(L, root, new)
    except Unreadable as e:
        return row("sources", "unknown", f"sources not checked: {e}")
    if damage:
        return row("sources", "unknown", f"the ledger at {new[:7]} is unreadable: {damage}")
    probs, warns = H.validate_text(conf, LOG_SOURCES, text)
    if pr["state"] == "merged":
        warns, probs = [*probs, *warns], []
    tail = "".join(f"; ⚠ {w}" for w in warns)
    if probs:
        more = f" (+{len(probs) - 2} more)" if len(probs) > 2 else ""
        return row("sources", "fail", "; ".join(probs[:2]) + more
                   + " — `hostlog.py validate --repo-config docs/ledger/log-sources.toml --ledger docs/ledger` (cadence.md §3.4.4)" + tail)
    return row("sources", "pass", "log-sources.toml checked, and every host-log gate's source is declared" + tail)


def _merged_pr_commits(pr: dict[str, Any]) -> int | None:
    """How many commits a merged PR carried, as its forge says (TD-224), or None when it cannot say."""
    ask = getattr(FORGE, "pr_commits", None)
    if ask is None:
        return None
    try:
        return ask(pr)
    except F.ForgeUnreadable:
        return None


def _tool_pr_commit(pr: dict[str, Any], root: str) -> tuple[str, list[str]] | None:
    """(sha, files) of the one commit that is a tool-made PR's whole change, or None. That commit is
    the whole PR only when it is one commit: merged, a single-parent landed commit of a PR its forge
    says carried one commit (TD-224: not its subject, since a rebase merge leaves its last commit,
    whose subject is whatever its author typed, and the earlier ones would go unread); open, the one
    commit between the default branch and the head. None when it is not one, the forge gives no
    count, or its commit is not in this clone."""
    sha = pr.get("merge_sha") if pr["state"] == "merged" else pr.get("head_sha")
    if not sha:
        return None
    fetch_once(root)
    parents = git(["log", "-1", "--format=%P", sha], cwd=root)
    if len((parents or "").split()) != 1:
        return None  # unreadable, the root, or a merge commit
    if pr["state"] == "merged":
        if _merged_pr_commits(pr) != 1:
            return None
    elif (git(["rev-list", "--count", f"{default_ref(root)}..{sha}"], cwd=root) or "").strip() != "1":
        return None
    # a submodule moved is a change too, whatever .gitmodules says to ignore
    names = git(["diff-tree", "--no-commit-id", "--name-only", "--ignore-submodules=none", "-r", "-z", sha], cwd=root)
    return sha, [f for f in (names or "").split("\0") if f]


def pr_ends(pr: dict[str, Any], root: str) -> tuple[str | None, str | None, str | None]:
    """(base, head, None) — the commits a PR's change runs between: an open PR's merge-base with the default
    branch and its head, a merged PR's merge commit's parent and that commit — or (None, None, why)."""
    if pr["state"] == "merged":
        new = pr.get("merge_sha")
        old = f"{new}^" if new else None
    else:
        new = pr.get("head_sha")
        old = None
    if not new:
        return None, None, f"{FORGE.cli if FORGE else 'the forge'} gave no commit"
    if git(["cat-file", "-e", f"{new}^{{commit}}"], cwd=root) is None:
        fetch_once(root)
        if git(["cat-file", "-e", f"{new}^{{commit}}"], cwd=root) is None:
            return None, None, f"{new[:7]} is not in this clone"
    if old is None:
        mb = git(["merge-base", default_ref(root), new], cwd=root)
        if not mb:
            return None, None, f"no merge-base of {new[:7]} with {default_ref(root)}"
        old = mb.strip()
    return old, new, None


def _no_ends_status(pr: dict[str, Any], why: str | None) -> str:
    """The status of a row that pr_ends() gave ``why`` and no commits: a merged PR's row only warns, so one whose commit
    is out of this clone's reach is `na`, not checked; any other is `unknown`."""
    return "na" if pr["state"] == "merged" and "not in this clone" in (why or "") else "unknown"


def _unseen_status(pr: dict[str, Any], why: str | None) -> str:
    """The status of a row whose files the forge's list does not name, on a PR whose commits were not found: whether one
    was moved away cannot be told. _no_ends_status() where the list has a file under ``docs/``, else n/a, so that a PR of
    code alone is not held up by it (TD-480, TD-485, TD-495)."""
    return _no_ends_status(pr, why) if any(f.startswith("docs/") for f in pr.get("files") or []) else "na"


def _verdict_args(pr: dict[str, Any], root: str, old: str, new: str) -> tuple[Any, ...] | None:
    """What ledgerboard's merge-gate verdicts take of a PR whose change runs from ``old`` to ``new`` (pr_ends()):
    ``(base tree, head tree, files, subject, commits, created, merged, repo)``; None when the forge gave no
    createdAt it could read."""
    try:  # the forge's ISO timestamps, as aware datetimes (a verdict takes each as its UTC date)
        created = parse_ts(pr.get("created_at"))
        merged = parse_ts(pr.get("merged_at")) if pr["state"] == "merged" else None
    except ValueError:
        return None
    if not created:
        return None
    found = _tool_pr_commit(pr, root)
    # the one commit's own files, read by git (diff-tree); else the forge's list, which check_pr() took whole or not at all
    files = sorted(found[1]) if found else sorted(pr.get("files") or [])
    subject = (git(["log", "-1", "--format=%s", new], cwd=root) or "").strip()
    if pr["state"] == "merged":
        subject = subject.removesuffix(f" ({pr.get('ref') or ''})")
    return (_DocsTree(root, old), _DocsTree(root, new), files, subject,
            1 if found else 2,  # 2: not one commit, all a verdict asks
            created, merged, this_repo(root))


NO_DATE = "the forge gave no createdAt it could read"


def row_lift_pr(pr: dict[str, Any], root: str | None) -> dict[str, Any] | None:
    """TD-218, ledgerboard v2.4 (SPEC *The merge gate's verdicts*): a PR whose board change answers a gate item
    (board_gate_answers: an item whose Context names a gate gains a `Decided:`) is judged by lift_pr_verdict(),
    even when it changes no ledger file. A decide lift — one commit under the board's decide subject, the
    board's one item answered by edit_item() and the ledger byte-equal to decide_lift()'s result, dated within
    a day of the PR — passes the review row: the person's answer is its review. Any other such PR takes
    ordinary review, its row naming why it is not a lift. None when the PR answers no gate item, or its trees
    cannot be read (the next carve-out, then the ordinary review row, decides)."""
    files = pr.get("files") or []
    if not root or not any(board_path(f) for f in files):
        return None
    old, new, _ = pr_ends(pr, root)
    if old is None or new is None:
        return None
    b_tree, h_tree = _board_tree(root, old, files), _board_tree(root, new, files)
    if b_tree is None or h_tree is None:
        return None
    if _odd_tree(b_tree) or _odd_tree(h_tree):
        ordinary = row_review(pr)
        ordinary["detail"] += " — the board holds a line break other than a newline, so no carve-out reads it (cadence.md §4.6.1)"
        return ordinary
    b_board = _as_v3(board_of(b_tree), b_tree)
    if b_board is None or not board_gate_answers(b_board, board_of(h_tree)):
        return None
    args = _verdict_args(pr, root, old, new)
    verdict_ = (_lb().lift_pr_verdict(*args) if args else
                {"carve_out": False, "review": [("lift-no-date", NO_DATE)]})
    if verdict_["carve_out"]:
        out = row("review", "pass", "decide lift (ledgerboard SPEC *The merge gate's verdicts*): one commit, the "
                  "board's answer and the ledger decide_lift() writes — the person's answer is the review; "
                  "no comment needed")
        out["carve_out"] = "decide-lift"   # a tool merge, not a bypass, to --since's merged-outside list (TD-234)
        return out
    ordinary = row_review(pr)
    reason = verdict_["review"][0][1] if verdict_["review"] else "not a decide lift"
    ordinary["detail"] += f" — it answers a gate item and is not a decide lift ({reason}), so it takes review (cadence.md §4.6.2)"
    return ordinary


def row_ledger_lift_pr(pr: dict[str, Any], root: str | None) -> dict[str, Any] | None:
    """TD-262, ledgerboard v3.3 (SPEC *The merge gate's verdicts*, its TD-115/TD-123): ShiftLead's **Lift the hold**
    press lands a PR of its own under ledgerboard's lift subject, `<tool>: lift decision (<p>) on TD-n (session n/a)`,
    whose diff is the writers' lift of that one gate by its person (lift_gate()) and, at most, each board item that
    covered the gate closed `— lifted`. It is judged by ledger_lift_verdict(), which recomputes the lift over the
    PR's base and head trees — never by its title alone, which any hand edit could carry. A lift that passes is the
    review row's `lift` carve-out: the person's press is the review. Any other PR under that title takes ordinary
    review, its row naming why it is not a lift. None when the title is no lift subject, or the trees cannot be read
    (the next carve-out, then the ordinary review row, decides)."""
    if not root or _lb().subject_kind(pr.get("title") or "") != "lift":
        return None
    old, new, _ = pr_ends(pr, root)
    if old is None or new is None:
        return None
    args = _verdict_args(pr, root, old, new)
    verdict_ = (_lb().ledger_lift_verdict(*args) if args else
                {"carve_out": False, "review": [("ledger-lift-no-date", NO_DATE)]})
    if verdict_["carve_out"]:
        out = row("review", "pass", "ledger lift (ledgerboard SPEC *The merge gate's verdicts*): one commit, the "
                  "entry's gate lifted by its person as lift_gate() writes it, its covering item at most closed "
                  "— the person's press is the review; no comment needed")
        out["carve_out"] = "lift"   # a tool merge, not a bypass, to --since's merged-outside list
        return out
    ordinary = row_review(pr)
    reason = verdict_["review"][0][1] if verdict_["review"] else "not a ledger lift"
    ordinary["detail"] += f" — its title is a lift's and it is not a ledger lift ({reason}), so it takes review (cadence.md §4.6.3)"
    return ordinary


def _events_unproved(root: str, base: str, events: list[dict[str, str]]) -> list[str]:
    """Why each ``event`` gate of a sweep's lifts (sweep_lifts_verdict()'s ``events``) is not proved now, naming it;
    [] when all are. Each one's check is run again through event_checks.py. The gate is off the entry at the head, so
    the gate, its section, its `gate added` date and the repo's log-sources.toml are read at ``base``. A `host-log`
    check must give the very evidence the Log line names: its log is one host's, where no reviewer can look. A gate
    the default branch has changed since ``base`` is not proved either: its check now is not the one that was run."""
    from pathlib import Path

    import event_checks as E  # sibling SYNC script: the one runner
    import ledger as L  # sibling SYNC script
    top = Path(root)

    def at(ref: str) -> tuple[dict[tuple[str, str], dict[str, Any]], str] | str:
        """The event gates and the log-sources.toml text at ``ref``, or why they cannot be read."""
        io = L.git_io(top, ref, "docs")
        text = L.read_pair(L.LEDGER_DIR_REL, None, io)[0] if io else None
        if io is None or text is None:
            return f"the ledger at {ref[:12]} cannot be read"
        folder, name = E.LOG_SOURCES.rsplit("/", 1)
        sources = io[1](E.LOG_SOURCES) if name in (io[0](folder) or []) else ""
        if sources is None:
            return f"{E.LOG_SOURCES} at {ref[:12]} cannot be read"
        return {(g["id"], f"event ({g['name']})"): g for g in E.gates(text)}, sources
    then, tip = at(base), at(default_ref(root))
    if isinstance(then, str) or isinstance(tip, str):
        return [x for x in (then, tip) if isinstance(x, str)]
    (was, sources), (is_now, sources_now) = then, tip
    runner = E.Runner(top, log_sources=sources, host_file=Path(HOST_CONFIG).expanduser() if HOST_CONFIG else None)
    out = []
    for ev in events:
        name, gate = f"{ev['id']} {ev['gate']}", was.get((ev["id"], ev["gate"]))
        if gate is None:
            out.append(f"{name}: no such gate at {base[:7]}")
            continue
        if is_now.get((ev["id"], ev["gate"])) != gate or (sources_now != sources and gate["check"]
                                                          and gate["check"]["type"] == "host-log"):
            out.append(f"{name}: {default_ref(root)} has changed it since this PR's base")
            continue
        got = runner.run(gate)
        if got["outcome"] != "passed":
            out.append(f"{name}: its check reads {got['outcome'] or 'no outcome'} now ({got['why']})")
        elif gate["check"]["type"] == "host-log" and got["evidence"] != ev["evidence"]:
            out.append(f"{name}: its check passed on {got['evidence']}, and the Log line names {ev['evidence']}")
    return out


def _unseen_change(root: str, old: str, new: str, tree: Mapping[str, str], files: list[str],
                   base: Mapping[str, str] | None = None) -> str | None:
    """What a PR does to ``files`` that a verdict over the trees' text cannot see, or None: a file's mode, or bytes that
    git_io's reading normalizes away (a carriage return, a byte that is no UTF-8). With ``base``, the base's tree, a
    file may also come, as a plain one, or go; without it each is changed in place."""
    absent = "000000"

    def as_read(sha: str, f: str, text: str | None) -> bool:
        r = subprocess.run(["git", "-C", root, "cat-file", "blob", f"{sha}:{f}"], capture_output=True, check=False)
        return r.returncode == 0 and text is not None and r.stdout == text.encode()
    for f in files:
        raw = git(["diff", "--raw", "-z", "--no-renames", old, new, "--", f], cwd=root)
        modes = (raw or "").lstrip(":").split()[:2]
        comes_or_goes = base is not None and (modes == [absent, "100644"] or modes[1:] == [absent])
        if len(modes) != 2 or modes[0] != modes[1] and not comes_or_goes:
            return f"{f} changes in its file mode, or its change cannot be read"
        # the base's bytes too: a file rewritten with other line ends alone reads as no change
        if (base is not None and modes[0] != absent and not as_read(old, f, base.get(f))
                or modes[1] != absent and not as_read(new, f, tree.get(f))):
            return f"{f} holds a carriage return or a byte that is no UTF-8, or cannot be read"
    return None


def row_sweep_lifts_pr(pr: dict[str, Any], root: str | None) -> dict[str, Any] | None:
    """TD-384, ledgerboard v4.0 (SPEC *The merge gate's verdicts*, its TD-401): a gate sweep's lifts, all of a pass
    in one PR titled `ledger: gate sweep <date> — <n> gates lifted`. sweep_lifts_verdict() recomputes each lift over
    the base and head trees, never trusting the title: every file is an open entry's and is lift_gate()'s of the
    base's, for `until` and `event` gates alone. While the PR is open each event's check is run again too
    (_events_unproved()), since a lifted gate never comes back. A merged one is judged by the verdict alone. One that
    passes is the review row's `gate-sweep-lifts` carve-out: the check is the review. Any other PR under that title
    takes ordinary review, its row naming why. None when the title is no sweep's, or the trees cannot be read.
    ShiftLead's home looks for that word in this file, to know that a pin has the verdict (parity-pairs.md)."""
    if not root or _lb().sweep_subject_parts(pr.get("title") or "") is None:
        return None
    old, new, _ = pr_ends(pr, root)
    if old is None or new is None:
        return None
    args = _verdict_args(pr, root, old, new)
    verdict_ = (_lb().sweep_lifts_verdict(*args) if args else
                {"carve_out": False, "review": [("sweep-no-date", NO_DATE)], "events": []})
    if args and verdict_["carve_out"]:
        unproved = []
        if pr["state"] != "merged":
            unproved = _events_unproved(root, old, verdict_["events"])
            if pr["title"] != args[3]:   # the squash takes its subject from the title
                unproved.append("the title is not its commit's subject")
            unseen = _unseen_change(root, old, new, args[1], args[2])
            if unseen:
                unproved.append(unseen)
        if not unproved:
            again = f", {len(verdict_['events'])} event check(s) passed again" if pr["state"] != "merged" else ""
            out = row("review", "pass", "gate sweep's lifts (ledgerboard SPEC *The merge gate's verdicts*): one commit, "
                      f"each entry as lift_gate() writes it{again} — the check is the review; no comment needed")
            out["carve_out"] = "gate-sweep-lifts"   # a tool merge, not a bypass, to --since's merged-outside list
            return out
        reason = "; ".join(unproved)
    else:
        reason = verdict_["review"][0][1]
    ordinary = row_review(pr)
    ordinary["detail"] += (f" — its title is a gate sweep's and it does not pass as its lifts ({reason}), so it takes "
                           "review (cadence.md §4.6.4)")
    return ordinary


def _not_the_write(pr: dict[str, Any], root: str, old: str, new: str) -> str | None:
    """Why a PR titled as a person's write is not that write and nothing else, or None when it is."""
    from ledgerboard import ledger as LBL
    args = _verdict_args(pr, root, old, new)
    if not args:
        return NO_DATE
    base, head, files, subject, commits, created, merged, _ = args
    if commits != 1:
        return "it is not one commit"
    if pr["state"] != "merged" and pr["title"] != subject:   # the squash takes its subject from the title
        return "the title is not its commit's subject"
    if not (base.ok and head.ok):
        return "its trees cannot be read"

    def whole(tree: _DocsTree, sha: str) -> dict[str, str]:   # with the changed files outside docs/: the verdict takes no list of files
        texts = {f: _show(root, sha, f) for f in files if f not in tree}
        return {**dict(tree.items()), **{f: t for f, t in texts.items() if t is not None}}
    was, now = whole(base, old), whole(head, new)
    unseen = _unseen_change(root, old, new, now, files, was)
    if unseen:
        return unseen
    got = LBL.person_pr_verdict(was, now, subject, created, merged)
    return None if got["carve_out"] else got["review"][0][1]


def row_person_write_pr(pr: dict[str, Any], root: str | None) -> dict[str, Any] | None:
    """TD-395, ledgerboard v4.0 (SPEC *A person's write, judged*): in a moved repo, a tool's own PR titled
    `<tool>: person <action> <args> (session n/a)`: the person's answer or press, a question or a step put to them, an
    archive, a number given. person_pr_verdict() makes that write again from the base and compares every file, so
    a PR that passes is the write and nothing else, and needs no comment: the `person-write` carve-out. Like the others
    it proves the write's shape, never who pressed. Any other PR under that title takes ordinary review, its row
    naming why. None in a repo that has not moved, under another title, or when its commits cannot be read."""
    lb = _lb()
    parts = lb.person_subject_parts(pr.get("title") or "") if root else None
    if not root or parts is None:
        return None
    old, new, _ = pr_ends(pr, root)
    if old is None or new is None or not moved_at(root, old):
        return None
    reason = _not_the_write(pr, root, old, new)
    if reason is None:
        out = row("review", "pass", f"a person's write (ledgerboard SPEC *A person's write, judged*): {parts['action']} "
                  f"{' '.join(parts['args'])}, one commit, every file as the writer makes it again from the base — no "
                  "comment needed")
        out["carve_out"] = "person-write"   # a tool merge, not a bypass, to --since's merged-outside list
        return out
    ordinary = row_review(pr)
    ordinary["detail"] += (f" — its title is a person's write and it does not pass as one ({reason}), so it takes review "
                           "(ledgerboard SPEC *A person's write, judged*)")
    return ordinary


def _appends_gate_answer(root: str, sha: str, files: list[str]) -> bool:
    """Whether a board append at ``sha`` adds an item that carries a `Decided:` and whose Context names a gate
    (ledgerboard's _item_gate, as gate_answer reads it): a gate's answer, which lands as a decide lift (TD-218)
    and is never an append's. True when the board's change cannot be read."""
    b_tree, h_tree = _board_tree(root, f"{sha}^", files), _board_tree(root, sha, files)
    if b_tree is None or h_tree is None:
        return True
    lb = _lb()
    return any(it.decided is not None and lb._item_gate(it)[1] is not None
               for it in _new_items(board_of(b_tree), board_of(h_tree)))


def row_board_edit_pr(pr: dict[str, Any], root: str | None) -> dict[str, Any] | None:
    """TD-083, cadence §4.5: a tool lands a board edit by a PR of its own, merged at once.
    Its review is the person's click, so the review row passes it — when the title is
    board_edit.py's fixed message, the PR touches the board alone, and its commit
    (_tool_pr_commit) is the one-item edit the direct audit accepts (classify_direct, the same
    rules). TD-237, cadence §4.4: a tool's board append by a PR of its own passes the same way —
    the title ledgerboard's `append` subject (or a legacy form), the board alone, its one commit
    the append the direct audit accepts (`board-append`), and no appended item a gate's answer
    (a `Decided:` on an item whose Context names a gate: a decide lift's, TD-218). None otherwise:
    the ordinary review row decides."""
    if not root:
        return None
    kind = _lb().subject_kind(pr.get("title") or "")
    if kind not in ("edit", "append"):
        return None
    files = pr.get("files") or []
    if not files or not all(f.startswith(BOARD_DIR + "/") for f in files):
        return None
    found = _tool_pr_commit(pr, root)
    if not found:
        return None
    sha, files = found
    cls, _ = classify_direct(root, sha, pr["title"], files)
    if kind == "append":
        if cls != "board-append" or _appends_gate_answer(root, sha, files):
            return None
        out = row("review", "pass", "tool-made board append (cadence §4.4 carve-out, by a PR of its own): the "
                  "append subject, new item files each with a Due: — no comment needed")
        out["carve_out"] = "board-append"
        return out
    if cls != "board-edit":
        return None
    out = row("review", "pass", "tool-made board edit (cadence §4.5 carve-out): board_edit.py's message, "
              "one item's file, and the links to it that its close rewrote — the person's action is the review; no "
              "comment needed")
    out["carve_out"] = "board-edit"
    return out


def row_unnumbered_pr(pr: dict[str, Any], root: str | None) -> dict[str, Any] | None:
    """TD-396, cadence §4.4, §4.6.1: in a moved repo that refuses direct pushes, a service account's entries with no
    number yet land by a PR of their own, which passes the review row where its one commit is what the direct audit
    accepts (`unnumbered`), whatever its title. None otherwise: the ordinary review row decides."""
    files = pr.get("files") or []
    if not root or not files or not all(f.startswith(UNNUMBERED) for f in files):
        return None
    found = _tool_pr_commit(pr, root)
    if not found or classify_direct(root, found[0], pr["title"], found[1])[0] != "unnumbered":
        return None
    out = row("review", "pass", f"{len(found[1])} new entry file(s) with no number yet, each as the ledger's writer makes it, "
              "and nothing else (cadence §4.4 carve-out, by a PR of its own) — no comment needed")
    out["carve_out"] = "unnumbered"
    return out


def row_queue_edit_pr(pr: dict[str, Any], root: str | None) -> dict[str, Any] | None:
    """TD-119, cadence §2.4: a tool (ShiftLead's Queue) lands a rank edit — the person moved a card —
    by a PR of its own, under ledgerboard's `queue: rank|join|prune TD-… (<tool>)` subject. The
    review row passes it, as a tool edit (class `queue-edit`), when the title is that subject, the
    PR and its one commit (_tool_pr_commit) change the rank file alone, every changed line is a
    `TD-NNN: <key>` line (a `#` comment line too, only where the commit creates the file), and the
    file it leaves reads with no ⚠ flag (a CRLF line does not read as one: such a file asks for a
    review). None otherwise: the ordinary review row decides — a deleted rank file too. A rank
    edit is always a PR, so classify_direct has no such class."""
    if not root or _lb().subject_kind(pr.get("title") or "") != "queue":
        return None
    rank = rank_file(root, pr)
    if list(pr.get("files") or []) != [rank]:
        return None
    found = _tool_pr_commit(pr, root)
    if not found or found[1] != [rank]:
        return None
    sha = found[0]
    diff = _board_diff(root, sha, rank)
    if diff is None:
        return None
    removed, added = diff
    created = git(["cat-file", "-e", f"{sha}^:{rank}"], cwd=root) is None
    for line in removed + [a for _, a in added]:
        m = _lb().RANK_LINE_RE.match(line)
        if not (m and _lb().KEY_RE.match(m.group(2)) or created and line.startswith("#")):
            return None
    _, flags = _lb().rank(git(["show", f"{sha}:{rank}"], cwd=root) or "", _ids().here())
    if any(f.startswith("⚠") for f in flags):
        return None
    n = len({m.group(1) for m in map(_lb().RANK_LINE_RE.match, removed + [a for _, a in added]) if m})
    out = row("review", "pass", f"tool-made rank edit (queue-edit, cadence §2.4): {pr['title'].split(' (')[0]} — "
              f"{rank} alone, {n} line(s) — the person's move is the review; no comment needed")
    out["carve_out"] = "queue-edit"
    return out


def board_edit_or_review(pr: dict[str, Any], root: str | None) -> dict[str, Any]:
    """The review row: the first a tool's carve-out gives, else the ordinary row. One that does not pass names
    each carve-out that crashed before it. In a moved repo ledgerboard's one verdict (row_person_write_pr) stands in
    place of the decide lift, the lift, the board edit and the append (TD-395)."""
    out, unread = None, []
    carve_outs = (row_lift_pr, row_ledger_lift_pr, row_sweep_lifts_pr, row_board_edit_pr, row_queue_edit_pr)
    try:
        if root and (old := pr_ends(pr, root)[0]) and moved_at(root, old):
            carve_outs = (row_person_write_pr, row_sweep_lifts_pr, row_unnumbered_pr, row_queue_edit_pr)
    except Exception as e:  # noqa: BLE001 — which kind of repo it is cannot be read, so no carve-out may pass it
        carve_outs, unread = (), [f"the ledger's version: {type(e).__name__}: {e}"]
    for carve_out in carve_outs:
        try:
            out = carve_out(pr, root)
        except Exception as e:  # noqa: BLE001 — whatever a carve-out trips on, the ordinary row still reads the comments
            unread.append(f"{carve_out.__name__}: {type(e).__name__}: {e}")
            continue
        if out:
            break
    out = out or row_review(pr)
    if unread and out["status"] != "pass":
        out["detail"] += f" — a tool's carve-out could not be read ({'; '.join(unread)})"
    return out


def _classify_commit(root: str, sha: str, parents: str, subject: str) -> tuple[str, str]:
    """(class, detail) of a commit no PR made: classify_direct()'s, or what its parents or its own review line say."""
    no_forge = FORGE is not None and FORGE.name == "none"
    review = body_review(root, sha) if no_forge else None
    if len(parents.split()) > 1:
        return "fail", "a merge commit no PR made"
    if review:
        verdict_, rest = review
        if verdict_ == "BLOCK":
            return "fail", f"its cadence-review: line says BLOCK{rest}"
        return "reviewed", f"cadence-review: {verdict_}{rest} in the commit body (no forge, §4.9)"
    # a submodule moved is a change too, whatever .gitmodules says to ignore
    names = git(["diff-tree", "--no-commit-id", "--name-only", "--ignore-submodules=none", "-r", "-z", sha], cwd=root)
    if names is None:
        return "fail", "files unreadable"
    cls, detail = classify_direct(root, sha, subject, [f for f in names.split("\0") if f])
    if cls == "fail" and no_forge:
        word = odd_verdict(git(["log", "-1", "--format=%b", sha], cwd=root) or "")
        detail += (
            f"; its cadence-review: line says {word}: the verdict is SHIP, FIXED or BLOCK (no forge, §4.9)"
            if word
            else "; no cadence-review: line in its body (no forge, §4.9)"
        )
    return cls, detail


def direct_commits(root: str | None, when: str) -> dict[str, Any] | None:
    """Every first-parent commit on the default branch since `when` that no PR made,
    classified. None when there is no clone to read (the section is then n/a)."""
    if not root:
        return None
    fetch_once(root)
    ref = default_ref(root)
    # --since-as-filter (git 2.34+), not --since: --since stops walking at the first commit
    # older than the cutoff, so one backdated commit would hide every in-window commit
    # behind it — silently, in the one check that exists to find what slipped past.
    log = git(["log", "--first-parent", f"--since-as-filter={when}", "--format=%H%x00%P%x00%s", ref],
              cwd=root)
    if log is None:
        return {"ref": ref, "status": "unknown", "commits": [],
                "detail": f"git log {ref} failed (no such ref, or git older than 2.34)"}
    commits = []
    for line in log.splitlines():
        sha, parents, subject = (line.split("\0") + ["", ""])[:3]
        # a PR's merge: in the forge's merged list, or (the list's offline fallback, which
        # also covers a merge past its limit) a subject carrying the backend's PR marker
        if not parents or (FORGE or F.GitHub).subject_re.search(subject) or sha in _PR_MERGE_SHAS:
            continue  # a root commit, or a PR's merge
        cls, detail = _classify_commit(root, sha, parents, subject)
        commits.append({"sha": sha[:7], "subject": subject, "class": cls,
                        "status": "fail" if cls == "fail" else "pass", "detail": detail})
    status = "fail" if any(c["status"] == "fail" for c in commits) else "pass"
    detail = f"{len(commits)} direct commit(s)"
    if FORGE is not None and FORGE.name == "none":
        detail += " — no forge, so each carries its cadence-review: line in its body or is a carve-out (TD-105)"
    return {"ref": ref, "status": status, "detail": detail, "commits": commits}


def body_review(root: str, sha: str) -> tuple[str, str] | None:
    """(VERDICT, rest) of the last cadence-review: line in a commit's body, or None — the
    review evidence where there is no forge to hold a PR comment (TD-105; the grammar is
    REVIEW_RE's, any line, the last if several, as for a comment: TD-087)."""
    body = git(["log", "-1", "--format=%b", sha], cwd=root) or ""
    hits = [m for line in body.splitlines() if (m := REVIEW_RE.match(line))]
    if not hits:
        return None
    return hits[-1].group("verdict").upper(), hits[-1].group("rest").strip(" ·-")


def _merged_by(log: str) -> tuple[dict[str, tuple[int, bool]], tuple[int, str] | None]:
    """({sha: (its index, newest first; whether it carries a `Merged-by:`)}, (index, sha) of the oldest that does, or None)
    of merged_outside()'s ``git log``."""
    order, cutoff = {}, None
    for i, rec in enumerate(r for r in log.split("\x1e") if r.strip()):
        sha, _, value = rec.strip("\n").partition("\0")
        order[sha] = (i, bool(value.strip()))
        if value.strip():
            cutoff = (i, sha)
    return order, cutoff


def _outside_kind(res: dict[str, Any], where: tuple[int, bool] | None, cutoff: int) -> str | None:
    """Which of merged_outside()'s lists a merged PR belongs on, its commit at ``where`` in _merged_by()'s order, or None."""
    if where is None:
        return "unreadable"
    idx, has = where
    if idx > cutoff:
        return "before"
    if has:
        return None
    return "tool" if any(r.get("carve_out") for r in res.get("rows", []) if r.get("rule") == "review") else "listed"


def merged_outside(root: str | None, results: list[dict[str, Any]]) -> dict[str, Any] | None:
    """TD-234 (TD-177's design 4): the window's merged PRs whose squash commit carries no
    `Merged-by:` — merged around the procedure's step 5 line (the web UI, a bare forge merge command, a
    session on an older pin; git cannot say which). A detector, never a verdict. Only merges after
    the first commit on the default branch with a non-empty `Merged-by:` are judged, read through
    git's own trailer parser (`%(trailers:key=…)`, the key matched as git matches it), never a grep
    of the message, which would match one that only mentions the key. A PR passed by a tool
    carve-out (its review row's `carve_out`) is listed apart as a tool merge; a merge commit not
    on the default branch's history here is counted unreadable, never listed. None with no clone."""
    if not root:
        return None
    ref = default_ref(root)
    log = git(["log", "--first-parent", "--format=%H%x00%(trailers:key=Merged-by,valueonly,separator=%x20)%x1e", ref],
              cwd=root)
    out = {"ref": ref, "cutoff": None, "listed": [], "tool": [], "unreadable": [], "before": 0}
    if log is None:
        out["error"] = f"git log {ref} failed"
        return out
    order, cutoff = _merged_by(log)
    if cutoff is None:
        return out
    out["cutoff"] = cutoff[1][:7]
    for res in results:
        if res.get("state") != "MERGED":
            continue
        kind = _outside_kind(res, order.get(res.get("merge_sha") or ""), cutoff[0])
        if kind == "before":
            out["before"] += 1
        elif kind:
            out[kind].append(res["pr"])
    return out


def print_outside(mo: dict[str, Any] | None) -> None:
    if mo is None:
        print("merged outside step 5: n/a — no clone here to read")
        return
    if mo.get("error"):
        print(f"merged outside step 5: unknown — {mo['error']}")
        return
    if mo["cutoff"] is None:
        print(f"merged outside step 5: none judged — no commit on {mo['ref']} carries Merged-by: yet "
              "(cadence §4.2: the list starts at the first merge through step 5's line)")
        return
    nums = lambda ns: ", ".join(f"#{n}" for n in ns) or "none"   # noqa: E731
    print(f"Merged outside step 5 (no Merged-by:, after {mo['cutoff']}) — {nums(mo['listed'])}"
          " (a detector, cadence §4.2: read it against the repo's own merge rule)")
    if mo["tool"]:
        print(f"  tool merges (a carve-out, cadence §4.4–§4.6): {nums(mo['tool'])}")
    if mo["unreadable"]:
        print(f"  unreadable (merge commit not on {mo['ref']} here): {nums(mo['unreadable'])}")
    if mo["before"]:
        print(f"  {mo['before']} merged before the cutoff, not judged")


# TD-244: the rows that read only the PR's diff, its comments and its trees — seconds, and no precheck
# status — so `--structural` runs them before the precheck and a fail there never costs one (procedures/
# cadence.md step 2). ci needs the precheck; worktree, pushed and deploy judge the merge's moment.
STRUCTURAL = ("pr", "review", "base", "ledger", "board", "gates", "sources", "person", "reach")


def pr_at(number: int, expect: str | None, wait: float) -> tuple[dict[str, Any], dict[str, Any] | None]:
    """TD-379: the PR, and with `expect` the `head` row that stands for every other row when its head
    is not that commit. An open PR is re-read for up to `wait` seconds first: the forge names a pushed
    head seconds late (cadence.md §4.12.2)."""
    end = time.monotonic() + wait
    while True:
        pr = FORGE.pr(number)
        sha = pr.get("head_sha") or ""
        if expect is None or F.head_is(sha, expect):
            return pr, None
        is_open = pr.get("state") == "open"
        if not is_open or time.monotonic() >= end:
            break
        time.sleep(F.head_pause(wait))
    why = (f"after {wait:.0f}s: a push the forge has not seen, one never made, or a later push. Run it again once "
           "they agree" if is_open else f"and the PR is {pr.get('state')}, so its head no longer moves")
    return pr, row("head", "unknown", f"the forge's head is {sha or 'unread'}, but --expect is {expect}, {why}; "
                   "no row was judged (cadence.md §4.12.1)")


def judged(res: dict[str, Any]) -> bool:
    """False when --expect named another head, so that the result is the one `head` row (TD-379)."""
    return all(r["rule"] != "head" for r in res["rows"])


def check_pr(number: int, root: str | None, only: tuple[str, ...] | None = None, expect: str | None = None,
             wait: float = 0.0, window: bool = False) -> dict[str, Any]:
    """The PR's rows. One whose changed files cannot all be read (TD-456) raises, or in a ``window`` of PRs is one
    ``unknown`` row, so that the others are still judged: a row judged on part of the list passes, or fails, what it
    never saw."""
    pr, stale = pr_at(number, expect, wait)
    if stale:
        return _pr_result(pr, [stale])
    if cut := pr.get("files_cut"):
        why = f"{cut}, so no row was judged"
        if window:
            return _pr_result(pr, [row("pr", "unknown", why)])
        raise F.ForgeUnreadable(why)
    try:
        names, pr["spelled"] = pr_ids(pr, root)
    except Exception as e:  # noqa: BLE001 — as a row that trips: unknown, never a traceback
        return _pr_result(pr, [row("ledger", "unknown", f"the repo's name for its entries was not read: {type(e).__name__}: {e}")])
    with _lb().prefixed(names):   # an entry is named in the PR's words by these alone (cadence.md §2.2)
        return _pr_result(pr, _pr_rows(pr, root, only))


def _pr_rows(pr: dict[str, Any], root: str | None, only: tuple[str, ...] | None) -> list[dict[str, Any]]:
    rows = []
    for rule, fn in (
        ("pr", lambda: row_pr(pr, root)),
        ("review", lambda: board_edit_or_review(pr, root)),
        ("ci", lambda: row_ci(pr, root)),
        ("base", lambda: row_base(pr, root)),
        ("ledger", lambda: row_ledger(pr, root)),
        ("board", lambda: row_board(pr, root)),
        ("gates", lambda: row_gates(pr, root)),
        ("sources", lambda: row_sources(pr, root)),
        ("person", lambda: row_person(pr, root)),
        ("reach", lambda: row_reach(pr, root)),
        ("worktree", lambda: row_worktree(pr, root)),
        ("pushed", lambda: row_pushed(pr, root)),
        ("deploy", lambda: row_deploy(pr, root)),
    ):
        if only is not None and rule not in only:
            continue
        try:
            rows.append(fn())
        except Exception as e:  # noqa: BLE001 — a tool malfunction is `unknown`, never a verdict and never a traceback
            rows.append(row(rule, "unknown", f"{type(e).__name__}: {e}"))
    return rows


def _pr_result(pr: dict[str, Any], rows: list[dict[str, Any]]) -> dict[str, Any]:
    return {
        "pr": pr["number"],
        "url": pr["url"],
        "title": pr["title"],
        "state": pr["state"].upper(),   # the JSON's form since before TD-103: OPEN | MERGED | CLOSED
        "head_sha": pr.get("head_sha"),  # the one read the rows judged (TD-231's `expect`)
        "merge_sha": pr.get("merge_sha"),  # the commit it landed as (TD-234's read of its Merged-by:)
        "rows": rows,
        "verdict": verdict(rows),
    }


def verdict(rows: list[dict[str, Any]]) -> str:
    # Any unknown row makes the PR unknown: one passing row (and `pr` nearly always
    # passes) must not carry a CI that is still running to a green verdict (TD-041).
    st = {r["status"] for r in rows}
    if "fail" in st:
        return "fail"
    if "unknown" in st:
        return "unknown"
    return "pass"


def since_date(spec: str) -> str:
    m = re.fullmatch(r"(\d+)([hdw])", spec)
    if m:
        n, u = int(m.group(1)), m.group(2)
        delta = {
            "h": dt.timedelta(hours=n),
            "d": dt.timedelta(days=n),
            "w": dt.timedelta(weeks=n),
        }[u]
        return (dt.datetime.now(dt.timezone.utc) - delta).strftime("%Y-%m-%dT%H:%M:%SZ")
    dt.date.fromisoformat(spec)  # raises on garbage
    return spec


# the forge's list limit for --since; a list that comes back full is reported as truncated
SINCE_LIMIT = 200


def select_prs(args: argparse.Namespace) -> list[int]:
    if args.pr:
        return [args.pr]
    if args.branch:
        prs = FORGE.prs_for_branch(args.branch)
        if not prs:
            raise F.ForgeUnreadable(f"no PR with head {args.branch}")
        prs.sort(key=lambda p: (p["state"] != "open", -p["number"]))
        return [prs[0]["number"]]
    when = since_date(args.since)
    prs = FORGE.merged_since(when, SINCE_LIMIT)
    _PR_MERGE_SHAS.update(p.get("merge_sha") or "" for p in prs)
    return [p["number"] for p in prs]


def print_text(results: list[dict[str, Any]]) -> None:
    for res in results:
        print(
            f"PR #{res['pr']} {res['state'].lower()} at head {(res['head_sha'] or 'unread')[:7]} — {res['title']}  [{res['verdict'].upper()}]"
        )
        for r in res["rows"]:
            print(f"  {r['status'].upper():7} {r['rule']:9} {r['detail']}")


def acknowledged(results: list[dict[str, Any]]) -> list[int]:
    """The PRs whose every fail is an acknowledged one (TD-076): still a fail — the verdict
    and the exit code do not move — but nothing a session can act on, so a sweep reports
    them apart and a caller that acts on a repeated fail leaves them alone."""
    out = []
    for res in results:
        fails = [r for r in res["rows"] if r["status"] == "fail"]
        if fails and all(r.get("acknowledged") for r in fails):
            out.append(res["pr"])
    return out


def print_direct(direct: dict[str, Any] | None) -> None:
    if direct is None:
        print("direct commits: n/a — no clone here to read")
        return
    print(f"Direct commits on {direct['ref']} (no PR) — {direct['detail']}  [{direct['status'].upper()}]")
    for c in direct["commits"]:
        print(f"  {c['status'].upper():7} {c['class']:12} {c['sha']} {c['subject'][:70]} — {c['detail']}")
    if any(c["status"] == "fail" for c in direct["commits"]):
        print("  a FAIL is a commit no carve-out covers, or one whose review says BLOCK: land any fix by a PR (cadence.md §4.6)")


def layers_report() -> tuple[dict[str, Any], Callable[[dict[str, Any]], str] | None]:
    """The person's cadence layers on this machine (TD-126, cadence §9.18): the rules the
    sessions here start under beside cadence.md. Reported, never a row — it judges no PR."""
    here = os.path.dirname(os.path.abspath(__file__))
    if here not in sys.path:
        sys.path.insert(0, here)
    try:
        import cadence_layer
    except ModuleNotFoundError as e:
        if e.name == "cadence_layer":   # an install from before layers: there are none to report
            return {"layers": []}, None
        return {"error": f"{type(e).__name__}: {e}"}, None
    except Exception as e:  # noqa: BLE001 — a sibling that fails to load, however it does, costs this line, never the check
        return {"error": f"{type(e).__name__}: {e}"}, None
    try:
        return cadence_layer.report(), cadence_layer.report_line
    except Exception as e:  # noqa: BLE001 — a partial install or an unreadable layer costs this line, never the check
        return {"error": f"{type(e).__name__}: {e}"}, None


def write_whole(path: str, text: str) -> None:
    """Write `text` to `path` whole: a temporary name beside it, then renamed over it."""
    tmp = f"{path}.tmp{os.getpid()}"
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(text)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def gate_file(res: dict[str, Any], code: int) -> str:
    """The gate file's text for one PR's result and the run's exit code (TD-231, see the module
    doc): the verified form on 0, `unverified` on any other, nothing with no head to bind it to or none judged."""
    head = res.get("head_sha")
    if not head or not judged(res):   # TD-379: never bind a merge to a head --expect refused
        return ""
    lines = [f"pr {res['pr']}", f"expect {head}"]
    rows = {r["rule"]: r for r in res["rows"]}
    if code == 0:
        lines += [f"Review: {r['model']} ({r['verdict']})" for r in rows.get("review", {}).get("reviews", [])]
        pc = rows.get("ci", {}).get("precheck")
        if pc == head:
            lines.append(f"Precheck: {pc}")
    else:
        status = "fail" if code == 1 else "unknown"
        names = [r["rule"] for r in res["rows"] if r["status"] == status]
        lines.append(f"unverified {code} {','.join(names) or '-'}")
    return "\n".join(lines) + "\n"


def _parser() -> argparse.ArgumentParser:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--pr", type=int)
    g.add_argument("--branch")
    g.add_argument(
        "--since", help="7d, 24h, 2w, or YYYY-MM-DD: every PR merged since then"
    )
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--structural", action="store_true",
                    help="with --pr or --branch: only the rows that need no precheck (TD-244) — run before "
                         "precheck.py; never a merge's verdict")
    ap.add_argument("--expect", metavar="SHA",
                    help="with --pr or --branch: the head you just pushed; any other is unknown, and no row is judged")
    ap.add_argument("--trailers", metavar="FILE",
                    help="with --pr: write what the gate saw for the merge's trailers (TD-231)")
    ap.add_argument("--host-config", metavar="FILE",
                    help="the host file for the host-log checks a gate sweep's lifts are read again by (default: "
                         "host-log.toml in the machine-scope directory, as event_checks.py reads it)")
    return ap


def _usage_refused(args: argparse.Namespace) -> bool:
    """Whether the flags cannot be run together, or --trailers' file cannot be emptied; said."""
    if args.trailers is not None:
        # every run empties FILE first, so a stale gate file never outlives the run that replaced it
        try:
            write_whole(args.trailers, "")
        except OSError as e:
            print(f"CANNOT CHECK: --trailers {args.trailers}: {e}", file=sys.stderr)
            return True
        if not args.pr:
            print("--trailers takes --pr only (a usage error with --branch or --since)", file=sys.stderr)
            return True

    if args.structural and (args.since or args.trailers is not None):
        # a structural pass judges no CI, so it never feeds a merge's trailers; the week is judged whole
        print("--structural takes --pr or --branch, and never --trailers or --since", file=sys.stderr)
        return True

    if args.expect is not None and args.since:
        print("--expect takes --pr or --branch, never --since", file=sys.stderr)
        return True
    return False


def _forge_refused(args: argparse.Namespace, root: str | None) -> bool:
    """Whether this repo's forge cannot be asked, or not for --since's window; said."""
    unread = load_forge(root)
    if unread:  # before the CLI check: gh is not the reason a GitLab origin cannot be read
        print(f"CANNOT CHECK: {unread}", file=sys.stderr)
        return True
    gone = FORGE.missing()
    if gone:
        print(f"CANNOT CHECK: {gone}", file=sys.stderr)
        return True
    if args.since:
        try:
            since_date(args.since)
        except ValueError as e:
            print(f"bad --since: {e}", file=sys.stderr)
            return True
    return False


def _judge_prs(args: argparse.Namespace, root: str | None) -> list[dict[str, Any]] | None:
    """Each PR's result, or None, said, where one cannot be checked."""
    expect, wait = None, 0.0
    if args.expect is not None:
        try:
            expect, wait = F.expected_head(root or ".", args.expect), F.head_wait()
        except ValueError as e:
            print(f"CANNOT CHECK: {e}", file=sys.stderr)
            return None
    try:
        numbers = select_prs(args)
        return [check_pr(n, root, STRUCTURAL if args.structural else None, expect, wait, bool(args.since)) for n in numbers]
    except (GhError, F.ForgeUnreadable) as e:
        print(f"CANNOT CHECK: {e}", file=sys.stderr)
        return None
    except Exception as e:  # noqa: BLE001 — malformed gh output, a missing field: cannot check (2), never a verdict (1)
        print(f"CANNOT CHECK: {type(e).__name__}: {e}", file=sys.stderr)
        return None


def _overall(results: list[dict[str, Any]], direct: dict[str, Any] | None, truncated: bool) -> str:
    """The run's verdict: pass, fail, unknown, or none for an empty window."""
    dstat = direct["status"] if direct else None
    if any(r["verdict"] == "fail" for r in results) or dstat == "fail":
        return "fail"
    if dstat == "unknown":  # before "none": an unreadable history is not an empty window
        return "unknown"
    if not results and not (direct and direct["commits"]):
        return "none"
    if truncated or any(r["verdict"] == "unknown" for r in results):
        return "unknown"
    return "pass"


def _print_json(args: argparse.Namespace, results: list[dict[str, Any]], overall: str, direct: dict[str, Any] | None,
                outside: dict[str, Any] | None, truncated: bool) -> None:
    acked, (layers, _) = acknowledged(results), layers_report()
    out = {"prs": results, "verdict": overall}
    if args.structural:
        out["structural"] = list(STRUCTURAL) if all(judged(r) for r in results) else []
    if args.since:
        out["direct"] = direct
        out["merged_outside"] = outside["listed"] if outside else []
        out["outside"] = outside
    if truncated:
        out["truncated"] = SINCE_LIMIT
    if acked:
        out["acknowledged"] = acked
    if layers.get("error") or layers.get("layers"):
        out["layers"] = layers
    print(json.dumps(out, indent=1))


def _print_report(args: argparse.Namespace, results: list[dict[str, Any]], overall: str, direct: dict[str, Any] | None,
                  outside: dict[str, Any] | None, truncated: bool) -> None:
    acked, (layers, layer_line) = acknowledged(results), layers_report()
    print_text(results)
    if args.structural and all(judged(r) for r in results):
        print(f"structural rows only ({', '.join(STRUCTURAL)}): "
              + ("fix the fails before spending a precheck" if overall == "fail" else
                 "now precheck.py, then the full check — this verdict merges nothing"))
    if not results:
        print("no PRs in the window")
    if args.since:
        print_direct(direct)
        print_outside(outside)
    if acked:
        nfail = sum(r["verdict"] == "fail" for r in results)
        print(
            f"ACKNOWLEDGED: {len(acked)} of {nfail} failing PR(s) fail only on a late review "
            f"already on record ({', '.join(f'#{n}' for n in acked)}) — nothing to act on there"
        )
    said = layer_line(layers) if layer_line else (f"layers: not read — {layers['error']}" if layers.get("error") else "")
    if said:
        print(said)
    if truncated:
        print(
            f"TRUNCATED: the window returned {SINCE_LIMIT} PRs, the list limit — "
            "older merges in it were not checked; narrow --since"
        )


def main(argv: list[str] | None = None) -> int:
    args = _parser().parse_args(argv)
    # what cannot be printed, as a byte of a file's name that is not UTF-8, is a ?, and stops no report (TD-553)
    if isinstance(sys.stdout, io.TextIOWrapper):  # not None, where the caller closed it, nor a caller's StringIO
        sys.stdout.reconfigure(errors="replace")
    global HOST_CONFIG  # noqa: PLW0603 — one run's setting, as FORGE is
    HOST_CONFIG = args.host_config
    if _usage_refused(args):
        return 2
    root = repo_root()
    if _forge_refused(args, root):
        return 2
    results = _judge_prs(args, root)
    if results is None:
        return 2
    # A window that filled the list may have lost PRs past the limit: say so, and never
    # let the verdict read as a clean week (it was not all checked).
    truncated = bool(args.since) and len(results) >= SINCE_LIMIT
    # TD-040: the window's commits that no PR made — the carve-outs' audit
    direct = None
    if args.since:
        try:
            names = ledger_names(root, default_ref(root) if root else None)
        except ValueError as e:   # Unreadable, or a ledger that is no text
            print(f"CANNOT CHECK: the repo's name for its entries was not read: {e}", file=sys.stderr)
            return 2
        with _lb().prefixed(names):
            direct = direct_commits(root, since_date(args.since))
    outside = merged_outside(root, results) if args.since else None   # TD-234: never moves the verdict
    overall = _overall(results, direct, truncated)
    (_print_json if args.json else _print_report)(args, results, overall, direct, outside, truncated)
    code = {"pass": 0, "fail": 1, "none": 2, "unknown": 3}[overall]
    if args.trailers is not None and results:
        # last, after the output: a run that fails before here leaves FILE empty, never a
        # verified file beside a non-zero exit (step 5 runs squash-message after `;`)
        try:
            write_whole(args.trailers, gate_file(results[0], code))
        except (OSError, ValueError) as e:  # ValueError: text the file's encoding refuses
            print(f"--trailers {args.trailers}: not written ({e})", file=sys.stderr)
            return 2
    return code


if __name__ == "__main__":
    sys.exit(main())
